{
  description = "Minimal NixOS desktop";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    # Cursor and Radarr are taken from here because nixos-26.05 lags behind.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Local Logitech manager for the MX Master 4. The module installs the
    # package, udev rules, and the graphical-session agent. The packaging
    # flake is the real input; the repository root only aliases it.
    # https://openlogi.org/docs/installation
    openlogi = {
      url = "github:AprilNEA/OpenLogi?dir=packaging";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    comin = {
      url = "github:nlewo/comin/v0.14.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      nixpkgs,
      agenix,
      home-manager,
      openlogi,
      comin,
      ...
    }:
    let
      # Every computer = hosts/NAME/ plus all of modules/.
      mkHost =
        name:
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
            inherit inputs;
          };
          modules = [
            ./hosts/${name}
            ./modules
            agenix.nixosModules.default
            home-manager.nixosModules.home-manager
            openlogi.nixosModules.default
            comin.nixosModules.comin
          ];
        };
    in
    {
      nixosConfigurations.nixos = mkHost "nixos";
      # Tests that `nix flake check` runs (check.yml).
      checks.x86_64-linux = {
        # The Cassini hub's.
        jarvis-hub = import ./checks/jarvis-hub.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          postgresql = inputs.self.nixosConfigurations.nixos.config.services.postgresql.package;
          src = inputs.self.nixosConfigurations.nixos.config.my.services.jarvis-hub.source;
        };
        # The OpenHands night script's.
        openhands-overnight = import ./checks/openhands-overnight.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
        # The OpenHands units' start commands, with the PATH systemd gives them.
        openhands-unit-path = import ./checks/openhands-unit-path.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          nixos = inputs.self.nixosConfigurations.nixos.config;
        };
        # The backup module in a test VM: backs up, prunes, restores.
        whats-running = import ./checks/whats-running.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
        whats-running-unit = import ./checks/whats-running-unit.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
        backup = import ./checks/backup.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
      };
      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixpkgs-fmt;
    };
}
