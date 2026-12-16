@IsTest
private class DTO_ExecutionControllerTest {
    private static User operator() {
        Id actor=UserInfo.getUserId();
        PermissionSet ps=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Admin' WITH SYSTEM_MODE LIMIT 1];
        System.runAs(new User(Id=actor)) {
            if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:actor AND PermissionSetId=:ps.Id WITH SYSTEM_MODE]==0) {
                Database.insert(new PermissionSetAssignment(AssigneeId=actor,PermissionSetId=ps.Id),AccessLevel.SYSTEM_MODE);
            }
        }
        return new User(Id=actor);
    }
    @IsTest static void rejectsMissingBranch() {
        System.runAs(operator()) {
            try { DTO_ExecutionController.startTest(null,null,'SampleTest');System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try { DTO_ExecutionController.listExecutions(null);System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }
    @IsTest static void persistsAndRejectsDuplicateWithoutGrantingRecordWrite() {
        System.runAs(operator()) {
            Test.startTest();
            DTO_TestExecution__c run = new DTO_TestExecution__c(
                State__c='Requested',ActiveKey__c='00D000000000001',ClassName__c='SampleTest');
            Id runId=DTO_ExecutionController.persistRequest(run);
            System.assertNotEquals(null,runId);
            try {
                DTO_ExecutionController.persistRequest(new DTO_TestExecution__c(
                    State__c='Requested',ActiveKey__c='00D000000000001'));
                System.assert(false,'Duplicate must be rejected');
            } catch(AuraHandledException e) { System.assert(e.getMessage().contains('Já existe')); }
            Test.stopTest();
            DTO_TestExecution__c saved=[SELECT State__c,ActiveKey__c FROM DTO_TestExecution__c WHERE Id=:runId WITH SYSTEM_MODE];
            System.assertEquals('OperationalError',saved.State__c);
            System.assertEquals(null,saved.ActiveKey__c);
        }
    }
    @IsTest static void cannotResumeUnknownJob() {
        System.runAs(operator()) {
            DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='UnknownSubmission',ActiveKey__c='00D000000000001');
            insert as system run;
            try { DTO_ExecutionController.resumeMonitoring(run.Id);System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('pausado'));}
        }
    }
}
