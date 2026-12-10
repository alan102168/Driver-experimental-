#!/bin/bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DURATION="${NVMTL_STRESS_SECONDS:-120}"
FAILURES=0
TOTAL=0

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: a bateria completa precisa ser executada no macOS." >&2
  exit 2
fi
if ! [[ "$DURATION" =~ ^[0-9]+$ ]] || (( DURATION < 1 || DURATION > 86400 )); then
  echo "ERRO: NVMTL_STRESS_SECONDS deve ser um inteiro entre 1 e 86400." >&2
  exit 2
fi

cd "$ROOT"
run_step() {
  local label="$1"
  shift
  TOTAL=$((TOTAL + 1))
  echo
  echo "============================================================"
  echo "[$TOTAL] $label"
  echo "============================================================"
  if "$@"; then
    echo "RESULTADO [$TOTAL]: PASS — $label"
  else
    local rc=$?
    echo "RESULTADO [$TOTAL]: FAIL (codigo $rc) — $label" >&2
    FAILURES=$((FAILURES + 1))
  fi
}

echo "RTX 3050 / NVMTL — BATERIA COMPLETA"
echo "macOS: $(sw_vers -productVersion) | arquitetura: $(uname -m)"
echo "Stress GPU: $DURATION segundos (padrão curto; mantenha o Mac supervisionado)."
echo "A bateria continua após falhas para apresentar o relatório completo."
echo "Interrompa com Control-C se houver aquecimento anormal, travamentos ou artefatos."

run_step "Contratos C/C++ + sanitizers + command stream + Metal smoke" bash tools/run_macos_prototype_tests.sh
run_step "Texture upload + nearest/linear + repeat/mirror + validações negativas" bash tools/run_macos_metal_texture_upload_test.sh
run_step "Renderização 3D básica" bash tools/run_macos_metal_3d_render.sh
run_step "Cena 3D sintética estilo RDR2" bash tools/run_macos_metal_rdr2_style_test.sh
run_step "Pipeline Cinematic 2 — HDR e bloom" bash tools/run_macos_metal_cinematic_2_test.sh
run_step "Pipeline Cinematic 3 — depth, SSAO e bloom" bash tools/run_macos_metal_cinematic_3_test.sh
run_step "Benchmark Cinematic 4 — múltiplas resoluções" bash tools/run_macos_metal_cinematic_4_test.sh
run_step "Carga shader Cinematic 5" bash tools/run_macos_metal_cinematic_5_test.sh
run_step "Pipeline multipass Cinematic 6" bash tools/run_macos_metal_cinematic_6_test.sh
run_step "Stress Metal controlado" env NVMTL_STRESS_SECONDS="$DURATION" bash tools/run_macos_metal_stress.sh

echo
echo "============================================================"
echo "RELATÓRIO FINAL: $((TOTAL - FAILURES))/$TOTAL PASS; $FAILURES FAIL"
echo "============================================================"
if (( FAILURES > 0 )); then
  exit 1
fi
echo "BATERIA COMPLETA: PASS"
echo "Isso valida somente os testes sintéticos e contratos executados;"
echo "não comprova suporte geral a jogos, DLSS, ray tracing ou estabilidade de produção."
