# Comin: pulls riley1802/Nix-forge and switches this machine to each new commit on main.
# main only moves when the GitHub check is green (staging -> check -> promote).
# Rollback: git revert on staging and push; never force-push main (Comin refuses it).
_: {
  services.comin = {
    enable = true;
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
