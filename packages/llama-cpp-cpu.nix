{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  ninja,
  pkg-config,
  openssl,
}:

let
  inherit (lib) cmakeBool cmakeFeature;
  version = "0.8.0";
  commit = "8642541b255bfb5dc39cd351a178be09013a55d6";
in
stdenv.mkDerivation {
  pname = "llama-cpp-cpu";
  inherit version;

  # ggml-org v0.8.0: embeddings, reranking, and Qwen3 rerank without CUDA.
  # Spark keeps packages/llama-cpp.nix (XHToken fork + GPU).
  src = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "v${version}";
    hash = "sha256-WQAtD8Hos6fEtgPQId7nZiLGyP4asAMKJYEXZid1nqc=";
  };

  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
  ];

  buildInputs = [ openssl ];

  cmakeFlags = [
    (cmakeBool "GGML_NATIVE" false)
    (cmakeBool "GGML_CPU_ALL_VARIANTS" true)
    (cmakeBool "GGML_BACKEND_DL" true)
    (cmakeFeature "GGML_BACKEND_DIR" "${placeholder "out"}/bin")
    (cmakeBool "GGML_CUDA" false)
    # The unified `llama` app in v0.8.0 does not get its include path, so it
    # does not compile. The server binary still comes from tools/.
    (cmakeBool "LLAMA_BUILD_SERVER" true)
    (cmakeBool "LLAMA_BUILD_APP" false)
    (cmakeBool "LLAMA_BUILD_EXAMPLES" false)
    (cmakeBool "LLAMA_BUILD_TOOLS" true)
    (cmakeBool "LLAMA_BUILD_TESTS" false)
    (cmakeBool "LLAMA_BUILD_UI" false)
    # Do not download the web page at build time. The API does not need it.
    (cmakeBool "LLAMA_USE_PREBUILT_UI" false)
    (cmakeBool "LLAMA_OPENSSL" true)
    (cmakeBool "BUILD_SHARED_LIBS" true)
    (cmakeFeature "LLAMA_BUILD_COMMIT" commit)
  ];

  doCheck = false;

  meta = {
    description = "llama.cpp inference server, CPU-only build (ggml-org v0.8.0)";
    homepage = "https://github.com/ggml-org/llama.cpp";
    license = lib.licenses.mit;
    mainProgram = "llama-server";
    platforms = [ "x86_64-linux" ];
  };
}
