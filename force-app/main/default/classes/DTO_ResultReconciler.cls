/**
 * Streaming verification of immutable remote results. Only counters, a compact
 * commutative fingerprint and a keyset boundary are persisted between workers.
 * The independently read row IDs/outcomes must match the archived bytes.
 */
public class DTO_ResultReconciler {
    public class EvidenceException extends Exception {}
    public static Integer number(Map<String,Object> evidence,String key) {
        return evidence.get(key)==null?0:Integer.valueOf(String.valueOf(evidence.get(key)));
    }
    public static Map<String,Object> emptyEvidence() {
        return new Map<String,Object>{'count'=>0,'passed'=>0,'failed'=>0,'other'=>0,'duplicates'=>0};
    }
    private static Long sum(Map<String,Object> data,String key) {
        return data.get(key)==null?0L:Decimal.valueOf(String.valueOf(data.get(key))).longValue();
    }
    // Sum four independent 32-bit words of SHA-256. Order independent, bounded
    // size and 64-bit safe at the supported maximum of 10,000 methods.
    private static void fingerprint(Map<String,Object> e,String id,String outcome) {
        String hex=EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',Blob.valueOf(id+'|'+outcome)));
        String alphabet='0123456789abcdef';
        for(Integer word=0;word<4;word++){
            Long value=0L;
            for(Integer i=word*8;i<word*8+8;i++)value=value*16+alphabet.indexOf(hex.substring(i,i+1));
            String key='hash'+word;
            e.put(key,sum(e,key)+value);
        }
    }
    public static void add(Map<String,Object> e,String id,String outcome){
        if(String.isBlank(id)||String.isBlank(outcome))throw new EvidenceException('RESULT_IDENTITY_INVALID');
        e.put('count',number(e,'count')+1);
        String key=outcome=='Pass'?'passed':new Set<String>{'Fail','CompileFail'}.contains(outcome)?'failed':'other';
        e.put(key,number(e,key)+1);fingerprint(e,id,outcome);
    }
    public static void addRemote(Map<String,Object> e,Map<String,Object> item,Boolean setup){
        String id=(String)item.get('Id'),classId=(String)item.get('ApexClassId'),method=(String)item.get('MethodName'),
            outcome=(String)item.get('Outcome');
        if(!setup&&(String.isBlank(classId)||String.isBlank(method)))throw new EvidenceException('RESULT_IDENTITY_INVALID');
        if(!setup){
            if(!classId.equals((String)e.get('lastClass')))e.put('observedClasses',number(e,'observedClasses')+1);
            String identity=classId+'|'+method.toLowerCase();
            // The query orders by class and method before the unique record ID.
            // A duplicate that straddles two pages is also detected.
            if(identity.equals((String)e.get('lastIdentity')))e.put('duplicates',number(e,'duplicates')+1);
            e.put('lastIdentity',identity);
        }
        add(e,id,outcome);
        if(setup&&outcome!='Pass'){
            List<Object> sample=e.get('failureSample')==null?new List<Object>():(List<Object>)e.get('failureSample');
            if(sample.size()<50)sample.add(new Map<String,Object>{'id'=>id,'classId'=>classId,'method'=>method,'outcome'=>outcome});
            e.put('failureSample',sample);
        }
        e.put('lastId',id);e.put('lastClass',classId);e.put('lastMethod',method);
    }
    public static Boolean matches(Map<String,Object> a,Map<String,Object> b){
        for(String k:new List<String>{'count','passed','failed','other'})
            if(number(a,k)!=number(b,k))return false;
        for(Integer i=0;i<4;i++)if(sum(a,'hash'+i)!=sum(b,'hash'+i))return false;
        return true;
    }
    public static Map<String,Object> classify(Map<String,Object> archivedEvidence,Map<String,Object> remoteEvidence,Map<String,Object> setup,
        Integer expected,String terminalStatus,Integer summaryFailed){
        Integer count=number(remoteEvidence,'count'),failed=number(remoteEvidence,'failed'),setupFailed=number(setup,'failed'),
            duplicates=number(remoteEvidence,'duplicates');
        Boolean exact=matches(archivedEvidence,remoteEvidence);
        Boolean complete=exact&&expected!=null&&expected>0&&count==expected&&duplicates==0;
        Boolean known=number(remoteEvidence,'other')==0&&number(setup,'other')==0;
        String state=terminalStatus=='Aborted'?'Aborted':
            terminalStatus=='Failed'||failed>0||setupFailed>0||(summaryFailed!=null&&summaryFailed>0)?'Failed':
            terminalStatus=='Completed'&&complete&&known?'Passed':'CompletedUnverified';
        String reason=!exact?'ARCHIVE_REMOTE_MISMATCH':duplicates>0?'DUPLICATE_METHODS':
            expected==null||expected<=0?'EXPECTED_COUNT_UNAVAILABLE':count!=expected?'METHOD_COUNT_MISMATCH':
            !known?'UNRECOGNIZED_OUTCOME':summaryFailed!=null&&summaryFailed>0&&failed==0&&setupFailed==0?'SUMMARY_FAILURE_UNEXPLAINED':'VERIFIED';
        // A complete archive is a verified snapshot of all expected methods;
        // unknown outcomes or setup failures do not erase the archived evidence.
        return new Map<String,Object>{'state'=>state,'complete'=>complete,'reason'=>reason,'count'=>count,
            'failed'=>failed,'setupCount'=>number(setup,'count'),'setupFailed'=>setupFailed,
            'duplicates'=>duplicates,'expected'=>expected,'matched'=>exact,'observedClasses'=>number(remoteEvidence,'observedClasses')};
    }
}
