#!/usr/bin/env python3
"""Stream a wav to nemotron-speech over the realtime websocket (stdlib + av + websockets)."""

import argparse
import asyncio
import json
import sys
import time

import av
import numpy as np
import websockets


def load_wav(path: str) -> np.ndarray:
    resampler = av.AudioResampler(format="flt", layout="mono", rate=16000)
    chunks: list[np.ndarray] = []
    with av.open(path) as container:
        for frame in container.decode(audio=0):
            for out in resampler.resample(frame):
                chunks.append(out.to_ndarray().reshape(-1))
    for out in resampler.resample(None):
        chunks.append(out.to_ndarray().reshape(-1))
    return np.concatenate(chunks).astype(np.float32) if chunks else np.zeros(0, np.float32)


def opus_packets(pcm: np.ndarray, frame_samples: int = 320):
    import av

    enc = av.Codec("libopus", "w").create()
    enc.sample_rate = 16000
    enc.layout = "mono"
    enc.format = "s16"
    enc.bit_rate = 24000
    enc.options = {"application": "voip"}
    pos = 0
    while pos < len(pcm):
        block = pcm[pos : pos + frame_samples]
        if len(block) < frame_samples:
            block = np.pad(block, (0, frame_samples - len(block)))
        samples_i16 = (np.clip(block, -1.0, 1.0) * 32767).astype("<i2")
        frame = av.AudioFrame(format="s16", layout="mono", samples=frame_samples)
        frame.sample_rate = 16000
        frame.planes[0].update(samples_i16.tobytes())
        for packet in enc.encode(frame):
            yield bytes(packet)
        pos += frame_samples
    for packet in enc.encode(None):
        yield bytes(packet)


async def run(wav_path: str, url: str) -> int:
    pcm = load_wav(wav_path)
    got_final = False
    async with websockets.connect(url) as ws:
        await ws.send('{"type":"start","format":"opus","sample_rate":16000}')
        t0: float | None = None
        async def reader():
            nonlocal got_final
            async for message in ws:
                data = json.loads(message)
                kind = data.get("type")
                text = data.get("text", "")
                now = time.perf_counter()
                base = t0 or now
                if kind == "partial":
                    print(f"partial {now - base:.3f} {text}", flush=True)
                elif kind == "final":
                    print(f"final {now - base:.3f} {text}", flush=True)
                    got_final = True
                    return
                elif kind == "error":
                    raise RuntimeError(data.get("error", "error"))

        task = asyncio.create_task(reader())
        for packet in opus_packets(pcm):
            if t0 is None:
                t0 = time.perf_counter()
            await ws.send(packet)
            await asyncio.sleep(0.02)
        await ws.send('{"type":"stop"}')
        await task
    return 0 if got_final else 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("wav_path")
    parser.add_argument("--url", default="ws://127.0.0.1:8089/v1/audio/transcriptions/realtime")
    args = parser.parse_args()
    try:
        raise SystemExit(asyncio.run(run(args.wav_path, args.url)))
    except Exception as exc:
        print(exc, file=sys.stderr)
        raise SystemExit(1) from exc


if __name__ == "__main__":
    main()