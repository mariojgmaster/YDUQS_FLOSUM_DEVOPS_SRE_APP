# SPEC-001 — Arquitetura
Status: aprovada conceitualmente; implementação incremental.
A org central Flosum hospeda Apex, LWC e dados próprios DTO_. O target oferece apenas APIs Salesforce e ECA. Não há dependência de objetos DevSre_ ou de servidores externos no runtime.
Reutilizar Flosum__Organisation__c, Flosum__Branch__c, Flosum__Metadata_Log__c como referências. Não ler credenciais internas nem inserir logs gerenciados. O cadastro de targets é próprio. A relação com a org Flosum é explícita, e a identidade remota é comparada ao Org ID cadastrado antes de qualquer execução.
0.1.0-alpha.1: configuração, autorização e conexão GET. Alpha.2: submissão e monitoramento de uma classe. Alpha.3: RunLocalTests, persistência e histórico. 0.2: comparação. 0.5: automação Flosum após POC. Não substituir os testes legalmente exigidos para deployments pela execução externa.
