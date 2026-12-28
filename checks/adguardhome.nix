# AdGuard Home in a small copy of the house: this desktop with the real DNS
# modules, a phone on the home network and the tailnet, and a router that also
# plays the internet (Cloudflare over TLS and the two block lists).
# No real lookups leave the test.
{ pkgs }:
let
  lan = "192.168.50.101";
  tailnet = "100.84.132.3";
  # Outside the documentation ranges' special cases, and only in this test.
  exampleIp = "203.0.113.80";
  adIp = "203.0.113.66";
  webIp = "203.0.113.10";

  certs = pkgs.runCommand "adguardhome-test-certs" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    cd $out
    openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -subj "/CN=Test CA" \
      -keyout ca.key -out ca.pem
    openssl req -newkey rsa:2048 -nodes -subj "/CN=internet" -keyout key.pem -out internet.csr
    printf 'subjectAltName=IP:1.1.1.1,IP:1.0.0.1,DNS:raw.githubusercontent.com,DNS:big.oisd.nl\n' > ext
    openssl x509 -req -in internet.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 7300 \
      -extfile ext -out cert.pem
    chmod 0444 key.pem
  '';

  # One name only in each list, so the test knows both were read.
  lists = pkgs.runCommand "adguardhome-test-lists" { } ''
    mkdir -p $out/StevenBlack/hosts/master
    printf '# StevenBlack style\n0.0.0.0 ads.example\n' > $out/StevenBlack/hosts/master/hosts
    printf '[Adblock Plus]\n! OISD style\n||tracker.example^\n' > $out/index.html
  '';

  password = "vm-test-password";
in
pkgs.testers.runNixOSTest {
  name = "adguardhome";

  nodes = {
    desktop =
      { config, lib, ... }:
      {
        imports = [
          ../modules/network/adguardhome.nix
          ../modules/network/dnsproxy.nix
          ../modules/network/firewall.nix
          ../modules/system/settings.nix
          # Hubs whose options the modules above add to (they stay off here).
          ../modules/network/tailscale.nix
          ../modules/monitoring/homepage.nix
          ../modules/monitoring/whats-running/whats-running.nix
        ];
        my = {
          tailnetHost = "nixos.taile9f484.ts.net";
          lanInterface = "eth1";
          network = {
            dnsproxy.enable = true;
            firewall.enable = true;
            adguardhome = {
              enable = true;
              lanAddress = lan;
              lanSubnet = "192.168.50.0/24";
              router = "192.168.50.1";
              tailnetAddress = tailnet;
            };
          };
        };
        security.pki.certificateFiles = [ "${certs}/ca.pem" ];

        # eth1 = home, eth2 = becomes tailscale0 during the test, eth3 = a
        # network that has no business here.
        virtualisation = {
          vlans = [
            1
            2
            3
          ];
          memorySize = 1024;
        };
        networking = {
          hostName = "nixos";
          # Stands in for tailscaled's MagicDNS address (service below).
          localCommands = "ip address replace 100.100.100.100/32 dev lo";
          interfaces = {
            eth1.ipv4 = {
              addresses = lib.mkForce [
                {
                  address = lan;
                  prefixLength = 24;
                }
              ];
              routes =
                map
                  (address: {
                    inherit address;
                    prefixLength = 32;
                    via = "192.168.50.1";
                  })
                  [
                    "1.1.1.1"
                    "1.0.0.1"
                    webIp
                  ];
            };
            eth2.ipv4.addresses = lib.mkForce [ ];
            eth3.ipv4.addresses = lib.mkForce [
              {
                address = "198.51.100.101";
                prefixLength = 24;
              }
            ];
          };
        };

        # Stands in for tailscaled's MagicDNS at 100.100.100.100.
        systemd.services.magicdns = {
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            ExecStart = lib.concatStringsSep " " [
              "${pkgs.dnsmasq}/bin/dnsmasq --keep-in-foreground --conf-file=/dev/null"
              "--no-resolv --no-hosts --listen-address=100.100.100.100 --bind-interfaces"
              "--host-record=nixos.taile9f484.ts.net,${tailnet}"
              "--host-record=rileys-z-fold7.taile9f484.ts.net,100.88.62.74"
            ];
            Restart = "always";
          };
        };

        environment.systemPackages = [
          pkgs.dig
          pkgs.jq
          pkgs.yq-go
        ];

        # The way back: the same machine without AdGuard Home.
        specialisation.without.configuration.my.network.adguardhome.enable = lib.mkForce false;
        # Kept in the image, so the switch can run without a network.
        system.extraDependencies = [ config.system.build.etc ];
      };

    phone =
      { lib, ... }:
      {
        virtualisation.vlans = [
          1
          2
        ];
        networking.interfaces = {
          eth1.ipv4.addresses = lib.mkForce [
            {
              address = "192.168.50.149";
              prefixLength = 24;
            }
          ];
          eth2.ipv4.addresses = lib.mkForce [
            {
              address = "100.88.62.74";
              prefixLength = 10;
            }
          ];
        };
        environment.systemPackages = [ pkgs.dig ];
      };

    router =
      { lib, ... }:
      {
        virtualisation.vlans = [
          1
          3
        ];
        networking = {
          firewall.enable = false;
          interfaces = {
            eth1.ipv4.addresses = lib.mkForce [
              {
                address = "192.168.50.1";
                prefixLength = 24;
              }
            ];
            eth2.ipv4.addresses = lib.mkForce [
              {
                address = "198.51.100.1";
                prefixLength = 24;
              }
            ];
          };
          localCommands = ''
            for ip in 1.1.1.1 1.0.0.1 ${webIp}; do ip address replace $ip/32 dev lo; done
          '';
        };
        environment.systemPackages = [ pkgs.dig ];
        services = {
          # Cloudflare: encrypted only. /dev/null, or CoreDNS adds its /etc/hosts.
          coredns = {
            enable = true;
            config = ''
              tls://.:853 {
                bind 1.1.1.1 1.0.0.1
                tls ${certs}/cert.pem ${certs}/key.pem
                hosts /dev/null {
                  ${exampleIp} example.com
                  ${adIp} ads.example
                  ${adIp} tracker.example
                  ${webIp} raw.githubusercontent.com
                  ${webIp} big.oisd.nl
                }
              }
            '';
          };
          nginx = {
            enable = true;
            virtualHosts.lists = {
              default = true;
              onlySSL = true;
              sslCertificate = "${certs}/cert.pem";
              sslCertificateKey = "${certs}/key.pem";
              root = lists;
            };
          };
          # The router's own DNS, which knows the home devices' names.
          dnsmasq = {
            enable = true;
            resolveLocalQueries = false;
            settings = {
              no-resolv = true;
              no-hosts = true;
              listen-address = "192.168.50.1";
              bind-interfaces = true;
              host-record = "fold.home,192.168.50.149";
            };
          };
        };
      };
  };

  testScript =
    { nodes, ... }:
    ''
      import json

      LAN, TAILNET = "${lan}", "${tailnet}"
      WEB = "http://127.0.0.1:3053"
      toplevel = "${nodes.desktop.system.build.toplevel}"


      def ask(machine, server, name, extra=""):
          """The answer, or an empty string for none."""
          out = machine.execute(f"dig +short +time=3 +tries=2 {extra} @{server} {name}")
          return out[1].strip() if out[0] == 0 else "NO ANSWER"


      def expect(machine, server, name, want, extra=""):
          got = ask(machine, server, name, extra)
          assert got == want, f"{name} from {server}: wanted {want!r}, got {got!r}"


      def desktop_resolves(name, want, within=6):
          """As any program on the desktop would, through resolv.conf."""
          out = desktop.succeed(f"timeout {within} getent ahostsv4 {name}").split()[0]
          assert out == want, f"desktop: {name} wanted {want}, got {out}"


      def api(path, data=None, login="riley:${password}"):
          post = f"-H 'Content-Type: application/json' -d '{json.dumps(data)}'" if data is not None else ""
          return desktop.succeed(f"curl -fsS -u '{login}' {post} {WEB}/control/{path}")


      router.start()
      router.wait_for_unit("coredns.service")
      router.wait_for_unit("nginx.service")
      router.wait_for_unit("dnsmasq.service")
      desktop.start()
      phone.start()

      with subtest("Starts although Tailscale has no address yet"):
          desktop.wait_for_unit("adguardhome.service")
          desktop.wait_for_unit("dnsproxy.service")
          desktop.fail("ip -4 address | grep -F ${tailnet}")
          desktop.wait_until_succeeds("dig +short @${lan} ads.example | grep -Fx 0.0.0.0", timeout=180)
          desktop.wait_until_succeeds("dig +short @${lan} tracker.example | grep -Fx 0.0.0.0", timeout=60)

      with subtest("Phone at home: ads blocked, the rest works"):
          phone.wait_for_unit("multi-user.target")
          expect(phone, LAN, "ads.example", "0.0.0.0")
          expect(phone, LAN, "tracker.example", "0.0.0.0")
          expect(phone, LAN, "example.com", "${exampleIp}")
          expect(phone, LAN, "example.com", "${exampleIp}", "+tcp")
          expect(phone, LAN, "router.home", "192.168.50.1")
          expect(phone, LAN, "rileys-z-fold7.taile9f484.ts.net", "100.88.62.74")
          # The desktop's /etc/hosts must not leak to other devices.
          expect(phone, LAN, "nixos", "")

      with subtest("Phone on the tailnet, once Tailscale is up, with no restart"):
          desktop.succeed("ip link set eth2 down && ip link set eth2 name tailscale0 && ip link set tailscale0 up")
          desktop.succeed("ip address add ${tailnet}/10 dev tailscale0")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${tailnet} example.com | grep -Fx ${exampleIp}", timeout=60)
          expect(phone, TAILNET, "ads.example", "0.0.0.0")
          expect(phone, TAILNET, "nixos.taile9f484.ts.net", TAILNET)

      with subtest("The desktop itself: ads blocked, names and tailnet names resolve"):
          desktop.succeed("grep -Fx 'nameserver 127.0.0.1' /etc/resolv.conf")
          desktop_resolves("example.com", "${exampleIp}")
          desktop_resolves("ads.example", "0.0.0.0")
          desktop_resolves("nixos.taile9f484.ts.net", TAILNET)

      with subtest("A busy page is not rate-limited"):
          phone.succeed(
              "for i in $(seq 150); do dig +time=5 +tries=1 +short @${lan} example.com & done | grep -c -Fx ${exampleIp} | grep -Fx 150"
          )

      with subtest("Closed to every other network"):
          assert ask(router, "198.51.100.101", "example.com") == "NO ANSWER"
          assert ask(router, "198.51.100.101", "example.com", "+tcp") == "NO ANSWER"
          router.succeed("ip route add ${tailnet}/32 via 198.51.100.101")
          assert ask(router, TAILNET, "example.com") == "NO ANSWER"
          # The page is on loopback only; Tailscale Serve is the way in.
          phone.fail("curl -sS --max-time 4 http://${lan}:3053/")
          phone.fail("curl -sS --max-time 4 http://${tailnet}:3053/")
          listening = desktop.succeed("ss -Hlntup | grep AdGuardHome | awk '{print $5}' | sort -u").split()
          assert listening == sorted(["127.0.0.1:3053", "127.0.0.3:53", f"{LAN}:53", f"{TAILNET}:53"]), listening

      with subtest("The page is locked until a password is set, then takes it"):
          desktop.succeed(f"curl -fsS -o /dev/null {WEB}/login.html")
          desktop.fail(f"curl -fsS {WEB}/control/status")
          desktop.fail(f"curl -fsS -u 'riley:${password}' {WEB}/control/status")
          desktop.fail("printf 'short\nshort\n' | adguard-password")
          desktop.succeed("printf '${password}\n${password}\n' | adguard-password")
          desktop.wait_until_succeeds(f"curl -fsS -u 'riley:${password}' {WEB}/control/status", timeout=60)
          desktop.fail(f"curl -fsS -u 'riley:wrong-password' {WEB}/control/status")
          desktop.succeed("test $(stat -c %a /var/lib/adguardhome-login/users.yaml) = 600")

      with subtest("Devices have names in the page"):
          ask(phone, LAN, "example.com")
          ask(phone, TAILNET, "example.com")
          desktop.wait_until_succeeds(
              f"curl -fsS -u 'riley:${password}' {WEB}/control/clients | jq -e '[.auto_clients[].name] | contains([\"fold.home\", \"rileys-z-fold7.taile9f484.ts.net\"])'",
              timeout=60,
          )

      with subtest("An allow rule from the page survives a restart; Nix's settings come back"):
          api("filtering/set_rules", {"rules": ["@@||ads.example^"]})
          expect(phone, LAN, "ads.example", "${adIp}")
          api("dns_config", {"upstream_dns": ["tls://9.9.9.9"]})
          desktop.succeed("systemctl restart adguardhome.service")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${lan} example.com | grep -Fx ${exampleIp}", timeout=60)
          expect(phone, LAN, "ads.example", "${adIp}")
          upstreams = json.loads(api("dns_info"))["upstream_dns"]
          assert "tls://1.1.1.1" in upstreams and "tls://9.9.9.9" not in upstreams, upstreams
          api("filtering/set_rules", {"rules": []})
          expect(phone, LAN, "ads.example", "0.0.0.0")

      with subtest("AdGuard Home stopped: the desktop still resolves"):
          desktop.succeed("systemctl stop adguardhome.service")
          desktop_resolves("example.com", "${exampleIp}")
          desktop_resolves("nixos.taile9f484.ts.net", TAILNET)
          # No ad blocking meanwhile: this is the real address.
          desktop_resolves("ads.example", "${adIp}")
          assert ask(phone, LAN, "example.com") == "NO ANSWER"
          desktop.succeed("systemctl start adguardhome.service")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${lan} ads.example | grep -Fx 0.0.0.0", timeout=60)

      with subtest("AdGuard Home frozen: the desktop still resolves, slower"):
          desktop.succeed("systemctl kill -s STOP adguardhome.service")
          desktop_resolves("example.com", "${exampleIp}", within=9)
          desktop.succeed("systemctl kill -s CONT adguardhome.service")

      with subtest("AdGuard Home crashed: it comes back by itself"):
          desktop.succeed("systemctl kill -s KILL adguardhome.service")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${lan} ads.example | grep -Fx 0.0.0.0", timeout=60)

      with subtest("After a reboot with the internet down: ads still blocked from the saved lists"):
          router.succeed("systemctl stop nginx.service coredns.service")
          desktop.shutdown()
          desktop.start()
          desktop.wait_for_unit("multi-user.target")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${lan} ads.example | grep -Fx 0.0.0.0", timeout=120)
          expect(phone, LAN, "tracker.example", "0.0.0.0")
          router.succeed("systemctl start nginx.service coredns.service")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${lan} example.com | grep -Fx ${exampleIp}", timeout=60)
          desktop_resolves("example.com", "${exampleIp}")
          desktop.succeed(f"curl -fsS -u 'riley:${password}' {WEB}/control/status")

      with subtest("The way back: AdGuard Home off, the desktop on plain dnsproxy again"):
          desktop.succeed(f"{toplevel}/specialisation/without/bin/switch-to-configuration test")
          desktop.fail("systemctl is-active adguardhome.service")
          desktop_resolves("example.com", "${exampleIp}")
          desktop_resolves("ads.example", "${adIp}")
          assert ask(phone, LAN, "example.com") == "NO ANSWER"
          desktop.fail("nft list ruleset | grep -E 'dport 53 .*eth1|eth1.*dport 53 '")
          desktop.succeed(f"{toplevel}/bin/switch-to-configuration test")
          phone.wait_until_succeeds("dig +time=2 +tries=1 +short @${lan} ads.example | grep -Fx 0.0.0.0", timeout=60)
    '';
}
