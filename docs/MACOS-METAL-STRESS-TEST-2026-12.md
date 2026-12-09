# Teste prolongado Metal — RTX 3050

Executa compute Metal repetidamente na GPU cujo nome contém RTX 3050, verifica
todos os resultados na CPU e mostra progresso a cada 30 segundos. Alterna três
tamanhos de trabalho, com buffers de até 1 MiB cada.

## Como executar

Na pasta do clone da branch `rtx3050-dev`, no macOS:

```bash
# Teste curto opcional:
NVMTL_STRESS_SECONDS=60 bash tools/run_macos_metal_stress.sh

# Teste padrão de 3 horas:
bash tools/run_macos_metal_stress.sh
```

Padrão: 10800 segundos (3 horas). `NVMTL_STRESS_SECONDS` aceita 1 a 86400.
`NVMTL_STRESS_DEVICE` permite selecionar pelo trecho do nome do dispositivo.

## Limites

Este é um teste de compute Metal simples, não de jogos ou renderização 3D.
Não testa Vulkan, CUDA, DLSS, ray tracing, vídeo ou suspensão/retomada. PASS
significa apenas que os envios e resultados passaram durante o período observado;
não certifica estabilidade geral nem um driver completo. Não altera BIOS,
firmware, OpenCore, kexts, clocks ou voltagens. Mantenha o Mac supervisionado
durante o teste e interrompa se houver aquecimento anormal ou travamentos.
