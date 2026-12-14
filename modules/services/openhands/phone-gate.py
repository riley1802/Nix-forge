"""What the night copy's phone key runs on the desktop, in front of
android-remote-gate (the first argument).

`maestro` is refused: its flows can read any file of the desktop user's. For
`mobile` (the mobile-mcp server) requests are read here first and only the tools
listed below are passed on. Every other command goes to the gate as checked. The
agent holds the key, so a filter inside its container could be stepped around;
this one cannot.
"""

import json
import os
import re
import subprocess
import sys
import threading

# Listed rather than the refused ones: mobile-mcp 1.0.21 has a tool that runs
# other tools by name (mobile_batch_commands), and a newer version may add more.
ALLOWED = {
    "mobile_" + name
    for name in (
        "list_available_devices list_apps get_foreground_app launch_app terminate_app install_app "
        "get_screen_size click_on_screen_at_coordinates double_tap_on_screen drag_on_screen "
        "long_press_on_screen_at_coordinates list_elements_on_screen press_button open_url "
        "swipe_on_screen type_keys save_screenshot take_screenshot set_orientation fold_device "
        "set_location clipboard get_device_logs get_orientation start_screen_recording "
        "stop_screen_recording list_crashes get_crash"
    ).split()
}


def blocked(message):
    if not isinstance(message, dict) or message.get("method") != "tools/call":
        return False
    params = message.get("params")
    name = params.get("name") if isinstance(params, dict) else None
    return not isinstance(name, str) or name not in ALLOWED


def main():
    gate = sys.argv[1]
    command = os.environ.get("SSH_ORIGINAL_COMMAND", "")
    # The gate reads only the first line, so anything odd could pass here as one
    # command and run there as another.
    if not re.fullmatch(r"[A-Za-z0-9._: -]*", command):
        sys.exit("the overnight phone key takes only letters, digits, spaces and . _ : -")
    words = command.split()
    if words[:1] == ["maestro"]:
        sys.exit("maestro is not available to the overnight phone key")
    os.environ["SSH_ORIGINAL_COMMAND"] = " ".join(words)
    if words != ["mobile"]:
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
