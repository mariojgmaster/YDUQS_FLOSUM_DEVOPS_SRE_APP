# Alpha.3.3a — arquivamento automático dos métodos
Depois de o runner persistir um estado terminal confirmado (Passed, Failed, Aborted ou CompletedUnverified), com Job ID conhecido, Branch e contagem positiva de métodos, tenta enfileirar o arquivador existente como único filho. Nenhum POST novo. O resultado do teste não é revertido em caso de falha de preparação do arquivo: savepoint posterior ao update terminal. A elegibilidade não se aplica a UnknownSubmission, erros operacionais ou jobs ativos/pausados. A ação manual existente permanece disponível para execuções antigas, ausência de capacidade de fila ou recuperação. Respeitar profundidade de Queueable e limite de jobs por transação; não assumir sucesso do arquivo por ter enfileirado. Arquivos permanecem privados, autorização por proprietário e Branch no worker, contagem e digest, limites de 200 páginas e 2 MB por página. Não há novos Permission Sets, campos ou credenciais.
## Homologação
1. Executar nova classe curta ou RunLocalTests de demonstração. Após resultado terminal, abrir Ver resultados sem clicar Arquivar resultados; confirmar estado Collecting ou Complete e fonte local ao concluir.
2. Fechar/reabrir Branch enquanto arquiva; conferir contagem, métodos, mensagens e ausência de novo Job Apex remoto.
3. Em execução antiga não arquivada, confirmar opção manual continua funcionando; em arquivo completo, confirmar não há duplicação.
4. Quando houver falha ou limite de fila, confirmar resultado dos testes permanece inalterado e opção de retomada permanece disponível.
5. Retestar cobertura atual, conexão, histórico e acesso sem PS adicional.
## Limites e próximos incrementos
Não retroprocessar automaticamente execuções existentes. Arquivo automático é best effort, não garantia de completude quando alvo está indisponível ou limite de fila é atingido; verificar status. Sem coleta automática de cobertura, expurgo ou alteração de retenção nesta versão. A cobertura histórica será captura agregada datada, não exclusiva do job. Política de retenção será definida antes de qualquer exclusão.

Homologação funcional: 11/11 critérios aprovados pelo operador, inclusive arquivamento automático, ausência de duplicação e regressões sem novas atribuições.
