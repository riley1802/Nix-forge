# Gemini CLI (Google's terminal coding agent) on the desktop.
#
# Riley's pick, Dec 17 2026: Gemini CLI builds Cassini's job plans
# (docs/build-plan/jobs in the Cassini repo) on the desktop, where the repo,
# the hub tests (nix-shell) and the Android build already are. It was only
# on Minty before; "if itll work better lets use the desktop".
#
# What this module puts on the machine:
# - `gemini`: Gemini CLI from nixpkgs-unstable (see core/overlays.nix;
#   nixos-26.05 is 0.25.2, this pin is 0.47.0).
# Sign-in is Riley's own Google account (his Gemini subscription), done once
# with `gemini` in a terminal; the login stays in ~/.gemini, never in Git.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.dev.gemini-cli;
in
{
  options.my.dev.gemini-cli = {
    enable = lib.mkEnableOption "Gemini CLI, Google's terminal coding agent";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.gemini-cli ];
  };
}
