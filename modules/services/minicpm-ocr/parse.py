#!/usr/bin/env python3
"""Loopback HTTP front for minicpmvocr layout+parse. Stdlib only."""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import traceback
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from uuid import uuid4


class Handler(BaseHTTPRequestHandler):
    work_dir: Path
    recognition_port: int
    cli: list[str]

    def log_message(self, fmt: str, *args: object) -> None:
        # Avoid logging request bodies or parse output.
        if self.command == "POST" and self.path == "/v1/parse":
            return
        super().log_message(fmt, *args)

    def do_GET(self) -> None:  # noqa: N802
        if self.path != "/health":
            self.send_error(404)
            return
        body = json.dumps({"status": "ok"}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self) -> None:  # noqa: N802
        if self.path != "/v1/parse":
            self.send_error(404)
            return
        name = self.headers.get("X-Filename", "").strip()
        if not name or "/" in name or "\\" in name or name in (".", ".."):
            self.send_error(400, "X-Filename must be a basename without slashes")
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self.send_error(400, "bad Content-Length")
            return
        if length <= 0 or length > 100 * 1024 * 1024:
            self.send_error(400, "body too large or empty")
            return
        raw = self.rfile.read(length)
        stem = f"{uuid4().hex}-{name}"
        inp = self.work_dir / stem
        out = self.work_dir / f"{stem}.md"
        try:
            inp.write_bytes(raw)
            cmd = list(self.cli) + self._parse_args(inp, out)
            proc = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                cwd=self.work_dir,
                env={**os.environ},
            )
            if proc.returncode != 0:
                tail = "\n".join(
                    (proc.stderr or "").splitlines()[-20:]
                    + (proc.stdout or "").splitlines()[-20:]
                ).strip()
                body = json.dumps({"error": tail or f"exit {proc.returncode}"}).encode()
                self.send_response(502)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            text = out.read_text(encoding="utf-8", errors="replace")
            body = json.dumps({"markdown": text}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        finally:
            for p in (inp, out):
                try:
                    p.unlink(missing_ok=True)
                except OSError:
                    pass

    def _parse_args(self, inp: Path, out: Path) -> list[str]:
        server = f"http://127.0.0.1:{self.recognition_port}"
        # No input.limit: their docs use limit=1 only for a one-page smoke test.
        # Omitting it parses the whole file. limit=0 was not verified and may mean no pages.
        set_flags = [
            "engine.max_model_len=8192",
            "pipeline.queue_mode=serial",
            "pipeline.overlap_layout=false",
        ]
        args: list[str] = [
            "parse",
            "--backend",
            "llamacpp",
            "--server-url",
            server,
            "--model",
            "minicpm-ocr",
            "--device",
            "cpu",
            "--workers",
            "1",
        ]
        for flag in set_flags:
            args.extend(["--set", flag])
        args.extend(["--input", str(inp), "--output", str(out)])
        return args


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--recognition-port", type=int, required=True)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument(
        "--minicpmvocr",
        default="minicpmvocr",
        help="path to the minicpmvocr CLI",
    )
    args = parser.parse_args()
    args.work_dir.mkdir(parents=True, exist_ok=True)

    handler_cls = type(
        "BoundHandler",
        (Handler,),
        {
            "work_dir": args.work_dir.resolve(),
            "recognition_port": args.recognition_port,
            "cli": [args.minicpmvocr],
        },
    )

    server = HTTPServer((args.host, args.port), handler_cls)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    try:
        main()
    except Exception:  # pragma: no cover
        traceback.print_exc()
        sys.exit(1)