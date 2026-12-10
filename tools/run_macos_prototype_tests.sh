#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nvmtl-macos-smoke.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERRO: este teste precisa ser executado no macOS." >&2
  exit 2
fi

cd "$ROOT"
echo "== Ambiente =="
sw_vers
echo "Arquitetura: $(uname -m)"
echo "Compilador: $(xcrun --find clang)"
echo

echo "== Testes C/C++ portáveis =="
xcrun clang -std=c11 -Wall -Wextra -Werror -pedantic -I core/include \
  core/tests/test_backend_contract.c -o "$BUILD_DIR/backend"
"$BUILD_DIR/backend"

xcrun clang -std=c11 -Wall -Wextra -Werror -pedantic -I core/include \
  core/tests/test_command_stream.c -o "$BUILD_DIR/command-stream"
"$BUILD_DIR/command-stream"

xcrun clang -std=c11 -Wall -Wextra -Werror -pedantic \
  core/tests/test_resource_lifetime.c -o "$BUILD_DIR/resource-lifetime"
"$BUILD_DIR/resource-lifetime"

xcrun clang -std=c11 -Wall -Wextra -Werror -pedantic \
  -I core/include -I core core/tests/test_submission_bridge.c \
  -o "$BUILD_DIR/submission-bridge"
"$BUILD_DIR/submission-bridge"

xcrun clang++ -std=c++17 -Wall -Wextra -Werror -pedantic \
  -I core/include core/tests/test_backend_header_cpp.cpp \
  -o "$BUILD_DIR/backend-cpp"
"$BUILD_DIR/backend-cpp"

echo
echo "== Sanitizers (quando suportados pelo toolchain) =="
if xcrun clang -std=c11 -Wall -Wextra -Werror -pedantic \
  -fsanitize=address,undefined -fno-omit-frame-pointer \
  core/tests/test_resource_lifetime.c -o "$BUILD_DIR/resource-sanitized"; then
  "$BUILD_DIR/resource-sanitized"
else
  echo "AVISO: ASan/UBSan não disponíveis; testes normais passaram."
fi

echo
echo "== Tradução Metal do command stream (fill/copy) =="
xcrun clang -fobjc-arc -Wall -Wextra -Werror -pedantic -I core/include \\
  tools/macos_metal_command_stream_test.m -framework Foundation -framework Metal \\
  -o "$BUILD_DIR/metal-command-stream"
"$BUILD_DIR/metal-command-stream"

echo "== Teste real de compute via Metal =="
xcrun clang -fobjc-arc -Wall -Wextra -Werror \
  tools/macos_metal_smoke.m -framework Foundation -framework Metal \
  -o "$BUILD_DIR/metal-smoke"
"$BUILD_DIR/metal-smoke"

echo
echo "RESULTADO: todos os testes concluíram."
echo "ATENÇÃO: isso valida APIs Metal e contratos host-side; não prova"
echo "aceleração 3D, compatibilidade de jogos, DLSS ou estabilidade da RTX 3050."
