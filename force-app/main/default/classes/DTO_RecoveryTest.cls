@IsTest
private class DTO_RecoveryTest {
    private static DTO_TestExecution__c run(String state,String remote){
        DTO_TestExecution__c row=new DTO_TestExecution__c(State__c=state,RemoteJobId__c=remote,
            ActiveKey__c='00D000000000001',PollCount__c=10,MonitorJobId__c='707000000000009');
        insert as system row;return row;
    }
    @IsTest static void preservesSubmissionLockWhenRemoteIdIsUnknown(){
        DTO_TestExecution__c row=run('Requested',null);
        System.assert(DTO_Recovery.isStalled(row));
        System.assertEquals(false,DTO_Recovery.recoverKnown(row,false));
        row=[SELECT State__c,ActiveKey__c,MonitorJobId__c FROM DTO_TestExecution__c WHERE Id=:row.Id WITH SYSTEM_MODE];
        System.assertEquals('UnknownSubmission',row.State__c);
        System.assertNotEquals(null,row.ActiveKey__c);System.assertEquals(null,row.MonitorJobId__c);
    }
    @IsTest static void boundedRecoveryOnlyEnqueuesKnownJob(){
        DTO_TestExecution__c row=run('Running','707000000000001');
        DTO_Recovery.saveControl(row,new Map<String,Object>{'recoveries'=>3});
        System.assertEquals(false,DTO_Recovery.recoverKnown(row,false));
        System.assertEquals('MonitoringPaused',row.State__c);
        Test.startTest();
        Integer queuedBefore=Limits.getQueueableJobs();
        System.assert(DTO_Recovery.recoverKnown(row,true));
        System.assertEquals(queuedBefore+1,Limits.getQueueableJobs());
        DTO_TestExecution__c saved=[SELECT Id,State__c,MonitorJobId__c,RemoteJobId__c,MonitorData__c,ActiveKey__c,PollCount__c
            FROM DTO_TestExecution__c WHERE Id=:row.Id WITH SYSTEM_MODE];
        System.assertEquals('Running',saved.State__c);
        System.assertEquals(0,saved.PollCount__c);
        System.assertEquals('707000000000001',saved.RemoteJobId__c);
        System.assertEquals(0,DTO_Recovery.number(DTO_Recovery.control(saved),'recoveries'));
        // The Apex reference documents that enqueueJob may return null in test context.
        if(saved.MonitorJobId__c!=null){
            System.assert(DTO_Recovery.ownsJob(saved.MonitorJobId__c,Id.valueOf(saved.MonitorJobId__c)));
        }
        System.assert(DTO_Recovery.ownsJob('707000000000001',Id.valueOf('707000000000001')));
        System.assertEquals(false,DTO_Recovery.ownsJob('707000000000001',Id.valueOf('707000000000009')));
        System.assertEquals(false,DTO_Recovery.ownsJob('invalid',Id.valueOf('707000000000009')));
        System.assert(DTO_Recovery.ownsJob(null,null));
        Test.stopTest();
    }
    @IsTest static void recoveryRejectsMissingOrUnauthorizedBranch(){
        DTO_TestExecution__c row=run('Running','707000000000001');
        try{DTO_Recovery.recover(row.Id,true);System.assert(false);}
        catch(DTO_AccessPolicy.AccessException expected){System.assertEquals('DTO_ACCESS_DENIED',expected.getMessage());}
        System.assertEquals(false,DTO_Recovery.recover(UserInfo.getUserId(),false));
        System.assertEquals(false,DTO_Recovery.jobActive('not-a-job'));
    }
    @IsTest static void emptyRecoverySweepAndWatchdog(){
        System.assertEquals(false,DTO_Recovery.sweep());
        Datetime scheduledAt=Datetime.newInstance(2027,1,2,3,4,5);
        System.assertEquals('5 4 3 2 1 ? 2027',DTO_Recovery.cronFor(scheduledAt));
        System.assert(DTO_Recovery.ensureWatchdog());
        System.assertEquals(false,DTO_Recovery.jobActive(null));
        System.assertEquals(false,DTO_Recovery.recover(null,false));
        DTO_TestExecution__c row=run('Passed','707000000000001');
        System.assertEquals(false,DTO_Recovery.isStalled(row));
    }
    @IsTest static void finalizerCannotReplayUnknownPostOrOverrideNewWorker(){
        DTO_TestExecution__c row=run('Requested',null);
        DTO_Recovery.finishWorker(row.Id,Id.valueOf('707000000000008'),'UNHANDLED_EXCEPTION');
        row=[SELECT Id,State__c,MonitorJobId__c,ActiveKey__c FROM DTO_TestExecution__c WHERE Id=:row.Id WITH SYSTEM_MODE];
        System.assertEquals('Requested',row.State__c);
        DTO_Recovery.finishWorker(row.Id,Id.valueOf(row.MonitorJobId__c),'UNHANDLED_EXCEPTION');
        row=[SELECT Id,State__c,MonitorJobId__c,ActiveKey__c FROM DTO_TestExecution__c WHERE Id=:row.Id WITH SYSTEM_MODE];
        System.assertEquals('UnknownSubmission',row.State__c);System.assertNotEquals(null,row.ActiveKey__c);
    }
}
