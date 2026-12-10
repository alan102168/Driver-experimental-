#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi
BIN="$(mktemp "${TMPDIR:-/tmp}/nvmtl-cinematic2.XXXXXX")"
trap 'rm -f "$BIN"' EXIT
echo "Compilando teste Metal Cinematic 2..."
clang -fobjc-arc -framework Foundation -framework Metal \
  tools/macos_metal_cinematic_2_test.m -o "$BIN"
echo "Executando cena HDR 256x256 com bloom multipass..."
"$BIN"
