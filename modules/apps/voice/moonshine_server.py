"""Moonshine speech-to-text for Home Assistant, over the Wyoming protocol.

Each thing said gets a stream of its own, and the audio is worked on while it
arrives, so little is left to do once you stop talking. What was said is never
written down or logged here.
"""

import argparse
import asyncio
import logging
from array import array
from concurrent.futures import ThreadPoolExecutor
from functools import partial

from moonshine_voice.moonshine_api import ModelArch
from moonshine_voice.transcriber import Transcriber
from wyoming.asr import Transcribe, Transcript
from wyoming.audio import AudioChunk, AudioChunkConverter, AudioStart, AudioStop
from wyoming.error import Error
from wyoming.event import Event
from wyoming.info import AsrModel, AsrProgram, Attribution, Describe, Info
from wyoming.server import AsyncEventHandler, AsyncServer

RATE = 16000
# Longer than any question, so a stuck microphone can't fill the memory.
MAX_SECONDS = 120
LOG = logging.getLogger("moonshine")
# The library isn't made for several threads at once: everything goes through one.
ENGINE = ThreadPoolExecutor(max_workers=1)


def service_info(model: str) -> Info:
    maker = Attribution(name="Moonshine AI", url="https://github.com/moonshine-ai/moonshine")
    return Info(
        asr=[
            AsrProgram(
                name="Moonshine",
                description="Local speech-to-text",
                attribution=maker,
                installed=True,
                version=None,
                models=[
                    AsrModel(
                        name=model,
                        description="English",
                        attribution=maker,
                        installed=True,
                        version=None,
                        languages=["en"],
                    )
                ],
            )
        ]
    )


class Handler(AsyncEventHandler):
    """One connection from Home Assistant."""

    def __init__(self, transcriber: Transcriber, info: Info, *args) -> None:
        super().__init__(*args)
        self.transcriber = transcriber
        self.info = info
        self.to_mono = AudioChunkConverter(rate=RATE, width=2, channels=1)
        self.stream = None
        self.seconds = 0.0

    async def engine(self, call, *args):
        return await asyncio.get_running_loop().run_in_executor(ENGINE, call, *args)

    async def handle_event(self, event: Event) -> bool:
        if Describe.is_type(event.type):
            await self.write_event(self.info.event())
            return True
        try:
            if AudioStart.is_type(event.type):
                await self.close_stream()
                self.seconds = 0.0
                self.stream = await self.engine(self.open)
            elif AudioChunk.is_type(event.type) and self.stream is not None:
                chunk = self.to_mono.convert(AudioChunk.from_event(event))
                self.seconds += chunk.samples / RATE
                if self.seconds <= MAX_SECONDS:
                    await self.engine(self.feed, chunk.audio)
            elif AudioStop.is_type(event.type) and self.stream is not None:
                text = await self.engine(self.finish)
                await self.write_event(Transcript(text=text, language="en").event())
                LOG.info("%.1f s of speech done", self.seconds)
                return False
            elif Transcribe.is_type(event.type):
                pass  # English only, whatever it asks for.
        except Exception as error:
            LOG.exception("transcription failed")
            await self.write_event(
                Error(text="Moonshine failed", code=type(error).__name__).event()
            )
            return False
        return True

    async def disconnect(self) -> None:
        await self.close_stream()

    async def close_stream(self) -> None:
        if self.stream is not None:
            stream, self.stream = self.stream, None
            await self.engine(stream.close)

    # These three run on the engine's own thread.
    def open(self):
        stream = self.transcriber.create_stream()
        stream.start()
        return stream

    def feed(self, audio: bytes) -> None:
        self.stream.add_audio([sample / 32768 for sample in array("h", audio)], RATE)

    def finish(self) -> str:
        result = self.stream.stop()
        if result is None:  # The library swallowed an error.
            raise RuntimeError("no transcript")
        return " ".join(line.text.strip() for line in result.lines if line.text.strip())


async def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, help="folder with the model files")
    parser.add_argument("--arch", default="MEDIUM_STREAMING", help="the model's kind")
    parser.add_argument("--uri", required=True, help="tcp://ADDRESS:PORT")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(message)s")

    transcriber = await asyncio.get_running_loop().run_in_executor(
        ENGINE,
        partial(
            Transcriber,
            args.model,
            ModelArch[args.arch],
            options={
                "ort_providers": "CPU",
                "identify_speakers": "false",
                "return_audio_data": "false",
                "log_output_text": "false",
                "log_api_calls": "false",
                "log_ort_run": "false",
            },
        ),
    )
    LOG.info("ready")
    info = service_info(args.arch.lower().replace("_", "-") + "-en")
    await AsyncServer.from_uri(args.uri).run(partial(Handler, transcriber, info))


if __name__ == "__main__":
    asyncio.run(main())
