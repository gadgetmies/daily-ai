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

# Debian's patched setuptools can break legacy sdist builds (docopt, pulled in
# by misaki) with either "setuptools is not available in the build environment"
# or "AttributeError: install_layout". When the system install fails, fall back
# to a venv with its own pip/setuptools; synth.py re-execs itself under it.
TTS_VENV="${TTS_VENV:-/tmp/tts}"
if ! python3 -c "import kokoro_onnx, soundfile, misaki" 2>/dev/null; then
  SETUPTOOLS_USE_DISTUTILS=stdlib pip install --break-system-packages -q \
    kokoro-onnx soundfile "misaki[en]" 2>/dev/null || true
fi
if ! python3 -c "import kokoro_onnx, soundfile, misaki" 2>/dev/null; then
  echo "system pip install failed - using venv at $TTS_VENV"
  [[ -x "$TTS_VENV/bin/python3" ]] || python3 -m venv "$TTS_VENV"
  "$TTS_VENV/bin/python3" -c "import kokoro_onnx, soundfile, misaki" 2>/dev/null || \
    "$TTS_VENV/bin/pip" install -q kokoro-onnx soundfile "misaki[en]"
  "$TTS_VENV/bin/python3" -c "import kokoro_onnx, soundfile, misaki"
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
