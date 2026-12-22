# ntfy push server. Web page on port 2586.
{ config, lib, ... }:
let
  cfg = config.my.apps.ntfy;
  hp = config.my.monitoring.homepage.link;
in
{
  options.my.apps.ntfy.enable = lib.mkEnableOption "ntfy";

  config = lib.mkMerge [
    {
      # ntfy: tailnet only. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 530 [
        {
          port = 2586;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 530 [
        (hp.card "ntfy" {
          icon = hp.icon "bell-ring";
          href = hp.serve 2586;
          description = "Phone notifications";
          siteMonitor = hp.local 2586 "/v1/health";
        })
      ];

      # ntfy 2.26.0 from the nixos-26.05 module. The phone, What's running's
      # alerts and the arr apps all publish or subscribe here. The process listens on
      # loopback. Chrome's HSTS list upgrades http://*.ts.net to HTTPS, and the
      # iOS app requires the public URL to be HTTPS, so Tailscale Serve
      # terminates TLS on 2586 and proxies here. modules/network/tailscale.nix installs
      # that route. 2586 is the module default.
      #
      # Anonymous clients are denied. Signup stays off. The phone user and the
      # publisher user are provisioned from an age secret so the bcrypt hashes
      # and the publisher token are not in the Nix store. The phone password
      # and that token are in a second secret. Read them with:
      #   pkexec cat /run/agenix/ntfy-passwords
      #
      # Topics, all write-only for the publisher and readable by the phone user:
      #   movies  Radarr, after a movie is imported
      #   shows   Sonarr, after an episode is imported
      #   music   Lidarr, after a release is imported
      #   uptime  What's running (monitoring/whats-running), when a service crashes
      #           or stops answering, and when it is back
      #   deploy  the desktop's deploy report, only when a deploy fails
      #   backup  the nightly n8n workflow export, only when a run fails
      #   overnight  the overnight agent (off; its desktop half was removed)
      #
      # Messages stay cached for 24 hours, so a phone that was offline overnight
      # still receives them. iOS cannot keep its own background connection, so
      # each message also sends a wake-up to ntfy.sh. That wake-up says
      # "New message" and carries the message id. The title and body stay here,
      # and the phone fetches them over the tailnet. Android does not use the
      # wake-up. It keeps a connection to this server, which means the phone
      # has to be on the tailnet.
      # https://github.com/NixOS/nixpkgs/blob/6713828a351efa628b025a1adf7f43cbf8597513/nixos/modules/services/misc/ntfy-sh.nix
      # https://docs.ntfy.sh/config/#access-control
      # https://docs.ntfy.sh/config/#ios-instant-notifications
      # https://docs.ntfy.sh/config/#message-cache
      age.secrets.ntfy-auth = {
        file = ../../secrets/ntfy-auth.age;
        mode = "0400";
        owner = "root";
        group = "root";
      };
      age.secrets.ntfy-passwords = {
        file = ../../secrets/ntfy-passwords.age;
        mode = "0400";
        owner = "root";
        group = "root";
      };

      services.ntfy-sh = {
        enable = true;
        environmentFile = config.age.secrets.ntfy-auth.path;
        settings = {
          base-url = "https://${config.my.tailnetHost}:2586";
          listen-http = "127.0.0.1:2586";
          behind-proxy = true;
          auth-default-access = "deny-all";
          enable-login = true;
          enable-signup = false;
          cache-duration = "24h";
          upstream-base-url = "https://ntfy.sh";
        };
      };

      systemd.services.ntfy-sh = {
        # The users, tokens and topic access list come from ntfy-auth and are
        # only read at start. Restart ntfy when that secret changes so an edit
        # to it takes effect on the next deploy.
        restartTriggers = [ config.age.secrets.ntfy-auth.file ];
        # Secrets are decrypted by activation before systemd starts services.
        # /run is empty after a shutdown; the next boot fills it again.
        # Start again if the process dies while the machine is coming up.
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = "5s";
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
        2586 # ntfy
      ];
    })
  ];
}
