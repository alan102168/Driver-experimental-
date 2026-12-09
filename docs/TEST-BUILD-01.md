# RTX 3050 — primeiro conjunto experimental

Base: NullMoth Driver 3.3, commit `8e5351e1367fa00663312415f3a371cf7aebfa05`.

## Alterações experimentais mantidas

- Fila opcional de pré-tradução limitada a 128 tarefas aguardando.
- Se a fila estiver cheia, somente o restante do pré-aquecimento daquela biblioteca é interrompido; a compilação sob demanda continua pelo caminho normal.
- Cálculo do número de páginas e do fim da última página no working copy de VRAM endurecido contra overflow.
- Nenhuma alteração em kexts, firmware GSP, RM ou NVK/NAK nesta etapa.

## Alteração retirada durante revisão

A tentativa de contornar falhas de alocação em `nvmtl_sf_begin` foi retirada. A primeira abordagem retornava `-1`, mas os chamadores tratam qualquer valor diferente de zero como proprietário e depois chamam `publish/retire`. Se outro thread criasse a entrada nesse intervalo, o chamador sem entrada própria poderia publicar ou aposentar o estado do outro thread. Não é seguro manter esse fallback sem redesenhar a API e seus chamadores. O comportamento upstream permanece intacto nessa parte.

## Estado de validação

**Testes portáveis aprovados:** workflow #19 e execução mais recente do job `portable-tests`:
- single-flight: 400 funções, sem duplicações no cenário principal;
- saturação da fila: aceita exatamente 128 tarefas e recusa a 129ª;
- shared-VRAM: testes de fronteira `SIZE_MAX` aprovados;
- cache persistente: testes aprovados.

**Suíte host macOS:** workflow de correção do ambiente está em execução. A execução anterior terminou com 281 testes aprovados e 18 falhas associadas a histórico Git incompleto e cabeçalhos Vulkan ausentes. O workflow foi atualizado para fornecer histórico completo e Vulkan-Headers; aguarda-se novo resultado. Não declarar a suíte aprovada até o job terminar.

**Ainda não validado:** compilação completa dos binários do driver; execução em macOS Sequoia com RTX 3050 GA107; Metal, aceleração real, estabilidade, sleep/wake e desempenho.

## Limites de build

O pipeline de release upstream depende de um Mac de build com Xcode, toolchain x86_64, árvores específicas do Mesa e dos NVIDIA Open GPU Kernel Modules, além de artefatos de build RM/KMS. O repositório experimental não possui acesso ao host privado nem aos artefatos já preparados. A existência de um workflow verde não equivale a um driver compilado.

Portanto, ainda não existe um instalador experimental compilado ou pronto para instalação. Não substituir a instalação funcional nem alterar o EFI/OpenCore com estes patches. Só preparar instalação depois de produzir e verificar um pacote completo, com hash, instruções e caminho de rollback.

Licença e avisos upstream devem ser preservados. NullMoth Driver usa PolyForm Noncommercial 1.0.0; respeite os termos.
