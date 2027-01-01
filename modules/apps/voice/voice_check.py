"""Tests this desktop's ears, brain and voice, and times them.

  voice-check                 ask Qwen4 something, out loud and back
  voice-check --no-brain      only the ears and the voice
  voice-check --wav FILE      also write down what is said in a WAV file

Piper says a question, Moonshine listens to it at the speed of speech, Qwen4
answers, and Piper says the answer. Nothing is played or kept.
"""

import argparse
import asyncio
import json
import re
import sys
import time
import urllib.request
import wave

from wyoming.asr import Transcript
from wyoming.audio import AudioChunk, AudioChunkConverter, AudioStart, AudioStop
from wyoming.client import AsyncTcpClient
from wyoming.error import Error
from wyoming.tts import Synthesize

RATE = 16000
PIECE = RATE // 50 * 2  # 20 ms, 16-bit


async def say(port: int, text: str) -> tuple[float, bytes]:
    """Seconds until the first sound, and the sound as 16 kHz mono."""
    to_mono = AudioChunkConverter(rate=RATE, width=2, channels=1)
    sound, first, start = b"", None, time.monotonic()
    async with AsyncTcpClient("127.0.0.1", port) as client:
        await client.write_event(Synthesize(text=text).event())
        while event := await client.read_event():
            if AudioChunk.is_type(event.type):
                first = first or time.monotonic() - start
                sound += to_mono.convert(AudioChunk.from_event(event)).audio
            elif AudioStop.is_type(event.type):
                break
    if not sound:
        sys.exit("Piper sent no sound")
    return first, sound


async def listen(port: int, sound: bytes, real_time: bool = True) -> tuple[float, str]:
    """Seconds from the end of the sound to the text, and the text."""
    async with AsyncTcpClient("127.0.0.1", port) as client:
        await client.write_event(AudioStart(rate=RATE, width=2, channels=1).event())
        start = time.monotonic()
        for at in range(0, len(sound), PIECE):
            await client.write_event(
                AudioChunk(rate=RATE, width=2, channels=1, audio=sound[at : at + PIECE]).event()
            )
            if real_time:
                await asyncio.sleep(max(0, start + (at + PIECE) / 2 / RATE - time.monotonic()))
        end = time.monotonic()
        await client.write_event(AudioStop().event())
        while event := await client.read_event():
            if Transcript.is_type(event.type):
                return time.monotonic() - end, Transcript.from_event(event).text
            if Error.is_type(event.type):
                sys.exit(f"Moonshine: {Error.from_event(event).text}")
    sys.exit("Moonshine closed without an answer")


def ask(url: str, model: str, question: str) -> tuple[float, float, str]:
    """Seconds to the first word and to the end of the first sentence, and the answer."""
    request = urllib.request.Request(
        f"{url}/chat/completions",
        json.dumps(
            {
                "model": model,
                "stream": True,
                "max_tokens": 200,
                "messages": [
                    {"role": "system", "content": "Answer out loud in one or two short sentences."},
                    {"role": "user", "content": question},
                ],
            }
        ).encode(),
        {"Content-Type": "application/json"},
    )
    text, first, sentence, start = "", None, None, time.monotonic()
    with urllib.request.urlopen(request, timeout=180) as answer:
        for line in answer:
            if not line.startswith(b"data: {"):
                continue
            choices = json.loads(line[6:]).get("choices") or [{}]
            delta = choices[0].get("delta", {})
            if delta.get("reasoning_content"):
                sys.exit("Qwen4 is thinking first; the bridge should have stopped that")
            if piece := delta.get("content"):
                first = first or time.monotonic() - start
                text += piece
                if sentence is None and re.search(r"[.!?](\s|$)", text):
                    sentence = time.monotonic() - start
    if not text:
        sys.exit("Qwen4 sent no answer")
    return first, sentence or time.monotonic() - start, text.strip()


def wrong_words(heard: str, said: str) -> tuple[int, int]:
    """Words missed, added or changed, and how many were said."""
    a, b = (re.findall(r"[a-z0-9']+", text.lower().replace("’", "'")) for text in (said, heard))
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        last, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (x != y))
    return row[-1], len(a)


def read_wav(path: str) -> bytes:
    with wave.open(path) as wav:
        rate, width, channels = wav.getframerate(), wav.getsampwidth(), wav.getnchannels()
        frames = wav.readframes(wav.getnframes())
    to_mono = AudioChunkConverter(rate=RATE, width=2, channels=1)
    return to_mono.convert(AudioChunk(rate=rate, width=width, channels=channels, audio=frames)).audio


async def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--stt-port", type=int, default=10300)
    parser.add_argument("--tts-port", type=int, default=10200)
    parser.add_argument("--llm-url", default="http://127.0.0.1:8092/v1")
    parser.add_argument("--llm-model", default="qwen4-35b-a3b-ista-iq2s")
    parser.add_argument("--question", default="How far away is the moon?")
    parser.add_argument("--no-brain", action="store_true")
    parser.add_argument("--wav", action="append", default=[])
    parser.add_argument("--expect", action="append", default=[], help="what a --wav really says")
    parser.add_argument("--max-wrong", type=float, help="fail over this share of wrong words")
    args = parser.parse_args()
    bad = False

    def compare(heard: str, said: str) -> None:
        nonlocal bad
        wrong, total = wrong_words(heard, said)
        print(f"  wrong words:     {wrong} of {total} ({wrong / total:.1%})")
        bad |= args.max_wrong is not None and wrong / total > args.max_wrong

    for number, path in enumerate(args.wav):
        sound = read_wav(path)
        wait, heard = await listen(args.stt_port, sound)
        print(f"{path.rsplit('/', 1)[-1]}, {len(sound) / 2 / RATE:.1f} s")
        print(f"  heard:           {heard}")
        print(f"  text after:      {wait:.2f} s")
        if number < len(args.expect):
            compare(heard, args.expect[number])

    to_sound, sound = await say(args.tts_port, args.question)
    print(f"Said:              {args.question}")
    print(f"  first sound:     {to_sound:.2f} s")
    to_text, heard = await listen(args.stt_port, sound)
    print(f"Heard:             {heard}")
    print(f"  text after:      {to_text:.2f} s")
    compare(heard, args.question)
    if not args.no_brain:
        first, sentence, answer = ask(args.llm_url, args.llm_model, heard)
        print(f"Answered:          {answer}")
        print(f"  first word:      {first:.2f} s")
        print(f"  first sentence:  {sentence:.2f} s")
        to_sound, _ = await say(args.tts_port, re.split(r"(?<=[.!?])\s", answer)[0])
        print(f"  first sound:     {to_sound:.2f} s")
        print(f"From the end of your question to the first sound: {to_text + sentence + to_sound:.2f} s")
    if bad:
        sys.exit("too many wrong words")


if __name__ == "__main__":
    asyncio.run(main())
