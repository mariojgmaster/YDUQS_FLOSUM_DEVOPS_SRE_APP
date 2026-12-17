@IsTest
private with sharing class DTO_SnapshotPageStoreTest {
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
        System.assertEquals(1,profiles.size(),'SNAPSHOT_SETUP_NO_ORDINARY_PROFILE');
        return profiles[0].Id;
    }

    private static User fixture(String tag,Id profileId,String unique) {
        return new User(
            Alias='dto'+tag,LastName='DTO snapshot test '+tag,
            Email='dto.snapshot.'+tag+'@example.invalid',
            Username='dto.snapshot.'+tag+'.'+unique+'@example.invalid',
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
            System.assertEquals(1,sets.size(),'SNAPSHOT_SETUP_OPERATOR_PS_MISSING');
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


    private static Blob payload(Integer pieces) {
        List<String> parts=new List<String>();
        for(Integer i=0;i<pieces;i++) parts.add('DTO-ação-0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789');
        return Blob.valueOf(String.join(parts,''));
    }
    private static Id absentBranch() {
        return Id.valueOf(Flosum__Branch__c.SObjectType.getDescribe().getKeyPrefix()+'000000000001');
    }
    private static String put(Id runId,String slot,Blob data) {
        return DTO_SnapshotPageStore.storeInternal(runId,slot,data);
    }
    private static void denied(Id runId, String slot, String hash) {
        Boolean rejected=false;
        try { DTO_SnapshotPageStore.readInternal(runId,slot,hash); }
        catch(DTO_SnapshotPageStore.SnapshotException ex) {
            rejected=true;
            System.assertEquals('DTO_PAGE_UNAVAILABLE',ex.getMessage());
        }
        System.assert(rejected,'Expected fail closed');
    }
    @IsTest static void roundTripPrivateCrossUserMultipleChunks() {
        List<User> users=actors(2,true);
        Id runId=createRun(users[0]);
        Blob data=payload(700);
        String hash;
        System.runAs(users[0]) {
            System.assertEquals(false,DTO_SnapshotPage__c.SObjectType.getDescribe().isAccessible(),
                'Snapshot owner also has no direct object read grant');
            hash=put(runId,'Methods:0',data);
            System.assertEquals(hash,put(runId,'Methods:0',data));
            System.assert([SELECT COUNT() FROM DTO_SnapshotPage__c WHERE Execution__c=:runId WITH SYSTEM_MODE]>1);
        }
        System.runAs(users[1]) {
            // api 67: a query of an internal object without object/field
            // access can terminate before QueryException handling. Check the
            // actual native CRUD and FLS gates without attempting that query.
            System.assertEquals(false,DTO_SnapshotPage__c.SObjectType.getDescribe().isAccessible(),
                'No direct snapshot object read permission');
            System.assertEquals(false,DTO_SnapshotPage__c.Payload__c.getDescribe().isAccessible(),
                'No direct payload field read permission');
            System.assertEquals(data.toString(),DTO_SnapshotPageStore.readInternal(runId,'Methods:0',hash).toString());
            denied(runId,'Coverage:0',hash);
        }
    }
    @IsTest static void rejectsMissingCorruptAndWrongDigest() {
        User a=actors(1,true)[0];
        Id runId=createRun(a);
        System.runAs(a) {
            String hash=put(runId,'Coverage:1',payload(700));
            denied(runId,'Coverage:1','0000000000000000000000000000000000000000000000000000000000000000');
            denied(runId,'Coverage:1',null);
            List<DTO_SnapshotPage__c> rows=[SELECT Id,Payload__c FROM DTO_SnapshotPage__c
                WHERE Execution__c=:runId WITH SYSTEM_MODE ORDER BY ChunkOrder__c ASC];
            System.assert(rows.size()>1);
            DTO_SnapshotPage__c first=rows[0], second=rows[1];
            String original=first.Payload__c;
            first.Payload__c=(original.startsWith('A')?'B':'A')+original.substring(1);
            update as system first;
            denied(runId,'Coverage:1',hash);
            first.Payload__c=original;
            update as system first;
            delete as system second;
            denied(runId,'Coverage:1',hash);
        }
    }
    @IsTest static void immutableAndExecutionScoped() {
        User a=actors(1,true)[0];
        Id runId=createRun(a), otherId=createRun(a);
        System.runAs(a) {
            String hash=put(runId,'Methods:2',Blob.valueOf('immutable'));
            Boolean rejected=false;
            try { put(runId,'Methods:2',Blob.valueOf('different')); }
            catch(DTO_SnapshotPageStore.SnapshotException ex) { rejected=true; }
            System.assert(rejected);
            System.assertEquals('immutable',DTO_SnapshotPageStore.readInternal(runId,'Methods:2',hash).toString());
            denied(otherId,'Methods:2',hash);
        }
    }
    @IsTest static void boundedPageAndSlots() {
        User a=actors(1,true)[0];
        Id runId=createRun(a);
        System.runAs(a) {
            for(Blob data:new List<Blob>{null,Blob.valueOf(''),payload(3000)}) {
                Boolean rejected=false;
                try { put(runId,'Methods:3',data); }
                catch(DTO_SnapshotPageStore.SnapshotException ex) {
                    rejected=true;
                    System.assertEquals('DTO_PAGE_SIZE',ex.getMessage());
                }
                System.assert(rejected);
            }
            System.assertEquals('Coverage:199',DTO_SnapshotPageStore.slot('Coverage',199));
            for(Integer page:new List<Integer>{null,-1,200}) {
                Boolean rejected=false;
                try { DTO_SnapshotPageStore.slot('Coverage',page); }
                catch(DTO_SnapshotPageStore.SnapshotException ex) { rejected=true; }
                System.assert(rejected);
            }
        }
    }
    @IsTest static void publicServiceDeniesMissingBranch() {
        User a=actors(1,true)[0];
        Id runId=createRun(a);
        System.runAs(a) {
            String hash=put(runId,'Methods:0',Blob.valueOf('private'));
            for(Id branchId:new List<Id>{null,absentBranch(),runId}) {
                Boolean readDenied=false, writeDenied=false;
                try { DTO_SnapshotPageStore.readPage(branchId,runId,'Methods',0,hash); }
                catch(DTO_SnapshotPageStore.SnapshotException ex) {
                    readDenied=true; System.assertEquals('DTO_ACCESS_DENIED',ex.getMessage());
                }
                try { DTO_SnapshotPageStore.writePage(branchId,runId,'Methods',0,Blob.valueOf('private')); }
                catch(DTO_SnapshotPageStore.SnapshotException ex) {
                    writeDenied=true; System.assertEquals('DTO_ACCESS_DENIED',ex.getMessage());
                }
                System.assert(readDenied && writeDenied);
            }
        }
    }
    @IsTest static void publicServiceDeniesWithoutDto() {
        User owner=actors(1,true)[0], other=actors(1,false)[0];
        Id runId=createRun(owner);
        String hash;
        System.runAs(owner) { hash=put(runId,'Methods:0',Blob.valueOf('private')); }
        System.runAs(other) {
            System.assertEquals(false,FeatureManagement.checkPermission('DTO_Operate'));
            Boolean rejected=false;
            try { DTO_SnapshotPageStore.readPage(absentBranch(),runId,'Methods',0,hash); }
            catch(DTO_SnapshotPageStore.SnapshotException ex) {
                rejected=true; System.assertEquals('DTO_ACCESS_DENIED',ex.getMessage());
            }
            System.assert(rejected);
        }
    }
}
