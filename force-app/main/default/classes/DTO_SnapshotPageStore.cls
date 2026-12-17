/**
 * Internal immutable snapshot-page store. Not an endpoint: the caller must
 * obtain expectedDigest from an authorized, trusted execution manifest.
 * No access is granted to this object's CRUD or its fields.
 * Existing archives and operational DTO paths remain untouched.
 */
public without sharing class DTO_SnapshotPageStore {
    private static final Integer CHUNK_CHARS = 64000;
    private static final Integer MAX_BYTES = 262144;
    private static final Integer MAX_CHUNKS = 6;
    public class SnapshotException extends Exception {}

    public static String writePage(Id branchId, Id executionId, String kind,
                                   Integer pageNumber, Blob bytes) {
        authorize(branchId, executionId, true);
        return storeInternal(executionId, slot(kind,pageNumber), bytes);
    }
    public static Blob readPage(Id branchId, Id executionId, String kind,
                                Integer pageNumber, String expectedDigest) {
        authorize(branchId, executionId, false);
        return readInternal(executionId, slot(kind,pageNumber), expectedDigest);
    }

    private static void authorize(Id branchId, Id executionId, Boolean writing) {
        if (!FeatureManagement.checkPermission('DTO_Operate') ||
            branchId == null || executionId == null ||
            branchId.getSObjectType() != Flosum__Branch__c.SObjectType ||
            executionId.getSObjectType() != DTO_TestExecution__c.SObjectType ||
            !Flosum__Branch__c.SObjectType.getDescribe().isAccessible() ||
            !Flosum__Branch__c.Id.getDescribe().isAccessible() ||
            !DTO_TestExecution__c.SObjectType.getDescribe().isAccessible() ||
            !DTO_TestExecution__c.Branch__c.getDescribe().isAccessible()) {
            throw new SnapshotException('DTO_ACCESS_DENIED');
        }
        List<Flosum__Branch__c> branches;
        try {
            branches = [SELECT Id FROM Flosum__Branch__c
                WHERE Id=:branchId WITH USER_MODE LIMIT 1];
        } catch (QueryException ex) {
            throw new SnapshotException('DTO_ACCESS_DENIED');
        }
        if (branches.isEmpty()) throw new SnapshotException('DTO_ACCESS_DENIED');
        List<DTO_TestExecution__c> executions = [SELECT OwnerId FROM DTO_TestExecution__c
            WHERE Id=:executionId AND Branch__c=:branchId WITH SYSTEM_MODE LIMIT 1];
        if (executions.isEmpty() ||
            (writing && executions[0].OwnerId != UserInfo.getUserId())) {
            throw new SnapshotException('DTO_ACCESS_DENIED');
        }
    }

    @TestVisible private static String slot(String kind,Integer pageNumber) {
        if ((!'Methods'.equals(kind) && !'Coverage'.equals(kind)) ||
            pageNumber == null || pageNumber < 0 || pageNumber >= 200) {
            throw new SnapshotException('DTO_INVALID_PAGE');
        }
        return kind + ':' + pageNumber;
    }

    private static String digest(Blob bytes) {
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',bytes));
    }
    private static String key(Id executionId,String pageSlot,Integer ordinal) {
        return digest(Blob.valueOf(String.valueOf(executionId)+'|'+pageSlot+'|'+ordinal));
    }
    private static List<DTO_SnapshotPage__c> load(Id executionId,String pageSlot) {
        return [SELECT ChunkKey__c,ChunkOrder__c,ChunkCount__c,PageDigest__c,Payload__c
            FROM DTO_SnapshotPage__c WHERE Execution__c=:executionId AND PageSlot__c=:pageSlot
            WITH SYSTEM_MODE ORDER BY ChunkOrder__c ASC LIMIT 7];
    }

    @TestVisible private static String storeInternal(Id executionId,String pageSlot,Blob bytes) {
        if (bytes == null || bytes.size() == 0 || bytes.size() > MAX_BYTES)
            throw new SnapshotException('DTO_PAGE_SIZE');
        String hash = digest(bytes);
        List<DTO_SnapshotPage__c> found = load(executionId,pageSlot);
        if (!found.isEmpty()) {
            decode(executionId,pageSlot,hash,found);
            return hash;
        }
        String encoded = EncodingUtil.base64Encode(bytes);
        Integer chunks = (encoded.length()+CHUNK_CHARS-1)/CHUNK_CHARS;
        List<DTO_SnapshotPage__c> records = new List<DTO_SnapshotPage__c>();
        for (Integer i=0;i<chunks;i++) {
            Integer startAt=i*CHUNK_CHARS;
            Integer endAt=startAt+CHUNK_CHARS;
            if (endAt>encoded.length()) endAt=encoded.length();
            records.add(new DTO_SnapshotPage__c(Execution__c=executionId,PageSlot__c=pageSlot,
                ChunkKey__c=key(executionId,pageSlot,i),ChunkOrder__c=i,ChunkCount__c=chunks,
                PageDigest__c=hash,Payload__c=encoded.substring(startAt,endAt)));
        }
        try {
            insert as system records;
        } catch (DmlException ex) {
            // The unique key protects concurrent writers; no partial insert or overwrite.
            throw new SnapshotException('DTO_PAGE_WRITE_FAILED');
        }
        return hash;
    }

    @TestVisible private static Blob readInternal(Id executionId,String pageSlot,String expectedDigest) {
        return decode(executionId,pageSlot,expectedDigest,load(executionId,pageSlot));
    }
    private static Blob decode(Id executionId,String pageSlot,String expectedDigest,
                               List<DTO_SnapshotPage__c> rows) {
        if (expectedDigest == null ||
            !Pattern.compile('^[0-9a-f]{64}$').matcher(expectedDigest).matches() ||
            rows.isEmpty() || rows.size()>MAX_CHUNKS) {
            throw new SnapshotException('DTO_PAGE_UNAVAILABLE');
        }
        List<String> parts = new List<String>();
        for (Integer i=0;i<rows.size();i++) {
            DTO_SnapshotPage__c row = rows[i];
            if (row.ChunkOrder__c != i || row.ChunkCount__c != rows.size() ||
                row.PageDigest__c != expectedDigest || row.ChunkKey__c != key(executionId,pageSlot,i) ||
                String.isBlank(row.Payload__c) || row.Payload__c.length()>CHUNK_CHARS ||
                (i<rows.size()-1 && row.Payload__c.length()!=CHUNK_CHARS)) {
                throw new SnapshotException('DTO_PAGE_UNAVAILABLE');
            }
            parts.add(row.Payload__c);
        }
        Blob bytes;
        try {
            bytes = EncodingUtil.base64Decode(String.join(parts,''));
        } catch (Exception ex) {
            throw new SnapshotException('DTO_PAGE_UNAVAILABLE');
        }
        if (bytes.size()==0 || bytes.size()>MAX_BYTES || digest(bytes)!=expectedDigest)
            throw new SnapshotException('DTO_PAGE_UNAVAILABLE');
        return bytes;
    }
}
