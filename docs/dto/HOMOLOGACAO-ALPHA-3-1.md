# Alpha.3.1 — regressão Apex local
Escopo: RunLocalTests (Apex somente, excluir managed packages instalados), fase, solicitação opcional de cobertura, progresso e tempo desde a solicitação. Sem deploy no target. Sandbox/Developer Edition verificadas. A coleta de detalhes, snapshots, cobertura por classe e associação com Metadata Log ficam para alpha.3.2. O tempo exibido inclui fila e atraso de monitoramento; não é o tempo puro de CPU nem duração remota exata.
## Proteção de acesso
Manifest incremental sem DTO_Test_Admin, DTO_Test_Operator ou PS local de autenticação. Novo DTO_Test_Regression contém somente leitura dos 3 novos campos; atribuição manual ao RM. Sem esse PS, diagnóstico individual legado continua operacional. Não modificar ECA, NC, EC nem permissões já configuradas.
## Homologação
1. Antes de atribuir novo PS, confirmar conexão e diagnóstico individual anterior.
2. Atribuir DTO Test Regression e recarregar Branch. Verificar opções de escopo/fase/cobertura.
3. Escolher target de demonstração homologado; testar conexão.
4. Executar uma classe com fase Standalone e cobertura desmarcada; comparar resultado anterior.
5. Escolher RunLocalTests. Verificar confirmação obrigatória, ausência de campo de classe e reset de confirmação ao trocar target/escopo/fase/cobertura.
6. Em janela autorizada no target de demonstração, confirmar e executar RunLocalTests. Acompanhar job, progresso, fase, tempo local, falhas e resultado; comparar com Apex Test Execution nativo. Sem execução de managed packages instalados ou testes Flow conforme contrato da API.
7. Durante a execução, verificar rejeição de duplicidade e fechar/reabrir a Branch; não iniciar novo job em caso de estado desconhecido.
8. Cobertura opcional apenas solicita coleta ao target; validar separadamente a existência dos dados nativos. Não tratar cobertura agregada como snapshot exclusivo do job.
9. Confirmar preservação da autenticação anterior. Nenhum teste real no target é iniciado pela CI.

## Homologação funcional e consolidação
Os 13 critérios foram aprovados pelo operador; RunLocalTests em ambiente de demonstração retornou 32/32 métodos, zero falhas, aproximadamente 63 s desde a solicitação; coleta solicitada. O operador solicitou incorporar a permissão adicional ao Admin. Após verificar a migração, retirar a atribuição DTO_Test_Regression somente dos administradores que já possuem DTO_Test_Admin; manter a definição legada enquanto houver dependências. Retestar conexão, opção RunLocalTests e histórico sem a atribuição legada. Não remover PS de credenciais.

Consolidação homologada pelo operador: 6/6 critérios aprovados, remoção da atribuição de regressão, nova execução de 32/32 métodos sem falhas, 62 segundos desde a solicitação. A definição legada permanece por compatibilidade até inventário de dependências; testes atualizados na alpha.3.2a.
