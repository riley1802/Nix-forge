# Piper's "ryan" voice, US English, high quality (121 MB), for apps/voice.
# Trained on RyanSpeech, which is licensed for non-commercial use.
# The sizes and MD5s are the ones wyoming-piper ships in its voices.json.
# To change the voice: docs/guides/voice.md.
{
  runCommand,
  curl,
  cacert,
}:
let
  base = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_US/ryan/high";
in
runCommand "piper-voice-en_US-ryan-high"
  {
    nativeBuildInputs = [ curl ];
    SSL_CERT_FILE = "${cacert}/etc/ssl/certs/ca-bundle.crt";
    outputHashMode = "recursive";
    outputHash = "sha256-xAJlQd3CS4NnLDvHLNHXPNdyT584++vOyAIileq+lT4=";
    preferLocalBuild = true;
    passthru.voice = "en_US-ryan-high";
  }
  ''
    mkdir $out
    cd $out
    for file in en_US-ryan-high.onnx en_US-ryan-high.onnx.json; do
      curl --fail --location --silent --show-error --retry 5 --output "$file" "${base}/$file"
    done
    md5sum --check <<'EOF'
    5d879a17bddf5007f76655b445ba78b4  en_US-ryan-high.onnx
    444ff9d6c17218a0eb1d12a20559d869  en_US-ryan-high.onnx.json
    EOF
  ''
