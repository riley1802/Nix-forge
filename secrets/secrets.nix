let
  rileyt = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDCd1Jz+nO1bzSSUY26BAW1Qpy5PISW1XydEhkP9Bl1R";
  nixos = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBKkO4t+GGqZPOiYz4QPFmqBcQzKceLSoguFTHCg5Z2B";
  # Spare key on Minty (~/.ssh/nix-forge-recovery). Opens every secret if the
  # desktop dies. After changing recipients, re-encrypt from the repo root:
  #   AGENIX_RULES=secrets/secrets.nix agenix -r
  minty = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFbFrvCEiw1lZ1ZrB7fTC1E3Iv1HIHfr+gv2EPjRcTiA";
  recipients = [
    rileyt
    nixos
    minty
  ];
in
{
  "pia-credentials.age".publicKeys = recipients;
  "ntfy-auth.age".publicKeys = recipients;
  "ntfy-passwords.age".publicKeys = recipients;
  # Cassini's four files. Cassini was taken off the desktop in Dec 2026, so no
  # module reads them; they are kept so nothing is lost (docs/guides/cassini-removed.md).
  # Its own PolyStrata key.
  "cassini-hub-polystrata.age".publicKeys = recipients;
  # The FreshRSS API password it read feeds with.
  "freshrss-api-password.age".publicKeys = recipients;
  # The app's signing key and its password. The key's public certificate is
  # modules/cassini/cassini-signing-key/cert.pem at commit 319dca9.
  "cassini-keystore.age".publicKeys = recipients;
  "cassini-keystore-password.age".publicKeys = recipients;
  # Ledger Rush's app signing key and its password (modules/dev/ledger-rush-signing-key).
  # Losing both copies means the installed game can't be updated.
  "ledger-rush-keystore.age".publicKeys = recipients;
  "ledger-rush-keystore-password.age".publicKeys = recipients;
  # GitHub fine-grained token (Nix-forge only, Commit statuses: read and write) for the deploy report.
  "github-deploy-status.age".publicKeys = recipients;
}
