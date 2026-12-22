#!/usr/bin/env python3
"""What's running: a read-only page of this computer's services and programs.

  whats_running.py collect --meta META --out STATE   (root; writes JSON every 10 s)
  whats_running.py serve --state STATE --port PORT   (no rights; loopback only)
  whats_running.py alert --state STATE --checks CHECKS ...
                         (no rights; looks every minute, tells the phone via ntfy)

It reports names, ports, status, who started it and a file path. Command
lines, environment variables and file contents are never written out.
"""
import argparse
import json
import os
import re
import socket
import subprocess
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SHELLS = {"sh", "bash", "dash", "zsh", "fish"}
HELPERS = SHELLS | {"sleep", "cat", "tee", "timeout", "(sd-pam)"}
INTERPRETERS = re.compile(r"^(python[\d.]*|node|bash|sh|zsh|ruby|perl|java)$")
IN_STORE = ("/nix/store/", "/run/current-system/", "/run/wrappers/", "/etc/profiles/")
# Programs that update themselves; counted as part of the app that owns them.
SELF_UPDATING = ("/.local/share/Steam/",)
LONG_RUNNING = ("active", "reloading", "activating")


def script_of(exe, argv, cwd):
    """The script file an interpreter is running, only if it really is a file."""
    if not exe or not INTERPRETERS.match(os.path.basename(exe)):
        return None
    for arg in argv[1:]:
        if arg in ("-c", "-m", "-e"):
            return None
        if arg.startswith("-"):
            continue
        path = os.path.normpath(os.path.join(cwd or "/", arg))
        return path if os.path.isfile(path) else None
    return None


def parse_net(text, listening_state):
    """inode -> local port, for sockets in one /proc/net table."""
    found = {}
    for line in text.splitlines()[1:]:
        f = line.split()
        if len(f) > 9 and f[3] == listening_state:
            port = int(f[1].rsplit(":", 1)[1], 16)
            # UDP has no "listening"; high ports there are replies, not servers.
            if listening_state == "0A" or port < 32768:
                found[f[9]] = port
    return found


def parse_docker(text):
    """Containers from `docker ps --format '{{json .}}'`, one per line."""
    found = []
    for line in text.splitlines():
        try:
            c = json.loads(line)
            labels = dict(x.split("=", 1) for x in c.get("Labels", "").split(",") if "=" in x)
            ports = sorted({int(p) for p in re.findall(r":(\d+)->", c.get("Ports", ""))})
            found.append({"name": c["Names"].split(",")[0], "labels": labels, "ports": ports})
        except (ValueError, KeyError, AttributeError):
            pass
    return found


def health_check(name, unit):
    """Podman runs each container health check as a short throwaway unit."""
    return bool(re.match(r"^[0-9a-f]{64}(-[0-9a-f]+)?\.service$", name)) and \
        "healthcheck run" in unit.get("Description", "")


def unit_of(cgroup):
    """(kind, unit name) for a process's control group."""
    parts = [p for p in cgroup.split("/") if p]
    if not parts:
        return "none", ""
    if parts[0] == "machine.slice":
        return "container", parts[-1]
    name = next((p for p in reversed(parts) if p.endswith((".service", ".scope"))), "")
    if parts[0] == "system.slice":
        return "system", name
    if parts[0] == "user.slice":
        if name.startswith("session-"):
            return "session", name
        if name.endswith("@autostart.service"):
            return "user", name
        # A terminal tab (Konsole, GNOME Terminal, tmux): things you typed.
        if name.startswith(("tab(", "vte-spawn-", "tmux-spawn-")):
            return "session", name
        if name.startswith("app-") or name.endswith(".scope") and name != "init.scope":
            return "app", name
        if name.startswith("user@") or name == "init.scope":
            return "none", ""
        return "user", name
    return "none", ""


def short(name):
    return re.sub(r"\.(service|scope)$", "", name)


def program_name(comm):
    """Nix wraps programs as .name-wrapped; show the name."""
    return re.sub(r"^\.(.+)-wrapped$", r"\1", comm)


def pretty(path):
    return re.sub(r"^/home/[^/]+/", "~/", path or "")


def source_of(unit, fragment, meta):
    if unit in meta["direct"]:
        return meta["direct"][unit]
    base = short(unit)
    keys = [k for k in meta["sources"] if base == k or base.startswith(k + "-") or base == k + "d"]
    if keys:
        return meta["sources"][max(keys, key=len)]
    return meta["nixos"].get(unit) or pretty(fragment) or "unknown"


def from_config(unit, meta):
    return source_of(unit, "", meta).startswith(("modules/", "hosts/"))


def make(name, detail, status, source, who, main, kind=""):
    return {"name": program_name(name), "detail": detail, "status": status, "from": source,
            "who": who, "main": main, "kind": kind}


def describe(text, ports, count=1):
    bits = [text] if text else []
    if ports:
        bits.append("port " + ", ".join(str(p) for p in sorted(set(ports))[:6]))
    if count > 1:
        bits.append("%d processes" % count)
    return " · ".join(bits)


def build_state(snap, meta):
    procs, ports, units = snap["procs"], snap["ports"], snap["units"]
    drift = meta["drift"]
    items = []
    groups = {}
    for pid, p in procs.items():
        if not p["exe"] and p["ppid"] in (0, 2):
            continue  # kernel threads
        kind, name = unit_of(p["cgroup"])
        # Containers are listed by name, from Podman or Docker.
        if kind in ("container", "none") or name.startswith("docker-") and name.endswith(".scope"):
            continue
        if health_check(name, units.get(name, {})):
            continue
        groups.setdefault((kind, name), []).append(pid)

    containers = {c["labels"].get("PODMAN_SYSTEMD_UNIT"): c for c in snap["containers"]}

    def ports_of(pids):
        return [n for pid in pids for n in ports.get(pid, [])]

    for (kind, name), pids in groups.items():
        pids.sort()
        real = [i for i in pids if procs[i]["comm"] not in HELPERS] or pids
        program = pretty(procs[real[0]]["script"] or procs[real[0]]["exe"] or "") or "unknown"
        if kind == "system" and name.endswith(".scope"):
            # A group some program made on the fly (Podman's DNS server, say).
            head = procs[real[0]]
            path = head["script"] or head["exe"] or ""
            odd = drift and bool(path) and not path.startswith(IN_STORE)
            listening = ports_of(pids)
            items.append(make(head["comm"], describe("started on the fly", listening, len(pids)),
                              "Not in config" if odd else "Running", program, "program",
                              bool(listening) or odd, "odd" if odd else ""))
            continue
        if kind == "system":
            if name in containers:
                continue  # listed as its container
            head = real[0]
            u = units.get(name, {})
            source = source_of(name, u.get("FragmentPath", ""), meta)
            kids = {}
            for i in real[1:]:
                if procs[i]["comm"] != procs[head]["comm"]:
                    kids.setdefault(procs[i]["comm"], []).append(i)
            own = [i for i in pids if i not in [k for v in kids.values() for k in v]]
            listening = ports_of(own)
            transient = drift and "/transient/" in u.get("FragmentPath", "")
            main = bool(listening) or from_config(name, meta) or transient
            items.append(make(short(name), describe(u.get("Description", ""), listening, len(own)),
                              "Not in config" if transient else "Running", source, "system", main,
                              "odd" if transient else ""))
            for comm, group in kids.items():
                opened = ports_of(group)
                script = procs[group[0]]["script"] or ""
                # A server run out of a home folder is not from the config,
                # whoever started it (an agent, usually).
                odd = drift and bool(opened) and script.startswith("/home/")
                via = "%s (via %s)" % (source, short(name))
                items.append(make(comm, describe("started by " + short(name), opened, len(group)),
                                  "Not in config" if odd else "Running", pretty(script) if odd else via,
                                  "program", main or bool(opened), "odd" if odd else ""))
            continue

        if kind == "user":
            listening = ports_of(pids)
            source = source_of(name, "", meta)
            title = re.sub(r"^app-|@autostart$", "", short(name))
            items.append(make(title, describe("starts at login", listening, len(pids)), "Running",
                              program if source == "unknown" else source, "system",
                              bool(listening) or from_config(name, meta)))
            continue

        # Apps and login sessions: one card per program.
        programs = {}
        for i in real:
            programs.setdefault(procs[i]["comm"], []).append(i)
        for comm, group in programs.items():
            head = procs[group[0]]
            path = head["script"] or head["exe"] or ""
            listening = ports_of(group)
            parent = procs.get(head["ppid"], {})
            typed = parent.get("comm") in SHELLS
            outside = bool(path) and not path.startswith(IN_STORE) and not any(s in path for s in SELF_UPDATING)
            odd = drift and ((head["script"] and outside) or (listening and (outside or (typed and kind == "session"))))
            main = bool(listening) or typed or odd or kind == "app"
            items.append(make(comm, describe("", listening, len(group)), "Not in config" if odd else "Running",
                              pretty(path) or "unknown", "you", main, "odd" if odd else ""))

    for name, u in units.items():
        if health_check(name, u):
            continue
        running = u.get("ActiveState") in LONG_RUNNING
        failed = u.get("ActiveState") == "failed"
        if failed or (name in meta["expected"] and not running):
            items = [i for i in items if not (i["name"] == short(name) and i["who"] == "system")]
            items.append(make(short(name), u.get("Description", ""), "Crashed" if failed else "Not running",
                              source_of(name, u.get("FragmentPath", ""), meta), "system", True, "bad"))

    for c in snap["containers"]:
        unit = c["labels"].get("PODMAN_SYSTEMD_UNIT")
        project = c["labels"].get("com.docker.compose.project")
        who, source, status, kind = "system", "", "Running", ""
        if unit:
            source = source_of(unit, "", meta)
        elif project in meta["compose"]:
            source = meta["compose"][project]
        elif any(c["name"].startswith(s) for s in meta["spawned"]):
            who, source = "program", "started by another service"
        elif project and not drift:
            source = "compose project " + project
        else:
            who, source = "program", "no config file"
            if drift:
                status, kind = "Not in config", "odd"
        items.append(make(c["name"], describe("container", c["ports"]), status, source, who, True, kind))

    items.sort(key=lambda i: ({"bad": 0, "odd": 1, "": 2}[i["kind"]], i["name"].lower()))
    problems = ["%s %s" % (i["name"], "crashed" if i["status"] == "Crashed" else "is not running")
                for i in items if i["kind"] == "bad"]
    odd = sum(1 for i in items if i["kind"] == "odd")
    if odd:
        problems.append("%d not in your config" % odd)
    state = {g: [i for i in items if i["main"] and i["who"] == g] for g in ("you", "system", "program")}
    state["rest"] = [i for i in items if not i["main"]]
    state["problems"] = problems
    # Units that failed, for the phone alerts. A service that was stopped on
    # purpose is red on the page but isn't here.
    state["crashed"] = sorted(n for n, u in units.items()
                              if u.get("ActiveState") == "failed" and n.endswith(".service"))
    state["drift"] = drift
    return state


# ---- phone alerts ----------------------------------------------------------

def add_checks(state, report, now):
    """Marks services that run but don't answer, from the alert unit's last look."""
    alerts = {"age": max(0, round(now - report.get("at", 0))), "checks": report.get("checks", 0)}
    for c in report.get("failing", []):
        base = short(c["unit"]) or c["name"]
        found = [i for g in ("system", "rest") for i in state[g] if i["name"] == base]
        if any(i["kind"] == "bad" for i in found):
            continue  # already listed as crashed or not running
        if found:
            found[0].update(status="Not answering", kind="bad")
        else:
            state["system"].insert(0, make(c["name"], c["reason"], "Not answering", c["url"], "system", True, "bad"))
        state["problems"].insert(0, c["name"] + " is not answering")
    state["system"].sort(key=lambda i: i["kind"] != "bad")
    state["alerts"] = alerts


def probe(url, timeout=10):
    """None when the address answers, else why not."""
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "whats-running"}),
                                    timeout=timeout) as r:
            r.read(1)
        return None
    except urllib.error.HTTPError as e:
        return "answered with error %d" % e.code
    except urllib.error.URLError as e:
        reason = getattr(e.reason, "strerror", None) or str(e.reason)
        return "no answer (%s)" % reason.lower()
    except (OSError, ValueError) as e:
        return "no answer (%s)" % (str(e) or type(e).__name__).lower()


def broken_now(checks, state, now, ignore, look=probe):
    """unit -> {name, reason, ...} for everything wrong at this moment."""
    with ThreadPoolExecutor(max_workers=8) as pool:
        answers = list(pool.map(lambda c: look(c["url"]), checks))
    failing = [dict(c, reason=reason) for c, reason in zip(checks, answers) if reason]
    # Things on other computers have no unit here; their name stands in for it.
    wrong = {c["unit"] or c["name"]: {"name": c["name"], "reason": c["reason"]} for c in failing}
    names = {c["unit"]: c["name"] for c in checks}
    age = now - (state or {}).get("at", 0)
    if age > 120:
        wrong["whats-running-collect.service"] = {
            "name": "What's running", "reason": "its page stopped updating, so crashes can't be seen"}
    else:
        for unit in state.get("crashed", []):
            if unit not in ignore:
                wrong[unit] = {"name": names.get(unit, short(unit)), "reason": "crashed"}
    return wrong, failing


def decide(memory, wrong, now, after):
    """Updates memory; returns (newly down, back again).

    Something counts as down once it has been wrong `after` looks in a row, so
    a deploy or a restart stays quiet. Each outage is told once.
    """
    for unit, w in wrong.items():
        m = memory.setdefault(unit, {"since": now, "looks": 0, "told": False})
        m.update(name=w["name"], reason=w["reason"], looks=m["looks"] + 1)
    for unit in [u for u, m in memory.items() if u not in wrong and not m["told"]]:
        del memory[unit]
    down = [u for u, m in memory.items() if u in wrong and not m["told"] and m["looks"] >= after]
    back = [u for u, m in memory.items() if u not in wrong]
    return sorted(down), sorted(back)


def lasted(seconds):
    minutes = max(1, round(seconds / 60))
    if minutes < 60:
        return "%d min" % minutes
    return "%d h %d min" % divmod(minutes, 60)


def message(kind, units, memory, now):
    entries = [memory[u] for u in units]
    if kind == "down":
        lines = ["%s: %s" % (m["name"], m["reason"]) for m in entries]
        title = "%s is down" % entries[0]["name"] if len(entries) == 1 else "%d things are down" % len(entries)
        return {"title": title, "message": "\n".join(lines), "priority": 4, "tags": ["warning"]}
    lines = ["%s: was down for %s" % (m["name"], lasted(now - m["since"])) for m in entries]
    title = "%s is back" % entries[0]["name"] if len(entries) == 1 else "%d things are back" % len(entries)
    # Priority 2 shows up in the list with no sound and no vibration.
    return {"title": title, "message": "\n".join(lines), "priority": 2, "tags": ["white_check_mark"]}


def ntfy_token(path):
    m = re.search(r"^apps_token\s*[=:]\s*(\S+)", read(path), re.M)
    return m.group(1) if m else ""


def ntfy(url, token, body=None):
    """One call to ntfy: publish with a body, or ask who the token belongs to."""
    req = urllib.request.Request(url if body else url + "/v1/account",
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.loads(r.read())


def write_json(path, value):
    with open(path + ".new", "w") as f:
        json.dump(value, f)
    os.chmod(path + ".new", 0o644)
    os.replace(path + ".new", path)


def load_json(path, default):
    try:
        return json.loads(read(path))
    except ValueError:
        return default


def alert(a):
    checks = load_json(a.checks, [])
    memory = load_json(a.memory, {})
    saved = json.dumps(memory)
    token = ntfy_token(a.token_file)
    signed_in = False
    while True:
        began = time.monotonic()
        if not signed_in:
            # Proves the way to the phone works without sending anything.
            try:
                print("ntfy sign-in works, as user %r" % ntfy(a.ntfy, token).get("username"), flush=True)
                signed_in = True
            except (OSError, ValueError) as e:
                print("ntfy sign-in FAILED, alerts can't be sent: %s" % e, flush=True)
        now = time.time()
        wrong, failing = broken_now(checks, load_json(a.state, {}), now, a.ignore)
        write_json(a.out, {"at": now, "checks": len(checks), "failing": failing})
        # Services are still starting right after a boot.
        if float(read("/proc/uptime").split()[0]) >= a.boot_grace:
            down, back = decide(memory, wrong, now, a.after)
            for kind, units in (("down", down), ("back", back)):
                if not units:
                    continue
                note = dict(message(kind, units, memory, now), topic=a.topic, click=a.click)
                try:
                    ntfy(a.ntfy, token, note)
                except (OSError, ValueError) as e:
                    # Not marked as told, so the next look tries again.
                    print("could not send %r: %s" % (note["title"], e), flush=True)
                    continue
                print("sent %r: %s" % (note["title"], note["message"].replace("\n", "; ")), flush=True)
                for u in units:
                    if kind == "down":
                        memory[u]["told"] = True
                    else:
                        del memory[u]
        if json.dumps(memory) != saved:
            write_json(a.memory, memory)
            saved = json.dumps(memory)
        time.sleep(max(1, a.interval - (time.monotonic() - began)))


# ---- reading this computer -------------------------------------------------

def read(path):
    try:
        with open(path, "rb") as f:
            return f.read().decode("utf-8", "replace")
    except OSError:
        return ""


def link(path):
    try:
        return os.readlink(path)
    except OSError:
        return None


def run(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=8, check=True).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def gather():
    inodes = {}
    for table, wanted in (("tcp", "0A"), ("tcp6", "0A"), ("udp", "07"), ("udp6", "07")):
        inodes.update(parse_net(read("/proc/net/" + table), wanted))
    procs, ports = {}, {}
    me = os.getpid()
    for entry in os.listdir("/proc"):
        if not entry.isdigit() or int(entry) == me:
            continue
        pid, base = int(entry), "/proc/" + entry
        stat = read(base + "/stat")
        if not stat:
            continue
        exe = link(base + "/exe")
        exe = exe.replace(" (deleted)", "") if exe else None
        argv = read(base + "/cmdline").split("\0")
        cgroup = read(base + "/cgroup").strip().split("::", 1)[-1]
        comm = read(base + "/comm").strip()
        # The kernel cuts names at 15 letters; take the full one from the program.
        if exe and len(comm) == 15 and os.path.basename(exe).startswith(comm):
            comm = os.path.basename(exe)
        procs[pid] = {"ppid": int(stat.rsplit(")", 1)[1].split()[1]), "comm": comm, "exe": exe,
                      "script": script_of(exe, argv, link(base + "/cwd")), "cgroup": cgroup,
                      "uid": os.stat(base).st_uid if os.path.exists(base) else 0}
        try:
            for fd in os.listdir(base + "/fd"):
                target = link("%s/fd/%s" % (base, fd)) or ""
                if target.startswith("socket:["):
                    port = inodes.get(target[8:-1])
                    if port:
                        ports.setdefault(pid, []).append(port)
        except OSError:
            pass

    units = {}
    shown = run("systemctl", "show", "--type=service", "--all", "*",
                "--property=Id,ActiveState,FragmentPath,Description")
    for block in shown.split("\n\n"):
        fields = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        if fields.get("Id"):
            units[fields["Id"]] = fields

    containers = []
    try:
        for c in json.loads(run("podman", "ps", "--format", "json") or "[]"):
            containers.append({"name": (c.get("Names") or ["?"])[0], "labels": c.get("Labels") or {},
                               "ports": [p["host_port"] for p in c.get("Ports") or [] if p.get("host_port")]})
    except (ValueError, KeyError, TypeError):
        pass
    containers += parse_docker(run("docker", "ps", "--format", "{{json .}}"))
    return {"procs": procs, "ports": ports, "units": units, "containers": containers}


def collect(meta_path, out, interval):
    with open(meta_path) as f:
        meta = json.load(f)
    while True:
        state = build_state(gather(), meta)
        if meta.get("alerts"):
            add_checks(state, load_json(meta["alerts"], {}), time.time())
        state.update(at=time.time(), host=meta.get("label") or socket.gethostname(),
                     others=meta.get("others", []))
        write_json(out, state)
        if not interval:
            return
        time.sleep(interval)


def handler(state_path, page_path):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            path = self.path.split("?", 1)[0]
            if path == "/":
                self.reply(200, "text/html; charset=utf-8", read(page_path))
            elif path == "/state.json":
                try:
                    state = json.loads(read(state_path))
                    state["age"] = max(0, round(time.time() - state["at"]))
                    self.reply(200, "application/json", json.dumps(state))
                except (ValueError, KeyError):
                    self.reply(503, "text/plain", "no data yet")
            else:
                self.reply(404, "text/plain", "not found")

        def reply(self, code, kind, body):
            data = body.encode()
            self.send_response(code)
            for key, value in (("Content-Type", kind), ("Content-Length", str(len(data))),
                               ("Cache-Control", "no-store"), ("X-Content-Type-Options", "nosniff")):
                self.send_header(key, value)
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *args):
            pass

    return Handler


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("collect")
    c.add_argument("--meta", required=True)
    c.add_argument("--out", required=True)
    c.add_argument("--interval", type=int, default=10)
    s = sub.add_parser("serve")
    s.add_argument("--state", required=True)
    s.add_argument("--page", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "page.html"))
    s.add_argument("--port", type=int, default=8098)
    n = sub.add_parser("alert")
    n.add_argument("--state", required=True)
    n.add_argument("--checks", required=True)
    n.add_argument("--out", required=True)
    n.add_argument("--memory", required=True)
    n.add_argument("--ntfy", required=True)
    n.add_argument("--topic", required=True)
    n.add_argument("--token-file", required=True)
    n.add_argument("--click", required=True)
    n.add_argument("--interval", type=int, default=60)
    n.add_argument("--after", type=int, default=3)
    n.add_argument("--boot-grace", type=int, default=300)
    n.add_argument("--ignore", action="append", default=[])
    a = ap.parse_args()
    if a.cmd == "collect":
        collect(a.meta, a.out, a.interval)
    elif a.cmd == "alert":
        alert(a)
    else:
        ThreadingHTTPServer(("127.0.0.1", a.port), handler(a.state, a.page)).serve_forever()


if __name__ == "__main__":
    main()
