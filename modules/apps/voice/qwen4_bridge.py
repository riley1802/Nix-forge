"""The voice assistant's way to this desktop's Qwen4.

Home Assistant can't tell Qwen4 to answer without thinking first, and a spoken
answer can't wait for it. This passes chat requests on to Qwen4 with thinking
turned off for them alone; everyone else who uses Qwen4 sees no change. It also
holds Qwen4's key, so Home Assistant doesn't need it. Nothing is logged but
errors, and never what was said.
"""

import argparse
import json
import logging
import os
from pathlib import Path

import aiohttp
from aiohttp import web

LOG = logging.getLogger("qwen4-bridge")


class Bridge:
    def __init__(self, target: str, key: str) -> None:
        self.target = target.rstrip("/")
        self.headers = {"Authorization": f"Bearer {key}"}

    async def session(self, app: web.Application):
        # The first answer after a while waits for Qwen4 to load.
        timeout = aiohttp.ClientTimeout(total=None, sock_connect=5, sock_read=120)
        async with aiohttp.ClientSession(headers=self.headers, timeout=timeout) as self.http:
            yield

    async def health(self, _request: web.Request) -> web.Response:
        return web.Response(text="ok")

    async def models(self, request: web.Request) -> web.StreamResponse:
        return await self.send(request, "GET", "/v1/models")

    async def chat(self, request: web.Request) -> web.StreamResponse:
        if "Origin" in request.headers:  # Only browsers send it: no web page gets in.
            return web.json_response({"error": {"message": "not for browsers"}}, status=403)
        try:
            body = await request.json()
        except ValueError:
            body = None
        if not isinstance(body, dict):
            return web.json_response({"error": {"message": "not a chat request"}}, status=400)
        body["reasoning_effort"] = "none"
        return await self.send(request, "POST", "/v1/chat/completions", body)

    async def send(self, request: web.Request, method: str, path: str, body=None):
        reply = None
        try:
            async with self.http.request(method, self.target + path, json=body) as answer:
                reply = web.StreamResponse(
                    status=answer.status,
                    headers={"Content-Type": answer.headers.get("Content-Type", "application/json")},
                )
                await reply.prepare(request)
                async for piece in answer.content.iter_any():
                    await reply.write(piece)
                await reply.write_eof()
                return reply
        except (aiohttp.ClientError, TimeoutError) as error:
            LOG.error("Qwen4 didn't answer: %s", type(error).__name__)
            if reply is not None and reply.prepared:
                raise  # Too late for an error page: the connection closes instead.
            return web.json_response(
                {"error": {"message": "Qwen4 on this desktop didn't answer"}}, status=502
            )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--target", required=True, help="http://127.0.0.1:PORT of Qwen4")
    args = parser.parse_args()
    logging.basicConfig(level=logging.WARNING, format="%(message)s")

    key = Path(os.environ["CREDENTIALS_DIRECTORY"], "api-key").read_text().strip()
    bridge = Bridge(args.target, key)
    app = web.Application(client_max_size=4 * 1024 * 1024)
    app.cleanup_ctx.append(bridge.session)
    app.add_routes(
        [
            web.get("/health", bridge.health),
            web.get("/v1/models", bridge.models),
            web.post("/v1/chat/completions", bridge.chat),
        ]
    )
    web.run_app(app, host="127.0.0.1", port=args.port, access_log=None, print=None)


if __name__ == "__main__":
    main()
