"""Points the OpenHands day copy at Riley's model, makes it run actions without
asking, and gives it the phone tools.

Run by openhands-day-configure.service whenever the day container starts.
These settings belong to Nix: a change made to them in the web page lasts until
the next start. It exits non-zero unless the server shows them afterwards.

No prompts is safe only because of the container's walls (openhands.nix:
user namespaces, the network wall, and only the doors listed in the guide).
Never ship one without the other.
"""

import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

# How long the server may take to answer after its container starts.
WAIT = 300

# The one MCP server this script owns, named so it cannot be mistaken for one
# Riley adds on the page (the night copy's is called "mobile"). It is added,
# updated and removed by this exact name and no other entry is ever touched.
PHONE_SERVER = "nixforge-phone"


def wanted(model, base_url, api_key, phone_host=None):
    return {
        "agent_settings_diff": {
            "llm": {
                "model": model,
                "base_url": base_url,
                "api_key": api_key,
                # A long reply or a re-read of a big history takes minutes.
                "timeout": 1800,
                # Riley's pick: summarise old history before this, well under
                # the model's 262,144.
                "max_input_tokens": 200000,
            },
            "tools": [
                # Wait out 10 minutes of silence from a command (a build).
                {"name": "terminal", "params": {"no_change_timeout_seconds": 600}},
                {"name": "file_editor"},
            ],
        },
        # Never asks (Riley's pick, Dec 14 2026). What limits the agent is its
        # container, not a prompt.
        "conversation_settings_diff": {
            "confirmation_mode": False,
            "security_analyzer": "none",
        },
        # Otherwise the web page asks, with "send usage data" already ticked.
        "misc_settings_diff": {
            "telemetry": {"consent": "denied"},
            "app_preferences": {"user_consents_to_analytics": False},
        },
        # The night copy's phone tools, the same way: mobile-mcp runs on the
        # desktop and is spoken to over ssh. The phone gate on the desktop is
        # what limits them (phone-gate.py), so the tool list is not filtered here.
        "mcp_servers": (
            {PHONE_SERVER: {"transport": "stdio", "command": "ssh", "args": [phone_host, "mobile"]}}
            if phone_host
            else {}
        ),
    }


def differences(settings, want):
    agent = want["agent_settings_diff"]
    llm = settings["agent_settings"]["llm"]
    found = [
        f"llm {name}"
        for name in ("model", "base_url", "timeout", "max_input_tokens")
        if llm.get(name) != agent["llm"][name]
    ]
    tools = {t["name"]: t.get("params") or {} for t in settings["agent_settings"]["tools"]}
    if tools != {t["name"]: t.get("params", {}) for t in agent["tools"]}:
        found.append("tools")
    for name, value in want["conversation_settings_diff"].items():
        if settings["conversation_settings"].get(name) != value:
            found.append(name)
    # Only our own entry is compared; any other server is Riley's.
    have = (settings["agent_settings"].get("mcp_config") or {}).get(PHONE_SERVER)
    wanted_phone = want["mcp_servers"].get(PHONE_SERVER)
    if wanted_phone is None and have is not None:
        found.append("phone tools")
    elif wanted_phone is not None and (
        have is None or any(have.get(k) != v for k, v in wanted_phone.items())
    ):
        found.append("phone tools")
    misc = settings.get("misc_settings", {})
    consent = misc.get("telemetry", {}).get("consent")
    asked = misc.get("app_preferences", {}).get("user_consents_to_analytics")
    if consent != "denied" or asked is not False:
        found.append("usage-data refusal")
    return found


def request(url, key, body=None, method=None, allow=()):
    """The answer as JSON. A status in `allow` (an HTTP error that is expected)
    gives None instead of raising."""
    call = urllib.request.Request(
        url,
        data=None if body is None else json.dumps(body).encode(),
        headers={"X-Session-API-Key": key, "Content-Type": "application/json"},
        method=method or ("GET" if body is None else "PATCH"),
    )
    try:
        with urllib.request.urlopen(call, timeout=60) as reply:
            return json.loads(reply.read())
    except urllib.error.HTTPError as error:
        if error.code in allow:
            return None
        raise


def save_model_profile(api, key, llm):
    """The web page chats with its saved model profile "default", not the
    settings. It copies the settings into that profile the first time it is
    opened, so a page opened before openhands-keys ran holds the factory model.
    """
    profile = {"llm": llm, "include_secrets": True}
    request(f"{api}/profiles/default", key, profile, "POST")
    request(f"{api}/profiles/default/activate", key, {}, "POST")
    # Makes the page's matching agent entry now, so its first load finds both.
    request(f"{api}/agent-profiles", key)


def save_phone_tools(api, key, servers):
    """Adds the phone tools' MCP server, or updates it, or removes it when the
    phone tools are off. Only PHONE_SERVER is Nix's: no other name is ever added,
    changed or removed, so a server Riley made on the page stays as he made it."""
    url = f"{api}/settings/mcp/{PHONE_SERVER}"
    if servers.get(PHONE_SERVER):
        if request(url, key, servers[PHONE_SERVER], "POST", allow=(409,)) is None:
            request(url, key, servers[PHONE_SERVER], "PATCH")
    else:
        request(url, key, None, "DELETE", allow=(404,))


def main():
    api = os.environ["OPENHANDS_URL"] + "/api"
    url = api + "/settings"
    key = os.environ["LOCAL_BACKEND_API_KEY"]
    llm_key = pathlib.Path(os.environ["MODEL_KEY_FILE"]).read_text().strip()
    want = wanted(os.environ["MODEL"], os.environ["MODEL_BASE_URL"], llm_key, os.environ.get("PHONE_HOST"))

    deadline = time.monotonic() + WAIT
    while True:
        try:
            request(url, key)
            break
        except (urllib.error.URLError, ConnectionError, TimeoutError) as error:
            if time.monotonic() > deadline:
                sys.exit(f"the day server did not answer: {error}")
            time.sleep(5)

    request(url, key, {k: v for k, v in want.items() if k.endswith("_diff")})
    save_phone_tools(api, key, want["mcp_servers"])
    save_model_profile(api, key, want["agent_settings_diff"]["llm"])
    wrong = differences(request(url, key), want)
    if wrong:
        sys.exit("these settings did not save: " + ", ".join(wrong))
    phone = "phone tools on" if want["mcp_servers"] else "no phone tools"
    print(f"day copy set: model saved, never asks before an action, {phone}")


if __name__ == "__main__":
    main()
