# Local packages/ plus selected nixpkgs-unstable overrides.
#
# Most were picked while the system was on nixos-26.05. NixOS 26.11 has
# caught up or passed them (Sonarr 5.0.0, Radarr 7.0.3, Immich 3.4.3, Maestro
# 2.12.1, T3 Code 0.1.8, OpenCode 2.3.0). They stay on the pin through the
# move to 26.11, so it changes no more databases than it has to; dropping
# them is a separate step. "nixos-26.05" below is why each one started.
{ inputs, lib, ... }:
let
  unstable = import inputs.nixpkgs-unstable {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };
  # github-runner: GitHub stops running jobs on 2.337.0 (the nixpkgs pin)
  # on Dec 25 2026. This input is nixos-26.11, 2.338.2.
  runnerPkgs = import inputs.nixpkgs-github-runner { system = "x86_64-linux"; };
in
{
  # Cursor, Radarr, and Sonarr come from unstable. nixos-26.05 Sonarr is
  # 4.0.19.2979, and the app was warning that 4.0.20.3014 was out. That
  # version is the sonarr package on this unstable pin. Lidarr's current
  # release is not packaged yet, so use the official build in
  # packages/lidarr.nix.
  # rustdesk-flutter is the Wayland Flutter client (1.5.0). nixos-26.05
  # rustdesk is the old Sciter client and must not be used for Plasma Wayland.
  # Immich comes from unstable because nixos-26.05 has 2.7.5, which
  # is marked insecure, and phone apps need 3.x. The unstable pin's
  # package is 3.3.5. machine-learning is passthru on that package,
  # and both derivations set mainProgram, so the 26.05 module's
  # lib.getExe calls keep server and ML on the same release.
  # https://github.com/NixOS/nixpkgs/blob/6713828a351efa628b025a1adf7f43cbf8597513/pkgs/by-name/im/immich/package.nix
  # https://github.com/NixOS/nixpkgs/blob/31ecbaca1bdefa45dffc409f0250bd8039ea0010/pkgs/by-name/im/immich/package.nix
  # maestro (Android UI test flows + its MCP server): nixos-26.05 is 2.5.1;
  # this pin is 2.11.0.
  # claude-code: nixos-26.05 is 2.1.223; Remote Control sessions from Claude
  # chats need 2.1.302 or newer. This pin is 2.1.311; the package below takes
  # the pin's claude-code with a newer release manifest (see there).
  # t3code + opencode (agents/t3code): nixos-26.05 has t3code 0.0.24 and
  # opencode 1.15.10. T3 Code's docs want OpenCode 2.0.18 or newer for full
  # support, and its docs say to use pkgs.t3code from unstable: t3code 0.1.2,
  # opencode 2.1.4 on this pin.
  nixpkgs.overlays = [
    (
      _final: prev:
      lib.packagesFromDirectoryRecursive {
        inherit (prev) callPackage;
        directory = ../../packages;
      }
      // {
        inherit (runnerPkgs) github-runner;
        inherit (unstable)
          radarr
          sonarr
          immich
          rustdesk-flutter
          maestro
          t3code
          opencode
          ;
        # claude-code: the pin's package (2.1.311) with the 2.1.358 release
        # (Dec 24 2026; nixpkgs master has the same). The package reads only
        # the version and this platform's file and checksum from the manifest.
        # To bump: version from
        # https://downloads.claude.ai/claude-code-releases/latest, then
        # binary and checksum of platforms."linux-x64" in
        # https://downloads.claude.ai/claude-code-releases/<version>/manifest.zst.json
        claude-code = unstable.claude-code.override {
          manifest = {
            version = "2.1.358";
            platforms."linux-x64" = {
              binary = "claude.zst";
              checksum = "b6c7bb2d1f4e027908d26d995486368c4e28b394a9f2534d3dadfbc1660b3612";
            };
          };
        };
        # SearXNG (agents/searxng): nixos-26.05 is 0-unstable-2026-05-16, from
        # before upstream moved to curl_cffi browser impersonation, so
        # DuckDuckGo, Brave and Startpage answered it with CAPTCHAs and 429s.
        # The unstable pin (2026-10-13) predates the Nov-Dec DuckDuckGo,
        # Startpage, Google, Brave and Qwant fixes, so take its package with
        # a newer source. requirements.txt pins newer patch releases than
        # the pin has; the versions are dropped and the code is tested on
        # the desktop (docs/guides/searxng.md, Tested).
        # To bump: newest commit on https://github.com/searxng/searxng,
        # nix run nixpkgs#nix-prefetch-github -- searxng searxng --rev <rev>
        searxng = unstable.searxng.overridePythonAttrs (_old: {
          version = "0-unstable-2026-12-23";
          src = unstable.fetchFromGitHub {
            owner = "searxng";
            repo = "searxng";
            rev = "83df62b08fba75f8bc54de31e44a105291cbd125";
            hash = "sha256-aSwtzAW3k0dj9fqcWcPdJg8nHneKlYyjmaGOnK4FkAQ=";
          };
          postPatch = ''
            sed -i -E 's/[<>=]=.*//' requirements.txt
          '';
        });
        code-cursor = unstable.code-cursor.overrideAttrs (
          old:
          let
            version = "3.32.25";
            # Unstable's patchelf 0.19.2 rewrites this binary with overlapping
            # LOAD segments, so ld.so dies in dl_main (SEGV) before main.
            # Canvas compiles with this helper (`esbuild --service --ping`).
            # patchelf 0.15.2 from the system nixpkgs leaves the ELF loadable.
            nodeRpath = lib.makeLibraryPath [
              unstable.stdenv.cc.cc.lib
              unstable.stdenv.cc.cc.libgcc
            ];
          in
          {
            inherit version;
            # Pinned by hand (Riley, Dec 4 2026: newest stable, ahead of
            # nixpkgs). To bump: take version and downloadUrl from
            # https://api2.cursor.sh/updates/api/download/stable/linux-x64/cursor
            # (the source nixpkgs' own update script reads), then
            # nix-prefetch-url the AppImage for the hash.
            src = unstable.appimageTools.extract {
              pname = "cursor";
              inherit version;
              src = unstable.fetchurl {
                url = "https://downloads.cursor.com/production/d3b7354f6e7809088c6623719f50cfbdf33a048f/linux/x64/Cursor-3.32.25-x86_64.AppImage";
                hash = "sha256-EQ0SPKksynuZabiErN6XDUeYNVd0r/ddz1dtl0M3SrA=";
              };
            };
            sourceRoot = "cursor-${version}-extracted/usr/share/cursor";
            # From 3.32, Cursor keeps its ripgrep under @cursor/ripgrep-linux-x64,
            # not @vscode/ripgrep, so nixpkgs' postPatch step that swaps in the system
            # ripgrep has to point there. The assert fails the build if
            # nixpkgs changes that step, instead of silently skipping it.
            postPatch =
              let
                bundled = "@vscode/ripgrep/bin/rg";
              in
              assert lib.hasInfix bundled old.postPatch;
              builtins.replaceStrings [ bundled ] [ "@cursor/ripgrep-linux-x64/bin/rg" ] old.postPatch;
            postFixup = (old.postFixup or "") + ''
              node="$out/lib/cursor/resources/app/resources/helpers/node"
              cp -f "$src/usr/share/cursor/resources/app/resources/helpers/node" "$node"
              chmod u+w "$node"
              ${prev.patchelf}/bin/patchelf \
                --set-interpreter "$(< "$NIX_CC/nix-support/dynamic-linker")" \
                "$node"
              ${prev.patchelf}/bin/patchelf \
                --set-rpath "${nodeRpath}" \
                "$node"
              "$node" --version
            '';
          }
        );
      }
    )
  ];
}
