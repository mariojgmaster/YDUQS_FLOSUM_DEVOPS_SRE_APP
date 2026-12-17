public with sharing class DTO_TestRunner implements Queueable, Database.AllowsCallouts {
    private static final String API = '/services/data/v67.0';
    private static final Integer MAX_POLLS = 30;
    private Id executionId;
    private class RunnerException extends Exception {}
    public DTO_TestRunner(Id executionId) { this.executionId = executionId; }

    public void execute(QueueableContext context) {
        Id actor = UserInfo.getUserId();
        List<DTO_TestExecution__c> rows = [
            SELECT Id, Branch__c, Target__c, ClassName__c, TestLevel__c, CollectCoverage__c, State__c, OrgIdSnapshot__c,
                CredentialSnapshot__c, ActiveKey__c, RemoteJobId__c, RunResultId__c,
                MethodsEnqueued__c, MethodsCompleted__c, MethodsFailed__c,
                PollCount__c, Message__c, CompletedAt__c
            FROM DTO_TestExecution__c WHERE Id = :executionId AND OwnerId = :actor WITH SYSTEM_MODE LIMIT 1
        ];
        if (rows.isEmpty()) return;
        DTO_TestExecution__c run = rows[0];
        if (!isActive(run.State__c)) return;
        Boolean again = false;
        try {
            if (!FeatureManagement.checkPermission('DTO_Operate')) throw new RunnerException('Operador sem permissão.');
            List<DTO_TestTarget__c> targets = [
                SELECT NamedCredential__c, Organization__r.Flosum__Organisation_ID__c
                FROM DTO_TestTarget__c WHERE Id = :run.Target__c AND Enabled__c = true
                WITH USER_MODE LIMIT 1
            ];
            if (targets.isEmpty() || targets[0].Organization__r == null ||
                targets[0].NamedCredential__c != run.CredentialSnapshot__c ||
                canonicalOrg(targets[0].Organization__r.Flosum__Organisation_ID__c) != run.OrgIdSnapshot__c) {
                throw new RunnerException('Configuração do target alterada ou desativada.');
            }
            again = advance(run);
        } catch (Exception e) {
            if (run.State__c == 'Requested') finish(run, 'OperationalError', 'Pré-verificação não aprovada. Nenhum POST enviado.');
            else again = monitorError(run);
        }
        update as system run;
        // Terminal test state has already been persisted. Archive failure cannot change it.
        if (!again && autoArchiveEligible(run.State__c,run.RemoteJobId__c,run.MethodsCompleted__c,run.Branch__c)) {
            tryEnqueueArchive(run.Id);
        }
        if (again && !Test.isRunningTest()) {
            try {
                System.enqueueJob(new DTO_TestRunner(run.Id), pollDelay(run));
            } catch (Exception e) {
                run.State__c = 'MonitoringPaused';
                run.Message__c = 'Monitoramento não enfileirado. Retome a consulta do job existente.';
                update as system run;
            }
        }
    }

    @TestVisible private static Boolean autoArchiveEligible(String state,String remoteJob,Decimal methods,Id branchId) {
        Set<String> terminalStates=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
        return terminalStates.contains(state) && branchId!=null && validJob(remoteJob) && methods!=null && methods>0;
    }
    @TestVisible private static Boolean tryEnqueueArchive(Id runId) {
        if (Limits.getQueueableJobs()>=Limits.getLimitQueueableJobs()) return false;
        if (System.isQueueable() && AsyncInfo.hasMaxStackDepth() &&
            AsyncInfo.getCurrentQueueableStackDepth()>=AsyncInfo.getMaximumQueueableStackDepth()) return false;
        Savepoint sp=Database.setSavepoint();
        try {
            Map<String,Object> result=DTO_ResultArchive.begin(runId,true);
            return result.get('state')=='Collecting'||result.get('state')=='Complete';
        } catch(Exception e) {
            // Roll back only archive setup, never the preceding terminal execution update.
            Database.rollback(sp);
            return false;
        }
    }
    public static Boolean isActive(String state) {
        return state == 'Requested' || state == 'Queued' || state == 'Running';
    }
    public static String canonicalOrg(String raw) {
        if (String.isBlank(raw) || !Pattern.compile('00D[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(raw).matches()) {
            throw new RunnerException('Org ID inválido.');
        }
        return String.valueOf(Id.valueOf(raw));
    }
    public static Boolean validCredential(String value) {
        return !String.isBlank(value) && Pattern.compile('DTO_[A-Za-z0-9_]{1,75}').matcher(value).matches();
    }
    public static Boolean validClass(String value) {
        return !String.isBlank(value) && value.length() <= 255 &&
            Pattern.compile('[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)?').matcher(value).matches();
    }
    private static Boolean validJob(String value) {
        return !String.isBlank(value) && Pattern.compile('707[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(value).matches();
    }
    @TestVisible private static Boolean advance(DTO_TestExecution__c run) {
        Boolean submitting = run.State__c == 'Requested';
        Boolean postAttempted = false;
        try {
            if (!validCredential(run.CredentialSnapshot__c)) throw new RunnerException('Named Credential inválida.');
            String kind = DTO_ConnectionController.verifiedOrgKind(run.CredentialSnapshot__c, canonicalOrg(run.OrgIdSnapshot__c));
            if (kind != 'sandbox' && kind != 'Developer Edition') {
                throw new RunnerException('Tipo de destino não autorizado.');
            }
            if (submitting) {
                Map<String,Object> payload = testPayload(run);
                HttpRequest req = request(run, '/tooling/runTestsAsynchronous/', 'POST');
                req.setHeader('Content-Type', 'application/json');
                req.setBody(JSON.serialize(payload));
                postAttempted = true;
                HttpResponse response = new Http().send(req);
                Integer code = response.getStatusCode();
                if (code == 400 || code == 401 || code == 403 || code == 404) {
                    finish(run, 'OperationalError', 'POST rejeitado (HTTP '+code+').');
                    return false;
                }
                if (code < 200 || code >= 300) throw new RunnerException('POST sem confirmação.');
                String job = (String)JSON.deserializeUntyped(response.getBody());
                if (!validJob(job)) throw new RunnerException('Identificador remoto não confirmado.');
                run.RemoteJobId__c = String.valueOf(Id.valueOf(job));
                run.State__c = 'Queued';
                run.Message__c = 'Job remoto aceito. Aguardando resultado.';
                run.PollCount__c = 0;
                return true;
            }
            if (!validJob(run.RemoteJobId__c)) throw new RunnerException('Job remoto inválido.');
            List<Object> summaries = records(get(run, '/tooling/query',
                'SELECT Id, Status, MethodsEnqueued, MethodsCompleted, MethodsFailed FROM ApexTestRunResult WHERE AsyncApexJobId = \''
                + run.RemoteJobId__c + '\' LIMIT 2'));
            if (summaries.isEmpty()) return monitorWait(run, 'Queued', 'Aguardando resumo remoto.');
            if (summaries.size() != 1) throw new RunnerException('Resumo remoto ambíguo.');
            Map<String,Object> summary = (Map<String,Object>)summaries[0];
            run.RunResultId__c = (String)summary.get('Id');
            run.MethodsEnqueued__c = count(summary.get('MethodsEnqueued'));
            run.MethodsCompleted__c = count(summary.get('MethodsCompleted'));
            run.MethodsFailed__c = count(summary.get('MethodsFailed'));
            String remoteStatus = (String)summary.get('Status');
            if (remoteStatus == 'Completed') {
                if (run.MethodsFailed__c != null && run.MethodsFailed__c > 0) {
                    finish(run, 'Failed', 'Execução remota concluída com falhas.');
                } else if (run.MethodsEnqueued__c != null && run.MethodsEnqueued__c > 0 &&
                    run.MethodsCompleted__c == run.MethodsEnqueued__c && run.MethodsFailed__c == 0) {
                    finish(run, 'Passed', 'Execução remota concluída sem falhas.');
                } else {
                    finish(run, 'CompletedUnverified', 'Execução encerrada; contagens não comprovam aprovação.');
                }
                return false;
            }
            if (remoteStatus == 'Failed' || remoteStatus == 'Aborted') {
                finish(run, remoteStatus, 'Job remoto encerrado: '+remoteStatus+'.');
                return false;
            }
            if (remoteStatus == 'Processing') return monitorWait(run, 'Running', 'Testes em processamento.');
            if (remoteStatus == 'Queued' || remoteStatus == 'Preparing' || remoteStatus == 'Holding') {
                return monitorWait(run, 'Queued', 'Testes na fila remota.');
            }
            throw new RunnerException('Estado remoto desconhecido.');
        } catch (Exception e) {
            if (submitting) {
                if (postAttempted) {
                    run.State__c = 'UnknownSubmission';
                    run.Message__c = 'POST sem confirmação. Não repetir: reconciliar no target.';
                } else {
                    String reason = e instanceof DTO_ConnectionController.ConnectionException ? e.getMessage() : 'Pré-verificação falhou.';
                    finish(run, 'OperationalError', reason + ' Nenhum POST enviado.');
                }
                return false;
            }
            return monitorError(run);
        }
    }
    @TestVisible private static Map<String,Object> testPayload(DTO_TestExecution__c run) {
        String level = String.isBlank(run.TestLevel__c) ? 'RunSpecifiedTests' : run.TestLevel__c;
        Map<String,Object> payload = new Map<String,Object>{
            'testLevel'=>level, 'testCategory'=>new List<String>{'Apex'},
            'skipCodeCoverage'=>run.CollectCoverage__c == true ? 'false' : 'true'
        };
        if (level == 'RunSpecifiedTests') {
            if (!validClass(run.ClassName__c)) throw new RunnerException('Classe de teste inválida.');
            payload.put('classNames',run.ClassName__c);
        } else if (level != 'RunLocalTests' || !String.isBlank(run.ClassName__c)) {
            throw new RunnerException('Escopo de teste inválido.');
        }
        return payload;
    }
    @TestVisible private static Integer pollDelay(DTO_TestExecution__c run) {
        if (run.TestLevel__c != 'RunLocalTests' || run.PollCount__c == null || run.PollCount__c < 15) return 1;
        return run.PollCount__c < 40 ? 2 : 5;
    }
    private static Decimal count(Object value) {
        if (value == null) return null;
        Decimal n = Decimal.valueOf(String.valueOf(value));
        if (n < 0 || n > 999999999 || n != n.setScale(0)) throw new RunnerException('Contagem inválida.');
        return n;
    }
    private static void finish(DTO_TestExecution__c run, String state, String message) {
        run.State__c = state;
        run.Message__c = message;
        run.ActiveKey__c = null;
        run.CompletedAt__c = System.now();
    }
    private static Boolean monitorError(DTO_TestExecution__c run) {
        return monitorWait(run, run.State__c, 'Consulta remota indisponível. Nova tentativa de leitura.');
    }
    private static Boolean monitorWait(DTO_TestExecution__c run, String state, String message) {
        run.PollCount__c = (run.PollCount__c == null ? 0 : run.PollCount__c) + 1;
        if (run.PollCount__c >= (run.TestLevel__c == 'RunLocalTests' ? 90 : MAX_POLLS)) {
            run.State__c = 'MonitoringPaused';
            run.Message__c = 'Monitoramento pausado. Job remoto pode estar ativo; retome a leitura.';
            return false;
        }
        run.State__c = state;
        run.Message__c = message;
        return true;
    }
    private static HttpRequest request(DTO_TestExecution__c run, String path, String method) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:'+run.CredentialSnapshot__c+API+path);
        req.setMethod(method);
        req.setTimeout(20000);
        return req;
    }
    private static Map<String,Object> get(DTO_TestExecution__c run, String path, String soql) {
        HttpResponse response = new Http().send(request(run, path+'?q='+EncodingUtil.urlEncode(soql,'UTF-8'),'GET'));
        if (response.getStatusCode() != 200) throw new RunnerException('GET indisponível.');
        return (Map<String,Object>)JSON.deserializeUntyped(response.getBody());
    }
    private static List<Object> records(Map<String,Object> response) {
        List<Object> rows = (List<Object>)response.get('records');
        if (rows == null) throw new RunnerException('Resposta inválida.');
        return rows;
    }
}
