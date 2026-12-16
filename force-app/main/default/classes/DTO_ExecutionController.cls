public with sharing class DTO_ExecutionController {
    private static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message); e.setMessage(message); return e;
    }
    private static void authorize() {
        if (!FeatureManagement.checkPermission('DTO_Operate')) throw error('Sem permissão para operar o DTO.');
    }
    private static void verifyBranch(Id branchId) {
        if (branchId == null || [SELECT COUNT() FROM Flosum__Branch__c WHERE Id = :branchId WITH USER_MODE] != 1) {
            throw error('Branch indisponível.');
        }
    }
    @AuraEnabled
    public static Id startTest(Id branchId, Id targetId, String className) {
        authorize();
        verifyBranch(branchId);
        if (!DTO_TestRunner.validClass(className)) throw error('Informe uma única classe Apex válida.');
        List<DTO_TestTarget__c> targets = [
            SELECT Id, NamedCredential__c, Organization__r.Flosum__Organisation_ID__c
            FROM DTO_TestTarget__c WHERE Id = :targetId AND Enabled__c = true WITH USER_MODE LIMIT 1
        ];
        if (targets.isEmpty() || targets[0].Organization__r == null ||
            !DTO_TestRunner.validCredential(targets[0].NamedCredential__c)) throw error('Target não configurado.');
        String orgId;
        try { orgId = DTO_TestRunner.canonicalOrg(targets[0].Organization__r.Flosum__Organisation_ID__c); }
        catch (Exception e) { throw error('Org ID do target inválido.'); }
        DTO_TestExecution__c run = new DTO_TestExecution__c(
            Branch__c=branchId, Target__c=targetId, ClassName__c=className,
            State__c='Requested', OrgIdSnapshot__c=orgId, CredentialSnapshot__c=targets[0].NamedCredential__c,
            ActiveKey__c=orgId, PollCount__c=0, Message__c='Solicitação registrada.'
        );
        return persistRequest(run);
    }
    @TestVisible private static Id persistRequest(DTO_TestExecution__c run) {
        Database.SaveResult saved = Database.insert(run, false, AccessLevel.SYSTEM_MODE);
        if (!saved.isSuccess()) {
            if (saved.getErrors()[0].getStatusCode() == StatusCode.DUPLICATE_VALUE) throw error('Já existe execução ativa ou não reconciliada nesta org.');
            throw error('Não foi possível registrar a execução.');
        }
        System.enqueueJob(new DTO_TestRunner(run.Id));
        return run.Id;
    }
    @AuraEnabled
    public static List<DTO_TestExecution__c> listExecutions(Id branchId) {
        authorize();
        verifyBranch(branchId);
        return [SELECT Id, Name, Target__r.Name, ClassName__c, State__c, RemoteJobId__c,
            MethodsEnqueued__c, MethodsCompleted__c, MethodsFailed__c, Message__c,
            CreatedDate, CompletedAt__c
            FROM DTO_TestExecution__c WHERE Branch__c = :branchId
            WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 20];
    }
    @AuraEnabled
    public static void resumeMonitoring(Id executionId) {
        authorize();
        Id actor = UserInfo.getUserId();
        List<DTO_TestExecution__c> rows = [
            SELECT Id, OwnerId, Branch__c, State__c, RemoteJobId__c, PollCount__c, Message__c
            FROM DTO_TestExecution__c WHERE Id = :executionId AND OwnerId = :actor WITH SYSTEM_MODE FOR UPDATE
        ];
        if (rows.isEmpty() || rows[0].OwnerId != UserInfo.getUserId() ||
            rows[0].State__c != 'MonitoringPaused' || String.isBlank(rows[0].RemoteJobId__c)) {
            throw error('Somente o solicitante pode retomar um job conhecido e pausado.');
        }
        DTO_TestExecution__c run = rows[0];
        verifyBranch(run.Branch__c);
        run.State__c = 'Running';
        run.PollCount__c = 0;
        run.Message__c = 'Retomada de monitoramento solicitada.';
        update as system run;
        System.enqueueJob(new DTO_TestRunner(run.Id), 1);
    }
}
