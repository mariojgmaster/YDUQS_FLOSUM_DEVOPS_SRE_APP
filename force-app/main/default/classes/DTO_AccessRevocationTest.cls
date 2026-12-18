/**
 * Strict sandbox-only proof of native Branch sharing revocation.
 * All users, DTO rows and manual shares are Apex test fixtures and rollback.
 * No Branch record is created or updated; only existing typed IDs are sampled.
 */
@IsTest
private with sharing class DTO_AccessRevocationTest {
    private static Id profileId() {
        List<Profile> profiles=[SELECT Id,Name FROM Profile
            WHERE Name IN ('Minimum Access - Salesforce','Standard User') AND UserLicense.Name='Salesforce'
            AND PermissionsViewAllData=false AND PermissionsModifyAllData=false
            WITH SYSTEM_MODE ORDER BY Name LIMIT 2];
        if(profiles.isEmpty())profiles=[SELECT Id,Name FROM Profile WHERE UserLicense.Name='Salesforce'
            AND PermissionsViewAllData=false AND PermissionsModifyAllData=false WITH SYSTEM_MODE ORDER BY Name LIMIT 5];
        System.assert(!profiles.isEmpty(),'DTO_REVOCATION_NO_PROFILE');
        return profiles[0].Id;
    }
    private static User fixture(String tag,Id profile,String nonce){
        return new User(Alias='dtr'+tag,LastName='DTO revocation '+tag,
            Username='dto.revoke.'+tag+'.'+nonce+'@example.invalid',Email='dto.revoke.'+tag+'@example.invalid',
            ProfileId=profile,TimeZoneSidKey='America/Sao_Paulo',LocaleSidKey='en_US',
            EmailEncodingKey='UTF-8',LanguageLocaleKey='en_US',IsActive=true);
    }
    private static Id permission(String name){
        return [SELECT Id FROM PermissionSet WHERE Name=:name WITH SYSTEM_MODE LIMIT 1].Id;
    }
    private static Set<Id> nativeVisible(User actor,Set<Id> ids){
        Set<Id> visible=new Set<Id>();
        System.runAs(actor){
            System.assert(Flosum__Branch__c.SObjectType.getDescribe().isAccessible(),'DTO_REVOCATION_BRANCH_CRUD');
            for(Flosum__Branch__c b:[SELECT Id FROM Flosum__Branch__c WHERE Id IN :ids WITH USER_MODE])visible.add(b.Id);
        }
        return visible;
    }
    private static SObject share(Id branchId,User actor,User adminActor){
        Schema.SObjectType typeToken=Schema.getGlobalDescribe().get('Flosum__Branch__Share');
        System.assertNotEquals(null,typeToken,'DTO_REVOCATION_SHARE_UNAVAILABLE');
        SObject row=typeToken.newSObject();
        row.put('ParentId',branchId);row.put('UserOrGroupId',actor.Id);
        row.put('AccessLevel','Read');row.put('RowCause','Manual');
        System.runAs(adminActor){insert as system row;}
        return row;
    }
    private static void denied(Id branchId,Id executionId,String hash){
        Boolean summaryDenied=false,listDenied=false,pageDenied=false;
        try{DTO_AccessPolicy.readSummary(branchId,executionId);}
        catch(DTO_AccessPolicy.AccessException ex){summaryDenied=true;}
        try{DTO_AccessPolicy.listSummaries(branchId,null);}
        catch(DTO_AccessPolicy.AccessException ex){listDenied=true;}
        try{DTO_SnapshotPageStore.readPage(branchId,executionId,'Methods',0,hash);}
        catch(DTO_SnapshotPageStore.SnapshotException ex){pageDenied=true;}
        System.assert(summaryDenied&&listDenied&&pageDenied,'DTO_REVOCATION_SERVICES_DENY');
    }
    private class Fixture { User a; User b; User c; Set<Id> candidates; }
    private static Fixture setup(){
        Id profile=profileId();
        String nonce=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        User a=fixture('a',profile,nonce),b=fixture('b',profile,nonce),c=fixture('c',profile,nonce);
        insert as system new List<User>{a,b,c};
        Id operator=permission('DTO_Test_Operator'),admin=permission('DTO_Test_Admin');
        PermissionSet branchAccess=new PermissionSet(Name='DTORevoke'+nonce,Label='DTO revocation synthetic Branch read');
        insert as system branchAccess;
        insert as system new ObjectPermissions(ParentId=branchAccess.Id,SObjectType='Flosum__Branch__c',PermissionsRead=true);
        insert as system new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId=a.Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=b.Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=c.Id,PermissionSetId=admin),
            new PermissionSetAssignment(AssigneeId=a.Id,PermissionSetId=branchAccess.Id),
            new PermissionSetAssignment(AssigneeId=b.Id,PermissionSetId=branchAccess.Id),
            new PermissionSetAssignment(AssigneeId=c.Id,PermissionSetId=branchAccess.Id)};
        // Bounded sample from both ends of the Branch ID range. Never export IDs.
        Set<Id> candidates=new Set<Id>();
        for(Flosum__Branch__c row:[SELECT Id FROM Flosum__Branch__c WITH SYSTEM_MODE ORDER BY Id ASC LIMIT 100])candidates.add(row.Id);
        for(Flosum__Branch__c row:[SELECT Id FROM Flosum__Branch__c WITH SYSTEM_MODE ORDER BY Id DESC LIMIT 100])candidates.add(row.Id);
        System.assert(!candidates.isEmpty(),'DTO_REVOCATION_NO_BRANCH_FIXTURE');
        Fixture fixture=new Fixture();fixture.a=a;fixture.b=b;fixture.c=c;fixture.candidates=candidates;return fixture;
    }
    private static List<Id> restricted(Fixture fixture){
        Set<Id> candidates=fixture.candidates;
        Set<Id> bBefore=nativeVisible(fixture.b,candidates),cBefore=nativeVisible(fixture.c,candidates);
        List<Id> inaccessible=new List<Id>();
        for(Id candidate:candidates)if(!bBefore.contains(candidate)&&!cBefore.contains(candidate))inaccessible.add(candidate);
        return inaccessible;
    }
    @IsTest(SeeAllData=true)
    static void stage01SyntheticProfileAndBranchRead(){
        Fixture fixture=setup();
        System.assert(!fixture.candidates.isEmpty());
        nativeVisible(fixture.b,fixture.candidates);
        nativeVisible(fixture.c,fixture.candidates);
        System.runAs(fixture.b){System.assert(DTO_AccessPolicy.canOperate());}
    }
    @IsTest(SeeAllData=true)
    static void stage02ActualRestrictedBranchFixtureExists(){
        Fixture fixture=setup();
        System.assert(!restricted(fixture).isEmpty(),'DTO_REVOCATION_NO_RESTRICTED_BRANCH_FIXTURE');
    }
    @IsTest(SeeAllData=true)
    static void stage03NativeShareGrantReadRevoke(){
        Fixture fixture=setup();
        User a=fixture.a,b=fixture.b,c=fixture.c;
        List<Id> inaccessible=restricted(fixture);
        System.assert(!inaccessible.isEmpty(),'DTO_REVOCATION_NO_RESTRICTED_BRANCH_FIXTURE');
        inaccessible.sort();
        Id branchId=inaccessible[0];Set<Id> scoped=new Set<Id>{branchId};
        User adminActor=new User(Id=UserInfo.getUserId());
        if(!nativeVisible(a,scoped).contains(branchId))share(branchId,a,adminActor);
        SObject bShare=share(branchId,b,adminActor);
        System.assert(nativeVisible(b,scoped).contains(branchId),'DTO_REVOCATION_NATIVE_GRANTED');
        System.assert(!nativeVisible(c,scoped).contains(branchId),'DTO_REVOCATION_ADMIN_RESTRICTED');
        Id executionId;String hash;
        System.runAs(a){
            DTO_TestExecution__c run=new DTO_TestExecution__c(Branch__c=branchId,State__c='Passed');
            insert as system run;executionId=run.Id;
            hash=DTO_SnapshotPageStore.writePage(branchId,executionId,'Methods',0,Blob.valueOf('strict synthetic proof'));
        }
        System.runAs(b){
            System.assert(DTO_AccessPolicy.canOperate(),'DTO_REVOCATION_DTO_PRESENT');
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c WHERE Id=:executionId WITH USER_MODE],'DTO_REVOCATION_NATIVE_DTO_PRIVATE');
            System.assertEquals(executionId,DTO_AccessPolicy.readSummary(branchId,executionId).Id);
            System.assertEquals(1,DTO_AccessPolicy.listSummaries(branchId,null).size());
            System.assertEquals('strict synthetic proof',DTO_SnapshotPageStore.readPage(branchId,executionId,'Methods',0,hash).toString());
        }
        System.runAs(c){System.assert(DTO_AccessPolicy.canOperate());denied(branchId,executionId,hash);}
        System.runAs(adminActor){delete as system bShare;}
        System.assert(!nativeVisible(b,scoped).contains(branchId),'DTO_REVOCATION_NATIVE_STILL_VISIBLE');
        System.runAs(b){
            System.assert(DTO_AccessPolicy.canOperate(),'DTO_REVOCATION_DTO_REMAINS');
            denied(branchId,executionId,hash);
        }
    }
}
