# RTX 3050 — primeiro patch experimental

Este patch é baseado exatamente no upstream NullMoth Driver 3.3 (`8e5351e1367fa00663312415f3a371cf7aebfa05`) e atua somente na fila de pré-tradução opcional.

- Limita a fila de espera a 128 tarefas.
- Se a fila estiver cheia, interrompe apenas o pré-aquecimento restante daquela biblioteca.
- A compilação normal, quando o aplicativo pede um shader, continua pelo caminho existente.
- Não altera kexts, firmware GSP, RM, NVK/NAK, nem cache persistente.
- Um segundo patch evita crash se a alocação do registro de single-flight falhar sob pressão de memória; nesse caso raro, a tradução prossegue sem deduplicação.
- Um terceiro patch corrige o cálculo do número de páginas e do limite da última página no working copy de VRAM, evitando overflow aritmético para tamanhos extremos.

**Estado:** patch e teste de saturação preparados; ainda não executados/compilados e não validados numa RTX 3050. Não instalar como se fosse uma build pronta.

## Por que testar
O código 3.3 usa uma fila FIFO e limita o número de workers, mas não limita explicitamente o número de jobs aguardando. O chamador já trata falha no envio liberando as referências retidas e encerrando o pré-aquecimento da biblioteca. Isso permite uma proteção conservadora contra backlog excessivo.

## Validação obrigatória antes de empacotar
1. Aplicar o patch à árvore upstream 3.3 exata.
2. Executar os testes portáveis existentes:
   `cc -O1 -pthread -I plugin tools/test_pretranslate.c -o /tmp/test_pretranslate && /tmp/test_pretranslate`
   `cc -O1 -pthread -I plugin tools/test_cache_file.c -o /tmp/test_cache_file && /tmp/test_cache_file`
3. O primeiro patch inclui um teste determinístico de saturação: preenche 128 posições sem iniciar workers e verifica que o 129º envio é recusado. Esse teste ainda precisa ser executado localmente.
4. O segundo patch trata falha de calloc/strdup em single-flight. Ainda falta um teste com alocador de falha injetada; a alteração deve ser revisada antes de integração.
5. O terceiro patch inclui teste de fronteira com SIZE_MAX para o cálculo de páginas; o teste portável de shared working copy também precisa passar.
6. Compilar o pacote completo em macOS com o toolchain exigido pelo upstream.
7. Instalar apenas em volume de teste com snapshot/backup; verificar aceleração gráfica, resolução, sleep/wake, logs e regressões.
8. Comparar a mesma cena e a mesma configuração com a build original, repetindo medições.

**Rollback:** remover o patch e reconstruir a versão upstream 3.3 sem alterações. Não substituir o pacote funcional antes de todos os testes.

Licença e avisos upstream devem ser preservados. NullMoth Driver usa PolyForm Noncommercial 1.0.0; respeite os termos.
