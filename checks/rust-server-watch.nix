# The Rust watcher for Minty, with a made-up process list and a stand-in ssh.
{ pkgs }:
pkgs.runCommand "rust-server-watch"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.shellcheck
    ];
  }
  ''
    cp -r ${../minty/rust-server-watch} dir
    python3 -B dir/test_rust_server_watch.py
    shellcheck dir/install.sh
    touch $out
  ''
