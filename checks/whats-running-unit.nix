# Sorting and alert rules of the What's running page, with no computer behind
# them, then the whole way of an alert to a stand-in phone through a real ntfy.
{ pkgs }:
pkgs.runCommand "whats-running-unit"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.ntfy-sh
    ];
  }
  ''
    cp -r ${../modules/monitoring/whats-running} dir
    python3 -B dir/test_whats_running.py
    python3 -B dir/test_alert_path.py
    touch $out
  ''
