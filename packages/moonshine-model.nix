# Moonshine's English streaming model, medium size (270 MB, MIT), for apps/voice.
# Moonshine publishes a size and a CRC32C for each file; both are checked while
# downloading, and the hash below then pins the whole folder.
# To bump: folder and checksums from the model's entry at
# https://github.com/moonshine-ai/moonshine, then run checks/voice.nix.
{
  lib,
  runCommand,
  curl,
  cacert,
  python3,
}:
let
  base = "https://download.moonshine.ai/model/medium-streaming-en/quantized_26_08_21";
  files = {
    "adapter.ort" = "3651296 Ds3Hsg==";
    "cross_kv.ort" = "11643776 liqlOg==";
    "decoder_kv.ort" = "146972408 GPnzeQ==";
    "encoder.ort" = "94705376 yWvDwA==";
    "frontend.model.ort" = "28720 k1kKsQ==";
    "frontend.weights.ort" = "11889560 w5QjIA==";
    "streaming_config.json" = "513 +1bE9Q==";
    "tokenizer.bin" = "249974 B7s10Q==";
  };
in
runCommand "moonshine-medium-streaming-en"
  {
    nativeBuildInputs = [
      curl
      (python3.withPackages (ps: [ ps.google-crc32c ]))
    ];
    SSL_CERT_FILE = "${cacert}/etc/ssl/certs/ca-bundle.crt";
    outputHashMode = "recursive";
    outputHash = "sha256-3A9ZI0hnJmYl8bMom0acF+/xKVYQAocCAUzmqoT/524=";
    preferLocalBuild = true;
  }
  ''
    mkdir $out
    get() { # NAME SIZE CRC32C
      curl --fail --location --silent --show-error --retry 5 --output "$out/$1" "${base}/$1"
      python3 - "$out/$1" "$2" "$3" <<'EOF'
    import base64, sys, google_crc32c
    path, size, want = sys.argv[1:]
    data = open(path, "rb").read()
    got = base64.b64encode(google_crc32c.Checksum(data).digest()).decode()
    if (str(len(data)), got) != (size, want):
        sys.exit(f"{path}: got {len(data)} {got}, wanted {size} {want}")
    EOF
    }
    ${lib.concatStrings (lib.mapAttrsToList (name: sum: "get ${name} ${sum}\n") files)}
  ''
