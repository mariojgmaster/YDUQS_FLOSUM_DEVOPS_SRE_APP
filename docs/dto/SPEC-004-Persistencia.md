# SPEC-004 — Persistência
DTO_TestTarget__c: configuração (lookup Organization__c, NamedCredential__c, Enabled__c). Nesta alpha apenas este objeto.
Futuros DTO_TestExecution__c (Branch, Target, MetadataLog, RequestedBy, fase, Job ID remoto, estado, tempos, totais, identidade do target, fingerprint, baseline) e DTO_TestFailure__c (classe, namespace, método, erro truncado, runtime, chave única).
Snapshot integral de métodos em Salesforce Files, por páginas/chunks limitados; considerar JSON compacto sem compressão até homologar API de ZIP e heap. Verificar total, deduplicar por ID remoto, proteger arquivos via sharing. Não materializar milhões de registros de sucesso. Retenção configurável com exclusão em lotes, inicialmente sem expurgo automático até aprovar política. Acesso mínimo, mensagens sanitizadas, sem tokens ou dados sensíveis desnecessários.

## Incremento alpha.2
DTO_TestExecution__c implementado com referência a Branch e Target, identidade e NC em snapshot, classe solicitada, chave ativa única, estado, IDs remotos, contagens agregadas, mensagem operacional e fim local. CreatedBy identifica solicitante; histórico privado por padrão. Resultados por método, Files, Metadata Log, baseline, fases e retenção não entregues neste incremento.

## Alpha.3.1
Campos TestLevel__c, ExecutionPhase__c e CollectCoverage__c registram escopo, fase declarada e solicitação de cobertura. Execuções antigas sem nível continuam RunSpecifiedTests. Duração apresentada como diferença entre CreatedDate e CompletedAt ou instante atual; não representa duração remota exata. Snapshot detalhado ainda não implementado.
