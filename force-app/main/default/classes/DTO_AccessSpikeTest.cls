@IsTest
private without sharing class DTO_AccessSpikeTest {
    /*
     * Deliberately test-only. No AuraEnabled/REST endpoint, callout, sharing
     * change, managed-package DML or real record identifiers. All DML rolls
     * back with the test. The elevated query probes platform behavior only;
     * it must NOT be copied into a client-facing controller without the
     * Branch/capability/manifest gates from SPEC-009.
     */
    private static User fixture(String tag, Id profileId, String unique) {
        return new User(
            Alias='dto'+tag, LastName='DTO access spike '+tag,
            Email='dto.spike.'+tag+'@example.invalid',
            Username='dto.spike.'+tag+'.'+unique+'@example.invalid',
            ProfileId=profileId, TimeZoneSidKey='America/Sao_Paulo',
            LocaleSidKey='en_US', EmailEncodingKey='UTF-8',
            LanguageLocaleKey='en_US', IsActive=true
        );
    }

    private static Id ordinaryProfile() {
        // Prefer the standard Salesforce profile (not a System Administrator).
        // Fail closed rather than silently using an elevated integration user.
        List<Profile> profiles=[
            SELECT Id, Name FROM Profile
            WHERE Name IN ('Standard User','Minimum Access - Salesforce')
            AND UserLicense.Name='Salesforce'
            AND PermissionsViewAllData=false
            AND PermissionsModifyAllData=false
            WITH SYSTEM_MODE ORDER BY Name DESC LIMIT 1
        ];
        System.assertEquals(1,profiles.size(),'SPIKE_SETUP_NO_ORDINARY_PROFILE');
        return profiles[0].Id;
    }

    @IsTest static void privateRecordAndFileAcrossOrdinaryUsers() {
        Id profileId=ordinaryProfile();
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        User a=fixture('a',profileId,unique);
        User b=fixture('b',profileId,unique);
        User c=fixture('c',profileId,unique);
        insert as system new List<User>{a,b,c};
        List<PermissionSet> ps=[
            SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Operator'
            WITH SYSTEM_MODE LIMIT 1
        ];
        System.assertEquals(1,ps.size(),'SPIKE_SETUP_OPERATOR_PS_MISSING');
        insert as system new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId=a.Id,PermissionSetId=ps[0].Id),
            new PermissionSetAssignment(AssigneeId=b.Id,PermissionSetId=ps[0].Id)
        };

        DTO_TestExecution__c run;
        ContentVersion ownerFile;
        ContentVersion readerFile;
        Blob synthetic=Blob.valueOf('DTO_SPIKE_SYNTHETIC_PAGE_V1');

        System.runAs(a) {
            System.assertEquals(true,FeatureManagement.checkPermission('DTO_Operate'),
                'SPIKE_OWNER_MISSING_DTO_PERMISSION');
            // Intentionally no Branch/Target: isolate native private storage,
            // avoid modifying or exercising a managed Flosum object.
            run=new DTO_TestExecution__c(State__c='Passed');
            insert as system run;
            // Same private-file upload pattern used by the DTO archives.
            ownerFile=new ContentVersion(
                Title='DTO_SPIKE_OWNER',PathOnClient='DTO_SPIKE_OWNER.json',
                VersionData=synthetic);
            insert as user ownerFile;
            System.assertEquals(1,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:run.Id WITH USER_MODE],'SPIKE_OWNER_CANNOT_READ_RUN');
            List<ContentVersion> own=[
                SELECT VersionData,CreatedById FROM ContentVersion
                WHERE Id=:ownerFile.Id WITH USER_MODE LIMIT 1
            ];
            System.assertEquals(1,own.size(),'SPIKE_OWNER_CANNOT_READ_FILE');
            System.assertEquals(a.Id,own[0].CreatedById,'SPIKE_WRONG_FILE_AUTHOR');
            System.assertEquals(synthetic.toString(),own[0].VersionData.toString(),
                'SPIKE_OWNER_FILE_MISMATCH');
        }

        System.runAs(b) {
            System.assertEquals(true,FeatureManagement.checkPermission('DTO_Operate'),
                'SPIKE_READER_MISSING_DTO_PERMISSION');
            System.assertNotEquals(a.Id,UserInfo.getUserId(),'SPIKE_NOT_CROSS_USER');
            // Verify same reader is capable of reading its own Results/Files.
            DTO_TestExecution__c ownRun=new DTO_TestExecution__c(State__c='Passed');
            insert as system ownRun;
            readerFile=new ContentVersion(
                Title='DTO_SPIKE_READER',PathOnClient='DTO_SPIKE_READER.json',
                VersionData=synthetic);
            insert as user readerFile;
            System.assertEquals(1,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:ownRun.Id WITH USER_MODE],'SPIKE_READER_CANNOT_READ_OWN_RUN');
            System.assertEquals(1,[SELECT COUNT() FROM ContentVersion
                WHERE Id=:readerFile.Id WITH USER_MODE],'SPIKE_READER_CANNOT_READ_OWN_FILE');

            // Native access must remain denied, even though both users use DTO.
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:run.Id WITH USER_MODE],'SPIKE_NATIVE_RUN_NOT_PRIVATE');
            System.assertEquals(0,[SELECT COUNT() FROM ContentVersion
                WHERE Id=:ownerFile.Id WITH USER_MODE],'SPIKE_NATIVE_FILE_NOT_PRIVATE');

            // The class explicitly uses without sharing and the fixed-ID
            // query explicitly uses SYSTEM_MODE, solely to prove the primitive.
            List<DTO_TestExecution__c> mediatedRun=[
                SELECT OwnerId FROM DTO_TestExecution__c
                WHERE Id=:run.Id WITH SYSTEM_MODE LIMIT 1
            ];
            System.assertEquals(1,mediatedRun.size(),'SPIKE_MEDIATED_RUN_UNAVAILABLE');
            System.assertEquals(a.Id,mediatedRun[0].OwnerId,'SPIKE_MEDIATED_RUN_WRONG_OWNER');
            List<ContentVersion> mediatedFile=[
                SELECT VersionData,CreatedById FROM ContentVersion
                WHERE Id=:ownerFile.Id WITH SYSTEM_MODE LIMIT 1
            ];
            System.assertEquals(1,mediatedFile.size(),'SPIKE_MEDIATED_FILE_UNAVAILABLE');
            System.assertEquals(a.Id,mediatedFile[0].CreatedById,'SPIKE_MEDIATED_FILE_WRONG_AUTHOR');
            System.assertEquals(synthetic.toString(),mediatedFile[0].VersionData.toString(),
                'SPIKE_MEDIATED_FILE_CONTENT_MISMATCH');

            // No native sharing grants were produced as an effect of reading.
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c
                WHERE Id=:run.Id WITH USER_MODE],'SPIKE_NATIVE_RUN_ACCESS_CHANGED');
            System.assertEquals(0,[SELECT COUNT() FROM ContentVersion
                WHERE Id=:ownerFile.Id WITH USER_MODE],'SPIKE_NATIVE_FILE_ACCESS_CHANGED');
        }

        System.runAs(c) {
            System.assertEquals(false,FeatureManagement.checkPermission('DTO_Operate'),
                'SPIKE_CONTROL_USER_UNEXPECTED_PERMISSION');
            Boolean denied=false;
            try {
                DTO_ExecutionController.listExecutions(null);
            } catch (AuraHandledException e) {
                denied=e.getMessage().contains('Sem permissão');
            }
            System.assertEquals(true,denied,'SPIKE_LEGACY_ENDPOINT_NOT_DENIED');
        }
    }
}
