#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DURATION="${NVMTL_STRESS_SECONDS:-10800}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: a bateria completa precisa ser executada no macOS." >&2
  exit 2
fi

if ! [[ "$DURATION" =~ ^[0-9]+$ ]] || (( DURATION < 1 || DURATION > 86400 )); then
  echo "ERRO: NVMTL_STRESS_SECONDS deve ser um inteiro entre 1 e 86400." >&2
  exit 2
fi

cd "$ROOT"
echo "============================================================"
echo " RTX 3050 / NVMTL — BATERIA COMPLETA"
echo "============================================================"
echo "Etapas: testes C/C++, sanitizers disponíveis, Metal smoke e stress."
echo "Stress configurado: $DURATION segundos."
echo "As etapas rodam em sequência; a próxima só começa se a anterior passar."
echo "Mantenha o Mac supervisionado durante o stress prolongado."
echo "Para interromper: Control-C."
echo

echo ">>> ETAPA 1/2: suíte de contratos + Metal smoke"
bash tools/run_macos_prototype_tests.sh

echo
echo ">>> ETAPA 2/2: stress Metal na RTX 3050"
NVMTL_STRESS_SECONDS="$DURATION" bash tools/run_macos_metal_stress.sh

echo
echo "============================================================"
echo "RESULTADO FINAL: PASS — todas as etapas terminaram."
echo "Isso valida os testes executados, não equivale a suporte completo"
echo "de jogos/3D, DLSS, ray tracing ou estabilidade geral do driver."
echo "============================================================"
