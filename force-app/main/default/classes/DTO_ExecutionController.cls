public with sharing class DTO_ExecutionController {
    private static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message); e.setMessage(message); return e;
    }
    private static void authorize() {
        if (!FeatureManagement.checkPermission('DTO_Operate')) throw error('Sem permissão para operar o DTO.');
    }
    private static void verifyBranch(Id branchId) {
        try { DTO_AccessPolicy.requireBranch(branchId); }
        catch (DTO_AccessPolicy.AccessException ex) { throw error('Branch indisponível.'); }
    }
    @AuraEnabled
    public static Id startTest(Id branchId, Id targetId, String className) {
        authorize();
        verifyBranch(branchId);
        validateClass(className);
        DTO_TestTarget__c target=loadTarget(targetId);
        return persistRequest(buildRequest(branchId,target,className));
    }
    @AuraEnabled
    public static Boolean regressionAvailable() {
        authorize();
        return canReadRegression();
    }
    private static Boolean canReadRegression() {
        return DTO_TestExecution__c.TestLevel__c.getDescribe().isAccessible() &&
            DTO_TestExecution__c.ExecutionPhase__c.getDescribe().isAccessible() &&
            DTO_TestExecution__c.CollectCoverage__c.getDescribe().isAccessible();
    }
    @AuraEnabled
    public static Id startExecution(Id branchId, Id targetId, String testLevel, String className,
                                    String phase, Boolean collectCoverage, Boolean confirmed) {
        authorize();
        verifyBranch(branchId);
        validateOptions(testLevel, className, phase, confirmed);
        if (!canReadRegression() && (testLevel != 'RunSpecifiedTests' || phase != 'Standalone' || collectCoverage == true))
            throw error('Atribua DTO Test Regression para fases, cobertura ou execução completa.');
        DTO_TestTarget__c target = loadTarget(targetId);
        DTO_TestExecution__c request=buildExecution(branchId,target,testLevel,className,phase,collectCoverage);
        verifyExecutionOrg(request);
        return persistRequest(request);
    }
    // Branch launcher: existing Apex controller access is reused; no new permission grants.
    @AuraEnabled
    public static Map<String,Object> branchCapabilities(Id branchId) {
        try {
            DTO_AccessPolicy.requireBranch(branchId);
            return new Map<String,Object>{'allowed'=>true,'fullOptions'=>canReadRegression()};
        } catch (DTO_AccessPolicy.AccessException ex) {
            return new Map<String,Object>{'allowed'=>false,'fullOptions'=>false};
        }
    }
    @AuraEnabled
    public static List<DTO_TestTarget__c> branchTargets(Id branchId) {
        verifyBranch(branchId);
        return DTO_ConnectionController.listTargets();
    }
    @AuraEnabled
    public static Map<String,Object> branchProbe(Id branchId,Id targetId) {
        verifyBranch(branchId);
        String result=DTO_ConnectionController.testConnection(targetId);
        return new Map<String,Object>{
            'message'=>result,'executable'=>result.endsWith('(sandbox).') || result.endsWith('(Developer Edition).')
        };
    }
    @TestVisible private static void verifyExecutionOrg(DTO_TestExecution__c request) {
        try {
            String kind=DTO_ConnectionController.verifiedOrgKind(request.CredentialSnapshot__c,request.OrgIdSnapshot__c);
            if (kind!='sandbox' && kind!='Developer Edition')
                throw error('Execução bloqueada: target não é sandbox nem Developer Edition.');
        } catch (AuraHandledException ex) { throw ex; }
        catch (Exception ex) { throw error('Identidade ou tipo do target não confirmado. Nenhuma execução registrada.'); }
    }

    private static final Set<String> PANEL_PENDING = new Set<String>{'Requested','Queued','Running','MonitoringPaused','UnknownSubmission'};
    @AuraEnabled
    public static Map<String,Object> branchPanelState(Id branchId,Id preferredExecutionId) {
        verifyBranch(branchId);
        Id actor=UserInfo.getUserId();
        Boolean full=canReadRegression();
        String fields='Id,Name,State__c,ClassName__c,Target__r.Name,MethodsEnqueued__c,MethodsCompleted__c,MethodsFailed__c,CreatedDate,CompletedAt__c';
        if(full) fields+=',TestLevel__c,ExecutionPhase__c,CollectCoverage__c';
        Map<String,Object> binds=new Map<String,Object>{
            'branchId'=>branchId,'actor'=>actor,'pending'=>PANEL_PENDING,'preferred'=>preferredExecutionId
        };
        String whereClause=' FROM DTO_TestExecution__c WHERE Branch__c=:branchId AND OwnerId=:actor';
        Integer pendingCount=[SELECT COUNT() FROM DTO_TestExecution__c
            WHERE Branch__c=:branchId AND OwnerId=:actor AND State__c IN :PANEL_PENDING WITH USER_MODE];
        List<DTO_TestExecution__c> rows;
        if(preferredExecutionId!=null) {
            if(preferredExecutionId.getSObjectType()!=DTO_TestExecution__c.SObjectType)throw error('Execução indisponível.');
            rows=Database.queryWithBinds('SELECT '+fields+whereClause+' AND Id=:preferred LIMIT 1',binds,AccessLevel.USER_MODE);
            if(rows.isEmpty())throw error('Execução indisponível.');
        } else {
            rows=Database.queryWithBinds('SELECT '+fields+whereClause+' AND State__c IN :pending ORDER BY CreatedDate DESC,Id DESC LIMIT 1',binds,AccessLevel.USER_MODE);
            if(rows.isEmpty()) rows=Database.queryWithBinds('SELECT '+fields+whereClause+' ORDER BY CreatedDate DESC,Id DESC LIMIT 1',binds,AccessLevel.USER_MODE);
        }
        if(rows.isEmpty())return new Map<String,Object>{'run'=>null,'pendingCount'=>pendingCount};
        DTO_TestExecution__c row=rows[0];
        Id runId=row.Id;
        // Only internal manifests for the same owner/Branch already authorized in USER_MODE.
        List<DTO_TestExecution__c> internalRows=[
            SELECT Id,State__c,SnapshotManifest__c,CoverageManifest__c,MethodsCompleted__c,MethodsEnqueued__c,
                RemoteJobId__c,MonitorJobId__c,MonitorData__c,LastModifiedDate,Message__c,CollectCoverage__c
            FROM DTO_TestExecution__c WHERE Id=:runId AND OwnerId=:actor AND Branch__c=:branchId
            WITH SYSTEM_MODE LIMIT 1
        ];
        if(internalRows.isEmpty())throw error('Execução indisponível.');
        DTO_TestExecution__c monitorRow=internalRows[0];
        Map<String,Object> projection=panelProjection(row,monitorRow,full);
        Map<String,Object> data=DTO_Recovery.control(monitorRow);
        Boolean stalled=DTO_Recovery.isStalled(monitorRow);
        Boolean abortRequested=data.get('abortRequested')==true;
        projection.put('monitorStalled',stalled);
        projection.put('abortRequested',abortRequested);
        projection.put('abortExhausted',abortRequested&&DTO_Recovery.number(data,'abortPasses')>=3);
        projection.put('canAbort',DTO_TestRunner.validRemoteJob(monitorRow.RemoteJobId__c)&&
            new Set<String>{'Queued','Running','MonitoringPaused'}.contains(monitorRow.State__c)&&!abortRequested);
        projection.put('message',monitorRow.Message__c);
        projection.put('submissionDiagnostic',data.get('submissionDiagnostic'));
        projection.put('remoteErrors',DTO_Recovery.number(data,'remoteErrors'));
        projection.put('lastErrorCode',data.get('lastErrorCode'));
        projection.put('lastErrorAt',data.get('lastErrorAt'));
        projection.put('terminalSamples',DTO_Recovery.number(data,'terminalSamples'));
        projection.put('classesEnqueued',data.get('classesEnqueued'));
        projection.put('classesCompleted',data.get('classesCompleted'));
        projection.put('queueStatusSample',data.get('queueStatusSample'));
        projection.put('queueDiagnosticUnavailable',data.get('queueDiagnosticUnavailable'));
        projection.put('watchdogUnavailable',data.get('watchdogUnavailable'));
        return new Map<String,Object>{'run'=>projection,'pendingCount'=>pendingCount};
    }
    @TestVisible private static Map<String,Object> panelProjection(DTO_TestExecution__c row,DTO_TestExecution__c internalRow,Boolean full) {
        String methods='Unavailable', coverage='Unavailable';
        Map<String,Object> archiveInfo;
        try { archiveInfo=DTO_ResultArchive.status(internalRow);methods=panelArchiveState(archiveInfo.get('state')); }catch(Exception ignored){}
        try { coverage=panelArchiveState(DTO_CoverageArchive.comparisonInfo(internalRow).get('state')); }catch(Exception ignored){}
        DTO_TestTarget__c target=(DTO_TestTarget__c)row.getPopulatedFieldsAsMap().get('Target__r');
        Map<String,Object> out=new Map<String,Object>{
            'id'=>row.Id,'name'=>row.Name,'state'=>row.State__c,'className'=>row.ClassName__c,
            'targetName'=>target==null?null:target.Name,
            'enqueued'=>row.MethodsEnqueued__c,'completed'=>row.MethodsCompleted__c,'failed'=>row.MethodsFailed__c,
            'createdAt'=>row.CreatedDate,'completedAt'=>row.CompletedAt__c,
            'methodState'=>methods,'coverageState'=>coverage
        };
        if(archiveInfo!=null){out.put('archiveMessage',archiveInfo.get('message'));out.put('archiveCount',archiveInfo.get('count'));out.put('archiveWorkers',archiveInfo.get('workers'));out.put('archiveWorkerElapsedMs',archiveInfo.get('workerElapsedMs'));out.put('archiveExpected',archiveInfo.get('expected'));out.put('archivePhase',archiveInfo.get('phase'));out.put('archiveRecoverable',archiveInfo.get('recoverable'));out.put('setupFailed',archiveInfo.get('setupFailed'));out.put('classesWithResults',archiveInfo.get('observedClasses'));out.put('reconciliationReason',archiveInfo.get('reason'));}
        if(full) {
            out.put('testLevel',row.TestLevel__c);out.put('phase',row.ExecutionPhase__c);
            out.put('coverageRequested',row.CollectCoverage__c);
        }
        // Duration is resolved on demand by branchLiveProgress from a verified snapshot or the target.
        return out;
    }
    // Foreground monitor is read-only. The existing Queueable remains the single writer,
    // preserves the remote job lock and starts archival after terminal state is persisted.
    @AuraEnabled
    public static Map<String,Object> branchLiveProgress(Id branchId,Id executionId) {
        authorize();
        verifyBranch(branchId);
        DTO_TestExecution__c run=readLiveRun(branchId,executionId);
        Set<String> terminal=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
        if(terminal.contains(run.State__c)) {
            Map<String,Object> archived=archivedTiming(run);
            if(archived!=null)return archived;
        }
        Set<String> readable=new Set<String>{'Queued','Running','Passed','Failed','Aborted','CompletedUnverified'};
        if(!readable.contains(run.State__c) ||
            !safeRemoteId(run.RemoteJobId__c) || !run.RemoteJobId__c.startsWith('707')) {
            return new Map<String,Object>{'available'=>false};
        }
        try {
            DTO_TestTarget__c target=loadTarget(run.Target__c);
            if(target.Organization__r==null || !DTO_TestRunner.validCredential(run.CredentialSnapshot__c) ||
                target.NamedCredential__c!=run.CredentialSnapshot__c ||
                DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c)!=run.OrgIdSnapshot__c)
                throw error('Configuração do target alterada.');
            return readLiveSummary(run);
        }catch(Exception e){throw error('Atualização remota indisponível.');}
    }
    @TestVisible private static DTO_TestExecution__c readLiveRun(Id branchId,Id executionId) {
        Id actor=UserInfo.getUserId();
        if(executionId==null||executionId.getSObjectType()!=DTO_TestExecution__c.SObjectType)
            throw error('Execução indisponível.');
        List<DTO_TestExecution__c> allowed=[
            SELECT Id FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId
            AND OwnerId=:actor WITH USER_MODE LIMIT 1
        ];
        if(allowed.isEmpty())throw error('Execução indisponível.');
        return [
            SELECT Id,State__c,Target__c,RemoteJobId__c,RunResultId__c,CredentialSnapshot__c,
                OrgIdSnapshot__c,MethodsCompleted__c,SnapshotManifest__c
            FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId
            AND OwnerId=:actor WITH SYSTEM_MODE LIMIT 1
        ];
    }
    private static Datetime remoteDatetime(Object value) {
        if(value==null)return null;
        try{return (Datetime)JSON.deserialize(JSON.serialize(value),Datetime.class);}
        catch(Exception ignored){return null;}
    }
    @TestVisible private static Long remoteDuration(Object startValue,Object endValue) {
        Datetime started=remoteDatetime(startValue),ended=remoteDatetime(endValue);
        return started!=null&&ended!=null&&ended>=started?ended.getTime()-started.getTime():null;
    }
    @TestVisible private static Map<String,Object> archivedTiming(DTO_TestExecution__c run) {
        try {
            if(!DTO_ResultArchive.isComplete(run))return null;
            Map<String,Object> page=DTO_ResultArchive.readPage(run,null);
            Long duration=remoteDuration(page.get('startTime'),page.get('endTime'));
            if(duration!=null)return new Map<String,Object>{'available'=>true,'source'=>'Archive','remoteDurationMs'=>duration};
        }catch(Exception ignored){}
        return null;
    }
    private static Decimal liveCount(Object value) {
        if(value==null)return null;
        try {
            Decimal n=Decimal.valueOf(String.valueOf(value));
            return n>=0&&n<=999999999&&n==n.setScale(0)?n:null;
        }catch(Exception ignored){return null;}
    }
    @TestVisible private static Map<String,Object> readLiveSummary(DTO_TestExecution__c run) {
        if(!DTO_TestRunner.validCredential(run.CredentialSnapshot__c)||
            !safeRemoteId(run.RemoteJobId__c)||!run.RemoteJobId__c.startsWith('707'))
            throw error('Identificador de execução inválido.');
        String kind=DTO_ConnectionController.verifiedOrgKind(run.CredentialSnapshot__c,run.OrgIdSnapshot__c);
        if(kind!='sandbox'&&kind!='Developer Edition')throw error('Tipo de target não autorizado.');
        List<Object> rows=detailQuery(run,
            'SELECT Id, Status, MethodsEnqueued, MethodsCompleted, MethodsFailed, StartTime, EndTime FROM ApexTestRunResult WHERE AsyncApexJobId = \''
            +run.RemoteJobId__c+'\' LIMIT 2');
        if(rows.isEmpty())return new Map<String,Object>{'available'=>false};
        if(rows.size()!=1)throw error('Resumo remoto ambíguo.');
        Map<String,Object> summary=(Map<String,Object>)rows[0];
        String resultId=(String)summary.get('Id');
        if(!safeRemoteId(resultId)||(!String.isBlank(run.RunResultId__c)&&Id.valueOf(resultId)!=Id.valueOf(run.RunResultId__c)))
            throw error('Identidade do resultado remoto divergente.');
        String status=(String)summary.get('Status');
        Set<String> statuses=new Set<String>{'Queued','Preparing','Holding','Processing','Completed','Failed','Aborted'};
        if(!statuses.contains(status))
            throw error('Estado remoto não confirmado.');
        Boolean ended=new Set<String>{'Completed','Failed','Aborted'}.contains(status);
        Long duration=ended?remoteDuration(summary.get('StartTime'),summary.get('EndTime')):null;
        Datetime started=remoteDatetime(summary.get('StartTime')),observed=System.now();
        Long elapsed=status=='Processing'&&started!=null&&observed>=started?observed.getTime()-started.getTime():null;
        return new Map<String,Object>{
            'available'=>true,'source'=>'Remote','remoteState'=>status,'remoteDurationMs'=>duration,'elapsedMs'=>elapsed,
            'enqueued'=>liveCount(summary.get('MethodsEnqueued')),'completed'=>liveCount(summary.get('MethodsCompleted')),
            'failed'=>liveCount(summary.get('MethodsFailed'))
        };
    }

    private static String panelArchiveState(Object value) {
        Set<String> allowed=new Set<String>{'NotArchived','Collecting','Complete','Incomplete','Paused','Failed'};
        String state=String.valueOf(value);
        return allowed.contains(state)?state:'Unavailable';
    }

    @TestVisible private static void validateOptions(String testLevel, String className, String phase, Boolean confirmed) {
        if (testLevel != 'RunSpecifiedTests' && testLevel != 'RunLocalTests') throw error('Nível de teste inválido.');
        if (phase != 'Pre-Deployment' && phase != 'Post-Deployment' && phase != 'Standalone') throw error('Fase inválida.');
        if (testLevel == 'RunLocalTests') {
            if (!String.isBlank(className) || confirmed != true) throw error('Confirme a execução completa sem informar classes.');
        } else validateClass(className);
    }
    @TestVisible private static DTO_TestExecution__c buildExecution(Id branchId, DTO_TestTarget__c target,
        String level, String className, String phase, Boolean collectCoverage) {
        DTO_TestExecution__c run = buildRequest(branchId,target,level == 'RunLocalTests' ? null : className);
        run.TestLevel__c = level;
        run.ExecutionPhase__c = phase;
        run.CollectCoverage__c = collectCoverage == true;
        return run;
    }
    @TestVisible private static void validateClass(String className) {
        if (!DTO_TestRunner.validClass(className)) throw error('Informe uma única classe Apex válida.');
    }
    @TestVisible private static DTO_TestTarget__c loadTarget(Id targetId) {
        List<DTO_TestTarget__c> targets = [
            SELECT Id, NamedCredential__c, Organization__r.Flosum__Organisation_ID__c
            FROM DTO_TestTarget__c WHERE Id = :targetId AND Enabled__c = true WITH USER_MODE LIMIT 1
        ];
        if (targets.isEmpty()) throw error('Target não configurado.');
        return targets[0];
    }
    @TestVisible private static DTO_TestExecution__c buildRequest(Id branchId, DTO_TestTarget__c target, String className) {
        if (target == null || target.Organization__r == null ||
            !DTO_TestRunner.validCredential(target.NamedCredential__c)) throw error('Target não configurado.');
        String orgId;
        try { orgId = DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c); }
        catch (Exception e) { throw error('Org ID do target inválido.'); }
        return new DTO_TestExecution__c(
            Branch__c=branchId, Target__c=target.Id, ClassName__c=className,
            State__c='Requested', OrgIdSnapshot__c=orgId, CredentialSnapshot__c=target.NamedCredential__c,
            ActiveKey__c=orgId, PollCount__c=0, Message__c='Solicitação registrada.'
        );
    }
    @TestVisible private static Id persistRequest(DTO_TestExecution__c run) {
        Database.SaveResult saved = Database.insert(run, false, AccessLevel.SYSTEM_MODE);
        if (!saved.isSuccess()) {
            if (saved.getErrors()[0].getStatusCode() == StatusCode.DUPLICATE_VALUE) throw error('Já existe execução ativa ou não reconciliada nesta org.');
            throw error('Não foi possível registrar a execução.');
        }
        DTO_Recovery.enqueue(run,0);
        if(!DTO_Recovery.ensureWatchdog()){
            Map<String,Object> data=DTO_Recovery.control(run);
            data.put('watchdogUnavailable',true);data.put('watchdogFailureCode',DTO_Recovery.watchdogFailureCode());DTO_Recovery.saveControl(run,data);
            update as system new DTO_TestExecution__c(Id=run.Id,MonitorData__c=run.MonitorData__c);
        }
        return run.Id;
    }
    @AuraEnabled
    public static List<DTO_TestExecution__c> listExecutions(Id branchId) {
        authorize();
        verifyBranch(branchId);
        return DTO_SharedHistory.branchHistory(branchId);
    }
    @TestVisible private static List<DTO_TestExecution__c> readHistory(Id branchId) {
        String columns = 'Id, Name, Target__r.Name, ClassName__c, State__c, RemoteJobId__c, MethodsEnqueued__c, MethodsCompleted__c, MethodsFailed__c, Message__c, CreatedDate, CompletedAt__c';
        if (canReadRegression()) columns += ', TestLevel__c, ExecutionPhase__c, CollectCoverage__c';
        return Database.query('SELECT '+columns+' FROM DTO_TestExecution__c WHERE Branch__c = :branchId ORDER BY CreatedDate DESC LIMIT 20', AccessLevel.USER_MODE);
    }
    @AuraEnabled
    public static Map<String,Object> findSubmissionCandidates(Id branchId,Id executionId){
        authorize();verifyBranch(branchId);
        try{return DTO_SubmissionRecovery.candidates(branchId,executionId);}
        catch(DTO_SubmissionRecovery.RecoveryException e){throw error(e.getMessage());}
        catch(Exception e){throw error('Não foi possível consultar candidatos. Verifique o acesso e a conexão do target.');}
    }
    @AuraEnabled
    public static Boolean attachSubmissionJob(Id branchId,Id executionId,String remoteJobId,Boolean confirmed){
        authorize();verifyBranch(branchId);
        try{return DTO_SubmissionRecovery.attach(branchId,executionId,remoteJobId,confirmed);}
        catch(DTO_SubmissionRecovery.RecoveryException e){throw error(e.getMessage());}
        catch(Exception e){throw error('Não foi possível vincular o job. Nenhum novo teste foi disparado.');}
    }
    @AuraEnabled
    public static void resumeMonitoring(Id executionId) {
        authorize();
        Id actor = UserInfo.getUserId();
        List<DTO_TestExecution__c> rows = [
            SELECT Id, OwnerId, Branch__c, State__c, RemoteJobId__c, PollCount__c, Message__c,
                MonitorJobId__c,MonitorData__c
            FROM DTO_TestExecution__c WHERE Id = :executionId AND OwnerId = :actor WITH SYSTEM_MODE FOR UPDATE
        ];
        if (rows.isEmpty() || rows[0].OwnerId != UserInfo.getUserId() ||
            rows[0].State__c != 'MonitoringPaused' || !DTO_TestRunner.validRemoteJob(rows[0].RemoteJobId__c)||
            DTO_Recovery.jobActive(rows[0].MonitorJobId__c)) {
            throw error('Somente o solicitante pode retomar um job conhecido e pausado.');
        }
        DTO_TestExecution__c run = rows[0];
        verifyBranch(run.Branch__c);
        resumeKnownRun(run);
    }
    @TestVisible private static void resumeKnownRun(DTO_TestExecution__c run) {
        run.State__c = 'Running';
        run.PollCount__c = 0;
        run.Message__c = 'Retomada de monitoramento solicitada.';
        Map<String,Object> data=DTO_Recovery.control(run);
        data.put('recoveries',0);data.put('consecutiveErrors',0);
        DTO_Recovery.saveControl(run,data);
        update as system run;
        DTO_Recovery.enqueue(run,1);
        DTO_Recovery.ensureWatchdog();
    }
    @AuraEnabled
    public static Boolean recoverExecution(Id branchId,Id executionId,Boolean manual){
        authorize();verifyBranch(branchId);DTO_AccessPolicy.requireExecution(branchId,executionId,true);
        Boolean recovered=DTO_Recovery.recover(executionId,manual==true);
        DTO_Recovery.ensureWatchdog();
        return recovered;
    }
    @AuraEnabled
    public static void requestAbort(Id branchId,Id executionId,Boolean confirmed){
        authorize();verifyBranch(branchId);DTO_AccessPolicy.requireExecution(branchId,executionId,true);
        if(confirmed!=true)throw error('Confirme o Abort da execução.');
        Id actor=UserInfo.getUserId();
        List<DTO_TestExecution__c> rows=[
            SELECT Id,Branch__c,State__c,RemoteJobId__c,MonitorData__c,MonitorJobId__c,LastModifiedDate,PollCount__c,Message__c
            FROM DTO_TestExecution__c WHERE Id=:executionId AND OwnerId=:actor AND Branch__c=:branchId
            WITH SYSTEM_MODE FOR UPDATE
        ];
        if(rows.isEmpty())throw error('Execução indisponível.');
        DTO_TestExecution__c run=rows[0];
        if(!DTO_TestRunner.validRemoteJob(run.RemoteJobId__c)||
            !(new Set<String>{'Queued','Running','MonitoringPaused'}).contains(run.State__c))
            throw error('Somente um job remoto conhecido e ainda monitorado pode receber Abort.');
        Map<String,Object> data=DTO_Recovery.control(run);
        if(data.get('abortRequested')==true)return;
        Boolean needsRecovery=run.State__c=='MonitoringPaused'||DTO_Recovery.isStalled(run);
        data.put('abortRequested',true);data.put('abortRequestedAt',System.now());
        DTO_Recovery.saveControl(run,data);
        run.Message__c='Abort solicitado; aguardando confirmação remota.';
        update as system run;
        if(needsRecovery&&!DTO_Recovery.jobActive(run.MonitorJobId__c)){
            // Legacy untracked jobs remain protected by the regular recovery grace period.
            if(run.State__c=='MonitoringPaused'){
                resumeKnownRun(run);
            }else{
                // The checked stale record is already locked, so do not re-evaluate LastModifiedDate after DML.
                run.State__c='Running';run.PollCount__c=0;update as system run;
                DTO_Recovery.enqueue(run,1);
            }
        }
        DTO_Recovery.ensureWatchdog();
    }

    private static DTO_TestExecution__c historyDetail(Id branchId,Id executionId,Boolean completed){
        authorize();verifyBranch(branchId);
        return DTO_SharedHistory.detail(branchId,executionId,completed);
    }
    @AuraEnabled
    public static Map<String,Object> executionDetails(Id branchId, Id executionId, String afterId) {
        DTO_TestExecution__c run = historyDetail(branchId,executionId,true);
        if (DTO_ResultArchive.isComplete(run)) {
            try { return DTO_ResultArchive.readPage(run,afterId); }
            catch (Exception e) { throw error('Snapshot indisponível ou integridade não confirmada.'); }
        }
        DTO_AccessPolicy.requireExecution(branchId,executionId,true);
        if(DTO_ResultArchive.hasPartial(run))return DTO_ResultArchive.readPartialPage(run,afterId);
        Map<String,Object> result=remoteDetailsForArchive(run,afterId);
        result.put('source','Remote');
        return result;
    }
    @AuraEnabled
    public static Map<String,Object> archiveStatus(Id branchId,Id executionId) {
        return DTO_ResultArchive.status(historyDetail(branchId,executionId,true));
    }
    @AuraEnabled
    public static Map<String,Object> archiveExecution(Id branchId,Id executionId) {
        DTO_TestExecution__c run=getDetailRun(branchId,executionId);
        Map<String,Object> result=DTO_ResultArchive.begin(run.Id);
        if(result.get('state')=='Collecting')DTO_Recovery.ensureWatchdog();
        return result;
    }
    // Internal entry point, never Aura-exposed. Same owner/branch checks as the UI.
    public static DTO_TestExecution__c getDetailRun(Id branchId,Id executionId) {
        authorize();
        verifyBranch(branchId);
        return readDetailRun(branchId,executionId);
    }
    @TestVisible private static DTO_TestExecution__c readDetailRun(Id branchId,Id executionId){
        Id actor=UserInfo.getUserId();
        List<DTO_TestExecution__c> accessible = [
            SELECT Id FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId
            AND OwnerId=:actor WITH USER_MODE LIMIT 1
        ];
        if (accessible.isEmpty()) throw error('Execução indisponível.');
        DTO_TestExecution__c run = [
            SELECT Id, OwnerId, Branch__c, Target__c, State__c, RemoteJobId__c, RunResultId__c,
                CredentialSnapshot__c, OrgIdSnapshot__c, MethodsCompleted__c, SnapshotManifest__c,
                CoverageManifest__c, RetentionDays__c, CompletedAt__c, CreatedDate, CollectCoverage__c, Name, TestLevel__c, ExecutionPhase__c, ClassName__c, MethodsEnqueued__c, MethodsFailed__c, DeploymentEvidence__c
            FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId
            AND OwnerId=:actor WITH SYSTEM_MODE LIMIT 1
        ];
        Set<String> terminalStates=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
        if (!terminalStates.contains(run.State__c)) {
            throw error('Detalhes disponíveis apenas após a conclusão remota.');
        }
        return run;
    }
    public static Map<String,Object> remoteDetailsForArchive(DTO_TestExecution__c run,String afterId) {
        DTO_TestTarget__c target=loadTarget(run.Target__c);
        try {
            if (target.Organization__r==null || target.NamedCredential__c!=run.CredentialSnapshot__c ||
                DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c)!=run.OrgIdSnapshot__c) {
                throw error('Configuração do target alterada.');
            }
            return readRemoteDetails(run,afterId);
        } catch (AuraHandledException e) { throw e; }
        catch (Exception e) { throw error('Não foi possível consultar os detalhes remotos. Verifique o acesso e a retenção dos resultados no target.'); }
    }
    // Server-side only. One authorization, org and terminal-result verification
    // per bounded transaction; no DML until all collected remote pages are read.
    public static List<Map<String,Object>> remoteDetailsBatch(DTO_TestExecution__c run,String afterId,Integer maxPages){
        DTO_TestTarget__c target=loadTarget(run.Target__c);
        if(target.Organization__r==null||target.NamedCredential__c!=run.CredentialSnapshot__c||
            DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c)!=run.OrgIdSnapshot__c)
            throw error('Configuração do target alterada.');
        if(!DTO_TestRunner.validRemoteJob(run.RemoteJobId__c)||!DTO_TestRunner.validCredential(run.CredentialSnapshot__c))
            throw error('Identificador de execução inválido.');
        return readDetailsBatch(run,afterId,maxPages);
    }
    @TestVisible private static List<Map<String,Object>> readDetailsBatch(DTO_TestExecution__c run,String afterId,Integer maxPages){
        Map<String,Object> summary=readDetailsSummary(run);
        if(!(new Set<String>{'Completed','Failed','Aborted'}).contains((String)summary.get('Status')))
            throw error('Resumo remoto não encerrado.');
        List<Map<String,Object>> result=new List<Map<String,Object>>();
        Long started=System.now().getTime();
        String cursor=afterId;
        for(Integer i=0;i<Math.min(4,maxPages);i++){
            Map<String,Object> page=readDetailsPage(run,cursor,summary);
            result.add(page);
            cursor=(String)page.get('nextCursor');
            // Leave headroom for a large next response, serialization, two
            // storage copies and hashing. Never fetch after starting DML.
            if(cursor==null||Limits.getHeapSize()>Limits.getLimitHeapSize()/4||
                Limits.getCpuTime()>Limits.getLimitCpuTime()/3||
                Limits.getCallouts()+10>=Limits.getLimitCallouts()||
                System.now().getTime()-started>=30000)break;
        }
        return result;
    }
    public static Boolean safeRemoteId(String value) {
        return !String.isBlank(value) && Pattern.compile('[A-Za-z0-9]{15}([A-Za-z0-9]{3})?').matcher(value).matches();
    }
    @TestVisible private static Map<String,Object> readRemoteDetails(DTO_TestExecution__c run,String afterId) {
        if (!safeRemoteId(run.RemoteJobId__c) || !run.RemoteJobId__c.startsWith('707') ||
            (!String.isBlank(afterId) && !safeRemoteId(afterId))) throw error('Identificador de execução ou página inválido.');
        return readDetailsPage(run,afterId,readDetailsSummary(run));
    }
    private static Map<String,Object> readDetailsSummary(DTO_TestExecution__c run){
        String kind=DTO_ConnectionController.verifiedOrgKind(run.CredentialSnapshot__c,run.OrgIdSnapshot__c);
        if (kind!='sandbox' && kind!='Developer Edition') throw error('Tipo de target não autorizado.');
        List<Object> summaries=detailQuery(run,
            'SELECT Id, Status, StartTime, EndTime, ClassesCompleted, ClassesEnqueued, MethodsEnqueued, MethodsCompleted, MethodsFailed FROM ApexTestRunResult WHERE AsyncApexJobId = \''
            +run.RemoteJobId__c+'\' LIMIT 2');
        if (summaries.size()!=1) throw error('Resumo remoto não encontrado ou ambíguo. Os resultados podem ter expirado.');
        Map<String,Object> summary=(Map<String,Object>)summaries[0];
        String resultId=(String)summary.get('Id');
        if (!safeRemoteId(resultId) ||
            (!String.isBlank(run.RunResultId__c) && Id.valueOf(resultId)!=Id.valueOf(run.RunResultId__c))) {
            throw error('Identidade do resultado remoto divergente.');
        }
        return summary;
    }
    private static Map<String,Object> readDetailsPage(DTO_TestExecution__c run,String afterId,Map<String,Object> summary){
        if(!String.isBlank(afterId)&&!safeRemoteId(afterId))throw error('Cursor remoto inválido.');
        String soql='SELECT Id, ApexClass.Name, ApexClass.NamespacePrefix, MethodName, Outcome, Message, StackTrace FROM ApexTestResult WHERE AsyncApexJobId = \''
            +run.RemoteJobId__c+'\' AND IsTestSetup = false';
        if (!String.isBlank(afterId)) soql+=' AND Id > \''+afterId+'\'';
        List<Object> rows=detailQuery(run,soql+' ORDER BY Id LIMIT 51');
        if (rows.size()>51) throw error('Página remota excedeu o limite.');
        List<Map<String,Object>> items=new List<Map<String,Object>>();
        String cursor;
        Set<String> seen=new Set<String>();
        for (Integer i=0;i<rows.size() && i<50;i++) {
            Map<String,Object> row=(Map<String,Object>)rows[i];
            String rowId=(String)row.get('Id');
            if (!safeRemoteId(rowId) || rowId==afterId || seen.contains(rowId)) throw error('Página de resultados inválida.');
            seen.add(rowId);
            Map<String,Object> apexClass=(Map<String,Object>)row.get('ApexClass');
            String className=apexClass==null?null:(String)apexClass.get('Name');
            String namespaceName=apexClass==null?null:(String)apexClass.get('NamespacePrefix');
            items.add(new Map<String,Object>{
                'id'=>rowId, 'className'=>className, 'namespaceName'=>namespaceName,
                'methodName'=>row.get('MethodName'),'outcome'=>row.get('Outcome'),
                'message'=>row.get('Message'),'stackTrace'=>row.get('StackTrace')
            });
            cursor=rowId;
        }
        return new Map<String,Object>{
            'items'=>items,'nextCursor'=>rows.size()==51?cursor:null,
            'startTime'=>summary.get('StartTime'),'endTime'=>summary.get('EndTime'),
            'classesCompleted'=>summary.get('ClassesCompleted'),'classesEnqueued'=>summary.get('ClassesEnqueued'),
            'expectedMethods'=>run.MethodsEnqueued__c,'remoteMethods'=>summary.get('MethodsCompleted'),
            'remoteStatus'=>summary.get('Status'),'remoteEnqueued'=>summary.get('MethodsEnqueued'),'remoteFailed'=>summary.get('MethodsFailed')
        };
    }
    // Tooling may return a short batch even when the SOQL LIMIT is small.
    // Follow only known, relative query locators within the same Named Credential.
    private static List<Object> detailQuery(DTO_TestExecution__c run,String soql) {
        return detailQuery(run,soql,201);
    }
    private static List<Object> detailQuery(DTO_TestExecution__c run,String soql,Integer maxRows) {
        String path='/services/data/v67.0/tooling/query?q='+EncodingUtil.urlEncode(soql,'UTF-8');
        List<Object> allRows=new List<Object>();
        Set<String> seen=new Set<String>();
        for(Integer batch=0;batch<10;batch++){
            HttpRequest req=new HttpRequest();
            req.setEndpoint('callout:'+run.CredentialSnapshot__c+path);
            req.setMethod('GET');req.setTimeout(10000);
            HttpResponse response=new Http().send(req);
            if(response.getStatusCode()!=200)throw error('Consulta de detalhes falhou (HTTP '+response.getStatusCode()+').');
            Map<String,Object> data=(Map<String,Object>)JSON.deserializeUntyped(response.getBody());
            List<Object> rows=(List<Object>)data.get('records');
            if(rows==null||allRows.size()+rows.size()>maxRows)throw error('Página remota inválida.');
            allRows.addAll(rows);
            if(data.get('done')==true)return allRows;
            path=(String)data.get('nextRecordsUrl');
            if(String.isBlank(path)||!Pattern.compile('^/services/data/v67[.]0/tooling/query/[A-Za-z0-9_-]{1,120}$').matcher(path).matches()||seen.contains(path))
                throw error('Cursor remoto inválido.');
            seen.add(path);
        }
        throw error('Paginação remota excedeu o limite de uma página.');
    }

    // Independent lightweight keyset scan. Method identity is adjacent across
    // page boundaries, so exact duplicate detection needs only one persisted key.
    public static Map<String,Object> evidenceForArchive(DTO_TestExecution__c run,Map<String,Object> position,Boolean setup){
        return evidenceForArchive(run,position,setup,600);
    }
    public static Map<String,Object> evidenceForArchive(DTO_TestExecution__c run,Map<String,Object> position,Boolean setup,Integer pageSize){
        DTO_TestTarget__c target=loadTarget(run.Target__c);
        if(target.Organization__r==null || target.NamedCredential__c!=run.CredentialSnapshot__c ||
            DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c)!=run.OrgIdSnapshot__c)
            throw error('Configuração do target alterada.');
        return readEvidence(run,position,setup,pageSize==200?200:600);
    }
    @TestVisible private static Map<String,Object> readEvidence(DTO_TestExecution__c run,Map<String,Object> position,Boolean setup){
        return readEvidence(run,position,setup,200);
    }
    private static Map<String,Object> readEvidence(DTO_TestExecution__c run,Map<String,Object> position,Boolean setup,Integer pageSize){
        if(!DTO_TestRunner.validRemoteJob(run.RemoteJobId__c)||!DTO_TestRunner.validCredential(run.CredentialSnapshot__c))
            throw error('Identificador de execução inválido.');
        String kind=DTO_ConnectionController.verifiedOrgKind(run.CredentialSnapshot__c,run.OrgIdSnapshot__c);
        if(kind!='sandbox'&&kind!='Developer Edition')throw error('Tipo de target não autorizado.');
        List<Object> summaries=detailQuery(run,
            'SELECT Id, Status, MethodsEnqueued, MethodsCompleted, MethodsFailed, ClassesEnqueued, ClassesCompleted, StartTime, EndTime FROM ApexTestRunResult WHERE AsyncApexJobId = \''
            +run.RemoteJobId__c+'\' LIMIT 2');
        if(summaries.size()!=1)throw error('Resumo remoto não encontrado ou ambíguo.');
        Map<String,Object> summary=(Map<String,Object>)summaries[0];
        String resultId=(String)summary.get('Id'),status=(String)summary.get('Status');
        if(!safeRemoteId(resultId)||(!String.isBlank(run.RunResultId__c)&&Id.valueOf(run.RunResultId__c)!=Id.valueOf(resultId))||
            !(new Set<String>{'Completed','Failed','Aborted'}).contains(status))throw error('Resultado remoto não encerrado ou identidade divergente.');
        String q='SELECT Id, ApexClassId, MethodName, Outcome, IsTestSetup FROM ApexTestResult WHERE AsyncApexJobId = \''
            +run.RemoteJobId__c+'\' AND IsTestSetup = '+(setup?'true':'false');
        String lastId=(String)position.get('lastId'),lastClass=(String)position.get('lastClass'),lastMethod=(String)position.get('lastMethod');
        if(!String.isBlank(lastId)){
            if(!safeRemoteId(lastId))throw error('Cursor remoto inválido.');
            if(setup)q+=' AND Id > \''+lastId+'\'';
            else{
                if(!safeRemoteId(lastClass)||String.isBlank(lastMethod)||lastMethod.length()>255)throw error('Cursor remoto inválido.');
                String method=String.escapeSingleQuotes(lastMethod);
                q+=' AND (ApexClassId > \''+lastClass+'\' OR (ApexClassId = \''+lastClass+'\' AND (MethodName > \''+method+'\' OR (MethodName = \''+method+'\' AND Id > \''+lastId+'\'))))';
            }
        }
        q+=(setup?' ORDER BY Id LIMIT ':' ORDER BY ApexClassId, MethodName, Id LIMIT ')+String.valueOf(pageSize+1);
        List<Object> rows=detailQuery(run,q,pageSize+1);
        List<Object> kept=new List<Object>();
        Set<String> ids=new Set<String>();
        for(Integer i=0;i<rows.size()&&i<pageSize;i++){
            Map<String,Object> row=(Map<String,Object>)rows[i];
            String id=(String)row.get('Id');
            if(!safeRemoteId(id)||id==lastId||ids.contains(id)||row.get('IsTestSetup')!=setup)throw error('Página remota inválida.');
            ids.add(id);kept.add(row);
        }
        return new Map<String,Object>{'items'=>kept,'more'=>rows.size()==pageSize+1,'summary'=>summary};
    }

    // Live target coverage, deliberately not attributed to a historical execution.
    @AuraEnabled
    public static Map<String,Object> coveragePage(Id branchId,Id targetId,String afterId) {
        authorize();
        verifyBranch(branchId);
        return coverageForVisibleTarget(targetId,afterId,50);
    }
    // The global coverage tab has no execution or Branch context. This is target-only read access:
    // active target USER_MODE, DTO_Operate, authenticated principal and verified sandbox identity.
    @AuraEnabled
    public static Map<String,Object> appCurrentCoveragePage(Id targetId,String afterId){
        authorize();
        return coverageForVisibleTarget(targetId,afterId,200);
    }
    private static Map<String,Object> coverageForVisibleTarget(Id targetId,String afterId,Integer pageSize){
        if(targetId==null||targetId.getSObjectType()!=DTO_TestTarget__c.SObjectType)throw error('Selecione um target válido.');
        DTO_TestTarget__c target=loadTarget(targetId);
        if(target.Organization__r==null || !DTO_TestRunner.validCredential(target.NamedCredential__c))
            throw error('Target não configurado.');
        try {
            String orgId=DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c);
            return readCoverageSized(target.NamedCredential__c,orgId,afterId,pageSize);
        } catch(AuraHandledException e) {throw e;}
        catch(DTO_ConnectionController.ConnectionException e){throw error(e.getMessage());}
        catch(Exception e){throw error('Cobertura indisponível. Verifique a Tooling API e o acesso do usuário de integração.');}
    }
    @TestVisible private static Map<String,Object> readCoverage(String credential,String orgId,String afterId) {
        return readCoverageSized(credential,orgId,afterId,50);
    }
    @TestVisible private static Map<String,Object> readCoverageSized(String credential,String orgId,String afterId,Integer pageSize){
        if(pageSize!=50&&pageSize!=200)throw error('Tamanho de página inválido.');
        if(!String.isBlank(afterId)&&!safeRemoteId(afterId)) throw error('Cursor de cobertura inválido.');
        String kind=DTO_ConnectionController.verifiedOrgKind(credential,orgId);
        if(kind!='sandbox'&&kind!='Developer Edition') throw error('Tipo de target não autorizado.');
        DTO_TestExecution__c context=new DTO_TestExecution__c(CredentialSnapshot__c=credential);
        String soql='SELECT Id, ApexClassOrTriggerId, ApexClassOrTrigger.Name, NumLinesCovered, NumLinesUncovered FROM ApexCodeCoverageAggregate';
        if(!String.isBlank(afterId)) soql+=' WHERE Id > \''+afterId+'\'';
        List<Object> rows=detailQuery(context,soql+' ORDER BY Id LIMIT '+String.valueOf(pageSize+1));
        if(rows.size()>pageSize+1) throw error('Página de cobertura inválida.');
        List<Map<String,Object>> items=new List<Map<String,Object>>();
        Set<String> seen=new Set<String>();
        String cursor;
        for(Integer i=0;i<rows.size()&&i<pageSize;i++){
            Map<String,Object> row=(Map<String,Object>)rows[i];
            String rowId=(String)row.get('Id'),componentId=(String)row.get('ApexClassOrTriggerId');
            if(!safeRemoteId(rowId)||rowId==afterId||seen.contains(rowId)||!safeRemoteId(componentId))
                throw error('Registro de cobertura inválido.');
            seen.add(rowId);cursor=rowId;
            Map<String,Object> component=(Map<String,Object>)row.get('ApexClassOrTrigger');
            String name=component==null?null:(String)component.get('Name');
            Decimal covered=coverageCount(row.get('NumLinesCovered'));
            Decimal uncovered=coverageCount(row.get('NumLinesUncovered'));
            Decimal total=covered+uncovered;
            Decimal percent=total==0?null:(100*covered/total).setScale(2);
            items.add(new Map<String,Object>{'id'=>rowId,'componentId'=>componentId,'name'=>name,
                'kind'=>componentId.startsWith('01p')?'Apex Class':componentId.startsWith('01q')?'Apex Trigger':'Apex',
                'covered'=>covered,'uncovered'=>uncovered,'total'=>total,'percent'=>percent});
        }
        return new Map<String,Object>{'items'=>items,'nextCursor'=>rows.size()==pageSize+1?cursor:null,
            'source'=>'ApexCodeCoverageAggregate','capturedAt'=>System.now()};
    }
    private static Decimal coverageCount(Object value){
        if(value==null)throw error('Contagem de cobertura indisponível.');
        Decimal count=Decimal.valueOf(String.valueOf(value));
        if(count<0||count>999999999||count!=count.setScale(0))throw error('Contagem de cobertura inválida.');
        return count;
    }

    public static Map<String,Object> remoteCoverageForArchive(DTO_TestExecution__c run,String cursor) {
        return coverageForTarget(run,loadTarget(run.Target__c),cursor);
    }
    @TestVisible private static Map<String,Object> coverageForTarget(DTO_TestExecution__c run,DTO_TestTarget__c target,String cursor){
        if(target.Organization__r==null || target.NamedCredential__c!=run.CredentialSnapshot__c ||
            DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c)!=run.OrgIdSnapshot__c)
            throw error('Configuração do target alterada.');
        return readCoverage(run.CredentialSnapshot__c,run.OrgIdSnapshot__c,cursor);
    }
    @AuraEnabled
    public static Map<String,Object> snapshotManagement(Id branchId,Id executionId){
        DTO_TestExecution__c run=historyDetail(branchId,executionId,true);
        try{Map<String,Object> result=DTO_CoverageArchive.management(run);result.put('canManageRetention',DTO_ConnectionController.canAdminister()&&run.OwnerId==UserInfo.getUserId());return result;}
        catch(Exception e){throw error('Não foi possível consultar a gestão dos snapshots.');}
    }
    // Bounded inventory for already visible, actor-owned terminal executions; no file IDs or manifest contents.
    @AuraEnabled
    public static List<Map<String,Object>> settingsInventory(List<Id> executionIds){
        authorize();
        if(executionIds==null||executionIds.isEmpty()||executionIds.size()>5)throw error('Selecione até cinco execuções.');
        Set<Id> selected=new Set<Id>(executionIds);
        if(selected.size()!=executionIds.size())throw error('Seleção inválida.');
        for(Id id:selected)if(id==null||id.getSObjectType()!=DTO_TestExecution__c.SObjectType)throw error('Seleção inválida.');
        try{
            Id actor=UserInfo.getUserId();
            Set<String> terminal=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
            List<DTO_TestExecution__c> visible=[SELECT Id,Branch__c FROM DTO_TestExecution__c WHERE Id IN :selected
                AND OwnerId=:actor AND State__c IN :terminal WITH USER_MODE];
            Set<Id> branchIds=new Set<Id>();
            for(DTO_TestExecution__c row:visible)if(row.Branch__c!=null)branchIds.add(row.Branch__c);
            Set<Id> allowedBranches=DTO_AccessPolicy.visibleBranches(branchIds),allowedIds=new Set<Id>();
            for(DTO_TestExecution__c row:visible)if(allowedBranches.contains(row.Branch__c))allowedIds.add(row.Id);
            List<DTO_TestExecution__c> internal=[SELECT Id,Branch__c,State__c,MethodsCompleted__c,RetentionDays__c,CreatedDate,CompletedAt__c,SnapshotManifest__c,CoverageManifest__c
                FROM DTO_TestExecution__c WHERE Id IN :allowedIds AND OwnerId=:actor AND Branch__c IN :allowedBranches AND State__c IN :terminal WITH SYSTEM_MODE];
            List<Map<String,Object>> items=new List<Map<String,Object>>();
            for(DTO_TestExecution__c run:internal)items.add(inventoryRow(run));
            return items;
        }catch(Exception e){throw error('Inventário indisponível. Verifique o acesso às execuções.');}
    }
    @TestVisible private static Map<String,Object> inventoryRow(DTO_TestExecution__c run){
        try{
            Map<String,Object> info=DTO_CoverageArchive.management(run);
            Map<String,Object> methodInfo=DTO_ResultArchive.status(run);
            return new Map<String,Object>{'id'=>run.Id,'coverageState'=>info.get('state'),'methodState'=>methodInfo.get('state'),
                'fileCount'=>info.get('fileCount'),'visibleFiles'=>info.get('visibleFiles'),'visibleBytes'=>info.get('visibleBytes'),
                'sizeComplete'=>info.get('sizeComplete'),'retention'=>info.get('retention'),'available'=>true};
        }catch(Exception e){return new Map<String,Object>{'id'=>run.Id,'available'=>false};}
    }

    @AuraEnabled
    public static Map<String,Object> captureCoverage(Id branchId,Id executionId){
        DTO_TestExecution__c run=getDetailRun(branchId,executionId);
        try{
            Map<String,Object> result=DTO_CoverageArchive.begin(run.Id);
            if(result.get('state')=='Collecting')DTO_Recovery.ensureWatchdog();
            return result;
        }catch(Exception e){throw error('Não foi possível solicitar a captura de cobertura.');}
    }
    @AuraEnabled
    public static Map<String,Object> historicalCoveragePage(Id branchId,Id executionId,String afterId){
        DTO_TestExecution__c run=historyDetail(branchId,executionId,true);
        try{return DTO_CoverageArchive.readPage(run,afterId);}
        catch(Exception e){throw error('Snapshot de cobertura indisponível ou integridade não confirmada.');}
    }
    @AuraEnabled
    public static Map<String,Object> saveRetention(Id branchId,Id executionId,Integer days){
        DTO_TestExecution__c run=getDetailRun(branchId,executionId);
        if(!DTO_ConnectionController.canAdminister())throw error('Apenas DTO Admin pode alterar retenção.');
        try{return DTO_CoverageArchive.setRetentionForBranch(run.Id,branchId,days);}
        catch(Exception e){throw error('Não foi possível salvar a política de revisão de retenção.');}
    }

    @AuraEnabled
    public static Map<String,Object> compareExecutions(Id branchId,Id preId,Id postId){
        List<DTO_TestExecution__c> pair=loadComparisonPair(branchId,preId,postId);
        return summarizePair(pair[0],pair[1]);
    }
    @AuraEnabled
    public static Map<String,Object> compareMethodIndex(Id branchId,Id preId,Id postId,String side,Integer offset){
        return indexForPair(loadComparisonPair(branchId,preId,postId),side,offset);
    }
    @TestVisible private static Map<String,Object> indexForPair(List<DTO_TestExecution__c> pair,String side,Integer offset){
        if(side!='Pre'&&side!='Post')throw error('Lado inválido.');
        try{
            if(!DTO_ResultArchive.isComplete(pair[0])||!DTO_ResultArchive.isComplete(pair[1]))
                throw error('Arquive os dois resultados antes de comparar métodos.');
            return DTO_ResultArchive.methodIndex(side=='Pre'?pair[0]:pair[1],offset);
        }catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Snapshot indisponível, incompleto ou integridade não confirmada.');}
    }
    private static List<DTO_TestExecution__c> loadComparisonPair(Id branchId,Id preId,Id postId){
        authorize();
        verifyBranch(branchId);
        if(!canReadRegression())throw error('Atribua DTO Test Regression para comparar execuções.');
        if(preId==null||postId==null||preId==postId)throw error('Selecione duas execuções distintas.');
        DTO_SharedHistory.requireComparisonFields();
        DTO_TestExecution__c pre=DTO_SharedHistory.detail(branchId,preId,true),post=DTO_SharedHistory.detail(branchId,postId,true);
        validatePair(pre,post);
        return new List<DTO_TestExecution__c>{pre,post};
    }
    @TestVisible private static List<DTO_TestExecution__c> readComparisonPair(Id branchId,Id preId,Id postId){
        if(!canReadRegression())throw error('Atribua DTO Test Admin para comparar execuções.');
        if(preId==null||postId==null||preId==postId)throw error('Selecione duas execuções distintas.');
        // Verify user-mode access to all displayed summary fields, before reading internal identity snapshots.
        Id actor=UserInfo.getUserId();
        Set<Id> selectedIds=new Set<Id>{preId,postId};
        List<DTO_TestExecution__c> visible=[
            SELECT Id,Name,Target__c,State__c,ClassName__c,TestLevel__c,ExecutionPhase__c,
                MethodsCompleted__c,MethodsEnqueued__c,MethodsFailed__c,CompletedAt__c,CreatedDate,CollectCoverage__c
            FROM DTO_TestExecution__c WHERE Id IN :selectedIds AND Branch__c=:branchId AND OwnerId=:actor WITH USER_MODE
        ];
        if(visible.size()!=2)throw error('Execuções indisponíveis.');
        DTO_TestExecution__c pre=readDetailRun(branchId,preId),post=readDetailRun(branchId,postId);
        validatePair(pre,post);
        return new List<DTO_TestExecution__c>{pre,post};
    }
    @TestVisible private static void validatePair(DTO_TestExecution__c pre,DTO_TestExecution__c post){
        if(pre.ExecutionPhase__c!='Pre-Deployment'||post.ExecutionPhase__c!='Post-Deployment')
            throw error('Selecione as fases Pre-Deployment e Post-Deployment.');
        Set<String> finished=new Set<String>{'Passed','Failed'};
        if(!finished.contains(pre.State__c)||!finished.contains(post.State__c)||
            !safeRemoteId(pre.RemoteJobId__c)||!safeRemoteId(post.RemoteJobId__c)||
            pre.RemoteJobId__c==post.RemoteJobId__c)
            throw error('Selecione dois jobs concluídos e distintos.');
        if(pre.Target__c==null||pre.Target__c!=post.Target__c||String.isBlank(pre.OrgIdSnapshot__c)||
            pre.OrgIdSnapshot__c!=post.OrgIdSnapshot__c)
            throw error('As execuções devem pertencer ao mesmo target e Org ID.');
        if(pre.TestLevel__c!=post.TestLevel__c||
            (pre.TestLevel__c!='RunLocalTests'&&pre.TestLevel__c!='RunSpecifiedTests')||
            (pre.TestLevel__c=='RunSpecifiedTests'&&(String.isBlank(pre.ClassName__c)||pre.ClassName__c!=post.ClassName__c)))
            throw error('Os escopos de teste devem ser equivalentes.');
        if(pre.CompletedAt__c==null||post.CreatedDate==null||post.CompletedAt__c==null||
            pre.CompletedAt__c>post.CreatedDate||post.CompletedAt__c<post.CreatedDate)
            throw error('A execução Pre deve terminar antes da solicitação Post.');
        for(DTO_TestExecution__c run:new List<DTO_TestExecution__c>{pre,post}){
            if(run.MethodsCompleted__c==null||run.MethodsEnqueued__c==null||run.MethodsFailed__c==null||
                run.MethodsCompleted__c<=0||run.MethodsCompleted__c!=run.MethodsEnqueued__c||
                run.MethodsFailed__c<0||run.MethodsFailed__c>run.MethodsCompleted__c)
                throw error('Contagens incompletas ou inconsistentes; comparação indisponível.');
        }
    }
    @TestVisible private static Map<String,Object> summarizePair(DTO_TestExecution__c pre,DTO_TestExecution__c post){
        Map<String,Object> before=compareSummary(pre),after=compareSummary(post);
        return new Map<String,Object>{'pre'=>before,'post'=>after,
            'methodsDelta'=>post.MethodsCompleted__c-pre.MethodsCompleted__c,
            'failuresDelta'=>post.MethodsFailed__c-pre.MethodsFailed__c,
            'sameMethodCount'=>pre.MethodsCompleted__c==post.MethodsCompleted__c};
    }
    private static Map<String,Object> compareSummary(DTO_TestExecution__c run){
        Map<String,Object> result=new Map<String,Object>{'name'=>run.Name,'state'=>run.State__c,
            'level'=>run.TestLevel__c,'className'=>run.ClassName__c,'completed'=>run.MethodsCompleted__c,
            'failed'=>run.MethodsFailed__c,'createdAt'=>run.CreatedDate,'completedAt'=>run.CompletedAt__c,
            'coverageRequested'=>run.CollectCoverage__c,'archiveState'=>'Unavailable'};
        try{
            result.put('archiveState',DTO_ResultArchive.status(run).get('state'));
            if(DTO_ResultArchive.isComplete(run)){
                Map<String,Object> page=DTO_ResultArchive.readPage(run,null);
                result.put('remoteStart',page.get('startTime'));result.put('remoteEnd',page.get('endTime'));
                result.put('classesCompleted',page.get('classesCompleted'));
            }
        }catch(Exception e){result.put('archiveState','Unavailable');}
        try{result.put('coverage',DTO_CoverageArchive.comparisonInfo(run));}
        catch(Exception e){result.put('coverage',new Map<String,Object>{'state'=>'Unavailable'});}
        return result;
    }

    @AuraEnabled
    public static Map<String,Object> compareCoverageIndex(Id branchId,Id preId,Id postId,String side,Integer offset){
        return coverageIndexForPair(loadComparisonPair(branchId,preId,postId),side,offset);
    }
    @TestVisible private static Map<String,Object> coverageIndexForPair(List<DTO_TestExecution__c> pair,String side,Integer offset){
        if(side!='Pre'&&side!='Post')throw error('Lado inválido.');
        try{
            if(DTO_CoverageArchive.comparisonInfo(pair[0]).get('state')!='Complete'||
                DTO_CoverageArchive.comparisonInfo(pair[1]).get('state')!='Complete')
                throw error('Capture a cobertura dos dois resultados antes de comparar.');
            return DTO_CoverageArchive.componentIndex(side=='Pre'?pair[0]:pair[1],offset);
        }catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Snapshot de cobertura indisponível ou integridade não confirmada.');}
    }
    @AuraEnabled
    public static Map<String,Object> deploymentCandidates(Id branchId,Id preId,Id postId){
        List<DTO_TestExecution__c> pair=loadComparisonPair(branchId,preId,postId);
        try{return DTO_DeploymentEvidence.candidates(pair[0],pair[1]);}
        catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Não foi possível ler Metadata Logs. Verifique acesso ao Flosum.');}
    }
    @AuraEnabled
    public static Map<String,Object> associateDeployment(Id branchId,Id preId,Id postId,Id logId){
        List<DTO_TestExecution__c> pair=loadComparisonPair(branchId,preId,postId);
        DTO_AccessPolicy.requireExecution(branchId,postId,true);
        try{return DTO_DeploymentEvidence.associate(pair[0],pair[1],logId);}
        catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Não foi possível confirmar a associação ao deployment.');}
    }

    @AuraEnabled
    public static Map<String,Object> dashboardPage(Id branchId,Boolean allBranches,Integer days,Id afterId,Datetime asOf){
        authorize();
        verifyBranch(branchId);
        if(!canReadRegression())throw error('Atribua DTO Test Admin para acessar o dashboard.');
        try{return DTO_DashboardService.readPage(branchId,allBranches,days,afterId,asOf);}
        catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Não foi possível consultar os indicadores. Verifique o acesso aos registros.');}
    }
    // Global app history: native Branch access; own active runs and shared terminal results.
    @AuraEnabled
    public static Map<String,Object> appHistoryPage(Integer days,Id afterId,Datetime asOf){
        authorize();
        try{return DTO_DashboardService.readPage(null,true,days,afterId,asOf);}
        catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Não foi possível consultar o histórico. Verifique as permissões DTO e o acesso aos registros.');}
    }
    // I4: scoped detail projection; no credentials, file IDs or raw manifests are returned.
    @AuraEnabled
    public static Map<String,Object> appDetailSummary(Id branchId,Id executionId){
        authorize();
        verifyBranch(branchId);
        if(executionId==null)throw error('Execução indisponível.');
        DTO_TestExecution__c internal=DTO_SharedHistory.detail(branchId,executionId,false);
        DTO_TestExecution__c row=DTO_SharedHistory.summary(branchId,executionId);
        Boolean owner=internal.OwnerId==UserInfo.getUserId();
        Map<String,Object> result=panelProjection(row,internal,canReadRegression());
        result.put('isOwner',owner);
        try{result.put('legacyPending',DTO_SharedArchive.pending(internal.SnapshotManifest__c)+DTO_SharedArchive.pending(internal.CoverageManifest__c));}catch(Exception ignored){result.put('legacyPending',0);}
        if(Flosum__Branch__c.Name.getDescribe().isAccessible()){
            List<Flosum__Branch__c> branches=[SELECT Name FROM Flosum__Branch__c WHERE Id=:branchId WITH USER_MODE LIMIT 1];
            if(!branches.isEmpty())result.put('branchName',branches[0].Name);
        }
        if(DTO_TestExecution__c.RemoteJobId__c.getDescribe().isAccessible())result.put('remoteJobId',internal.RemoteJobId__c);
        String requester=DTO_SharedHistory.requesterName(row);
        if(requester!=null)result.put('requesterName',requester);
        if(result.get('methodState')=='Complete'){
            try{
                DTO_TestExecution__c run=internal;
                Map<String,Object> page=DTO_ResultArchive.readPage(run,null);
                result.put('classesCompleted',page.get('classesCompleted'));
                result.put('classesEnqueued',page.get('classesEnqueued'));
                result.put('remoteStart',page.get('startTime'));
                result.put('remoteEnd',page.get('endTime'));
                result.put('remoteDurationMs',remoteDuration(page.get('startTime'),page.get('endTime')));
                result.put('timingSource','Archive');
            }catch(Exception ignored){result.put('timingSource','Unavailable');}
        }
        return result;
    }
    @AuraEnabled
    public static Map<String,Object> migrateHistoricalArchive(Id branchId,Id executionId){
        try{return DTO_SharedArchive.migrate(branchId,executionId);}
        catch(Exception e){throw error('Migração indisponível. Apenas o solicitante com acesso à Branch pode disponibilizar arquivos íntegros; tente novamente após verificar acesso e armazenamento.');}
    }
    @AuraEnabled
    public static Map<String,Object> appMethodIndex(Id branchId,Id executionId,Integer offset){
        DTO_TestExecution__c run=historyDetail(branchId,executionId,true);
        try{return DTO_ResultArchive.methodIndex(run,offset);}
        catch(Exception e){throw error('Índice de métodos indisponível ou integridade não confirmada.');}
    }
    @AuraEnabled
    public static Map<String,Object> appMethodDetail(Id branchId,Id executionId,String cursor,String resultId){
        DTO_TestExecution__c run=historyDetail(branchId,executionId,true);
        if(String.isBlank(resultId)||resultId.length()>80||(cursor!=null&&cursor.length()>80))throw error('Método indisponível.');
        try{
            Map<String,Object> page=DTO_ResultArchive.readPage(run,cursor);
            Map<String,Object> selected;
            for(Object item:(List<Object>)page.get('items')){
                Map<String,Object> row=(Map<String,Object>)item;
                if(resultId.equals((String)row.get('id'))){
                    if(selected!=null)throw error('Método indisponível.');
                    selected=row;
                }
            }
            if(selected==null)throw error('Método indisponível.');
            return new Map<String,Object>{'id'=>selected.get('id'),'message'=>selected.get('message'),'stackTrace'=>selected.get('stackTrace')};
        }catch(Exception e){throw error('Método indisponível ou integridade não confirmada.');}
    }
    @AuraEnabled
    public static Map<String,Object> appCoverageIndex(Id branchId,Id executionId,Integer offset){
        DTO_TestExecution__c run=historyDetail(branchId,executionId,true);
        try{return DTO_CoverageArchive.componentIndex(run,offset);}
        catch(Exception e){throw error('Índice de cobertura indisponível ou integridade não confirmada.');}
    }
}
