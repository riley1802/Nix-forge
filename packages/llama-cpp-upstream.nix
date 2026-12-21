{
  lib,
  fetchFromGitHub,
  callPackage,
}:

# Upstream llama.cpp v0.8.0 (build b11960), the first release that runs
# Liquid's d1 decision models and serves /v1/systemone. Same build settings
# as packages/llama-cpp.nix (CUDA for the 3050 and the 1660 SUPER), only the
# source differs: that one is the older XHToken fork Spark used. Spark is
# gone; the file stays because this package is built from it.
# https://github.com/ggml-org/llama.cpp/releases/tag/v0.8.0
let
  version = "0.8.0";
  commit = "8642541b255bfb5dc39cd351a178be09013a55d6";
in
(callPackage ./llama-cpp.nix { }).overrideAttrs (old: {
  pname = "llama-cpp-upstream";
  inherit version;

  src = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "v${version}";
    hash = "sha256-WQAtD8Hos6fEtgPQId7nZiLGyP4asAMKJYEXZid1nqc=";
  };

  # The fork's GCC 14 include fix is not needed upstream.
  postPatch = "";

  cmakeFlags = builtins.filter (flag: !lib.hasPrefix "-DLLAMA_BUILD_COMMIT" flag) old.cmakeFlags ++ [
    (lib.cmakeFeature "LLAMA_BUILD_COMMIT" commit)
    (lib.cmakeBool "LLAMA_BUILD_APP" false)
  ];

  meta = old.meta // {
    homepage = "https://github.com/ggml-org/llama.cpp";
  };
})
