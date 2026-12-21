public with sharing class DTO_TestRunner implements Queueable, Database.AllowsCallouts {
    private static final String API = '/services/data/v67.0';
    private static final Integer MAX_POLLS = 30;
    private static final Integer REQUIRED_TERMINAL_SAMPLES = 2;
    private static final Integer ABORT_PAGE = 4;
    private static final Integer ABORT_PASSES = 3;
    private Id executionId;
    private class RunnerException extends Exception {}
    public DTO_TestRunner(Id executionId) { this.executionId = executionId; }

    public void execute(QueueableContext context) {
        Id actor = UserInfo.getUserId();
        List<DTO_TestExecution__c> rows = [
            SELECT Id, Branch__c, Target__c, ClassName__c, TestLevel__c, CollectCoverage__c, State__c, OrgIdSnapshot__c,
                CredentialSnapshot__c, ActiveKey__c, RemoteJobId__c, RunResultId__c,
                MethodsEnqueued__c, MethodsCompleted__c, MethodsFailed__c,
                PollCount__c, Message__c, CompletedAt__c, MonitorJobId__c, MonitorData__c
            FROM DTO_TestExecution__c WHERE Id = :executionId AND OwnerId = :actor WITH SYSTEM_MODE LIMIT 1
        ];
        if (rows.isEmpty()) return;
        DTO_TestExecution__c run = rows[0];
        if (!isActive(run.State__c)||!DTO_Recovery.ownsJob(run.MonitorJobId__c,context.getJobId())) return;
        if(!Test.isRunningTest())System.attachFinalizer(new DTO_Recovery.MonitorFinalizer(run.Id));
        Boolean again = false;
        try {
            if (!FeatureManagement.checkPermission('DTO_Operate')) throw new RunnerException('Operador sem permissão.');
            DTO_AccessPolicy.requireBranch(run.Branch__c);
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
            else again = monitorError(run,e);
        }
        // Re-check the tracked worker and merge any Abort requested while the callout was in flight.
        List<DTO_TestExecution__c> locked=[
            SELECT Id,State__c,MonitorJobId__c,MonitorData__c FROM DTO_TestExecution__c
            WHERE Id=:executionId AND OwnerId=:actor WITH SYSTEM_MODE FOR UPDATE
        ];
        if(locked.isEmpty()||!isActive(locked[0].State__c)||
            !DTO_Recovery.ownsJob(locked[0].MonitorJobId__c,context.getJobId()))return;
        Map<String,Object> data=DTO_Recovery.control(run),latest=DTO_Recovery.control(locked[0]);
        if(latest.get('abortRequested')==true){
            data.put('abortRequested',true);
            data.put('abortRequestedAt',latest.get('abortRequestedAt'));
        }
        DTO_Recovery.saveControl(run,data);
        run.MonitorJobId__c=again?String.valueOf(context.getJobId()):null;
        update as system run;
        if (!again && autoArchiveEligible(run.State__c,run.RemoteJobId__c,run.MethodsCompleted__c,run.Branch__c)) {
            tryEnqueueArchive(run.Id);
        }
        if (again && !Test.isRunningTest()) {
            try {DTO_Recovery.enqueue(run,pollDelay(run));}
            catch (Exception e) {
                // Keep the current lease so its finalizer can recover a known remote job.
                run.Message__c = 'Monitoramento não enfileirado; aguardando recuperação.';
                update as system run;
            }
        }
    }

    @TestVisible private static Boolean autoArchiveEligible(String state,String remoteJob,Decimal methods,Id branchId) {
        Set<String> terminalStates=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
        return terminalStates.contains(state) && branchId!=null && validRemoteJob(remoteJob) && (state!='Passed'||(methods!=null&&methods>0));
    }
    public static Boolean autoArchiveEligibleForRecovery(String state,String job,Decimal methods){
        return validRemoteJob(job)&&(state!='Passed'||(methods!=null&&methods>0));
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
    public static Boolean validRemoteJob(String value) {
        return !String.isBlank(value) && Pattern.compile('707[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(value).matches();
    }
    // A direct successful POST response is authoritative, unlike a later
    // timestamp-based candidate. Never extract an ID from arbitrary error text.
    @TestVisible private static String responseJob(String body){
        if(String.isBlank(body))return null;
        String trimmed=body.trim();
        if(validRemoteJob(trimmed))return trimmed;
        try{
            Object raw=JSON.deserializeUntyped(trimmed);
            if(raw instanceof String)return validRemoteJob((String)raw)?(String)raw:null;
            if(raw instanceof Map<String,Object>){
                Map<String,Object> value=(Map<String,Object>)raw;
                if(value.get('success')==false||value.containsKey('errors'))return null;
                String job;
                for(String key:new List<String>{'id','jobId','asyncApexJobId'}){
                    if(!value.containsKey(key))continue;
                    Object item=value.get(key);
                    if(!(item instanceof String)||!validRemoteJob((String)item))return null;
                    if(job!=null&&Id.valueOf(job)!=Id.valueOf((String)item))return null;
                    job=(String)item;
                }
                return job;
            }
        }catch(Exception ignored){}
        return null;
    }
    @TestVisible private static Boolean advance(DTO_TestExecution__c run) {
        Boolean submitting = run.State__c == 'Requested';
        Boolean postAttempted = false;
        Integer postCode;
        try {
            if (!validCredential(run.CredentialSnapshot__c)) throw new RunnerException('Named Credential inválida.');
            String kind = DTO_ConnectionController.verifiedOrgKind(run.CredentialSnapshot__c, canonicalOrg(run.OrgIdSnapshot__c));
            if (!DTO_ConnectionController.executionKindEligible(kind)) {
                throw new RunnerException('Tipo de destino não autorizado.');
            }
            if (submitting) {
                Map<String,Object> payload = testPayload(run);
                String principal=DTO_SubmissionRecovery.tryPrincipal(run.CredentialSnapshot__c,run.OrgIdSnapshot__c);
                Map<String,Object> control=DTO_Recovery.control(run);
                control.put('submissionStartedAt',System.now());
                if(principal!=null)control.put('submissionPrincipal',principal);
                DTO_Recovery.saveControl(run,control);
                HttpRequest req = request(run, '/tooling/runTestsAsynchronous/', 'POST');
                req.setTimeout(kind=='sandbox'?90000:85000);
                req.setHeader('Content-Type', 'application/json');
                req.setBody(JSON.serialize(payload));
                postAttempted = true;
                HttpResponse response = new Http().send(req);
                Integer code = response.getStatusCode();
                postCode=code;
                control.put('submissionHttpStatus',code);DTO_Recovery.saveControl(run,control);
                if (code == 400 || code == 401 || code == 403 || code == 404) {
                    finish(run, 'OperationalError', 'POST rejeitado (HTTP '+code+').');
                    return false;
                }
                if (code < 200 || code >= 300) throw new RunnerException('POST sem confirmação.');
                String job = responseJob(response.getBody());
                if (!validRemoteJob(job)) throw new RunnerException('Identificador remoto não confirmado.');
                control.put('submissionDiagnostic','RESPONSE_CONFIRMED');DTO_Recovery.saveControl(run,control);
                run.RemoteJobId__c = String.valueOf(Id.valueOf(job));
                run.State__c = 'Queued';
                run.Message__c = 'Job remoto aceito. Aguardando resultado.';
                run.PollCount__c = 0;
                return true;
            }
            if (!validRemoteJob(run.RemoteJobId__c)) throw new RunnerException('Job remoto inválido.');
            List<Object> summaries = records(get(run, '/tooling/query',
                'SELECT Id, Status, MethodsEnqueued, MethodsCompleted, MethodsFailed, ClassesEnqueued, ClassesCompleted FROM ApexTestRunResult WHERE AsyncApexJobId = \''
                + run.RemoteJobId__c + '\' LIMIT 2'));
            if (summaries.isEmpty()) return monitorWait(run, 'Queued', 'Aguardando resumo remoto.');
            if (summaries.size() != 1) throw new RunnerException('Resumo remoto ambíguo.');
            Map<String,Object> summary = (Map<String,Object>)summaries[0];
            String resultId=(String)summary.get('Id');
            if(!validResult(resultId)||(!String.isBlank(run.RunResultId__c)&&
                Id.valueOf(run.RunResultId__c)!=Id.valueOf(resultId)))throw new RunnerException('Identidade do resultado divergente.');
            run.RunResultId__c=resultId;
            Map<String,Object> data=DTO_Recovery.control(run);
            data.put('consecutiveErrors',0);
            data.put('lastRemoteState',summary.get('Status'));
            data.put('lastReadAt',System.now());
            Decimal enqueued=count(summary.get('MethodsEnqueued')),completed=count(summary.get('MethodsCompleted')),
                failed=count(summary.get('MethodsFailed')),classesEnqueued=count(summary.get('ClassesEnqueued')),
                classesCompleted=count(summary.get('ClassesCompleted'));
            String remoteStatus = (String)summary.get('Status');
            if(!(new Set<String>{'Completed','Failed','Aborted','Processing','Queued','Preparing','Holding'}).contains(remoteStatus))
                throw new RunnerException('Estado remoto desconhecido.');
            run.MethodsEnqueued__c=enqueued;run.MethodsCompleted__c=completed;run.MethodsFailed__c=failed;
            data.put('classesEnqueued',classesEnqueued);data.put('classesCompleted',classesCompleted);
            DTO_Recovery.saveControl(run,data);
            if (remoteStatus == 'Completed') {
                if (run.MethodsFailed__c != null && run.MethodsFailed__c > 0) {
                    finish(run, 'Failed', 'Execução remota concluída com falhas.');
                } else if (run.MethodsEnqueued__c != null && run.MethodsEnqueued__c > 0 &&
                    run.MethodsCompleted__c == run.MethodsEnqueued__c && run.MethodsFailed__c == 0 &&
                    (classesEnqueued==null||classesCompleted==classesEnqueued)) {
                    finish(run, 'CompletedUnverified', 'Job remoto encerrado; aguardando verificação dos resultados individuais.');
                } else {
                    // Never promote incomplete counters. Allow delayed Tooling summary updates.
                    Integer samples=DTO_Recovery.number(data,'terminalSamples')+1;
                    data.put('terminalSamples',samples);
                    DTO_Recovery.saveControl(run,data);
                    if(samples<REQUIRED_TERMINAL_SAMPLES){
                        run.State__c='Running';
                        run.Message__c='Job encerrado; revalidando contadores ('+samples+'/'+REQUIRED_TERMINAL_SAMPLES+').';
                        return true;
                    }
                    String missing=run.MethodsEnqueued__c!=null&&run.MethodsCompleted__c!=null&&
                        run.MethodsEnqueued__c>run.MethodsCompleted__c?
                        ' '+String.valueOf(run.MethodsEnqueued__c-run.MethodsCompleted__c)+' métodos não contabilizados.':'';
                    diagnoseQueue(run,data);
                    DTO_Recovery.saveControl(run,data);
                    finish(run, 'CompletedUnverified', 'Job remoto encerrado; conferência individual necessária.'+missing);
                }
                return false;
            }
            if (remoteStatus == 'Failed' || remoteStatus == 'Aborted') {
                finish(run, remoteStatus, 'Job remoto encerrado: '+remoteStatus+'.');
                return false;
            }
            data.put('terminalSamples',0);DTO_Recovery.saveControl(run,data);
            if(data.get('abortRequested')==true)abortPage(run,data);
            if (remoteStatus == 'Processing') return monitorWait(run, 'Running',
                data.get('abortRequested')==true?'Abort solicitado; aguardando confirmação remota.':'Testes em processamento.');
            if (remoteStatus == 'Queued' || remoteStatus == 'Preparing' || remoteStatus == 'Holding') {
                return monitorWait(run, 'Queued',
                    data.get('abortRequested')==true?'Abort solicitado; aguardando confirmação remota.':'Testes na fila remota.');
            }
            throw new RunnerException('Estado remoto desconhecido.');
        } catch (Exception e) {
            if (submitting) {
                if (postAttempted) {
                    Map<String,Object> control=DTO_Recovery.control(run);
                    String diagnostic=e instanceof CalloutException?
                        (e.getMessage()!=null&&e.getMessage().toLowerCase().contains('timed out')?'POST_TIMEOUT':'POST_CALLOUT'):
                        postCode!=null&&(postCode<200||postCode>=300)?'POST_HTTP_UNCONFIRMED':'POST_RESPONSE_INVALID';
                    control.put('submissionDiagnostic',diagnostic);
                    control.put('submissionEndedAt',System.now());
                    if(postCode!=null)control.put('submissionHttpStatus',postCode);
                    DTO_Recovery.saveControl(run,control);
                    run.State__c = 'UnknownSubmission';
                    run.Message__c = 'POST sem confirmação. Não repetir: recupere o job existente.';
                } else {
                    String reason = e instanceof DTO_ConnectionController.ConnectionException ? e.getMessage() : 'Pré-verificação falhou.';
                    finish(run, 'OperationalError', reason + ' Nenhum POST enviado.');
                }
                return false;
            }
            return monitorError(run,e);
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
        Map<String,Object> data=DTO_Recovery.control(run);
        Integer errors=DTO_Recovery.number(data,'consecutiveErrors');
        if(errors>0)return errors==1?1:errors==2?2:errors==3?4:8;
        if(DTO_Recovery.number(data,'terminalSamples')>0)return 1;
        if(data.get('abortRequested')==true&&DTO_Recovery.number(data,'abortPasses')<ABORT_PASSES)return 0;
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
    private static Boolean monitorError(DTO_TestExecution__c run,Exception e) {
        Map<String,Object> data=DTO_Recovery.control(run);
        Integer errors=DTO_Recovery.number(data,'consecutiveErrors')+1;
        data.put('consecutiveErrors',errors);
        data.put('remoteErrors',DTO_Recovery.number(data,'remoteErrors')+1);
        // Only controlled error categories or HTTP numeric status. Never persist remote bodies/credentials.
        String code=e instanceof CalloutException?'CALLOUT':e instanceof DTO_ConnectionController.ConnectionException?'IDENTITY_OR_CONNECTION':'REMOTE_OR_CONFIGURATION';
        if(e instanceof RunnerException&&e.getMessage().startsWith('GET HTTP '))code=e.getMessage();
        data.put('lastErrorCode',code);data.put('lastErrorAt',System.now());
        List<Object> recent=data.get('recentErrors')==null?new List<Object>():(List<Object>)data.get('recentErrors');
        if(recent.size()>=10)recent.remove(0);
        recent.add(new Map<String,Object>{'at'=>System.now(),'code'=>code});
        data.put('recentErrors',recent);
        DTO_Recovery.saveControl(run,data);
        return monitorWait(run, run.State__c, 'Consulta remota indisponível ('+code+'). Nova tentativa de leitura.');
    }
    private static Boolean monitorWait(DTO_TestExecution__c run, String state, String message) {
        Map<String,Object> data=DTO_Recovery.control(run);
        // Abort page work has its own bounded cursor/pass budget, and must not burn the normal poll budget.
        if(data.get('abortRequested')==true&&DTO_Recovery.number(data,'abortPasses')<ABORT_PASSES&&
            DTO_Recovery.number(data,'consecutiveErrors')==0){
            run.State__c=state;run.Message__c=message;return true;
        }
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
        if (response.getStatusCode() != 200) throw new RunnerException('GET HTTP '+response.getStatusCode());
        return (Map<String,Object>)JSON.deserializeUntyped(response.getBody());
    }
    private static Boolean validResult(String value){
        return !String.isBlank(value)&&Pattern.compile('[A-Za-z0-9]{15}([A-Za-z0-9]{3})?').matcher(value).matches();
    }
    private static void diagnoseQueue(DTO_TestExecution__c run,Map<String,Object> data){
        try{
            List<Object> rows=records(get(run,'/tooling/query',
                'SELECT Id, Status FROM ApexTestQueueItem WHERE ParentJobId = \''+run.RemoteJobId__c+
                '\' AND Status != \'Completed\' LIMIT 101'));
            Map<String,Integer> counts=new Map<String,Integer>();
            Set<String> statuses=new Set<String>{'Queued','Processing','Aborted','Failed','Preparing','Holding'};
            for(Object raw:rows){
                String status=(String)((Map<String,Object>)raw).get('Status');
                if(!statuses.contains(status))continue;
                counts.put(status,counts.containsKey(status)?counts.get(status)+1:1);
            }
            data.put('queueStatusSample',counts);data.put('queueSampleTruncated',rows.size()==101);
        }catch(Exception ignored){data.put('queueDiagnosticUnavailable',true);}
    }
    // Abort only the validated job's active class queue items. Bounded pages, no executeAnonymous,
    // no optimistic local Aborted status, no test submission. An already-completed item is harmless.
    @TestVisible private static void abortPage(DTO_TestExecution__c run,Map<String,Object> data){
        Integer passes=DTO_Recovery.number(data,'abortPasses');
        if(passes>=ABORT_PASSES)return;
        String cursor=(String)data.get('abortCursor');
        String soql='SELECT Id, ParentJobId, Status FROM ApexTestQueueItem WHERE ParentJobId = \''+
            run.RemoteJobId__c+'\' AND Status IN (\'Queued\',\'Holding\',\'Preparing\',\'Processing\')';
        if(validResult(cursor))soql+=' AND Id > \''+cursor+'\'';
        List<Object> items=records(get(run,'/tooling/query',soql+' ORDER BY Id LIMIT '+ABORT_PAGE));
        if(items.size()>ABORT_PAGE)throw new RunnerException('Página abort inválida.');
        Integer pages=DTO_Recovery.number(data,'abortPages')+1;
        data.put('abortPages',pages);
        if(pages>600){data.put('abortPasses',ABORT_PASSES);DTO_Recovery.saveControl(run,data);return;}
        for(Object raw:items){
            Map<String,Object> item=(Map<String,Object>)raw;
            String itemId=(String)item.get('Id'),parent=(String)item.get('ParentJobId');
            if(!validResult(itemId)||itemId==cursor||!validRemoteJob(parent)||Id.valueOf(parent)!=Id.valueOf(run.RemoteJobId__c)||
                !(new Set<String>{'Queued','Holding','Preparing','Processing'}).contains((String)item.get('Status')))
                throw new RunnerException('Item abort fora do job.');
            HttpRequest req=request(run,'/tooling/sobjects/ApexTestQueueItem/'+itemId,'PATCH');
            req.setTimeout(10000);req.setHeader('Content-Type','application/json');
            req.setBody('{"Status":"Aborted"}');
            try{
                HttpResponse res=new Http().send(req);
                Boolean ok=res.getStatusCode()>=200&&res.getStatusCode()<300;
                String key=ok?'abortAccepted':'abortRejected';
                data.put(key,DTO_Recovery.number(data,key)+1);
                if(!ok)data.put('lastAbortHttp',res.getStatusCode());
            }catch(CalloutException e){
                data.put('abortRejected',DTO_Recovery.number(data,'abortRejected')+1);
                data.put('lastAbortHttp','CALLOUT');
            }
            cursor=itemId;
        }
        if(items.size()<ABORT_PAGE){data.put('abortPasses',passes+1);data.put('abortCursor',null);}
        else data.put('abortCursor',cursor);
        DTO_Recovery.saveControl(run,data);
    }
    private static List<Object> records(Map<String,Object> response) {
        List<Object> rows = (List<Object>)response.get('records');
        if (rows == null) throw new RunnerException('Resposta inválida.');
        return rows;
    }
}
