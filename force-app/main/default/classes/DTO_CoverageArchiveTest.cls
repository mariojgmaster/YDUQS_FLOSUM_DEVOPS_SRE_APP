@IsTest
private class DTO_CoverageArchiveTest {
    private static DTO_TestExecution__c run(){
        DTO_TestExecution__c r=new DTO_TestExecution__c(State__c='Passed',RemoteJobId__c='707000000000001',
            MethodsCompleted__c=2,CompletedAt__c=System.now().addDays(-100));insert as system r;return r;
    }
    private static Map<String,Object> manifest(){
        return new Map<String,Object>{'schema'=>1,'state'=>'Collecting','count'=>0,'pages'=>new List<Object>()};
    }
    private static Map<String,Object> page(String id,String next){
        List<Map<String,Object>> rows=new List<Map<String,Object>>();
        if(id!=null)rows.add(new Map<String,Object>{'id'=>id,'name'=>'Example','covered'=>8,'uncovered'=>2,'percent'=>80});
        return new Map<String,Object>{'items'=>rows,'nextCursor'=>next,'source'=>'ApexCodeCoverageAggregate','capturedAt'=>System.now()};
    }
    @IsTest static void persistsPagesAndInventory(){
        DTO_TestExecution__c r=run();Map<String,Object> m=manifest();
        DTO_CoverageArchive.append(r,m,page('one','one'),null);
        System.assertEquals('Collecting',m.get('state'));
        DTO_CoverageArchive.append(r,m,page('two',null),'one');
        System.assertEquals('Complete',m.get('state'));
        r.CoverageManifest__c=JSON.serialize(m);
        Map<String,Object> info=DTO_CoverageArchive.management(r);
        System.assertEquals(2,info.get('count'));
        System.assertEquals(2,info.get('fileCount'));System.assertEquals(true,info.get('sizeComplete'));
        System.assertEquals(2,info.get('visibleFiles'));
        System.assertNotEquals(null,info.get('firstCapturedAt'));
        System.assertEquals('CoverageArchive',DTO_CoverageArchive.readPage(r,null).get('source'));
        System.assertEquals(null,DTO_CoverageArchive.readPage(r,'one').get('nextCursor'));
        try{DTO_CoverageArchive.readPage(r,'bad');System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('indisponível'));}
        ((Map<String,Object>)((List<Object>)m.get('pages'))[0]).put('sha256','bad');
        r.CoverageManifest__c=JSON.serialize(m);
        try{DTO_CoverageArchive.readPage(r,null);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('Integridade'));}
    }
    @IsTest static void rejectsBadPageAndAllowsEmptySnapshot(){
        DTO_TestExecution__c r=run();Map<String,Object> m=manifest();
        try{DTO_CoverageArchive.append(r,m,page('one','bad'),null);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('Cursor'));}
        DTO_CoverageArchive.append(r,m,page(null,null),null);
        r.CoverageManifest__c=JSON.serialize(m);
        System.assertEquals('Complete',DTO_CoverageArchive.management(r).get('state'));
        System.assertEquals(0,DTO_CoverageArchive.management(r).get('count'));
    }
    @IsTest static void retentionIsReviewOnly(){
        DTO_TestExecution__c r=run();
        System.assertEquals(0,DTO_CoverageArchive.retention(r).get('days'));
        Map<String,Object> policy=DTO_CoverageArchive.setRetention(r.Id,90);
        System.assertEquals(true,policy.get('due'));System.assertEquals(90,policy.get('days'));
        policy=DTO_CoverageArchive.setRetention(r.Id,365);System.assertEquals(false,policy.get('due'));
        policy=DTO_CoverageArchive.setRetention(r.Id,0);System.assertEquals(null,policy.get('reviewAt'));
        try{DTO_CoverageArchive.setRetention(r.Id,1);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('inválido'));}
        System.assertEquals(1,[SELECT COUNT() FROM DTO_TestExecution__c WHERE Id=:r.Id WITH SYSTEM_MODE]);
    }
    @IsTest static void kickoffPausesWithoutBranchAndPreservesResult(){
        DTO_TestExecution__c r=run();
        Test.startTest();
        System.assert(DTO_CoverageArchive.tryStart(r.Id));
        Test.stopTest();
        r=[SELECT Id,State__c,CoverageManifest__c,SnapshotManifest__c,RetentionDays__c,CreatedDate,CompletedAt__c FROM DTO_TestExecution__c WHERE Id=:r.Id WITH SYSTEM_MODE];
        System.assertEquals('Passed',r.State__c);
        System.assertEquals('Paused',DTO_CoverageArchive.management(r).get('state'));
    }
    @IsTest static void rejectsUnknownStateAndBadManifest(){
        DTO_TestExecution__c r=run();r.State__c='Requested';update as system r;
        System.assertEquals(false,DTO_CoverageArchive.tryStart(r.Id));
        r.State__c='Passed';r.CoverageManifest__c='invalid';update as system r;
        System.assertEquals(false,DTO_CoverageArchive.tryStart(r.Id));
    }
    private static DTO_TestExecution__c reload(Id runId){
        return [SELECT Id, State__c, CoverageManifest__c, SnapshotManifest__c, RetentionDays__c,
            CreatedDate, CompletedAt__c FROM DTO_TestExecution__c WHERE Id=:runId WITH SYSTEM_MODE];
    }
    @IsTest static void persistsWorkerPageRejectsStaleLeaseAndPreservesFiles(){
        DTO_TestExecution__c r=run();
        Map<String,Object> m=manifest();m.put('lease','current');
        r.CoverageManifest__c=JSON.serialize(m);update as system r;
        System.assertEquals(false,DTO_CoverageArchive.persistPage(r.Id,'stale',null,page('one','one')));
        System.assertEquals(false,DTO_CoverageArchive.persistPage(r.Id,'current','bad',page('one','one')));
        System.assertEquals(true,DTO_CoverageArchive.persistPage(r.Id,'current',null,page('one','one')));
        r=reload(r.Id);
        System.assertEquals('Paused',DTO_CoverageArchive.management(r).get('state'));
        System.assertEquals(false,DTO_CoverageArchive.persistPage(r.Id,'current',null,page('one','one')));
        m=(Map<String,Object>)JSON.deserializeUntyped(r.CoverageManifest__c);
        m.put('lease','resumed');m.put('state','Collecting');
        r.CoverageManifest__c=JSON.serialize(m);update as system r;
        System.assertEquals(true,DTO_CoverageArchive.persistPage(r.Id,'resumed','one',page('two',null)));
        r=reload(r.Id);
        Map<String,Object> info=DTO_CoverageArchive.management(r);
        System.assertEquals('Complete',info.get('state'));
        System.assertEquals(2,info.get('fileCount'));
        System.assertEquals(true,info.get('sizeComplete'));
        System.assert(Long.valueOf(String.valueOf(info.get('visibleBytes')))>0);
        String original=r.CoverageManifest__c;
        Integer jobs=Limits.getQueueableJobs();
        System.assertEquals('Complete',DTO_CoverageArchive.begin(r.Id).get('state'));
        System.assertEquals(jobs,Limits.getQueueableJobs());
        for(Integer days:new List<Integer>{90,180,365,730,0}){
            System.assertEquals(days,DTO_CoverageArchive.setRetention(r.Id,days).get('days'));
            DTO_TestExecution__c saved=reload(r.Id);
            System.assertEquals(original,saved.CoverageManifest__c);
            System.assertEquals(2,DTO_CoverageArchive.management(saved).get('visibleFiles'));
            System.assertEquals('CoverageArchive',DTO_CoverageArchive.readPage(saved,null).get('source'));
        }
    }
    @IsTest static void invalidWorkerPageLeavesManifestIntact(){
        DTO_TestExecution__c r=run();
        Map<String,Object> m=manifest();m.put('lease','current');
        r.CoverageManifest__c=JSON.serialize(m);update as system r;
        String original=r.CoverageManifest__c;
        try{DTO_CoverageArchive.persistPage(r.Id,'current',null,page('one','bad'));System.assert(false);}
        catch(Exception e){System.assert(e.getMessage().contains('Cursor'));}
        System.assertEquals(original,reload(r.Id).CoverageManifest__c);
        System.assertEquals(0,DTO_CoverageArchive.management(reload(r.Id)).get('fileCount'));
    }
    @IsTest static void indexesVerifiedCoveragePages(){
        DTO_TestExecution__c r=run();Map<String,Object> m=manifest();
        DTO_CoverageArchive.append(r,m,page('one','one'),null);
        DTO_CoverageArchive.append(r,m,page('two',null),'one');
        r.CoverageManifest__c=JSON.serialize(m);
        Map<String,Object> info=DTO_CoverageArchive.comparisonInfo(r);
        System.assertEquals('Complete',info.get('state'));
        Map<String,Object> index=DTO_CoverageArchive.componentIndex(r,0);
        System.assertEquals(2,((List<Object>)index.get('items')).size());
        System.assertEquals(2,index.get('expected'));System.assertEquals(null,index.get('nextOffset'));
        System.assertEquals(1,((List<Object>)DTO_CoverageArchive.componentIndex(r,1).get('items')).size());
        try{DTO_CoverageArchive.componentIndex(r,2);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('inválida'));}
        ((Map<String,Object>)((List<Object>)m.get('pages'))[1]).put('sha256','bad');
        r.CoverageManifest__c=JSON.serialize(m);
        try{DTO_CoverageArchive.componentIndex(r,1);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('Integridade'));}
    }
    @IsTest static void resumesCoverageWithoutDuplicatingPersistedPage(){
        DTO_TestExecution__c r=run();Map<String,Object> m=manifest();
        DTO_CoverageArchive.append(r,m,page('one','one'),null);
        m.put('state','Paused');m.put('recoveryAttempts',1);
        r.CoverageManifest__c=JSON.serialize(m);update as system r;
        Test.startTest();
        System.assert(DTO_CoverageArchive.recover(r.Id,false));
        DTO_TestExecution__c saved=reload(r.Id);
        Map<String,Object> data=(Map<String,Object>)JSON.deserializeUntyped(saved.CoverageManifest__c);
        System.assertEquals('one',data.get('cursor'));
        System.assertEquals(1,DTO_CoverageArchive.comparisonInfo(saved).get('count'));
        System.assertEquals(false,DTO_CoverageArchive.recover(r.Id,false));
        Test.stopTest();
    }
}
