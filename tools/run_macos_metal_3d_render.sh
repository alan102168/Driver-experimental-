#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi
BIN="$(mktemp "${TMPDIR:-/tmp}/nvmtl-3d-render.XXXXXX")"
trap 'rm -f "$BIN"' EXIT
echo "Compilando teste Metal de renderizacao 3D..."
clang -fobjc-arc -framework Foundation -framework Metal \
  tools/macos_metal_3d_render.m -o "$BIN"
echo "Executando renderizacao offscreen 128x128 na RTX 3050..."
"$BIN"
