# SPEC-004 — Persistência
DTO_TestTarget__c: configuração (lookup Organization__c, NamedCredential__c, Enabled__c). Nesta alpha apenas este objeto.
Futuros DTO_TestExecution__c (Branch, Target, MetadataLog, RequestedBy, fase, Job ID remoto, estado, tempos, totais, identidade do target, fingerprint, baseline) e DTO_TestFailure__c (classe, namespace, método, erro truncado, runtime, chave única).
Snapshot integral de métodos em Salesforce Files, por páginas/chunks limitados; considerar JSON compacto sem compressão até homologar API de ZIP e heap. Verificar total, deduplicar por ID remoto, proteger arquivos via sharing. Não materializar milhões de registros de sucesso. Retenção configurável com exclusão em lotes, inicialmente sem expurgo automático até aprovar política. Acesso mínimo, mensagens sanitizadas, sem tokens ou dados sensíveis desnecessários.

## Incremento alpha.2
DTO_TestExecution__c implementado com referência a Branch e Target, identidade e NC em snapshot, classe solicitada, chave ativa única, estado, IDs remotos, contagens agregadas, mensagem operacional e fim local. CreatedBy identifica solicitante; histórico privado por padrão. Resultados por método, Files, Metadata Log, baseline, fases e retenção não entregues neste incremento.

## Alpha.3.1
Campos TestLevel__c, ExecutionPhase__c e CollectCoverage__c registram escopo, fase declarada e solicitação de cobertura. Execuções antigas sem nível continuam RunSpecifiedTests. Duração apresentada como diferença entre CreatedDate e CompletedAt ou instante atual; não representa duração remota exata. Snapshot detalhado ainda não implementado.

## Alpha.3.2b
Implementar arquivo sob demanda em Files privados por página, vinculado logicamente ao registro pelo manifesto interno SnapshotManifest__c. ID da versão, SHA-256, cursor e contagens verificados. Não criar um registro customizado por método. Apenas owner e Branch autorizados no DTO; Files respeita acesso nativo. Complete exige todas as páginas e contagem conciliada. Limites: 200 páginas/10.000 métodos, 2 MB por página; pausas retomáveis sem POST. Sem expurgo automático. Cobertura, associação física a Related Files e coleta automática são etapas posteriores.

## Alpha.3.2c
Cobertura agregada atual consultada separadamente do snapshot do job, sem persistir nem atribuir dados de ApexCodeCoverageAggregate à execução histórica. Páginas de 50 registros, timestamp da consulta, percentual por componente, N/A para denominador zero e ausência de registro não equivale a zero. Captura de cobertura para comparação pre/post fica para incremento futuro.

## Alpha.3.3a
Arquivamento automático dos métodos após confirmação terminal, reutilizando DTO_ResultArchive e seu manifesto. Elegibilidade: Branch, Job ID, contagem positiva e estado terminal. Isolar falhas de kickoff com savepoint após gravação do resultado; respeitar capacidade e profundidade da fila. Manter retomada manual e não repetir POST. Sem retroprocessamento, expurgo ou snapshots de cobertura ainda.

## Alpha.3.3b/c
Manifesto interno CoverageManifest__c separado dos métodos; páginas privadas verificadas, janela temporal de captura agregada não atômica, captura automática best effort após métodos se solicitada, manual para antigas. RetentionDays__c define revisão por execução, 0 indefinido ou 90/180/365/730 dias, sem exclusão. Inventário por versões referenciadas e ContentSize acessível; não é quota da org. Permissões e credenciais preservadas.
