# PolyStrata: the local model server for the desktop's Qwen4 (agents/qwen4.nix).
# The engine is the project's own CUDA 13 build, not compiled here; the server
# is Python from the same release. This exact pair was benchmarked on this
# desktop on Dec 28-29 2026 (docs/guides/qwen4-desktop.md).
# To bump: take the tag's commit, and the cuda13 file with its sha256 digest
# from https://github.com/simplexai-labs/PolyStrata/releases, then test both
# cards again. The 1660 SUPER is not a card PolyStrata officially supports.
{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
  makeWrapper,
  patchelf,
  python3,
  unzip,
}:
let
  version = "0.2.20-poly.17";
  # NVIDIA's own CUDA 13 libraries, as published on PyPI.
  wheels = [
    (fetchurl {
      url = "https://files.pythonhosted.org/packages/28/d4/30e630055d8e0f7058cc0d39e562c965d692f4735537d3f02f45d579a280/nvidia_cublas-13.0.2.14-py3-none-manylinux_2_27_x86_64.whl";
      hash = "sha256-DPI4/9vkbADLmqmOe8p0XCI6XKWlPmhqyLPloI/oDWw=";
    })
    (fetchurl {
      url = "https://files.pythonhosted.org/packages/2e/24/d1558f3b68b1d26e706813b1d10aa1d785e4698c425af8db8edc3dced472/nvidia_cuda_runtime-13.0.96-py3-none-manylinux2014_x86_64.manylinux_2_17_x86_64.whl";
      hash = "sha256-f4IlDXeCqiO2z+dl7MfbVUvTwocMQ/PRgh8dGK6/BUg=";
    })
  ];
  python = python3.withPackages (ps: [
    ps.jinja2
    ps.numpy
    ps.pillow
    ps.psutil
    ps.pyyaml
    ps.regex
    ps.requests
    ps.tqdm
  ]);
in
stdenv.mkDerivation {
  pname = "polystrata";
  inherit version;

  src = fetchFromGitHub {
    owner = "simplexai-labs";
    repo = "PolyStrata";
    rev = "bac6c1c3e26990e20ba6a17304d3ef5e5d4be63e"; # v0.2.20-poly.17
    hash = "sha256-zWlOZUYKl24Xfta1ZWli6QRxoa8W5tgldR2VwkA7XFo=";
  };
  engine = fetchurl {
    url = "https://github.com/simplexai-labs/PolyStrata/releases/download/v${version}/strata-poly-linux-x64-cuda13-09460b8a0ef23008.tar.gz";
    hash = "sha256-OqqhgvvxDVi2+eR/S4KtdtAt7jV8Vq30BXGZvaMo0Mw=";
  };

  nativeBuildInputs = [
    makeWrapper
    patchelf
    unzip
  ];

  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/polystrata $out/engine $out/lib $out/bin
    cp -r terminal LICENSE $out/share/polystrata/
    rm -rf $out/share/polystrata/terminal/tests
    tar -xzf $engine -C $out/engine
    patchelf --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" $out/engine/strata-poly
    for wheel in ${lib.escapeShellArgs wheels}; do
      unzip -q -o "$wheel" 'nvidia/cu13/lib/*' -d wheels
    done
    cp wheels/nvidia/cu13/lib/*.so* $out/lib/
    ln -s ${lib.getLib stdenv.cc.cc}/lib/libstdc++.so.6 ${lib.getLib stdenv.cc.cc}/lib/libgcc_s.so.1 $out/lib/
    makeWrapper ${python}/bin/python3 $out/bin/polystrata-server \
      --set PYTHONDONTWRITEBYTECODE 1 \
      --add-flags $out/share/polystrata/terminal/serve/server.py
    makeWrapper ${python}/bin/python3 $out/bin/polystrata-tokenizer \
      --set PYTHONDONTWRITEBYTECODE 1 \
      --add-flags $out/share/polystrata/terminal/tools/strata_tokenizer.py
    runHook postInstall
  '';

  meta = {
    description = "PolyStrata model server with its CUDA 13 engine";
    homepage = "https://github.com/simplexai-labs/PolyStrata";
    # MIT, with NVIDIA's redistributable CUDA libraries beside it.
    license = with lib.licenses; [
      mit
      unfreeRedistributable
    ];
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [
      binaryNativeCode
      fromSource
    ];
  };
}
