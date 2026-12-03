# Google Antigravity CLI (agy).
# Vendor binary tarball; version, URL, and hash are pinned in this expression.
# Riley's pick (Dec 3 2026): newest build from Google's release feed, bumped by
# hand. Nix-forge's unstable pin only has 1.4.8. To bump: read
# https://storage.googleapis.com/antigravity-public/antigravity-cli/latest, then
# <that version>/manifest.json; its linux-x64 url and sha512 go below (hash as SRI).
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
}:

stdenv.mkDerivation (_finalAttrs: {
  pname = "agy";
  version = "1.5.24";

  src = fetchurl {
    url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.24-6142427317272576/linux-x64/cli_linux_x64.tar.gz";
    hash = "sha512-7N10oQ2Z/SFN19sjz73JVsIz5pIlxBMaCyiQLWU3/dzQ6ppG3lrjIoq0BtGh8BNQg3TQGL+tmFXkMmw0yayEIg==";
  };

  nativeBuildInputs = [ patchelf ];

  dontStrip = true;
  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    tar -xOf $src antigravity > $out/bin/agy
    chmod +x $out/bin/agy
    patchelf --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" $out/bin/agy
    runHook postInstall
  '';

  meta = {
    description = "Google Antigravity CLI";
    homepage = "https://antigravity.google";
    license = lib.licenses.unfree;
    mainProgram = "agy";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
})
