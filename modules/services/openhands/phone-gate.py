"""What the night copy's phone key runs on the desktop, in front of
android-remote-gate (the first argument).

Every command but `mobile` goes straight to the gate. For `mobile` (the
mobile-mcp server) requests are read here first, and the ones that would wipe or
reach beyond the test devices are refused. The agent holds the key, so a filter
inside its container could be stepped around; this one cannot.
"""

import json
import os
import subprocess
import sys
import threading

BLOCKED = {
    "mobile_uninstall_app",
    "mobile_clear_app_data",
    "mobile_login_to_cloud_provider",
    "mobile_allocate_remote_device",
    "mobile_list_remote_devices",
    "mobile_release_remote_device",
}


def blocked(message):
    if not isinstance(message, dict) or message.get("method") != "tools/call":
        return False
    params = message.get("params")
    name = params.get("name") if isinstance(params, dict) else None
    return not isinstance(name, str) or name in BLOCKED


def main():
    gate = sys.argv[1]
    if os.environ.get("SSH_ORIGINAL_COMMAND", "").split() != ["mobile"]:
        os.execv(gate, [gate])

    server = subprocess.Popen([gate], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    lock = threading.Lock()

    def answer(line):
        with lock:
            sys.stdout.buffer.write(line)
            sys.stdout.buffer.flush()

    def replies():
        for line in server.stdout:
            answer(line)

    reader = threading.Thread(target=replies)
    reader.start()
    try:
        for line in sys.stdin.buffer:
            try:
                message = json.loads(line)
            except ValueError:
                continue
            batch = message if isinstance(message, list) else [message]
            refused = [one for one in batch if blocked(one)]
            for one in refused:
                if "id" in one:
                    error = {"code": -32601, "message": "not allowed on the overnight phone key"}
                    reply = {"jsonrpc": "2.0", "id": one["id"], "error": error}
                    answer((json.dumps(reply) + "\n").encode())
            # A batch with a refused call in it is dropped whole. What is
            # passed on is written out again from what was checked.
            if not refused:
                server.stdin.write((json.dumps(message) + "\n").encode())
                server.stdin.flush()
        server.stdin.close()
    except BrokenPipeError:
        pass
    code = server.wait()
    reader.join()
    sys.exit(code)


if __name__ == "__main__":
    main()
