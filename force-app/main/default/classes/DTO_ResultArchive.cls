public with sharing class DTO_ResultArchive implements Queueable, Database.AllowsCallouts {
    private static final Integer MAX_PAGES=200;
    private static final Integer MAX_PAGE_BYTES=2000000;
    private Id executionId;
    private Id branchId;
    private String lease;
    private class ArchiveException extends Exception {}
    private DTO_ResultArchive(Id executionId,Id branchId,String lease){
        this.executionId=executionId;this.branchId=branchId;this.lease=lease;
    }
    private static void enqueue(DTO_TestExecution__c run,Map<String,Object> m){
        String token=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        Id jobId=System.enqueueJob(new DTO_ResultArchive(run.Id,run.Branch__c,token));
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
        String q='SELECT Id, OwnerId, Branch__c, State__c, RemoteJobId__c, MethodsCompleted__c, SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:id AND OwnerId=:actor';
        if(lockRow) q+=' FOR UPDATE';
        List<DTO_TestExecution__c> rows=Database.query(q,AccessLevel.SYSTEM_MODE);
        if(rows.isEmpty()) throw new ArchiveException('Execução indisponível.');
        return rows[0];
    }
    public static Map<String,Object> status(DTO_TestExecution__c run){
        Map<String,Object> m=manifest(run);
        return new Map<String,Object>{'state'=>state(m),'count'=>n(m.get('count')),
            'pages'=>pages(m).size(),'expected'=>run.MethodsCompleted__c,'message'=>m.get('message')};
    }
    public static Boolean isComplete(DTO_TestExecution__c run){return state(manifest(run))=='Complete';}
    public static Map<String,Object> begin(Id id){return begin(id,false);}
    public static Map<String,Object> begin(Id id,Boolean autoCoverage){return start(id,autoCoverage,false);}
    private static Map<String,Object> start(Id id,Boolean autoCoverage,Boolean automaticRecovery){
        DTO_TestExecution__c run=owned(id,true);
        Map<String,Object> m=manifest(run);
        if(state(m)=='Complete'||state(m)=='Incomplete') return status(run);
        if(state(m)=='Collecting'){
            String job=(String)m.get('job');
            if(!String.isBlank(job)){
                List<AsyncApexJob> jobs=[SELECT Status FROM AsyncApexJob WHERE Id=:job WITH SYSTEM_MODE LIMIT 1];
                if(!jobs.isEmpty() && isRunningJob(jobs[0].Status)) return status(run);
            }
        }
        if(!(new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'}).contains(run.State__c)||
            String.isBlank(run.RemoteJobId__c)||run.MethodsCompleted__c==null) throw new ArchiveException('Resultado remoto não confirmado.');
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
            (state(m)=='Paused'&&n(m.get('recoveryAttempts'))<3);
    }
    public static Boolean recover(Id id,Boolean manual){
        DTO_TestExecution__c run=owned(id,true);
        Map<String,Object> m=manifest(run);
        if(state(m)=='Complete'||state(m)=='Incomplete')return false;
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
    public void execute(QueueableContext context){
        Savepoint sp;
        try{
            DTO_TestExecution__c run=DTO_ExecutionController.getDetailRun(branchId,executionId);
            Map<String,Object> m=manifest(run);
            if(!ownsLease(m,lease)) return;
            String cursor=(String)m.get('cursor');
            Map<String,Object> page=DTO_ExecutionController.remoteDetailsForArchive(run,cursor);
            DTO_TestExecution__c current=owned(executionId,true);
            m=manifest(current);
            if(!ownsLease(m,lease)||!same((String)m.get('cursor'),cursor)) return;
            sp=Database.setSavepoint();
            appendPage(current,m,page,cursor);
            m.put('recoveryAttempts',0);
            if(state(m)=='Collecting'){
                if(Test.isRunningTest() || (AsyncInfo.hasMaxStackDepth() && AsyncInfo.getCurrentQueueableStackDepth()>=AsyncInfo.getMaximumQueueableStackDepth())){
                    m.put('state','Paused');m.put('job',null);m.put('lease',null);m.put('message','Coleta pausada entre páginas. Retome a coleta do snapshot.');
                }else{
                    enqueue(current,m);
                }
            }
            save(current,m);
            if(state(m)=='Complete' && m.get('autoCoverage')==true && run.CollectCoverage__c==true) {
                DTO_CoverageArchive.tryStart(current.Id);
            }
        }catch(Exception e){
            if(sp!=null) Database.rollback(sp);
            try{
                DTO_TestExecution__c current=owned(executionId,true);
                Map<String,Object> m=manifest(current);
                if(ownsLease(m,lease)){
                    m.put('state','Paused');m.put('job',null);m.put('lease',null);
                    m.put('lastErrorAt',System.now());m.put('lastErrorCode',e instanceof CalloutException?'CALLOUT':'ARCHIVE_INTERRUPTED');
                    m.put('message','Coleta interrompida. Recuperação automática limitada; retome sem repetir os testes.');
                    save(current,m);
                }
            }catch(Exception ignored){ throw new ArchiveException('Não foi possível registrar a pausa; verifique o job local antes de retomar.'); }
        }
    }
    private static void save(DTO_TestExecution__c run,Map<String,Object> m){
        run.SnapshotManifest__c=JSON.serialize(m);
        update as system run;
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
        if(expected<0||remote!=expected||total>expected) throw new ArchiveException('Contagem divergente.');
        Blob data=Blob.valueOf(JSON.serialize(page));
        if(data.size()>MAX_PAGE_BYTES) throw new ArchiveException('Página excedeu o limite de armazenamento.');
        String title='DTO_'+run.Id+'_page_'+(pages(m).size()+1);
        // No public or record share. Private file owned by requesting user; the manifest links it to the execution.
        ContentVersion version=new ContentVersion(Title=title,PathOnClient=title+'.json',VersionData=data);
        insert as user version;
        Map<String,Object> ref=new Map<String,Object>{'version'=>String.valueOf(version.Id),'sha256'=>sha(data),
            'cursor'=>cursor,'next'=>nextCursor,'count'=>items.size()};
        if(run.getPopulatedFieldsAsMap().get('Branch__c')!=null)DTO_SharedArchive.mirror(run,'Methods',pages(m).size(),ref,data);
        pages(m).add(ref);
        m.put('count',total);m.put('cursor',nextCursor);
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
        result.put('source','Archive');
        return result;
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
