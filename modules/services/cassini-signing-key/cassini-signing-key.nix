# Cassini's signing key: the one key every release build of the Cassini app is
# signed with, for as long as the app exists (Riley's pick, Dec 2 2026: kept
# in Nix-forge, encrypted). Android only installs an update signed with the
# same key as the app already on the phone, and passkeys check the key's
# fingerprint, so this key never changes.
#
# secrets/cassini-keystore.age           PKCS12 keystore, alias "cassini",
#                                        RSA 4096, valid to Nov 2056
# secrets/cassini-keystore-password.age  its password (store and key)
#
# Both decrypt to /run/agenix, root-only, or readable by readerGroup too
# (the release runner in modules/services/cassini-release).
#
# cert.pem beside this file is the key's public certificate. It is public by
# nature (it ships inside every copy of the app). certSha256 below is its
# fingerprint, the value the passkey file (assetlinks.json) will carry.
#
# cassini-signing-key-check runs at boot and whenever either file changes: it
# opens the keystore with its password and checks that the key inside matches
# cert.pem. A wrong key or password makes it fail, and the deploy report
# counts a failed unit, so a broken key shows up on the deploy, not on the
# day of a release.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.cassini-signing-key;
  cert = ./cert.pem;
  ks = config.age.secrets.cassini-keystore.path;
  pw = config.age.secrets.cassini-keystore-password.path;
  openssl = lib.getExe pkgs.openssl;
in
{
  options.my.services.cassini-signing-key = {
    enable = lib.mkEnableOption "Cassini's app signing key (decrypted root-only, checked at boot)";
    certSha256 = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "926AE336DC04AB33FCF698239D7A368DAC6D1191BA0EB01B499C5C8D811BD773";
      description = "SHA-256 of cert.pem in DER form: the Cassini app's signing-certificate fingerprint.";
    };
    readerGroup = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "A group that may read the decrypted key and password (the release runner's). Null keeps both root-only.";
    };
  };

  config = lib.mkIf cfg.enable {
    age.secrets.cassini-keystore = {
      file = ../../../secrets/cassini-keystore.age;
      owner = "root";
      group = if cfg.readerGroup == null then "root" else cfg.readerGroup;
      mode = if cfg.readerGroup == null then "0400" else "0440";
    };
    age.secrets.cassini-keystore-password = {
      file = ../../../secrets/cassini-keystore-password.age;
      owner = "root";
      group = if cfg.readerGroup == null then "root" else cfg.readerGroup;
      mode = if cfg.readerGroup == null then "0400" else "0440";
    };

    systemd.services.cassini-signing-key-check = {
      description = "Check that Cassini's signing key opens and matches its certificate";
      wantedBy = [ "multi-user.target" ];
      restartTriggers = [
        config.age.secrets.cassini-keystore.file
        config.age.secrets.cassini-keystore-password.file
        cert
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        PrivateNetwork = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        NoNewPrivileges = true;
        UMask = "0077";
      };
      path = [ pkgs.coreutils ];
      script = ''
        set -euo pipefail
        want="${cfg.certSha256}"

        committed="$(${openssl} x509 -in ${cert} -outform der | sha256sum | cut -d' ' -f1)"
        if [ "''${committed^^}" != "$want" ]; then
          echo "cert.pem fingerprint ''${committed^^} is not certSha256 $want" >&2
          exit 1
        fi

        # Opens with the password (checks the keystore's MAC too).
        ${openssl} pkcs12 -in ${ks} -passin file:${pw} -noout

        inside="$(${openssl} pkcs12 -in ${ks} -passin file:${pw} -nokeys -clcerts \
          | ${openssl} x509 -outform der | sha256sum | cut -d' ' -f1)"
        if [ "''${inside^^}" != "$want" ]; then
          echo "keystore certificate ''${inside^^} is not certSha256 $want" >&2
          exit 1
        fi

        # The private key in the keystore belongs to that certificate.
        key_pub="$(${openssl} pkcs12 -in ${ks} -passin file:${pw} -nocerts -nodes \
          | ${openssl} pkey -pubout | sha256sum | cut -d' ' -f1)"
        cert_pub="$(${openssl} x509 -in ${cert} -pubkey -noout | sha256sum | cut -d' ' -f1)"
        if [ "$key_pub" != "$cert_pub" ]; then
          echo "the keystore's private key does not match cert.pem" >&2
          exit 1
        fi

        echo "Cassini signing key OK: $want"
      '';
    };
  };
}
