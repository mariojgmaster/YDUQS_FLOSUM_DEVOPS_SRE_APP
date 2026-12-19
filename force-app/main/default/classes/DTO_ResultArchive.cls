public with sharing class DTO_ResultArchive implements Queueable, Database.AllowsCallouts {
    private static final Integer MAX_PAGES=200;
    @TestVisible private static Integer pageBudget(Map<String,Object> m){
        return m.get('batchLimit')==null?4:Math.max(1,Math.min(4,n(m.get('batchLimit'))));
    }
    private static final Integer MAX_PAGE_BYTES=2000000;
    private static final Integer MAX_EVIDENCE_ROWS=20000;
    private Id executionId;
    private Id branchId;
    private String lease;
    private class ArchiveException extends Exception {}
    private DTO_ResultArchive(Id executionId,Id branchId,String lease){
        this.executionId=executionId;this.branchId=branchId;this.lease=lease;
    }
    private static void enqueue(DTO_TestExecution__c run,Map<String,Object> m){
        String token=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        Integer delay=Math.min(8,n(m.get('recoveryAttempts')));
        Id jobId=delay>0&&!Test.isRunningTest()?System.enqueueJob(new DTO_ResultArchive(run.Id,run.Branch__c,token),delay):System.enqueueJob(new DTO_ResultArchive(run.Id,run.Branch__c,token));
        m.put('lease',token);
        m.put('job',jobId==null?null:String.valueOf(jobId));
    }
    @TestVisible private static Boolean ownsLease(Map<String,Object> m,String token){
        return state(m)=='Collecting'&&!String.isBlank(token)&&same((String)m.get('lease'),token);
    }

    private static Map<String,Object> manifest(DTO_TestExecution__c run){
        if(String.isBlank(run.SnapshotManifest__c)) return new Map<String,Object>{
            'schema'=>1,'state'=>'NotArchived','pages'=>new List<Object>(),'count'=>0
        };
        Map<String,Object> m=(Map<String,Object>)JSON.deserializeUntyped(run.SnapshotManifest__c);
        if(n(m.get('schema'))!=1 || !(m.get('pages') instanceof List<Object>)) throw new ArchiveException('Manifesto inválido.');
        return m;
    }
    private static Integer n(Object value){return value==null?0:Integer.valueOf(String.valueOf(value));}
    private static List<Object> pages(Map<String,Object> m){return (List<Object>)m.get('pages');}
    private static String state(Map<String,Object> m){return (String)m.get('state');}
    private static Boolean same(String a,String b){return a==null?b==null:a.equals(b);}
    private static String sha(Blob data){return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',data));}
    private static DTO_TestExecution__c owned(Id id,Boolean lockRow){
        Id actor=UserInfo.getUserId();
        String q='SELECT Id, OwnerId, Branch__c, State__c, RemoteJobId__c, MethodsCompleted__c, MethodsEnqueued__c, MethodsFailed__c, Message__c, MonitorData__c, CollectCoverage__c, SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:id AND OwnerId=:actor';
        if(lockRow) q+=' FOR UPDATE';
        List<DTO_TestExecution__c> rows=Database.query(q,AccessLevel.SYSTEM_MODE);
        if(rows.isEmpty()) throw new ArchiveException('Execução indisponível.');
        return rows[0];
    }
    private static Map<String,Object> evidence(Map<String,Object> m,String key){
        if(!(m.get(key) instanceof Map<String,Object>))m.put(key,DTO_ResultReconciler.emptyEvidence());
        return (Map<String,Object>)m.get(key);
    }
    private static Boolean v2(Map<String,Object> m){return n(m.get('reconciliationVersion'))==2;}
    private static String phase(Map<String,Object> m){return m.get('phase')==null?'archive':(String)m.get('phase');}
    private static Object planned(DTO_TestExecution__c run,Map<String,Object> m){
        if(!v2(m))return run.MethodsCompleted__c;
        Object raw=m.get('planned');
        return raw==null?run.getPopulatedFieldsAsMap().get('MethodsEnqueued__c'):raw;
    }
    private static void upgrade(DTO_TestExecution__c run,Map<String,Object> m){
        if(v2(m))return;
        m.put('reconciliationVersion',2);
        m.put('planned',run.getPopulatedFieldsAsMap().get('MethodsEnqueued__c'));
        m.put('originalCompleted',run.MethodsCompleted__c);
        m.put('originalFailed',run.getPopulatedFieldsAsMap().get('MethodsFailed__c'));
        // A paused v1 archive retains its existing rows, files and cursor.
        // Re-read their verified bytes if no streaming fingerprint exists yet.
        m.put('localAuditedPages',0);
        if(!pages(m).isEmpty()&&m.get('cursor')==null)m.put('phase','localAudit');
        else m.put('phase','archive');
    }
    public static Map<String,Object> status(DTO_TestExecution__c run){
        Map<String,Object> m=manifest(run);
        Map<String,Object> decision=m.get('decision')==null?new Map<String,Object>():(Map<String,Object>)m.get('decision');
        return new Map<String,Object>{'state'=>state(m),'count'=>n(m.get('count')),
            'pages'=>pages(m).size(),'expected'=>planned(run,m),'message'=>m.get('message'),
            'phase'=>phase(m),'workers'=>n(m.get('workerCount')),'workerElapsedMs'=>m.get('workerElapsedMs'),'lastWorkerMs'=>m.get('lastWorkerMs'),'lastWorkerAt'=>m.get('lastWorkerAt'),'reason'=>decision.get('reason'),'setupFailed'=>decision.get('setupFailed'),
            'setupCount'=>decision.get('setupCount'),'duplicates'=>decision.get('duplicates'),'observedClasses'=>decision.get('observedClasses'),
            'remoteCompleted'=>m.get('originalCompleted'),'remoteFailed'=>m.get('originalFailed'),
            'lastErrorCode'=>m.get('lastErrorCode'),'recoverable'=>DTO_TestRunner.validRemoteJob((String)run.getPopulatedFieldsAsMap().get('RemoteJobId__c'))&&needsRecovery(run)};
    }
    public static Boolean isComplete(DTO_TestExecution__c run){return state(manifest(run))=='Complete';}
    public static Map<String,Object> begin(Id id){return begin(id,false);}
    public static Map<String,Object> begin(Id id,Boolean autoCoverage){return start(id,autoCoverage,false);}
    private static Map<String,Object> start(Id id,Boolean autoCoverage,Boolean automaticRecovery){
        DTO_TestExecution__c run=owned(id,true);
        Map<String,Object> m=manifest(run);
        if(state(m)=='Complete'||(state(m)=='Incomplete'&&v2(m))) return status(run);
        if(state(m)=='Collecting'){
            String job=(String)m.get('job');
            if(!String.isBlank(job)){
                List<AsyncApexJob> jobs=[SELECT Status FROM AsyncApexJob WHERE Id=:job WITH SYSTEM_MODE LIMIT 1];
                if(!jobs.isEmpty() && isRunningJob(jobs[0].Status)) return status(run);
            }
        }
        if(!(new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'}).contains(run.State__c)||
            !DTO_TestRunner.validRemoteJob(run.RemoteJobId__c)) throw new ArchiveException('Resultado remoto não confirmado.');
        upgrade(run,m);
        if(autoCoverage==true)m.put('autoCoverage',true);
        m.put('recoveryAttempts',automaticRecovery?n(m.get('recoveryAttempts'))+1:0);
        enqueue(run,m);
        m.put('state','Collecting');m.put('message','Coleta solicitada.');
        save(run,m);
        return status(run);
    }
    public static Boolean needsRecovery(DTO_TestExecution__c run){
        Map<String,Object> m=manifest(run);
        return state(m)=='NotArchived'||state(m)=='Collecting'||
            (state(m)=='Incomplete'&&!v2(m))||(state(m)=='Paused'&&n(m.get('recoveryAttempts'))<3);
    }
    public static Boolean recover(Id id,Boolean manual){
        DTO_TestExecution__c run=owned(id,true);
        Map<String,Object> m=manifest(run);
        if(state(m)=='Complete'||(state(m)=='Incomplete'&&v2(m)))return false;
        if(state(m)=='Collecting'&&DTO_Recovery.jobActive((String)m.get('job')))return false;
        if(!manual&&n(m.get('recoveryAttempts'))>=3){
            if(state(m)=='Collecting'){
                m.put('state','Paused');m.put('lease',null);m.put('job',null);
                m.put('message','Recuperação automática esgotada. Retome manualmente.');save(run,m);
            }
            return false;
        }
        return start(id,true,!manual).get('state')=='Collecting';
    }
    @TestVisible private static Boolean isRunningJob(String status){
        Set<String> activeJobs=new Set<String>{'Holding','Queued','Preparing','Processing'};
        return activeJobs.contains(status);
    }
    // A LimitException cannot be caught in the worker. The independent
    // finalizer can recover the same checkpoint without restarting remote tests.
    public class ArchiveFinalizer implements System.Finalizer {
        private Id id;private String token;
        public ArchiveFinalizer(Id id,String token){this.id=id;this.token=token;}
        public void execute(System.FinalizerContext context){
            if(String.valueOf(context.getResult())=='SUCCESS')return;
            DTO_TestExecution__c run=owned(id,true);
            Map<String,Object> m=manifest(run);
            if(!ownsLease(m,token))return;
            m.put('state','Paused');m.put('lease',null);m.put('job',null);
            m.put('batchLimit',1);m.put('lastErrorCode','WORKER_LIMIT_OR_FAILURE');m.put('lastErrorAt',System.now());
            m.put('message','Worker interrompido; checkpoint preservado.');
            save(run,m);
            retryCheckpoint(id);
        }
    }
    private static void retryCheckpoint(Id id){
        if(Test.isRunningTest())return;
        DTO_Recovery.ensureWatchdog();
        if(Limits.getQueueableJobs()>=Limits.getLimitQueueableJobs()||
            (System.isQueueable()&&AsyncInfo.hasMaxStackDepth()&&AsyncInfo.getCurrentQueueableStackDepth()>=AsyncInfo.getMaximumQueueableStackDepth()))return;
        Savepoint retryPoint=Database.setSavepoint();
        try{DTO_TestExecution__c run=owned(id,true);DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);recover(id,false);}
        catch(Exception e){Database.rollback(retryPoint);}
    }
    public void execute(QueueableContext context){
        Savepoint sp;
        Long workerStarted=System.now().getTime();
        if(!Test.isRunningTest())System.attachFinalizer(new ArchiveFinalizer(executionId,lease));
        try{
            DTO_TestExecution__c run=DTO_ExecutionController.getDetailRun(branchId,executionId);
            Map<String,Object> m=manifest(run);
            if(!ownsLease(m,lease)) return;
            upgrade(run,m);
            String cursor=(String)m.get('cursor'),stage=phase(m);
            Map<String,Object> page;
            List<Map<String,Object>> batch;
            // Remote GETs always precede any DML. Local audit reads a single
            // immutable page, never all messages/stack traces into the heap.
            if(stage=='archive')batch=DTO_ExecutionController.remoteDetailsBatch(run,cursor,Math.min(pageBudget(m),MAX_PAGES-pages(m).size()));
            else if(stage=='localAudit'){
                Integer ordinal=n(m.get('localAuditedPages'));
                if(ordinal<pages(m).size())page=readStoredPage(run,m,ordinal);
            }else if(stage=='methodsAudit'||stage=='setupAudit'){
                String key=stage=='setupAudit'?'setupEvidence':'remoteEvidence';
                page=DTO_ExecutionController.evidenceForArchive(run,evidence(m,key),stage=='setupAudit',pageBudget(m)==1?200:600);
            }else throw new ArchiveException('ARCHIVE_PHASE_INVALID');
            DTO_TestExecution__c current=owned(executionId,true);
            m=manifest(current);
            if(!ownsLease(m,lease)||!same((String)m.get('cursor'),cursor)) return;
            upgrade(current,m);
            if(stage!=phase(m))return;
            sp=Database.setSavepoint();
            if(stage=='archive'){
                appendBatch(current,m,batch,cursor);
            }
            else if(stage=='localAudit'){
                if(page!=null){
                    addStoredEvidence(m,(List<Object>)page.get('items'));
                    m.put('localAuditedPages',n(m.get('localAuditedPages'))+1);
                }
                if(n(m.get('localAuditedPages'))>=pages(m).size())m.put('phase','methodsAudit');
                m.put('message','Verificando integridade das páginas existentes.');
            }else consumeEvidence(current,m,page,stage=='setupAudit');
            m.put('workerCount',n(m.get('workerCount'))+1);
            Long workerMs=System.now().getTime()-workerStarted;
            m.put('lastWorkerMs',workerMs);
            m.put('workerElapsedMs',(m.get('workerElapsedMs')==null?0L:Decimal.valueOf(String.valueOf(m.get('workerElapsedMs'))).longValue())+workerMs);
            m.put('lastWorkerAt',System.now());
            m.put('recoveryAttempts',0);m.remove('lastErrorCode');
            if(state(m)=='Collecting'){
                if(Test.isRunningTest() || (AsyncInfo.hasMaxStackDepth() && AsyncInfo.getCurrentQueueableStackDepth()>=AsyncInfo.getMaximumQueueableStackDepth())){
                    m.put('state','Paused');m.put('job',null);m.put('lease',null);
                    m.put('message','Checkpoint salvo; aguardando continuação da coleta.');
                }else enqueue(current,m);
            }
            save(current,m);
            if(state(m)=='Complete' && m.get('autoCoverage')==true && run.CollectCoverage__c==true)DTO_CoverageArchive.tryStart(current.Id);
        }catch(Exception e){
            if(sp!=null)Database.rollback(sp);
            try{
                DTO_TestExecution__c current=owned(executionId,true);
                Map<String,Object> m=manifest(current);
                if(ownsLease(m,lease)){
                    m.put('state','Paused');m.put('job',null);m.put('lease',null);
                    m.put('lastErrorAt',System.now());
                    String code=e instanceof CalloutException?'CALLOUT':e instanceof DTO_ResultReconciler.EvidenceException?'RESULT_IDENTITY_INVALID':
                        e instanceof DTO_SnapshotPageStore.SnapshotException?'STORAGE_OR_INTEGRITY':
                        e instanceof DmlException?'STORAGE_DML':e instanceof ArchiveException?'ARCHIVE_VALIDATION':'REMOTE_OR_ARCHIVE';
                    if(e instanceof AuraHandledException){
                        String msg=e.getMessage();
                        if(msg!=null&&Pattern.compile('^Consulta de detalhes falhou [(]HTTP [0-9]{3}[)].$').matcher(msg).matches())code='REMOTE_HTTP_'+msg.substringAfter('HTTP ').substring(0,3);
                        else if(msg!=null&&msg.contains('Cursor'))code='REMOTE_CURSOR_INVALID';
                        else if(msg!=null&&msg.contains('Resumo'))code='REMOTE_SUMMARY_UNAVAILABLE';
                        else if(msg!=null&&msg.contains('target alterada'))code='TARGET_CONFIGURATION';
                        else if(msg!=null&&msg.contains('Página'))code='REMOTE_PAGE_INVALID';
                    }
                    m.put('batchLimit',1);m.put('lastErrorCode',code);
                    m.put('message','Coleta pausada ('+code+', '+phase(m)+', '+n(m.get('count'))+' métodos). Retome o mesmo job.');
                    save(current,m);
                    retryCheckpoint(current.Id);
                }
            }catch(Exception ignored){throw new ArchiveException('Não foi possível registrar a pausa; verifique o job local antes de retomar.');}
        }
    }
    private static void addStoredEvidence(Map<String,Object> m,List<Object> rows){
        Map<String,Object> e=evidence(m,'localEvidence');
        for(Object raw:rows){
            Map<String,Object> row=(Map<String,Object>)raw;
            DTO_ResultReconciler.add(e,(String)row.get('id'),(String)row.get('outcome'));
        }
    }
    @TestVisible private static void consumeEvidence(DTO_TestExecution__c run,Map<String,Object> m,Map<String,Object> page,Boolean setup){
        Map<String,Object> e=evidence(m,setup?'setupEvidence':'remoteEvidence');
        List<Object> rows=(List<Object>)page.get('items');
        Map<String,Object> summary=(Map<String,Object>)page.get('summary');
        if(rows==null||rows.size()>600||n(e.get('count'))+rows.size()>MAX_EVIDENCE_ROWS||
            (page.get('more')==true&&rows.isEmpty()))throw new ArchiveException('EVIDENCE_PAGE_INVALID');
        for(Object raw:rows)DTO_ResultReconciler.addRemote(e,(Map<String,Object>)raw,setup);
        m.put('latestSummary',summary);
        m.put('message',(setup?'Conferindo @TestSetup: ':'Reconciliando métodos: ')+n(e.get('count'))+' registros.');
        if(page.get('more')==true)return;
        if(!setup){m.put('phase','setupAudit');return;}
        finishReconciliation(run,m,summary);
    }
    @TestVisible private static void finishReconciliation(DTO_TestExecution__c run,Map<String,Object> m,Map<String,Object> summary){
        Map<String,Object> archivedEvidence=evidence(m,'localEvidence'),remoteEvidence=evidence(m,'remoteEvidence'),setup=evidence(m,'setupEvidence');
        Integer expected=summary.get('MethodsEnqueued')==null?null:n(summary.get('MethodsEnqueued'));
        // Refuse a changing planned test scope; summary completed counters may lag,
        // but planned scope and terminal identity must be stable.
        Object originalPlan=m.get('planned');
        if(originalPlan!=null&&expected!=null&&n(originalPlan)!=expected)expected=null;
        Integer failed=summary.get('MethodsFailed')==null?null:n(summary.get('MethodsFailed'));
        Integer originalFailed=m.get('originalFailed')==null?0:n(m.get('originalFailed'));
        if(failed==null||originalFailed>failed)failed=originalFailed;
        String remoteStatus=(String)summary.get('Status');
        if(run.State__c=='Aborted')remoteStatus='Aborted';
        if(run.State__c=='Failed'&&remoteStatus=='Completed'&&failed==0)failed=1;
        if(n(archivedEvidence.get('count'))!=n(m.get('count'))||n(m.get('localAuditedPages'))!=pages(m).size())
            throw new ArchiveException('LOCAL_EVIDENCE_INCONSISTENT');
        Map<String,Object> decision=DTO_ResultReconciler.classify(archivedEvidence,remoteEvidence,setup,expected,remoteStatus,failed);
        if(m.get('cursor')!=null){
            decision.put('complete',false);decision.put('reason','ARCHIVE_PAGE_CAPACITY');
            if(decision.get('state')=='Passed')decision.put('state','CompletedUnverified');
        }
        m.put('decision',decision);m.put('phase','done');m.put('job',null);m.put('lease',null);
        m.put('state',decision.get('complete')==true?'Complete':'Incomplete');
        run.State__c=(String)decision.get('state');
        if(decision.get('matched')==true&&n(decision.get('duplicates'))==0){
            run.MethodsCompleted__c=n(decision.get('count'));run.MethodsFailed__c=n(decision.get('failed'));
            if(expected!=null)run.MethodsEnqueued__c=expected;
        }
        String detail=reasonLabel((String)decision.get('reason'))+' · '+n(decision.get('count'))+' resultados / '+
            (expected==null?'total não confirmado':String.valueOf(expected))+' previstos; '+n(decision.get('setupFailed'))+' falha(s) @TestSetup.';
        if(m.get('originalCompleted')!=null&&n(m.get('originalCompleted'))!=n(decision.get('count')))detail+=' Resumo remoto original: '+n(m.get('originalCompleted'))+'.';
        m.put('message',(state(m)=='Complete'?'Snapshot verificado. ':'Arquivo parcial preservado. ')+detail);
        run.Message__c=(run.State__c=='Passed'?'Aprovação verificada por métodos individuais. ':run.State__c=='Failed'?'Falha comprovada ou informada pelo target. ':'Resultado não aprovado automaticamente. ')+detail;
        if(run.Message__c.length()>255)run.Message__c=run.Message__c.substring(0,255);
    }
    private static String reasonLabel(String reason){
        Map<String,String> labels=new Map<String,String>{'VERIFIED'=>'Integridade confirmada','ARCHIVE_REMOTE_MISMATCH'=>'Arquivo e resultados remotos divergentes',
            'DUPLICATE_METHODS'=>'Identidades de método duplicadas','EXPECTED_COUNT_UNAVAILABLE'=>'Escopo previsto não confirmado',
            'METHOD_COUNT_MISMATCH'=>'Quantidade de métodos diferente da prevista','UNRECOGNIZED_OUTCOME'=>'Resultado de método não reconhecido',
            'SUMMARY_FAILURE_UNEXPLAINED'=>'Falha do resumo sem evidência individual correspondente','ARCHIVE_PAGE_CAPACITY'=>'Capacidade do arquivo atingida'};
        return labels.containsKey(reason)?labels.get(reason):'Verificação pendente';
    }
    private static void save(DTO_TestExecution__c run,Map<String,Object> m){
        run.SnapshotManifest__c=JSON.serialize(m);
        update as system run;
    }
    @TestVisible private static void appendBatch(DTO_TestExecution__c run,Map<String,Object> m,List<Map<String,Object>> batch,String cursor){
        if(batch==null||batch.isEmpty()||batch.size()>4)throw new ArchiveException('ARCHIVE_BATCH_INVALID');
        String next=cursor;
        for(Integer i=0;i<batch.size();i++){
            appendPage(run,m,batch[i],next);
            next=(String)batch[i].get('nextCursor');
            if(i<batch.size()-1&&(next==null||phase(m)!='archive'))throw new ArchiveException('ARCHIVE_BATCH_CURSOR');
        }
    }
    @TestVisible private static void appendPage(DTO_TestExecution__c run,Map<String,Object> m,Map<String,Object> page,String cursor){
        if(state(m)!='Collecting'||!same((String)m.get('cursor'),cursor)||pages(m).size()>=MAX_PAGES)
            throw new ArchiveException('Estado da coleta inválido.');
        List<Map<String,Object>> items=(List<Map<String,Object>>)page.get('items');
        if(items==null||items.size()>50) throw new ArchiveException('Página inválida.');
        String nextCursor=(String)page.get('nextCursor');
        if(nextCursor!=null&&(items.isEmpty()||same(nextCursor,cursor)||!same(nextCursor,(String)items[items.size()-1].get('id'))))
            throw new ArchiveException('Cursor inválido.');
        Integer expected=run.MethodsCompleted__c==null?-1:run.MethodsCompleted__c.intValue();
        Integer remote=page.get('remoteMethods')==null?-1:n(page.get('remoteMethods'));
        Integer total=n(m.get('count'))+items.size();
        if(!v2(m)&&(expected<0||remote!=expected||total>expected))throw new ArchiveException('Contagem divergente.');
        if(v2(m)&&total>10000)throw new ArchiveException('METHOD_CAPACITY_EXCEEDED');
        Blob data=Blob.valueOf(JSON.serialize(page));
        if(data.size()>MAX_PAGE_BYTES) throw new ArchiveException('Página excedeu o limite de armazenamento.');
        String title='DTO_'+run.Id+'_page_'+(pages(m).size()+1);
        // No public or record share. Private file owned by requesting user; the manifest links it to the execution.
        ContentVersion version=new ContentVersion(Title=title,PathOnClient=title+'.json',VersionData=data);
        insert as user version;
        Map<String,Object> ref=new Map<String,Object>{'version'=>String.valueOf(version.Id),'sha256'=>sha(data),
            'cursor'=>cursor,'next'=>nextCursor,'count'=>items.size()};
        if(run.getPopulatedFieldsAsMap().get('Branch__c')!=null)DTO_SharedArchive.mirror(run,'Methods',pages(m).size(),ref,data);
        if(v2(m)&&n(m.get('localAuditedPages'))==pages(m).size()){
            Map<String,Object> e=evidence(m,'localEvidence');
            for(Map<String,Object> row:items)DTO_ResultReconciler.add(e,(String)row.get('id'),(String)row.get('outcome'));
            m.put('localAuditedPages',pages(m).size()+1);
        }
        pages(m).add(ref);
        m.put('count',total);m.put('cursor',nextCursor);
        if(v2(m)){
            if(nextCursor==null||pages(m).size()>=MAX_PAGES){
                m.put('phase',n(m.get('localAuditedPages'))==pages(m).size()?'methodsAudit':'localAudit');
                m.put('message','Resultados armazenados; conferência independente em andamento.');
            }else m.put('message','Arquivando resultados: '+total+' métodos.');
            return;
        }
        if(nextCursor==null){
            m.put('state',total==expected?'Complete':'Incomplete');m.put('job',null);m.put('lease',null);
            m.put('message',total==expected?'Snapshot completo verificado.':'Contagem final divergente; arquivo parcial preservado.');
        }else if(pages(m).size()>=MAX_PAGES){
            m.put('state','Incomplete');m.put('job',null);m.put('lease',null);m.put('message','Limite de páginas atingido; arquivo parcial preservado.');
        }else m.put('message','Arquivando resultados.');
    }
    public static Map<String,Object> readPage(DTO_TestExecution__c run,String cursor){
        Map<String,Object> m=manifest(run);
        if(state(m)!='Complete') throw new ArchiveException('Snapshot não está completo.');
        Map<String,Object> ref;
        Integer ordinal=0;
        for(Object raw:pages(m)){
            Map<String,Object> item=(Map<String,Object>)raw;
            if(same((String)item.get('cursor'),cursor)){ref=item;break;}
            ordinal++;
        }
        if(ref==null)throw new ArchiveException('Página arquivada indisponível.');
        Map<String,Object> result=readStoredPage(run,m,ordinal);
        result.put('source','Archive');
        return result;
    }

    private static Map<String,Object> readStoredPage(DTO_TestExecution__c run,Map<String,Object> m,Integer ordinal){
        Map<String,Object> ref=(Map<String,Object>)pages(m)[ordinal];
        Blob data;
        if(DTO_SharedArchive.isShared(ref)){
            if(!DTO_SharedArchive.ready(m)) {
                // Until all pages are mirrored, owner-only private Files remain readable.
                DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
            }
            data=DTO_SharedArchive.read(run,'Methods',ordinal,ref);
        }else{
            if(run.getPopulatedFieldsAsMap().get('Branch__c')!=null)DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
            Id versionId=Id.valueOf((String)ref.get('version'));
            Id actor=UserInfo.getUserId();
            List<ContentVersion> versions=[SELECT Id,VersionData FROM ContentVersion WHERE Id=:versionId AND CreatedById=:actor WITH USER_MODE LIMIT 1];
            if(versions.isEmpty()||sha(versions[0].VersionData)!=(String)ref.get('sha256')) throw new ArchiveException('Arquivo ausente ou integridade divergente.');
            data=versions[0].VersionData;
    
        }
        Map<String,Object> result=(Map<String,Object>)JSON.deserializeUntyped(data.toString());
        List<Object> items=(List<Object>)result.get('items');
        if(items==null||items.size()!=n(ref.get('count'))||!same((String)result.get('nextCursor'),(String)ref.get('next')))
            throw new ArchiveException('Conteúdo arquivado inválido.');
        return result;
    }
    public static Boolean hasPartial(DTO_TestExecution__c run){
        Map<String,Object> m=manifest(run);return v2(m)&&state(m)=='Incomplete'&&!pages(m).isEmpty();
    }
    public static Map<String,Object> readPartialPage(DTO_TestExecution__c run,String cursor){
        DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
        Map<String,Object> m=manifest(run);
        if(!hasPartial(run))throw new ArchiveException('Arquivo parcial indisponível.');
        for(Integer i=0;i<pages(m).size();i++){
            Map<String,Object> ref=(Map<String,Object>)pages(m)[i];
            if(same((String)ref.get('cursor'),cursor)){
                Map<String,Object> p=readStoredPage(run,m,i);p.put('source','PartialArchive');
                // The captured prefix ends here even if it hit the capacity cap.
                if(i==pages(m).size()-1)p.put('nextCursor',null);
                return p;
            }
        }
        throw new ArchiveException('Página parcial indisponível.');
    }

    // A bounded index of verified archive pages. Only identities/outcomes leave Apex;
    // messages and stack traces remain available through the existing detail endpoint.
    public static Map<String,Object> methodIndex(DTO_TestExecution__c run,Integer offset){
        Map<String,Object> m=manifest(run);
        List<Object> refs=pages(m);
        if(state(m)!='Complete'||run.MethodsCompleted__c==null||
            n(m.get('count'))!=run.MethodsCompleted__c.intValue()||
            refs.isEmpty()||refs.size()>MAX_PAGES)
            throw new ArchiveException('Snapshot incompleto.');
        if(offset==null||offset<0||offset>=refs.size())throw new ArchiveException('Página inválida.');
        Integer endIndex=Math.min(offset+4,refs.size());
        Set<Id> ids=new Set<Id>();
        Set<Id> allVersions=new Set<Id>();
        for(Integer i=offset;i<endIndex;i++){
            Map<String,Object> ref=(Map<String,Object>)refs[i];
            Id version=Id.valueOf((String)ref.get('version'));
            allVersions.add(version);
            if(!DTO_SharedArchive.isShared(ref))ids.add(version);
        }
        if(allVersions.size()!=endIndex-offset)throw new ArchiveException('Versões duplicadas.');
        Id actor=UserInfo.getUserId();
        Map<Id,ContentVersion> sizes=new Map<Id,ContentVersion>();
        if(!ids.isEmpty())sizes=new Map<Id,ContentVersion>([SELECT Id,ContentSize FROM ContentVersion WHERE Id IN :ids AND CreatedById=:actor WITH USER_MODE]);
        List<Map<String,Object>> items=new List<Map<String,Object>>();
        Integer loadedBytes=0;
        Integer next=offset;
        for(Integer i=offset;i<endIndex;i++){
            Map<String,Object> ref=(Map<String,Object>)refs[i];
            Id version=Id.valueOf((String)ref.get('version'));
            if(!DTO_SharedArchive.isShared(ref)&&(!sizes.containsKey(version)||sizes.get(version).ContentSize==null))
                throw new ArchiveException('Arquivo indisponível.');
            Integer bytes=DTO_SharedArchive.isShared(ref)?DTO_SharedArchive.size(ref):sizes.get(version).ContentSize;
            // Large files are read one at a time, using the existing verified reader.
            if(i>offset&&(loadedBytes+bytes>262144||Limits.getHeapSize()>1000000))break;
            String cursor=(String)ref.get('cursor');
            String previous=i==0?null:(String)((Map<String,Object>)refs[i-1]).get('next');
            String expectedNext=i+1==refs.size()?null:(String)((Map<String,Object>)refs[i+1]).get('cursor');
            if(!same(cursor,previous)||!same((String)ref.get('next'),expectedNext)||
                (i>0&&cursor==null)||(i+1<refs.size()&&expectedNext==null))
                throw new ArchiveException('Cadeia de páginas inválida.');
            Map<String,Object> data=readPage(run,cursor);
            for(Object raw:(List<Object>)data.get('items')){
                Map<String,Object> row=(Map<String,Object>)raw;
                String cls=(String)row.get('className'),method=(String)row.get('methodName'),
                    ns=(String)row.get('namespaceName'),outcome=(String)row.get('outcome');
                if(String.isBlank(cls)||String.isBlank(method)||String.isBlank(outcome))
                    throw new ArchiveException('Identidade de método incompleta.');
                items.add(new Map<String,Object>{'className'=>cls,'methodName'=>method,
                    'namespaceName'=>ns,'outcome'=>outcome,'id'=>row.get('id'),'pageCursor'=>cursor});
            }
            loadedBytes+=bytes;next=i+1;
        }
        return new Map<String,Object>{'items'=>items,'nextOffset'=>next<refs.size()?next:null,
            'totalPages'=>refs.size(),'expected'=>run.MethodsCompleted__c};
    }
}
