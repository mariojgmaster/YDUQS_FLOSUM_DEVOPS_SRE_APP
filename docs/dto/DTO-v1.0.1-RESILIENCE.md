# DTO v1.0.1 — estabilidade e homologação

## Contrato
A fonte de verdade continua sendo o job Apex remoto identificado. Um status remoto
Completed com métodos não contabilizados não comprova aprovação: o DTO confirma
até três amostras terminais com intervalo mínimo de um minuto e, se a divergência
persistir, conserva CompletedUnverified. Resultados efetivamente retornados podem
ser arquivados, mas o snapshot completo desses resultados não implica que todos os
métodos previstos tenham executado. Nenhuma aprovação ou cobertura é inventada.
A comparação e as métricas mantêm os contratos anteriores.

## Recuperação
- MonitorJobId__c identifica o Queueable local; MonitorData__c contém apenas
  contadores, estados, categorias de erro, datas, e dados de controle. Ambos são
  internos, sem novas permissões de campo para operadores. A Branch mostra a
  informação operacional sanitizada para o solicitante autorizado.
- GET de monitoramento é repetido com backoff de 1, 2, 4 e 8 minutos conforme
  falhas consecutivas. Uma leitura válida reinicia o backoff. O limite existente
  de polls continua aplicável; ao esgotar, a retomada é manual.
- Finalizer recupera falhas do worker conhecido, inclusive após rollback. Uma
  submissão sem ID remoto confirmado fica UnknownSubmission e conserva a chave
  ativa; nunca reenviar automaticamente o POST. Lease rastreada impede que uma
  instância antiga sobrescreva uma mais recente.
- Watchdog, um agendamento por solicitante, a cada dez minutos, examina apenas
  execuções próprias em Branches autorizadas. Recupera cadeias interrompidas e
  coleta pendente/pausada com até três tentativas automáticas sem progresso.
  A fila da plataforma pode introduzir atrasos. O watchdog deixa de executar
  quando não há trabalho elegível; histórico terminal é considerado nas 24 horas
  anteriores. Se o agendamento falhar por permissão/limite, permanecem Finalizer,
  recuperação em tela e retomada manual. Não conceder permissões amplas para
  contornar restrições. Jobs antigos sem ID local usam margem de segurança de
  dez minutos; solicitações de envio desconhecido nunca são reenviadas.
- Métodos e cobertura preservam manifesto, cursor, arquivos e lease. Retry
  recomeça da última página persistida; divergência definitiva ou manifesto
  inválido não é tratado como completo. Não apagar snapshots antigos.

## Abort
O botão só aparece em execução própria cujo job remoto conhecido ainda é ativo
ou pausado. Exige confirmação. O worker verifica credencial, identidade, tipo
autorizado e Branch; consulta itens de fila vinculados ao ParentJobId e solicita
PATCH de Status Aborted apenas nos itens ativos desse job. Operação limitada por
páginas/tentativas; rejeição ou corrida com execução em progresso é possível.
Não utiliza executeAnonymous e não exige permissão nova para executar Apex
arbitrário. O estado local permanece em monitoramento até a confirmação remota;
se o target concluir naturalmente, preserva-se o resultado efetivo. Abort não é
interrupção atômica nem garantia de cancelamento de métodos já em execução.

## Atualização e rollback
- Sandbox: manifest/sf-dto-101-resilience.xml; instalação nova:
  manifest/dto-v1.0.1.xml. A atualização inclui dois campos internos, classes,
  testes e dtoConnectionPanel. Não inclui Permission Sets, Profiles, páginas
  Lightning, Named Credentials, targets ou metadados Flosum.
- Antes de atualizar, deixe terminar ou reconcilie execuções em andamento. O
  pacote não altera retroativamente registros CompletedUnverified ou snapshots.
- Rollback: parar novos disparos; confirmar jobs remotos existentes. Abortar
  somente agendamentos DTO_Watchdog_ do projeto pelo Setup quando optar por
  remover a funcionalidade; reimplantar a revisão anterior e preservar os dois
  campos e todos os snapshots. Não executar destructive changes.

## Gates
1. Executar Jest dos bundles DTO e testes Apex do manifesto delta.
2. Em ambiente DevSreFeat autorizado, dry-run; após sucesso aplicar o mesmo SHA
   e manifesto, com autorização vigente. Conferir metadata pós-deploy.
3. Homologar uma classe pequena (regressão), depois RunLocalTests com mais de
   3.000 métodos. Verificar progressão, duração remota, archive e coverage.
4. Simular intermitência com mocks HTTP, 3 respostas terminais divergentes,
   convergência posterior, falha de monitor e retomada. Confirmar que nenhum
   POST é repetido e que o status não é promovido indevidamente.
5. Interromper em sandbox controlada um worker local após páginas confirmadas;
   verificar continuidade em uma única nova lease, sem duplicar o snapshot.
6. Em sandbox autorizada, executar RunLocalTests e confirmar Abort. Validar
   rejeição parcial/timeout e encerramento natural; só mostrar Aborted quando o
   target confirmar. Não usar org de produção para teste de cancelamento.
7. Confirmar que outro usuário com acesso à mesma Branch pode ler histórico
   autorizado, mas não abortar/retomar uma execução alheia; repetir com usuário
   sem acesso DTO e após revogação do acesso à Branch.

O limite de volume por manifesto permanece 200 páginas de 50 métodos (10.000
nominais), com limite adicional de tamanho por página e limites da plataforma.
O teste sintético de 66 páginas não substitui uma homologação real de alto
volume, incluindo espelhamento de histórico compartilhado e coverage.
