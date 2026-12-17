# 0.2.0-alpha.2 — comparação nominal
1. Reutilizar par Pre/Post homologado com snapshots completos. Comparar execuções e clicar Comparar métodos; verificar contagens e filtro Sem alteração. Nenhum novo job remoto.
2. Conferir identidades com os detalhes dos dois snapshots. Se houver métodos que mudaram de outcome, confirmar classificação. Adicionados/ausentes não comprovam mudança de código. Usar apenas dados de demonstração autorizados, não criar falhas em produção.
3. Testar busca, filtros, paginação visual quando houver mais de 50 resultados, fechamento/reabertura. Em par sem arquivos completos, botão indisponível. Comparações incompatíveis continuam bloqueadas.
4. Confirmar regressões de execução, snapshots, cobertura e retenção, sem nova atribuição.
5. Casos negativos/positivos e duplicidade cobertos em mocks; validar volume de 3.400 métodos e falhas reais posteriormente.

## Correção de compilação
Action 49962815451: dry-run falhou antes dos testes, pois `end` é identificador reservado no Apex em DTO_ResultArchive.methodIndex. Renomeadas as quatro ocorrências para `endIndex`, sem alterar o algoritmo ou os testes. Os demais erros de dependência derivam dessa falha. Revalidar mesmo manifest e cinco classes de teste; sem alteração de permissões ou credenciais.

## Revalidação de cobertura
Action 49963749277: compilação aprovada e 57/57 testes sem falhas, mas DTO_ExecutionController com 73% de cobertura (evidência da tela Salesforce). Testar caminhos reais de consulta em USER_MODE, leitura de par, índice Pre/Post com Files íntegros, snapshots ausentes, paginação inválida, execução ativa e IDs inválidos. Helpers privados separados da autorização pública sem bypass em produção. Manter os cinco testes relacionados e o requisito de cobertura. Acompanhar o dry-run antes de liberar homologação; distinguir status do deploy. Nenhuma mudança de PS, credenciais ou manifest.

Aceite final: 14/14 critérios aprovados pelo operador; deploy confirmado na Action 49964406918, 58 Apex, 179 executor e 12 Jest, sem advertências de cobertura.
