// Recovery runs only in the execution owner's context. No remote POST is ever replayed.
public with sharing class DTO_Recovery implements Schedulable {
    private static final Integer LEGACY_GRACE_MINUTES=10;
    private static final Integer MAX_RECOVERIES=3;
    @TestVisible private static Boolean scheduleInTest=false;
    @TestVisible private static String watchdogFailure;
    private static final Set<String> ACTIVE_JOBS=new Set<String>{'Holding','Queued','Preparing','Processing'};
    private static final Set<String> TERMINAL=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};

    public static Map<String,Object> control(DTO_TestExecution__c run){
        Object raw=run.getPopulatedFieldsAsMap().get('MonitorData__c');
        if(raw==null)return new Map<String,Object>();
        return (Map<String,Object>)JSON.deserializeUntyped((String)raw);
    }
    public static Integer number(Map<String,Object> data,String key){
        return data.get(key)==null?0:Integer.valueOf(String.valueOf(data.get(key)));
    }
    public static void saveControl(DTO_TestExecution__c run,Map<String,Object> data){
        run.MonitorData__c=JSON.serialize(data);
    }
    // The caller holds the record lock (or has just inserted the record).
    public static void enqueue(DTO_TestExecution__c run,Integer delay){
        Id job=delay==0?System.enqueueJob(new DTO_TestRunner(run.Id)):
            System.enqueueJob(new DTO_TestRunner(run.Id),delay);
        run.MonitorJobId__c=job==null?null:String.valueOf(job);
        update as system new DTO_TestExecution__c(Id=run.Id,MonitorJobId__c=run.MonitorJobId__c);
    }
    public static Boolean jobActive(String job){
        if(String.isBlank(job)||!Pattern.compile('707[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(job).matches())return false;
        List<AsyncApexJob> rows=[SELECT Status FROM AsyncApexJob WHERE Id=:job WITH SYSTEM_MODE LIMIT 1];
        return !rows.isEmpty()&&ACTIVE_JOBS.contains(rows[0].Status);
    }
    public static Boolean ownsJob(String stored,Id job){
        return String.isBlank(stored)||sameJob(stored,job);
    }
    private static Boolean sameJob(String stored,Id job){
        if(String.isBlank(stored)||job==null)return false;
        try{return Id.valueOf(stored)==job;}catch(Exception e){return false;}
    }
    private static DTO_TestExecution__c locked(Id id){
        if(id==null||id.getSObjectType()!=DTO_TestExecution__c.SObjectType)return null;
        Id actor=UserInfo.getUserId();
        List<DTO_TestExecution__c> rows=[
            SELECT Id,Branch__c,State__c,RemoteJobId__c,MonitorJobId__c,MonitorData__c,PollCount__c,
                Message__c,LastModifiedDate,MethodsCompleted__c,SnapshotManifest__c,CoverageManifest__c,CollectCoverage__c
            FROM DTO_TestExecution__c WHERE Id=:id AND OwnerId=:actor WITH SYSTEM_MODE FOR UPDATE
        ];
        return rows.isEmpty()?null:rows[0];
    }
    public static Boolean isStalled(DTO_TestExecution__c run){
        if(!DTO_TestRunner.isActive(run.State__c))return false;
        String job=run.MonitorJobId__c;
        return !String.isBlank(job)?!jobActive(job):
            run.LastModifiedDate!=null&&run.LastModifiedDate.addMinutes(LEGACY_GRACE_MINUTES)<=System.now();
    }
    public static Boolean recover(Id id,Boolean manual){
        DTO_TestExecution__c run=locked(id);
        if(run==null)return false;
        DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
        if(DTO_TestRunner.isActive(run.State__c)||run.State__c=='MonitoringPaused'){
            if(jobActive(run.MonitorJobId__c))return false;
            if(!manual&&(!isStalled(run)||run.State__c=='MonitoringPaused'))return false;
            if(manual&&DTO_TestRunner.isActive(run.State__c)&&!isStalled(run))return false;
            return recoverKnown(run,manual);
        }
        if(!TERMINAL.contains(run.State__c))return false;
        if(DTO_TestRunner.autoArchiveEligibleForRecovery(run.State__c,run.RemoteJobId__c,run.MethodsCompleted__c)&&
            DTO_ResultArchive.recover(run.Id,manual))return true;
        if((run.CollectCoverage__c==true&&DTO_ResultArchive.isComplete(run))||
            (!String.isBlank(run.CoverageManifest__c)&&DTO_CoverageArchive.needsRecovery(run)))
            return DTO_CoverageArchive.recover(run.Id,manual);
        return false;
    }
    @TestVisible private static Boolean recoverKnown(DTO_TestExecution__c run,Boolean manual){
        Map<String,Object> data=control(run);
        if(!DTO_TestRunner.validRemoteJob(run.RemoteJobId__c)){
            // A crashed Requested worker might have already submitted a POST remotely.
            run.State__c='UnknownSubmission';
            run.Message__c='Envio não confirmado. Reconcilie no target; não repita o POST.';
            run.MonitorJobId__c=null;
            update as system run;
            return false;
        }
        Integer attempts=number(data,'recoveries');
        if(!manual&&attempts>=MAX_RECOVERIES){
            run.State__c='MonitoringPaused';run.MonitorJobId__c=null;
            run.Message__c='Recuperação automática esgotada. Retome a consulta do mesmo job.';
            update as system run;return false;
        }
        data.put('recoveries',manual?0:attempts+1);
        data.put('lastRecoveryAt',System.now());data.put('consecutiveErrors',0);
        if(manual)run.PollCount__c=0;
        saveControl(run,data);
        run.State__c='Running';run.Message__c='Recuperando monitoramento do job existente.';
        // If enqueue/DML fails the whole recovery transaction must be rolled back by its caller.
        update as system run;
        enqueue(run,1);
        return true;
    }
    // Finalizer is an independent transaction, including after uncatchable Apex limits.
    public class MonitorFinalizer implements System.Finalizer {
        private Id executionId;
        public MonitorFinalizer(Id id){executionId=id;}
        public void execute(System.FinalizerContext context){
            finishWorker(executionId,context.getAsyncApexJobId(),String.valueOf(context.getResult()));
        }
    }
    @TestVisible private static void finishWorker(Id executionId,Id job,String outcome){
        DTO_TestExecution__c run=locked(executionId);
        if(run==null||!DTO_TestRunner.isActive(run.State__c)||
            !sameJob(run.MonitorJobId__c,job))return;
        Savepoint sp=Database.setSavepoint();
        try{
            DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
            Map<String,Object> data=control(run);
            data.put('lastWorkerResult',outcome);
            data.put('lastWorkerAt',System.now());saveControl(run,data);
            recoverKnown(run,false);
        }catch(Exception e){
            Database.rollback(sp);
            // Do not enqueue a POST or expose raw exception/request data.
            DTO_TestExecution__c patch=new DTO_TestExecution__c(Id=run.Id,
                State__c=DTO_TestRunner.validRemoteJob(run.RemoteJobId__c)?'MonitoringPaused':'UnknownSubmission',
                MonitorJobId__c=null,Message__c='Monitor local interrompido; reconcilie o job existente.');
            update as system patch;
        }
    }
    // One next-fire job per operator. Salesforce cron requires a single minute
    // integer; a one-shot schedule avoids six permanently reserved jobs per operator.
    public static Boolean ensureWatchdog(){return scheduleNext(null);}
    private static Boolean scheduleNext(Id currentTrigger){
        watchdogFailure=null;
        if(Test.isRunningTest()&&!scheduleInTest)return true;
        String prefix='DTO_Watchdog_'+UserInfo.getUserId()+'_';
        Set<String> names=new Set<String>{prefix+'A',prefix+'B'};
        try{
            List<CronTrigger> existing=[SELECT Id,CronJobDetail.Name FROM CronTrigger
                WHERE CronJobDetail.Name IN :names AND State NOT IN ('DELETED','COMPLETE','ERROR') WITH SYSTEM_MODE];
            String name=prefix+'A';
            for(CronTrigger job:existing){
                if(job.Id!=currentTrigger)return true;
                if(job.CronJobDetail.Name==name)name=prefix+'B';
            }
            Datetime nextFire=System.now().addMinutes(10);
            System.schedule(name,cronFor(nextFire),new DTO_Recovery());
            return true;
        }catch(Exception e){
            // Scheduling can fail for platform capacity, permissions or setup restrictions.
            // Preserve foreground/manual recovery and persist only a controlled category.
            watchdogFailure=e instanceof System.AsyncException?'SCHEDULER_REJECTED':
                e instanceof QueryException?'SCHEDULER_QUERY_UNAVAILABLE':'SCHEDULER_UNAVAILABLE';
            return false;
        }
    }
    public static String watchdogFailureCode(){return watchdogFailure;}
    @TestVisible private static String cronFor(Datetime nextFire){
        // Numeric local-time components avoid locale formatting and match System.schedule.
        return nextFire.second()+' '+nextFire.minute()+' '+nextFire.hour()+' '+
            nextFire.day()+' '+nextFire.month()+' ? '+nextFire.year();
    }
    public void execute(SchedulableContext context){
        if(DTO_AccessPolicy.canOperate()&&sweep()){
            // The current one-shot trigger expires automatically; rotate its name.
            scheduleNext(context.getTriggerId());
        }
    }
    @TestVisible private static Boolean sweep(){
        Id actor=UserInfo.getUserId();
        Datetime cutoff=System.now().addHours(-24);
        Set<String> active=new Set<String>{'Requested','Queued','Running'};
        // Active records always take priority over recently completed history.
        List<DTO_TestExecution__c> candidates=[
            SELECT Id,Branch__c,State__c,RemoteJobId__c,MonitorJobId__c,LastModifiedDate,MethodsCompleted__c,
                CollectCoverage__c
            FROM DTO_TestExecution__c WHERE OwnerId=:actor AND State__c IN :active
            WITH SYSTEM_MODE ORDER BY LastModifiedDate ASC LIMIT 20
        ];
        candidates.addAll([
            SELECT Id,Branch__c,State__c,RemoteJobId__c,MonitorJobId__c,LastModifiedDate,MethodsCompleted__c,
                CollectCoverage__c
            FROM DTO_TestExecution__c WHERE OwnerId=:actor AND State__c IN :TERMINAL AND LastModifiedDate>=:cutoff
            WITH SYSTEM_MODE ORDER BY LastModifiedDate DESC LIMIT 30
        ]);
        Boolean work=false;
        Integer processed=0;
        for(DTO_TestExecution__c run:candidates){
            if(processed>=5||Limits.getQueries()>=Limits.getLimitQueries()-15||
                Limits.getHeapSize()>Limits.getLimitHeapSize()/2){work=true;break;}
            try{
                DTO_AccessPolicy.requireExecution(run.Branch__c,run.Id,true);
                if(DTO_TestRunner.isActive(run.State__c)){
                    work=true;
                    if(!isStalled(run))continue;
                }else{
                    Id candidateId=run.Id;
                    // Read large manifests one record at a time, not 30 full manifests in heap.
                    DTO_TestExecution__c archived=[
                        SELECT Id,State__c,RemoteJobId__c,MethodsCompleted__c,SnapshotManifest__c,CoverageManifest__c,CollectCoverage__c
                        FROM DTO_TestExecution__c WHERE Id=:candidateId AND OwnerId=:actor WITH SYSTEM_MODE LIMIT 1
                    ];
                    Boolean methods=DTO_TestRunner.autoArchiveEligibleForRecovery(archived.State__c,archived.RemoteJobId__c,archived.MethodsCompleted__c)&&DTO_ResultArchive.needsRecovery(archived);
                    Boolean coverage=((archived.CollectCoverage__c==true&&DTO_ResultArchive.isComplete(archived))||
                        !String.isBlank(archived.CoverageManifest__c))&&DTO_CoverageArchive.needsRecovery(archived);
                    if(!methods&&!coverage)continue;
                    work=true;
                }
                // Bound transaction work and release savepoints after each run.
                Savepoint sp=Database.setSavepoint();
                try{if(recover(run.Id,false))processed++;}
                catch(Exception e){Database.rollback(sp);processed++;}
                Database.releaseSavepoint(sp);
            }catch(Exception e){/* Native access revoked or snapshot invalid; never bypass. */}
        }
        return work;
    }
}
