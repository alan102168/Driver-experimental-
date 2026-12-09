# RTX 3050 — primeiro conjunto experimental

Base: NullMoth Driver 3.3, commit `8e5351e1367fa00663312415f3a371cf7aebfa05`.

## Alterações experimentais mantidas

- Fila opcional de pré-tradução limitada a 128 tarefas aguardando.
- Se a fila estiver cheia, somente o restante do pré-aquecimento daquela biblioteca é interrompido; a compilação sob demanda continua pelo caminho normal.
- Cálculo do número de páginas do working copy de VRAM usa divisão sem overflow.
- O fim da página é calculado sem multiplicação que possa transbordar; índices fora do intervalo são limitados ao fim do buffer.
- Nenhuma alteração em kexts, firmware GSP, RM ou NVK/NAK nesta etapa.

A aplicação das mudanças é feita somente por `tools/apply_experimental_patches.py`, com âncoras únicas e falha fechada. Os rascunhos de `.patch` não verificados foram removidos para evitar aplicação manual incorreta.

## Alteração retirada durante revisão

A tentativa de contornar falhas de alocação em `nvmtl_sf_begin` foi retirada. A primeira abordagem retornava `-1`, mas os chamadores tratam qualquer valor diferente de zero como proprietário e depois chamam `publish/retire`. Se outro thread criasse a entrada nesse intervalo, o chamador sem entrada própria poderia publicar ou aposentar o estado do outro thread. Não é seguro manter esse fallback sem redesenhar a API e seus chamadores. O comportamento upstream permanece intacto nessa parte.

## Estado de validação

**Testes portáveis aprovados** no workflow mais recente:
- single-flight: 400 funções, sem duplicações no cenário principal;
- saturação da fila: aceita exatamente 128 tarefas e recusa a 129ª;
- shared-VRAM: testes de fronteira `SIZE_MAX`, última página e índice fora do intervalo;
- cache persistente.

**Suíte host macOS:** uma execução anterior teve 292 testes aprovados, 7 falhas, 1 ignorado e 9 não executados. As falhas restantes eram sobretudo controles negativos que dependiam de commits históricos ausentes e um teste de pré-processamento que exigia cabeçalhos Metal 4 mais novos. O workflow foi corrigido para buscar branches/tags upstream e usar runner macOS 26 com SDK mais novo. A execução de validação atual ainda está em andamento; não declarar a suíte aprovada até o job terminar.

**Ainda não validado:** compilação completa dos binários do driver; execução em macOS Sequoia com RTX 3050 GA107; Metal, aceleração real, estabilidade, sleep/wake e desempenho.

## Limites de build

Os scripts oficiais de release precisam de Xcode, toolchain Rust x86_64, Mesa/NVK preparado e NVIDIA Open GPU Kernel Modules 620.70.06 com os arquivos RM/KMS compilados. Os scripts de release usam um host macOS configurado por `NULLMOTH_BUILD_HOST` e `NULLMOTH_BUILD_ROOT`; o repositório experimental não tem acesso ao host de build do upstream nem aos artefatos já preparados.

Um workflow de testes verde não equivale a um driver compilado. Portanto, ainda não existe instalador experimental compilado ou pronto para instalação. Não substituir a instalação funcional nem alterar o EFI/OpenCore. Só preparar instalação depois de produzir e verificar um pacote completo, com hash, instruções e caminho de rollback.

Licença e avisos upstream devem ser preservados. NullMoth Driver usa PolyForm Noncommercial 1.0.0; respeite os termos.
