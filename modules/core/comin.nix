# Comin: pulls riley1802/Nix-forge and switches this machine to each new commit on main.
# main only moves when the GitHub check is green (staging -> check -> promote).
# Rollback: git revert on staging and push; never force-push main (Comin refuses it).
{ inputs, pkgs, ... }:
{
  services.comin = {
    enable = true;
    # Comin 0.14.0 checks a new build against the deploy before the last one,
    # so a change that undoes the latest one (a revert) is skipped and never
    # deployed. The patch is upstream's fix (nlewo/comin commit 9f2ada8,
    # Oct 12 2026), cut down to its one changed line. Drop it once a Comin
    # release includes that commit.
    package = inputs.comin.packages.${pkgs.stdenv.hostPlatform.system}.comin.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./comin-skip-revert.patch ];
    });
    # Metrics stay on localhost so nothing off-box can scrape Comin.
    exporter.listen_address = "127.0.0.1";
    remotes = [
      {
        name = "origin";
        # SSH over port 443 so it works on any network.
        url = "ssh://git@ssh.github.com:443/riley1802/Nix-forge.git";
        branches.main.name = "main";
        # Empty = no testing branch. The GitHub check gates main instead.
        branches.testing.name = "";
        poller.period = 60;
        # Root-only read-only GitHub deploy key at auth.ssh_deploy_key_path.
        auth.username = "git";
        auth.ssh_deploy_key_path = "/var/lib/comin-auth/deploy_key";
      }
    ];
  };

  # GitHub's published Ed25519 host key, also served by ssh.github.com:443
  # (SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU).
  programs.ssh.knownHosts."ssh.github.com" = {
    hostNames = [ "[ssh.github.com]:443" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
  };
}
