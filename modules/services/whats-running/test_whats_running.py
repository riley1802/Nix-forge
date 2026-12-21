# Tests for whats_running.py against made-up snapshots. Stdlib only.
import os, sys, tempfile, unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import whats_running as w

STORE = "/nix/store/abc-x/bin/"


def proc(comm, cgroup, ppid=1, exe=None, script=None, uid=0):
    return {"ppid": ppid, "comm": comm, "exe": exe or STORE + comm, "script": script, "cgroup": cgroup, "uid": uid}


def sys_cg(unit):
    return "/system.slice/" + unit


APP = "/user.slice/user-1000.slice/user@1000.service/app.slice/"
SESSION = "/user.slice/user-1000.slice/session-3.scope"


def unit(state="active", fragment="/etc/systemd/system/x.service"):
    return {"ActiveState": state, "FragmentPath": fragment, "Description": ""}


def state(procs=None, ports=None, units=None, containers=None, **meta):
    base = {"drift": True, "sources": {}, "direct": {}, "nixos": {}, "expected": [], "compose": {}, "spawned": []}
    base.update(meta)
    snap = {"procs": procs or {}, "ports": ports or {}, "units": units or {}, "containers": containers or []}
    return w.build_state(snap, base)


def find(st, name):
    for group in ("you", "system", "program", "rest"):
        for item in st[group]:
            if item["name"] == name:
                return group, item
    raise AssertionError(name + " not listed")


class BuildState(unittest.TestCase):
    def test_listening_service_is_system_with_its_nix_file(self):
        st = state({10: proc("jellyfin", sys_cg("jellyfin.service"))}, {10: [8096]},
                   {"jellyfin.service": unit()}, direct={"jellyfin.service": "modules/services/jellyfin.nix"})
        group, item = find(st, "jellyfin")
        self.assertEqual((group, item["from"], item["kind"]), ("system", "modules/services/jellyfin.nix", ""))
        self.assertIn("8096", item["detail"])

    def test_unit_matched_by_the_option_that_turned_it_on(self):
        st = state({10: proc("immich", sys_cg("immich-server.service"))}, {},
                   {"immich-server.service": unit()}, sources={"immich": "modules/services/immich.nix"})
        self.assertEqual(find(st, "immich-server")[1]["from"], "modules/services/immich.nix")

    def test_plumbing_goes_to_everything_else(self):
        st = state({10: proc("dbus-daemon", sys_cg("dbus.service"))}, {}, {"dbus.service": unit()},
                   nixos={"dbus.service": "NixOS: services/system/dbus.nix"})
        self.assertEqual(find(st, "dbus")[0], "rest")

    def test_failed_and_missing_services_are_problems(self):
        st = state(units={"a.service": unit("failed"), "rust-server.service": unit("inactive")},
                   expected=["rust-server.service"])
        self.assertEqual(find(st, "a")[1]["status"], "Crashed")
        self.assertEqual(find(st, "rust-server")[1]["status"], "Not running")
        self.assertEqual(sorted(st["problems"]), ["a crashed", "rust-server is not running"])

    def test_hand_run_script_is_yours_and_not_in_config(self):
        procs = {20: proc("bash", SESSION, exe=STORE + "bash", uid=1000),
                 21: proc("python3", SESSION, ppid=20, script="/home/r/Downloads/t.py", uid=1000)}
        st = state(procs, {21: [9000]})
        group, item = find(st, "python3")
        self.assertEqual((group, item["status"], item["from"]), ("you", "Not in config", "~/Downloads/t.py"))
        self.assertIn("1 not in your config", st["problems"])

    def test_no_drift_flags_when_drift_is_off(self):
        procs = {20: proc("bash", SESSION), 21: proc("python3", SESSION, ppid=20, script="/home/r/t.py")}
        st = state(procs, {21: [9000]}, drift=False)
        self.assertEqual(find(st, "python3")[1]["status"], "Running")
        self.assertEqual(st["problems"], [])

    def test_installed_desktop_app_is_yours_without_drift(self):
        st = state({30: proc("discord", APP + "app-discord@9f.service", uid=1000)})
        group, item = find(st, "discord")
        self.assertEqual((group, item["kind"]), ("you", ""))

    def test_login_autostart_is_not_counted_as_yours(self):
        st = state({30: proc("kdeconnectd", APP + "app-org.kde.kdeconnect.daemon@autostart.service")},
                   {30: [1716]})
        self.assertEqual(find(st, "org.kde.kdeconnect.daemon")[0], "system")

    def test_server_an_agent_started_from_your_home_is_marked(self):
        procs = {1: proc("claude", sys_cg("claude-remote.service")),
                 2: proc("python3", sys_cg("claude-remote.service"), ppid=1, script="/home/r/w/srv.py")}
        st = state(procs, {2: [9999]})
        group, item = find(st, "python3")
        self.assertEqual((group, item["status"]), ("program", "Not in config"))

    def test_script_run_in_a_konsole_tab_is_yours_and_marked(self):
        cg = APP + "app-org.kde.konsole@ab.service/tab(66535).scope"
        st = state({1: proc("bash", cg), 2: proc("python3", cg, ppid=1, script="/home/r/t.py")})
        group, item = find(st, "python3")
        self.assertEqual((group, item["status"]), ("you", "Not in config"))

    def test_system_scope_is_named_after_its_program(self):
        st = state({1: proc("aardvark-dns", sys_cg("run-p12-i13.scope"))}, {1: [53]})
        group, item = find(st, "aardvark-dns")
        self.assertEqual((group, item["status"], item["from"]), ("program", "Running", STORE + "aardvark-dns"))

    def test_login_service_with_no_known_file_shows_its_program(self):
        st = state({1: proc("rustdesk", APP + "app-rustdesk@autostart.service")}, {1: [21118]})
        group, item = find(st, "rustdesk")
        self.assertEqual((group, item["from"]), ("system", STORE + "rustdesk"))

    def test_nix_wrapper_names_are_cleaned(self):
        st = state({1: proc(".spotify-wrapped", APP + "app-spotify@1.service")})
        self.assertEqual(find(st, "spotify")[0], "you")

    def test_podman_health_check_is_not_listed(self):
        name = "ab12" * 16 + "-6b0b79feffb0d16a.service"
        unit = {"ActiveState": "activating", "FragmentPath": "/run/systemd/transient/" + name,
                "Description": "[systemd-run] podman healthcheck run " + "ab12" * 16}
        st = state({1: proc("podman", sys_cg(name))}, units={name: unit})
        self.assertEqual(st["problems"], [])
        self.assertEqual([i for g in ("you", "system", "program", "rest") for i in st[g]], [])

    def test_docker_containers_are_listed_once_by_name(self):
        line = ('{"ID":"abc123","Names":"open-webui","Ports":"0.0.0.0:3000->8080/tcp, [::]:3000->8080/tcp",'
                '"Labels":"com.docker.compose.project=webui,x=y"}')
        boxes = w.parse_docker(line + "\n")
        self.assertEqual(boxes[0]["ports"], [3000])
        cg = sys_cg("docker-abc123def.scope")
        st = state({1: proc("python3", cg)}, {1: [8080]}, containers=boxes, drift=False)
        self.assertEqual([i["name"] for g in ("you", "system", "program", "rest") for i in st[g]], ["open-webui"])
        self.assertEqual(find(st, "open-webui")[1]["from"], "compose project webui")

    def test_child_program_of_a_service(self):
        cg = sys_cg("jellyfin.service")
        st = state({10: proc("jellyfin", cg), 11: proc("ffmpeg", cg, ppid=10)}, {10: [8096]},
                   {"jellyfin.service": unit()}, direct={"jellyfin.service": "modules/services/jellyfin.nix"})
        group, item = find(st, "ffmpeg")
        self.assertEqual(group, "program")
        self.assertEqual(item["from"], "modules/services/jellyfin.nix (via jellyfin)")

    def test_wrapper_shell_is_not_the_service(self):
        cg = sys_cg("rust-server.service")
        st = state({10: proc("bash", cg), 11: proc("RustDedicated", cg, ppid=10)}, {11: [28015]},
                   {"rust-server.service": unit()})
        self.assertIn("28015", find(st, "rust-server")[1]["detail"])
        self.assertEqual(st["program"], [])

    def test_containers(self):
        cs = [{"name": "searx", "labels": {"PODMAN_SYSTEMD_UNIT": "podman-searx.service"}, "ports": [1]},
              {"name": "app-db", "labels": {"com.docker.compose.project": "app"}, "ports": []},
              {"name": "oh-sandbox-1", "labels": {}, "ports": []},
              {"name": "handmade", "labels": {}, "ports": []}]
        st = state(containers=cs, compose={"app": "modules/services/app.nix"}, spawned=["oh-"])
        self.assertEqual(find(st, "searx")[0], "system")
        self.assertEqual(find(st, "app-db")[1]["from"], "modules/services/app.nix")
        self.assertEqual(find(st, "oh-sandbox-1")[1]["kind"], "")
        self.assertEqual(find(st, "handmade")[1]["status"], "Not in config")

    def test_kernel_threads_are_left_out(self):
        st = state({2: {"ppid": 0, "comm": "kthreadd", "exe": None, "script": None, "cgroup": "/", "uid": 0}})
        self.assertEqual(st["you"] + st["system"] + st["program"] + st["rest"], [])


class Gather(unittest.TestCase):
    def test_script_path_only_when_it_is_a_real_file(self):
        with tempfile.NamedTemporaryFile(suffix=".py") as f:
            self.assertEqual(w.script_of(STORE + "python3.13", ["python3", "-u", f.name, "--token=s3cret"], "/"), f.name)
        self.assertIsNone(w.script_of(STORE + "bash", ["bash", "-c", "curl -H 'key: s3cret'"], "/"))
        self.assertIsNone(w.script_of(STORE + "python3", ["python3", "s3cret"], "/"))

    def test_listening_sockets_from_proc_net(self):
        head = "  sl  local_address rem_address st tx rx tr tm retr uid to inode\n"
        row = "  0: 0100007F:1FA0 00000000:0000 0A 0:0 0:0 0 0 0 4242 1\n"
        other = "  1: 0100007F:1FA1 0100007F:9999 01 0:0 0:0 0 0 0 4343 1\n"
        self.assertEqual(w.parse_net(head + row + other, "0A"), {"4242": 8096})


if __name__ == "__main__":
    unittest.main()
