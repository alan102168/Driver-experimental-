# Driver experimental — RTX 3050 / macOS

Projeto experimental para investigar melhorias na pilha gráfica NVIDIA usada
pelo NullMoth no macOS, com foco inicial na GeForce RTX 3050 6 GB (GA107,
PCI ID `10DE:2584`) e no Ryzen 7 5700.

> **Estado real:** este repositório ainda não contém um driver NVIDIA
> independente. A implementação atual parte do NullMoth 3.3 fixado em um commit
> upstream e aplica mudanças experimentais pequenas, além de protótipos e testes
> para uma futura arquitetura modular.

## O que existe

- Patches experimentais com validação de limites na fila de pré-tradução e na
  contabilidade de páginas de VRAM compartilhada.
- Contrato C ABI versionado para um futuro backend, ainda não integrado ao
  plugin de produção.
- Protótipo aditivo de command stream tipado (fill/copy), com validação de
  framing, limites aritméticos e campos reservados; ainda sem execução GPU.
- Protótipo de lifetime de recursos com retenção transacional, rollback e
  destruição adiada até a conclusão das submissões; ainda sem GPU real.
- Ponte experimental entre command stream e lifetime: valida IDs e intervalos,
  retém referências por submissão e libera após conclusão reportada pelo backend.
- Fake backend com testes de submissão assíncrona, timeout, conclusão ordenada,
  perda simulada do dispositivo e ciclo de vida de recursos.
- Harness de teste local para macOS: compila os testes C/C++ e executa um compute kernel Metal pequeno em cada dispositivo exposto pelo sistema; não instala nem altera o sistema.
- CI para testes portáveis, sanitizers, testes host macOS e build de componentes
  x86_64 no macOS 26.
- Auditorias de arquitetura, proveniência, compatibilidade GA107 e plano de
  extração progressiva do NVK.

## Documentação

- [Protótipo de teste local macOS/Metal](docs/MACOS-HOST-PROTOTYPE-TEST-2026-12.md)
- [Plano de reconstrução](docs/REBUILD-ARCHITECTURE-PLAN-2026-12.md)
- [Auditoria profunda do código](docs/DEEP-SOURCE-AUDIT-2026-12.md)
- [Mapa de engenharia GA107](docs/GA107-ENGINEERING-MAP-2026-12.md)
- [Limites de extração do adaptador NVK](docs/NVK-ADAPTER-BOUNDARY-2026-12.md)
- [Protótipo de command stream tipado](docs/TYPED-COMMAND-STREAM-PROTOTYPE-2026-12.md)
- [Protótipo de lifetime de recursos](docs/RESOURCE-LIFETIME-PROTOTYPE-2026-12.md)
- [Ponte submissão/recursos](docs/SUBMISSION-RESOURCE-BRIDGE-2026-12.md)
- [Adaptador inicial Metal para command stream](docs/METAL-COMMAND-STREAM-ADAPTER-2026-12.md)
- [Contrato e testes do backend](docs/BACKEND-CONTRACT-TESTS-2026-12.md)
- [Manifesto de proveniência](docs/SOURCE-PROVENANCE-MANIFEST-2026-12.md)
- [Brief técnico para revisão externa](docs/CLAUDE-REVIEW-BRIEF.md)

## Limites e validação

- Build bem-sucedido não prova aceleração Metal nem desempenho.
- Enumerar a GPU ou mostrar um dispositivo Metal não prova que os jogos usam
  aceleração corretamente.
- O fake backend não executa comandos na GPU; o adaptador Metal inicial executa somente operações blit de fill/copy e não é um driver completo.
- Ainda falta validação física na RTX 3050 GA107 exata do projeto, incluindo
  estabilidade, desempenho, suspensão/retomada e recuperação após falhas.
- DLSS, ray tracing por hardware, CUDA, NVENC/NVDEC e recursos Tensor não são
  considerados funcionais sem testes específicos.
- Não alterar BIOS, firmware, kexts ou OpenCore como parte dos testes atuais.

A branch de desenvolvimento é `rtx3050-dev`. As alterações experimentais
devem permanecer isoladas até haver validação reproduzível e procedimento de
recuperação testado.
