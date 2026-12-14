"""Points the OpenHands day copy at Riley's model and makes it ask before
risky actions.

Run by openhands-day-configure.service whenever the day container starts.
These settings belong to Nix: a change made to them in the web page lasts until
the next start. It exits non-zero unless the server shows them afterwards.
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


def wanted(model, base_url, api_key):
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
        # The model rates each action; only a high-risk (or unrated) one waits
        # for Riley. His pick: asking every time took too much attention.
        "conversation_settings_diff": {
            "confirmation_mode": True,
            "security_analyzer": "llm",
        },
        # Otherwise the web page asks, with "send usage data" already ticked.
        "misc_settings_diff": {
            "telemetry": {"consent": "denied"},
            "app_preferences": {"user_consents_to_analytics": False},
        },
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
    misc = settings.get("misc_settings", {})
    consent = misc.get("telemetry", {}).get("consent")
    asked = misc.get("app_preferences", {}).get("user_consents_to_analytics")
    if consent != "denied" or asked is not False:
        found.append("usage-data refusal")
    return found


def request(url, key, body=None, method=None):
    call = urllib.request.Request(
        url,
        data=None if body is None else json.dumps(body).encode(),
        headers={"X-Session-API-Key": key, "Content-Type": "application/json"},
        method=method or ("GET" if body is None else "PATCH"),
    )
    with urllib.request.urlopen(call, timeout=60) as reply:
        return json.loads(reply.read())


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


def main():
    api = os.environ["OPENHANDS_URL"] + "/api"
    url = api + "/settings"
    key = os.environ["LOCAL_BACKEND_API_KEY"]
    llm_key = pathlib.Path(os.environ["MODEL_KEY_FILE"]).read_text().strip()
    want = wanted(os.environ["MODEL"], os.environ["MODEL_BASE_URL"], llm_key)

    deadline = time.monotonic() + WAIT
    while True:
        try:
            request(url, key)
            break
        except (urllib.error.URLError, ConnectionError, TimeoutError) as error:
            if time.monotonic() > deadline:
                sys.exit(f"the day server did not answer: {error}")
            time.sleep(5)

    request(url, key, want)
    save_model_profile(api, key, want["agent_settings_diff"]["llm"])
    wrong = differences(request(url, key), want)
    if wrong:
        sys.exit("these settings did not save: " + ", ".join(wrong))
    print("day copy set: model saved, asks before risky actions")


if __name__ == "__main__":
    main()
