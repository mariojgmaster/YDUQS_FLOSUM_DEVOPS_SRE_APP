/**
 * Internal archive mirror. ContentVersion stays private; only the execution owner
 * can copy verified bytes. A shared page is bound to its execution, kind, ordinal
 * and original manifest digest. No externally supplied digest or file ID.
 */
public without sharing class DTO_SharedArchive {
    private static AuraHandledException error(String message){
        AuraHandledException e=new AuraHandledException(message);e.setMessage(message);return e;
    }
    private static String digest(Blob data){return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',data));}
    private static Integer n(Object x){return Integer.valueOf(String.valueOf(x));}
    private static List<Object> refs(Map<String,Object> m){return (List<Object>)m.get('pages');}
    public static Boolean ready(Map<String,Object> m){
        if(m==null||m.get('state')!='Complete'||!(m.get('pages') instanceof List<Object>))return false;
        List<Object> entries=refs(m);
        if(entries.isEmpty()||entries.size()>200)return false;
        for(Object raw:entries){
            Map<String,Object> ref=(Map<String,Object>)raw;
            if(ref.get('sharedBytes')==null||n(ref.get('sharedBytes'))<=0||n(ref.get('sharedBytes'))>2000000)return false;
        }
        return true;
    }
    public static Boolean isShared(Map<String,Object> ref){return ref.get('sharedBytes')!=null;}
    public static Integer size(Map<String,Object> ref){return n(ref.get('sharedBytes'));}
    public static void mirror(DTO_TestExecution__c run,String kind,Integer index,Map<String,Object> ref,Blob data){
        if(run.Branch__c==null)throw error('Branch indisponível.');
        if(digest(data)!=(String)ref.get('sha256'))throw error('Integridade divergente.');
        String hash=DTO_SnapshotPageStore.writeArchivePage(run.Branch__c,run.Id,kind,index,data);
        if(hash!=(String)ref.get('sha256'))throw error('Integridade divergente.');
        ref.put('sharedBytes',data.size());
    }
    public static Blob read(DTO_TestExecution__c run,String kind,Integer index,Map<String,Object> ref){
        Blob data=DTO_SnapshotPageStore.readArchivePage(run.Branch__c,run.Id,kind,index,(String)ref.get('sha256'));
        if(data.size()!=size(ref))throw error('Integridade divergente.');
        return data;
    }
    public static Integer pending(String raw){
        if(String.isBlank(raw))return 0;
        Map<String,Object> m=(Map<String,Object>)JSON.deserializeUntyped(raw);
        if(m.get('state')!='Complete')return 0;
        Integer count=0;
        for(Object item:refs(m))if(!isShared((Map<String,Object>)item))count++;
        return count;
    }
    // Owner-triggered migration, one page per transaction. No remote callout, no
    // permission changes, no new execution, no File deletion. Reentrant under lock.
    public static Map<String,Object> migrate(Id branchId,Id executionId){
        DTO_AccessPolicy.requireExecution(branchId,executionId,true);
        Id actor=UserInfo.getUserId();
        DTO_TestExecution__c run=[SELECT Id,OwnerId,Branch__c,State__c,SnapshotManifest__c,CoverageManifest__c
            FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId AND OwnerId=:actor WITH SYSTEM_MODE FOR UPDATE];
        Set<String> terminal=new Set<String>{'Passed','Failed','Aborted','CompletedUnverified'};
        if(!terminal.contains(run.State__c))throw error('Execução não concluída.');
        Boolean changed=migrateFirst(run,'Methods',run.SnapshotManifest__c);
        if(!changed)migrateFirst(run,'Coverage',run.CoverageManifest__c);
        Integer remaining=pending(run.SnapshotManifest__c)+pending(run.CoverageManifest__c);
        return new Map<String,Object>{'remaining'=>remaining,'complete'=>remaining==0};
    }
    private static Boolean migrateFirst(DTO_TestExecution__c run,String kind,String raw){
        if(pending(raw)==0)return false;
        Map<String,Object> m=(Map<String,Object>)JSON.deserializeUntyped(raw);
        if(n(m.get('schema'))!=1||refs(m).size()>200)throw error('Manifesto inválido.');
        List<Object> entries=refs(m);
        for(Integer i=0;i<entries.size();i++){
            Map<String,Object> ref=(Map<String,Object>)entries[i];
            if(isShared(ref))continue;
            Id fileId=Id.valueOf((String)ref.get('version'));
            Id actor=UserInfo.getUserId();
            List<ContentVersion> files=[SELECT VersionData FROM ContentVersion WHERE Id=:fileId AND CreatedById=:actor WITH USER_MODE LIMIT 1];
            if(files.isEmpty())throw error('Arquivo privado indisponível para o solicitante.');
            Blob data=files[0].VersionData;
            if(digest(data)!=(String)ref.get('sha256'))throw error('Integridade do arquivo original divergente.');
            Map<String,Object> page=(Map<String,Object>)JSON.deserializeUntyped(data.toString());
            List<Object> items=(List<Object>)page.get('items');
            if(items==null||items.size()!=n(ref.get('count'))||String.valueOf(page.get('nextCursor'))!=String.valueOf(ref.get('next')))
                throw error('Página original inválida.');
            mirror(run,kind,i,ref,data);
            String updated=JSON.serialize(m);
            DTO_TestExecution__c patch=new DTO_TestExecution__c(Id=run.Id);
            if(kind=='Methods'){patch.SnapshotManifest__c=updated;run.SnapshotManifest__c=updated;}
            else{patch.CoverageManifest__c=updated;run.CoverageManifest__c=updated;}
            update as system patch;
            return true;
        }
        return false;
    }
}
