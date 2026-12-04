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
    # Kept on (Riley, Dec 4 2026). A token, name, label or URL change makes
    # the runner register again, and GitHub still lists the old "nixos"
    # entry; without replace that fails and checks wait until it is deleted
    # by hand. Only this desktop registers as "nixos".
    replace = true;
    extraLabels = [ "nix-forge" ];
    # The lint step pipes file lists through xargs; curl and awk let test
    # jobs check local service health without a nix shell; file identifies
    # downloaded test inputs.
    extraPackages = [
      pkgs.findutils
      pkgs.curl
      pkgs.gawk
      pkgs.file
    ];
    # GPU access for one-off model tests on this machine (Riley's OK, Dec 1).
    # The module's default sandbox hides /dev and runs in a user namespace,
    # where the NVIDIA device nodes are not visible; these open just the
    # NVIDIA nodes, the same way the GPU services do.
    serviceOverrides = {
      PrivateDevices = false;
      PrivateUsers = false;
      DeviceAllow = [
        "/dev/nvidiactl rw"
        "/dev/nvidia0 rw"
        "/dev/nvidia1 rw"
        "/dev/nvidia-uvm rw"
        "/dev/nvidia-uvm-tools rw"
      ];
    };
  };
}
