# Home Assistant: the local smart-home hub. Riley's ask, Dec 31 2026: the Echo
# Dot (2nd gen) running TECHO5 Dot connects to it.
#
# - The stock NixOS module, no container: it runs on the host's own network,
#   which finding the Dot needs, and it has no access to the NVIDIA cards
#   (the module's DevicePolicy is "closed"). The cost: an integration whose
#   Python packages aren't in extraComponents below can't be added from the
#   page; it needs a line here and a deploy.
# - Reach: the tailnet and the home network, plain HTTP on 8123, like
#   Jellyfin. The home network is needed because the Dot isn't on the tailnet:
#   it fetches each spoken reply from http://<this desktop>:8123. Nothing is
#   public. The home-network rule is IPv4 and one subnet only, so no IPv6
#   address and no other network this desktop is plugged into can reach it.
# - No Tailscale Serve: a proxy needs Home Assistant's trusted_proxies, and
#   since 2026.8 that can't be kept in Nix. An http: block in
#   configuration.yaml is copied once, on trial, and dropped after 5 minutes
#   unless someone confirms it on the page.
# - Location, name, units and time zone are set on the page, never here: this
#   repo is public, and any one of them in Nix locks them all on the page.
# - Speech is not set up: which speech-to-text and voice to run is Riley's
#   pick. wyoming is the connector for local ones. google_translate is left out
#   on purpose: first-time setup would turn it on by itself, and every spoken
#   reply would go to Google.
# - Bluetooth: the stock module turns on BlueZ, so Home Assistant can hear
#   SwitchBot devices through this desktop's own adapter (Riley, Dec 31 2026).
#   BlueZ's defaults stay: other devices can't see this desktop, and nothing
#   connects unless it is paired from this desktop.
# - SwitchBot's token and secret are typed on the page, never here.
# - The page's notice about orjson security holes goes by the version number.
#   This package already loads meteorjson, the fixed copy, in orjson's place.
# - State: /var/lib/hass (SQLite). No backup outside this computer exists.
#
# https://github.com/NixOS/nixpkgs/blob/nixos-26.11/nixos/modules/services/home-automation/home-assistant.nix
# https://github.com/HuskerMinion/techo5-dot/blob/main/docs/install-biscuit.md
# https://github.com/HuskerMinion/techo5/blob/main/docs/getting-started.md
{ config, lib, ... }:
let
  cfg = config.my.apps.home-assistant;
  hp = config.my.monitoring.homepage.link;
  # Home Assistant's own default. Its port is set on its page, not in Nix.
  port = 8123;
in
{
  options.my.apps.home-assistant = {
    enable = lib.mkEnableOption "Home Assistant";

    lanSubnet = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[0-9.]+/[0-9]+");
      default = null;
      example = "192.168.1.0/24";
      description = "Home-network IPv4 range that may reach Home Assistant. null keeps it to the tailnet; the Echo Dot needs the home network.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Homepage card (monitoring/homepage); the number keeps its place on the page.
    my.monitoring.homepage.cards.Infra = lib.mkOrder 570 [
      (hp.card "Home Assistant" {
        icon = hp.icon "home-assistant";
        href = hp.plain hp.desktopIp port;
        description = "Smart home and the Echo Dot";
        siteMonitor = hp.local port "/manifest.json";
      })
    ];

    # Phone alert when this stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks."Home Assistant" = {
      url = hp.local port "/manifest.json";
      unit = "home-assistant.service";
    };

    services.home-assistant = {
      enable = true;
      extraComponents = [
        # First-time setup.
        "default_config"
        "met"
        "radio_browser"
        "shopping_list"
        # The Echo Dot.
        "esphome"
        # Local speech servers, once Riley picks them.
        "wyoming"
        # SwitchBot over this desktop's Bluetooth, and through SwitchBot's cloud.
        "switchbot"
        "switchbot_cloud"
      ];
      config = {
        default_config = { };
        # null: see "Location" above. The stock module would fill this in.
        homeassistant.time_zone = null;
        # What's made on the page is saved in these files.
        automation = "!include automations.yaml";
        scene = "!include scenes.yaml";
        script = "!include scripts.yaml";
      };
    };

    # Home Assistant won't start normally if an included file is missing.
    systemd.services.home-assistant.preStart = lib.mkBefore ''
      for file in automations scenes scripts; do
        [ -e "${config.services.home-assistant.configDir}/$file.yaml" ] \
          || touch "${config.services.home-assistant.configDir}/$file.yaml"
      done
    '';

    networking.firewall = {
      interfaces.tailscale0.allowedTCPPorts = [ port ];
      # IPv4 only (iptables, not ip46tables). 5353/udp is mDNS, how Home
      # Assistant finds the Dot. Runs before the firewall's final refuse.
      extraCommands = lib.mkIf (cfg.lanSubnet != null) ''
        iptables -w -A nixos-fw -i ${config.my.lanInterface} -s ${cfg.lanSubnet} -p tcp --dport ${toString port} -j nixos-fw-accept
        iptables -w -A nixos-fw -i ${config.my.lanInterface} -s ${cfg.lanSubnet} -p udp --dport 5353 -j nixos-fw-accept
      '';
    };
  };
}
