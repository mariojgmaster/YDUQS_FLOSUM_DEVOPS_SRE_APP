@IsTest
private with sharing class DTO_AccessSpikeTest {
    /*
     * Test-only platform probe: no endpoint, no real data, no managed-object
     * DML, no sharing grant, no callout, no production code. Every fixture is
     * rolled back. The narrow elevated queries are not application features;
     * SPEC-009 requires separate capability/Branch/manifest validation first.
     *
     * Separate test methods identify the failing stage even when the
     * public-repo CI diagnostic deliberately strips Salesforce error details.
     */
    private static final String FIXTURE='DTO_SPIKE_SYNTHETIC_PAGE_V1';

    // System.runAs enforces the caller's sharing in the test class itself.
    // The platform docs specify that a called method obeys the sharing
    // declaration of its defining class. The helper is private and test-only.
    private without sharing class MediatedProbe {
        List<DTO_TestExecution__c> readExecution(Id runId) {
            return [SELECT OwnerId FROM DTO_TestExecution__c
                WHERE Id=:runId WITH SYSTEM_MODE LIMIT 1];
        }

        List<ContentVersion> readVersion(Id versionId) {
            return [SELECT VersionData,CreatedById FROM ContentVersion
                WHERE Id=:versionId WITH SYSTEM_MODE LIMIT 1];
        }
    }

    private static Id ordinaryProfile() {
        List<Profile> profiles=[
            SELECT Id,Name FROM Profile
            WHERE Name IN ('Standard User','Minimum Access - Salesforce')
            AND UserLicense.Name='Salesforce'
            AND PermissionsViewAllData=false
            AND PermissionsModifyAllData=false
            WITH SYSTEM_MODE ORDER BY Name DESC LIMIT 1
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
        System.assertEquals(1,profiles.size(),'SPIKE_SETUP_NO_ORDINARY_PROFILE');
        return profiles[0].Id;
    }

    private static User fixture(String tag,Id profileId,String unique) {
        return new User(
            Alias='dto'+tag,LastName='DTO access spike '+tag,
            Email='dto.spike.'+tag+'@example.invalid',
            Username='dto.spike.'+tag+'.'+unique+'@example.invalid',
            ProfileId=profileId,TimeZoneSidKey='America/Sao_Paulo',
            LocaleSidKey='en_US',EmailEncodingKey='UTF-8',
            LanguageLocaleKey='en_US',IsActive=true);
    }

    private static List<User> actors(Integer count,Boolean grant) {
        Id profileId=ordinaryProfile();
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        List<User> users=new List<User>();
        for(Integer i=0;i<count;i++) users.add(fixture(String.valueOf(i),profileId,unique));
        insert as system users;
        if(grant) {
            List<PermissionSet> sets=[SELECT Id FROM PermissionSet
                WHERE Name='DTO_Test_Operator' WITH SYSTEM_MODE LIMIT 1];
            System.assertEquals(1,sets.size(),'SPIKE_SETUP_OPERATOR_PS_MISSING');
            List<PermissionSetAssignment> assignments=new List<PermissionSetAssignment>();
            for(User u:users) assignments.add(new PermissionSetAssignment(
                AssigneeId=u.Id,PermissionSetId=sets[0].Id));
            insert as system assignments;
        }
        return users;
    }

    private static Id createRun(User u) {
        DTO_TestExecution__c run;
        System.runAs(u) {
            run=new DTO_TestExecution__c(State__c='Passed');
            insert as system run;
        }
        return run.Id;
    }

    private static Id createFile(User u) {
        ContentVersion fileVersion;
        System.runAs(u) {
            fileVersion=new ContentVersion(Title='DTO_SPIKE_PRIVATE',PathOnClient='DTO_SPIKE_PRIVATE.json',
                VersionData=Blob.valueOf(FIXTURE));
            insert as user fileVersion;
        }
        return fileVersion.Id;
    }

    @IsTest static void stage01OrdinaryActorWithoutDto() {
        User a=actors(1,false)[0];
        System.runAs(a) {
            System.assertEquals(false,FeatureManagement.checkPermission('DTO_Operate'));
        }
    }

    @IsTest static void stage02OperatorPermissionGrant() {
        User a=actors(1,true)[0];
        System.runAs(a) {
            System.assertEquals(true,FeatureManagement.checkPermission('DTO_Operate'));
        }
    }

    @IsTest static void stage03OwnerCanReadPrivateExecution() {
        User a=actors(1,true)[0];
        Id runId=createRun(a);
        System.runAs(a) {
            System.assertEquals(1,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:runId WITH USER_MODE]);
        }
    }

    @IsTest static void stage04OwnerCanCreateAndReadPrivateFile() {
        User a=actors(1,true)[0];
        Id versionId=createFile(a);
        System.runAs(a) {
            List<ContentVersion> found=[SELECT VersionData,CreatedById FROM ContentVersion
                WHERE Id=:versionId WITH USER_MODE LIMIT 1];
            System.assertEquals(1,found.size());
            System.assertEquals(a.Id,found[0].CreatedById);
            System.assertEquals(FIXTURE,found[0].VersionData.toString());
        }
    }

    @IsTest static void stage05NativeCrossUserExecutionDenied() {
        List<User> users=actors(2,true);
        Id runId=createRun(users[0]);
        Id ownId=createRun(users[1]);
        System.runAs(users[1]) {
            System.assertEquals(1,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:ownId WITH USER_MODE]);
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:runId WITH USER_MODE]);
        }
    }

    @IsTest static void stage06NativeCrossUserFileDenied() {
        List<User> users=actors(2,true);
        Id versionId=createFile(users[0]);
        Id ownVersion=createFile(users[1]);
        System.runAs(users[1]) {
            System.assertEquals(1,[SELECT COUNT() FROM ContentVersion
                WHERE Id=:ownVersion WITH USER_MODE]);
            System.assertEquals(0,[SELECT COUNT() FROM ContentVersion
                WHERE Id=:versionId WITH USER_MODE]);
        }
    }

    @IsTest static void stage07MediatedCrossUserExecutionReadable() {
        List<User> users=actors(2,true);
        Id runId=createRun(users[0]);
        System.runAs(users[1]) {
            List<DTO_TestExecution__c> found=new MediatedProbe().readExecution(runId);
            System.assertEquals(1,found.size());
            System.assertEquals(users[0].Id,found[0].OwnerId);
            // A mediated query must not produce new native access.
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:runId WITH USER_MODE]);
        }
    }

    @IsTest static void stage08MediatedCrossUserPrivateFileReadable() {
        List<User> users=actors(2,true);
        Id versionId=createFile(users[0]);
        System.runAs(users[1]) {
            List<ContentVersion> found=new MediatedProbe().readVersion(versionId);
            System.assertEquals(1,found.size());
            System.assertEquals(users[0].Id,found[0].CreatedById);
            System.assertEquals(FIXTURE,found[0].VersionData.toString());
            // The raw file must remain inaccessible to an ordinary user.
            System.assertEquals(0,[SELECT COUNT() FROM ContentVersion
                WHERE Id=:versionId WITH USER_MODE]);
        }
    }

    @IsTest static void stage09LegacyEndpointRejectsNoDto() {
        User c=actors(1,false)[0];
        System.runAs(c) {
            Boolean denied=false;
            try {
                DTO_ExecutionController.listExecutions(null);
            } catch(AuraHandledException e) {
                denied=e.getMessage().contains('Sem permissão');
            }
            System.assertEquals(true,denied);
        }
    }
}
