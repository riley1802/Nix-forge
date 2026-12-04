# AV1 trial: a one-time test before Riley picks the re-encode loop.
#
# Riley picked AV1 on the CPU (SVT-AV1) on Dec 3 2026, after having had
# playback and decode trouble with AV1 before, and asked for one whole movie
# to be encoded, timed and played, to see where that trouble comes from:
#
#   av1-trial-<runId>  encodes one whole movie (about an hour or more, see
#                      trial.sh for how it is picked, or set `movie`) to
#                      10-bit AV1 on the CPU. It times the encode and reports
#                      size, VMAF quality and decode speed. The copy goes to
#                      "AV1 Trial - <movie>" in the movie library, so Jellyfin
#                      shows it next to the original. The movie itself is only
#                      read; nothing is replaced or deleted.
#   av1-trial-qsv      checks, as the jellyfin user and with Jellyfin's own
#                      ffmpeg, whether QuickSync works: the iGPU and its
#                      driver, the render node, vainfo, Jellyfin's saved
#                      settings, and real AV1 decode and transcode tests. Every
#                      5 minutes it also notes how Jellyfin served the latest
#                      plays (transcode, remux or direct play) and why.
#
# Both write to world-readable state directories, because the GitHub runner
# cannot read the journal; the av1-trial-report workflow prints them.
# PLAYBACK-TEST.md is the per-device playback test.
#
# The encode unit's name carries the runId, so a deploy starts a new run and
# never restarts one that is under way (restartIfChanged = false). It is
# Type=exec, so the deploy does not wait for it, and it runs at the lowest
# CPU and disk priority. Change runId to run it again. Turn the module off
# when the test is done; the AV1 copy stays until Riley says to remove it.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.arr.av1-trial;
  library = "/vault/media/library/movies";

  trial = pkgs.writeShellApplication {
    name = "av1-trial";
    # ffmpeg-full has SVT-AV1, dav1d and libvmaf; ffmpeg-headless has no VMAF.
    runtimeInputs = [
      pkgs.ffmpeg-full
      pkgs.jq
      pkgs.coreutils
      pkgs.gawk
      pkgs.findutils
    ];
    text = builtins.readFile ./trial.sh;
  };

  qsvCheck = pkgs.writeShellApplication {
    name = "av1-trial-qsv";
    runtimeInputs = [
      pkgs.libva-utils
      pkgs.coreutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.findutils
    ];
    text = builtins.readFile ./hwcheck.sh;
  };
in
{
  options.my.services.arr.av1-trial = {
    enable = lib.mkEnableOption "the one-time AV1 trial encode of a whole movie and the QuickSync check";

    runId = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9-]+";
      default = "1";
      description = "Change this to run the trial again.";
    };

    movie = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "Arrival (2016)/Arrival (2016) Bluray-1080p.mkv";
      description = "Movie file to encode, relative to the movie library. Empty picks one (see trial.sh).";
    };

    preset = lib.mkOption {
      type = lib.types.ints.between 0 13;
      default = 4;
      description = "SVT-AV1 preset (lower is slower and a little smaller).";
    };

    crf = lib.mkOption {
      type = lib.types.ints.between 1 63;
      default = 28;
      description = "SVT-AV1 CRF (lower is bigger and better).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.arr.media.enable && config.my.services.arr.jellyfin.enable;
        message = "services/arr/av1-trial needs services/arr/media and services/arr/jellyfin";
      }
    ];

    # In the media group, like Radarr, so it can read the library and write
    # the trial folder through the bindfs view.
    users.users.av1-trial = {
      isSystemUser = true;
      group = "media";
    };

    systemd = {
      services."av1-trial-${cfg.runId}" = {
        description = "AV1 trial encode of one whole movie (run ${cfg.runId})";
        wantedBy = [ "multi-user.target" ];
        wants = [ "media-directories.service" ];
        after = [ "media-directories.service" ];
        bindsTo = [ "media-directories.service" ];
        restartIfChanged = false;
        environment = {
          LIBRARY = library;
          STATE = "/var/lib/av1-trial";
          RUN_ID = cfg.runId;
          MOVIE = cfg.movie;
          PRESET = toString cfg.preset;
          CRF = toString cfg.crf;
          THREADS_VMAF = "8";
          SVT_VERSION = pkgs.svt-av1.version;
          MIN_SIZE = "300M";
        };
        serviceConfig = {
          Type = "exec";
          User = "av1-trial";
          Group = "media";
          UMask = "0002";
          ExecStart = lib.getExe trial;
          StateDirectory = "av1-trial";
          StateDirectoryMode = "0755";
          # Stay out of the way of Jellyfin, Jarvis and the desktop.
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

      # Same user, devices and environment as Jellyfin (modules/services/arr/jellyfin.nix).
      services.av1-trial-qsv = {
        description = "QuickSync check for the AV1 trial";
        wants = [ "media-directories.service" ];
        after = [
          "media-directories.service"
          "jellyfin.service"
        ];
        environment = config.systemd.services.jellyfin.environment // {
          OUT = "/var/lib/av1-trial-qsv";
          RUN_ID = cfg.runId;
          RENDER = "/dev/dri/by-path/pci-0000:00:02.0-render";
          PCI = "0000:00:02.0";
          FF = "${pkgs.jellyfin-ffmpeg}/bin/ffmpeg";
          ENCODING = "${config.services.jellyfin.configDir}/encoding.xml";
          JF_LOGDIR = config.services.jellyfin.logDir;
          LIBRARY = library;
        };
        serviceConfig = {
          Type = "exec";
          User = config.services.jellyfin.user;
          Group = config.services.jellyfin.group;
          UMask = "0022";
          ExecStart = lib.getExe qsvCheck;
          StateDirectory = "av1-trial-qsv";
          StateDirectoryMode = "0755";
          Nice = 10;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "full";
        };
      };

      timers.av1-trial-qsv = {
        description = "QuickSync check for the AV1 trial, every 5 minutes";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnActiveSec = "1min";
          OnUnitActiveSec = "5min";
        };
      };
    };
  };
}
