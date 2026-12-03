# AV1 trial: a one-time test before Riley picks the re-encode loop.
#
# Riley picked AV1 on the CPU (SVT-AV1) on Dec 3 2026, after having had
# playback and decode trouble with AV1 before. This trial answers where that
# trouble comes from, on his own movies, before anything is re-encoded:
#
#   1. It picks 3 movies from the library (the biggest 4K one, the biggest
#      1080p H.264 one, the biggest 1080p HEVC one, or the biggest others).
#   2. From each it cuts a 3 minute clip (stream copy, from 30% in) and
#      encodes that clip to 10-bit AV1 at each CRF in `crfs`.
#   3. It measures size against the clip, quality with VMAF, encode speed
#      (and the time a whole movie would take), dav1d decode speed on 2
#      threads, and whether HDR10 metadata survived.
#   4. It puts the original clip and the AV1 clips in one folder per movie,
#      "AV1 Trial - <movie>", so Jellyfin shows them as versions of one item
#      and each device can play them back to back (see PLAYBACK-TEST.md).
#
# The movies themselves are only read. Nothing is replaced or deleted. The
# trial folders stay until Riley says to remove them.
#
# It runs once per `runId`; change runId to run it again. The unit name
# carries the runId, so a deploy starts the new run and never restarts a run
# that is under way (restartIfChanged = false). It is Type=exec, so the
# deploy does not wait for it. It runs at the lowest CPU and disk priority.
#
# The report is /var/lib/av1-trial/report.txt (and report.json), readable by
# everyone, because the GitHub runner cannot read the journal; the
# av1-trial-report workflow prints it. A run's own output is service.log.
#
# Expected time on the Core Ultra 7 265K at preset 4: a few minutes per
# 1080p clip and CRF, longer for 4K; the report gives the real numbers.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.arr.av1-trial;
  stateDir = "/var/lib/av1-trial";

  trial = pkgs.writeShellApplication {
    name = "av1-trial";
    # ffmpeg-full has SVT-AV1, dav1d and libvmaf; ffmpeg-headless has no VMAF.
    runtimeInputs = [
      pkgs.ffmpeg-full
      pkgs.jq
      pkgs.coreutils
      pkgs.gawk
      pkgs.findutils
      pkgs.gnugrep
    ];
    text = builtins.readFile ./trial.sh;
  };
in
{
  options.my.services.arr.av1-trial = {
    enable = lib.mkEnableOption "the one-time AV1 test encode of a few movie clips";

    runId = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9-]+";
      default = "1";
      description = "Change this to run the trial again.";
    };

    movies = lib.mkOption {
      type = lib.types.ints.between 1 6;
      default = 3;
      description = "How many movies to test.";
    };

    clipSeconds = lib.mkOption {
      type = lib.types.ints.between 30 600;
      default = 180;
      description = "Length of each clip.";
    };

    preset = lib.mkOption {
      type = lib.types.ints.between 0 13;
      default = 4;
      description = "SVT-AV1 preset (lower is slower and a little smaller).";
    };

    crfs = lib.mkOption {
      type = lib.types.listOf (lib.types.ints.between 1 63);
      default = [
        24
        30
      ];
      description = "One AV1 version per CRF (lower is bigger and better).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.arr.media.enable;
        message = "services/arr/av1-trial needs services/arr/media (nixctl enable services/arr/media)";
      }
    ];

    # In the media group, like Radarr, so it can read the library and write
    # the trial folders through the bindfs view.
    users.users.av1-trial = {
      isSystemUser = true;
      group = "media";
    };

    systemd.services."av1-trial-${cfg.runId}" = {
      description = "AV1 trial encode of a few movie clips (run ${cfg.runId})";
      wantedBy = [ "multi-user.target" ];
      wants = [ "media-directories.service" ];
      after = [ "media-directories.service" ];
      bindsTo = [ "media-directories.service" ];
      restartIfChanged = false;
      environment = {
        LIBRARY = "/vault/media/library/movies";
        STATE = stateDir;
        RUN_ID = cfg.runId;
        CLIP_SECONDS = toString cfg.clipSeconds;
        PRESET = toString cfg.preset;
        CRFS = lib.concatMapStringsSep " " toString cfg.crfs;
        MOVIES = toString cfg.movies;
        THREADS_VMAF = "8";
        MIN_SIZE = "300M";
        SVT_VERSION = pkgs.svt-av1.version;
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
  };
}
