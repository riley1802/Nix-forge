#!/usr/bin/env bash
# Run as root by the image build, and by make-context.sh to read tools.list.
#   install-tools.sh --plan <tools.list>     print "apt: ..." and "recipe: ..." lines
#   install-tools.sh --apt <package>...      apt-get install them (and name fd)
# Recipes are run by the Containerfile, one layer each (image/recipes/<name>.sh).
set -euo pipefail

case "${1:-}" in
  --plan)
    list="${2:?usage: install-tools.sh --plan <tools.list>}"
    apt_packages=()
    recipes=()
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line#"${line%%[![:space:]]*}"}"
      [[ -z "$line" || "$line" == \#* ]] && continue
      if [[ ! "$line" =~ ^(apt|recipe|base)[[:space:]]+([a-z0-9][a-z0-9+._-]*)[[:space:]]+=\>[[:space:]]+[^[:space:]] ]]; then
        echo "install-tools: $list: not '<apt|recipe|base> <name> => <check>': $line" >&2
        exit 1
      fi
      case "${BASH_REMATCH[1]}" in
        apt) apt_packages+=("${BASH_REMATCH[2]}") ;;
        recipe) recipes+=("${BASH_REMATCH[2]}") ;;
      esac
    done <"$list"
    echo "apt: ${apt_packages[*]}"
    echo "recipe: ${recipes[*]}"
    ;;
  --apt)
    shift
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y --no-install-recommends "$@"
    rm -rf /var/lib/apt/lists/*
    # Debian installs fd as fdfind (another package already owns the name fd).
    if [[ -x /usr/bin/fdfind && ! -e /usr/local/bin/fd ]]; then ln -s /usr/bin/fdfind /usr/local/bin/fd; fi
    ;;
  *)
    echo "usage: install-tools.sh --plan <tools.list> | --apt <package>..." >&2
    exit 2
    ;;
esac
