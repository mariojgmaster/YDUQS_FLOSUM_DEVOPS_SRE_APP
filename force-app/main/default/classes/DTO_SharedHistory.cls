/**
 * Branch-authorized DTO history. This is an internal service, never an Aura/REST endpoint.
 * System-mode queries are restricted to freshly authorized Branch IDs, explicit DTO field
 * permissions and completed historical runs (or the requesting user's own active runs).
 */
public without sharing class DTO_SharedHistory {
    private static final Set<String> TERMINAL=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
    private static final String BASE='Id,Name,Branch__c,Target__c,State__c,ClassName__c,MethodsEnqueued__c,MethodsCompleted__c,MethodsFailed__c,CreatedDate,CompletedAt__c';
    private static final String REGRESSION=',TestLevel__c,ExecutionPhase__c,CollectCoverage__c';
    private static AuraHandledException error(String message){
        AuraHandledException e=new AuraHandledException(message);e.setMessage(message);return e;
    }
    private static void requireFields(String columns) {
        DTO_AccessPolicy.requireOperate();
        if(!DTO_TestExecution__c.SObjectType.getDescribe().isAccessible())throw error('Execução indisponível.');
        Map<String,Schema.SObjectField> fields=DTO_TestExecution__c.SObjectType.getDescribe().fields.getMap();
        for(String name:columns.split(',')){
            Schema.SObjectField f=fields.get(name.trim());
            if(f==null||!f.getDescribe().isAccessible())throw error('Campos de execução indisponíveis.');
        }
    }
    private static Boolean regression(){
        return DTO_TestExecution__c.TestLevel__c.getDescribe().isAccessible()&&
            DTO_TestExecution__c.ExecutionPhase__c.getDescribe().isAccessible()&&
            DTO_TestExecution__c.CollectCoverage__c.getDescribe().isAccessible();
    }
    private static String projection(Boolean legacy){
        String fields=BASE+(regression()?REGRESSION:'');
        if(DTO_TestExecution__c.CreatedById.getDescribe().isAccessible())fields+=',CreatedById';
        if(legacy)fields+=',RemoteJobId__c,Message__c,OwnerId';
        requireFields(fields);
        return fields;
    }
    // Scope only terminal runs from other owners; live monitoring stays private.
    private static String scoped(){
        return ' AND (OwnerId=:actor OR State__c IN :terminal)';
    }
    private static Map<String,Object> binds(Set<Id> branches,Id executionId){
        return new Map<String,Object>{'branches'=>branches,'executionId'=>executionId,
            'actor'=>UserInfo.getUserId(),'terminal'=>TERMINAL};
    }
    // Resolve relationship labels using native permissions, not elevated relationship queries.
    private static Map<Id,User> requesterLabels(List<DTO_TestExecution__c> rows){
        Set<Id> users=new Set<Id>();
        for(DTO_TestExecution__c row:rows){
            Id requester=(Id)row.getPopulatedFieldsAsMap().get('CreatedById');
            if(requester!=null)users.add(requester);
        }
        if(users.isEmpty()||!User.SObjectType.getDescribe().isAccessible()||!User.Name.getDescribe().isAccessible())return new Map<Id,User>();
        return new Map<Id,User>([SELECT Id,Name FROM User WHERE Id IN :users WITH USER_MODE]);
    }
    public static String requesterName(DTO_TestExecution__c row){
        Id requester=(Id)row.getPopulatedFieldsAsMap().get('CreatedById');
        User who=requesterLabels(new List<DTO_TestExecution__c>{row}).get(requester);
        return who==null?null:who.Name;
    }
    private static void labels(List<DTO_TestExecution__c> rows){
        Set<Id> targets=new Set<Id>();
        for(DTO_TestExecution__c row:rows)if(row.Target__c!=null)targets.add(row.Target__c);
        Map<Id,DTO_TestTarget__c> visibleTargets=new Map<Id,DTO_TestTarget__c>();
        if(!targets.isEmpty()&&DTO_TestTarget__c.SObjectType.getDescribe().isAccessible()&&DTO_TestTarget__c.Name.getDescribe().isAccessible())
            visibleTargets=new Map<Id,DTO_TestTarget__c>([SELECT Id,Name FROM DTO_TestTarget__c WHERE Id IN :targets WITH USER_MODE]);
        for(DTO_TestExecution__c row:rows)if(visibleTargets.containsKey(row.Target__c))row.Target__r=visibleTargets.get(row.Target__c);
    }
    public static List<DTO_TestExecution__c> branchHistory(Id branchId){
        DTO_AccessPolicy.requireBranch(branchId);
        List<DTO_TestExecution__c> rows=Database.queryWithBinds('SELECT '+projection(true)+' FROM DTO_TestExecution__c WHERE Branch__c IN :branches'+scoped()+' ORDER BY CreatedDate DESC,Id DESC LIMIT 20',binds(new Set<Id>{branchId},null),AccessLevel.SYSTEM_MODE);
        labels(rows);return rows;
    }
    public static DTO_TestExecution__c summary(Id branchId,Id executionId){
        try{DTO_AccessPolicy.requireExecution(branchId,executionId,false);}catch(DTO_AccessPolicy.AccessException e){throw error('Execução indisponível.');}
        List<DTO_TestExecution__c> rows=Database.queryWithBinds('SELECT '+projection(false)+' FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c IN :branches'+scoped()+' LIMIT 1',binds(new Set<Id>{branchId},executionId),AccessLevel.SYSTEM_MODE);
        if(rows.isEmpty())throw error('Execução indisponível.');
        labels(rows);return rows[0];
    }
    public static DTO_TestExecution__c detail(Id branchId,Id executionId,Boolean terminalOnly){
        try{DTO_AccessPolicy.requireExecution(branchId,executionId,false);}catch(DTO_AccessPolicy.AccessException e){throw error('Execução indisponível.');}
        requireFields(BASE);
        List<DTO_TestExecution__c> rows=[
            SELECT Id,OwnerId,Branch__c,Target__c,State__c,RemoteJobId__c,RunResultId__c,
                CredentialSnapshot__c,OrgIdSnapshot__c,MethodsCompleted__c,SnapshotManifest__c,
                CoverageManifest__c,RetentionDays__c,CompletedAt__c,CreatedDate,CollectCoverage__c,
                Name,TestLevel__c,ExecutionPhase__c,ClassName__c,MethodsEnqueued__c,MethodsFailed__c,DeploymentEvidence__c
            FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId WITH SYSTEM_MODE LIMIT 1
        ];
        if(rows.isEmpty()||((terminalOnly==true||rows[0].OwnerId!=UserInfo.getUserId())&&!TERMINAL.contains(rows[0].State__c)))
            throw error('Execução indisponível.');
        return rows[0];
    }
    public static void requireComparisonFields(){
        requireFields(BASE+REGRESSION+',RemoteJobId__c');
    }
    // Find only Branch identities represented in the selected interval, then recheck
    // native visibility in bounded batches. No unauthorized run ID/count/cursor leaves Apex.
    private static Set<Id> allowedBranches(Datetime fromTime,Datetime reference){
        Id actor=UserInfo.getUserId();
        Set<String> terminal=TERMINAL;
        List<AggregateResult> groups=[SELECT Branch__c FROM DTO_TestExecution__c
            WHERE Branch__c!=null AND CreatedDate>=:fromTime AND CreatedDate<=:reference
            AND (OwnerId=:actor OR State__c IN :terminal)
            WITH SYSTEM_MODE GROUP BY Branch__c LIMIT 2000];
        if(groups.size()>=2000)throw error('Muitas Branches no período. Reduza o intervalo.');
        Set<Id> allowed=new Set<Id>(),batch=new Set<Id>();
        for(AggregateResult entry:groups){
            batch.add((Id)entry.get('Branch__c'));
            if(batch.size()==200){allowed.addAll(DTO_AccessPolicy.visibleBranches(batch));batch.clear();}
        }
        if(!batch.isEmpty())allowed.addAll(DTO_AccessPolicy.visibleBranches(batch));
        return allowed;
    }
    public static Map<String,Object> historyPage(Id branchId,Boolean allBranches,Integer days,Id afterId,Datetime asOf){
        String fields=projection(false);
        Datetime reference=asOf==null?System.now():asOf,fromTime=reference.addDays(-days);
        Set<Id> branches=new Set<Id>();
        if(allBranches==true)branches=allowedBranches(fromTime,reference);
        else{DTO_AccessPolicy.requireBranch(branchId);branches.add(branchId);}
        Map<String,Object> params=binds(branches,null);params.put('fromTime',fromTime);params.put('reference',reference);params.put('afterId',afterId);
        if(afterId!=null){
            List<DTO_TestExecution__c> cursor=Database.queryWithBinds('SELECT Id FROM DTO_TestExecution__c WHERE Id=:afterId AND Branch__c IN :branches AND CreatedDate>=:fromTime AND CreatedDate<=:reference'+scoped()+' LIMIT 1',params,AccessLevel.SYSTEM_MODE);
            if(cursor.isEmpty())throw error('Cursor indisponível.');
        }
        String query='SELECT '+fields+',OwnerId,DeploymentEvidence__c FROM DTO_TestExecution__c WHERE Branch__c IN :branches AND CreatedDate>=:fromTime AND CreatedDate<=:reference'+scoped();
        if(afterId!=null)query+=' AND Id>:afterId';
        List<DTO_TestExecution__c> rows=Database.queryWithBinds(query+' ORDER BY Id LIMIT 51',params,AccessLevel.SYSTEM_MODE);
        Boolean more=rows.size()>50;
        if(more)rows.remove(50);
        labels(rows);
        Map<Id,User> requesters=requesterLabels(rows);
        Set<Id> rowBranches=new Set<Id>(),logIds=new Set<Id>();
        Map<Id,Id> byRun=new Map<Id,Id>();
        for(DTO_TestExecution__c row:rows){
            rowBranches.add(row.Branch__c);
            try{
                if(String.isBlank(row.DeploymentEvidence__c))continue;
                Map<String,Object> evidence=(Map<String,Object>)JSON.deserializeUntyped(row.DeploymentEvidence__c);
                Id logId=Id.valueOf((String)evidence.get('id'));
                if(logId.getSObjectType()==Flosum__Metadata_Log__c.SObjectType){logIds.add(logId);byRun.put(row.Id,logId);}
            }catch(Exception ignored){}
        }
        Map<Id,Flosum__Branch__c> names=new Map<Id,Flosum__Branch__c>([SELECT Id,Name FROM Flosum__Branch__c WHERE Id IN :rowBranches WITH USER_MODE]);
        Set<Id> visibleLogs=new Set<Id>();
        if(!logIds.isEmpty()&&Flosum__Metadata_Log__c.SObjectType.getDescribe().isAccessible())
            for(Flosum__Metadata_Log__c log:[SELECT Id FROM Flosum__Metadata_Log__c WHERE Id IN :logIds WITH USER_MODE])visibleLogs.add(log.Id);
        List<Map<String,Object>> items=new List<Map<String,Object>>();
        for(DTO_TestExecution__c row:rows){
            if(!names.containsKey(row.Branch__c))throw error('Acesso à Branch alterado. Atualize o histórico.');
            Map<String,Object> item=DTO_DashboardService.sharedSummary(row,names.get(row.Branch__c).Name,visibleLogs.contains(byRun.get(row.Id))?row.DeploymentEvidence__c:null);
            item.put('isOwner',row.OwnerId==UserInfo.getUserId());
            User who=requesters.get((Id)row.getPopulatedFieldsAsMap().get('CreatedById'));
            item.put('requesterName',who==null?null:who.Name);
            items.add(item);
        }
        return new Map<String,Object>{'items'=>items,'nextCursor'=>more?rows[rows.size()-1].Id:null,'asOf'=>reference,'fromTime'=>fromTime,'scanned'=>rows.size()};
    }
}
