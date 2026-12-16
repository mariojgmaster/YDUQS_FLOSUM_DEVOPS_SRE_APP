@IsTest
private class DTO_ExecutionControllerTest {
    private static User operator() {
        Id actor=UserInfo.getUserId();
        PermissionSet ps=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Admin' LIMIT 1];
        System.runAs(new User(Id=actor)) {
            if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:actor AND PermissionSetId=:ps.Id]==0) {
                insert new PermissionSetAssignment(AssigneeId=actor,PermissionSetId=ps.Id);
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
    @IsTest static void cannotResumeUnknownJob() {
        System.runAs(operator()) {
            DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='UnknownSubmission',ActiveKey__c='00D000000000001');
            insert run;
            try { DTO_ExecutionController.resumeMonitoring(run.Id);System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('pausado'));}
        }
    }
}
