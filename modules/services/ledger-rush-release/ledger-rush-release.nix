# Ledger Rush release signing on this desktop (Riley's picks, Dec 2 2026:
# the key stays in Nix-forge, encrypted, and a new fine-grained token just
# for Ledger Rush registers a second runner).
#
# The game itself is built on GitHub's machines, unsigned. This runner,
# registered to riley1802/Ledger-rush with the label "ledger-rush", only
# signs that APK with the release key and publishes the GitHub Release, so
# the key never leaves this machine and no game toolchain lives here.
#
# Token: /var/lib/github-runner-auth/ledger-rush-token, root-only, made by
# Riley (fine-grained, Ledger-rush only, Administration: read and write).
# It is read only when the runner registers. Until the file exists the
# runner stays off without failing; a path unit starts it as soon as the
# file appears.
#
# The runner's fixed user is the only non-root reader of the key, through
# its group. Jobs on this runner can read it, so it serves only the private
# Ledger-rush repo.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.ledger-rush-release;
  user = "ledger-rush-runner";
  tokenFile = "/var/lib/github-runner-auth/ledger-rush-token";
in
{
  options.my.services.ledger-rush-release = {
    enable = lib.mkEnableOption "the Ledger Rush release runner (signs and publishes release APKs)";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.ledger-rush-signing-key.enable;
        message = "ledger-rush-release needs my.services.ledger-rush-signing-key.enable";
      }
    ];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      description = "Ledger Rush release runner";
    };
    users.groups.${user} = { };

    my.services.ledger-rush-signing-key.readerGroup = user;

    services.github-runners.ledger-rush = {
      enable = true;
      url = "https://github.com/riley1802/Ledger-rush";
      inherit tokenFile user;
      group = user;
      tokenType = "access";
      name = "nixos-ledger-rush";
      replace = true;
      extraLabels = [ "ledger-rush" ];
      # apksigner signs and verifies, gh publishes the release, openssl and
      # coreutils check the signing certificate's fingerprint.
      extraPackages = [
        pkgs.apksigner
        pkgs.gh
        pkgs.openssl
        pkgs.coreutils
        pkgs.gnused
      ];
    };

    # Off, not failed, until Riley saves the token.
    systemd.services.github-runner-ledger-rush.unitConfig.ConditionPathExists = tokenFile;
    systemd.paths.github-runner-ledger-rush-token = {
      description = "Start the Ledger Rush runner once its token exists";
      wantedBy = [ "multi-user.target" ];
      pathConfig = {
        PathExists = tokenFile;
        Unit = "github-runner-ledger-rush.service";
      };
    };
  };
}
