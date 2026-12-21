@IsTest
private class DTO_SubmissionRecoveryTest {
    private static final String ORG='00D000000000001', INTEGRATION_USER='005000000000001', JOB='707000000000001', RESULT='05m000000000001';
    private static Datetime at(){return Datetime.newInstanceGMT(2026,12,21,14,29,30);}
    private static DTO_TestExecution__c run(){
        DTO_TestExecution__c r=new DTO_TestExecution__c(State__c='UnknownSubmission',ActiveKey__c=DTO_TestRunner.canonicalOrg(ORG),
            OrgIdSnapshot__c=DTO_TestRunner.canonicalOrg(ORG),CredentialSnapshot__c='DTO_Test',TestLevel__c='RunSpecifiedTests',ClassName__c='SampleTest');
        DTO_Recovery.saveControl(r,new Map<String,Object>{'submissionStartedAt'=>at().addSeconds(-5),'submissionPrincipal'=>INTEGRATION_USER});
        return r;
    }
    private static Map<String,Object> job(String jobId,String actor,Datetime created){
        return new Map<String,Object>{'Id'=>jobId,'JobType'=>'TestRequest','CreatedById'=>actor,'CreatedDate'=>created,'Status'=>'Processing'};
    }
    private class RecoveryMock implements HttpCalloutMock {
        String actor=INTEGRATION_USER, className='SampleTest';
        Boolean discoveryUnavailable=false, extraCandidate=false, missingSummary=false, wrongParent=false, multipleClasses=false, multipleSummaries=false, incomplete=false;
        public HttpResponse respond(HttpRequest req){
            System.assertEquals('GET',req.getMethod(),'Recovery must never submit or abort tests');
            String url=EncodingUtil.urlDecode(req.getEndpoint(),'UTF-8');
            List<Object> rows=new List<Object>();
            if(url.endsWith('/v67.0/')||url.endsWith('/userinfo')){
                HttpResponse identity=new HttpResponse();identity.setStatusCode(discoveryUnavailable&&url.endsWith('/v67.0/')?503:200);
                identity.setBody(JSON.serialize(new Map<String,Object>{'identity'=>'https://fixture.invalid/id/'+ORG+'/'+actor,'user_id'=>actor,'organization_id'=>ORG}));
                return identity;
            }else if(url.contains('FROM AsyncApexJob')){
                System.assert(url.contains('JobType = \'TestRequest\'')&&url.contains('CreatedById')&&url.contains('CreatedDate >='));
                rows.add(job(JOB,actor,at()));
                if(extraCandidate)rows.add(job('707000000000002',actor,at().addSeconds(1)));
            }else if(url.contains('FROM ApexTestQueueItem')){
                System.assert(url.contains('ParentJobId')&&url.contains(JOB));
                rows.add(new Map<String,Object>{'Id'=>'709000000000001','ParentJobId'=>wrongParent?'707000000000002':JOB,
                    'ApexClass'=>new Map<String,Object>{'Name'=>className,'NamespacePrefix'=>null}});
                if(multipleClasses)rows.add(new Map<String,Object>{'Id'=>'709000000000002'});
            }else if(url.contains('FROM ApexTestRunResult')){
                if(!missingSummary)rows.add(new Map<String,Object>{'Id'=>RESULT,'AsyncApexJobId'=>JOB});
                if(multipleSummaries)rows.add(new Map<String,Object>{'Id'=>'05m000000000002','AsyncApexJobId'=>JOB});
            }else System.assert(false,'Unexpected remote query');
            HttpResponse response=new HttpResponse();response.setStatusCode(200);
            response.setBody(JSON.serialize(new Map<String,Object>{'done'=>!incomplete,'records'=>rows}));
            return response;
        }
    }
    @IsTest static void validatesIdentityAndTimeWindow(){
        String identity='https://fixture.invalid/id/'+ORG+'/'+INTEGRATION_USER;
        System.assertEquals(Id.valueOf(INTEGRATION_USER),Id.valueOf(DTO_SubmissionRecovery.principalFromIdentity(identity,ORG)));
        System.assertEquals(null,DTO_SubmissionRecovery.principalFromIdentity(identity,'00D000000000002'));
        System.assertEquals(null,DTO_SubmissionRecovery.principalFromIdentity('https://fixture.invalid/id/'+ORG+'/'+JOB,ORG));
        List<Datetime> range=DTO_SubmissionRecovery.window(run());
        System.assert(DTO_SubmissionRecovery.matchesJob(job(JOB,INTEGRATION_USER,at()),INTEGRATION_USER,range,JOB));
        System.assert(!DTO_SubmissionRecovery.matchesJob(job(JOB,'005000000000002',at()),INTEGRATION_USER,range,JOB));
        System.assert(!DTO_SubmissionRecovery.matchesJob(job(JOB,INTEGRATION_USER,at().addHours(-1)),INTEGRATION_USER,range,JOB));
        System.assert(!DTO_SubmissionRecovery.matchesJob(job(JOB,INTEGRATION_USER,at()),INTEGRATION_USER,range,'707000000000002'));
    }
    @IsTest static void verifiesRemoteJobWithoutPostAndAllowsNotYetPublishedSummary(){
        DTO_TestExecution__c r=run();
        List<Datetime> range=DTO_SubmissionRecovery.window(r);
        RecoveryMock remote=new RecoveryMock();
        Test.setMock(HttpCalloutMock.class,remote);
        System.assertEquals(RESULT,DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB));
        remote.missingSummary=true;
        System.assertEquals(null,DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB));
        r.TestLevel__c='RunLocalTests';r.ClassName__c=null;
        System.assertEquals(null,DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB));
    }
    @IsTest static void rejectsWrongScopeActorParentAndAmbiguousSummary(){
        DTO_TestExecution__c r=run();
        List<Datetime> range=DTO_SubmissionRecovery.window(r);
        RecoveryMock remote=new RecoveryMock();Test.setMock(HttpCalloutMock.class,remote);
        remote.className='OtherTest';
        try{DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('Classe'));}
        remote.className='SampleTest';remote.actor='005000000000002';
        try{DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('usuário'));}
        remote.actor=INTEGRATION_USER;remote.wrongParent=true;
        try{DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('fila'));}
        remote.wrongParent=false;remote.multipleClasses=true;
        try{DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('classe'));}
        remote.multipleClasses=false;remote.multipleSummaries=true;
        try{DTO_SubmissionRecovery.verifiedResultId(r,INTEGRATION_USER,range,JOB);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('ambíguo'));}
    }
    @IsTest static void globalDuplicateAndLegacyTimeWindow(){
        DTO_TestExecution__c existing=new DTO_TestExecution__c(State__c='Passed',OrgIdSnapshot__c=ORG,RemoteJobId__c=JOB);
        insert as system existing;
        DTO_TestExecution__c pending=run();insert as system pending;
        System.assert(DTO_SubmissionRecovery.alreadyLinked(pending.Id,DTO_TestRunner.canonicalOrg(ORG),String.valueOf(Id.valueOf(JOB))));
        System.assert(!DTO_SubmissionRecovery.alreadyLinked(pending.Id,DTO_TestRunner.canonicalOrg(ORG),'707000000000002'));
        pending=[SELECT Id,CreatedDate,LastModifiedDate,MonitorData__c FROM DTO_TestExecution__c WHERE Id=:pending.Id WITH SYSTEM_MODE];
        pending.MonitorData__c=null;
        List<Datetime> range=DTO_SubmissionRecovery.window(pending);
        System.assert(range[0]<pending.CreatedDate&&range[1]>=pending.CreatedDate);
    }
    @IsTest static void discoversCandidatesAndProtectsCapturedIdentity(){
        DTO_TestExecution__c r=run();
        RecoveryMock remote=new RecoveryMock();Test.setMock(HttpCalloutMock.class,remote);
        System.assertEquals(Id.valueOf(INTEGRATION_USER),Id.valueOf(DTO_SubmissionRecovery.recoveryPrincipal(r)));
        remote.discoveryUnavailable=true;
        System.assertEquals(Id.valueOf(INTEGRATION_USER),Id.valueOf(DTO_SubmissionRecovery.recoveryPrincipal(r)));
        remote.discoveryUnavailable=false;remote.actor='005000000000002';
        try{DTO_SubmissionRecovery.recoveryPrincipal(r);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('mudou'));}
        remote.actor=INTEGRATION_USER;
        Map<String,Object> result=DTO_SubmissionRecovery.candidatesForVerified(r,INTEGRATION_USER);
        System.assertEquals(1,((List<Object>)result.get('candidates')).size());
        remote.extraCandidate=true;
        result=DTO_SubmissionRecovery.candidatesForVerified(r,INTEGRATION_USER);
        System.assertEquals(2,((List<Object>)result.get('candidates')).size());
        remote.incomplete=true;
        try{DTO_SubmissionRecovery.candidatesForVerified(r,INTEGRATION_USER);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('incompleta'));}
    }
    @IsTest static void attachmentPersistsJobAndPreservesLock(){
        DTO_TestExecution__c r=run();insert as system r;
        String canonical=String.valueOf(Id.valueOf(JOB));
        Integer queuedBefore=Limits.getQueueableJobs();
        System.assert(DTO_SubmissionRecovery.persistAttachment(r,INTEGRATION_USER,canonical,RESULT));
        System.assertEquals(queuedBefore+1,Limits.getQueueableJobs());
        DTO_TestExecution__c saved=[SELECT State__c,RemoteJobId__c,ActiveKey__c,RunResultId__c,MonitorJobId__c,MonitorData__c FROM DTO_TestExecution__c WHERE Id=:r.Id WITH SYSTEM_MODE];
        System.assertEquals('Queued',saved.State__c);System.assertEquals(canonical,saved.RemoteJobId__c);
        System.assertEquals(r.ActiveKey__c,saved.ActiveKey__c);System.assertEquals(RESULT,saved.RunResultId__c);
        System.assertEquals('OwnerConfirmed',DTO_Recovery.control(saved).get('submissionRecovery'));
        if(saved.MonitorJobId__c!=null)System.assert(DTO_TestRunner.validRemoteJob(saved.MonitorJobId__c));
    }
    @IsTest static void rejectsNoConfirmationOrUnauthorizedBranch(){
        try{DTO_SubmissionRecovery.attach(null,null,JOB,false);System.assert(false);}catch(DTO_SubmissionRecovery.RecoveryException e){System.assert(e.getMessage().contains('Confirme'));}
        try{DTO_SubmissionRecovery.attach(null,null,JOB,true);System.assert(false);}catch(DTO_AccessPolicy.AccessException e){System.assertEquals('DTO_ACCESS_DENIED',e.getMessage());}
    }
}
