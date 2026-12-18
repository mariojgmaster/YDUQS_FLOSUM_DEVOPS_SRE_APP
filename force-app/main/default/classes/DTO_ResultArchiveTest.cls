@IsTest
private class DTO_ResultArchiveTest {
    private static DTO_TestExecution__c run(Integer count){
        DTO_TestExecution__c r=new DTO_TestExecution__c(State__c='Passed',RemoteJobId__c='707000000000001',MethodsCompleted__c=count);
        insert as system r;return r;
    }
    private static Map<String,Object> manifest(){
        return new Map<String,Object>{'schema'=>1,'state'=>'Collecting','pages'=>new List<Object>(),'count'=>0};
    }
    private static Map<String,Object> page(Integer count,String cursor,String next){
        List<Map<String,Object>> rows=new List<Map<String,Object>>();
        for(Integer i=0;i<count;i++) rows.add(new Map<String,Object>{
            'id'=>i==count-1&&next!=null?next:'row'+i,'className'=>'TestClass','methodName'=>'test'+i,'outcome'=>'Pass'});
        return new Map<String,Object>{'items'=>rows,'remoteMethods'=>3,'nextCursor'=>next,
            'startTime'=>'2026-01-01T00:00:00Z','endTime'=>'2026-01-01T00:00:02Z'};
    }
    @IsTest static void savesAndReadsPrivatePages(){
        DTO_TestExecution__c r=run(3);
        Map<String,Object> m=manifest();
        DTO_ResultArchive.appendPage(r,m,page(2,null,'cursor1'),null);
        System.assertEquals('Collecting',m.get('state'));
        DTO_ResultArchive.appendPage(r,m,page(1,'cursor1',null),'cursor1');
        System.assertEquals('Complete',m.get('state'));
        r.SnapshotManifest__c=JSON.serialize(m);
        update as system r;
        System.assert(DTO_ResultArchive.isComplete(r));
        System.assertEquals(3,DTO_ResultArchive.status(r).get('count'));
        Map<String,Object> first=DTO_ResultArchive.readPage(r,null);
        System.assertEquals('Archive',first.get('source'));
        System.assertEquals('cursor1',first.get('nextCursor'));
        System.assertEquals(2,((List<Object>)first.get('items')).size());
        System.assertEquals(1,((List<Object>)DTO_ResultArchive.readPage(r,'cursor1').get('items')).size());
        try{DTO_ResultArchive.readPage(r,'unknown');System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('indisponível'));}
        List<Object> refs=(List<Object>)m.get('pages');
        ((Map<String,Object>)refs[0]).put('sha256','bad');
        r.SnapshotManifest__c=JSON.serialize(m);
        try{DTO_ResultArchive.readPage(r,null);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('integridade'));}
    }
    @IsTest static void incompleteIsNotComplete(){
        DTO_TestExecution__c r=run(3);
        Map<String,Object> m=manifest();
        DTO_ResultArchive.appendPage(r,m,page(2,null,null),null);
        r.SnapshotManifest__c=JSON.serialize(m);
        System.assertEquals('Incomplete',DTO_ResultArchive.status(r).get('state'));
        System.assertEquals(false,DTO_ResultArchive.isComplete(r));
        try{DTO_ResultArchive.readPage(r,null);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('completo'));}
    }
    @IsTest static void rejectsWrongCountAndCursor(){
        DTO_TestExecution__c r=run(2);
        Map<String,Object> m=manifest();
        try{DTO_ResultArchive.appendPage(r,m,page(1,null,null),null);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('divergente'));}
        try{DTO_ResultArchive.appendPage(r,m,page(1,null,'next'),'wrong');System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('inválido'));}
    }
    @IsTest static void queuesAndPausesWithoutBranch(){
        DTO_TestExecution__c r=run(3);
        System.assertEquals('NotArchived',DTO_ResultArchive.status(r).get('state'));
        Test.startTest();
        Integer beforeJobs=Limits.getQueueableJobs();
        System.assertEquals('Collecting',DTO_ResultArchive.begin(r.Id).get('state'),'DTO_ARCHIVE_ENQUEUE_STATE');
        System.assertEquals(beforeJobs+1,Limits.getQueueableJobs(),'DTO_ARCHIVE_ENQUEUE_COUNT');
        DTO_TestExecution__c pending=[SELECT SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:r.Id WITH SYSTEM_MODE];
        Map<String,Object> stored=(Map<String,Object>)JSON.deserializeUntyped(pending.SnapshotManifest__c);
        String token=(String)stored.get('lease');
        System.assert(!String.isBlank(token),'DTO_ARCHIVE_LEASE_REQUIRED');
        System.assert(DTO_ResultArchive.ownsLease(stored,token),'DTO_ARCHIVE_LEASE_MATCH');
        System.assertEquals(false,DTO_ResultArchive.ownsLease(stored,'stale'),'DTO_ARCHIVE_LEASE_STALE');
        Test.stopTest();
        r=[SELECT Id,MethodsCompleted__c,SnapshotManifest__c FROM DTO_TestExecution__c WHERE Id=:r.Id WITH SYSTEM_MODE];
        System.assertEquals('Paused',DTO_ResultArchive.status(r).get('state'),'DTO_ARCHIVE_PAUSE_STATE');
        Map<String,Object> paused=(Map<String,Object>)JSON.deserializeUntyped(r.SnapshotManifest__c);
        System.assertEquals(false,DTO_ResultArchive.ownsLease(paused,token),'DTO_ARCHIVE_PAUSE_REVOKES_LEASE');
    }
    @IsTest static void recognizesActiveJobsWithoutDependingOnTestScheduler(){
        for(String status:new List<String>{'Holding','Queued','Preparing','Processing'})
            System.assert(DTO_ResultArchive.isRunningJob(status));
        for(String status:new List<String>{'Completed','Failed','Aborted',null})
            System.assertEquals(false,DTO_ResultArchive.isRunningJob(status));
    }
    @IsTest static void readsCompactVerifiedMethodIndex(){
        DTO_TestExecution__c r=run(3);
        Map<String,Object> m=manifest();
        Map<String,Object> a=page(2,null,'cursor1');
        List<Map<String,Object>> rows=(List<Map<String,Object>>)a.get('items');
        rows[0].put('message','PRIVATE_FAILURE');rows[0].put('stackTrace','PRIVATE_STACK');
        DTO_ResultArchive.appendPage(r,m,a,null);
        DTO_ResultArchive.appendPage(r,m,page(1,'cursor1',null),'cursor1');
        r.SnapshotManifest__c=JSON.serialize(m);
        Map<String,Object> index=DTO_ResultArchive.methodIndex(r,0);
        System.assertEquals(3,((List<Map<String,Object>>)index.get('items')).size());
        System.assertEquals(null,index.get('nextOffset'));
        System.assertEquals(2,index.get('totalPages'));
        System.assert(!JSON.serialize(index).contains('PRIVATE_'));
        index=DTO_ResultArchive.methodIndex(r,1);
        System.assertEquals(1,((List<Map<String,Object>>)index.get('items')).size());
        try{DTO_ResultArchive.methodIndex(r,2);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('inválida'));}
        ((Map<String,Object>)((List<Object>)m.get('pages'))[1]).put('sha256','wrong');
        r.SnapshotManifest__c=JSON.serialize(m);
        try{DTO_ResultArchive.methodIndex(r,1);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('integridade'));}
        m.put('count',2);r.SnapshotManifest__c=JSON.serialize(m);
        try{DTO_ResultArchive.methodIndex(r,0);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('incompleto'));}
    }
    @IsTest static void resumesPausedArchiveAtExistingCursor(){
        DTO_TestExecution__c r=run(3);
        Map<String,Object> m=manifest();
        DTO_ResultArchive.appendPage(r,m,page(2,null,'cursor1'),null);
        m.put('state','Paused');m.put('recoveryAttempts',1);
        r.SnapshotManifest__c=JSON.serialize(m);update as system r;
        Test.startTest();
        System.assert(DTO_ResultArchive.recover(r.Id,false));
        DTO_TestExecution__c resumed=[SELECT Id,SnapshotManifest__c,MethodsCompleted__c FROM DTO_TestExecution__c WHERE Id=:r.Id WITH SYSTEM_MODE];
        Map<String,Object> data=(Map<String,Object>)JSON.deserializeUntyped(resumed.SnapshotManifest__c);
        System.assertEquals('cursor1',data.get('cursor'));
        System.assertEquals(2,DTO_ResultArchive.status(resumed).get('count'));
        System.assertEquals(1,DTO_ResultArchive.status(resumed).get('pages'));
        System.assertEquals(false,DTO_ResultArchive.recover(r.Id,false),'Do not duplicate a queueable with an active lease');
        Test.stopTest();
    }
    @IsTest static void acceptsMoreThanThreeThousandMethodsAcrossBoundedPages(){
        Integer total=3258;DTO_TestExecution__c r=run(total);
        Map<String,Object> m=manifest();String cursor;
        // Exercise the real page-persistence path with 66 synthetic pages; no remote org or test data.
        for(Integer offset=0;offset<total;offset+=50){
            Integer size=Math.min(50,total-offset);
            String next=offset+size<total?'cursor'+String.valueOf(offset+size):null;
            Map<String,Object> batch=page(size,cursor,next);batch.put('remoteMethods',total);
            List<Map<String,Object>> items=(List<Map<String,Object>>)batch.get('items');
            for(Integer i=0;i<size;i++)items[i].put('id',i==size-1&&next!=null?next:'method'+String.valueOf(offset+i));
            DTO_ResultArchive.appendPage(r,m,batch,cursor);cursor=next;
        }
        r.SnapshotManifest__c=JSON.serialize(m);
        System.assertEquals(66,DTO_ResultArchive.status(r).get('pages'));
        System.assertEquals(total,DTO_ResultArchive.status(r).get('count'));
        System.assert(DTO_ResultArchive.isComplete(r));
    }
}
