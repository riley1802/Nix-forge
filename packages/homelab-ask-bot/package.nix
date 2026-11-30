{ lib, rustPlatform }:

# homelab-ask-bot: Riley's Discord DM bridge for the "Ask my homelab" n8n
# workflow. Source is in this folder; Cargo.lock pins every crate, so the
# build needs no network access beyond Nix fetching those crates.
# Crates: twilight 0.18 (Discord gateway + REST), reqwest (local HTTP to n8n),
# rustls with the ring backend and built-in webpki roots (no OpenSSL, no cmake).
# https://github.com/twilight-rs/twilight
# https://nixos.org/manual/nixpkgs/stable/#compiling-rust-applications-with-cargo
rustPlatform.buildRustPackage {
  pname = "homelab-ask-bot";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
    ];
  };

  cargoLock.lockFile = ./Cargo.lock;

  meta = {
    description = "Forwards one person's Discord DMs to a local n8n webhook and replies with the answer";
    license = lib.licenses.mit;
    mainProgram = "homelab-ask-bot";
    platforms = lib.platforms.linux;
  };
}
