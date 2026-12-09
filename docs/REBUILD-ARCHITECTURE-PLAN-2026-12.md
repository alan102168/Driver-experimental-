# Plano de reconstrução modular — RTX 3050 GA107

Data: 2026-12-09  
Branch: `rtx3050-dev`  
Hardware-alvo: ASUS GeForce RTX 3050 6 GB (GA107, PCI ID `10DE:2584`), Ryzen 7 5700, 16 GB RAM  
Primeiro alvo de validação: macOS Sequoia 15.8.3; Tahoe 26 somente depois de estabilidade no primeiro alvo.

## 1. Decisão do projeto

A direção escolhida é uma **arquitetura nova e modular, com reaproveitamento seletivo de componentes auditados**. O projeto não fará um fork cego do NullMoth nem uma reescrita total imediata.

As três prioridades têm o mesmo peso de produto:
1. **Compatibilidade:** semântica Metal correta, comportamento consistente e ampla cobertura de APIs.
2. **Desempenho:** baixa latência, bom frame pacing, uso eficiente de CPU, RAM e VRAM e throughput real na GA107.
3. **Equilíbrio/estabilidade:** fallback conhecido, testes reproduzíveis e nenhuma otimização habilitada sem evidência.

Compatibilidade e correção são gates obrigatórios; desempenho só é promovido quando não viola esses gates.

## 2. Estado inicial verificado

O repositório experimental contém documentação, workflow e o script `tools/apply_experimental_patches.py`. Ele injeta patches em uma cópia temporária do NullMoth 3.3 durante CI. O repositório ainda não contém os fontes completos de um driver independente.

O pipeline upstream auditado contém, em alto nível:
- plugin Metal em Objective-C/C que converte chamadas Metal para Vulkan;
- tradutor AIR/bitcode para SPIR-V em Rust;
- NVK/Mesa e NAK para Vulkan e compilação de shaders NVIDIA;
- camadas de kernel/RM/GSP e integração de display fornecidas pelo upstream.

A presença de um dispositivo Metal, compilação bem-sucedida ou CI verde não prova aceleração física funcional na RTX 3050.

## 3. Arquitetura-alvo por fronteiras

```
Aplicações macOS / WindowServer
          |
          v
API Metal e objetos de recursos/comandos
          |
          v
[Metal Frontend]  <- componente próprio progressivo
          |
          v
[Runtime + Resource/Sync Model] <- componente próprio progressivo
          |
          +----> [AIR Translator] <- manter Rust auditado inicialmente
          |                 |
          |                 v
          |             SPIR-V validado
          |                 |
          v                 v
[Backend Vulkan / NVK] <- manter Mesa/NVK/NAK auditados inicialmente
          |
          v
Interface de kernel existente (RM/NVRM/NVKMS/GSP)
          |
          v
RTX 3050 GA107
```

O frontend e o runtime próprios devem depender de contratos pequenos e documentados, não de detalhes internos espalhados pelo plugin. O backend deve poder ser substituído ou testado isoladamente. Um backend de referência/fallback deve permanecer disponível durante a migração.

### Componentes e decisão inicial

| Componente | Decisão inicial | Motivo |
|---|---|---|
| Metal frontend / API mapping | Projetar novo, migrar por grupos de API | Principal fronteira de compatibilidade e onde é possível criar contratos limpos |
| Resource + synchronization runtime | Projetar interfaces próprias; migrar após testes | Vida útil, hazards, fences e coerência são críticos |
| AIR -> SPIR-V | Reaproveitar Rust existente inicialmente | Reescrita não garante correção nem velocidade; medir primeiro |
| NVK / Mesa | Reaproveitar versão fixada e auditada | Grande subsistema Vulkan; reescrever seria projeto separado |
| NAK shader compiler | Reaproveitar Rust upstream | Compilador de baixo nível complexo; não trocar linguagem por preferência |
| RM / kexts / GSP / firmware | Não modificar neste plano | Fronteira de alto risco, dependente de interfaces específicas e validação física |
| Build, testes e empacotamento | Tornar reproduzíveis e independentes | Permite comparar componentes e reverter com segurança |

## 4. Linguagens e ferramentas

Não existe uma linguagem universalmente mais rápida para todo o driver. A escolha deve seguir a ABI, o ambiente e o perfil:
- **Objective-C / C:** integração com frameworks Apple, ABI de baixo nível e caminhos sensíveis de interoperabilidade.
- **C:** integração Mesa/Vulkan e interfaces nativas já escritas em C.
- **Rust estável:** tradutor, parsing, cache e módulos onde segurança de memória e concorrência justificam a linguagem.
- **C++:** somente quando uma dependência ou biblioteca já exigir; não introduzir uma camada C++ desnecessária.
- **Python e shell:** geração, auditoria, CI e empacotamento; nunca no caminho de renderização.

Manter toolchains fixadas. Não adotar nightly, trocar padrão global de linguagem ou reescrever módulos apenas para usar uma linguagem mais nova.

## 5. Etapas de implementação

### Fase 0 — Auditoria de contratos (primeiro)
- Mapear chamadas Metal realmente implementadas e ausentes.
- Mapear ownership, lifetime, formatos, barreiras, eventos e sincronização.
- Identificar pontos de entrada e ABI entre plugin, tradutor e Vulkan.
- Medir baseline e registrar hashes exatos de cada componente.
- Produzir matriz de compatibilidade com testes por recurso.

**Saída:** mapa de dependências, contratos e matriz de testes; nenhuma alteração de instalação.

### Fase 1 — Vertical slice mínimo
- Criar frontend experimental isolado e carregável sem substituir o pacote conhecido.
- Enumerar dispositivo, criar device/queue/buffer e executar um comando mínimo.
- Validar escrita/leitura, conclusão de command buffer e apresentação simples.
- Comparar resultados com o caminho upstream.

**Gate:** resultado correto repetível na GA107, sem corrupção, reset ou panic.

### Fase 2 — Shaders e pipelines
- Definir contrato do tradutor AIR -> SPIR-V.
- Medir parsing, lowering, emissão, validação, compilação NAK e criação de pipeline separadamente.
- Adicionar testes diferenciais e corpus de shaders.
- Otimizar cache e compilação fria/quente com fallback.

**Gate:** shaders corretos e regressões zero no corpus validado.

### Fase 3 — Memória e sincronização
- Formalizar tipos de memória Metal e mapeamento para VRAM/host-visible.
- Implementar alocação, retenção, hazard tracking e fences com testes de concorrência.
- Medir upload/download, cópias WSI, páginas sujas e pressão dos 6 GB de VRAM.

**Gate:** sem race, deadlock, uso após liberação ou corrupção sob stress.

### Fase 4 — Compatibilidade e desempenho
- Cobrir texturas, samplers, render/compute encoders, formatos, function constants e linking em ordem baseada em uso real.
- Instrumentar CPU encode, submit, GPU completion, present e vblank.
- Otimizar uma hipótese por vez com A/B e mediana/p95/p99.
- Manter chaves de desativação e caminho de fallback.

**Gate:** melhoria mensurável sem regressão funcional ou de estabilidade.

### Fase 5 — Recursos RTX opcionais
Investigar separadamente RT, Tensor/NGX/DLSS, NVENC e NVDEC. Cada recurso exige capability query real, teste isolado na GA107, saída correta, estabilidade e rollback. Não anunciar suporte por inferência do nome RTX ou da capacidade teórica do chip.

## 6. Instrumentação e critérios de aceitação

Cada execução deve registrar macOS build, versão do pacote, hashes dos binários, driver/backend, estado frio/quente do cache, workload, resolução e configurações.

Métricas mínimas:
- tempo de tradução por estágio e cache hit/miss;
- tempo de criação de pipeline;
- CPU encode e submit;
- GPU scheduled/completed;
- bytes e tempo de transferência RAM/VRAM;
- cópia de apresentação e frame pacing;
- uso de VRAM, falhas e resets reportados pela pilha.

Uma mudança só pode ser promovida quando:
1. compila com fontes e toolchains fixados;
2. tem teste de correção e regressão;
3. passa em macOS host tests;
4. é validada fisicamente na RTX 3050 GA107;
5. apresenta A/B repetível;
6. mantém fallback e procedimento de reversão;
7. não altera EFI, firmware, BIOS, clocks, tensão ou limites de potência.

## 7. Segurança, escopo e limites

- Não alterar OpenCore/EFI, kexts, RM, firmware GSP ou firmware da placa como parte de otimizações de user space.
- Não aplicar overclock, tensão, curva de fan ou alteração persistente de energia.
- Não substituir o pacote conhecido antes de existir backup e validação em uma cópia isolada.
- Preservar licenças e avisos de todos os componentes reaproveitados.
- Não prometer 100% de utilização constante: o objetivo é permitir que a GPU execute corretamente o trabalho solicitado, sem gargalos artificiais. Uso de GPU depende do workload.

## 8. Próxima tarefa concreta

A próxima alteração de código deve ser precedida por uma auditoria detalhada do frontend Metal e do tradutor, começando pelos contratos de device/queue/command buffer e AIR->SPIR-V. Em seguida, criar testes de caracterização antes de extrair o primeiro módulo próprio.

Este documento substitui a decisão anterior de apenas manter a arquitetura upstream sem uma trilha explícita de reconstrução modular. O reaproveitamento continua permitido, mas passa a ser decisão por componente e por evidência.
