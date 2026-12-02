# Cassini release signing on this desktop (Riley's pick, Dec 2 2026: a
# signing runner like Ledger Rush's, so the key stays in Nix-forge,
# encrypted, and a new fine-grained token just for Cassini registers it).
#
# The app itself is built on GitHub's machines, unsigned. This runner,
# registered to riley1802/Cassini with the label "cassini", only signs that
# APK with Cassini's key, checks the certificate and publishes the GitHub
# Release, so the key never leaves this machine and no Android toolchain
# lives here.
#
# Token: /var/lib/github-runner-auth/cassini-token, root-only, made by Riley
# (fine-grained, Cassini only, Administration: read and write). It is read
# only when the runner registers. Until the file exists the runner stays off
# without failing; a path unit starts it as soon as the file appears.
#
# The runner's fixed user is the only non-root reader of the key, through
# its group. Jobs on this runner can read it, so it serves only the private
# Cassini repo.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.cassini-release;
  user = "cassini-runner";
  tokenFile = "/var/lib/github-runner-auth/cassini-token";
in
{
  options.my.services.cassini-release = {
    enable = lib.mkEnableOption "the Cassini release runner (signs and publishes release APKs)";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.cassini-signing-key.enable;
        message = "cassini-release needs my.services.cassini-signing-key.enable";
      }
    ];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      description = "Cassini release runner";
    };
    users.groups.${user} = { };

    my.services.cassini-signing-key.readerGroup = user;

    services.github-runners.cassini = {
      enable = true;
      url = "https://github.com/riley1802/Cassini";
      inherit tokenFile user;
      group = user;
      tokenType = "access";
      name = "nixos-cassini";
      replace = true;
      extraLabels = [ "cassini" ];
      # apksigner signs and verifies, gh publishes the release, coreutils
      # and sed read the signing certificate's fingerprint.
      extraPackages = [
        pkgs.apksigner
        pkgs.gh
        pkgs.coreutils
        pkgs.gnused
      ];
    };

    # Off, not failed, until Riley saves the token.
    systemd.services.github-runner-cassini.unitConfig.ConditionPathExists = tokenFile;
    systemd.paths.github-runner-cassini-token = {
      description = "Start the Cassini runner once its token exists";
      wantedBy = [ "multi-user.target" ];
      pathConfig = {
        PathExists = tokenFile;
        Unit = "github-runner-cassini.service";
      };
    };
  };
}
