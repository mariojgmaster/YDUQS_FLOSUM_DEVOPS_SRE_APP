@IsTest
private with sharing class DTO_AccessPolicyTest {
    private static Id ordinaryProfile() {
        List<Profile> profiles=[
            SELECT Id,Name FROM Profile
            WHERE Name IN ('Standard User','Minimum Access - Salesforce')
            AND UserLicense.Name='Salesforce'
            AND PermissionsViewAllData=false
            AND PermissionsModifyAllData=false
            WITH SYSTEM_MODE ORDER BY Name ASC LIMIT 1
        ];
        if(profiles.isEmpty()) {
            // Localized/renamed standard profiles: stay within Salesforce
            // licenses and exclude global visibility; native privacy tests
            // below still reject a profile with object/file-specific grants.
            profiles=[
                SELECT Id,Name FROM Profile WHERE UserLicense.Name='Salesforce'
                AND PermissionsViewAllData=false AND PermissionsModifyAllData=false
                WITH SYSTEM_MODE ORDER BY Name LIMIT 1
            ];
        }
        System.assertEquals(1,profiles.size(),'BRANCH_SETUP_NO_ORDINARY_PROFILE');
        return profiles[0].Id;
    }

    private static User fixture(String tag,Id profileId,String unique) {
        return new User(
            Alias='dto'+tag,LastName='DTO branch test '+tag,
            Email='dto.branch.'+tag+'@example.invalid',
            Username='dto.branch.'+tag+'.'+unique+'@example.invalid',
            ProfileId=profileId,TimeZoneSidKey='America/Sao_Paulo',
            LocaleSidKey='en_US',EmailEncodingKey='UTF-8',
            LanguageLocaleKey='en_US',IsActive=true);
    }


    private static Id permission(String name) {
        return [SELECT Id FROM PermissionSet WHERE Name=:name WITH SYSTEM_MODE LIMIT 1].Id;
    }
    private static Id createExecution(User owner,Id branchId) {
        DTO_TestExecution__c run;
        System.runAs(owner) {
            run=new DTO_TestExecution__c(Branch__c=branchId,State__c='Passed');
            insert as system run;
        }
        return run.Id;
    }
    private static Boolean nativeBranch(User actor,Id branchId) {
        Boolean result=false;
        System.runAs(actor) {
            if (Flosum__Branch__c.SObjectType.getDescribe().isAccessible())
                result=([SELECT COUNT() FROM Flosum__Branch__c WHERE Id=:branchId WITH USER_MODE]==1);
        }
        return result;
    }
    // Test transaction only: no Branch DML. When native OWD requires it,
    // create a temporary manual share to a synthetic user, rolled back by Apex.
    private static SObject grantIfNeeded(User actor,Id branchId,User adminActor) {
        if (nativeBranch(actor,branchId)) return null;
        Schema.SObjectType shareType=Schema.getGlobalDescribe().get('Flosum__Branch__Share');
        System.assertNotEquals(null,shareType,'I1C_SHARE_TYPE');
        SObject share=shareType.newSObject();
        share.put('ParentId',branchId);
        share.put('UserOrGroupId',actor.Id);
        share.put('AccessLevel','Read');
        share.put('RowCause','Manual');
        System.runAs(adminActor) { insert as system share; }
        return share;
    }
    private static void requireDenied(Id branchId,Id runId,String hash) {
        Boolean denied=false;
        try { DTO_AccessPolicy.readSummary(branchId,runId); }
        catch(DTO_AccessPolicy.AccessException e) { denied=true; System.assertEquals('DTO_ACCESS_DENIED',e.getMessage()); }
        System.assert(denied,'I1C_SUMMARY_DENIED');
        denied=false;
        try { DTO_AccessPolicy.listSummaries(branchId,null); }
        catch(DTO_AccessPolicy.AccessException e) { denied=true; }
        System.assert(denied,'I1C_LIST_DENIED');
        denied=false;
        try { DTO_SnapshotPageStore.readPage(branchId,runId,'Methods',0,hash); }
        catch(DTO_SnapshotPageStore.SnapshotException e) { denied=true; System.assertEquals('DTO_ACCESS_DENIED',e.getMessage()); }
        System.assert(denied,'I1C_SNAPSHOT_DENIED');
    }
    @IsTest(SeeAllData=true) static void stage01AuthorizedCrossUserAndNativeMatrix() {
        Id profileId=ordinaryProfile();
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        List<User> users=new List<User>();
        for (String tag : new List<String>{'a','b','c','d','e'}) users.add(fixture(tag,profileId,unique));
        insert as system users;
        Id operator=permission('DTO_Test_Operator'), admin=permission('DTO_Test_Admin');
        PermissionSet branchAccess=new PermissionSet(Name='DTOBranch'+unique,Label='DTO synthetic Branch Read');
        insert as system branchAccess;
        ObjectPermissions branchRead=new ObjectPermissions(ParentId=branchAccess.Id,SObjectType='Flosum__Branch__c',PermissionsRead=true);
        insert as system branchRead;
        List<PermissionSetAssignment> assignments=new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId=users[0].Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=users[1].Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=users[2].Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=users[3].Id,PermissionSetId=admin),
            new PermissionSetAssignment(AssigneeId=users[0].Id,PermissionSetId=branchAccess.Id),
            new PermissionSetAssignment(AssigneeId=users[1].Id,PermissionSetId=branchAccess.Id),
            new PermissionSetAssignment(AssigneeId=users[4].Id,PermissionSetId=branchAccess.Id)
        };
        insert as system assignments;
        // Existing sandbox Branch IDs are read only; no clone, validation-rule
        // bypass, or Branch record mutation. All DTO data/users/shares rollback.
        List<Flosum__Branch__c> branches=[
            SELECT Id FROM Flosum__Branch__c WITH SYSTEM_MODE ORDER BY Id LIMIT 2
        ];
        System.assertEquals(2,branches.size(),'I1C_TWO_BRANCHES_REQUIRED');
        Flosum__Branch__c branch=branches[0],otherBranch=branches[1];
        User adminActor=new User(Id=UserInfo.getUserId());
        grantIfNeeded(users[0],branch.Id,adminActor);
        SObject share=grantIfNeeded(users[1],branch.Id,adminActor);
        grantIfNeeded(users[4],branch.Id,adminActor);
        System.assert(nativeBranch(users[4],branch.Id),'I1C_E_BRANCH_WITHOUT_DTO');
        System.assert(nativeBranch(users[0],branch.Id),'I1C_A_BRANCH_NATIVE');
        System.assert(nativeBranch(users[1],branch.Id),'I1C_B_BRANCH_NATIVE');
        Id runId=createExecution(users[0],branch.Id), otherRun=createExecution(users[0],otherBranch.Id);
        Blob data=Blob.valueOf('I1C synthetic authorized bytes');
        String hash;
        System.runAs(users[0]) {
            hash=DTO_SnapshotPageStore.writePage(branch.Id,runId,'Methods',0,data);
            System.assertEquals(runId,DTO_AccessPolicy.readSummary(branch.Id,runId).Id);
            System.assertEquals(1,DTO_AccessPolicy.listSummaries(branch.Id,null).size());
        }
        System.runAs(users[1]) {
            System.assert(DTO_AccessPolicy.canOperate());
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c WHERE Id=:runId WITH USER_MODE]);
            System.assertEquals(data.toString(),DTO_SnapshotPageStore.readPage(branch.Id,runId,'Methods',0,hash).toString());
            System.assertEquals(runId,DTO_AccessPolicy.readSummary(branch.Id,runId).Id);
            System.assertEquals(1,DTO_AccessPolicy.listSummaries(branch.Id,null).size());
            System.assertEquals(0,DTO_AccessPolicy.listSummaries(branch.Id,runId).size());
            Boolean denied=false;
            try { DTO_AccessPolicy.readSummary(branch.Id,otherRun); }
            catch(DTO_AccessPolicy.AccessException e) { denied=true; }
            System.assert(denied,'I1C_CROSS_BRANCH_ID_DENIED');
            denied=false;
            try { DTO_AccessPolicy.listSummaries(branch.Id,otherRun); }
            catch(DTO_AccessPolicy.AccessException e) { denied=true; }
            System.assert(denied,'I1C_CROSS_BRANCH_CURSOR_DENIED');
            denied=false;
            try { DTO_SnapshotPageStore.writePage(branch.Id,runId,'Methods',1,data); }
            catch(DTO_SnapshotPageStore.SnapshotException e) { denied=true; }
            System.assert(denied,'I1C_WRITE_OWNER_ONLY');
        }
        // C and Admin: authorize exactly as native Flosum authorizes, not as
        // an assumed profile policy. If sharing/CRUD already grants access,
        // they are actually authorized and must not be called a denial.
        for (Integer i=2;i<4;i++) {
            Boolean nativeAllowed=nativeBranch(users[i],branch.Id);
            System.runAs(users[i]) {
                System.assert(DTO_AccessPolicy.canOperate());
                if (nativeAllowed) {
                    System.assertEquals(runId,DTO_AccessPolicy.readSummary(branch.Id,runId).Id);
                    System.assertEquals(1,DTO_AccessPolicy.listSummaries(branch.Id,null).size());
                    System.assertEquals(data.toString(),DTO_SnapshotPageStore.readPage(branch.Id,runId,'Methods',0,hash).toString());
                } else requireDenied(branch.Id,runId,hash);
            }
        }
        System.runAs(users[4]) {
            System.assertEquals(false,DTO_AccessPolicy.canOperate());
            requireDenied(branch.Id,runId,hash);
        }
        // Deliberately missing typed Branch: positive DTO user still cannot
        // obtain any row, page or list outside a visible Branch.
        Id absent=Id.valueOf(Flosum__Branch__c.SObjectType.getDescribe().getKeyPrefix()+'000000000001');
        System.runAs(users[1]) {
            Set<Id> allowed=DTO_AccessPolicy.visibleBranches(new Set<Id>{branch.Id,absent});
            System.assertEquals(new Set<Id>{branch.Id},allowed);
            requireDenied(absent,runId,hash);
        }
        // Remove the specific grant created for B. If baseline native access
        // remains, the grant removal is not a true revocation: verify the
        // policy still matches native access and do not assert otherwise.
        if (share != null) {
            System.runAs(adminActor) { delete as system share; }
        } else {
            PermissionSetAssignment branchGrant=assignments[5];
            System.runAs(adminActor) { delete as system branchGrant; }
        }
        Boolean afterGrantRemoval=nativeBranch(users[1],branch.Id);
        System.runAs(users[1]) {
            System.assert(DTO_AccessPolicy.canOperate(),'I1C_B_STILL_DTO');
            if (afterGrantRemoval) System.assertEquals(runId,DTO_AccessPolicy.readSummary(branch.Id,runId).Id);
            else requireDenied(branch.Id,runId,hash);
        }
        // Explicit DTO capability revocation in the test; even when Branch
        // remains visible natively, no subsequent DTO read may succeed.
        PermissionSetAssignment dtoGrant=assignments[1];
        System.runAs(adminActor) { delete as system dtoGrant; }
        System.runAs(users[1]) {
            System.assertEquals(false,DTO_AccessPolicy.canOperate(),'I1C_DTO_REVOKED');
            requireDenied(branch.Id,runId,hash);
        }
    }
    @IsTest static void stage02WrongIdsAndMissingCapability() {
        Id bogus=Id.valueOf(Flosum__Branch__c.SObjectType.getDescribe().getKeyPrefix()+'000000000001');
        User actor=fixture('n',ordinaryProfile(),EncodingUtil.convertToHex(Crypto.generateAesKey(128)));
        insert as system actor;
        System.runAs(actor) {
            System.assertEquals(false,DTO_AccessPolicy.canOperate());
            Boolean denied=false;
            try { DTO_AccessPolicy.requireBranch(bogus); }
            catch(DTO_AccessPolicy.AccessException e) { denied=true; }
            System.assert(denied);
            denied=false;
            try { DTO_AccessPolicy.requireBranch(actor.Id); }
            catch(DTO_AccessPolicy.AccessException e) { denied=true; }
            System.assert(denied);
        }
    }
}
