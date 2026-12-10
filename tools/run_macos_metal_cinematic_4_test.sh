#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este benchmark precisa ser executado no macOS." >&2
  exit 2
fi

BIN="$(mktemp "${TMPDIR:-/tmp}/nvmtl-cinematic4.XXXXXX")"
trap 'rm -f "$BIN"' EXIT

echo "Compilando benchmark Metal Cinematic 4..."
clang -fobjc-arc -framework Foundation -framework Metal \
  tools/macos_metal_cinematic_4_test.m -o "$BIN"

echo "Iniciando benchmark da RTX 3050..."
"$BIN"
