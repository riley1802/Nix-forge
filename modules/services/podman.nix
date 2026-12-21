# Podman: the container engine for every OCI container in Nix-forge.
# Replaces Docker (Riley's call, Dec 2: "Podman only").
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/virtualisation/podman/default.nix
{ config, lib, ... }:
let
  cfg = config.my.services.podman;
  # A published port that names no address listens on every address, and
  # Podman's port rules skip the NixOS firewall, so it would be open on the
  # home network. Every port must start with 127.0.0.1: so it stays on this
  # computer; Tailscale serve publishes what the tailnet needs.
  openPorts = lib.concatLists (
    lib.mapAttrsToList (
      name: c: map (p: "${name}: ${p}") (lib.filter (p: !lib.hasPrefix "127.0.0.1:" p) c.ports)
    ) config.virtualisation.oci-containers.containers
  );
in
{
  options.my.services.podman.enable = lib.mkEnableOption "Podman";

  config = lib.mkIf cfg.enable {
    virtualisation.podman = {
      enable = true;
      # Serves Podman's Docker-compatible API on /run/docker.sock, so tools
      # that expect Docker (docker-compose, Portainer) work on Podman.
      # Only members of the podman group can use it.
      dockerSocket.enable = true;
    };
    virtualisation.oci-containers.backend = "podman";

    assertions = [
      {
        assertion = openPorts == [ ];
        message = "services/podman: publish container ports on 127.0.0.1 only. Open now: ${lib.concatStringsSep ", " openPorts}";
      }
    ];
  };
}
