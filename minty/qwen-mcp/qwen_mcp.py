"""Qwen on Minty as an MCP server, for Claude's custom connector.

Claude (claude.ai and Claude Duet) reaches it over Tailscale Funnel at
https://rileys-minty.taile9f484.ts.net:8443/mcp. Every call needs a sign-in
with GitHub, and only the GitHub account ids in QWEN_MCP_ALLOWED_GITHUB_IDS
get past it (everyone else gets 401 on every call).

Tools:
  ask_qwen      one question to Qwen4 (coding) or Qwen3.6 (prose) on PolyStrata
  qwen_code     Qwen Code, read-only (plan mode), in one of the allowed folders
  minty_status  PolyStrata's models and the GPU, so a caller knows what's busy

Settings come from the environment (see qwen-mcp.env.example); secrets from
files in QWEN_MCP_CONF (default ~/.config/qwen-mcp).
"""

from __future__ import annotations

import asyncio
import json
import os
import shutil
from pathlib import Path
from typing import Annotated, Literal

import httpx2 as httpx  # the HTTP client FastMCP itself ships
from fastmcp import FastMCP
from fastmcp.server.auth.auth import AccessToken
from fastmcp.server.auth.providers.github import GitHubProvider
from pydantic import Field

HOME = Path.home()
CONF = Path(os.environ.get("QWEN_MCP_CONF", HOME / ".config/qwen-mcp"))

PUBLIC_URL = os.environ.get(
    "QWEN_MCP_PUBLIC_URL", "https://rileys-minty.taile9f484.ts.net:8443"
).rstrip("/")
LISTEN_PORT = int(os.environ.get("QWEN_MCP_PORT", "8096"))
POLYSTRATA_URL = os.environ.get("QWEN_MCP_POLYSTRATA_URL", "http://127.0.0.1:8090").rstrip("/")
MODELS = {
    "coding": os.environ.get("QWEN_MCP_CODING_MODEL", "qwen4-35b-a3b-ista-iq3xxs-q8t"),
    "prose": os.environ.get("QWEN_MCP_PROSE_MODEL", "qwen3.6-35b-a3b-ud-q3_k_m"),
}
# Folders Qwen Code may read, separated by ":". The first is the default.
WORKSPACES = [
    Path(os.path.expanduser(p)).resolve()
    for p in os.environ.get("QWEN_MCP_WORKSPACES", str(HOME / "Nix-forge")).split(":")
    if p.strip()
]
MAX_CODE_MINUTES = int(os.environ.get("QWEN_MCP_MAX_CODE_MINUTES", "8"))


def read_secret(name: str) -> str:
    path = CONF / name
    value = path.read_text().strip()
    if not value:
        raise SystemExit(f"qwen-mcp: {path} is empty")
    return value


def allowed_ids() -> set[str]:
    ids = {i.strip() for i in os.environ.get("QWEN_MCP_ALLOWED_GITHUB_IDS", "").split(",") if i.strip()}
    if not ids:
        raise SystemExit("qwen-mcp: QWEN_MCP_ALLOWED_GITHUB_IDS is empty; refusing to start open")
    return ids


class OneUserGitHub(GitHubProvider):
    """GitHub sign-in that lets only the listed GitHub account ids through.

    The check runs on every request, after GitHub has confirmed the token.
    It uses the numeric account id, not the login name, because a login can
    be renamed and then taken by someone else.
    """

    def __init__(self, *, allowed: set[str], **kwargs):
        super().__init__(**kwargs)
        self._allowed = frozenset(allowed)

    async def load_access_token(self, token: str) -> AccessToken | None:
        result = await super().load_access_token(token)
        if result is None:
            return None
        # lock-test.sh puts a "lock-test" file in the settings folder: while it
        # is there, even the allowed accounts are refused, so a real sign-in
        # with your own account can prove the lock works.
        testing = (CONF / "lock-test").exists()
        if testing or str(result.claims.get("sub")) not in self._allowed:
            print(
                f"qwen-mcp: refused GitHub account {result.claims.get('login')!r} "
                f"(id {result.claims.get('sub')})" + (" [lock test]" if testing else ""),
                flush=True,
            )
            return None
        return result


def build_auth() -> OneUserGitHub:
    return OneUserGitHub(
        allowed=allowed_ids(),
        client_id=read_secret("github-client-id"),
        client_secret=read_secret("github-client-secret"),
        base_url=PUBLIC_URL,
        # Reading the profile is all the sign-in needs (the default, "user",
        # could also change it).
        required_scopes=["read:user"],
        # Only Claude's own web callback may receive a sign-in.
        allowed_client_redirect_uris=["https://claude.ai/api/mcp/auth_callback"],
        jwt_signing_key=read_secret("jwt-signing-key"),
    )


def polystrata_key() -> str:
    return (HOME / ".config/polystrata/api-key").read_text().strip()


def pick_folder(folder: str | None) -> Path:
    if not folder:
        return WORKSPACES[0]
    path = Path(os.path.expanduser(folder))
    if not path.is_absolute():
        path = WORKSPACES[0] / path
    path = path.resolve()
    for root in WORKSPACES:
        if path == root or root in path.parents:
            if not path.is_dir():
                raise ValueError(f"{path} is not a folder")
            return path
    allowed = ", ".join(str(w) for w in WORKSPACES)
    raise ValueError(f"{path} is outside the allowed folders ({allowed})")


def qwen_env() -> dict[str, str]:
    env = dict(os.environ)
    try:
        env.setdefault("POLYSTRATA_API_KEY", polystrata_key())
    except OSError:
        pass
    return env


def make_server(auth=None) -> FastMCP:
    mcp = FastMCP(
        name="Qwen on Minty",
        instructions=(
            "Local models on Riley's Minty laptop. Use ask_qwen for a quick answer "
            "from Qwen4 (coding) or Qwen3.6 (prose). Use qwen_code when the answer "
            "needs Riley's files read (read-only). Minty may be asleep or busy with "
            "a game; minty_status says which. Only one model is loaded at a time, "
            "so switching between coding and prose costs 7 to 14 s."
        ),
        auth=auth,
    )

    @mcp.tool
    async def ask_qwen(
        prompt: Annotated[str, Field(description="The question or task, with any text it needs")],
        model: Annotated[
            Literal["coding", "prose"],
            Field(description="coding = Qwen4 (code, config, developer work); prose = Qwen3.6 (text a person reads)"),
        ] = "coding",
        system: Annotated[str | None, Field(description="Optional system prompt")] = None,
        max_tokens: Annotated[int, Field(ge=16, le=8192, description="Answer length cap")] = 2048,
    ) -> str:
        """Ask Qwen4 or Qwen3.6 on Minty one question and get its answer."""
        messages = []
        if system:
            messages.append({"role": "system", "content": system})
        messages.append({"role": "user", "content": prompt})
        body = {"model": MODELS[model], "messages": messages, "max_tokens": max_tokens}
        async with httpx.AsyncClient(timeout=httpx.Timeout(300, connect=10)) as client:
            r = await client.post(
                f"{POLYSTRATA_URL}/v1/chat/completions",
                headers={"Authorization": f"Bearer {polystrata_key()}"},
                json=body,
            )
        if r.status_code != 200:
            raise RuntimeError(f"PolyStrata answered {r.status_code}: {r.text[:500]}")
        data = r.json()
        choice = data["choices"][0]
        text = (choice.get("message") or {}).get("content") or ""
        usage = data.get("usage") or {}
        footer = (
            f"\n\n[{MODELS[model]}, finish: {choice.get('finish_reason')}, "
            f"tokens in/out: {usage.get('prompt_tokens')}/{usage.get('completion_tokens')}]"
        )
        return (text.strip() or "(empty answer)") + footer

    @mcp.tool
    async def qwen_code(
        task: Annotated[str, Field(description="What Qwen Code should find out or explain")],
        folder: Annotated[
            str | None,
            Field(description="Folder to work in; must be inside an allowed folder. Default: the first allowed folder"),
        ] = None,
        max_minutes: Annotated[int, Field(ge=1, le=30, description="Time cap for the run")] = 4,
    ) -> str:
        """Run Qwen Code on Minty read-only (plan mode: it can read and search, never change files or run commands)."""
        cwd = pick_folder(folder)
        minutes = min(max_minutes, MAX_CODE_MINUTES)
        qwen = shutil.which("qwen")
        if not qwen:
            raise RuntimeError("qwen (Qwen Code) is not on PATH for the service")
        args = [
            qwen, "-p", task,
            "--approval-mode", "plan",
            "--output-format", "json",
            "--max-wall-time", f"{minutes}m",
            "--max-tool-calls", "40",
        ]
        proc = await asyncio.create_subprocess_exec(
            *args, cwd=str(cwd), env=qwen_env(),
            stdin=asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
        )
        try:
            out, err = await asyncio.wait_for(proc.communicate(), timeout=minutes * 60 + 30)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.wait()
            raise RuntimeError(f"Qwen Code ran past {minutes} min and was stopped")
        result = None
        try:
            for item in json.loads(out.decode() or "[]"):
                if item.get("type") == "result":
                    result = item
        except json.JSONDecodeError:
            pass
        if result is None:
            tail = (err.decode() or out.decode())[-800:]
            raise RuntimeError(f"Qwen Code exited {proc.returncode} without a result: {tail}")
        text = result.get("result") or "(no text)"
        status = "error" if result.get("is_error") else "ok"
        return f"{text}\n\n[Qwen Code in {cwd}, {status}, exit {proc.returncode}, {result.get('duration_ms')} ms]"

    @mcp.tool
    async def minty_status() -> str:
        """What PolyStrata serves right now and how busy Minty's GPU is."""
        lines = []
        try:
            async with httpx.AsyncClient(timeout=5) as client:
                r = await client.get(
                    f"{POLYSTRATA_URL}/v1/models",
                    headers={"Authorization": f"Bearer {polystrata_key()}"},
                )
            names = [m.get("id") for m in r.json().get("data", [])] if r.status_code == 200 else []
            lines.append(f"PolyStrata: {r.status_code}, {len(names)} model names")
        except Exception as e:  # noqa: BLE001 (report anything as text)
            lines.append(f"PolyStrata: not answering ({type(e).__name__})")
        smi = shutil.which("nvidia-smi")
        if smi:
            proc = await asyncio.create_subprocess_exec(
                smi, "--query-gpu=utilization.gpu,memory.used,memory.total", "--format=csv,noheader",
                stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
            )
            out, _ = await proc.communicate()
            lines.append(f"GPU (use, memory used, total): {out.decode().strip()}")
            proc = await asyncio.create_subprocess_exec(
                smi, "--query-compute-apps=process_name,used_memory", "--format=csv,noheader",
                stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
            )
            out, _ = await proc.communicate()
            apps = [ln.strip() for ln in out.decode().splitlines() if ln.strip()]
            lines.append("GPU programs: " + ("; ".join(apps) if apps else "none"))
        lines.append("Allowed folders for qwen_code: " + ", ".join(str(w) for w in WORKSPACES))
        return "\n".join(lines)

    return mcp


def main() -> None:
    mcp = make_server(build_auth())
    # Loopback only: Tailscale Funnel is the only way in from outside.
    mcp.run(transport="http", host="127.0.0.1", port=LISTEN_PORT, path="/mcp")


if __name__ == "__main__":
    main()
