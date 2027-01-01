{
  description = "Minimal NixOS desktop";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # Cursor, Radarr, Sonarr, Immich and a few more (system/overlays.nix).
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # github-runner only (system/overlays.nix): the same branch as nixpkgs,
    # locked newer, so the runner can move on its own when GitHub stops
    # taking an old version, without updating every other package.
    nixpkgs-github-runner.url = "github:NixOS/nixpkgs/nixos-26.11";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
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
        # The What's running page: its own tests, and its units in a test VM.
        whats-running = import ./checks/whats-running.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
        whats-running-unit = import ./checks/whats-running-unit.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
        # The Rust server runs only while Rust is open on Minty: its units in a
        # test VM, and the watcher's own tests.
        rust-server-minty = import ./checks/rust-server-minty.nix {
          # The module names SteamCMD, which is unfree; the test never runs it.
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
        };
        # Ears, brain and voice for Home Assistant, with the real speech models
        # and real speech, in a test VM.
        voice = import ./checks/voice.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
        rust-server-watch = import ./checks/rust-server-watch.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };
      };
      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixpkgs-fmt;
    };
}
