"""Runs one task in the night copy of OpenHands and waits for it to end.

Exit 0: finished. Exit 55: out of time, the conversation is paused.
Exit 1: anything else. Prints the conversation id and last status as JSON.
"""

import argparse
import json
import pathlib
import signal
import sys
import time
import urllib.error
import urllib.request

import saferead

# PolyStrata's reply to a full context, which OpenHands does not recognise.
FULL = "exceeds the context window"
CONDENSE_ROUNDS = 3
# Phone tools that wipe or reach beyond the test devices, hidden from the agent.
# phone-gate.py on the desktop refuses them as well.
PHONE_BLOCKED = (
    "mobile_uninstall_app",
    "mobile_clear_app_data",
    "mobile_login_to_cloud_provider",
    "mobile_allocate_remote_device",
    "mobile_list_remote_devices",
    "mobile_release_remote_device",
    "mobile_batch_commands",
    "get_more_tools",
)
# Polls in a row the server may fail to answer.
LOST = 6
STOPPED = ("error", "stuck", "paused", "waiting_for_confirmation", "deleting")


def llm_settings(model, base_url, api_key, usage_id):
    return {
        "model": model,
        "base_url": base_url,
        "api_key": api_key,
        "usage_id": usage_id,
        # A long reply or a re-read of a big history takes minutes.
        "timeout": 1800,
        # Riley's pick: summarise old history before this, well under the
        # model's 262,144.
        "max_input_tokens": 200000,
        # The repetition guard carried over from the Qwen Code nights.
        "litellm_extra_body": {"repetition_penalty": 1.05, "penalty_last_n": 64},
    }


def add_phone_tools(body, host):
    """mobile-mcp, run on the desktop and spoken to over ssh."""
    body["agent"]["mcp_config"] = {"mobile": {"command": "ssh", "args": [host, "mobile"]}}
    body["agent"]["filter_tools_regex"] = f"^(?!(?:{'|'.join(PHONE_BLOCKED)})$).*"


def conversation(model, base_url, api_key, workdir, prompt):
    return {
        "agent": {
            "kind": "Agent",
            "llm": llm_settings(model, base_url, api_key, "agent"),
            "tools": [
                # Wait out 10 minutes of silence from a command (a build).
                {"name": "terminal", "params": {"no_change_timeout_seconds": 600}},
                {"name": "file_editor"},
            ],
            "condenser": {
                "kind": "LLMSummarizingCondenser",
                "llm": llm_settings(model, base_url, api_key, "condenser"),
                "max_tokens": 200000,
            },
            # Without this the skills in ~/.agents/skills (riley-core.md, the
            # overnight-agent and planning skills, the container note) are not
            # loaded: the API leaves it off, only the web page turns it on.
            "agent_context": {"load_user_skills": True, "load_project_skills": True},
        },
        "workspace": {"working_dir": workdir},
        "confirmation_policy": {"kind": "NeverConfirm"},
        "initial_message": {
            "role": "user",
            "content": [{"type": "text", "text": prompt}],
            "run": True,
        },
        "autotitle": False,
    }


class Server:
    def __init__(self, url, key):
        self.api = url + "/api/conversations"
        self.key = key

    def call(self, path="", body=None, post=False):
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(
            self.api + path,
            data=data if data is not None else (b"{}" if post else None),
            headers={"X-Session-API-Key": self.key, "Content-Type": "application/json"},
        )
        # Condensing sends the whole history to the model: give it minutes.
        with urllib.request.urlopen(request, timeout=1800 if post else 60) as reply:
            return json.loads(reply.read() or b"null")

    def newest_error(self, chat):
        events = self.call(
            f"/{chat}/events/search?sort_order=TIMESTAMP_DESC&limit=50"
        )["items"]
        for event in events:
            if event.get("kind") == "ConversationErrorEvent":
                return event.get("detail", "")
        return ""


def result_written(path):
    try:
        text = saferead.read(str(path.parent.parent), f"{path.parent.name}/{path.name}")
    except OSError:
        return False
    return any(line.startswith("status:") for line in text.splitlines())


def watch(server, chat, budget, grace, result, poll):
    """Returns (exit code, last status)."""
    start = time.monotonic()
    written = None
    rounds = lost = 0
    status = "unknown"
    while True:
        try:
            status = server.call(f"/{chat}")["execution_status"]
            lost = 0
            if status == "finished":
                return 0, status
            if (
                status == "error"
                and rounds < CONDENSE_ROUNDS
                and FULL in server.newest_error(chat)
            ):
                rounds += 1
                print(f"context full: condensing ({rounds}/{CONDENSE_ROUNDS})", file=sys.stderr)
                server.call(f"/{chat}/condense", post=True)
                server.call(f"/{chat}/run", post=True)
            elif status in STOPPED:
                return 1, status
        except (urllib.error.URLError, ConnectionError, TimeoutError, ValueError) as error:
            lost += 1
            print(f"the server did not answer: {error}", file=sys.stderr)
            if lost >= LOST:
                return 1, "unreachable"
        now = time.monotonic()
        if result_written(result):
            written = written or now
        if now - start >= budget:
            pause(server, chat)
            return 55, "out of time"
        if written is not None and now - written >= grace:
            print("result written but still running: pausing", file=sys.stderr)
            pause(server, chat)
            return 0, status
        time.sleep(poll)


def pause(server, chat):
    try:
        server.call(f"/{chat}/pause", post=True)
    except (urllib.error.URLError, ConnectionError, TimeoutError, ValueError) as error:
        print(f"could not pause {chat}: {error}", file=sys.stderr)


def main():
    args = argparse.ArgumentParser(description=__doc__)
    for name in ("url", "model", "base-url", "workdir"):
        args.add_argument(f"--{name}", required=True)
    for name in ("key-file", "llm-key-file", "prompt-file", "result"):
        args.add_argument(f"--{name}", required=True, type=pathlib.Path)
    args.add_argument("--budget", required=True, type=float)
    args.add_argument("--grace", required=True, type=float)
    args.add_argument("--poll", default=10, type=float)
    args.add_argument("--phone-host")
    opts = args.parse_args()

    server = Server(opts.url, opts.key_file.read_text().strip())
    body = conversation(
        opts.model,
        opts.base_url,
        opts.llm_key_file.read_text().strip(),
        opts.workdir,
        opts.prompt_file.read_text(),
    )
    if opts.phone_host:
        add_phone_tools(body, opts.phone_host)
    try:
        chat = server.call("", body)["id"]
    except (urllib.error.URLError, ConnectionError, TimeoutError) as error:
        sys.exit(f"could not start a conversation: {error}")

    def stop(*_):
        pause(server, chat)
        sys.exit(1)

    signal.signal(signal.SIGTERM, stop)
    code, status = watch(server, chat, opts.budget, opts.grace, opts.result, opts.poll)
    print(json.dumps({"id": chat, "status": status}))
    sys.exit(code)


if __name__ == "__main__":
    main()
