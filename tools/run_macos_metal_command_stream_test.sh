#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nvmtl-metal-stream.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi
cd "$ROOT"
xcrun clang -fobjc-arc -Wall -Wextra -Werror -pedantic -I core/include \
  tools/macos_metal_command_stream_test.m -framework Foundation -framework Metal \
  -o "$BUILD_DIR/metal-command-stream"
"$BUILD_DIR/metal-command-stream"
