public with sharing class DTO_CoverageArchive implements Queueable, Database.AllowsCallouts {
    private static final Integer MAX_PAGES=200;
    private Id executionId;
    private Id branchId;
    private String lease;
    private class SnapshotException extends Exception {}
    private DTO_CoverageArchive(Id executionId,Id branchId,String lease){
        this.executionId=executionId;this.branchId=branchId;this.lease=lease;
    }
    private static Map<String,Object> parseManifest(String raw){
        if(String.isBlank(raw))return new Map<String,Object>{'schema'=>1,'state'=>'NotArchived','count'=>0,'pages'=>new List<Object>()};
        Map<String,Object> result=(Map<String,Object>)JSON.deserializeUntyped(raw);
        if(n(result.get('schema'))!=1 || !(result.get('pages') instanceof List<Object>))throw new SnapshotException('Manifesto inválido.');
        return result;
    }
    private static Integer n(Object value){return value==null?0:Integer.valueOf(String.valueOf(value));}
    private static List<Object> pages(Map<String,Object> m){return (List<Object>)m.get('pages');}
    private static String state(Map<String,Object> m){return (String)m.get('state');}
    private static Boolean same(String a,String b){return a==null?b==null:a.equals(b);}
    private static String digest(Blob b){return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',b));}
    private static DTO_TestExecution__c owned(Id id){
        Id actor=UserInfo.getUserId();
        List<DTO_TestExecution__c> rows=[SELECT Id, Branch__c, OwnerId, State__c, RemoteJobId__c, CoverageManifest__c,
            SnapshotManifest__c, RetentionDays__c, CreatedDate, CompletedAt__c FROM DTO_TestExecution__c
            WHERE Id=:id AND OwnerId=:actor WITH SYSTEM_MODE FOR UPDATE];
        if(rows.isEmpty())throw new SnapshotException('Execução indisponível.');
        return rows[0];
    }
    private static Boolean terminal(String value){
        Set<String> states=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
        return states.contains(value);
    }
    private static void save(DTO_TestExecution__c run,Map<String,Object> m){
        DTO_TestExecution__c patch=new DTO_TestExecution__c(Id=run.Id,CoverageManifest__c=JSON.serialize(m));
        update as system patch;run.CoverageManifest__c=patch.CoverageManifest__c;
    }
    private static Boolean canQueue(){
        return Limits.getQueueableJobs()<Limits.getLimitQueueableJobs() &&
            (!System.isQueueable() || !AsyncInfo.hasMaxStackDepth() || AsyncInfo.getCurrentQueueableStackDepth()<AsyncInfo.getMaximumQueueableStackDepth());
    }
    private static void enqueue(DTO_TestExecution__c run,Map<String,Object> m){
        String token=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        Id job=System.enqueueJob(new DTO_CoverageArchive(run.Id,run.Branch__c,token));
        m.put('lease',token);m.put('job',job==null?null:String.valueOf(job));m.put('state','Collecting');
    }
    private static Boolean owns(Map<String,Object> m,String token){
        return state(m)=='Collecting'&&!String.isBlank(token)&&same((String)m.get('lease'),token);
    }
    private static Map<String,Object> status(Map<String,Object> m){
        return new Map<String,Object>{'state'=>state(m),'count'=>n(m.get('count')),'pages'=>pages(m).size(),
            'firstCapturedAt'=>m.get('firstCapturedAt'),'lastCapturedAt'=>m.get('lastCapturedAt'),'message'=>m.get('message')};
    }
    public static Map<String,Object> begin(Id id){return start(id,false);}
    private static Map<String,Object> start(Id id,Boolean automaticRecovery){
        DTO_TestExecution__c run=owned(id);
        if(!terminal(run.State__c)||String.isBlank(run.RemoteJobId__c))throw new SnapshotException('Execução não concluída.');
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        if(state(m)=='Complete'||state(m)=='Incomplete')return status(m);
        if(state(m)=='Collecting'&&!String.isBlank((String)m.get('job'))){
            String job=(String)m.get('job');
            List<AsyncApexJob> jobs=[SELECT Status FROM AsyncApexJob WHERE Id=:job WITH SYSTEM_MODE LIMIT 1];
            Set<String> active=new Set<String>{'Holding','Queued','Preparing','Processing'};
            if(!jobs.isEmpty()&&active.contains(jobs[0].Status))return status(m);
        }
        if(!canQueue())return status(m);
        m.put('recoveryAttempts',automaticRecovery?n(m.get('recoveryAttempts'))+1:0);
        enqueue(run,m);m.put('message','Captura solicitada.');save(run,m);return status(m);
    }
    public static Boolean needsRecovery(DTO_TestExecution__c run){
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        return state(m)=='NotArchived'||state(m)=='Collecting'||
            (state(m)=='Paused'&&n(m.get('recoveryAttempts'))<3);
    }
    public static Boolean recover(Id id,Boolean manual){
        DTO_TestExecution__c run=owned(id);
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        if(state(m)=='Complete'||state(m)=='Incomplete')return false;
        if(state(m)=='Collecting'&&DTO_Recovery.jobActive((String)m.get('job')))return false;
        if(!manual&&n(m.get('recoveryAttempts'))>=3){
            if(state(m)=='Collecting'){stop(m,'Paused','Recuperação automática esgotada. Retome manualmente.');save(run,m);}
            return false;
        }
        return start(id,!manual).get('state')=='Collecting';
    }
    public static Boolean tryStart(Id id){
        if(!canQueue())return false;
        Savepoint sp=Database.setSavepoint();
        try{
            Map<String,Object> result=begin(id);
            return result.get('state')=='Collecting'||result.get('state')=='Complete';
        }catch(Exception e){Database.rollback(sp);return false;}
    }
    private static void stop(Map<String,Object> m,String nextState,String message){
        m.put('state',nextState);m.put('message',message);m.put('lease',null);m.put('job',null);
    }
    public void execute(QueueableContext context){
        try{
            DTO_TestExecution__c run=DTO_ExecutionController.getDetailRun(branchId,executionId);
            Map<String,Object> m=parseManifest(run.CoverageManifest__c);
            if(!owns(m,lease))return;
            String cursor=(String)m.get('cursor');
            Map<String,Object> page=DTO_ExecutionController.remoteCoverageForArchive(run,cursor);
            persistPage(executionId,lease,cursor,page);
        }catch(Exception e){
            try{
                DTO_TestExecution__c current=owned(executionId);
                Map<String,Object> m=parseManifest(current.CoverageManifest__c);
                if(owns(m,lease)){
                    m.put('lastErrorAt',System.now());m.put('lastErrorCode',e instanceof CalloutException?'CALLOUT':'COVERAGE_INTERRUPTED');
                    stop(m,'Paused','Captura interrompida. Recuperação automática limitada; nenhum teste será repetido.');save(current,m);
                }
            }catch(Exception ignored){throw new SnapshotException('Não foi possível registrar a pausa.');}
        }
    }
    // The worker retrieves the remote page before locking and writing. The
    // same transactional persistence path can be verified without Flosum DML.
    @TestVisible private static Boolean persistPage(Id executionId,String token,String cursor,Map<String,Object> page){
        DTO_TestExecution__c current=owned(executionId);
        Map<String,Object> m=parseManifest(current.CoverageManifest__c);
        if(!owns(m,token)||!same((String)m.get('cursor'),cursor))return false;
        Savepoint sp=Database.setSavepoint();
        try{
            append(current,m,page,cursor);
            m.put('recoveryAttempts',0);
            if(state(m)=='Collecting'){
                if(Test.isRunningTest()||!canQueue())stop(m,'Paused','Captura pausada. Retome para concluir.');
                else enqueue(current,m);
            }
            save(current,m);return true;
        }catch(Exception e){Database.rollback(sp);throw e;}
    }
    @TestVisible private static void append(DTO_TestExecution__c run,Map<String,Object> m,Map<String,Object> page,String cursor){
        if(state(m)!='Collecting'||!same((String)m.get('cursor'),cursor)||pages(m).size()>=MAX_PAGES||
            page.get('source')!='ApexCodeCoverageAggregate'||page.get('capturedAt')==null)throw new SnapshotException('Página inválida.');
        List<Map<String,Object>> items=(List<Map<String,Object>>)page.get('items');
        if(items==null||items.size()>50)throw new SnapshotException('Página inválida.');
        String next=(String)page.get('nextCursor');
        if(next!=null&&(items.isEmpty()||same(next,cursor)||!same(next,(String)items[items.size()-1].get('id'))))
            throw new SnapshotException('Cursor inválido.');
        // An empty terminal page is meaningful: no aggregate rows were returned.
        Blob data=Blob.valueOf(JSON.serialize(page));
        if(data.size()>2000000)throw new SnapshotException('Página excede limite.');
        String title='DTO_'+run.Id+'_coverage_'+(pages(m).size()+1);
        ContentVersion version=new ContentVersion(Title=title,PathOnClient=title+'.json',VersionData=data);
        insert as user version;
        Map<String,Object> ref=new Map<String,Object>{'version'=>String.valueOf(version.Id),'sha256'=>digest(data),
            'cursor'=>cursor,'next'=>next,'count'=>items.size()};
        if(run.getPopulatedFieldsAsMap().get('Branch__c')!=null)DTO_SharedArchive.mirror(run,'Coverage',pages(m).size(),ref,data);
        pages(m).add(ref);
        m.put('count',n(m.get('count'))+items.size());m.put('cursor',next);
        if(m.get('firstCapturedAt')==null)m.put('firstCapturedAt',page.get('capturedAt'));
        m.put('lastCapturedAt',page.get('capturedAt'));
        if(next==null)stop(m,'Complete','Captura agregada concluída; não é cobertura exclusiva do job.');
        else if(pages(m).size()>=MAX_PAGES)stop(m,'Incomplete','Limite atingido; captura parcial preservada.');
        else m.put('message','Capturando cobertura agregada.');
    }
    public static Map<String,Object> readPage(DTO_TestExecution__c run,String cursor){
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        if(state(m)!='Complete')throw new SnapshotException('Captura não concluída.');
        Map<String,Object> ref;
        Integer ordinal=0;
        for(Object raw:pages(m)){
            Map<String,Object> item=(Map<String,Object>)raw;
            if(same((String)item.get('cursor'),cursor)){ref=item;break;}
            ordinal++;
        }
        if(ref==null)throw new SnapshotException('Página arquivada indisponível.');
        Blob data;
        if(DTO_SharedArchive.isShared(ref)){
            if(!DTO_SharedArchive.ready(m)) {
                // Until all pages are mirrored, owner-only private Files remain readable.
                DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
            }
            data=DTO_SharedArchive.read(run,'Coverage',ordinal,ref);
        }else{
            if(run.getPopulatedFieldsAsMap().get('Branch__c')!=null)DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
            Id version=Id.valueOf((String)ref.get('version'));Id actor=UserInfo.getUserId();
            List<ContentVersion> files=[SELECT VersionData FROM ContentVersion WHERE Id=:version AND CreatedById=:actor WITH USER_MODE LIMIT 1];
            if(files.isEmpty()||digest(files[0].VersionData)!=(String)ref.get('sha256'))throw new SnapshotException('Integridade divergente.');
            data=files[0].VersionData;
    
        }
        Map<String,Object> result=(Map<String,Object>)JSON.deserializeUntyped(data.toString());
        List<Object> items=(List<Object>)result.get('items');
        if(items==null||items.size()!=n(ref.get('count'))||!same((String)result.get('nextCursor'),(String)ref.get('next')))
            throw new SnapshotException('Conteúdo inválido.');
        result.put('source','CoverageArchive');return result;
    }
    private static Set<Id> versions(Map<String,Object> m){
        Set<Id> ids=new Set<Id>();
        for(Object item:pages(m))ids.add(Id.valueOf((String)((Map<String,Object>)item).get('version')));
        return ids;
    }
    @TestVisible private static Boolean validDays(Integer days){
        Set<Integer> allowed=new Set<Integer>{0,90,180,365,730};
        return allowed.contains(days);
    }
    @TestVisible private static Map<String,Object> retention(DTO_TestExecution__c run){
        Integer days=run.RetentionDays__c==null?0:run.RetentionDays__c.intValue();
        if(!validDays(days))throw new SnapshotException('Política inválida.');
        Datetime basis=run.CompletedAt__c==null?run.CreatedDate:run.CompletedAt__c;
        Datetime reviewAt=days==0||basis==null?null:basis.addDays(days);
        return new Map<String,Object>{'days'=>days,'reviewAt'=>reviewAt,'due'=>reviewAt!=null&&reviewAt<=System.now()};
    }
    public static Map<String,Object> setRetentionForBranch(Id id,Id branchId,Integer days){
        if(!DTO_ConnectionController.canAdminister())throw new SnapshotException('Apenas DTO Admin pode alterar retenção.');
        DTO_TestExecution__c run=owned(id);
        if(run.Branch__c!=branchId)throw new SnapshotException('Execução indisponível.');
        DTO_AccessPolicy.requireBranch(branchId);
        return applyRetention(run,days);
    }
    @TestVisible private static Map<String,Object> setRetention(Id id,Integer days){return applyRetention(owned(id),days);}
    private static Map<String,Object> applyRetention(DTO_TestExecution__c run,Integer days){
        if(!validDays(days))throw new SnapshotException('Prazo inválido.');
        if(!terminal(run.State__c))throw new SnapshotException('Execução não concluída.');
        DTO_TestExecution__c patch=new DTO_TestExecution__c(Id=run.Id,RetentionDays__c=days);
        update as system patch;run.RetentionDays__c=days;
        return retention(run);
    }
    public static Map<String,Object> management(DTO_TestExecution__c run){
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        Map<String,Object> result=status(m);
        result.put('retention',retention(run));
        Set<Id> ids=versions(m);ids.addAll(versions(parseManifest(run.SnapshotManifest__c)));
        result.put('fileCount',ids.size());
        Id actor=UserInfo.getUserId();Long bytes=0;Integer found=0;
        try{
            if(!ids.isEmpty()){
                for(ContentVersion v:[SELECT Id, ContentSize FROM ContentVersion WHERE Id IN :ids AND CreatedById=:actor WITH USER_MODE]){
                    if(v.ContentSize!=null){bytes+=v.ContentSize;found++;}
                }
            }
            result.put('visibleBytes',bytes);result.put('visibleFiles',found);result.put('sizeComplete',found==ids.size());
        }catch(Exception e){result.put('sizeComplete',false);}
        return result;
    }

    public static Map<String,Object> comparisonInfo(DTO_TestExecution__c run){
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        return status(m);
    }
    public static Map<String,Object> componentIndex(DTO_TestExecution__c run,Integer offset){
        Map<String,Object> m=parseManifest(run.CoverageManifest__c);
        List<Object> refs=pages(m);
        if(state(m)!='Complete'||refs.isEmpty()||refs.size()>MAX_PAGES)
            throw new SnapshotException('Snapshot de cobertura incompleto.');
        if(offset==null||offset<0||offset>=refs.size())throw new SnapshotException('Página inválida.');
        Integer stopIndex=Math.min(offset+4,refs.size());
        Set<Id> ids=new Set<Id>();
        Set<Id> allVersions=new Set<Id>();
        for(Integer i=offset;i<stopIndex;i++){
            Map<String,Object> ref=(Map<String,Object>)refs[i];
            Id version=Id.valueOf((String)ref.get('version'));
            allVersions.add(version);
            if(!DTO_SharedArchive.isShared(ref))ids.add(version);
        }
        if(allVersions.size()!=stopIndex-offset)throw new SnapshotException('Versões duplicadas.');
        Id actor=UserInfo.getUserId();
        Map<Id,ContentVersion> sizes=new Map<Id,ContentVersion>();
        if(!ids.isEmpty())sizes=new Map<Id,ContentVersion>([SELECT Id,ContentSize FROM ContentVersion WHERE Id IN :ids AND CreatedById=:actor WITH USER_MODE]);
        List<Object> rows=new List<Object>();
        Integer bytesRead=0,nextIndex=offset;
        for(Integer i=offset;i<stopIndex;i++){
            Map<String,Object> ref=(Map<String,Object>)refs[i];
            Id version=Id.valueOf((String)ref.get('version'));
            if(!DTO_SharedArchive.isShared(ref)&&(!sizes.containsKey(version)||sizes.get(version).ContentSize==null))throw new SnapshotException('Arquivo indisponível.');
            Integer size=DTO_SharedArchive.isShared(ref)?DTO_SharedArchive.size(ref):sizes.get(version).ContentSize;
            if(i>offset&&(bytesRead+size>262144||Limits.getHeapSize()>1000000))break;
            String cursor=(String)ref.get('cursor');
            String previous=i==0?null:(String)((Map<String,Object>)refs[i-1]).get('next');
            String expectedNext=i+1==refs.size()?null:(String)((Map<String,Object>)refs[i+1]).get('cursor');
            if(!same(cursor,previous)||!same((String)ref.get('next'),expectedNext)||(i>0&&cursor==null)||(i+1<refs.size()&&expectedNext==null))
                throw new SnapshotException('Cadeia de páginas inválida.');
            Map<String,Object> data=readPage(run,cursor);
            rows.addAll((List<Object>)data.get('items'));
            bytesRead+=size;nextIndex=i+1;
        }
        return new Map<String,Object>{'items'=>rows,'nextOffset'=>nextIndex<refs.size()?nextIndex:null,
            'totalPages'=>refs.size(),'expected'=>n(m.get('count'))};
    }
}
