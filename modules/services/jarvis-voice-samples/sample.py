"""One voice sample for the Jarvis voice comparison.

Run by modules/services/jarvis-voice-samples.nix, once per engine and device:

  sample.py --engine qwen|chatterbox --device cuda|cpu --dtype float16|bfloat16|float32 \
            --out DIR --name NAME [--ref WAV]

Writes DIR/NAME.wav and DIR/NAME.json. The JSON holds the timings:
  load_s           loading the model
  first_audio_s    generating the first sentence alone (what a sentence-by-sentence
                   assistant would make you wait for before it starts talking)
  total_s          generating the whole script in one call
  audio_s          length of the whole-script audio
  rtf              total_s / audio_s (under 1 means faster than real time)
  vram_peak_mib    highest VRAM this process used, from nvidia-smi (GPU runs)
Exit code 0 when a clip was written, 1 when it was not (the JSON says why).
"""

import argparse
import json
import os
import subprocess
import sys
import threading
import time
import traceback

SCRIPT = (
    "Good evening, Riley. The desktop deployed cleanly four minutes ago, and every "
    "check came back green. I've taken the liberty of queuing tonight's episode. "
    "Shall I dim the lights?"
)
FIRST_SENTENCE = "Good evening, Riley."

# Qwen3-TTS VoiceDesign builds a new voice from this description. It is a
# style, not any real person's voice.
QWEN_INSTRUCT = (
    "A calm, smooth, refined British male voice in his late thirties with received "
    "pronunciation. Warm baritone, unhurried and relaxed pace, natural flowing rhythm "
    "with no choppy pauses. Quietly confident with a hint of dry wit, like a polished "
    "AI butler. Clear, crisp articulation."
)

QWEN_REPO = "Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign"
CHATTERBOX_REPO = "ResembleAI/chatterbox-turbo"


class VramWatch:
    """Polls nvidia-smi for this process's VRAM use and keeps the peak."""

    def __init__(self, smi):
        self.smi = smi
        self.peak = None
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    def _run(self):
        pid = str(os.getpid())
        while not self._stop.is_set():
            try:
                out = subprocess.run(
                    [self.smi, "--query-compute-apps=pid,used_memory", "--format=csv,noheader,nounits"],
                    capture_output=True, text=True, timeout=10,
                ).stdout
                for line in out.splitlines():
                    parts = [p.strip() for p in line.split(",")]
                    if len(parts) == 2 and parts[0] == pid and parts[1].isdigit():
                        used = int(parts[1])
                        self.peak = used if self.peak is None else max(self.peak, used)
            except Exception:
                pass
            self._stop.wait(0.5)

    def start(self):
        if self.smi:
            self._thread.start()
        return self

    def stop(self):
        self._stop.set()
        if self._thread.is_alive():
            self._thread.join(timeout=5)


def check_audio(wav, sr, min_seconds):
    import numpy as np

    wav = np.asarray(wav, dtype=np.float32).reshape(-1)
    if not np.isfinite(wav).all():
        raise RuntimeError("audio has NaN or infinite samples")
    seconds = len(wav) / sr
    if seconds < min_seconds:
        raise RuntimeError(f"audio is only {seconds:.2f} s long")
    rms = float(np.sqrt(np.mean(wav ** 2)))
    if rms < 1e-4:
        raise RuntimeError("audio is silent")
    return wav, seconds


def sync(device):
    if device == "cuda":
        import torch

        torch.cuda.synchronize()


def run_qwen(args, result):
    import torch
    from huggingface_hub import snapshot_download
    from qwen_tts import Qwen3TTSModel

    dtype = getattr(torch, args.dtype)
    t = time.perf_counter()
    path = snapshot_download(QWEN_REPO)
    result["model_dir"] = path
    result["download_s"] = round(time.perf_counter() - t, 2)

    t = time.perf_counter()
    model = Qwen3TTSModel.from_pretrained(
        path,
        device_map="cuda:0" if args.device == "cuda" else "cpu",
        dtype=dtype,
        attn_implementation="sdpa",
    )
    sync(args.device)
    result["load_s"] = round(time.perf_counter() - t, 2)

    def say(text):
        wavs, sr = model.generate_voice_design(text=text, instruct=QWEN_INSTRUCT, language="English")
        sync(args.device)
        if args.device == "cuda":
            torch.cuda.empty_cache()  # give cached VRAM back between calls
        return wavs[0], sr

    say("Hello.")  # warm-up, not timed
    return say


def run_chatterbox(args, result):
    from huggingface_hub import snapshot_download
    from chatterbox.tts_turbo import ChatterboxTurboTTS

    t = time.perf_counter()
    path = snapshot_download(
        CHATTERBOX_REPO,
        allow_patterns=["*.safetensors", "*.json", "*.txt", "*.pt", "*.model"],
    )
    result["model_dir"] = path
    result["download_s"] = round(time.perf_counter() - t, 2)

    t = time.perf_counter()
    model = ChatterboxTurboTTS.from_local(path, args.device)
    if args.ref:
        # Clone the timbre of the Qwen clip, so both engines are heard with
        # the same designed voice.
        model.prepare_conditionals(args.ref)
        result["voice"] = "cloned from the Qwen3-TTS clip"
    else:
        result["voice"] = "Chatterbox Turbo built-in voice"
    sync(args.device)
    result["load_s"] = round(time.perf_counter() - t, 2)

    def say(text):
        wav = model.generate(text)
        sync(args.device)
        return wav.squeeze(0).numpy(), model.sr

    say("Hello.")  # warm-up, not timed
    return say


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--engine", choices=["qwen", "chatterbox"], required=True)
    p.add_argument("--device", choices=["cuda", "cpu"], required=True)
    p.add_argument("--dtype", default="float32", choices=["float16", "bfloat16", "float32"])
    p.add_argument("--out", required=True)
    p.add_argument("--name", required=True)
    p.add_argument("--ref")
    p.add_argument("--smi")
    args = p.parse_args()

    import numpy as np
    import soundfile as sf
    import torch

    torch.manual_seed(1234)
    np.random.seed(1234)
    if args.device == "cpu":
        torch.set_num_threads(os.cpu_count() or 4)

    result = {
        "engine": args.engine,
        "device": args.device,
        "dtype": args.dtype,
        "script": SCRIPT,
        "ok": False,
        "torch": torch.__version__,
        "threads": torch.get_num_threads(),
    }
    if args.engine == "qwen":
        result["instruct"] = QWEN_INSTRUCT
    if args.device == "cuda":
        result["gpu"] = torch.cuda.get_device_name(0)

    watch = VramWatch(args.smi if args.device == "cuda" else None).start()
    try:
        say = (run_qwen if args.engine == "qwen" else run_chatterbox)(args, result)

        t = time.perf_counter()
        first, sr = say(FIRST_SENTENCE)
        result["first_audio_s"] = round(time.perf_counter() - t, 2)
        _, result["first_audio_len_s"] = check_audio(first, sr, 0.5)

        t = time.perf_counter()
        wav, sr = say(SCRIPT)
        result["total_s"] = round(time.perf_counter() - t, 2)
        wav, audio_s = check_audio(wav, sr, 4.0)
        result["audio_s"] = round(audio_s, 2)
        result["first_audio_len_s"] = round(result["first_audio_len_s"], 2)
        result["rtf"] = round(result["total_s"] / audio_s, 3)
        result["sample_rate"] = sr

        sf.write(os.path.join(args.out, args.name + ".wav"), wav, sr, subtype="PCM_16")
        result["ok"] = True
    except Exception as e:
        result["error"] = f"{type(e).__name__}: {e}"
        traceback.print_exc()
    finally:
        watch.stop()
        if args.device == "cuda":
            result["vram_peak_mib"] = watch.peak
            try:
                result["torch_max_reserved_mib"] = round(torch.cuda.max_memory_reserved() / 2**20)
            except Exception:
                pass
        with open(os.path.join(args.out, args.name + ".json"), "w") as f:
            json.dump(result, f, indent=2)
        print(json.dumps(result, indent=2))

    sys.exit(0 if result["ok"] else 1)


if __name__ == "__main__":
    main()
