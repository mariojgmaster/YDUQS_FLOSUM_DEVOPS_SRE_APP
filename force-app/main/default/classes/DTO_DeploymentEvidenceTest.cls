@IsTest private class DTO_DeploymentEvidenceTest {
    private static Datetime at(Integer day){return Datetime.newInstanceGmt(2026,1,day,0,0,0);}
    private static Id fakeId(Schema.SObjectType kind){return Id.valueOf(kind.getDescribe().getKeyPrefix()+'000000000001');}
    private static Flosum__Metadata_Log__c log(Id branchId,Id orgId){
        return new Flosum__Metadata_Log__c(Flosum__Branch__c=branchId,Flosum__Organisation__c=orgId,
            Flosum__Process_Type__c='Deployment',Flosum__Status__c='Completed',Flosum__Job_Completed__c=true,
            Flosum__Succeed__c=true,Flosum__Is_Error__c=false,Flosum__Start_Date__c=at(2),
            Flosum__Completed_Date__c=at(2).addSeconds(5),Flosum__Async_Request_Id__c='DTO_FIXTURE');
    }
    @IsTest static void validatesWindowAndAmbiguity(){
        Id branchId=fakeId(Flosum__Branch__c.SObjectType),orgId=fakeId(Flosum__Organisation__c.SObjectType);
        Flosum__Metadata_Log__c item=log(branchId,orgId);
        System.assert(DTO_DeploymentEvidence.eligible(item,branchId,orgId,at(1),at(3)));
        System.assertEquals(false,DTO_DeploymentEvidence.eligible(item,null,orgId,at(1),at(3)));
        System.assertEquals(false,DTO_DeploymentEvidence.eligible(item,branchId,orgId,at(3),at(4)));
        item.Flosum__Process_Type__c='Validate';
        System.assertEquals(false,DTO_DeploymentEvidence.eligible(item,branchId,orgId,at(1),at(3)));
        item.Flosum__Process_Type__c='Deployment';item.Flosum__Succeed__c=false;
        System.assertEquals(false,DTO_DeploymentEvidence.eligible(item,branchId,orgId,at(1),at(3)));
        item.Flosum__Succeed__c=true;
        Map<String,Object> clean=DTO_DeploymentEvidence.analyzeWindow(new List<Flosum__Metadata_Log__c>{item},branchId,orgId,at(1),at(3));
        System.assertEquals(false,clean.get('ambiguous'));
        System.assertEquals(1,((List<Map<String,Object>>)clean.get('candidates')).size());
        Flosum__Metadata_Log__c other=log(null,orgId);other.Flosum__Async_Request_Id__c='OTHER';
        Map<String,Object> multiple=DTO_DeploymentEvidence.analyzeWindow(new List<Flosum__Metadata_Log__c>{item,other},branchId,orgId,at(1),at(3));
        System.assertEquals(true,multiple.get('ambiguous'));System.assertEquals(2,multiple.get('observedJobs'));
        other.Flosum__Async_Request_Id__c=null;
        multiple=DTO_DeploymentEvidence.analyzeWindow(new List<Flosum__Metadata_Log__c>{item,other},branchId,orgId,at(1),at(3));
        System.assertEquals(1,multiple.get('unconfirmedLogs'));System.assertEquals(true,multiple.get('ambiguous'));
    }
    @IsTest static void verifiesHistoricalTargetMapping(){
        Id orgId=fakeId(Flosum__Organisation__c.SObjectType),targetId=fakeId(DTO_TestTarget__c.SObjectType);
        String orgSnapshot=DTO_TestRunner.canonicalOrg('00D000000000001');
        DTO_TestExecution__c pre=new DTO_TestExecution__c(Target__c=targetId,OrgIdSnapshot__c=orgSnapshot);
        DTO_TestExecution__c post=new DTO_TestExecution__c(Target__c=targetId,OrgIdSnapshot__c=orgSnapshot);
        DTO_TestTarget__c target=new DTO_TestTarget__c(Id=targetId,Organization__c=orgId);
        target.Organization__r=new Flosum__Organisation__c(Flosum__Organisation_ID__c='00D000000000001');
        System.assertEquals(orgId,DTO_DeploymentEvidence.mappedOrganization(pre,post,target));
        post.OrgIdSnapshot__c='00D000000000002';
        try{DTO_DeploymentEvidence.mappedOrganization(pre,post,target);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('histórica'));}
    }
    @IsTest static void persistsAssociationAndRejectsReplacement(){
        DTO_TestExecution__c pre=new DTO_TestExecution__c(State__c='Passed');
        DTO_TestExecution__c post=new DTO_TestExecution__c(State__c='Passed');
        insert as system new List<DTO_TestExecution__c>{pre,post};
        pre.DeploymentEvidence__c=null;post.DeploymentEvidence__c=null;
        System.assertEquals(null,DTO_DeploymentEvidence.savedEvidence(pre,post));
        Id logId=fakeId(Flosum__Metadata_Log__c.SObjectType);
        Map<String,Object> evidence=new Map<String,Object>{'id'=>logId,'preId'=>String.valueOf(pre.Id),'postId'=>String.valueOf(post.Id),'name'=>'Fixture'};
        DTO_DeploymentEvidence.persist(pre,post,evidence);
        post=[SELECT Id,DeploymentEvidence__c FROM DTO_TestExecution__c WHERE Id=:post.Id WITH SYSTEM_MODE];
        System.assertEquals(String.valueOf(logId),String.valueOf(DTO_DeploymentEvidence.savedEvidence(pre,post).get('id')));
        System.assertEquals('Fixture',DTO_DeploymentEvidence.persist(pre,post,evidence).get('name'));
        evidence.put('id','other');
        try{DTO_DeploymentEvidence.persist(pre,post,evidence);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('sobrescrevê'));}
        System.assertEquals(true,DTO_DeploymentEvidence.savedEvidence(new DTO_TestExecution__c(),post).get('otherPair'));
    }
    @IsTest static void rejectsInvalidAssociationAndReadsRealLogs(){
        Flosum__Organisation__c org=new Flosum__Organisation__c(Name='DTO Fixture');
        insert as system org;
        Flosum__Metadata_Log__c item=log(null,org.Id);insert as system item;
        DTO_TestTarget__c target=new DTO_TestTarget__c(Name='DTO Fixture',NamedCredential__c='DTO_Test',Organization__c=org.Id);
        insert as system target;
        // Verify read-only window query independently of managed Branch creation.
        List<Flosum__Metadata_Log__c> logs=DTO_DeploymentEvidence.windowLogs(org.Id,at(1),at(3));
        System.assertEquals(1,logs.size());
        System.assertEquals(item.Id,logs[0].Id);
        DTO_TestExecution__c pre=new DTO_TestExecution__c(CompletedAt__c=at(1)),post=new DTO_TestExecution__c();
        try{DTO_DeploymentEvidence.buildEvidence(pre,post,item,org.Id,false);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('incompatível'));}
        try{DTO_DeploymentEvidence.associate(pre,post,org.Id);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Metadata Log'));}
    }
    @IsTest static void bindsEligibleLogFromWindowAndReadsSavedEvidence(){
        DTO_TestExecution__c pre=new DTO_TestExecution__c(State__c='Passed',CompletedAt__c=at(1));
        DTO_TestExecution__c post=new DTO_TestExecution__c(State__c='Passed');
        insert as system new List<DTO_TestExecution__c>{pre,post};
        Test.setCreatedDate(post.Id,at(3));
        post=[SELECT Id,CreatedDate,DeploymentEvidence__c FROM DTO_TestExecution__c WHERE Id=:post.Id WITH SYSTEM_MODE];
        Id branchId=fakeId(Flosum__Branch__c.SObjectType),orgId=fakeId(Flosum__Organisation__c.SObjectType);
        pre.Branch__c=branchId;post.Branch__c=branchId;
        Flosum__Metadata_Log__c item=log(branchId,orgId);item.Id=fakeId(Flosum__Metadata_Log__c.SObjectType);
        List<Flosum__Metadata_Log__c> logs=new List<Flosum__Metadata_Log__c>{item};
        System.assertEquals(null,DTO_DeploymentEvidence.candidateResult(pre,post,orgId,logs).get('saved'));
        Map<String,Object> saved=DTO_DeploymentEvidence.associateFromLogs(pre,post,item.Id,orgId,logs);
        System.assertEquals(item.Id,saved.get('id'));
        System.assertEquals(false,saved.get('ambiguous'));
        post=[SELECT Id,CreatedDate,DeploymentEvidence__c FROM DTO_TestExecution__c WHERE Id=:post.Id WITH SYSTEM_MODE];
        System.assertNotEquals(null,DTO_DeploymentEvidence.candidateResult(pre,post,orgId,logs).get('saved'));
        Map<String,Object> hidden=(Map<String,Object>)DTO_DeploymentEvidence.candidateResult(pre,post,orgId,new List<Flosum__Metadata_Log__c>()).get('saved');
        System.assertEquals(true,hidden.get('unavailable'));
        System.assertEquals(false,hidden.containsKey('id'));
        try{DTO_DeploymentEvidence.associateFromLogs(pre,post,item.Id,orgId,new List<Flosum__Metadata_Log__c>());System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('indisponível'));}
    }

    // Unlike the evidence fixture above, organization() deliberately queries in
    // USER_MODE. Exercise its missing-target contract with a permissioned test
    // actor, not the deployment user's profile or pre-existing assignments.
    @IsTest static void rejectsMissingHistoricalTargetAsAuthorizedActor(){
        List<Profile> profiles=[
            SELECT Id FROM Profile
            WHERE UserLicense.Name='Salesforce' AND PermissionsViewAllData=false
            AND PermissionsModifyAllData=false
            AND Name IN ('Minimum Access - Salesforce','Standard User')
            WITH SYSTEM_MODE ORDER BY Name LIMIT 1
        ];
        if(profiles.isEmpty()){
            profiles=[SELECT Id FROM Profile WHERE UserLicense.Name='Salesforce'
                AND PermissionsViewAllData=false AND PermissionsModifyAllData=false
                WITH SYSTEM_MODE ORDER BY Name LIMIT 1];
        }
        System.assertEquals(1,profiles.size(),'DTO_TEST_ACTOR_PROFILE');
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        User actor=new User(Alias='dtoev',LastName='DTO evidence test',
            Email='dto.evidence@example.invalid',Username='dto.evidence.'+unique+'@example.invalid',
            ProfileId=profiles[0].Id,TimeZoneSidKey='America/Sao_Paulo',
            LocaleSidKey='en_US',EmailEncodingKey='UTF-8',LanguageLocaleKey='en_US',IsActive=true);
        insert as system actor;
        // The application permission set grants DTO target CRUD/FLS. Flosum
        // access is intentionally not bundled by DTO in production.
        PermissionSet operator=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Operator'
            WITH SYSTEM_MODE LIMIT 1];
        PermissionSet nativeRead=new PermissionSet(Name='DTOEvidence'+unique,Label='DTO evidence test organization read');
        insert as system nativeRead;
        insert as system new ObjectPermissions(ParentId=nativeRead.Id,
            SObjectType='Flosum__Organisation__c',PermissionsRead=true);
        insert as system new FieldPermissions(ParentId=nativeRead.Id,
            SObjectType='Flosum__Organisation__c',Field='Flosum__Organisation__c.Flosum__Organisation_ID__c',
            PermissionsRead=true,PermissionsEdit=false);
        insert as system new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId=actor.Id,PermissionSetId=operator.Id),
            new PermissionSetAssignment(AssigneeId=actor.Id,PermissionSetId=nativeRead.Id)
        };
        System.runAs(actor){
            System.assert(DTO_TestTarget__c.SObjectType.getDescribe().isAccessible(),'DTO_TEST_TARGET_READ');
            System.assert(DTO_TestTarget__c.Organization__c.getDescribe().isAccessible(),'DTO_TEST_TARGET_ORGANIZATION_READ');
            System.assert(Flosum__Organisation__c.SObjectType.getDescribe().isAccessible(),'DTO_TEST_FLOSUM_ORG_READ');
            System.assert(Flosum__Organisation__c.Flosum__Organisation_ID__c.getDescribe().isAccessible(),'DTO_TEST_FLOSUM_ORG_ID_READ');
            Boolean rejected=false;
            try{
                DTO_DeploymentEvidence.organization(new DTO_TestExecution__c(),new DTO_TestExecution__c());
            }catch(AuraHandledException e){
                rejected=true;
                System.assertEquals('Target histórico indisponível.',e.getMessage());
            }
            System.assert(rejected,'Missing target must be rejected by the application');
        }
    }
}
