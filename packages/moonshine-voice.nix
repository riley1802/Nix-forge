# Moonshine's own speech-to-text library (MIT), for apps/voice. It isn't in
# nixpkgs, and it ships its engine ready-built, so this takes the official
# wheel from PyPI and points it at this system's libraries.
# To bump: file and sha256 from https://pypi.org/project/moonshine-voice/#files,
# then look for a newer model in packages/moonshine-model.nix.
{
  lib,
  stdenv,
  fetchurl,
  python3Packages,
  autoPatchelfHook,
}:
python3Packages.buildPythonPackage {
  pname = "moonshine-voice";
  version = "0.1.6";
  format = "wheel";

  src = fetchurl {
    url = "https://files.pythonhosted.org/packages/54/47/20993e0676642cf05273b6b2fed13076a5b4028156c938dd86136bb71797/moonshine_voice-0.1.6-py3-none-manylinux_2_34_x86_64.whl";
    hash = "sha256-BOQ485OvP5Y6x5iCBPN50EqciUmAFZXKtL1op87t9sc=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];

  dependencies = with python3Packages; [
    filelock
    google-crc32c
    numpy
    platformdirs
    requests
    sounddevice
    tqdm
  ];

  pythonImportsCheck = [ "moonshine_voice" ];

  meta = {
    description = "Moonshine speech-to-text";
    homepage = "https://github.com/moonshine-ai/moonshine";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
