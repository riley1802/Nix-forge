# Steam. Games and Wallpaper Engine stay on disk at /games/steam-library.
# https://wiki.nixos.org/wiki/Steam
{ config, lib, ... }:
let
  cfg = config.my.gaming.steam;
  user = config.my.user;
  library = "/games/steam-library";
in
{
  options.my.gaming.steam.enable = lib.mkEnableOption "Steam";

  config = lib.mkIf cfg.enable {
    programs.steam.enable = true;

    # A library under the Nix store disappeared on rebuild. steamapps is
    # Steam's default library, including Wallpaper Engine and Proton prefixes.
    systemd.tmpfiles.rules = [
      "d /games 0755 root root - -"
      "d ${library} 0755 ${user} users - -"
      "d ${library}/steamapps 0755 ${user} users - -"
      "d /home/${user}/.local/share/Steam 0755 ${user} users - -"
      "L+ /home/${user}/.local/share/Steam/steamapps - - - - ${library}/steamapps"
    ];
  };
}
