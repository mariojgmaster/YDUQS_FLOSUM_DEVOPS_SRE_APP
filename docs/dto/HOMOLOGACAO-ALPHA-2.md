# Homologação 0.1.0-alpha.2 — diagnóstico de uma classe
Escopo: sandbox, uma classe informada, RunSpecifiedTests, Apex, sem cobertura. Não RunLocalTests. Sem alteração de pipeline. Acesso ao histórico privado do solicitante; permissões de leitura apenas, escrita pelo serviço Apex autorizado.
1. Verificar regressão do cadastro e do LWC; sem target ativo não deve iniciar.
2. Executar MANUAL-STEP-001 em sandbox autorizada e cadastrar target. Preencher principal no Setup, atribuir acesso ao principal, confirmar Org ID e Testar conexão. Não enviar segredos pelo chat.
3. Em Branch, escolher target, informar classe Apex conhecida com teste rápido e clicar Executar teste. Confirmar registro Requested/Queued e ID remoto 707 quando aceito.
4. Atualizar histórico; fechar a página e reabrir após o job terminar. Confirmar resultado e contagens com Apex Test Execution do target. Atualização da UI a cada 15s consulta dados locais apenas; Queueable encadeado consulta remoto com atraso mínimo de 1 min, até 30 tentativas por ciclo.
5. Enquanto ativa, tentar segundo disparo controlado: deve rejeitar por chave única do Org ID, inclusive para dois cadastros da mesma org. Após terminal confirmado, permite novo diagnóstico.
6. Verificar rejeição de classe inválida, target desativado ou org não sandbox. Simular 403/timeout somente em ambiente de teste e com mock; 4xx explícito encerra, POST ambíguo mantém bloqueio, nunca reenviar.
7. MonitoringPaused permite ao proprietário retomar somente o GET de job conhecido. UnknownSubmission exige reconciliação administrativa; nenhum botão para reenviar ou liberar indiscriminadamente. Falha fatal da fila local pode exigir intervenção; recuperação administrativa avançada e scheduler central ficam para incremento seguinte.
Limitações: não coleta métodos individuais, não calcula cobertura, não associa Metadata Log nem fases pré/pós, não instala credenciais de target, não valida acesso real sem configuração manual. O resultado Passed usa contagens agregadas confirmadas. O histórico é privado por padrão.
Fonte: https://developer.salesforce.com/docs/platform/api-tooling/guide/intro-rest-resources-testing-runner-async.html
