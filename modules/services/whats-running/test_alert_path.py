# The whole way to the phone, with a real ntfy server set up like the
# desktop's: the apps user may only publish, the phone user reads. A demo
# service stops and comes back, and a listener stands in for the phone.
# Run by checks/whats-running-unit.nix; needs `ntfy` on the PATH.
import json, os, re, subprocess, sys, tempfile, threading, time, urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
TOKEN = "tk_" + "a1" * 14 + "b"
NTFY, DEMO = 25860, 25861


class Demo(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


def start_demo():
    HTTPServer.allow_reuse_address = True
    server = HTTPServer(("127.0.0.1", DEMO), Demo)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def password_hash(word):
    out = subprocess.run(["ntfy", "user", "hash"], input="%s\n%s\n" % (word, word),
                         capture_output=True, text=True, check=True)
    return re.search(r"\$2[aby]\$\S+", out.stdout + out.stderr).group(0)


def wait_for(what, check, seconds=30):
    end = time.time() + seconds
    while time.time() < end:
        got = check()
        if got:
            return got
        time.sleep(0.2)
    raise AssertionError("never happened: " + what)


def main():
    d = tempfile.mkdtemp()
    path = lambda name: os.path.join(d, name)
    with open(path("server.yml"), "w") as f:
        json.dump({"listen-http": "127.0.0.1:%d" % NTFY, "auth-file": path("user.db"), "cache-file": path("cache.db"),
                   "auth-default-access": "deny-all",
                   "auth-users": ["apps:%s:user" % password_hash("apps-word"),
                                  "phone:%s:admin" % password_hash("phone-word")],
                   "auth-access": ["apps:uptime:write-only"], "auth-tokens": ["apps:" + TOKEN]}, f)
    with open(path("token"), "w") as f:
        f.write("phone_password = phone-word\napps_token = %s\n" % TOKEN)
    with open(path("checks.json"), "w") as f:
        json.dump([{"name": "Sonarr", "unit": "sonarr.service", "url": "http://127.0.0.1:%d/ping" % DEMO}], f)

    def page(*crashed):
        with open(path("state.new"), "w") as f:
            json.dump({"at": time.time() + 3600, "crashed": list(crashed)}, f)
        os.replace(path("state.new"), path("state.json"))

    page()
    base = "http://127.0.0.1:%d" % NTFY
    demo = start_demo()
    server = subprocess.Popen(["ntfy", "serve", "-c", path("server.yml")])
    alerter = None
    try:
        def up():
            try:
                return urllib.request.urlopen(base + "/v1/health", timeout=2).status == 200
            except OSError:
                return False

        wait_for("ntfy answers", up)

        def phone():
            """Everything the phone user would have received on the topic."""
            import base64
            login = base64.b64encode(b"phone:phone-word").decode()
            req = urllib.request.Request(base + "/uptime/json?poll=1&since=all",
                                         headers={"Authorization": "Basic " + login})
            with urllib.request.urlopen(req, timeout=5) as r:
                return [m for m in map(json.loads, r.read().splitlines()) if m["event"] == "message"]

        with open(path("log"), "w") as log:
            alerter = subprocess.Popen(
                [sys.executable, "-Bu", os.path.join(HERE, "whats_running.py"), "alert",
                 "--state", path("state.json"), "--checks", path("checks.json"), "--out", path("out.json"),
                 "--memory", path("told.json"), "--ntfy", base, "--topic", "uptime", "--token-file", path("token"),
                 "--click", "https://example.invalid/", "--interval", "1", "--after", "3", "--boot-grace", "0"],
                stdout=log, stderr=subprocess.STDOUT)
        said = lambda text: (lambda: text in open(path("log")).read())
        wait_for("the token is accepted", said("ntfy sign-in works, as user 'apps'"))
        time.sleep(4)
        assert phone() == [], "sent something while all was well: %r" % phone()

        demo.shutdown()
        demo.server_close()
        wait_for("the outage reaches the phone", phone)
        time.sleep(3)  # further looks must not repeat it
        page("n8n.service")
        wait_for("the crash reaches the phone", lambda: len(phone()) == 2)
        page()
        demo = start_demo()
        wait_for("both recoveries reach the phone", lambda: "is back" in json.dumps(phone()[2:]) or
                 "are back" in json.dumps(phone()[2:]))
        time.sleep(3)
        got = phone()
        for m in got:
            print("PHONE:", json.dumps({k: m.get(k) for k in ("title", "message", "priority", "click")}))
        assert (got[0]["title"], got[0]["priority"]) == ("Sonarr is down", 4), got[0]
        assert "connection refused" in got[0]["message"], got[0]
        assert (got[1]["title"], got[1]["message"]) == ("n8n is down", "n8n: crashed"), got[1]
        assert all(m["priority"] == 2 for m in got[2:]) and 3 <= len(got) <= 4, got
        assert json.load(open(path("told.json"))) == {}, "still remembers an outage that is over"
        assert json.load(open(path("out.json")))["failing"] == []
    finally:
        for p in (alerter, server):
            if p:
                p.terminate()
                p.wait(10)
        print(open(path("log")).read() if os.path.exists(path("log")) else "no log")
    print("alert path: OK")


main()
