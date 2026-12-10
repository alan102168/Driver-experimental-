#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nvmtl-metal-texture.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi
cd "$ROOT"
xcrun clang -fobjc-arc -Wall -Wextra -Werror -pedantic -I core/include \
  tools/macos_metal_texture_upload_test.m -framework Foundation -framework Metal \
  -o "$BUILD_DIR/metal-texture-upload"
"$BUILD_DIR/metal-texture-upload"
