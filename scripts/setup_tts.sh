#!/usr/bin/env bash
# Prepare the local neural TTS stack. Idempotent and safe to re-run.
#
# Cloud TTS APIs (OpenAI, ElevenLabs, Google, Deepgram, Cartesia) are blocked by
# the org egress policy - the proxy 403s the CONNECT. Do not retry them.
# Kokoro-82M runs fully locally; its weights live on GitHub releases, which IS
# allowlisted.
set -euo pipefail

MODEL_DIR="${MODEL_DIR:-/tmp/kokoro}"
REL="https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0"

mkdir -p "$MODEL_DIR"

if ! python3 -c "import kokoro_onnx, soundfile, misaki" 2>/dev/null; then
  # docopt (via num2words) ships only an sdist, and Debian's patched setuptools
  # can't build it (install_layout error; no stdlib distutils on 3.13). A fresh
  # setuptools in /usr/local lets it build without isolation.
  python3 -c "import docopt" 2>/dev/null || {
    pip install --break-system-packages -q -U --ignore-installed setuptools
    pip install --break-system-packages -q --no-build-isolation docopt
  }
  # Force wheels for spaCy's compiled deps: source-building blis fails.
  pip install --break-system-packages -q --prefer-binary \
    --only-binary=spacy,thinc,blis,cymem,preshed,murmurhash,srsly,numpy \
    kokoro-onnx soundfile "misaki[en]"
fi

fetch() {
  local name="$1" min_bytes="$2"
  local dest="$MODEL_DIR/$name"
  if [[ -f "$dest" ]] && [[ $(stat -c%s "$dest") -ge $min_bytes ]]; then
    echo "have $name"; return
  fi
  echo "downloading $name ..."
  curl -sSL --max-time 600 -o "$dest" "$REL/$name"
  [[ $(stat -c%s "$dest") -ge $min_bytes ]] || { echo "short download: $name" >&2; exit 1; }
}

fetch kokoro-v1.0.onnx 300000000
fetch voices-v1.0.bin   20000000

if ! command -v ffmpeg >/dev/null; then
  echo "installing ffmpeg ..."
  (sudo apt-get update -qq && sudo apt-get install -y -qq ffmpeg) \
    || apt-get install -y -qq ffmpeg \
    || { echo "could not install ffmpeg" >&2; exit 1; }
fi

echo "TTS ready in $MODEL_DIR"
