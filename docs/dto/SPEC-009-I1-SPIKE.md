# DTO 0.4.0-I1a — Prova de acesso a armazenamento privado

Status: preparado para validação Salesforce via dry-run, não homologado.  
Base: DTO 0.3.0 e SPEC-009, etapa I1.  
Escopo do pacote: somente a classe de teste DTO_AccessSpikeTest. **Não é funcionalidade de produção e não deve ser implantada isoladamente.** Nenhuma alteração em runner, arquivos reais, Flosum, OWD, Profile, Permission Set, Custom Permission, credencial ou UI.

## Decisão de arquitetura pendente

O lookup Branch__c de DTO_TestExecution__c não transfere automaticamente o sharing da Branch. O registro é Private. Os snapshots foram gravados como arquivos privados, não compartilhados mediante um link à Branch, com manifesto interno contendo identificação de versão e SHA-256. O legado restringe consultas por OwnerId e CreatedById do leitor.

Não usar compartilhamento público, View All/Modify All, Query All Files, nem simplesmente vincular arquivos de resultados diretamente à Branch: usuários Flosum sem DTO poderiam obter dados que não estão autorizados para consultar pelo App. Investigar leitura mediada de armazenamento privado com elevação mínima, condicionada a DTO_Operate, autorização nativa USER_MODE da Branch a cada consulta, validação dos IDs, CRUD/FLS/projeção, manifesto e integridade. A prova abaixo não é a implementação dessa elevação no produto.

A API 67 torna USER_MODE a opção segura por padrão; toda consulta elevada deve ser explícita e limitada. A documentação de Salesforce Files alerta para diferenças de visibilidade no ContentVersion. A leitura explícita em SYSTEM_MODE de uma versão privada de outro proprietário por um usuário comum é hipótese a provar, não garantia.

## Prova S1 — registro e arquivo privados
- Executar exclusivamente em DevSreFeat por PLAN/dry-run padrão existente, sem DEPLOY (pacote dto-040-i1-spike).
- Classe @IsTest sem SeeAllData, sem endpoint, sem callouts, sem DML em objeto gerenciado.
- Usuários sintéticos A/B com perfil Salesforce não elevado e DTO_Test_Operator; C sem DTO. DML de fixtures é transacional e revertida pelo teste. A e B possuem mesmo perfil e sem função atribuída.
- A cria registro e versão privada sintéticos usando o padrão de arquivo da release; B verifica que consegue consultar os próprios registros e arquivo (controle positivo).
- B deve receber 0 registros/arquivos de A em USER_MODE e recuperar exatamente a fixture em SYSTEM_MODE/without sharing (consultas internas, fixadas ao ID daquele teste). Revalidar ausência de acesso nativo após leitura; C não possui DTO_Operate e endpoint legado nega operação.
- O teste não valida autorização positiva por Branch, compartilhamento no App, associação de manifesto, revogação de acesso a uma Branch real, nem comportamento de Files legados de todos os owners. Isso será S2, após escolha de arquitetura. Não criar novas Branches Flosum em teste unitário sem verificar regras/tipo/automação de pacote.

## Condições de passagem
S1: dry-run deve confirmar teste aprovado e nenhuma alteração persistente. Se ocorrer SPIKE_SETUP_* avaliar fixture/licença/perfil; se SPIKE_NATIVE_* avaliar privacidade real do objeto/arquivo antes de prosseguir; se SPIKE_MEDIATED_FILE_UNAVAILABLE ou exceção de acesso, bloquear arquitetura mediada e investigar alternativa de compartilhamento nativo com revogação. Não conceder Query All Files ou privilégio global para forçar aprovação.

S2 (incremento posterior): serviço autorizado para Branch e arquivo, sem método público que aceite ContentVersion ID; revalidação a cada leitura, regra Admin/RM, target remoto separado de acesso histórico, manifesto fixado na execução e hash/cursor/contagem verificados. Provar em sandbox A/B mesma Branch, C/D sem Branch (inclusive Admin), revogação, manipulação de IDs e nenhuma alteração de acesso fora do App. Reutilizar snapshots existentes sem migrá-los ou alterar compartilhamento. Preservar PS local de credenciais e reconciliar delta aditivo de DTO_Test_Admin/Operator antes de qualquer mutação.

## Operação e evidência
Catálogo confiável: config/salesforce-devops/catalog.json. Reutilizar SDOA PLAN existente com pacote fechado, somente após revisão do Git/CI. GitHub Environment da sandbox já cadastrado; não recriar ECA/JWT. Não verificar nem imprimir segredo. Repositório público: guardar só status sanitizado e resultados de testes; nunca publicar IDs de registros, donos, arquivos, payloads ou dados reais. Não criar workflow novo nem rerun automático.

Referências: https://developer.salesforce.com/docs/platform/apex-dev/references/apex-dev/apex-classes-keywords-sharing.html ; https://developer.salesforce.com/docs/platform/apex-ref/references/apex-ref/apex-class-system-accesslevel.html ; https://developer.salesforce.com/docs/platform/object-reference/references/standard-objects/object-contentversion.html .

## Diagnóstico da primeira execução

PLAN Issue #369, Action 50101103401, commit 33d1a49961541484e1c4c0fe9b44c46020b83d78: autenticação sandbox/candidato aprovados, zero erros de componente, uma falha Apex no método agregado, nenhum teste com sucesso confirmado, zero warnings de cobertura, nenhum deploy real. O artefato sanitizado não fornece a mensagem da exceção; não é possível atribuir a falha à leitura de Files ou ao setup. Não repetir o mesmo commit.

O próximo candidato divide o teste agregado em etapas independentes para aproveitar o identificador seguro do método no relatório, sem ampliar privilégios:
1. stage01 — usuário comum sem DTO;
2. stage02 — atribuição do Operator e Custom Permission;
3. stage03 — leitura da própria execução;
4. stage04 — criação e leitura do próprio File;
5. stage05 — negativa de acesso nativo à execução de outro usuário;
6. stage06 — negativa de acesso nativo ao File de outro usuário;
7. stage07 — leitura mediada da execução sem alteração de acesso nativo;
8. stage08 — leitura mediada do File privado sem alteração de acesso nativo;
9. stage09 — negativa do endpoint legado sem DTO.

O fallback de perfil considera exclusivamente licença Salesforce e ausência de View All Data/Modify All Data. Os testes de privacidade continuam obrigatórios; não presumir ausência de permissões específicas de objetos/arquivos. A prova S1 exige todos os estágios aprovados.

## Segunda validação — isolamento do diagnóstico

PLAN Issue #371, Action 50102169445, commit b3fd24d50aba9801c0a01c61702e3a036321553c: 7/9 testes concluídos com sucesso; somente stage07 e stage08 falharam, zero erros de componentes e zero warnings de cobertura, nenhum deploy. Os controles de perfil/permission set, próprio registro/arquivo, negação de acesso de outro usuário e endpoint sem DTO passaram. A falha nos métodos mediados não demonstra ainda que Salesforce Files são ilegíveis: o SOQL estava diretamente no bloco System.runAs da classe de teste. A documentação oficial explica que runAs aplica sharing mesmo se a classe de teste usa without sharing; métodos chamados dentro do bloco obedecem à declaração da classe definidora (https://developer.salesforce.com/docs/platform/apex-dev/references/apex-dev/apex-testing-tools-runas.html). Corrigir isolando consultas SYSTEM_MODE em helper privado without sharing, contido na classe @IsTest externa with sharing, sem interface pública. Manter as nove verificações e as negativas USER_MODE após a leitura. Validar novo commit, não repetir os anteriores.

## Terceira validação — decisão do gate S1

PLAN Issue #373, Action 50102886979, commit 4a7285c84d9bb0dad973f7475b652d499b84e23e: 8/9 aprovados; somente stage08MediatedCrossUserPrivateFileReadable falhou. Zero erros de componentes, zero warnings de cobertura e nenhum deploy real. Relatório sanitizado: https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50102886979 .

| Prova | Resultado |
|---|---|
| stage01 usuário comum sem DTO | PASS |
| stage02 DTO_Operate com Operator | PASS |
| stage03 leitura do próprio registro | PASS |
| stage04 criação/leitura do próprio File | PASS |
| stage05 acesso nativo a execução alheia negado | PASS |
| stage06 acesso nativo a File alheio negado | PASS |
| stage07 leitura mediada de execução alheia e continuidade de negativa nativa | PASS |
| stage08 leitura mediada de File alheio com negativa nativa | FAIL |
| stage09 endpoint legado nega usuário sem DTO | PASS |

**Gate S1 parcialmente demonstrado e bloqueado para release.** A hipótese de leitura mediada de DTO_TestExecution__c privado está sustentada por prova Apex com dois operadores comuns. A mesma hipótese para os Files privados NÃO foi demonstrada. Como o relatório sanitizado identifica o método mas omite o erro/assert específico, não afirmar qual assert ou exceção dentro de stage08 ocorreu. Não interpretar falha como prova de impossibilidade universal da plataforma. A autorização real por Branch, revogação e acesso a Files legados ainda exigem S2; não implementar remoção simples de OwnerId ou CreatedById.

### Opções para a estratégia de snapshots
- A (recomendação a avaliar): armazenamento privado de páginas de resultados em objeto interno DTO, com acesso apenas via serviço mediado já demonstrado para um registro privado; chunks limitados, manifesto versionado em paralelo à estrutura legada, SHA-256 do payload original, validação de cursor/hash/contagem, nenhuma leitura CRUD direta concedida a RMs/Admins DTO. Necessita novo objeto/campos, PoC de capacidade/heap, limites de data storage e migração/reconciliação; não alterar arquivos existentes nem afirmar equivalência até testes. Legado: leitura antiga pelo owner, migração validada pelo proprietário ou identidade administrativa já autorizada, sem conceder Query All Files. Preservar histórico e bloqueio de exportação incompleta durante transição. Nenhum expurgo. Avaliar fases e cobertura 3.400 métodos antes de aceitar em release.
- B: manter Salesforce Files e criar principal técnico de leitura estritamente limitado aos arquivos DTO, com compartilhamento específico por arquivo, fronteira administrativa e serviço de consulta que aplica autorização Branch. Necessita arquitetura de autenticação/credencial adicional, políticas de compartilhamento e migração de Files já privados; não aprovar automaticamente. O principal não poderá consultar todos os Files da org.
- C: compartilhamento nativo seletivo dos arquivos e execução aos usuários DTO autorizados por Branch. Só aceitável se existir mecanismo comprovado de sincronização/revogação imediata com sharing Flosum; acesso direto a arquivo não pode persistir após revogação de Branch ou DTO_Operate. Não vincular File diretamente à Branch, pois usuários sem DTO com acesso Flosum poderiam obter o conteúdo. Rejeitar qualquer alternativa que dependa de compartilhamento amplo ou revogação eventual sem controle.

Não adotar A/B/C automaticamente: altera o desenho de persistência/identidade ou sharing. Após decisão, construir uma prova isolada S1b/S2 e revisar a SPEC-009 antes de habilitar os endpoints de histórico compartilhado. Nenhuma alteração no motor, permissões ou armazenamento operacional foi feita nos três PLANs; apenas teste/documentação/catalogação no Git.
