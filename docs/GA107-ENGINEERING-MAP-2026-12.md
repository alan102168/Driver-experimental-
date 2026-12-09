# Engenharia do caminho RTX 3050 GA107 — mapa técnico

Data da auditoria: 2026-12-09  
Branch auditada: `rtx3050-dev`  
HEAD auditado: `b23932d0057767b3921a43712607e9139746f151`  
Upstream NullMoth auditado: `8e5351e1367fa00663312415f3a371cf7aebfa05` (3.3)  
Alvo informado: GeForce RTX 3050 6 GB, GA107, PCI ID `10DE:2584`; host Ryzen 7 5700 / ASRock A520M-HVS / 16 GB.

## 1. Resultado executivo

O projeto é uma camada experimental de otimização e validação sobre o NullMoth; ele não é um driver NVIDIA independente. O repositório experimental contém documentação, testes portáveis, um script de patches com âncoras estritas e um workflow. O código de produção do plugin, tradutor, NVK/NAK e extensões de kernel continua no upstream e em árvores de build externas.

A cadeia de execução documentada é:

```
Aplicação Metal / WindowServer / Core Image / MPS
        |
        v
NVMTLDriver.bundle (API Metal implementada sobre Vulkan)
        |
        +--> AIR (bitcode Metal) --> translator Rust --> SPIR-V
        |                                      |
        |                                      v
        +----------------------------------> NVK (Mesa Vulkan)
                                               |
                                               v
                                         NAK (compilador de shaders NVIDIA)
                                               |
                                      comandos / recursos Vulkan
                                               |
                                               v
                              NVRM.kext / RM + NVKMS em XNU
                                               |
                                               v
                                      firmware NVIDIA GSP
                                               |
                                               v
                                  GPU GA107 / RTX 3050
```

Caminho de apresentação e desktop, relacionado mas distinto:

```
WindowServer --> NVRMFB.kext (IOFramebuffer / modos / vblank)
             --> NVAccel.kext (IOAccelerator / IOSurface / composição)
             --> NVRMAGDC.kext (política Apple Graphics Device Control)
```

O objetivo desta auditoria é entender e medir cada fronteira. Não há evidência suficiente para declarar a RTX 3050 fisicamente validada pelo upstream: a matriz de suporte do NullMoth lista Ampere/RTX 30 como família coberta pela tabela, mas deixa validação física Ampere pendente. A visibilidade do dispositivo Metal no 1401 comprova enumeração/exposição, não execução correta, aceleração sustentada ou desempenho.

## 2. O que cada peça faz

### 2.1 Aplicação, Metal e plugin

A aplicação pede objetos Metal (device, command queue, command buffer, encoder, pipeline, buffer e texture). O plugin `NVMTLDriver.bundle` implementa esses contratos e traduz o trabalho para Vulkan. É aqui que se decide como recursos Metal são representados, como argumentos e texturas são ligados, como pipelines são criados e como comandos são agrupados.

Pontos críticos:
- compatibilidade semântica Metal -> Vulkan (formatos, layouts, amostras, sampler, argument buffers, barreiras e eventos);
- custo de criação de pipeline e compilação fria;
- vida útil/retenção de recursos e sincronização;
- comportamento de command buffer: submetido não significa concluído.

Apple documenta que `commit` agenda o command buffer na fila; a conclusão é um estado posterior e pode ser observada por completion handler ou espera. Recursos que conflitam entre leitura/escrita precisam de sincronização adequada. Portanto, não se pode medir só o tempo de `commit` e chamá-lo de tempo de GPU.

### 2.2 AIR -> SPIR-V

Shaders Metal chegam como AIR/bitcode. O tradutor `libnvmtl_translate.dylib` (projeto Rust `metal2vulkan`, baseado em metal2vulkan) converte AIR em SPIR-V, com caminhos auxiliares para lowering, reflection, function constants e linking.

O wrapper Cargo usa edition 2021; o crate `metal2vulkan` declara MSRV Rust 1.87. O workflow de smoke build fixa Rust 1.98.1. Trocar edição ou reescrever o tradutor não é otimização por si só: primeiro é preciso separar tempo de parsing, lowering, emissão SPIR-V, validação e cache.

O plugin calcula identidade/hash do binário tradutor e inclui modos relevantes no nome/tag do cache. Se não conseguir representar o tag completo, desativa o cache naquele processo em vez de misturar shaders de modos diferentes. O cache de SPIR-V e o cache de arquivo têm validação de integridade e escrita temporária/rename atômico.

### 2.3 NVK e NAK

NVK é a implementação Vulkan de Mesa para NVIDIA. No projeto NullMoth, Mesa é adaptado para macOS/XNU e a build indicada pelo upstream usa o commit Mesa `90a959eb` (26.3.0-rc3), com uma sequência de patches específica. NVK recebe SPIR-V e monta o caminho NVIDIA de recursos, memória, comandos e pipelines.

NAK é o compilador de shaders NVIDIA integrado ao NVK. A implementação atual é Rust; não deve ser reescrita em C++ por preferência estética. As alterações speed267 descritas pelo upstream são experimentos de compilador com resultados principalmente em GB7/Apple M-series e proxies Vulkan, não em GA107. Cada otimização precisa de compilação correta, inspeção de registradores/spills/ocupação e A/B na RTX 3050.

O build Mesa/NVK preserva Meson + Ninja. CMake não deve ser introduzido como build global do Mesa.

### 2.4 Kernel, RM, GSP e GPU

O upstream documenta NVRM como a camada de resource manager baseada nos NVIDIA Open GPU Kernel Modules, portada para XNU. Ela reivindica o dispositivo PCI, mapeia BARs, inicializa o adaptador e conversa com o firmware GSP. NVKMS fornece a camada de modesetting; NVRMFB publica heads como displays; NVAccel integra superfícies usadas pelo WindowServer/IOSurface.

O firmware GSP inicializa e administra partes do hardware NVIDIA. A GPU executa o trabalho final: escalonamento interno de engines/SMs, leitura/escrita em memória, execução de shaders e operações de cópia. O caminho do driver precisa manter consistentes endereços, mapeamentos, sincronização e estados entre user space, kernel e firmware.

**Limite de escopo:** não modificar RM, kexts, firmware GSP, BAR/PCIe, OpenCore/EFI ou firmware da placa para experimentos de desempenho de user space. Essa fronteira é de alto risco e não há instrumentação/validação física suficiente para justificar mudanças nela.

### 2.5 CPU, PCIe, RAM e VRAM

A CPU Ryzen executa aplicação, plugin, tradutor, Mesa/NAK e preparação de comandos. A GPU é um dispositivo PCIe separado com VRAM própria. O caminho de dados pode envolver:
- CPU RAM -> staging/transfer -> VRAM;
- GPU lê/escreve VRAM durante kernels e renderização;
- resultados VRAM -> cópia/mapeamento -> CPU RAM quando a API exige leitura;
- apresentação de imagem para o WindowServer/CAMetalLayer.

A largura de banda, o tamanho das transferências, o número de cópias, a granularidade, a sincronização e o uso de memória mapeada podem dominar um workload mesmo quando o shader é rápido. Não presumir que Shared/host-visible seja equivalente a VRAM local numa GPU discreta.

O header experimental `nvmtl_shared_wc.h` implementa uma working copy em VRAM opcional para buffers Shared que a GPU escreve: hashes por página de 4 KiB detectam alterações no lado host; páginas alteradas são enviadas antes do submit; depois da conclusão o conteúdo é copiado de volta e os hashes são refeitos. A política é opt-in (`NVMTL_SHARED_VRAM=1`) e limitada por janela de tamanho. O comentário upstream cita uma razão de desempenho observada em um kernel, mas isso não é um benchmark da RTX 3050; o ganho líquido depende de bytes copiados, custo de hash, frequência de sincronização e se o kernel realmente reutiliza os dados na VRAM.

### 2.6 Apresentação de frames

A documentação upstream descreve que o caminho Metal WSI do NVK no macOS usa uma imagem linear host-visible e cópia para o drawable `CAMetalLayer` pelo helper de camada, em vez do caminho de textura Metal nativo. Isso pode adicionar cópia e sincronização à apresentação. A mesma documentação explica um problema de ordenação entre swap do WindowServer e fence NVK: aguardar apenas submissão não garante que o desenho terminou; a correção de desktop espera conclusão no caminho específico do WindowServer. Para RTX 3050, medir separadamente renderização, cópia de apresentação, vblank e tempo de frame.

## 3. Pré-tradução e cache: fluxo já auditado

A pré-tradução é opt-in por `NVMTL_PRETRANSLATE=1`; o número de workers é 1–4, padrão 2. Ao criar uma biblioteca, o plugin enumera entry points elegíveis, retém biblioteca e nome, e envia tarefas para uma fila FIFO. Workers executam a mesma função de compilação usada pelo caminho sob demanda. Variantes com function constants e funções que exigem linking continuam no caminho de pipeline.

O mecanismo single-flight evita que duas threads traduzam simultaneamente a mesma chave: uma é dona da tradução; as outras aguardam ou retornam sem esperar, conforme o caminho. O resultado fica publicado até o cache poder ser consultado.

Riscos verificados:
- antes do patch experimental, a fila não tinha limite de profundidade; o impacto real de memória/latência depende do workload;
- o patch limita tarefas aguardando a 128 e, quando cheio, recusa apenas prewarm; o caminho sob demanda continua;
- `pthread_create` falhando após enfileirar ainda é um caso a testar: o submit original pode retornar sucesso com job enfileirado e sem worker recém-criado;
- o cap de 128 ainda não tem benchmark de latência/starvation em workload real;
- testes portáveis simulam funções e threads; não exercitam Metal, NVK ou GPU.

O cache persistente tem footer com magic, comprimento e hash; escrita vai para arquivo temporário, sincroniza e renomeia. O cache SPIR-V usa tags para build do tradutor e modos de tradução, evitando reaproveitar artefatos incompatíveis.

## 4. Patches experimentais atualmente no branch

O script `tools/apply_experimental_patches.py` aplica alterações somente quando cada âncora aparece exatamente uma vez (fail-closed).

1. Fila de pretranslation: máximo 128 tarefas aguardando; quando saturada, interrompe prewarm adicional sem bloquear o chamador.
2. Working copy Shared VRAM: cálculo de páginas evita overflow em `size + page - 1`; cálculo do fim da página evita multiplicação/índice fora do intervalo.

O script também injeta testes de saturação e fronteiras. Isso não altera o código fonte do repo experimental para conter o driver inteiro: as alterações são aplicadas a uma cópia temporária upstream durante CI/build.

Não há mudança experimental no código NAK ativa no branch. Os candidatos speed267 devem continuar desativados/isolados até validação GA107.

## 5. Hipóteses de gargalo — não são conclusões

| Prioridade de investigação | Hipótese | Como provar ou descartar |
|---|---|---|
| 1 | Pipeline/shader frio demora por tradução AIR->SPIR-V, compilação NAK ou criação de pipeline | medir cada etapa separadamente; comparar cold vs warm; correlacionar cache hit/miss |
| 2 | Transferências/cópias e sincronização RAM<->VRAM dominam alguns workloads | bytes e duração por direção; buffers Shared/Private; número de waits e cópias de apresentação |
| 3 | Apresentação WSI/cópia para CAMetalLayer ou espera do WindowServer limita frame pacing | medir GPU completion, present, vblank e CPU frame time em separado |
| 4 | Fila de pretranslation causa retenção de objetos ou trabalho inútil | high-water mark, tempo de espera, bytes retidos aproximados, cache hit e demanda posterior |
| 5 | Scheduler/NAK e pressão de registradores reduzem throughput em kernels específicos | disassembly, GPRs, spills, ocupação estimada e A/B por kernel |

Não escolher a otimização antes de identificar qual dessas etapas está no caminho crítico do workload real.

## 6. Plano mínimo de instrumentação

Instrumentação opt-in, agregada e de baixo custo; evitar log por instrução ou por acesso a recurso.

- Tradução: duração AIR->SPIR-V, bytes de entrada/saída, stage, sucesso/falha, cache hit/miss.
- Pipeline: duração total e duração de cada etapa; distinguir pipeline cold, cache hit e linking/function constants.
- Pretranslation: queued/done/translated/cached/skipped/refused, profundidade atual e máxima, workers iniciados, falhas de criação de thread, tempo fila->início.
- Submissão: CPU encode time, tempo de `commit`/submit, tempo até scheduled e até completed.
- Memória: bytes upload/download, quantidade de ranges, páginas sujas, bytes de cópia WSI, alocações e falhas.
- GPU: temperatura, clocks, potência, P-state, utilização, throttling, faults e resets, quando a interface de diagnóstico fornecer esses dados.
- Desktop: tempo de frame, present/vblank, flip-latch timeout, WindowServer PID/crashes.

Cada medição deve carregar identificador do workload, versão macOS, versão NullMoth, SHA dos binários, estado do cache, resolução, preset e temperatura inicial/final.

## 7. Protocolo A/B para GA107

1. Congelar ambiente: mesma versão macOS, NullMoth, Mesa, binários, resolução, configurações, workload e temperatura inicial aproximada.
2. Baseline sem otimização experimental, primeiro execução fria e depois execuções quentes.
3. Repetir o mesmo teste várias vezes; reportar mediana, p95 e dispersão, não o melhor resultado.
4. Alterar uma única variável por vez e manter chave de desligamento.
5. Validar imagem/resultados, logs, estabilidade sustentada, suspensão/retorno e desktop.
6. Reverter automaticamente se houver corrupção, falha de GPU, regressão consistente ou erro de sincronização.
7. Só promover para padrão depois de benefício reproduzível e sem regressão relevante em workloads diferentes.

Separar rigorosamente testes portáveis, build de componentes, testes host macOS e validação física na RTX 3050. CI verde não substitui o último item.

## 8. Estado de validação em 2026-12-09

- CI do commit `b23932d0057767b3921a43712607e9139746f151`: job `portable-tests` passou.
- Na última consulta, `macos-host-tests` e `component-build-smoke` ainda estavam em execução; o plugin Metal x86_64 já havia compilado e o tradutor Rust ainda estava compilando.
- A execução anterior #40 passou e produziu um pacote experimental de teste, mas isso não prova execução na GPU física.
- Nenhuma validação física GA107, benchmark Metal sustentado ou teste completo sleep/wake foi apresentado nesta auditoria.

## 9. O que falta para uma engenharia realmente completa

1. Capturar versão/build exatos do macOS que está atualmente instalado e versão do pacote NullMoth realmente ativo.
2. Obter relatório 1401 recente com PCI ID/subsystem ID, BARs, estado do RM/GSP, GPU state, logs do plugin e faults.
3. Medir workload Metal reproduzível na RTX 3050.
4. Auditar o código-fonte completo das fronteiras de alocação/mapeamento, command submission, fences, WSI, cópias e gerenciamento de energia no upstream exato.
5. Reproduzir a build completa com toolchains e dependências pinadas; documentar hash e manifest do pacote.
6. Executar testes físicos repetíveis de renderização, compute, memória, estabilidade e sleep/wake.

## 10. Referências técnicas primárias

- NullMoth architecture: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/HOW-IT-WORKS.md
- NullMoth card validation: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/CARD-SUPPORT.md
- NullMoth speed267 NAK notes: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/nvk/speed267/README.md
- Mesa NVK: https://docs.mesa3d.org/drivers/nvk.html
- Apple Metal command structure: https://developer.apple.com/documentation/metal/setting-up-a-command-structure
- Apple Metal synchronization: https://developer.apple.com/documentation/metal/resource-synchronization
- Apple command buffer lifecycle: https://developer.apple.com/documentation/metal/mtlcommandbuffer

## Conclusão

A rota mais promissora não é reescrever o driver inteiro nem trocar todas as linguagens. É tornar cada fronteira observável, medir o caminho crítico da GA107, provar correção e só então otimizar um subsistema por vez. O ponto mais importante que permanece aberto é a validação física da RTX 3050: sem ela, qualquer alegação de velocidade, estabilidade total ou suporte completo seria especulação.
