# RTX 3050 — primeiro conjunto experimental

Base: NullMoth Driver 3.3, commit `8e5351e1367fa00663312415f3a371cf7aebfa05`.

## Alterações experimentais

- Fila opcional de pré-tradução limitada a 128 tarefas aguardando.
- Se a fila estiver cheia, somente o restante do pré-aquecimento daquela biblioteca é interrompido; a compilação sob demanda continua pelo caminho normal.
- `nvmtl_sf_begin` agora verifica falhas de `calloc` e `strdup`; se o registro single-flight não puder ser alocado, a tradução prossegue sem deduplicação, evitando desreferência nula.
- Cálculo do número de páginas e do fim da última página no working copy de VRAM endurecido contra overflow.
- Nenhuma alteração em kexts, firmware GSP, RM ou NVK/NAK nesta etapa.

## Estado de validação

**Aprovados:** workflow #19, commit `bba708f7`, executou com sucesso os testes portáveis no Ubuntu:
- teste de single-flight: 400 funções, sem duplicações no cenário principal;
- saturação da fila: aceita exatamente 128 tarefas e recusa a 129ª;
- shared-VRAM: testes de fronteira `SIZE_MAX` aprovados;
- cache persistente: testes aprovados.

O workflow #20 adiciona a suíte oficial de testes host do upstream em `macos-15`; sua execução ainda está em andamento neste registro.

**Ainda não validado:** alocador com falha injetada para o caminho de OOM; compilação completa dos binários do driver; execução em macOS Sequoia com RTX 3050 GA107; Metal, aceleração real, estabilidade, sleep/wake e desempenho.

## Limites importantes

Os testes portáveis e host não substituem um teste físico com a RTX 3050. O pipeline de release upstream depende de um Mac de build com Xcode, toolchain x86_64, árvores específicas do Mesa e dos NVIDIA Open GPU Kernel Modules, além dos artefatos de build RM/KMS. O repositório experimental não possui acesso a esse host privado nem aos artefatos já preparados. Portanto, ainda não existe um instalador experimental compilado ou pronto para instalação.

Não substituir a instalação funcional nem alterar o EFI/OpenCore com estes patches. Só preparar uma instalação depois de produzir e verificar um pacote completo, com hash, instruções e caminho de rollback.

Licença e avisos upstream devem ser preservados. NullMoth Driver usa PolyForm Noncommercial 1.0.0; respeite os termos.
