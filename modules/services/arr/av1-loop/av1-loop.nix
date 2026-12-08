# AV1 loop: converts the movie library to AV1 on the CPU, one movie at a
# time, and replaces each original once the new file has passed every check.
#
# Riley's picks (Dec 8 2026), after the AV1 trial (modules/services/arr/av1-trial):
#   - own script, built so it does not need fixing in three days
#   - SVT-AV1, CRF 26 (one step better than the trial's 28), preset 4 as in
#     the trial, 10-bit
#   - only h264 and VC-1 movies; HEVC and AV1 are left as they are
#   - originals deleted right away, but only after the checks pass. There
#     is no hold folder: a replaced original is gone for good.
#   - only starts a movie between 4 AM and 2 PM (desktop time, America/Chicago)
#
# What keeps it from breaking or looping (all in loop.sh):
#   checks      same length within 1 second, the same number of video, audio,
#               subtitle and attachment tracks, AV1 video, a full decode
#               with no errors, and at least 5% smaller
#   swap        the encode is written in /vault/media/.av1-loop (same file
#               system as the library, outside it, so Jellyfin and Radarr
#               never see it) and renamed over the original in one step,
#               keeping the exact file name Radarr knows
#   skip list   a movie that fails, has read errors or was cut off twice
#               by a crash is never tried again (until Radarr replaces it)
#   resume      a stop or reboot loses only the current encode; the next run
#               starts it over. The timer catches up after a reboot.
#   lock        one encode at a time (systemd plus flock)
#   alerts      ntfy topic "movies", only when something fails
#   limit       the first deploy converts 2 movies and stops, as a test;
#               set limit = 0 once those look right
#
# The runner cannot read the journal, so the state folder is world-readable
# and the av1-loop-report workflow prints it.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.arr.av1-loop;
  media = "/vault/media";

  loop = pkgs.writeShellApplication {
    name = "av1-loop";
    # ffmpeg-full: SVT-AV1 to encode, dav1d to check the result.
    runtimeInputs = [
      pkgs.ffmpeg-full
      pkgs.jq
      pkgs.coreutils
      pkgs.gawk
      pkgs.gnused
      pkgs.gnugrep
      pkgs.findutils
      pkgs.util-linux
      pkgs.curl
    ];
    text = builtins.readFile ./loop.sh;
  };
in
{
  options.my.services.arr.av1-loop = {
    enable = lib.mkEnableOption "the AV1 re-encode loop for the movie library (replaces originals)";

    crf = lib.mkOption {
      type = lib.types.ints.between 1 63;
      default = 26;
      description = "SVT-AV1 CRF. Lower is bigger and better looking.";
    };

    preset = lib.mkOption {
      type = lib.types.ints.between 0 13;
      default = 4;
      description = "SVT-AV1 preset. Lower is slower and a little smaller.";
    };

    codecs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "h264"
        "vc1"
      ];
      description = "Video codecs to convert, as ffprobe names them.";
    };

    hours = lib.mkOption {
      type = lib.types.str;
      default = "04-14";
      example = "";
      description = ''
        Hours (24-hour, desktop time) in which a new movie may be started,
        as "start-end", end not included. "" means any hour. A movie that
        is under way when the window ends is finished.
      '';
    };

    limit = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 2;
      description = "Stop after this many movies in total (a test run). 0 means no limit.";
    };

    minSize = lib.mkOption {
      type = lib.types.str;
      default = "300M";
      description = "Skip files smaller than this (find -size), so extras and samples are left alone.";
    };

    ntfyTopic = lib.mkOption {
      type = lib.types.str;
      default = "movies";
      description = "ntfy topic a failure is posted to. Nothing is sent when all goes well.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.arr.media.enable;
        message = "services/arr/av1-loop needs services/arr/media";
      }
      {
        assertion = config.my.services.ntfy.enable;
        message = "services/arr/av1-loop posts failures to ntfy (services/ntfy)";
      }
    ];

    # In the media group, like Radarr, so it can read and replace files
    # through the bindfs view.
    users.users.av1-loop = {
      isSystemUser = true;
      group = "media";
    };

    systemd = {
      services.av1-loop = {
        description = "AV1 re-encode loop for the movie library";
        wants = [ "media-directories.service" ];
        after = [ "media-directories.service" ];
        bindsTo = [ "media-directories.service" ];
        # A deploy never stops or restarts an encode that is under way; the
        # new settings apply from the next run.
        restartIfChanged = false;
        environment = {
          LIBRARY = "${media}/library/movies";
          WORK = "${media}/.av1-loop";
          STATE = "/var/lib/av1-loop";
          PRESET = toString cfg.preset;
          CRF = toString cfg.crf;
          CODECS = lib.concatStringsSep " " cfg.codecs;
          HOURS = cfg.hours;
          LIMIT = toString cfg.limit;
          MIN_SIZE = cfg.minSize;
          MIN_AGE = "60";
          MAX_TRIES = "2";
          NTFY_URL = "http://127.0.0.1:2586";
          NTFY_TOPIC = cfg.ntfyTopic;
        };
        serviceConfig = {
          Type = "oneshot";
          # One run goes through every movie left, which takes days.
          TimeoutStartSec = "infinity";
          User = "av1-loop";
          Group = "media";
          UMask = "0002";
          ExecStart = lib.getExe loop;
          StateDirectory = "av1-loop";
          StateDirectoryMode = "0755";
          # The publisher token, readable only by this unit
          # (modules/services/ntfy.nix, line "apps_token = ...").
          LoadCredential = "ntfy:${config.age.secrets.ntfy-passwords.path}";
          # Stay out of the way of Jellyfin, the desktop and games.
          Nice = 19;
          CPUSchedulingPolicy = "batch";
          IOSchedulingClass = "idle";
          # Light hardening. /vault/media is a FUSE (bindfs) mount, so the
          # file system is left visible rather than remounted read-only.
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "full";
        };
      };

      timers.av1-loop = {
        description = "Start the AV1 loop every hour (it exits at once outside its hours or when nothing is left)";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "hourly";
          OnBootSec = "15min";
          Persistent = true;
        };
      };
    };
  };
}
