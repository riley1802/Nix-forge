{ lib, rustPlatform }:

# Discord DM bridge to the "Ask my homelab" n8n workflow; Cargo.lock pins crates for a hermetic build.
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
