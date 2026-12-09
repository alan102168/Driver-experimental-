#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nvmtl-metal-stress.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi
cd "$ROOT"
echo "== Compilando teste Metal =="
xcrun clang -fobjc-arc -Wall -Wextra -Werror tools/macos_metal_stress.m -framework Foundation -framework Metal -o "$BUILD_DIR/metal-stress"
echo "== Teste prolongado =="
echo "Duracao: ${NVMTL_STRESS_SECONDS:-10800} segundos (padrao: 3 horas)"
echo "GPU: ${NVMTL_STRESS_DEVICE:-RTX 3050}"
"$BUILD_DIR/metal-stress"
