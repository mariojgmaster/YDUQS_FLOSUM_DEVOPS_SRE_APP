public with sharing class DTO_DashboardService {
    private static final Integer PAGE_SIZE=50;
    private static AuraHandledException error(String message){
        AuraHandledException e=new AuraHandledException(message);e.setMessage(message);return e;
    }
    @TestVisible private static void validate(Integer days,Id afterId,Datetime asOf){
        Set<Integer> allowed=new Set<Integer>{7,30,90,180,365,730};
        if(!allowed.contains(days))throw error('Período inválido.');
        if(afterId!=null&&(afterId.getSObjectType()!=DTO_TestExecution__c.SObjectType||asOf==null))
            throw error('Cursor inválido.');
        if(asOf!=null&&asOf>System.now().addSeconds(5))throw error('Data de referência inválida.');
    }
    public static Map<String,Object> readPage(Id branchId,Boolean allBranches,Integer days,Id afterId,Datetime asOf){
        validate(days,afterId,asOf);
        Datetime reference=asOf==null?System.now():asOf;
        Datetime fromTime=reference.addDays(-days);
        Id actor=UserInfo.getUserId();
        String fields='Id,Name,Branch__c,Target__c,Target__r.Name,State__c,ClassName__c,MethodsEnqueued__c,MethodsCompleted__c,MethodsFailed__c,CreatedDate,CompletedAt__c';
        if(DTO_TestExecution__c.TestLevel__c.getDescribe().isAccessible())fields+=',TestLevel__c';
        if(DTO_TestExecution__c.ExecutionPhase__c.getDescribe().isAccessible())fields+=',ExecutionPhase__c';
        if(DTO_TestExecution__c.CollectCoverage__c.getDescribe().isAccessible())fields+=',CollectCoverage__c';
        if(DTO_TestExecution__c.CreatedById.getDescribe().isAccessible())fields+=',CreatedById';
        if(User.SObjectType.getDescribe().isAccessible()&&User.Name.getDescribe().isAccessible()&&DTO_TestExecution__c.CreatedById.getDescribe().isAccessible())fields+=',CreatedBy.Name';
        String soql='SELECT '+fields+' FROM DTO_TestExecution__c WHERE OwnerId = :actor AND CreatedDate >= :fromTime AND CreatedDate <= :reference';
        if(allBranches!=true)soql+=' AND Branch__c = :branchId';
        else soql+=' AND Branch__c != null';
        if(afterId!=null)soql+=' AND Id > :afterId';
        soql+=' ORDER BY Id LIMIT 51';
        List<DTO_TestExecution__c> runs=Database.queryWithBinds(soql,new Map<String,Object>{
            'actor'=>actor,'fromTime'=>fromTime,'reference'=>reference,'branchId'=>branchId,'afterId'=>afterId},AccessLevel.USER_MODE);
        Boolean more=runs.size()>PAGE_SIZE;
        if(more)runs.remove(PAGE_SIZE);
        Id cursor=more?runs[runs.size()-1].Id:null;
        Set<Id> branchIds=new Set<Id>();
        for(DTO_TestExecution__c run:runs)if(run.Branch__c!=null)branchIds.add(run.Branch__c);
        Map<Id,Flosum__Branch__c> visible=new Map<Id,Flosum__Branch__c>([
            SELECT Id,Name FROM Flosum__Branch__c WHERE Id IN :branchIds WITH USER_MODE
        ]);
        Set<Id> allowedIds=new Set<Id>();
        for(DTO_TestExecution__c run:runs)if(visible.containsKey(run.Branch__c))allowedIds.add(run.Id);
        // Internal evidence is read only for the same owner's already-authorized rows.
        Map<Id,DTO_TestExecution__c> internal=new Map<Id,DTO_TestExecution__c>([
            SELECT Id,DeploymentEvidence__c FROM DTO_TestExecution__c WHERE Id IN :allowedIds AND OwnerId=:actor WITH SYSTEM_MODE
        ]);
        return new Map<String,Object>{'items'=>projectRows(runs,visible,internal),'nextCursor'=>cursor,'asOf'=>reference,'fromTime'=>fromTime,'scanned'=>runs.size()};
    }
    @TestVisible private static List<Map<String,Object>> projectRows(List<DTO_TestExecution__c> runs,Map<Id,Flosum__Branch__c> visible,Map<Id,DTO_TestExecution__c> internal){
        List<Map<String,Object>> items=new List<Map<String,Object>>();
        for(DTO_TestExecution__c run:runs){
            if(!internal.containsKey(run.Id)||!visible.containsKey(run.Branch__c))continue;
            items.add(summarize(run,visible.get(run.Branch__c).Name,internal.get(run.Id).DeploymentEvidence__c));
        }
        return items;
    }
    @TestVisible private static Map<String,Object> summarize(DTO_TestExecution__c run,String branchName,String evidence){
        Map<String,Object> populated=run.getPopulatedFieldsAsMap();
        String phase=(String)populated.get('ExecutionPhase__c');
        User requester=(User)populated.get('CreatedBy');
        String deploymentId;
        if(!String.isBlank(evidence)){
            try{
                Map<String,Object> saved=(Map<String,Object>)JSON.deserializeUntyped(evidence);
                String candidate=(String)saved.get('id');
                if((String)saved.get('postId')==String.valueOf(run.Id)&&phase=='Post-Deployment'&&
                    !String.isBlank(candidate)&&Id.valueOf(candidate).getSObjectType()==Flosum__Metadata_Log__c.SObjectType)
                    deploymentId=String.valueOf(Id.valueOf(candidate));
            }catch(Exception ignored){deploymentId=null;}
        }
        Decimal elapsedSeconds;
        if(run.CompletedAt__c!=null&&run.CreatedDate!=null&&run.CompletedAt__c>=run.CreatedDate)
            elapsedSeconds=Decimal.valueOf(String.valueOf(run.CompletedAt__c.getTime()-run.CreatedDate.getTime()))/1000;
        Boolean confirmed=(run.State__c=='Passed'||run.State__c=='Failed')&&run.MethodsCompleted__c!=null&&
            run.MethodsEnqueued__c!=null&&run.MethodsCompleted__c>0&&run.MethodsCompleted__c==run.MethodsEnqueued__c&&
            run.MethodsFailed__c!=null&&run.MethodsFailed__c>=0&&run.MethodsFailed__c<=run.MethodsCompleted__c;
        return new Map<String,Object>{'id'=>run.Id,'name'=>run.Name,'branchId'=>run.Branch__c,'branchName'=>branchName,
            'targetId'=>run.Target__c,'targetName'=>run.Target__r==null?null:run.Target__r.Name,'state'=>run.State__c,
            'phase'=>phase,'scope'=>populated.get('TestLevel__c'),'className'=>run.ClassName__c,
            'createdAt'=>run.CreatedDate,'completedAt'=>run.CompletedAt__c,'elapsedSeconds'=>elapsedSeconds,
            'requesterId'=>populated.get('CreatedById'),'requesterName'=>requester==null?null:requester.Name,
            'enqueued'=>run.MethodsEnqueued__c,'methods'=>run.MethodsCompleted__c,'failed'=>run.MethodsFailed__c,'confirmed'=>confirmed,
            'coverageRequested'=>populated.get('CollectCoverage__c'),'deploymentId'=>deploymentId};
    }
}
