"""Nemotron Speech: NeMo 3.0.0 cache-aware RNNT on 127.0.0.1 (see nemotron-speech.nix)."""

from __future__ import annotations

import argparse
import asyncio
import io
import json
import os
import sys
import threading
import time
import traceback

import numpy as np
import torch
import uvicorn
from fastapi import FastAPI, File, Form, Request, UploadFile
from fastapi.responses import JSONResponse
from omegaconf import OmegaConf
from starlette.websockets import WebSocket, WebSocketDisconnect

from nemo.collections.asr.inference.factory.cache_aware_pipeline_builder import (
    CacheAwarePipelineBuilder,
)
from nemo.collections.asr.inference.model_wrappers.cache_aware_rnnt_inference_wrapper import (
    CacheAwareRNNTInferenceWrapper,
)
from nemo.collections.asr.inference.pipelines.cache_aware_rnnt_pipeline import (
    CacheAwareRNNTPipeline,
)
from nemo.collections.asr.inference.streaming.framing.request import Frame
from nemo.collections.asr.inference.streaming.framing.request_options import (
    ASRRequestOptions,
)
from nemo.collections.asr.inference.utils.device_utils import setup_device
from nemo.collections.asr.models import ASRModel

MODEL_ID = "nemotron-speech-streaming-en-0.6b"
STREAM_ID = 1
MAX_BYTES = 100 * 1024 * 1024
SAMPLE_RATE = 16000

gpu_lock = threading.Lock()
stream_lock = threading.Lock()
state: dict = {"ready": False}


class CpuLoadCacheAwareRNNTInferenceWrapper(CacheAwareRNNTInferenceWrapper):
    def __init__(self, model_path: str, decoding_cfg):
        self.decoding_cfg = decoding_cfg
        self.device_str, self.device_id, self.compute_dtype = setup_device("cuda", 0, "float32")
        self.device = torch.device(self.device_str)
        self.use_amp = False
        self.asr_model = ASRModel.restore_from(model_path, map_location="cpu")
        self.asr_model.eval()
        self.asr_model.encoder.set_default_att_context_size([70, 1])
        self.asr_model = self.asr_model.to(self.device).float().eval()
        self.asr_model_cfg = self.asr_model._cfg
        self.set_dither_to_zero()
        self.tokenizer = self.asr_model.tokenizer
        CacheAwareRNNTInferenceWrapper.__post_init__(self)


def apply_cfg_overrides(cfg):
    cfg.asr.compute_dtype = "float32"
    cfg.asr.use_amp = False
    cfg.asr.device = "cuda"
    cfg.streaming.att_context_size = [70, 1]
    cfg.streaming.batch_size = 1
    cfg.streaming.num_slots = 1
    cfg.streaming.chunk_size_in_secs = None
    # stop_history_eou=-1 disables EOU but breaks on an empty label buffer; one hour never trips during a call.
    cfg.endpointing.stop_history_eou = 3_600_000
    cfg.enable_itn = False
    cfg.enable_nmt = False


def transcribe_text(result) -> str:
    if not result:
        return ""
    return "".join(x if isinstance(x, str) else x.text for x in result).strip()


def decode_bytes_to_mono16k(data: bytes) -> np.ndarray:
    import av

    resampler = av.AudioResampler(format="flt", layout="mono", rate=SAMPLE_RATE)
    chunks: list[np.ndarray] = []
    with av.open(io.BytesIO(data)) as container:
        for frame in container.decode(audio=0):
            for out in resampler.resample(frame):
                chunks.append(out.to_ndarray().reshape(-1))
    for out in resampler.resample(None):
        chunks.append(out.to_ndarray().reshape(-1))
    return np.concatenate(chunks).astype(np.float32) if chunks else np.zeros(0, dtype=np.float32)


def make_frame(samples: np.ndarray, chunk_samples: int, is_first: bool, is_last: bool) -> Frame:
    valid = len(samples)
    if is_last and valid < chunk_samples:
        padded = np.zeros(chunk_samples, dtype=np.float32)
        padded[:valid] = samples
        tens = torch.from_numpy(padded)
    else:
        tens = torch.from_numpy(samples.astype(np.float32))
    return Frame(
        samples=tens,
        stream_id=STREAM_ID,
        is_first=is_first,
        is_last=is_last,
        length=valid,
        options=ASRRequestOptions() if is_first else None,
    )


def load_worker(model_path: str, config_path: str) -> None:
    try:
        torch.set_float32_matmul_precision("highest")
        cfg = OmegaConf.load(config_path)
        apply_cfg_overrides(cfg)
        decoding_cfg = CacheAwarePipelineBuilder.get_rnnt_decoding_cfg(cfg)
        wrapper = CpuLoadCacheAwareRNNTInferenceWrapper(model_path, decoding_cfg)
        pipeline = CacheAwareRNNTPipeline(cfg, wrapper, None, None)
        chunk = pipeline.chunk_size_in_secs
        if not (0.08 <= chunk <= 0.20):
            raise RuntimeError(f"chunk_size_in_secs {chunk} not ~0.16 s")
        silence = np.zeros(int(0.5 * SAMPLE_RATE), dtype=np.float32)
        with gpu_lock:
            transcribe_text(
                wrapper.asr_model.transcribe(silence, batch_size=1, num_workers=0, verbose=False)
            )
        state.update(
            pipeline=pipeline,
            asr_model=wrapper.asr_model,
            chunk_samples=int(chunk * SAMPLE_RATE),
            ready=True,
        )
    except Exception:
        traceback.print_exc()
        os._exit(1)


app = FastAPI()


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/ready")
def ready():
    if not state.get("ready"):
        return JSONResponse({"status": "loading"}, status_code=503)
    return {"status": "ok"}


@app.get("/v1/models")
def list_models():
    return {
        "object": "list",
        "data": [{"id": MODEL_ID, "object": "model", "created": 0, "owned_by": "nvidia"}],
    }


@app.post("/v1/audio/transcriptions")
async def transcribe_file(
    request: Request, model: str = Form(...), file: UploadFile = File(...)
):
    if model != MODEL_ID:
        return JSONResponse({"error": "unknown model"}, status_code=400)
    if not state.get("ready"):
        return JSONResponse({"error": "not ready"}, status_code=503)
    cl_hdr = request.headers.get("content-length")
    if cl_hdr and int(cl_hdr) > MAX_BYTES:
        return JSONResponse({"error": "too large"}, status_code=413)
    if file.size is not None and file.size > MAX_BYTES:
        return JSONResponse({"error": "too large"}, status_code=413)
    body = await file.read()
    if len(body) > MAX_BYTES:
        return JSONResponse({"error": "too large"}, status_code=413)
    t0 = time.perf_counter()
    try:
        audio = decode_bytes_to_mono16k(body)
    except Exception as exc:
        return JSONResponse({"error": str(exc)}, status_code=400)
    audio_sec = len(audio) / SAMPLE_RATE
    model_obj = state["asr_model"]

    def run():
        with gpu_lock:
            return transcribe_text(
                model_obj.transcribe(audio, batch_size=1, num_workers=0, verbose=False)
            )

    text = await asyncio.to_thread(run)
    wall = time.perf_counter() - t0
    print(
        f"file seconds={wall:.2f} audio_seconds={audio_sec:.2f} final_seconds={wall:.2f} text={text!r}",
        flush=True,
    )
    return {"text": text}


class OpusDecoder:
    def __init__(self):
        import av

        self.codec = av.Codec("opus", "r").create()
        self.codec.sample_rate = 48000
        self.codec.layout = "mono"
        self.resampler = av.AudioResampler(format="flt", layout="mono", rate=SAMPLE_RATE)

    def feed(self, packet: bytes) -> np.ndarray:
        import av

        chunks: list[np.ndarray] = []
        for frame in self.codec.decode(av.Packet(packet)):
            for out in self.resampler.resample(frame):
                chunks.append(out.to_ndarray().reshape(-1))
        return np.concatenate(chunks).astype(np.float32) if chunks else np.zeros(0, dtype=np.float32)

    def flush(self) -> np.ndarray:
        chunks: list[np.ndarray] = []
        for out in self.resampler.resample(None):
            chunks.append(out.to_ndarray().reshape(-1))
        return np.concatenate(chunks).astype(np.float32) if chunks else np.zeros(0, dtype=np.float32)


@app.websocket("/v1/audio/transcriptions/realtime")
async def realtime(ws: WebSocket):
    await ws.accept()
    if not stream_lock.acquire(blocking=False):
        await ws.send_json({"type": "error", "error": "busy"})
        await ws.close()
        return
    if not state.get("ready"):
        stream_lock.release()
        await ws.send_json({"type": "error", "error": "not ready"})
        await ws.close()
        return
    try:
        start = json.loads(await ws.receive_text())
        if start.get("type") != "start" or start.get("sample_rate") != 16000:
            await ws.send_json({"type": "error", "error": "bad start"})
            await ws.close()
            return
        fmt = start.get("format")
        if fmt not in ("opus", "pcm16"):
            await ws.send_json({"type": "error", "error": "bad format"})
            await ws.close()
            return

        await asyncio.to_thread(gpu_lock.acquire)
        t_wall = time.perf_counter()
        audio_sec = 0.0
        final_text = ""
        session_opened = False
        try:
            chunk_samples = state["chunk_samples"]
            pipeline = state["pipeline"]
            opus = OpusDecoder() if fmt == "opus" else None
            buf = np.zeros(0, dtype=np.float32)
            committed, shown = "", ""
            is_first = True
            pipeline.open_session()
            session_opened = True

            async def apply_steps(outs):
                nonlocal committed, shown, final_text
                for step in outs:
                    if step.final_transcript:
                        committed += step.final_transcript
                    text = committed + step.partial_transcript
                    if text != shown:
                        shown = text
                        final_text = text.strip()
                        await ws.send_json({"type": "partial", "text": text})

            async def push_chunk(
                chunk: np.ndarray, is_last: bool, *, count_audio: bool = True
            ):
                nonlocal is_first, audio_sec
                if count_audio:
                    audio_sec += len(chunk) / SAMPLE_RATE
                frame = make_frame(chunk, chunk_samples, is_first, is_last)
                is_first = False
                outs = await asyncio.to_thread(pipeline.transcribe_step, [frame])
                await apply_steps(outs)

            async def drain(final: bool = False):
                nonlocal buf
                while len(buf) >= chunk_samples:
                    chunk = buf[:chunk_samples]
                    buf = buf[chunk_samples:]
                    await push_chunk(chunk, False)
                if final:
                    if len(buf) == 0:
                        await push_chunk(
                            np.zeros(chunk_samples, dtype=np.float32),
                            True,
                            count_audio=False,
                        )
                    else:
                        await push_chunk(buf, True)
                    buf = np.zeros(0, dtype=np.float32)

            stopped_cleanly = False
            while True:
                msg = await ws.receive()
                if msg["type"] == "websocket.disconnect":
                    break
                if msg.get("text") is not None:
                    ctrl = json.loads(msg["text"])
                    if ctrl.get("type") != "stop":
                        await ws.send_json({"type": "error", "error": "bad control"})
                        raise ValueError("bad control")
                    if fmt == "opus":
                        tail = opus.flush()
                        if len(tail):
                            buf = np.concatenate([buf, tail])
                    await drain(final=True)
                    final_seconds = time.perf_counter() - t_wall
                    stopped_cleanly = True
                    break
                if msg.get("bytes") is not None:
                    try:
                        if fmt == "opus":
                            pcm = opus.feed(msg["bytes"])
                        else:
                            pcm = (
                                np.frombuffer(msg["bytes"], dtype="<i2").astype(np.float32)
                                / 32768.0
                            )
                    except Exception as exc:
                        await ws.send_json({"type": "error", "error": str(exc)[:80]})
                        raise
                    buf = np.concatenate([buf, pcm])
                    await drain()

            if stopped_cleanly:
                await ws.send_json({"type": "final", "text": final_text})
                wall = time.perf_counter() - t_wall
                print(
                    f"stream seconds={wall:.2f} audio_seconds={audio_sec:.2f} "
                    f"final_seconds={final_seconds:.2f} text={final_text!r}",
                    flush=True,
                )
                await ws.close()
        except (WebSocketDisconnect, ValueError):
            pass
        except Exception as exc:
            try:
                await ws.send_json({"type": "error", "error": str(exc)[:120]})
            except Exception:
                pass
        finally:
            if session_opened:
                pipeline.close_session()
                pipeline.context_manager.reset()
            gpu_lock.release()
    finally:
        stream_lock.release()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", required=True)
    parser.add_argument("--config", required=True)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8089)
    args = parser.parse_args()
    if args.host != "127.0.0.1":
        print("only 127.0.0.1 is allowed", file=sys.stderr)
        sys.exit(1)
    threading.Thread(
        target=load_worker, args=(args.model, args.config), daemon=True
    ).start()
    uvicorn.run(app, host=args.host, port=args.port, access_log=False, log_level="warning")


if __name__ == "__main__":
    main()