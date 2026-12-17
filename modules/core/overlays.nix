# Local packages/ plus selected nixpkgs-unstable overrides (not only 26.05 replacements).
{ inputs, lib, ... }:
let
  unstable = import inputs.nixpkgs-unstable {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };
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
  # pi-coding-agent: nixos-26.05 is 0.75.4; this pin is 1.4.0, which has
  # models.json and ~/.pi/agent/skills.
  # maestro (Android UI test flows + its MCP server): nixos-26.05 is 2.5.1;
  # this pin is 2.11.0.
  # claude-code: nixos-26.05 is 2.1.223; Remote Control sessions from Claude
  # chats need 2.1.302 or newer, and this pin is 2.1.311.
  # qwen-code (Qwen's terminal agent, drives Android tests with Qwen3.6):
  # nixos-26.05 is 0.16.0; this pin is 0.26.0, which has modelProviders and
  # picture input for OpenAI-style servers like PolyStrata.
  # gemini-cli (Google's terminal agent, builds Cassini's job plans):
  # nixos-26.05 is 0.25.2; this pin is 0.47.0.
  nixpkgs.overlays = [
    (
      _final: prev:
      lib.packagesFromDirectoryRecursive {
        inherit (prev) callPackage;
        directory = ../../packages;
      }
      // {
        inherit (unstable)
          radarr
          sonarr
          immich
          rustdesk-flutter
          pi-coding-agent
          maestro
          claude-code
          qwen-code
          gemini-cli
          ;
        code-cursor = unstable.code-cursor.overrideAttrs (
          old:
          let
            version = "3.32.25";
            # Unstable's patchelf 0.19.2 rewrites this binary with overlapping
            # LOAD segments, so ld.so dies in dl_main (SEGV) before main.
            # Canvas compiles with this helper (`esbuild --service --ping`).
            # patchelf 0.15.2 from nixos-26.05 leaves the ELF loadable.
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
