@IsTest private class DTO_DashboardServiceTest {
    @IsTest static void validatesPaginationAndReadsUserMode(){
        DTO_DashboardService.validate(30,null,null);
        for(Integer days:new List<Integer>{0,31,null}){
            try{DTO_DashboardService.validate(days,null,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Período'));}
        }
        try{DTO_DashboardService.validate(30,UserInfo.getUserId(),System.now());System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('Cursor'));}
        try{DTO_DashboardService.validate(30,null,System.now().addDays(1));System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('referência'));}
        Map<String,Object> result=DTO_DashboardService.readPage(null,true,30,null,null);
        System.assertEquals(0,((List<Map<String,Object>>)result.get('items')).size());
        System.assertEquals(null,result.get('nextCursor'));
        System.assertNotEquals(null,result.get('asOf'));
        result=DTO_DashboardService.readPage(null,false,7,null,(Datetime)result.get('asOf'));
        System.assertEquals(0,result.get('scanned'));
    }
    @IsTest static void summarizesConfirmedCountersAndHistoricalAssociation(){
        DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='Failed',ExecutionPhase__c='Post-Deployment',
            TestLevel__c='RunLocalTests',MethodsCompleted__c=5,MethodsEnqueued__c=5,MethodsFailed__c=1,
            CompletedAt__c=System.now().addSeconds(90),CollectCoverage__c=true);
        insert as system run;
        run=[SELECT Id,Name,Branch__c,Target__c,Target__r.Name,State__c,TestLevel__c,ClassName__c,ExecutionPhase__c,
            CollectCoverage__c,MethodsEnqueued__c,MethodsCompleted__c,MethodsFailed__c,CreatedDate,CreatedById,CreatedBy.Name,CompletedAt__c
            FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
        Id logId=Id.valueOf(Flosum__Metadata_Log__c.SObjectType.getDescribe().getKeyPrefix()+'000000000001');
        String evidence=JSON.serialize(new Map<String,Object>{'id'=>logId,'postId'=>String.valueOf(run.Id)});
        Map<String,Object> row=DTO_DashboardService.summarize(run,'Fixture',evidence);
        System.assertEquals(UserInfo.getUserId(),row.get('requesterId'));System.assertNotEquals(null,row.get('requesterName'));System.assertEquals(5,row.get('enqueued'));
        System.assertEquals(true,row.get('confirmed'));System.assertEquals(5,row.get('methods'));System.assertEquals(1,row.get('failed'));
        System.assertEquals(String.valueOf(logId),row.get('deploymentId'));
        System.assert((Decimal)row.get('elapsedSeconds')>0);
        run.MethodsEnqueued__c=6;row=DTO_DashboardService.summarize(run,'Fixture','invalid');
        System.assertEquals(false,row.get('confirmed'));System.assertEquals(null,row.get('deploymentId'));
        run.State__c='Running';run.CompletedAt__c=null;row=DTO_DashboardService.summarize(run,'Fixture',null);
        System.assertEquals(null,row.get('elapsedSeconds'));
        System.assertEquals(false,row.get('confirmed'));
    }
    @IsTest static void pagesDoNotExposeExecutionsWithoutVisibleBranch(){
        List<DTO_TestExecution__c> runs=new List<DTO_TestExecution__c>();
        for(Integer i=0;i<51;i++)runs.add(new DTO_TestExecution__c(State__c='Passed'));
        insert as system runs;
        Map<String,Object> first=DTO_DashboardService.readPage(null,false,30,null,null);
        System.assertEquals(50,first.get('scanned'));
        System.assertEquals(0,((List<Map<String,Object>>)first.get('items')).size());
        System.assertNotEquals(null,first.get('nextCursor'));
        Map<String,Object> next=DTO_DashboardService.readPage(null,false,30,(Id)first.get('nextCursor'),(Datetime)first.get('asOf'));
        System.assertEquals(1,next.get('scanned'));
        System.assertEquals(null,next.get('nextCursor'));
    }
    @IsTest static void projectsOnlyAuthorizedRows(){
        DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='Passed');
        insert as system run;
        run=[SELECT Id,Name,Branch__c,Target__c,Target__r.Name,State__c,TestLevel__c,ClassName__c,ExecutionPhase__c,
            CollectCoverage__c,MethodsEnqueued__c,MethodsCompleted__c,MethodsFailed__c,CreatedDate,CreatedById,CreatedBy.Name,CompletedAt__c,DeploymentEvidence__c
            FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
        Id branchId=Id.valueOf(Flosum__Branch__c.SObjectType.getDescribe().getKeyPrefix()+'000000000001');
        run.Branch__c=branchId;
        List<DTO_TestExecution__c> rows=new List<DTO_TestExecution__c>{run};
        Map<Id,Flosum__Branch__c> visible=new Map<Id,Flosum__Branch__c>{branchId=>new Flosum__Branch__c(Id=branchId)};
        Map<Id,DTO_TestExecution__c> internal=new Map<Id,DTO_TestExecution__c>{run.Id=>run};
        System.assertEquals(1,DTO_DashboardService.projectRows(rows,visible,internal).size());
        visible.clear();System.assertEquals(0,DTO_DashboardService.projectRows(rows,visible,internal).size());
    }
}
