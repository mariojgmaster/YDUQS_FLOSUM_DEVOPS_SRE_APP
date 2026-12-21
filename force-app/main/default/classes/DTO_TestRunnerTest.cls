@IsTest
private class DTO_TestRunnerTest {
    private static final String ORG = '00D000000000001';
    private static final String JOB = '707000000000001';
    private class RemoteMock implements HttpCalloutMock {
        String remoteOrg; Boolean sandbox; Integer postCode; String postBody; String summary; String edition = 'Enterprise Edition';
        String expectedLevel = 'RunSpecifiedTests'; Boolean coverage = false; Integer posts = 0;
        Integer queryCode=200; Integer patches=0; Integer patchCode=204; String queueBody='{"records":[]}';
        RemoteMock(String org, Boolean sb, Integer code, String body, String summary) {
            remoteOrg=org; sandbox=sb; postCode=code; postBody=body; this.summary=summary;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res=new HttpResponse();
            res.setStatusCode(200);
            System.assert(req.getEndpoint().startsWith('callout:DTO_Test/services/data/v67.0/'));
            if(req.getMethod()=='POST') {
                Map<String,Object> body=(Map<String,Object>)JSON.deserializeUntyped(req.getBody());
                posts++;
                System.assertEquals(expectedLevel,body.get('testLevel'));
                if (expectedLevel == 'RunLocalTests') System.assert(!body.containsKey('classNames'));
                else System.assertEquals('SampleTest',body.get('classNames'));
                System.assertEquals(coverage ? 'false' : 'true',body.get('skipCodeCoverage'));
                System.assertEquals('Apex',((List<Object>)body.get('testCategory'))[0]);
                System.assert(!body.containsKey('maxFailedTests'));
                res.setStatusCode(postCode); res.setBody(postBody);
            } else if(req.getEndpoint().endsWith('/v67.0/')){
                res.setBody(JSON.serialize(new Map<String,Object>{'identity'=>'https://fixture.invalid/id/'+remoteOrg+'/005000000000001'}));
            } else if(req.getMethod()=='PATCH'){
                patches++;
                System.assert(req.getEndpoint().endsWith('/tooling/sobjects/ApexTestQueueItem/709000000000001'));
                System.assertEquals('Aborted',((Map<String,Object>)JSON.deserializeUntyped(req.getBody())).get('Status'));
                res.setStatusCode(patchCode);res.setBody('');
            } else if(req.getEndpoint().contains('/tooling/query')) {
                res.setStatusCode(queryCode);
                if(req.getEndpoint().contains('ApexTestQueueItem')){
                    System.assert(req.getEndpoint().contains('ParentJobId'));res.setBody(queueBody);
                }else{
                    System.assert(req.getEndpoint().contains('ApexTestRunResult'));res.setBody(summary);
                }
            } else {
                res.setBody(JSON.serialize(new Map<String,Object>{'records'=>new List<Object>{
                    new Map<String,Object>{'Id'=>remoteOrg,'IsSandbox'=>sandbox,'OrganizationType'=>edition}}}));
            }
            return res;
        }
    }
    private static DTO_TestExecution__c sample(String state) {
        return new DTO_TestExecution__c(State__c=state,ClassName__c='SampleTest',
            CredentialSnapshot__c='DTO_Test',OrgIdSnapshot__c=DTO_TestRunner.canonicalOrg(ORG),
            ActiveKey__c=DTO_TestRunner.canonicalOrg(ORG),PollCount__c=0,
            RemoteJobId__c=state=='Requested'?null:JOB);
    }
    private static void mock(String org,Boolean sb,Integer code,String body,String summary) {
        Test.setMock(HttpCalloutMock.class,new RemoteMock(org,sb,code,body,summary));
    }
    @IsTest static void acceptedJob() {
        mock(ORG,true,200,JSON.serialize(JOB),'{"records":[]}');
        DTO_TestExecution__c run=sample('Requested');
        System.assert(DTO_TestRunner.advance(run));
        System.assertEquals('Queued',run.State__c);
        System.assertEquals(Id.valueOf(JOB),Id.valueOf(run.RemoteJobId__c));
        System.assertNotEquals(null,run.ActiveKey__c);
    }
    @IsTest static void rejectsOtherOrgIncludingProduction() {
        mock('00D000000000002',true,200,JSON.serialize(JOB),'{"records":[]}');
        DTO_TestExecution__c run=sample('Requested');
        System.assertEquals(false,DTO_TestRunner.advance(run));
        System.assertEquals('OperationalError',run.State__c); System.assertEquals(null,run.ActiveKey__c);
        mock('00D000000000002',false,200,JSON.serialize(JOB),'{"records":[]}');
        run=sample('Requested');
        System.assertEquals(false,DTO_TestRunner.advance(run)); System.assertEquals('OperationalError',run.State__c);
    }
    @IsTest static void acceptsProductionSingleAndLocalTestsAndMonitorsWithoutResubmission(){
        RemoteMock remote=new RemoteMock(ORG,false,200,JSON.serialize(JOB),'{"records":[]}');
        Test.setMock(HttpCalloutMock.class,remote);
        DTO_TestExecution__c singleRun=sample('Requested');
        System.assert(DTO_TestRunner.advance(singleRun));System.assertEquals('Queued',singleRun.State__c);
        System.assertEquals(1,remote.posts);System.assertNotEquals(null,singleRun.ActiveKey__c);
        remote.expectedLevel='RunLocalTests';remote.coverage=true;
        DTO_TestExecution__c localRun=sample('Requested');localRun.ClassName__c=null;localRun.TestLevel__c='RunLocalTests';localRun.CollectCoverage__c=true;
        System.assert(DTO_TestRunner.advance(localRun));System.assertEquals(2,remote.posts);
        remote.summary='{"records":[{"Id":"05m000000000001","Status":"Processing","MethodsEnqueued":6000,"MethodsCompleted":3000,"MethodsFailed":0}]}';
        System.assert(DTO_TestRunner.advance(localRun));System.assertEquals('Running',localRun.State__c);
        System.assertEquals(3000,localRun.MethodsCompleted__c);System.assertEquals(2,remote.posts);
    }
    @IsTest static void acceptsDeveloperEditionOnlyWhenIdentityMatches() {
        RemoteMock demo = new RemoteMock(ORG,false,200,JSON.serialize(JOB),'{"records":[]}');
        demo.edition = 'Developer Edition';
        Test.setMock(HttpCalloutMock.class,demo);
        DTO_TestExecution__c run=sample('Requested');
        System.assert(DTO_TestRunner.advance(run));
        System.assertEquals('Queued',run.State__c);
    }
    @IsTest static void doesNotRetryAmbiguousPost() {
        mock(ORG,true,503,'{}','{"records":[]}');
        DTO_TestExecution__c run=sample('Requested');
        System.assertEquals(false,DTO_TestRunner.advance(run)); System.assertEquals('UnknownSubmission',run.State__c);
        System.assertNotEquals(null,run.ActiveKey__c);
        Map<String,Object> data=DTO_Recovery.control(run);
        System.assertEquals('POST_HTTP_UNCONFIRMED',data.get('submissionDiagnostic'));
        System.assertEquals(503,data.get('submissionHttpStatus'));
        System.assertNotEquals(null,data.get('submissionStartedAt'));
        System.assertEquals(Id.valueOf('005000000000001'),Id.valueOf((String)data.get('submissionPrincipal')));
    }
    @IsTest static void explicitRejectionReleasesLock() {
        mock(ORG,true,403,'{}','{"records":[]}');
        DTO_TestExecution__c run=sample('Requested');
        System.assertEquals(false,DTO_TestRunner.advance(run)); System.assertEquals('OperationalError',run.State__c);
        System.assertEquals(null,run.ActiveKey__c);
    }
    @IsTest static void monitorsAndCompletes() {
        DTO_TestExecution__c run=sample('Queued');
        mock(ORG,true,200,'{}','{"records":[{"Id":"05m000000000001","Status":"Processing","MethodsEnqueued":2,"MethodsCompleted":1,"MethodsFailed":0}]}');
        System.assert(DTO_TestRunner.advance(run)); System.assertEquals('Running',run.State__c);
        mock(ORG,true,200,'{}','{"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":2,"MethodsCompleted":2,"MethodsFailed":0}]}');
        System.assertEquals(false,DTO_TestRunner.advance(run)); System.assertEquals('CompletedUnverified',run.State__c);
        System.assertEquals(null,run.ActiveKey__c);
    }
    @IsTest static void distinguishesFailureAndIncompleteCounts() {
        DTO_TestExecution__c run=sample('Running');
        mock(ORG,true,200,'{}','{"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":2,"MethodsCompleted":2,"MethodsFailed":1}]}');
        System.assertEquals(false,DTO_TestRunner.advance(run));System.assertEquals('Failed',run.State__c);
        run=sample('Running');
        mock(ORG,true,200,'{}','{"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":2,"MethodsCompleted":1,"MethodsFailed":0}]}');
        System.assert(DTO_TestRunner.advance(run));System.assertEquals('Running',run.State__c);
        System.assertEquals(false,DTO_TestRunner.advance(run));System.assertEquals('CompletedUnverified',run.State__c);
    }
    @IsTest static void pausesWithoutReleasingLock() {
        DTO_TestExecution__c run=sample('Queued');run.PollCount__c=29;
        mock(ORG,true,200,'{}','{"records":[]}');
        System.assertEquals(false,DTO_TestRunner.advance(run));System.assertEquals('MonitoringPaused',run.State__c);
        System.assertNotEquals(null,run.ActiveKey__c);
    }
    @IsTest static void workerHandlesMissingConfiguration() {
        DTO_TestExecution__c run=sample('Requested');
        insert as system run;
        Test.startTest();System.enqueueJob(new DTO_TestRunner(run.Id));Test.stopTest();
        run=[SELECT State__c,ActiveKey__c FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
        System.assertEquals('OperationalError',run.State__c);System.assertEquals(null,run.ActiveKey__c);
    }
    @IsTest static void uniqueActiveKey() {
        DTO_TestExecution__c first=sample('Requested');insert as system first;
        Database.SaveResult result=Database.insert(sample('Requested'),false,AccessLevel.SYSTEM_MODE);
        System.assertEquals(false,result.isSuccess());System.assertEquals(StatusCode.DUPLICATE_VALUE,result.getErrors()[0].getStatusCode());
        first.ActiveKey__c=null;update as system first; Database.insert(sample('Requested'), AccessLevel.SYSTEM_MODE);
    }
    @IsTest static void validatesInputs() {
        System.assert(DTO_TestRunner.validClass('SampleTest'));
        System.assert(DTO_TestRunner.validClass('ns.SampleTest'));
        System.assertEquals(false,DTO_TestRunner.validClass('A,B'));
        System.assertEquals(false,DTO_TestRunner.validClass(''));
        System.assertEquals(false,DTO_TestRunner.validCredential('DTO_Test/path'));
        System.assert(DTO_TestRunner.validCredential('DTO_Test'));
    }
    @IsTest static void localTestsPayloadAndAdaptivePolling() {
        RemoteMock localMock = new RemoteMock(ORG,true,200,JSON.serialize(JOB),'{"records":[]}');
        localMock.expectedLevel='RunLocalTests'; localMock.coverage=true;
        Test.setMock(HttpCalloutMock.class,localMock);
        DTO_TestExecution__c run=sample('Requested');
        run.ClassName__c=null;run.TestLevel__c='RunLocalTests';run.CollectCoverage__c=true;
        System.assert(DTO_TestRunner.advance(run));
        System.assertEquals('Queued',run.State__c);
        System.assertEquals(1,localMock.posts);
        System.assertEquals(1,DTO_TestRunner.pollDelay(run));
        run.PollCount__c=30;
        System.assert(DTO_TestRunner.advance(run));
        System.assertEquals(2,DTO_TestRunner.pollDelay(run));
        run.PollCount__c=89;
        System.assertEquals(5,DTO_TestRunner.pollDelay(run));
        System.assertEquals(false,DTO_TestRunner.advance(run));
        System.assertEquals('MonitoringPaused',run.State__c);
        System.assertNotEquals(null,run.ActiveKey__c);
        System.assertEquals(1,localMock.posts);
    }
    @IsTest static void rejectsInvalidLocalScopeWithoutPost() {
        DTO_TestExecution__c run=sample('Requested');
        run.TestLevel__c='RunLocalTests';
        mock(ORG,true,200,JSON.serialize(JOB),'{"records":[]}');
        System.assertEquals(false,DTO_TestRunner.advance(run));
        System.assertEquals('OperationalError',run.State__c);
        run=sample('Requested');run.TestLevel__c='RunAllTestsInOrg';
        System.assertEquals(false,DTO_TestRunner.advance(run));
        System.assertEquals('OperationalError',run.State__c);
    }
    @IsTest static void automaticArchiveRequiresConfirmedTerminalExecution(){
        Id branchContext=UserInfo.getUserId();
        for(String state:new List<String>{'Passed','Failed','Aborted','CompletedUnverified'})
            System.assert(DTO_TestRunner.autoArchiveEligible(state,JOB,2,branchContext));
        for(String state:new List<String>{'Requested','Queued','Running','MonitoringPaused','UnknownSubmission','OperationalError'})
            System.assertEquals(false,DTO_TestRunner.autoArchiveEligible(state,JOB,2,branchContext));
        System.assertEquals(false,DTO_TestRunner.autoArchiveEligible('Passed',JOB,2,null));
        System.assertEquals(false,DTO_TestRunner.autoArchiveEligible('Passed','invalid',2,branchContext));
        System.assertEquals(false,DTO_TestRunner.autoArchiveEligible('Passed',JOB,null,branchContext));
        System.assertEquals(false,DTO_TestRunner.autoArchiveEligible('Passed',JOB,0,branchContext));
    }
    @IsTest static void archiveKickoffDoesNotAlterTerminalTestOutcome(){
        DTO_TestExecution__c run=sample('Passed');
        run.ActiveKey__c=null;run.MethodsCompleted__c=2;run.CompletedAt__c=System.now();
        insert as system run;
        Test.startTest();
        System.assert(DTO_TestRunner.tryEnqueueArchive(run.Id));
        DTO_TestExecution__c pending=[SELECT State__c,MethodsCompleted__c,SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
        System.assertEquals('Passed',pending.State__c);
        System.assertEquals('Collecting',DTO_ResultArchive.status(pending).get('state'));
        Test.stopTest();
        DTO_TestExecution__c saved=[SELECT State__c,MethodsCompleted__c,SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
        // Missing Branch is intentionally rejected by the real archive worker.
        System.assertEquals('Paused',DTO_ResultArchive.status(saved).get('state'));
        System.assertEquals('Passed',saved.State__c);
        System.assertEquals(2,saved.MethodsCompleted__c);
    }
    @IsTest static void archiveSetupFailureDoesNotRollbackPriorResult(){
        DTO_TestExecution__c run=sample('Passed');
        run.ActiveKey__c=null;run.MethodsCompleted__c=2;run.CompletedAt__c=System.now();
        run.SnapshotManifest__c='invalid json';
        insert as system run;
        Test.startTest();
        System.assertEquals(false,DTO_TestRunner.tryEnqueueArchive(run.Id));
        Test.stopTest();
        DTO_TestExecution__c saved=[SELECT State__c,MethodsCompleted__c,SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
        System.assertEquals('Passed',saved.State__c);
        System.assertEquals(2,saved.MethodsCompleted__c);
        System.assertEquals('invalid json',saved.SnapshotManifest__c);
    }
    @IsTest static void reconcilingRealisticLargeRunNeverInventsPass(){
        DTO_TestExecution__c run=sample('Running');run.TestLevel__c='RunLocalTests';
        RemoteMock remote=new RemoteMock(ORG,true,200,'{}',
            '{"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":3258,"MethodsCompleted":3216,"MethodsFailed":0}]}');
        remote.queueBody='{"records":[{"Id":"709000000000001","Status":"Failed"}]}';
        Test.setMock(HttpCalloutMock.class,remote);
        System.assert(DTO_TestRunner.advance(run));System.assertNotEquals(null,run.ActiveKey__c);
        System.assertEquals(3216,run.MethodsCompleted__c);
        System.assertEquals(false,DTO_TestRunner.advance(run));
        System.assertEquals('CompletedUnverified',run.State__c);
        System.assert(run.Message__c.contains('42 métodos'));
        System.assertEquals(0,remote.posts);
        System.assertEquals(2,DTO_Recovery.number(DTO_Recovery.control(run),'terminalSamples'));
        System.assertEquals(null,run.ActiveKey__c);
    }
    @IsTest static void retriesTransientFailuresAndRefreshesTerminalCounts(){
        DTO_TestExecution__c run=sample('Running');run.TestLevel__c='RunLocalTests';
        RemoteMock remote=new RemoteMock(ORG,true,200,'{}',
            '{"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":3258,"MethodsCompleted":3216,"MethodsFailed":0}]}');
        remote.queryCode=503;Test.setMock(HttpCalloutMock.class,remote);
        for(Integer i=0;i<3;i++)System.assert(DTO_TestRunner.advance(run));
        System.assertEquals(4,DTO_TestRunner.pollDelay(run));
        System.assertEquals(3,DTO_Recovery.number(DTO_Recovery.control(run),'remoteErrors'));
        System.assertEquals('GET HTTP 503',DTO_Recovery.control(run).get('lastErrorCode'));
        remote.queryCode=200;
        System.assert(DTO_TestRunner.advance(run));
        System.assertEquals(1,DTO_TestRunner.pollDelay(run));
        remote.summary='{"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":3258,"MethodsCompleted":3258,"MethodsFailed":0}]}';
        System.assertEquals(false,DTO_TestRunner.advance(run));System.assertEquals('CompletedUnverified',run.State__c);
        System.assertEquals(0,remote.posts);
    }
    @IsTest static void abortDoesNotInventTerminalStateAndOnlyTouchesKnownJob(){
        DTO_TestExecution__c run=sample('Running');
        DTO_Recovery.saveControl(run,new Map<String,Object>{'abortRequested'=>true});
        RemoteMock remote=new RemoteMock(ORG,false,200,'{}',
            '{"records":[{"Id":"05m000000000001","Status":"Processing","MethodsEnqueued":3258,"MethodsCompleted":1000,"MethodsFailed":0}]}');
        remote.queueBody='{"records":[{"Id":"709000000000001","ParentJobId":"707000000000002","Status":"Queued"}]}';
        Test.setMock(HttpCalloutMock.class,remote);
        System.assert(DTO_TestRunner.advance(run));System.assertEquals(0,remote.patches);
        remote.queueBody='{"records":[{"Id":"709000000000001","ParentJobId":"707000000000001","Status":"Queued"}]}';
        remote.patchCode=403;
        System.assert(DTO_TestRunner.advance(run));System.assertEquals(1,remote.patches);
        System.assertEquals('Running',run.State__c);System.assertNotEquals(null,run.ActiveKey__c);
        remote.patchCode=204;
        System.assert(DTO_TestRunner.advance(run));System.assertEquals(2,remote.patches);
        System.assertEquals('Running',run.State__c);
        remote.summary='{"records":[{"Id":"05m000000000001","Status":"Aborted","MethodsEnqueued":3258,"MethodsCompleted":1000,"MethodsFailed":0}]}';
        System.assertEquals(false,DTO_TestRunner.advance(run));System.assertEquals('Aborted',run.State__c);
        System.assertEquals(0,remote.posts);System.assertEquals(null,run.ActiveKey__c);
    }
    @IsTest static void recognizesOnlyExactResponseIds(){
        System.assertEquals(JOB,DTO_TestRunner.responseJob(JSON.serialize(JOB)));
        System.assertEquals(JOB,DTO_TestRunner.responseJob(JOB));
        System.assertEquals(JOB,DTO_TestRunner.responseJob(JSON.serialize(new Map<String,Object>{'jobId'=>JOB})));
        System.assertEquals(null,DTO_TestRunner.responseJob(JSON.serialize(new Map<String,Object>{'jobId'=>JOB,'id'=>'707000000000002'})));
        System.assertEquals(null,DTO_TestRunner.responseJob('error '+JOB));
        System.assertEquals(null,DTO_TestRunner.responseJob('{"success":false,"jobId":"707000000000001"}'));
        RemoteMock remote=new RemoteMock(ORG,true,200,'{}','{"records":[]}');
        Test.setMock(HttpCalloutMock.class,remote);
        DTO_TestExecution__c r=sample('Requested');
        System.assertEquals(false,DTO_TestRunner.advance(r));
        System.assertEquals('UnknownSubmission',r.State__c);
        System.assertEquals('POST_RESPONSE_INVALID',DTO_Recovery.control(r).get('submissionDiagnostic'));
        System.assertEquals(1,remote.posts);
        System.assertEquals(null,r.RemoteJobId__c);
    }
}
