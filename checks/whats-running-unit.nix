# Sorting rules of the What's running page, with no computer behind them.
{ pkgs }:
pkgs.runCommand "whats-running-unit" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  cp -r ${../modules/services/whats-running} dir
  python3 -B dir/test_whats_running.py
  touch $out
''
