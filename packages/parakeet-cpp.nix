{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  ninja,
  autoAddDriverRunpath,
  cudaPackages,
  # Off only for a quick CPU build to test the packaging; the desktop uses CUDA.
  cudaSupport ? true,
}:

let
  # CUDA needs the toolkit's stdenv, or the result fails to link libstdc++.
  # Same as packages/llama-cpp.nix.
  effectiveStdenv = if cudaSupport then cudaPackages.backendStdenv else stdenv;
  inherit (lib) cmakeBool cmakeFeature;

  # ggml at the commit parakeet.cpp v0.6.1 pins as third_party/ggml.
  # fetchFromGitHub leaves submodule directories empty, so it is copied in
  # after unpack. The sound-tagging and speaker-ID submodules are not built.
  ggmlSrc = fetchFromGitHub {
    owner = "ggml-org";
    repo = "ggml";
    rev = "e705c5fed490514458bdd2eaddc43bd098fcce9b";
    hash = "sha256-yUd/9uk9utNqkM2V/IIkcNuEojBJQwAOEEUbBPDsNCE=";
  };
in
effectiveStdenv.mkDerivation (finalAttrs: {
  pname = "parakeet-cpp";
  version = "0.6.1";

  # C++ runtime for Parakeet TDT speech models (Fluid Speech Pro), with an
  # OpenAI-compatible transcription server.
  # https://github.com/mudler/parakeet.cpp/releases/tag/v0.6.1
  src = fetchFromGitHub {
    owner = "mudler";
    repo = "parakeet.cpp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-FxcdAnt5wVvbo4tIgSqXCkgWIUm5iOF3Fr3X4qsroPQ=";
  };

  postUnpack = ''
    rm -rf "$sourceRoot/third_party/ggml"
    cp -r --no-preserve=mode ${ggmlSrc} "$sourceRoot/third_party/ggml"
  '';

  # The project patches ggml at configure time with scripts/apply_ggml_patches.sh,
  # which needs third_party/ggml to be a git checkout and, when it is not, only
  # warns, so the patches would be skipped without failing the build. Apply
  # them here instead, so a patch that no longer fits stops the build, and
  # remove the script so CMake skips that step.
  postPatch = ''
    for p in third_party/ggml-patches/*.patch; do
      patch -p1 -d third_party/ggml < "$p"
    done
    rm scripts/apply_ggml_patches.sh
  '';

  nativeBuildInputs = [
    cmake
    ninja
  ]
  ++ lib.optionals cudaSupport [
    cudaPackages.cuda_nvcc
    autoAddDriverRunpath
  ];

  buildInputs = lib.optionals cudaSupport [
    cudaPackages.cuda_cccl
    cudaPackages.cuda_cudart
    cudaPackages.libcublas
  ];

  cmakeFlags = [
    (cmakeBool "PARAKEET_BUILD_SERVER" true)
    (cmakeBool "PARAKEET_BUILD_CLI" true)
    (cmakeBool "PARAKEET_BUILD_TESTS" false)
    (cmakeBool "PARAKEET_WITH_CED" false)
    (cmakeBool "PARAKEET_WITH_VOICEDETECT" false)
    (cmakeBool "PARAKEET_GGML_CUDA" cudaSupport)
    # The project turns -march=native on unless this is set, which would bake
    # the build machine into the binary.
    (cmakeBool "GGML_NATIVE" false)
    # The binaries are copied out of the build tree (no install rules), so
    # ggml is linked in statically and the build directory is kept out of
    # their library path.
    (cmakeBool "BUILD_SHARED_LIBS" false)
    (cmakeBool "CMAKE_SKIP_BUILD_RPATH" true)
  ]
  ++ lib.optionals cudaSupport [
    (cmakeBool "GGML_CUDA_NCCL" false)
    # The GTX 1660 (Turing, 7.5) and the RTX 3050 (Ampere, 8.6); which one
    # runs it is set when the service is turned on.
    (cmakeFeature "CMAKE_CUDA_ARCHITECTURES" "75;86")
  ];

  # The project has no install rules.
  installPhase = ''
    runHook preInstall
    install -Dm755 examples/server/parakeet-server "$out/bin/parakeet-server"
    install -Dm755 examples/cli/parakeet-cli "$out/bin/parakeet-cli"
    runHook postInstall
  '';

  doCheck = false;

  meta = {
    description = "C++ inference for Parakeet TDT speech models, with an OpenAI-compatible server";
    homepage = "https://github.com/mudler/parakeet.cpp";
    license = lib.licenses.mit;
    mainProgram = "parakeet-server";
    platforms = [ "x86_64-linux" ];
  };
})
