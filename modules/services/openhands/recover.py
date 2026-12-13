"""Resumes a day chat that stopped because Qwen4's context filled up.

OpenHands does not recognise PolyStrata's "request exceeds the context window"
reply, so the chat ends in an error. This condenses its history and runs it
again, at most three times per chat. Approval stays on, so a resumed chat still
asks before it acts. Run by openhands-day-recover.timer.
"""

import json
import os
import pathlib
import urllib.error
import urllib.request

FULL = "exceeds the context window"
TRIES = 3


def request(url, key, method="GET"):
    call = urllib.request.Request(
        url,
        data=b"{}" if method == "POST" else None,
        headers={"X-Session-API-Key": key, "Content-Type": "application/json"},
        method=method,
    )
    # Condensing sends the whole history to the model, which can take minutes.
    with urllib.request.urlopen(call, timeout=1800) as reply:
        return json.loads(reply.read() or b"null")


def newest_error(base, key, chat):
    events = request(
        f"{base}/api/conversations/{chat}/events/search"
        "?sort_order=TIMESTAMP_DESC&limit=50",
        key,
    )["items"]
    for event in events:
        if event.get("kind") == "ConversationErrorEvent":
            return event.get("detail", "")
    return ""


def sweep(base, key, state):
    try:
        chats = request(
            f"{base}/api/conversations/search?status=error&limit=100", key
        )["items"]
    except urllib.error.URLError as error:
        if isinstance(error, urllib.error.HTTPError):
            raise
        return  # the server is down or restarting; look again in a minute
    counts = json.loads(state.read_text()) if state.exists() else {}
    for chat in (item["id"] for item in chats):
        used = counts.get(chat, 0)
        if used >= TRIES or FULL not in newest_error(base, key, chat):
            continue
        counts[chat] = used + 1
        state.write_text(json.dumps(counts))
        # <5> is "notice": the unit drops the quieter lines.
        print(f"<5>context full: condensing and resuming {chat} ({used + 1}/{TRIES})")
        try:
            for action in ("condense", "run"):
                request(f"{base}/api/conversations/{chat}/{action}", key, "POST")
        except urllib.error.URLError as error:
            print(f"<4>could not resume {chat}: {error}")


if __name__ == "__main__":
    sweep(
        os.environ["OPENHANDS_URL"],
        os.environ["LOCAL_BACKEND_API_KEY"],
        pathlib.Path(os.environ["STATE_DIRECTORY"]) / "counts.json",
    )
