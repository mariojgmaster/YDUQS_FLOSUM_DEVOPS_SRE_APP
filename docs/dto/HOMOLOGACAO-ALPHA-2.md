# Homologação 0.1.0-alpha.2 — diagnóstico de uma classe
Escopo: sandbox ou Developer Edition de demonstração cadastrada, uma classe informada, RunSpecifiedTests, Apex, sem cobertura. Não RunLocalTests. Sem alteração de pipeline. Acesso ao histórico privado do solicitante; permissões de leitura apenas, escrita pelo serviço Apex autorizado.
1. Verificar regressão do cadastro e do LWC; sem target ativo não deve iniciar.
2. Executar MANUAL-STEP-001 em sandbox ou Developer Edition de demonstração autorizada e cadastrar target. Preencher principal no Setup, atribuir acesso ao principal, confirmar Org ID e Testar conexão. Não enviar segredos pelo chat.
3. Em Branch, escolher target, informar classe Apex conhecida com teste rápido e clicar Executar teste. Confirmar registro Requested/Queued e ID remoto 707 quando aceito.
4. Atualizar histórico; fechar a página e reabrir após o job terminar. Confirmar resultado e contagens com Apex Test Execution do target. Atualização da UI a cada 15s consulta dados locais apenas; Queueable encadeado consulta remoto com atraso mínimo de 1 min, até 30 tentativas por ciclo.
5. Enquanto ativa, tentar segundo disparo controlado: deve rejeitar por chave única do Org ID, inclusive para dois cadastros da mesma org. Após terminal confirmado, permite novo diagnóstico.
6. Verificar rejeição de classe inválida, target desativado ou edição não autorizada (não sandbox e não Developer Edition). Simular 403/timeout somente em ambiente de teste e com mock; 4xx explícito encerra, POST ambíguo mantém bloqueio, nunca reenviar.
7. MonitoringPaused permite ao proprietário retomar somente o GET de job conhecido. UnknownSubmission exige reconciliação administrativa; nenhum botão para reenviar ou liberar indiscriminadamente. Falha fatal da fila local pode exigir intervenção; recuperação administrativa avançada e scheduler central ficam para incremento seguinte.
Limitações: não coleta métodos individuais, não calcula cobertura, não associa Metadata Log nem fases pré/pós, não instala credenciais de target, não valida acesso real sem configuração manual. O resultado Passed usa contagens agregadas confirmadas. O histórico é privado por padrão.
Fonte: https://developer.salesforce.com/docs/platform/api-tooling/guide/intro-rest-resources-testing-runner-async.html

## Alpha.2.1 — correção de DML e compatibilidade de demonstração
API 67 usa USER_MODE por padrão. As consultas de Branch/target e histórico permanecem em USER_MODE; os campos de controle internos e gravações do registro DTO usam SYSTEM_MODE explícito no serviço autorizado, com sharing e OwnerId. Não conceder Create/Edit direto no histórico. Developer Edition pode retornar IsSandbox=false: confirmar OrganizationType no endpoint remoto antes de qualquer POST. Não aceitar org corporativa de produção nesta versão. Nenhum teste remoto real durante CI.

### Testes isolados
As operações internas de montagem da solicitação, persistência, histórico e retomada são testadas sem criar registros gerenciados Flosum. Os endpoints públicos continuam exigindo autorização, Branch acessível e target ativo. A integração com uma Branch e uma org reais é critério de homologação funcional; os mocks não comprovam runtime remoto.

### Alpha.2.2 — diagnóstico de conexão
A consulta de identidade volta ao contrato original (Id, IsSandbox), separada da consulta de edição (somente não sandbox). O resultado de classificação é convertido explicitamente em String. O runner usa a mesma verificação e bloqueia orgs que não sejam sandbox ou Developer Edition. As mensagens identificam etapa, HTTP, autenticação, timeout ou JSON inválido sem mostrar mensagens brutas. Repetir Testar conexão com a configuração já existente; nenhum segredo ou acesso adicional é requerido pelo código. A causa exata da regressão anterior depende do reteste real.
