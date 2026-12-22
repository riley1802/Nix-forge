# Nix: flakes, unfree packages, agenix, GC, and store optimisation.
{ inputs, ... }:
{
  nix = {
    settings.experimental-features = [
      "nix-command"
      "flakes"
    ];

    # Old system versions were never deleted. Weekly collection keeps the last 14 days.
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    # Identical files in /nix/store stay as separate copies until this runs.
    optimise.automatic = true;
  };

  nixpkgs.config.allowUnfree = true;
  environment.systemPackages = [
    inputs.agenix.packages.x86_64-linux.default
  ];
  # The options manual is regenerated on every rebuild. nixctl option replaces man configuration.nix.
  documentation.nixos.enable = false;
}
