# Self-hosted GitHub Actions runner for riley1802/Nix-forge.
# The check workflow runs on this machine and reuses its /nix/store, so a check
# takes minutes and uses no GitHub Actions minutes.
# The token file is root-only and is read only when the runner (re)registers.
{ pkgs, ... }:
{
  services.github-runners.nix-forge = {
    enable = true;
    url = "https://github.com/riley1802/Nix-forge";
    tokenFile = "/var/lib/github-runner-auth/token";
    name = "nixos";
    # TODO(nix-forge): decide whether replace = true is wanted — this overwrites any runner named "nixos" on re-register
    replace = true;
    extraLabels = [ "nix-forge" ];
    # The lint step pipes file lists through xargs.
    extraPackages = [ pkgs.findutils ];
  };
}
