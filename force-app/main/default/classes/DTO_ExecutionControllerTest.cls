@IsTest
private class DTO_ExecutionControllerTest {
    private static User operator() {
        Id actor=UserInfo.getUserId();
        List<PermissionSet> sets=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Admin' WITH SYSTEM_MODE];
        System.assertEquals(1,sets.size());
        System.runAs(new User(Id=actor)) {
            for(PermissionSet ps:sets) {
                if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:actor AND PermissionSetId=:ps.Id WITH SYSTEM_MODE]==0) {
                    Database.insert(new PermissionSetAssignment(AssigneeId=actor,PermissionSetId=ps.Id),AccessLevel.SYSTEM_MODE);
                }
            }
        }
        return new User(Id=actor);
    }
    @IsTest static void rejectsMissingBranch() {
        System.runAs(operator()) {
            System.assertEquals(true,DTO_ExecutionController.regressionAvailable());
            try { DTO_ExecutionController.startExecution(null,null,'RunLocalTests',null,'Standalone',false,true);System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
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

    @IsTest static void validatesRequestAndBuildsSnapshot() {
        System.runAs(operator()) {
            DTO_ExecutionController.validateClass('SampleTest');
            try { DTO_ExecutionController.validateClass('Bad,Class'); System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('única classe'));}
            try { DTO_ExecutionController.loadTarget(null); System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Target'));}
            DTO_TestTarget__c target=new DTO_TestTarget__c(Name='DTO Local Fixture', NamedCredential__c='DTO_Test', Enabled__c=true);
            insert as system target;
            DTO_TestTarget__c loaded=DTO_ExecutionController.loadTarget(target.Id);
            System.assertEquals(target.Id,loaded.Id);
            try { DTO_ExecutionController.buildRequest(null,loaded,'SampleTest'); System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Target'));}
            loaded.Organization__r=new Flosum__Organisation__c(Flosum__Organisation_ID__c='bad');
            try { DTO_ExecutionController.buildRequest(null,loaded,'SampleTest'); System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Org ID'));}
            loaded.Organization__r.Flosum__Organisation_ID__c='00D000000000001';
            DTO_TestExecution__c localRun=DTO_ExecutionController.buildExecution(null,loaded,'RunLocalTests',null,'Pre-Deployment',true);
            System.assertEquals('RunLocalTests',localRun.TestLevel__c);
            System.assertEquals('Pre-Deployment',localRun.ExecutionPhase__c);
            System.assertEquals(true,localRun.CollectCoverage__c);
            System.assertEquals(null,localRun.ClassName__c);
            DTO_TestExecution__c draft=DTO_ExecutionController.buildRequest(null,loaded,'SampleTest');
            System.assertEquals(target.Id,draft.Target__c);
            System.assertEquals('Requested',draft.State__c);
            System.assertEquals('DTO_Test',draft.CredentialSnapshot__c);
            System.assertEquals(DTO_TestRunner.canonicalOrg('00D000000000001'),draft.ActiveKey__c);
            System.assertEquals('SampleTest',draft.ClassName__c);
        }
    }
    @IsTest static void readsPersistedHistoryAndResumesKnownJob() {
        System.runAs(operator()) {
            DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='MonitoringPaused',
                ClassName__c='SampleTest',ActiveKey__c='00D000000000001',
                RemoteJobId__c='707000000000001',PollCount__c=30);
            insert as system run;
            List<DTO_TestExecution__c> rows=DTO_ExecutionController.readHistory(null);
            System.assertEquals(1,rows.size());
            System.assertEquals(run.Id,rows[0].Id);
            System.assertEquals('MonitoringPaused',rows[0].State__c);
            Test.startTest();
            DTO_ExecutionController.resumeKnownRun(run);
            DTO_TestExecution__c saved=[SELECT State__c,PollCount__c,RemoteJobId__c,ActiveKey__c
                FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
            System.assertEquals('Running',saved.State__c);
            System.assertEquals(0,saved.PollCount__c);
            System.assertEquals('707000000000001',saved.RemoteJobId__c);
            System.assertNotEquals(null,saved.ActiveKey__c);
            Test.stopTest();
        }
    }
    @IsTest static void validatesRegressionOptions() {
        DTO_ExecutionController.validateOptions('RunLocalTests',null,'Standalone',true);
        DTO_ExecutionController.validateOptions('RunSpecifiedTests','SampleTest','Post-Deployment',false);
        for (String invalid : new List<String>{'RunAllTestsInOrg','Invalid'}) {
            try { DTO_ExecutionController.validateOptions(invalid,null,'Standalone',true); System.assert(false); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('Nível')); }
        }
        try { DTO_ExecutionController.validateOptions('RunLocalTests',null,'Invalid',true); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Fase')); }
        try { DTO_ExecutionController.validateOptions('RunLocalTests',null,'Standalone',false); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Confirme')); }
        try { DTO_ExecutionController.validateOptions('RunLocalTests','SampleTest','Standalone',true); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Confirme')); }
    }

    private class DetailMock implements HttpCalloutMock {
        Integer rowCount;
        Boolean missing;
        DetailMock(Integer count,Boolean missing){rowCount=count;this.missing=missing;}
        public HttpResponse respond(HttpRequest req) {
            System.assertEquals('GET',req.getMethod());
            String url=EncodingUtil.urlDecode(req.getEndpoint(),'UTF-8');
            HttpResponse response=new HttpResponse();response.setStatusCode(200);
            if (url.contains('FROM Organization')) {
                response.setBody('{"records":[{"Id":"00D000000000001","IsSandbox":true}]}');
            } else if (url.contains('FROM ApexTestRunResult')) {
                System.assert(url.contains('707000000000001'));
                response.setBody(missing?'{"done":true,"records":[]}':'{"done":true,"records":[{"Id":"05m000000000001","StartTime":"2026-01-01T00:00:00.000+0000","EndTime":"2026-01-01T00:00:02.000+0000","ClassesCompleted":1,"ClassesEnqueued":1,"MethodsCompleted":51}]}');
            } else {
                System.assert(url.contains('AsyncApexJobId = \'707000000000001\''));
                System.assert(url.contains('IsTestSetup = false'));
                System.assert(url.contains('LIMIT 51'));
                List<Object> rows=new List<Object>();
                for(Integer i=1;i<=rowCount;i++){
                    rows.add(new Map<String,Object>{'Id'=>'07M'+String.valueOf(i).leftPad(12,'0'),
                        'ApexClass'=>new Map<String,Object>{'Name'=>'ExampleTest','NamespacePrefix'=>null},
                        'MethodName'=>'test'+i,'Outcome'=>i==1?'Fail':'Pass',
                        'Message'=>i==1?'expected failure':null,'StackTrace'=>i==1?'Class.ExampleTest: line 2':null});
                }
                response.setBody(JSON.serialize(new Map<String,Object>{'done'=>true,'records'=>rows}));
            }
            return response;
        }
    }
    private static DTO_TestExecution__c detailRun(){
        return new DTO_TestExecution__c(RemoteJobId__c='707000000000001',
            OrgIdSnapshot__c='00D000000000001',CredentialSnapshot__c='DTO_Test',MethodsCompleted__c=51);
    }
    @IsTest static void pagesRemoteMethodsAndFailureDetails(){
        Test.setMock(HttpCalloutMock.class,new DetailMock(51,false));
        Map<String,Object> result=DTO_ExecutionController.readRemoteDetails(detailRun(),null);
        List<Map<String,Object>> items=(List<Map<String,Object>>)result.get('items');
        System.assertEquals(50,items.size());
        System.assertNotEquals(null,result.get('nextCursor'));
        System.assertEquals('ExampleTest',items[0].get('className'));
        System.assertEquals('Fail',items[0].get('outcome'));
        System.assertEquals('expected failure',items[0].get('message'));
        System.assertEquals('Class.ExampleTest: line 2',items[0].get('stackTrace'));
        Test.setMock(HttpCalloutMock.class,new DetailMock(1,false));
        result=DTO_ExecutionController.readRemoteDetails(detailRun(),null);
        System.assertEquals(null,result.get('nextCursor'));
    }
    @IsTest static void rejectsUnsafeCursorAndExpiredResults(){
        try { DTO_ExecutionController.readRemoteDetails(detailRun(),'bad cursor');System.assert(false); }
        catch(AuraHandledException e){System.assert(e.getMessage().contains('inválido'));}
        Test.setMock(HttpCalloutMock.class,new DetailMock(0,true));
        try { DTO_ExecutionController.readRemoteDetails(detailRun(),null);System.assert(false); }
        catch(AuraHandledException e){System.assert(e.getMessage().contains('expirado'));}
    }
    @IsTest static void rejectsMissingBranchForDetails(){
        System.runAs(operator()){
            try { DTO_ExecutionController.executionDetails(null,null,null);System.assert(false); }
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }
    @IsTest static void archiveEndpointsRequireAccessibleBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.archiveStatus(null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.archiveExecution(null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }

    private class CoverageMock implements HttpCalloutMock {
        Integer count; Boolean production; Boolean invalidCount; Boolean denied;
        CoverageMock(Integer count,Boolean production,Boolean invalidCount,Boolean denied){
            this.count=count;this.production=production;this.invalidCount=invalidCount;this.denied=denied;
        }
        public HttpResponse respond(HttpRequest req){
            System.assertEquals('GET',req.getMethod());
            String url=EncodingUtil.urlDecode(req.getEndpoint(),'UTF-8');
            HttpResponse res=new HttpResponse();res.setStatusCode(200);
            if(url.contains('FROM Organization')){
                res.setBody(production?'{"records":[{"Id":"00D000000000001","IsSandbox":false,"OrganizationType":"Enterprise Edition"}]}':'{"records":[{"Id":"00D000000000001","IsSandbox":true}]}');
            }else{
                System.assert(url.contains('FROM ApexCodeCoverageAggregate'));
                System.assert(url.contains('ORDER BY Id LIMIT 51')||url.contains('ORDER BY Id LIMIT 201'));
                if(denied){res.setStatusCode(403);res.setBody('{}');return res;}
                List<Object> rows=new List<Object>();
                for(Integer i=1;i<=count;i++){
                    rows.add(new Map<String,Object>{'Id'=>'715'+String.valueOf(i).leftPad(12,'0'),
                        'ApexClassOrTriggerId'=>(i==2?'01q':'01p')+String.valueOf(i).leftPad(12,'0'),
                        'ApexClassOrTrigger'=>new Map<String,Object>{'Name'=>'Component'+i},
                        'NumLinesCovered'=>invalidCount?-1:i==2?0:8,'NumLinesUncovered'=>i==2?0:2});
                }
                res.setBody(JSON.serialize(new Map<String,Object>{'done'=>true,'records'=>rows}));
            }
            return res;
        }
    }
    @IsTest static void readsAggregateCoverageWithBoundedPage(){
        Test.setMock(HttpCalloutMock.class,new CoverageMock(51,false,false,false));
        Map<String,Object> result=DTO_ExecutionController.readCoverage('DTO_Test','00D000000000001',null);
        List<Map<String,Object>> rows=(List<Map<String,Object>>)result.get('items');
        System.assertEquals(50,rows.size());
        System.assertEquals('ApexCodeCoverageAggregate',result.get('source'));
        System.assertEquals('Apex Class',rows[0].get('kind'));
        System.assertEquals(80.00,rows[0].get('percent'));
        System.assertEquals('Apex Trigger',rows[1].get('kind'));
        System.assertEquals(null,rows[1].get('percent'));
        System.assertNotEquals(null,result.get('nextCursor'));
        Test.setMock(HttpCalloutMock.class,new CoverageMock(0,false,false,false));
        result=DTO_ExecutionController.readCoverage('DTO_Test','00D000000000001',(String)result.get('nextCursor'));
        System.assertEquals(null,result.get('nextCursor'));
    }
    @IsTest static void globalCoverageUsesBoundedLargerPage(){
        Test.setMock(HttpCalloutMock.class,new CoverageMock(201,false,false,false));
        Map<String,Object> r=DTO_ExecutionController.readCoverageSized('DTO_Test','00D000000000001',null,200);
        System.assertEquals(200,((List<Map<String,Object>>)r.get('items')).size());
        System.assertNotEquals(null,r.get('nextCursor'));
        try{DTO_ExecutionController.readCoverageSized('DTO_Test','00D000000000001',null,201);System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('página'));}
    }
    @IsTest static void rejectsUnsafeCoverageRequests(){
        try{DTO_ExecutionController.readCoverage('DTO_Test','00D000000000001','bad cursor');System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('Cursor'));}
        Test.setMock(HttpCalloutMock.class,new CoverageMock(0,true,false,false));
        System.assertEquals('ApexCodeCoverageAggregate',DTO_ExecutionController.readCoverage('DTO_Test','00D000000000001',null).get('source'));
        Test.setMock(HttpCalloutMock.class,new CoverageMock(1,false,true,false));
        try{DTO_ExecutionController.readCoverage('DTO_Test','00D000000000001',null);System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('inválida'));}
        Test.setMock(HttpCalloutMock.class,new CoverageMock(0,false,false,true));
        try{DTO_ExecutionController.readCoverage('DTO_Test','00D000000000001',null);System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('403'));}
    }
    @IsTest static void coverageRequiresBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.coveragePage(null,null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.appCurrentCoveragePage(null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('target'));}
            try{DTO_ExecutionController.appCurrentCoveragePage(UserInfo.getUserId(),null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('target'));}
        }
    }
    @IsTest static void snapshotManagementRequiresAccessibleBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.snapshotManagement(null,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.captureCoverage(null,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.historicalCoveragePage(null,null,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.saveRetention(null,null,90);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }
    @IsTest static void archivedCoverageChecksConfiguredTarget(){
        DTO_TestExecution__c r=detailRun();
        r.OrgIdSnapshot__c=DTO_TestRunner.canonicalOrg('00D000000000001');
        DTO_TestTarget__c target=new DTO_TestTarget__c(NamedCredential__c='DTO_Test');
        target.Organization__r=new Flosum__Organisation__c(Flosum__Organisation_ID__c='00D000000000001');
        Test.setMock(HttpCalloutMock.class,new CoverageMock(1,false,false,false));
        System.assertEquals('ApexCodeCoverageAggregate',DTO_ExecutionController.coverageForTarget(r,target,null).get('source'));
        target.NamedCredential__c='DTO_Other';
        try{DTO_ExecutionController.coverageForTarget(r,target,null);System.assert(false);}
        catch(AuraHandledException e){System.assert(e.getMessage().contains('alterada'));}
    }
    @IsTest static void comparesConfirmedSummaryAndRejectsInvalidPairs(){
        DTO_TestTarget__c target=new DTO_TestTarget__c(Name='Compare fixture',NamedCredential__c='DTO_Test',Enabled__c=true);
        insert as system target;
        Datetime now=System.now();
        DTO_TestExecution__c pre=new DTO_TestExecution__c(Target__c=target.Id,State__c='Passed',
            TestLevel__c='RunLocalTests',ExecutionPhase__c='Pre-Deployment',RemoteJobId__c='707000000000001',
            OrgIdSnapshot__c='00D000000000001',MethodsCompleted__c=32,MethodsEnqueued__c=32,
            MethodsFailed__c=0,CompletedAt__c=now.addHours(-2));
        DTO_TestExecution__c post=new DTO_TestExecution__c(Target__c=target.Id,State__c='Failed',
            TestLevel__c='RunLocalTests',ExecutionPhase__c='Post-Deployment',RemoteJobId__c='707000000000002',
            OrgIdSnapshot__c='00D000000000001',MethodsCompleted__c=33,MethodsEnqueued__c=33,
            MethodsFailed__c=2,CompletedAt__c=now.addMinutes(-1));
        insert as system new List<DTO_TestExecution__c>{pre,post};
        Test.setCreatedDate(pre.Id,now.addHours(-3));
        Test.setCreatedDate(post.Id,now.addHours(-1));
        Set<Id> ids=new Set<Id>{pre.Id,post.Id};
        Map<Id,DTO_TestExecution__c> records=new Map<Id,DTO_TestExecution__c>([
            SELECT Id,Name,Target__c,State__c,TestLevel__c,ExecutionPhase__c,RemoteJobId__c,
                OrgIdSnapshot__c,ClassName__c,MethodsCompleted__c,MethodsEnqueued__c,MethodsFailed__c,
                CompletedAt__c,CreatedDate,CollectCoverage__c,SnapshotManifest__c
            FROM DTO_TestExecution__c WHERE Id IN :ids WITH SYSTEM_MODE]);
        pre=records.get(pre.Id);post=records.get(post.Id);
        DTO_ExecutionController.validatePair(pre,post);
        Map<String,Object> result=DTO_ExecutionController.summarizePair(pre,post);
        System.assertEquals(1,result.get('methodsDelta'));
        System.assertEquals(2,result.get('failuresDelta'));
        System.assertEquals(false,result.get('sameMethodCount'));
        System.assertEquals('NotArchived',((Map<String,Object>)result.get('pre')).get('archiveState'));
        post.ExecutionPhase__c='Standalone';
        try{DTO_ExecutionController.validatePair(pre,post);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('fases'));}
        post.ExecutionPhase__c='Post-Deployment';post.State__c='Aborted';
        try{DTO_ExecutionController.validatePair(pre,post);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('concluídos'));}
        post.State__c='Failed';post.OrgIdSnapshot__c='00D000000000002';
        try{DTO_ExecutionController.validatePair(pre,post);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Org ID'));}
        post.OrgIdSnapshot__c=pre.OrgIdSnapshot__c;post.TestLevel__c='RunSpecifiedTests';
        try{DTO_ExecutionController.validatePair(pre,post);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('escopos'));}
        post.TestLevel__c='RunLocalTests';post.CompletedAt__c=now.addHours(-2);
        try{DTO_ExecutionController.validatePair(pre,post);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('antes'));}
        post.CompletedAt__c=now;post.MethodsEnqueued__c=34;
        try{DTO_ExecutionController.validatePair(pre,post);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Contagens'));}
    }
    @IsTest static void comparisonRequiresAccessibleBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.compareExecutions(null,null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }
    @IsTest static void methodIndexRequiresAccessibleBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.compareMethodIndex(null,null,null,'Pre',0);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }
    private static void archiveFixture(DTO_TestExecution__c run,String outcome){
        Map<String,Object> m=new Map<String,Object>{'schema'=>1,'state'=>'Collecting','pages'=>new List<Object>(),'count'=>0};
        List<Map<String,Object>> rows=new List<Map<String,Object>>{
            new Map<String,Object>{'id'=>'fixture1','className'=>'ExampleTest','methodName'=>'testOne','outcome'=>outcome}};
        Map<String,Object> page=new Map<String,Object>{'items'=>rows,'nextCursor'=>null,'remoteMethods'=>1,
            'startTime'=>'2026-01-01T00:00:00Z','endTime'=>'2026-01-01T00:00:03Z','classesCompleted'=>1};
        DTO_ResultArchive.appendPage(run,m,page,null);
        run.SnapshotManifest__c=JSON.serialize(m);
        update as system run;
    }
    @IsTest static void comparesStoredPairThroughUserModeQueriesAndVerifiedIndexes(){
        System.runAs(operator()){
            DTO_TestTarget__c target=new DTO_TestTarget__c(Name='Comparison fixture',NamedCredential__c='DTO_Test',Enabled__c=true);
            insert as system target;
            Datetime now=System.now();
            DTO_TestExecution__c pre=new DTO_TestExecution__c(Target__c=target.Id,State__c='Passed',
                TestLevel__c='RunLocalTests',ExecutionPhase__c='Pre-Deployment',RemoteJobId__c='707000000000001',
                OrgIdSnapshot__c='00D000000000001',MethodsCompleted__c=1,MethodsEnqueued__c=1,
                MethodsFailed__c=0,CompletedAt__c=now.addHours(-2));
            DTO_TestExecution__c post=new DTO_TestExecution__c(Target__c=target.Id,State__c='Failed',
                TestLevel__c='RunLocalTests',ExecutionPhase__c='Post-Deployment',RemoteJobId__c='707000000000002',
                OrgIdSnapshot__c='00D000000000001',MethodsCompleted__c=1,MethodsEnqueued__c=1,
                MethodsFailed__c=1,CompletedAt__c=now.addMinutes(-1));
            insert as system new List<DTO_TestExecution__c>{pre,post};
            Test.setCreatedDate(pre.Id,now.addHours(-3));
            Test.setCreatedDate(post.Id,now.addHours(-1));
            // Test private persistence/query paths with isolated local fixtures; public
            // entry points still require a real authorized Flosum Branch.
            List<DTO_TestExecution__c> pair=DTO_ExecutionController.readComparisonPair(null,pre.Id,post.Id);
            try{DTO_ExecutionController.indexForPair(pair,'Pre',0);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Arquive'));}
            archiveFixture(pre,'Pass');archiveFixture(post,'Fail');
            pair=DTO_ExecutionController.readComparisonPair(null,pre.Id,post.Id);
            Map<String,Object> summary=DTO_ExecutionController.summarizePair(pair[0],pair[1]);
            Map<String,Object> before=(Map<String,Object>)summary.get('pre');
            System.assertEquals('Complete',before.get('archiveState'));
            System.assertEquals('2026-01-01T00:00:03Z',before.get('remoteEnd'));
            System.assertEquals(1,before.get('classesCompleted'));
            System.assertEquals(1,summary.get('failuresDelta'));
            for(String side:new List<String>{'Pre','Post'}){
                Map<String,Object> index=DTO_ExecutionController.indexForPair(pair,side,0);
                List<Map<String,Object>> methods=(List<Map<String,Object>>)index.get('items');
                System.assertEquals(1,methods.size());
                System.assertEquals(side=='Pre'?'Pass':'Fail',methods[0].get('outcome'));
                System.assertEquals(null,index.get('nextOffset'));
            }
            try{DTO_ExecutionController.indexForPair(pair,'Invalid',0);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Lado'));}
            try{DTO_ExecutionController.indexForPair(pair,'Pre',2);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('integridade'));}
            try{DTO_ExecutionController.readComparisonPair(null,pre.Id,pre.Id);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('distintas'));}
            try{DTO_ExecutionController.readComparisonPair(null,pre.Id,target.Id);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('indisponíveis'));}
            try{DTO_ExecutionController.readDetailRun(null,target.Id);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('indisponível'));}
            post.State__c='Running';update as system post;
            try{DTO_ExecutionController.readDetailRun(null,post.Id);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('conclusão'));}
        }
    }
    @IsTest static void comparesCoverageOnlyWithCompleteSnapshots(){
        DTO_TestExecution__c pre=new DTO_TestExecution__c(State__c='Passed'),post=new DTO_TestExecution__c(State__c='Passed');
        insert as system new List<DTO_TestExecution__c>{pre,post};
        List<DTO_TestExecution__c> pair=new List<DTO_TestExecution__c>{pre,post};
        try{DTO_ExecutionController.coverageIndexForPair(pair,'Pre',0);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Capture'));}
        for(DTO_TestExecution__c r:pair){
            Map<String,Object> m=new Map<String,Object>{'schema'=>1,'state'=>'Collecting','count'=>0,'pages'=>new List<Object>()};
            Map<String,Object> page=new Map<String,Object>{'items'=>new List<Map<String,Object>>{
                new Map<String,Object>{'id'=>'fixture','componentId'=>'01p000000000001','name'=>'Example','covered'=>8,'uncovered'=>2,'percent'=>80}},
                'nextCursor'=>null,'source'=>'ApexCodeCoverageAggregate','capturedAt'=>System.now()};
            DTO_CoverageArchive.append(r,m,page,null);r.CoverageManifest__c=JSON.serialize(m);
        }
        System.assertEquals(1,DTO_ExecutionController.coverageIndexForPair(pair,'Pre',0).get('expected'));
        System.assertEquals(1,DTO_ExecutionController.coverageIndexForPair(pair,'Post',0).get('expected'));
        try{DTO_ExecutionController.coverageIndexForPair(pair,'Post',2);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('integridade'));}
        try{DTO_ExecutionController.coverageIndexForPair(pair,'wrong',0);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Lado'));}
    }
    @IsTest static void newEndpointsRequireBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.compareCoverageIndex(null,null,null,'Pre',0);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.deploymentCandidates(null,null,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
            try{DTO_ExecutionController.associateDeployment(null,null,null,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }
    @IsTest static void dashboardRequiresAccessibleBranch(){
        System.runAs(operator()){
            try{DTO_ExecutionController.dashboardPage(null,true,30,null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Branch'));}
        }
    }

    @IsTest static void branchLauncherDeniesMissingBranchWithoutCallouts() {
        System.runAs(operator()) {
            Map<String,Object> cap=DTO_ExecutionController.branchCapabilities(null);
            System.assertEquals(false,cap.get('allowed'));
            try {DTO_ExecutionController.branchTargets(null);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Branch'));}
            try {DTO_ExecutionController.branchProbe(null,null);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Branch'));}
            try {DTO_ExecutionController.branchPanelState(null,null);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Branch'));}
            try {DTO_ExecutionController.branchLiveProgress(null,null);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Branch'));}
        }
    }
    @IsTest(SeeAllData=true) static void branchLauncherProjectsOnlyOwnScopedRuns() {
        System.runAs(operator()) {
            List<Flosum__Branch__c> branches=[SELECT Id FROM Flosum__Branch__c WITH USER_MODE LIMIT 2];
            System.assertEquals(2,branches.size(),'DTO_PANEL_FIXTURE_BRANCHES');
            Id branch=branches[0].Id,other=branches[1].Id;
            System.assertEquals(true,DTO_ExecutionController.branchCapabilities(branch).get('allowed'));
            System.assertNotEquals(null,DTO_ExecutionController.branchTargets(branch));
            DTO_TestExecution__c run=new DTO_TestExecution__c(Branch__c=branch,State__c='Passed',
                ClassName__c='SyntheticTest',MethodsEnqueued__c=3,MethodsCompleted__c=3,MethodsFailed__c=0);
            insert as system run;
            Map<String,Object> panel=DTO_ExecutionController.branchPanelState(branch,run.Id);
            Map<String,Object> payload=(Map<String,Object>)panel.get('run');
            System.assertEquals(run.Id,payload.get('id'));
            System.assertEquals('Passed',payload.get('state'));
            System.assertEquals('NotArchived',payload.get('methodState'));
            System.assertEquals('NotArchived',payload.get('coverageState'));
            Map<String,Object> detail=DTO_ExecutionController.appDetailSummary(branch,run.Id);
            System.assertEquals(run.Id,detail.get('id'));
            System.assertNotEquals(null,detail.get('branchName'));
            System.assertEquals(false,detail.containsKey('CredentialSnapshot__c'));
            try{DTO_ExecutionController.appMethodIndex(branch,run.Id,0);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('integridade'));}
            try{DTO_ExecutionController.appCoverageIndex(branch,run.Id,0);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('integridade'));}
            try{DTO_ExecutionController.appMethodDetail(branch,run.Id,null,'fixture1');System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('integridade'));}
            try{DTO_ExecutionController.appDetailSummary(other,run.Id);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Execução'));}
            System.assertEquals(false,DTO_ExecutionController.branchLiveProgress(branch,run.Id).get('available'));
            run.MethodsCompleted__c=1;run.MethodsEnqueued__c=1;update as system run;
            archiveFixture(run,'Pass');
            Map<String,Object> index=DTO_ExecutionController.appMethodIndex(branch,run.Id,0);
            List<Map<String,Object>> indexed=(List<Map<String,Object>>)index.get('items');
            System.assertEquals('fixture1',indexed[0].get('id'));
            System.assertEquals(null,indexed[0].get('pageCursor'));
            System.assertEquals(false,indexed[0].containsKey('stackTrace'));
            System.assertEquals('fixture1',DTO_ExecutionController.appMethodDetail(branch,run.Id,null,'fixture1').get('id'));
            try{DTO_ExecutionController.appMethodDetail(branch,run.Id,null,'wrong');System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Método'));}
            System.assertEquals(3000L,DTO_ExecutionController.appDetailSummary(branch,run.Id).get('remoteDurationMs'));
            System.assertEquals(false,payload.containsKey('SnapshotManifest__c'));
            System.assertEquals(false,payload.containsKey('CredentialSnapshot__c'));
            System.assertNotEquals(null,DTO_ExecutionController.branchPanelState(branch,null));
            try {DTO_ExecutionController.branchLiveProgress(other,run.Id);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Execução'));}
            try {DTO_ExecutionController.branchPanelState(other,run.Id);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Execução'));}
            try {DTO_ExecutionController.branchPanelState(branch,other);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('Execução'));}
            try {DTO_ExecutionController.branchProbe(branch,null);System.assert(false);}
            catch(AuraHandledException ex){System.assert(ex.getMessage().contains('target'));}
        }
    }
    private class PanelIdentityMock implements HttpCalloutMock {
        private Boolean sandbox;
        PanelIdentityMock(Boolean sandbox){this.sandbox=sandbox;}
        public HttpResponse respond(HttpRequest req) {
            System.assertEquals('GET',req.getMethod());
            HttpResponse result=new HttpResponse();result.setStatusCode(200);
            if(req.getEndpoint().contains('OrganizationType'))result.setBody('{"records":[{"Id":"00D000000000001","OrganizationType":"Enterprise Edition"}]}');
            else result.setBody('{"records":[{"Id":"00D000000000001","IsSandbox":'+String.valueOf(sandbox)+'}]}');
            return result;
        }
    }
    @IsTest static void branchLauncherIdentityGateAllowsVerifiedProductionBeforeDml() {
        DTO_TestExecution__c draft=new DTO_TestExecution__c(CredentialSnapshot__c='DTO_Test',OrgIdSnapshot__c='00D000000000001');
        Test.setMock(HttpCalloutMock.class,new PanelIdentityMock(true));
        DTO_ExecutionController.verifyExecutionOrg(draft);
        Test.setMock(HttpCalloutMock.class,new PanelIdentityMock(false));
        DTO_ExecutionController.verifyExecutionOrg(draft);
        DTO_TestExecution__c otherOrg=new DTO_TestExecution__c(CredentialSnapshot__c='DTO_Test',OrgIdSnapshot__c='00D000000000002');
        try {DTO_ExecutionController.verifyExecutionOrg(otherOrg);System.assert(false);}
        catch(AuraHandledException ex){System.assert(ex.getMessage().contains('não confirmado'));}
    }
    private class LiveProgressMock implements HttpCalloutMock {
        String status;Integer done;Boolean wrongOrg;Boolean empty;Boolean production=false;
        LiveProgressMock(String status,Integer done,Boolean wrongOrg,Boolean empty) {
            this.status=status;this.done=done;this.wrongOrg=wrongOrg;this.empty=empty;
        }
        public HttpResponse respond(HttpRequest req){
            System.assertEquals('GET',req.getMethod(),'Live monitor must never submit or mutate remote jobs.');
            String url=EncodingUtil.urlDecode(req.getEndpoint(),'UTF-8');
            HttpResponse result=new HttpResponse();result.setStatusCode(200);
            if(url.contains('FROM Organization')){
                result.setBody(JSON.serialize(new Map<String,Object>{'records'=>new List<Object>{
                    new Map<String,Object>{'Id'=>wrongOrg?'00D000000000002':'00D000000000001','IsSandbox'=>!production,'OrganizationType'=>'Enterprise Edition'}
                }}));
            }else{
                System.assert(url.contains('FROM ApexTestRunResult'));
                System.assert(url.contains('AsyncApexJobId = \'707000000000001\''));
                List<Object> data=new List<Object>();
                if(!empty)data.add(new Map<String,Object>{'Id'=>'05m000000000001','Status'=>status,
                    'MethodsEnqueued'=>32,'MethodsCompleted'=>done,'MethodsFailed'=>0,
                    'StartTime'=>'2026-01-01T00:00:00.000+0000','EndTime'=>status=='Completed'?'2026-01-01T00:00:08.250+0000':null});
                result.setBody(JSON.serialize(new Map<String,Object>{'done'=>true,'records'=>data}));
            }
            return result;
        }
    }
    @IsTest static void liveProgressQueriesRemoteWithoutDmlAndReturnsConfirmedCounts(){
        DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='Queued',RemoteJobId__c='707000000000001',
            CredentialSnapshot__c='DTO_Test',OrgIdSnapshot__c=DTO_TestRunner.canonicalOrg('00D000000000001'));
        Integer dml=Limits.getDmlStatements();
        Test.setMock(HttpCalloutMock.class,new LiveProgressMock('Processing',12,false,false));
        Map<String,Object> first=DTO_ExecutionController.readLiveSummary(run);
        System.assertEquals('Processing',first.get('remoteState'));
        System.assertEquals(12,first.get('completed'));
        System.assertEquals(32,first.get('enqueued'));
        System.assertNotEquals(null,first.get('elapsedMs'));
        System.assertEquals(null,first.get('remoteDurationMs'));
        LiveProgressMock productionMock=new LiveProgressMock('Completed',32,false,false);productionMock.production=true;Test.setMock(HttpCalloutMock.class,productionMock);
        Map<String,Object> last=DTO_ExecutionController.readLiveSummary(run);
        System.assertEquals('Completed',last.get('remoteState'));
        System.assertEquals(8250L,last.get('remoteDurationMs'));
        System.assertEquals('Queued',run.State__c);
        System.assertEquals(dml,Limits.getDmlStatements());
        Test.setMock(HttpCalloutMock.class,new LiveProgressMock('Queued',0,false,true));
        System.assertEquals(false,DTO_ExecutionController.readLiveSummary(run).get('available'));
        Test.setMock(HttpCalloutMock.class,new LiveProgressMock('Processing',1,true,false));
        try{DTO_ExecutionController.readLiveSummary(run);System.assert(false);}
        catch(DTO_ConnectionController.ConnectionException e){System.assertNotEquals(null,e.getMessage());}
    }
    @IsTest static void archivedRunRecoversActualRemoteTimeWithoutCallout(){
        System.runAs(operator()){
            DTO_TestExecution__c run=new DTO_TestExecution__c(State__c='Passed',MethodsCompleted__c=1,MethodsEnqueued__c=1,MethodsFailed__c=0);
            insert as system run;archiveFixture(run,'Pass');
            DTO_TestExecution__c owned=DTO_ExecutionController.readLiveRun(null,run.Id);
            Integer callouts=Limits.getCallouts();
            Map<String,Object> timing=DTO_ExecutionController.archivedTiming(owned);
            System.assertEquals('Archive',timing.get('source'));
            System.assertEquals(3000L,timing.get('remoteDurationMs'));
            System.assertEquals(callouts,Limits.getCallouts());
            System.assertEquals(null,DTO_ExecutionController.remoteDuration('2026-01-01T00:00:05Z','2026-01-01T00:00:03Z'));
            System.assertEquals(null,DTO_ExecutionController.remoteDuration(null,'2026-01-01T00:00:03Z'));
            System.assertEquals(null,DTO_ExecutionController.remoteDuration('invalid','2026-01-01T00:00:03Z'));
        }
    }
    @IsTest static void appHistoryWorksWithoutBranchAndExcludesUnscopedRuns(){
        System.runAs(operator()){
            DTO_TestExecution__c orphan=new DTO_TestExecution__c(State__c='Passed');
            insert as system orphan;
            Map<String,Object> page=DTO_ExecutionController.appHistoryPage(30,null,null);
            System.assertEquals(0,((List<Map<String,Object>>)page.get('items')).size());
            System.assertNotEquals(null,page.get('asOf'));
            try{DTO_ExecutionController.appHistoryPage(0,null,null);System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('Período'));}
        }
    }
    @IsTest static void inventoryRejectsInvalidIdsAndHandlesEmptyManifests(){
        System.runAs(operator()){
            try{DTO_ExecutionController.settingsInventory(new List<Id>());System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('cinco'));}
            try{DTO_ExecutionController.settingsInventory(new List<Id>{UserInfo.getUserId()});System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Seleção'));}
            DTO_TestExecution__c r=new DTO_TestExecution__c(State__c='Passed',MethodsCompleted__c=1);insert as system r;
            System.assertEquals(0,DTO_ExecutionController.settingsInventory(new List<Id>{r.Id}).size());
            Map<String,Object> row=DTO_ExecutionController.inventoryRow(r);
            System.assertEquals(true,row.get('available'));
            System.assertEquals(0,row.get('fileCount'));
            r.CoverageManifest__c='invalid-json';
            System.assertEquals(false,DTO_ExecutionController.inventoryRow(r).get('available'));
        }
    }
    @IsTest(SeeAllData=true) static void inventoryAndRetentionUseAuthorizedBranch(){
        System.runAs(operator()){
            Flosum__Branch__c branch=[SELECT Id FROM Flosum__Branch__c WITH USER_MODE ORDER BY Id LIMIT 1];
            DTO_TestExecution__c r=new DTO_TestExecution__c(Branch__c=branch.Id,State__c='Passed',MethodsCompleted__c=1,CompletedAt__c=System.now().addDays(-100));
            insert as system r;
            List<Map<String,Object>> rows=DTO_ExecutionController.settingsInventory(new List<Id>{r.Id});
            System.assertEquals(1,rows.size());System.assertEquals(r.Id,rows[0].get('id'));System.assertEquals(true,rows[0].get('available'));
            Map<String,Object> result=DTO_ExecutionController.saveRetention(branch.Id,r.Id,90);
            System.assertEquals(true,result.get('due'));System.assertEquals(90,result.get('days'));
            try{DTO_CoverageArchive.setRetentionForBranch(r.Id,null,180);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('indisponível'));}
        }
    }
    private class PaginatedEvidenceMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req){
            String url=EncodingUtil.urlDecode(req.getEndpoint(),'UTF-8');
            HttpResponse response=new HttpResponse();response.setStatusCode(200);
            if(url.contains('FROM Organization'))response.setBody('{"records":[{"Id":"00D000000000001","IsSandbox":false,"OrganizationType":"Enterprise Edition"}]}');
            else if(url.contains('FROM ApexTestRunResult'))response.setBody('{"done":true,"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":6000,"MethodsCompleted":5900,"MethodsFailed":0}]}');
            else if(url.endsWith('/tooling/query/01gSynthetic-200'))response.setBody('{"done":true,"records":[{"Id":"07M000000000002","ApexClassId":"01p000000000001","MethodName":"testB","Outcome":"Pass","IsTestSetup":false}]}');
            else{
                System.assert(url.contains('AsyncApexJobId = \'707000000000001\''));
                System.assert(url.contains('ORDER BY ApexClassId, MethodName, Id LIMIT 201'));
                response.setBody('{"done":false,"nextRecordsUrl":"/services/data/v67.0/tooling/query/01gSynthetic-200","records":[{"Id":"07M000000000001","ApexClassId":"01p000000000001","MethodName":"testA","Outcome":"Pass","IsTestSetup":false}]}');
            }
            return response;
        }
    }
    @IsTest static void readsShortToolingBatchAndIndependentEvidence(){
        Test.setMock(HttpCalloutMock.class,new PaginatedEvidenceMock());
        Map<String,Object> evidence=DTO_ExecutionController.readEvidence(detailRun(),new Map<String,Object>(),false);
        System.assertEquals(2,((List<Object>)evidence.get('items')).size());
        System.assertEquals(false,evidence.get('more'));
        System.assertEquals(6000,((Map<String,Object>)evidence.get('summary')).get('MethodsEnqueued'));
    }
    private class BatchDetailsMock implements HttpCalloutMock {
        Integer queries=0;Boolean production=false;
        public HttpResponse respond(HttpRequest req){
            String url=EncodingUtil.urlDecode(req.getEndpoint(),'UTF-8');
            HttpResponse r=new HttpResponse();r.setStatusCode(200);
            if(url.contains('FROM Organization'))r.setBody(production?'{"records":[{"Id":"00D000000000001","IsSandbox":false,"OrganizationType":"Enterprise Edition"}]}':'{"records":[{"Id":"00D000000000001","IsSandbox":true}]}');
            else if(url.contains('FROM ApexTestRunResult'))r.setBody('{"done":true,"records":[{"Id":"05m000000000001","Status":"Completed","MethodsEnqueued":151,"MethodsCompleted":151,"MethodsFailed":0}]}');
            else{
                System.assert(url.contains('LIMIT 51'));
                if(queries>0)System.assert(url.contains('07M'+String.valueOf(queries*50).leftPad(12,'0')));
                List<Object> rows=new List<Object>();
                for(Integer n=queries*50+1;n<=Math.min(151,queries*50+51);n++)
                    rows.add(new Map<String,Object>{'Id'=>'07M'+String.valueOf(n).leftPad(12,'0'),'ApexClass'=>new Map<String,Object>{'Name'=>'ExampleTest'},'MethodName'=>'m'+n,'Outcome'=>'Pass'});
                queries++;
                r.setBody(JSON.serialize(new Map<String,Object>{'done'=>true,'records'=>rows}));
            }
            return r;
        }
    }
    @IsTest static void readsFourPagesWithOneVerifiedSummary(){
        Test.setMock(HttpCalloutMock.class,new BatchDetailsMock());
        Integer baselineCalls=Limits.getCallouts();
        List<Map<String,Object>> batch=DTO_ExecutionController.readDetailsBatch(detailRun(),null,4);
        System.assertEquals(4,batch.size());
        System.assertEquals(6,Limits.getCallouts()-baselineCalls);
        System.assertEquals(50,((List<Map<String,Object>>)batch[0].get('items')).size());
        System.assertEquals(1,((List<Map<String,Object>>)batch[3].get('items')).size());
        System.assertEquals(null,batch[3].get('nextCursor'));
        BatchDetailsMock productionMock=new BatchDetailsMock();productionMock.production=true;
        Test.setMock(HttpCalloutMock.class,productionMock);
        baselineCalls=Limits.getCallouts();
        batch=DTO_ExecutionController.readDetailsBatch(detailRun(),null,4);
        System.assertEquals(4,batch.size());System.assertEquals(7,Limits.getCallouts()-baselineCalls);
        System.assertEquals(null,batch[3].get('nextCursor'));
    }
}
