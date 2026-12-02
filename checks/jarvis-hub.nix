# The Cassini hub's tests (modules/services/jarvis-hub/tests), run by
# `nix flake check` and so by check.yml before anything reaches staging.
# A throwaway Postgres of the same version as the desktop's, a fake Flint
# a fake router and a software passkey, all on loopback inside the build
# sandbox.
{ pkgs, postgresql }:
let
  python = pkgs.python3.withPackages (ps: [
    ps.asyncpg
    ps.fastapi
    ps.httpx
    ps.pytest
    ps.pytest-asyncio
    ps.uvicorn
    ps.webauthn
    ps.websockets
  ]);
in
pkgs.runCommand "jarvis-hub-tests"
  {
    nativeBuildInputs = [
      python
      postgresql
    ];
  }
  ''
    cp -r ${../modules/services/jarvis-hub} hub
    chmod -R u+w hub
    cd hub
    python3 -m pytest -q -p no:cacheprovider
    touch $out
  ''
