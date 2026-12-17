# 0.2.0-alpha.2 — comparação nominal
1. Reutilizar par Pre/Post homologado com snapshots completos. Comparar execuções e clicar Comparar métodos; verificar contagens e filtro Sem alteração. Nenhum novo job remoto.
2. Conferir identidades com os detalhes dos dois snapshots. Se houver métodos que mudaram de outcome, confirmar classificação. Adicionados/ausentes não comprovam mudança de código. Usar apenas dados de demonstração autorizados, não criar falhas em produção.
3. Testar busca, filtros, paginação visual quando houver mais de 50 resultados, fechamento/reabertura. Em par sem arquivos completos, botão indisponível. Comparações incompatíveis continuam bloqueadas.
4. Confirmar regressões de execução, snapshots, cobertura e retenção, sem nova atribuição.
5. Casos negativos/positivos e duplicidade cobertos em mocks; validar volume de 3.400 métodos e falhas reais posteriormente.

## Correção de compilação
Action 49962815451: dry-run falhou antes dos testes, pois `end` é identificador reservado no Apex em DTO_ResultArchive.methodIndex. Renomeadas as quatro ocorrências para `endIndex`, sem alterar o algoritmo ou os testes. Os demais erros de dependência derivam dessa falha. Revalidar mesmo manifest e cinco classes de teste; sem alteração de permissões ou credenciais.
