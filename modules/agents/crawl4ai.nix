# Crawl4AI: opens a web page in a headless browser and gives it back as clean
# Markdown, for agents to read.
# Riley's picks, Dec 8 2026 (overnight agent / brain-dump thread): research
# goes through local search services on this desktop, SearXNG to search
# (agents/searxng.nix) and Crawl4AI to read the pages. It was removed
# earlier; his pick brings it back (docs/agents/nix-agent.md).
#
# - nixpkgs has no Crawl4AI package, so it runs as the project's own Podman
#   image, pinned by digest so a deploy never pulls something new by surprise.
#   0.9.6 was the newest tag on Docker Hub when this was written (Dec 8 2026,
#   published Nov 20 2026). The image is about 2.3 GB.
# - Published on 127.0.0.1 only. Tailscale Serve gives HTTPS on the same port
#   of the tailnet name (modules/network/tailscale.nix), so Minty's agents can
#   use it; the Cassini hub reaches it on loopback.
# - Since 0.9.0 the server needs a token: every request except GET /health
#   must send "Authorization: Bearer <token>". Without a token it refuses to
#   listen outside the container. The token is made once on this desktop and
#   kept out of git, in /var/lib/crawl4ai/env (root only).
# - Left at Crawl4AI's safe defaults: no hooks, no pages on private or
#   internal addresses, TLS checks on.
#
# https://github.com/unclecode/crawl4ai/blob/v0.9.5/docs/md_v2/core/self-hosting.md
# https://github.com/unclecode/crawl4ai/blob/v0.9.5/deploy/docker/MIGRATION.md
# https://github.com/unclecode/crawl4ai/blob/v0.9.5/SECURITY.md
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.agents.crawl4ai;
  hp = config.my.monitoring.homepage.link;
  stateDir = "/var/lib/crawl4ai";
  envFile = "${stateDir}/env";
  # The oci-containers unit: "<backend>-<name>".
  container = "podman-crawl4ai";
in
{
  options.my.agents.crawl4ai = {
    enable = lib.mkEnableOption "Crawl4AI, web pages to Markdown for agents";
    port = lib.mkOption {
      type = lib.types.port;
      default = 11235;
      description = "Crawl4AI's port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
    };
  };

  config = lib.mkMerge [
    {
      # Crawl4AI: tailnet only, token sign-in. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 610 [
        {
          port = 11235;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.AI = lib.mkOrder 540 [
        (hp.card "Crawl4AI" {
          icon = hp.icon "spider-web";
          href = "${hp.serve 11235}/playground";
          description = "Web pages to Markdown for agents (token needed)";
          siteMonitor = hp.local 11235 "/health";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks.Crawl4AI = {
        url = "http://127.0.0.1:11235/health";
        unit = "podman-crawl4ai.service";
      };

      assertions = [
        {
          assertion = config.my.system.podman.enable;
          message = "agents/crawl4ai runs in Podman; enable system/podman too";
        }
      ];

      virtualisation.oci-containers.containers.crawl4ai = {
        image = "docker.io/unclecode/crawl4ai:0.9.6@sha256:4603d7c4d69769673dfa1214fa9abbcac2a874d4d9af07d784782af528b65c68";
        ports = [ "127.0.0.1:${toString cfg.port}:11235" ];
        environmentFiles = [ envFile ];
        # Chromium needs more shared memory than Podman's 64 MB default.
        extraOptions = [ "--shm-size=1g" ];
      };

      systemd = {
        tmpfiles.rules = [ "d ${stateDir} 0700 root root -" ];
        services.${container} = {
          # Makes the token once, before Podman reads the env file.
          preStart = lib.mkBefore ''
            if [ ! -s ${envFile} ]; then
              (
                umask 077
                printf 'CRAWL4AI_API_TOKEN=%s\n' "$(${pkgs.openssl}/bin/openssl rand -hex 32)" > ${envFile}.new
                mv ${envFile}.new ${envFile}
              )
            fi
          '';
          requires = [ "podman.socket" ];
          after = [
            "podman.socket"
            "network-online.target"
          ];
          # The first start pulls about 2.3 GB; oci-containers sets no start
          # timeout, so the pull can take as long as it needs.
          wants = [ "network-online.target" ];
        };
      };
    })
  ];
}
