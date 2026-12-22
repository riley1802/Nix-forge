# The Cassini hub's tests (Cassini's backend/hub/tests, at the commit
# modules/cassini/cassini-hub pins), run by `nix flake check` and so by
# check.yml before anything reaches staging.
# A throwaway Postgres of the same version as the desktop's, a fake Flint
# a fake router and a software passkey, all on loopback inside the build
# sandbox.
{
  pkgs,
  postgresql,
  src,
}:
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
pkgs.runCommand "cassini-hub-tests"
  {
    nativeBuildInputs = [
      python
      postgresql
    ];
  }
  ''
    cp -r ${src} hub
    chmod -R u+w hub
    cd hub
    python3 -m pytest -q -p no:cacheprovider
    touch $out
  ''
