# Alpha.3.2b — arquivo de resultados sob demanda
Alpha.3.2a: 10/10 critérios aprovados pelo operador, incluindo consulta histórica e falhas/Stack Trace. Evidência de demonstração: 9/9 classes e 32 métodos, tempo remoto 5 s. Sem identificadores reais no Git.
## Entrega
Ação Arquivar resultados, disponível ao abrir uma execução terminal, inclusive antiga. Queueable sob identidade do solicitante, páginas de até 50 métodos, cada uma armazenada como JSON em Salesforce Files privado do operador, sem compartilhamento público ou com terceiros. Referência lógica em SnapshotManifest__c (interno, não exposto via FLS), ID imutável da ContentVersion e SHA-256. Não há cópia em Git ou fora das orgs.
Manifesto inclui versão, estado, páginas, cursor, contagem e job local. Comparar contagem local e remota e exigir soma final igual ao total; estado Complete só após conclusão. Limite 200 páginas / 10.000 métodos e 2 MB por página; em caso de excesso, divergência ou falha, não afirmar completude. Pausa com retomada do GET conhecido, sem executar testes novamente. Arquivo completo lido localmente por ID e digest após checks de propriedade e acesso à Branch; não exige target ativo. Arquivo apagado ou ilegível retorna erro, não recorre silenciosamente ao target.
Sem criação ou alteração de PS, credenciais ou configurações Flosum. ContentVersion inserida em USER_MODE; permissões nativas de Files necessárias. Snapshot por demanda neste incremento; arquivamento automático, retenção, purga e cobertura por classe ainda não implementados. A fase de coleta é independente do resultado dos testes. Arquivos privados podem conter dados sensíveis presentes nas mensagens e stack traces; não compartilhar externamente.
## Homologação
1. Confirmar regressão de conexão, RunLocalTests e detalhes da alpha.3.2a.
2. Em execução antiga concluída, abrir Ver resultados e clicar Arquivar resultados; confirmar estado e contagem.
3. Fechar/reabrir a Branch durante a coleta; verificar estado e fonte Snapshot local verificado quando completa.
4. Conferir métodos, falhas e duração com a consulta original. Confirmar ausência de novo job remoto.
5. Em target de demonstração e somente se apropriado, desativar temporariamente o registro DTO Target (não ECA nem credencial); abrir o snapshot completo, validar leitura offline e restaurar Enabled. Não executar se houver job em curso.
6. Validar que outro usuário sem propriedade não consegue consultar o arquivo pelo DTO. Não criar compartilhamento público.
7. Em teste maior, verificar várias páginas, retomada após falha e contagem integral. Não apagar dados remotos para testar.
8. Confirmar ausência de novas atribuições e preservação do acesso de autenticação.

A fila usa System.enqueueJob padrão. Caso a org central imponha limite de profundidade de encadeamento, a coleta pausa antes de ultrapassá-lo e permite retomada. O teste de estado ativo do job é isolado do agendador de testes; a duplicidade real continua sendo critério funcional.

Correção do ciclo de fila: a identidade lógica de cada worker é um nonce aleatório persistido no manifesto, renovado a cada página ou retomada, independente de AsyncApexJob.Id. A documentação oficial Queueable informa que System.enqueueJob pode retornar null em teste. O ID do job continua utilizado para verificar atividade; o nonce impede processamento por workers obsoletos. Testes verificam enfileiramento, nonce válido/obsoleto e pausa real sem Branch. https://developer.salesforce.com/docs/platform/apex-ref/references/apex-ref/apex-class-system-queueable.html

Homologação funcional: 11/11 critérios aprovados pelo operador, incluindo 32 métodos arquivados, leitura local, reabertura e ausência de nova execução Apex, sem atribuições adicionais. Dry-run e deploy da correção final passaram com 38 testes Apex. Casos de volume maior, interrupção multipágina e verificação independente sem conexão ainda não comprovados.
