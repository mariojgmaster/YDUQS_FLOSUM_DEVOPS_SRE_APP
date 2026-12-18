@IsTest
private class DTO_ResultReconcilerTest {
    private static Map<String,Object> stats(Integer total,Integer failed,Integer other,Integer dup){
        return new Map<String,Object>{'count'=>total,'passed'=>total-failed-other,'failed'=>failed,'other'=>other,'duplicates'=>dup,
            'hash0'=>123L,'hash1'=>234L,'hash2'=>345L,'hash3'=>456L};
    }
    @IsTest static void reproducesFourIncidentShapesWithoutCustomerRecords(){
        List<Integer> expected=new List<Integer>{3158,3158,3466,3466};
        List<Integer> observed=new List<Integer>{3158,3158,3440,3466};
        List<Integer> failures=new List<Integer>{1,0,1,0};
        List<Integer> setupFailures=new List<Integer>{0,0,1,0};
        List<String> states=new List<String>{'Failed','Passed','Failed','Passed'};
        for(Integer i=0;i<expected.size();i++){
            Map<String,Object> e=stats(observed[i],failures[i],0,0);
            Map<String,Object> decision=DTO_ResultReconciler.classify(e,e,stats(325,setupFailures[i],0,0),expected[i],'Completed',failures[i]);
            System.assertEquals(states[i],decision.get('state'));
            System.assertEquals(i!=2,decision.get('complete'));
            System.assertEquals(observed[i],decision.get('count'));
        }
    }
    @IsTest static void sixThousandVerifiedResultsAndTrueMissingOrDuplicates(){
        Map<String,Object> e=stats(6000,0,0,0);
        Map<String,Object> setup=stats(800,0,0,0);
        System.assertEquals('Passed',DTO_ResultReconciler.classify(e,e,setup,6000,'Completed',0).get('state'));
        Map<String,Object> missing=stats(5999,0,0,0);
        System.assertEquals('CompletedUnverified',DTO_ResultReconciler.classify(missing,missing,setup,6000,'Completed',0).get('state'));
        Map<String,Object> duplicate=stats(6000,0,0,1);
        System.assertEquals('DUPLICATE_METHODS',DTO_ResultReconciler.classify(e,duplicate,setup,6000,'Completed',0).get('reason'));
        Map<String,Object> unexpected=stats(6000,0,1,0);
        System.assertEquals('CompletedUnverified',DTO_ResultReconciler.classify(unexpected,unexpected,setup,6000,'Completed',0).get('state'));
        System.assertEquals('Failed',DTO_ResultReconciler.classify(e,e,stats(800,1,0,0),6000,'Completed',0).get('state'));
        System.assertEquals('Failed',DTO_ResultReconciler.classify(e,e,setup,6000,'Completed',1).get('state'));
        System.assertEquals('Aborted',DTO_ResultReconciler.classify(e,e,setup,6000,'Aborted',0).get('state'));
        System.assertEquals('ARCHIVE_REMOTE_MISMATCH',DTO_ResultReconciler.classify(e,missing,setup,6000,'Completed',0).get('reason'));
    }
    @IsTest static void orderIndependentFingerprintAndCrossPageDuplicate(){
        Map<String,Object> archived=DTO_ResultReconciler.emptyEvidence(), remote=DTO_ResultReconciler.emptyEvidence();
        DTO_ResultReconciler.add(archived,'row2','Fail');DTO_ResultReconciler.add(archived,'row1','Pass');
        DTO_ResultReconciler.addRemote(remote,new Map<String,Object>{'Id'=>'row1','ApexClassId'=>'class1','MethodName'=>'a','Outcome'=>'Pass'},false);
        // Round trip persisted state between transactions, including last identity.
        remote=(Map<String,Object>)JSON.deserializeUntyped(JSON.serialize(remote));
        DTO_ResultReconciler.addRemote(remote,new Map<String,Object>{'Id'=>'row2','ApexClassId'=>'class1','MethodName'=>'A','Outcome'=>'Fail'},false);
        System.assert(DTO_ResultReconciler.matches(archived,remote));
        System.assertEquals(1,DTO_ResultReconciler.number(remote,'duplicates'));
        remote.put('hash0',0);
        System.assertEquals(false,DTO_ResultReconciler.matches(archived,remote));
        Map<String,Object> setup=DTO_ResultReconciler.emptyEvidence();
        DTO_ResultReconciler.addRemote(setup,new Map<String,Object>{'Id'=>'setup1','ApexClassId'=>'class1','MethodName'=>'init','Outcome'=>'Fail'},true);
        System.assertEquals(1,DTO_ResultReconciler.number(setup,'failed'));
        System.assertEquals(1,((List<Object>)setup.get('failureSample')).size());
    }
    @IsTest static void boundedCheckpointRoundTripsOverThirtyBatches(){
        // A 6,000-method stream occupies 30 evidence pages of 200. Exercise
        // the serialized checkpoint shape on every boundary, not a 6k heap.
        Map<String,Object> e=DTO_ResultReconciler.emptyEvidence();
        for(Integer offset=0;offset<6000;offset+=200){
            e.put('count',offset+200);e.put('passed',offset+200);
            e.put('lastId','07M'+String.valueOf(offset+200).leftPad(12,'0'));
            e.put('lastClass','01p000000000001');e.put('lastMethod','test'+offset);
            e=(Map<String,Object>)JSON.deserializeUntyped(JSON.serialize(e));
            System.assert(JSON.serialize(e).length()<1024);
            System.assertEquals(offset+200,DTO_ResultReconciler.number(e,'count'));
        }
        System.assertEquals(6000,DTO_ResultReconciler.number(e,'count'));
    }
}
