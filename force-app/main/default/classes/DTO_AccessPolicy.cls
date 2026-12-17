/**
 * DTO 0.4.0 authorization boundary. No Aura/REST surface and no grants.
 * Elevated queries are constrained to a freshly checked native Branch,
 * typed execution IDs, and explicit field-level permissions.
 */
public without sharing class DTO_AccessPolicy {
    private static final Integer MAX_BRANCHES = 200;
    public class AccessException extends Exception {}

    public static Boolean canOperate() {
        return FeatureManagement.checkPermission('DTO_Operate');
    }
    public static void requireOperate() {
        if (!canOperate()) deny();
    }
    private static void deny() {
        throw new AccessException('DTO_ACCESS_DENIED');
    }
    private static Boolean isType(Id value, Schema.SObjectType expected) {
        if (value == null) return false;
        try { return value.getSObjectType() == expected; }
        catch (Exception ex) { return false; }
    }
    public static Set<Id> visibleBranches(Set<Id> candidates) {
        requireOperate();
        if (candidates == null || candidates.size() > MAX_BRANCHES ||
            !Flosum__Branch__c.SObjectType.getDescribe().isAccessible() ||
            !Flosum__Branch__c.Id.getDescribe().isAccessible()) deny();
        for (Id candidate : candidates)
            if (!isType(candidate,Flosum__Branch__c.SObjectType)) deny();
        Set<Id> visible = new Set<Id>();
        if (candidates.isEmpty()) return visible;
        try {
            for (Flosum__Branch__c branch : [
                SELECT Id FROM Flosum__Branch__c WHERE Id IN :candidates WITH USER_MODE
            ]) visible.add(branch.Id);
        } catch (Exception ex) { deny(); }
        return visible;
    }
    public static void requireBranch(Id branchId) {
        if (!isType(branchId,Flosum__Branch__c.SObjectType)) deny();
        if (!visibleBranches(new Set<Id>{branchId}).contains(branchId)) deny();
    }
    private static void requireExecutionFields() {
        if (!DTO_TestExecution__c.SObjectType.getDescribe().isAccessible() ||
            !DTO_TestExecution__c.Id.getDescribe().isAccessible() ||
            !DTO_TestExecution__c.Branch__c.getDescribe().isAccessible()) deny();
    }
    public static void requireExecution(Id branchId, Id executionId, Boolean ownerOnly) {
        requireBranch(branchId);
        requireExecutionFields();
        if (!isType(executionId,DTO_TestExecution__c.SObjectType)) deny();
        List<DTO_TestExecution__c> rows = [
            SELECT Id,OwnerId FROM DTO_TestExecution__c
            WHERE Id=:executionId AND Branch__c=:branchId WITH SYSTEM_MODE LIMIT 1
        ];
        if (rows.isEmpty() || (ownerOnly == true && rows[0].OwnerId != UserInfo.getUserId())) deny();
    }
    private static void requireSummaryFields() {
        requireExecutionFields();
        for (Schema.SObjectField fieldToken : new List<Schema.SObjectField>{
            DTO_TestExecution__c.Name,DTO_TestExecution__c.State__c,
            DTO_TestExecution__c.MethodsEnqueued__c,DTO_TestExecution__c.MethodsCompleted__c,
            DTO_TestExecution__c.MethodsFailed__c,DTO_TestExecution__c.CompletedAt__c,
            DTO_TestExecution__c.CreatedDate,DTO_TestExecution__c.CreatedById
        }) if (!fieldToken.getDescribe().isAccessible()) deny();
    }
    /** Internal minimal history projection; not an endpoint and not a full archive. */
    public static DTO_TestExecution__c readSummary(Id branchId,Id executionId) {
        requireExecution(branchId,executionId,false);
        requireSummaryFields();
        return [
            SELECT Id,Name,Branch__c,State__c,MethodsEnqueued__c,MethodsCompleted__c,
                MethodsFailed__c,CompletedAt__c,CreatedDate,CreatedById
            FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId
            WITH SYSTEM_MODE LIMIT 1
        ];
    }
    /** Returns at most 51 authorized rows; caller displays 50 and uses item 50 as cursor. */
    public static List<DTO_TestExecution__c> listSummaries(Id branchId,Id afterId) {
        requireBranch(branchId);
        requireSummaryFields();
        if (afterId != null) {
            requireExecution(branchId,afterId,false);
            return [
                SELECT Id,Name,Branch__c,State__c,MethodsEnqueued__c,MethodsCompleted__c,
                    MethodsFailed__c,CompletedAt__c,CreatedDate,CreatedById
                FROM DTO_TestExecution__c WHERE Branch__c=:branchId AND Id>:afterId
                WITH SYSTEM_MODE ORDER BY Id LIMIT 51
            ];
        }
        return [
            SELECT Id,Name,Branch__c,State__c,MethodsEnqueued__c,MethodsCompleted__c,
                MethodsFailed__c,CompletedAt__c,CreatedDate,CreatedById
            FROM DTO_TestExecution__c WHERE Branch__c=:branchId
            WITH SYSTEM_MODE ORDER BY Id LIMIT 51
        ];
    }
}
