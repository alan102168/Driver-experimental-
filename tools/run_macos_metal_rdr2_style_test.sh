#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi
BIN="$(mktemp "${TMPDIR:-/tmp}/nvmtl-rdr2-style.XXXXXX")"
trap 'rm -f "$BIN"' EXIT
echo "Compilando teste 3D avancado (estilo RDR2)..."
clang -fobjc-arc -framework Foundation -framework Metal \
  tools/macos_metal_rdr2_style_test.m -o "$BIN"
echo "Renderizando cena 256x256: geometria + textura + depth + efeitos..."
"$BIN"
