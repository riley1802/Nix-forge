#!/usr/bin/env bash
# Proves the GitHub lock with a real sign-in, using your own account as the
# "stranger".
#   bash minty/qwen-mcp/lock-test.sh start   refuse everyone, you included
#   (add or reconnect the connector in Claude and sign in: it must fail)
#   bash minty/qwen-mcp/lock-test.sh end     let your account in again; prints the refusals it saw
set -euo pipefail
conf="$HOME/.config/qwen-mcp"
case "${1:-}" in
  start)
    : >"$conf/lock-test"
    echo "RESULT: lock test on; every account is refused until: bash $0 end"
    ;;
  end)
    rm -f "$conf/lock-test"
    echo "== refusals the connector logged in the last hour"
    journalctl --user -u qwen-mcp --since "-1h" --no-pager -o cat | grep 'refused GitHub account' || echo "(none)"
    if journalctl --user -u qwen-mcp --since "-1h" --no-pager -o cat | grep -q 'refused GitHub account.*\[lock test\]'; then
      echo "RESULT: lock test passed; your account is allowed again"
    else
      echo "RESULT: no refusal seen; the lock test didn't run (your account is allowed again)"
    fi
    ;;
  *) echo "usage: $0 start|end"; exit 2 ;;
esac
