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

    private class ExecutionMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res=new HttpResponse();
            res.setStatusCode(200);
            if (req.getMethod()=='POST') {
                System.assert(req.getEndpoint().contains('/tooling/runTestsAsynchronous/'));
                res.setBody('"707000000000001"');
            } else if (req.getEndpoint().contains('/tooling/query')) {
                res.setBody('{"records":[{"Id":"summary","Status":"Completed","MethodsEnqueued":1,"MethodsCompleted":1,"MethodsFailed":0}]}');
            } else {
                res.setBody('{"records":[{"Id":"00D000000000001","IsSandbox":false,"OrganizationType":"Developer Edition"}]}');
            }
            return res;
        }
    }
    private static Id createBranch() {
        Flosum__Branch__c branchRecord=new Flosum__Branch__c(Flosum__Branch_Name__c='DTO Unit Test Branch');
        insert as system branchRecord;
        return branchRecord.Id;
    }
    private static Id createTarget() {
        Flosum__Organisation__c org=new Flosum__Organisation__c(Name='DTO Mock Org',Flosum__Organisation_ID__c='00D000000000001');
        insert as system org;
        DTO_TestTarget__c target=new DTO_TestTarget__c(Name='DTO Mock Target',
            Organization__c=org.Id,NamedCredential__c='DTO_Test',Enabled__c=true);
        insert as system target;
        return target.Id;
    }
    @IsTest static void startsOneClassAndListsItsHistory() {
        System.runAs(operator()) {
            Id branchId=createBranch();
            Id targetId=createTarget();
            try { DTO_ExecutionController.startTest(branchId,targetId,'Bad,Class'); System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('única classe'));}
            try { DTO_ExecutionController.startTest(branchId,null,'SampleTest'); System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Target'));}
            Test.setMock(HttpCalloutMock.class,new ExecutionMock());
            Test.startTest();
            Id executionId=DTO_ExecutionController.startTest(branchId,targetId,'SampleTest');
            List<DTO_TestExecution__c> runs=DTO_ExecutionController.listExecutions(branchId);
            System.assertEquals(1,runs.size());
            System.assertEquals(executionId,runs[0].Id);
            System.assertEquals('Requested',runs[0].State__c);
            Test.stopTest();
            DTO_TestExecution__c saved=[SELECT State__c,RemoteJobId__c,ActiveKey__c
                FROM DTO_TestExecution__c WHERE Id=:executionId WITH SYSTEM_MODE];
            System.assertEquals('Queued',saved.State__c);
            System.assertEquals(Id.valueOf('707000000000001'),Id.valueOf(saved.RemoteJobId__c));
            System.assertNotEquals(null,saved.ActiveKey__c);
        }
    }
    @IsTest static void resumesKnownPausedJobAndPersistsCounts() {
        System.runAs(operator()) {
            Id branchId=createBranch();
            Id targetId=createTarget();
            String canonical=DTO_TestRunner.canonicalOrg('00D000000000001');
            DTO_TestExecution__c run=new DTO_TestExecution__c(Branch__c=branchId,Target__c=targetId,
                ClassName__c='SampleTest',State__c='MonitoringPaused',ActiveKey__c=canonical,
                OrgIdSnapshot__c=canonical,CredentialSnapshot__c='DTO_Test',
                RemoteJobId__c='707000000000001',PollCount__c=30);
            insert as system run;
            Test.setMock(HttpCalloutMock.class,new ExecutionMock());
            Test.startTest();
            DTO_ExecutionController.resumeMonitoring(run.Id);
            Test.stopTest();
            DTO_TestExecution__c saved=[SELECT State__c,MethodsEnqueued__c,MethodsCompleted__c,
                MethodsFailed__c,ActiveKey__c FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
            System.assertEquals('Passed',saved.State__c);
            System.assertEquals(1,saved.MethodsCompleted__c);
            System.assertEquals(0,saved.MethodsFailed__c);
            System.assertEquals(null,saved.ActiveKey__c);
        }
    }
}
