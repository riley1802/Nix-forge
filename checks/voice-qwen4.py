"""Stands in for Qwen4 in checks/voice.nix: a fixed answer, and a note of how it was asked."""

import asyncio
import json

from aiohttp import web

MODEL = "qwen4-35b-a3b-ista-iq2s"


def chunk(delta: dict, done: str | None = None) -> bytes:
    choice = {"index": 0, "delta": delta, "finish_reason": done}
    body = {"id": "1", "object": "chat.completion.chunk", "created": 0, "model": MODEL, "choices": [choice]}
    return f"data: {json.dumps(body)}\n\n".encode()


async def models(request: web.Request) -> web.Response:
    entry = {"id": MODEL, "object": "model", "created": 0, "owned_by": "test"}
    return web.json_response({"object": "list", "data": [entry]})


async def chat(request: web.Request) -> web.StreamResponse:
    body = await request.json()
    good = body.get("reasoning_effort") == "none" and request.headers.get("Authorization") == "Bearer test-key"
    print("good" if good else "BAD", flush=True)
    if not body.get("stream"):
        message = {"role": "assistant", "content": "Paris."}
        choice = {"index": 0, "message": message, "finish_reason": "stop"}
        return web.json_response(
            {"id": "1", "object": "chat.completion", "created": 0, "model": MODEL, "choices": [choice]}
        )
    reply = web.StreamResponse(headers={"Content-Type": "text/event-stream"})
    await reply.prepare(request)
    for word in ("About", " two", " hundred", " thousand", " miles.", " That's", " far."):
        await reply.write(chunk({"role": "assistant", "content": word}))
        await asyncio.sleep(0.02)
    await reply.write(chunk({}, "stop") + b"data: [DONE]\n\n")
    return reply


app = web.Application()
app.add_routes([web.get("/v1/models", models), web.post("/v1/chat/completions", chat)])
web.run_app(app, host="127.0.0.1", port=8090, print=None)
