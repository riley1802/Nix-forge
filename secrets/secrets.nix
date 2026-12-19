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
  "llama-api-key.age".publicKeys = recipients;
  # The Cassini hub's own PolyStrata key (modules/services/jarvis-hub), Dec 15 2026.
  "cassini-hub-polystrata.age".publicKeys = recipients;
  # FreshRSS API password for Cassini Cards (modules/services/jarvis-hub). Riley creates it.
  "freshrss-api-password.age".publicKeys = recipients;
  # Cassini's app signing key and its password (modules/services/cassini-signing-key).
  # Losing both copies means the installed app can't be updated.
  "cassini-keystore.age".publicKeys = recipients;
  "cassini-keystore-password.age".publicKeys = recipients;
  # Ledger Rush's app signing key and its password (modules/services/ledger-rush-signing-key).
  # Losing both copies means the installed game can't be updated.
  "ledger-rush-keystore.age".publicKeys = recipients;
  "ledger-rush-keystore-password.age".publicKeys = recipients;
  # GitHub fine-grained token (Nix-forge only, Commit statuses: read and write) for the deploy report.
  "github-deploy-status.age".publicKeys = recipients;
  # Grafana secret key (signs stored data source secrets). Riley creates it.
  "grafana-secret-key.age".publicKeys = recipients;
  # Backup (modules/infra/backup.nix). The restic repository password, made
  # by the command in the README; losing it loses the backup.
  "restic-password.age".publicKeys = recipients;
  # The Drive sign-in for the backup (rclone remote "gdrive"), made by drive-signin.
  "rclone-drive.age".publicKeys = recipients;
  # Cassini mail sync (modules/services/cassini-mail.nix). Riley creates these.
  # The files hold account names and passwords. Never commit them in the clear.
  "cassini-mail-mbsyncrc.age".publicKeys = recipients;
  "cassini-mail-imapnotify.age".publicKeys = recipients;
  # oama's config.yaml for the Outlook sign-in (the Microsoft app's client id).
  "cassini-mail-oama.age".publicKeys = recipients;
}
