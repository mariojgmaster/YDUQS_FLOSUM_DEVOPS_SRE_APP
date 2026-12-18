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
    @IsTest(SeeAllData=true) static void stage03SharedHistoryAndPrivateArchive() {
        Id profileId=ordinaryProfile();
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        User a=fixture('r',profileId,unique),b=fixture('s',profileId,unique);
        insert as system new List<User>{a,b};
        Id operator=permission('DTO_Test_Operator');
        PermissionSet access=new PermissionSet(Name='DTOHistory'+unique,Label='DTO synthetic history Branch');
        insert as system access;
        insert as system new ObjectPermissions(ParentId=access.Id,SObjectType='Flosum__Branch__c',PermissionsRead=true);
        List<PermissionSetAssignment> grants=new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId=a.Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=b.Id,PermissionSetId=operator),
            new PermissionSetAssignment(AssigneeId=a.Id,PermissionSetId=access.Id),
            new PermissionSetAssignment(AssigneeId=b.Id,PermissionSetId=access.Id)
        };
        insert as system grants;
        List<Flosum__Branch__c> branches=[SELECT Id FROM Flosum__Branch__c WITH SYSTEM_MODE ORDER BY Id LIMIT 2];
        System.assertEquals(2,branches.size(),'SHARED_TWO_BRANCHES');
        Id branch=branches[0].Id,other=branches[1].Id;
        User adminActor=new User(Id=UserInfo.getUserId());
        grantIfNeeded(a,branch,adminActor);grantIfNeeded(b,branch,adminActor);
        Id runId,legacyId,activeId,otherId;
        System.runAs(a){
            DTO_TestExecution__c run=new DTO_TestExecution__c(Branch__c=branch,State__c='Passed',MethodsEnqueued__c=1,MethodsCompleted__c=1,MethodsFailed__c=0);
            DTO_TestExecution__c legacy=new DTO_TestExecution__c(Branch__c=branch,State__c='Passed',MethodsEnqueued__c=1,MethodsCompleted__c=1,MethodsFailed__c=0);
            DTO_TestExecution__c active=new DTO_TestExecution__c(Branch__c=branch,State__c='Requested');
            DTO_TestExecution__c unrelated=new DTO_TestExecution__c(Branch__c=other,State__c='Passed');
            insert as system new List<DTO_TestExecution__c>{run,legacy,active,unrelated};
            runId=run.Id;legacyId=legacy.Id;activeId=active.Id;otherId=unrelated.Id;
            List<Map<String,Object>> items=new List<Map<String,Object>>{new Map<String,Object>{'id'=>'fixture1','className'=>'SyntheticTest','methodName'=>'testShared','outcome'=>'Pass','message'=>'synthetic message'}};
            Map<String,Object> page=new Map<String,Object>{'items'=>items,'remoteMethods'=>1,'nextCursor'=>null};
            Map<String,Object> methods=new Map<String,Object>{'schema'=>1,'state'=>'Collecting','pages'=>new List<Object>(),'count'=>0};
            DTO_ResultArchive.appendPage(run,methods,page,null);
            run.SnapshotManifest__c=JSON.serialize(methods);
            Map<String,Object> coverage=new Map<String,Object>{'schema'=>1,'state'=>'Collecting','pages'=>new List<Object>(),'count'=>0};
            DTO_CoverageArchive.append(run,coverage,new Map<String,Object>{'items'=>new List<Map<String,Object>>{new Map<String,Object>{'id'=>'coverage1','name'=>'Synthetic','covered'=>1,'uncovered'=>0}},'nextCursor'=>null,'source'=>'ApexCodeCoverageAggregate','capturedAt'=>System.now()},null);
            run.CoverageManifest__c=JSON.serialize(coverage);
            update as system run;
            // Legacy fixture deliberately created with an old private manifest.
            Blob data=Blob.valueOf(JSON.serialize(page));
            ContentVersion cv=new ContentVersion(Title='DTO synthetic legacy',PathOnClient='fixture.json',VersionData=data);
            insert as user cv;
            legacy.SnapshotManifest__c=JSON.serialize(new Map<String,Object>{'schema'=>1,'state'=>'Complete','count'=>1,
                'pages'=>new List<Object>{new Map<String,Object>{'version'=>String.valueOf(cv.Id),'sha256'=>EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',data)),'cursor'=>null,'next'=>null,'count'=>1}}});
            update as system legacy;
            System.assertEquals(1,DTO_SharedArchive.pending(legacy.SnapshotManifest__c));
        }
        System.runAs(b){
            System.assertEquals(0,[SELECT COUNT() FROM DTO_TestExecution__c WHERE Id=:runId WITH USER_MODE]);
            Map<String,Object> summary=DTO_ExecutionController.appDetailSummary(branch,runId);
            System.assertEquals(runId,summary.get('id'));System.assertEquals(false,summary.get('isOwner'));
            System.assertEquals(1,((List<Map<String,Object>>)DTO_ExecutionController.appMethodIndex(branch,runId,0).get('items')).size());
            System.assertEquals('synthetic message',DTO_ExecutionController.appMethodDetail(branch,runId,null,'fixture1').get('message'));
            System.assertEquals(1,((List<Object>)DTO_ExecutionController.appCoverageIndex(branch,runId,0).get('items')).size());
            System.assertEquals(1,((List<Object>)DTO_ExecutionController.historicalCoveragePage(branch,runId,null).get('items')).size());
            Set<Id> listed=new Map<Id,DTO_TestExecution__c>(DTO_ExecutionController.listExecutions(branch)).keySet();
            System.assert(listed.contains(runId));System.assert(!listed.contains(activeId));System.assert(!listed.contains(otherId));
            Map<String,Object> history=DTO_SharedHistory.historyPage(branch,false,30,null,null);
            Boolean found=false;
            for(Map<String,Object> row:(List<Map<String,Object>>)history.get('items'))if(row.get('id')==runId)found=true;
            System.assert(found,'SHARED_HISTORY_ENDPOINT');
            System.assertNotEquals(null,DTO_ExecutionController.appHistoryPage(7,null,null).get('items'));
            Boolean denied=false;
            try{DTO_ExecutionController.appMethodIndex(branch,legacyId,0);}catch(Exception e){denied=true;}
            System.assert(denied,'LEGACY_FILE_PRIVATE');
            denied=false;
            try{DTO_ExecutionController.migrateHistoricalArchive(branch,legacyId);}catch(Exception e){denied=true;}
            System.assert(denied,'LEGACY_MIGRATION_OWNER_ONLY');
            denied=false;
            try{DTO_ExecutionController.appDetailSummary(branch,otherId);}catch(Exception e){denied=true;}
            System.assert(denied,'CROSS_BRANCH_ID_DENIED');
            denied=false;
            try{DTO_ExecutionController.archiveExecution(branch,runId);}catch(Exception e){denied=true;}
            System.assert(denied,'ARCHIVE_OWNER_ONLY');
            denied=false;
            try{DTO_ExecutionController.branchLiveProgress(branch,runId);}catch(Exception e){denied=true;}
            System.assert(denied,'REMOTE_OWNER_ONLY');
        }
        System.runAs(a){System.assertEquals(true,DTO_ExecutionController.migrateHistoricalArchive(branch,legacyId).get('complete'));}
        System.runAs(b){System.assertEquals(1,((List<Map<String,Object>>)DTO_ExecutionController.appMethodIndex(branch,legacyId,0).get('items')).size());}
        PermissionSetAssignment revoked=grants[1];
        System.runAs(adminActor){delete as system revoked;}
        System.runAs(b){
            System.assertEquals(false,DTO_AccessPolicy.canOperate());
            Boolean denied=false;
            try{DTO_ExecutionController.appDetailSummary(branch,runId);}catch(Exception e){denied=true;}
            System.assert(denied,'REVOKED_DETAIL');
            denied=false;
            try{DTO_ExecutionController.appHistoryPage(30,null,null);}catch(Exception e){denied=true;}
            System.assert(denied,'REVOKED_HISTORY');
            denied=false;
            try{DTO_ExecutionController.appMethodIndex(branch,runId,0);}catch(Exception e){denied=true;}
            System.assert(denied,'REVOKED_ARCHIVE');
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
    @IsTest(SeeAllData=true) static void recoveryUsesNativeBranchAndNeverRepeatsPost(){
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        User actor=fixture('r',ordinaryProfile(),unique);insert as system actor;
        PermissionSet nativeRead=new PermissionSet(Name='DTORecovery'+unique,Label='DTO recovery test Branch read');
        insert as system nativeRead;
        insert as system new ObjectPermissions(ParentId=nativeRead.Id,SObjectType='Flosum__Branch__c',PermissionsRead=true);
        insert as system new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId=actor.Id,PermissionSetId=permission('DTO_Test_Operator')),
            new PermissionSetAssignment(AssigneeId=actor.Id,PermissionSetId=nativeRead.Id)
        };
        List<Flosum__Branch__c> branches=[SELECT Id FROM Flosum__Branch__c WITH SYSTEM_MODE LIMIT 1];
        System.assert(!branches.isEmpty(),'DTO_RECOVERY_BRANCH_REQUIRED');
        Id branchId=branches[0].Id;
        grantIfNeeded(actor,branchId,new User(Id=UserInfo.getUserId()));
        System.runAs(actor){
            DTO_TestExecution__c run=new DTO_TestExecution__c(Branch__c=branchId,State__c='Running',
                RemoteJobId__c='707000000000001',MonitorJobId__c='707000000000009',
                ActiveKey__c='00D000000000099',PollCount__c=3);
            insert as system run;
            Test.startTest();
            Integer queueBefore=Limits.getQueueableJobs();
            System.assert(DTO_Recovery.sweep());
            System.assertEquals(queueBefore+1,Limits.getQueueableJobs());
            DTO_TestExecution__c current=[SELECT Id,State__c,RemoteJobId__c,MonitorJobId__c,MonitorData__c,ActiveKey__c
                FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
            System.assertNotEquals('707000000000009',current.MonitorJobId__c);
            System.assertEquals('707000000000001',current.RemoteJobId__c);
            System.assertEquals(false,DTO_Recovery.recover(run.Id,true));
            DTO_ExecutionController.requestAbort(branchId,run.Id,true);
            DTO_ExecutionController.requestAbort(branchId,run.Id,true);
            current=[SELECT Id,State__c,RemoteJobId__c,MonitorJobId__c,MonitorData__c,ActiveKey__c
                FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
            System.assertEquals(true,DTO_Recovery.control(current).get('abortRequested'));
            System.assertEquals('Running',current.State__c);
            System.assertNotEquals(null,current.ActiveKey__c);
            DTO_TestExecution__c terminal=new DTO_TestExecution__c(Branch__c=branchId,State__c='Passed',
                RemoteJobId__c='707000000000002',MethodsCompleted__c=0,CollectCoverage__c=false);
            insert as system terminal;
            System.assertEquals(false,DTO_Recovery.recover(terminal.Id,true));
            // Recovery by a stale finalizer must ignore the newer lease.
            DTO_Recovery.finishWorker(run.Id,Id.valueOf('707000000000009'),'UNHANDLED_EXCEPTION');
            DTO_Recovery.scheduleInTest=true;
            try{
                // The org may have exhausted the global scheduler pool or prohibit scheduling.
                // Test the result instead of assuming an external capacity/permission grant.
                Boolean scheduled=DTO_Recovery.ensureWatchdog();
                if(scheduled){
                    System.assert(DTO_Recovery.ensureWatchdog(),'DTO_WATCHDOG_SINGLE_OWNER');
                    System.assertEquals(null,DTO_Recovery.watchdogFailureCode());
                }else{
                    System.assert(new Set<String>{'SCHEDULER_REJECTED','SCHEDULER_QUERY_UNAVAILABLE',
                        'SCHEDULER_UNAVAILABLE'}.contains(DTO_Recovery.watchdogFailureCode()),
                        'DTO_WATCHDOG_FALLBACK_REASON');
                    // The running remote ID and Abort request must remain intact without a watchdog.
                    DTO_TestExecution__c unchanged=[SELECT State__c,RemoteJobId__c,MonitorData__c,ActiveKey__c
                        FROM DTO_TestExecution__c WHERE Id=:run.Id WITH SYSTEM_MODE];
                    System.assertEquals('Running',unchanged.State__c);
                    System.assertEquals('707000000000001',unchanged.RemoteJobId__c);
                    System.assertEquals(true,DTO_Recovery.control(unchanged).get('abortRequested'));
                    System.assertNotEquals(null,unchanged.ActiveKey__c);
                }
            }finally{DTO_Recovery.scheduleInTest=false;}
            Test.stopTest();
        }
    }
}
