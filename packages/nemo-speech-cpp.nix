{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  ninja,
  git,
  sentencepiece,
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

  # Submodules at the commits NeMo-Speech.cpp v0.3.0 pins. fetchFromGitHub
  # leaves submodule directories empty, so they are copied in after unpack.
  # llama.cpp also provides ggml. The build copies it into the build directory
  # and applies the project's patches/ with `git apply` (cmake/llama_cpp.cmake),
  # so git is a build input. No .git directory is needed: without one the copy
  # is keyed by file contents.
  llamaCppSrc = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    rev = "bd4f514db14d87fded667787a7a963bfbaa98e89";
    hash = "sha256-iYK2+ukOODgTMSO9shS4l5dSJ1jnVYy78W+EDdUq+Nk=";
  };
  httplibSrc = fetchFromGitHub {
    owner = "yhirose";
    repo = "cpp-httplib";
    rev = "62d899feac3cf9215a55f2b43da250fdd98d2156";
    hash = "sha256-4Y3BSo4LvCBwO6tsCYUlmFt/HrieS1p1MViN0Ac+Isk=";
  };

  # gperftools makes the static archive need tcmalloc at link time; the
  # tokenizer here only encodes a few boost phrases, so plain malloc is fine.
  sentencepiece' = sentencepiece.override { withGPerfTools = false; };
in
effectiveStdenv.mkDerivation (finalAttrs: {
  pname = "nemo-speech-cpp";
  version = "0.3.0";

  # NVIDIA's C++ runtime for NeMo speech models (ASR, streaming ASR). Only the
  # ASR engine, the `nemo-speech` CLI and its HTTP server are built.
  # https://github.com/NVIDIA/NeMo-Speech.cpp/releases/tag/v0.3.0
  src = fetchFromGitHub {
    owner = "NVIDIA";
    repo = "NeMo-Speech.cpp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-vcXQpf7fIS6bX10hCHqd4uZ5YRyXwIPG/lMqIiJ+t7s=";
  };

  postUnpack = ''
    rm -rf "$sourceRoot/llama.cpp" "$sourceRoot/third_party/cpp-httplib"
    cp -r --no-preserve=mode ${llamaCppSrc} "$sourceRoot/llama.cpp"
    cp -r --no-preserve=mode ${httplibSrc} "$sourceRoot/third_party/cpp-httplib"
  '';

  nativeBuildInputs = [
    cmake
    ninja
    git
  ]
  ++ lib.optionals cudaSupport [
    cudaPackages.cuda_nvcc
    autoAddDriverRunpath
  ];

  # cuda_cccl provides <nv/target>, which the CUDA backend includes directly.
  buildInputs = [
    sentencepiece'
  ]
  ++ lib.optionals cudaSupport [
    cudaPackages.cuda_cccl
    cudaPackages.cuda_cudart
    cudaPackages.libcublas
  ];

  cmakeFlags = [
    (cmakeBool "NEMO_SPEECH_BUILD_ASR" true)
    (cmakeBool "NEMO_SPEECH_BUILD_CLI" true)
    (cmakeBool "NEMO_SPEECH_BUILD_HTTP" true)
    (cmakeBool "NEMO_SPEECH_HTTP_TLS" false)
    # The server only listens on loopback, and audio arrives over HTTP, so the
    # CLI's own microphone capture is not needed.
    (cmakeBool "NEMO_SPEECH_BUILD_MIC_CAPTURE" false)
    (cmakeBool "NEMO_SPEECH_BUILD_DIAR" false)
    (cmakeBool "NEMO_SPEECH_BUILD_TTS" false)
    (cmakeBool "NEMO_SPEECH_BUILD_NMT" false)
    (cmakeBool "NEMO_SPEECH_BUILD_TESTS" false)
    (cmakeBool "NEMO_SPEECH_BUILD_EXAMPLES" false)
    (cmakeBool "NEMO_SPEECH_BUILD_TOOLS" false)
    (cmakeBool "NEMO_SPEECH_GGML_PATCHED" true)

    # -march=native would bake the build machine into the binary.
    (cmakeBool "GGML_NATIVE" false)
    (cmakeBool "GGML_CUDA" cudaSupport)
  ]
  ++ lib.optionals cudaSupport [
    (cmakeBool "GGML_CUDA_NCCL" false)
    # Only the RTX 3050 (Ampere, 8.6) runs this. Compiling for every
    # architecture nixpkgs would default to is most of the CUDA build time.
    (cmakeFeature "CMAKE_CUDA_ARCHITECTURES" "86")
  ];

  doCheck = false;

  meta = {
    description = "C++ inference for NVIDIA NeMo speech models, with an OpenAI-compatible HTTP server";
    homepage = "https://github.com/NVIDIA/NeMo-Speech.cpp";
    license = lib.licenses.asl20;
    mainProgram = "nemo-speech";
    platforms = [ "x86_64-linux" ];
  };
})
