# Encrypted DNS forwarder on 127.0.0.1, with MagicDNS for the tailnet zone.
# With AdGuard Home on, it asks that first and Cloudflare only if it's down.
{ config, lib, ... }:
let
  cfg = config.my.network.dnsproxy;
  adguard = config.my.network.adguardhome;
  tailnetUpstream = "[/${tailnetZone}/]100.100.100.100:53";
  cloudflare = [
    "tls://1.1.1.1"
    "tls://1.0.0.1"
  ];
  # nixos.taile9f484.ts.net -> taile9f484.ts.net. MagicDNS is the zone,
  # not this computer's own name.
  tailnetZone = lib.concatStringsSep "." (lib.drop 1 (lib.splitString "." config.my.tailnetHost));
in
{
  options.my.network.dnsproxy.enable = lib.mkEnableOption "encrypted DNS forwarder";

  config = lib.mkIf cfg.enable {
    # Encrypted DNS: a local forwarder on 127.0.0.1 that sends lookups
    # out over TLS (port 853), because plain DNS is blocked for VPN sites.
    # tailscale.nix sets --accept-dns=false, so Tailscale never replaces
    # this forwarder (DNS also stays off in the admin console). The
    # tailnet zone is the exception: MagicDNS at 100.100.100.100 answers
    # names under that zone, which 1.1.1.1 does not know. The zone is
    # my.tailnetHost without the first label.
    # https://github.com/AdguardTeam/dnsproxy#usage
    services.dnsproxy = {
      enable = true;
      settings = {
        listen-addrs = [ "127.0.0.1" ];
        listen-ports = [ 53 ];
        upstream = [
          tailnetUpstream
        ]
        ++ (if adguard.enable then [ "${adguard.localAddress}:53" ] else cloudflare);
      }
      # AdGuard Home (network/adguardhome.nix) blocks ads for this desktop
      # too. When it's down or stuck, the same lookups go straight to
      # Cloudflare: no ad blocking, but DNS keeps working. 2 seconds: a
      # stuck AdGuard Home is tried twice, and programs give up on a lookup
      # after 5 (resolv.conf's default).
      // lib.optionalAttrs adguard.enable {
        fallback = [ tailnetUpstream ] ++ cloudflare;
        timeout = "2s";
      };
    };
    networking.nameservers = [ "127.0.0.1" ];
    networking.networkmanager.dns = "none";
    # This process is the resolver: dnsproxy is ordered before
    # nss-lookup.target so units that wait on it see 127.0.0.1.
    # NetworkManager's online check also needs a resolver; it runs before
    # network-online.
    systemd.services.dnsproxy = {
      after = lib.mkForce [ "network.target" ];
      before = [
        "nss-lookup.target"
        "NetworkManager-wait-online.service"
      ];
      wantedBy = [
        "nss-lookup.target"
        "network-online.target"
      ];
    };
  };
}
