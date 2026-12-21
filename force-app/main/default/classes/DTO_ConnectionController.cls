public with sharing class DTO_ConnectionController {
    private static final String API = '/services/data/v67.0';
    public class ConnectionException extends Exception {}
    private static void requireOperator() {
        if (!FeatureManagement.checkPermission('DTO_Operate')) {
            throw error('Sem permissão para operar o DTO.');
        }
    }
    private static AuraHandledException error(String message) {
        AuraHandledException result = new AuraHandledException(message);
        result.setMessage(message);
        return result;
    }
    // I6: use the existing DTO Admin assignment and effective native permissions.
    // This internal setup-object read is limited to the current actor; no assignments are exposed or changed.
    public static Boolean canAdminister(){
        if(!FeatureManagement.checkPermission('DTO_Operate') ||
            !DTO_TestTarget__c.SObjectType.getDescribe().isCreateable() ||
            !DTO_TestTarget__c.SObjectType.getDescribe().isUpdateable())return false;
        for(Schema.SObjectField token:new List<Schema.SObjectField>{DTO_TestTarget__c.Name,DTO_TestTarget__c.Organization__c,DTO_TestTarget__c.NamedCredential__c,DTO_TestTarget__c.Enabled__c}){
            if(!token.getDescribe().isCreateable()||!token.getDescribe().isUpdateable())return false;
        }
        Id actor=UserInfo.getUserId();
        return [SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:actor AND PermissionSet.Name='DTO_Test_Admin'
            AND PermissionSet.NamespacePrefix=null AND IsActive=true WITH SYSTEM_MODE]>0;
    }
    private static void requireAdmin(){
        requireOperator();
        if(!canAdminister())throw error('Apenas DTO Admin pode alterar configurações.');
    }
    @AuraEnabled
    public static Map<String,Object> managementCapabilities(){
        requireOperator();
        return new Map<String,Object>{'admin'=>canAdminister(),'operate'=>true,
            'targetRead'=>DTO_TestTarget__c.SObjectType.getDescribe().isAccessible()&&DTO_TestTarget__c.Name.getDescribe().isAccessible()&&
                DTO_TestTarget__c.Organization__c.getDescribe().isAccessible()&&DTO_TestTarget__c.NamedCredential__c.getDescribe().isAccessible()&&DTO_TestTarget__c.Enabled__c.getDescribe().isAccessible(),
            'organizationRead'=>Flosum__Organisation__c.SObjectType.getDescribe().isAccessible()&&Flosum__Organisation__c.Name.getDescribe().isAccessible(),
            'branchRead'=>Flosum__Branch__c.SObjectType.getDescribe().isAccessible()&&Flosum__Branch__c.Id.getDescribe().isAccessible(),
            'executionRead'=>DTO_TestExecution__c.SObjectType.getDescribe().isAccessible()&&DTO_TestExecution__c.Branch__c.getDescribe().isAccessible(),
            'comparisonRead'=>DTO_TestExecution__c.TestLevel__c.getDescribe().isAccessible()&&DTO_TestExecution__c.ExecutionPhase__c.getDescribe().isAccessible()&&DTO_TestExecution__c.CollectCoverage__c.getDescribe().isAccessible(),
            'checkedAt'=>System.now()};
    }
    private static Boolean typed(Id id,Schema.SObjectType expected){return id!=null&&id.getSObjectType()==expected;}
    @AuraEnabled
    public static Map<String,Object> managedTargets(Id afterId){
        requireOperator();
        if(afterId!=null&&!typed(afterId,DTO_TestTarget__c.SObjectType))throw error('Cursor inválido.');
        try{
            List<DTO_TestTarget__c> targets;
            if(afterId==null)targets=[SELECT Id,Name,Organization__c,NamedCredential__c,Enabled__c,LastModifiedDate FROM DTO_TestTarget__c WITH USER_MODE ORDER BY Id LIMIT 101];
            else targets=[SELECT Id,Name,Organization__c,NamedCredential__c,Enabled__c,LastModifiedDate FROM DTO_TestTarget__c WHERE Id>:afterId WITH USER_MODE ORDER BY Id LIMIT 101];
            Boolean more=targets.size()>100;
            if(more)targets.remove(100);
            Set<Id> orgIds=new Set<Id>();
            for(DTO_TestTarget__c t:targets)if(t.Organization__c!=null)orgIds.add(t.Organization__c);
            Map<Id,Flosum__Organisation__c> visible=new Map<Id,Flosum__Organisation__c>();
            if(!orgIds.isEmpty()&&Flosum__Organisation__c.SObjectType.getDescribe().isAccessible()&&Flosum__Organisation__c.Name.getDescribe().isAccessible())
                visible=new Map<Id,Flosum__Organisation__c>([SELECT Id,Name FROM Flosum__Organisation__c WHERE Id IN :orgIds WITH USER_MODE]);
            List<Map<String,Object>> items=new List<Map<String,Object>>();
            for(DTO_TestTarget__c t:targets)items.add(targetRow(t,visible.get(t.Organization__c)));
            return new Map<String,Object>{'items'=>items,'nextCursor'=>more?targets[targets.size()-1].Id:null};
        }catch(Exception e){throw error('Não foi possível consultar os targets. Verifique o acesso aos registros e campos DTO.');}
    }
    @TestVisible private static Map<String,Object> targetRow(DTO_TestTarget__c t,Flosum__Organisation__c org){
        return new Map<String,Object>{'id'=>t.Id,'name'=>t.Name,'organizationId'=>org==null?null:org.Id,'organizationName'=>org==null?null:org.Name,
            'credential'=>t.NamedCredential__c,'enabled'=>t.Enabled__c,'modifiedAt'=>t.LastModifiedDate};
    }
    @AuraEnabled
    public static List<Map<String,Object>> searchManagedOrganizations(String search){
        requireAdmin();
        String term=String.isBlank(search)?'':search.trim();
        if(term.length()>80)throw error('Busca muito longa.');
        // Bind escaped LIKE terms; no dynamic query or arbitrary fields.
        String pattern='%'+term.replace('\\','\\\\').replace('%','\\%').replace('_','\\_')+'%';
        try{
            List<Map<String,Object>> items=new List<Map<String,Object>>();
            for(Flosum__Organisation__c org:[SELECT Id,Name FROM Flosum__Organisation__c WHERE Name LIKE :pattern WITH USER_MODE ORDER BY Name,Id LIMIT 50])
                items.add(new Map<String,Object>{'id'=>org.Id,'name'=>org.Name});
            return items;
        }catch(Exception e){throw error('Organizações Flosum indisponíveis. Verifique suas permissões.');}
    }
    @TestVisible private static void validateTargetInput(String name,Id organizationId,String credential,Boolean enabled){
        if(String.isBlank(name)||name.trim().length()>80)throw error('Informe um nome de target (até 80 caracteres).');
        if(!typed(organizationId,Flosum__Organisation__c.SObjectType))throw error('Selecione uma organização Flosum válida.');
        if(!DTO_TestRunner.validCredential(credential))throw error('Informe um API Name de Named Credential com prefixo DTO_.');
        if(enabled==null)throw error('Informe se o target está ativo.');
    }
    @AuraEnabled
    public static Id saveManagedTarget(Id targetId,String name,Id organizationId,String credential,Boolean enabled,Datetime expectedModifiedAt){
        requireAdmin();
        validateTargetInput(name,organizationId,credential,enabled);
        if(targetId!=null&&(!typed(targetId,DTO_TestTarget__c.SObjectType)||expectedModifiedAt==null))throw error('Target ou versão inválida.');
        try{
            List<Flosum__Organisation__c> orgs=[SELECT Id,Flosum__Organisation_ID__c FROM Flosum__Organisation__c WHERE Id=:organizationId WITH USER_MODE LIMIT 1];
            if(orgs.isEmpty())throw error('Organização Flosum indisponível.');
            try{DTO_TestRunner.canonicalOrg(orgs[0].Flosum__Organisation_ID__c);}catch(Exception e){throw error('Org ID Flosum inválido.');}
            DTO_TestTarget__c patch=new DTO_TestTarget__c(Name=name.trim(),Organization__c=organizationId,NamedCredential__c=credential,Enabled__c=enabled);
            if(targetId==null)insert as user patch;
            else{
                List<DTO_TestTarget__c> existing=[SELECT Id,LastModifiedDate FROM DTO_TestTarget__c WHERE Id=:targetId WITH USER_MODE FOR UPDATE];
                if(existing.size()!=1)throw error('Target indisponível.');
                if(existing[0].LastModifiedDate!=expectedModifiedAt)throw error('O target foi alterado. Atualize a lista antes de salvar.');
                patch.Id=targetId;update as user patch;
            }
            return patch.Id;
        }catch(AuraHandledException e){throw e;}
        catch(Exception e){throw error('Não foi possível salvar o target. Verifique acesso, dados e regras de validação.');}
    }
    @AuraEnabled
    public static Map<String,Object> probeManagedTarget(Id targetId){
        requireOperator();
        if(!typed(targetId,DTO_TestTarget__c.SObjectType))throw error('Selecione um target válido.');
        try{
            List<DTO_TestTarget__c> targets=[SELECT Id,Enabled__c,NamedCredential__c,Organization__c FROM DTO_TestTarget__c WHERE Id=:targetId WITH USER_MODE LIMIT 1];
            if(targets.isEmpty()||targets[0].Organization__c==null)throw error('Target ou organização indisponível.');
            DTO_TestTarget__c t=targets[0];
            List<Flosum__Organisation__c> orgs=[SELECT Id,Flosum__Organisation_ID__c FROM Flosum__Organisation__c WHERE Id=:t.Organization__c WITH USER_MODE LIMIT 1];
            if(orgs.isEmpty())throw error('Organização Flosum indisponível.');
            String kind=probeKind(t.NamedCredential__c,orgs[0].Flosum__Organisation_ID__c);
            return probeResult(kind,t.Enabled__c);
        }catch(AuraHandledException e){throw e;}
        catch(ConnectionException e){throw error(e.getMessage());}
        catch(Exception e){throw error('Conexão indisponível. Verifique Named Credential, principal e permissões.');}
    }
    // Only a remotely verified classification is eligible. Non-sandbox corporate
    // targets are supported, with an informational warning rather than a gate.
    public static Boolean executionKindEligible(String kind){
        return kind=='sandbox'||kind=='Developer Edition'||kind=='não sandbox';
    }
    public static Boolean productionKind(String kind){return kind=='não sandbox';}
    @TestVisible private static Map<String,Object> probeResult(String kind,Boolean enabled){
        return new Map<String,Object>{'connected'=>true,'kind'=>kind,'production'=>productionKind(kind),
            'executionEligible'=>enabled==true&&executionKindEligible(kind),'checkedAt'=>System.now()};
    }
    @AuraEnabled(cacheable=true)
    public static List<DTO_TestTarget__c> listTargets() {
        requireOperator();
        return [SELECT Id, Name FROM DTO_TestTarget__c WHERE Enabled__c = true
            WITH USER_MODE ORDER BY Name LIMIT 200];
    }
    @AuraEnabled
    public static String testConnection(Id targetId) {
        return (String)activeTargetProbe(targetId).get('message');
    }
    // Structured response shared with the Branch launcher; no parsing of UI text.
    public static Map<String,Object> activeTargetProbe(Id targetId) {
        requireOperator();
        if (targetId == null) throw error('Selecione um target.');
        List<DTO_TestTarget__c> targets = [
            SELECT NamedCredential__c, Organization__c,
                Organization__r.Flosum__Organisation_ID__c
            FROM DTO_TestTarget__c WHERE Id = :targetId AND Enabled__c = true
            WITH USER_MODE LIMIT 1
        ];
        if (targets.isEmpty() || targets[0].Organization__c == null) {
            throw error('Target inativo ou sem organização Flosum.');
        }
        try {
            String kind=probeKind(targets[0].NamedCredential__c,targets[0].Organization__r.Flosum__Organisation_ID__c);
            Map<String,Object> result=probeResult(kind,true);
            result.put('message',probeMessage(kind));
            return result;
        } catch (ConnectionException e) {
            throw error(e.getMessage());
        } catch (Exception e) {
            throw error('Conexão indisponível. Verifique Named Credential, principal e permissões.');
        }
    }
    @TestVisible private static String probe(String credential, String expectedOrg) {
        String kind=probeKind(credential,expectedOrg);
        return probeMessage(kind);
    }
    private static String probeMessage(String kind){
        return 'Conexão validada: identidade confirmada e Tooling API disponível (' + kind + ').'+
            (productionKind(kind)?' Atenção: execução em Produção (organização não sandbox). Os testes podem consumir capacidade do ambiente.':'');
    }
    private static String probeKind(String credential,String expectedOrg){
        Boolean sandbox = readIdentity(credential, expectedOrg);
        Map<String,Object> tooling = query(credential, '/tooling/query', 'SELECT Id FROM ApexClass LIMIT 1', 'Tooling API');
        if (!(tooling.get('records') instanceof List<Object>)) {
            throw new ConnectionException('Tooling API: resposta inválida.');
        }
        return sandbox ? 'sandbox' : readEdition(credential, expectedOrg);
    }

    // Shared by the test runner; not exposed as an Aura endpoint.
    public static String verifiedOrgKind(String credential, String expectedOrg) {
        return readIdentity(credential, expectedOrg) ? 'sandbox' : readEdition(credential, expectedOrg);
    }
    private static Boolean readIdentity(String credential, String expectedOrg) {
        if (String.isBlank(credential) || !Pattern.compile('DTO_[A-Za-z0-9_]{1,75}').matcher(credential).matches()) {
            throw new ConnectionException('Named Credential DTO inválida.');
        }
        if (String.isBlank(expectedOrg) || !Pattern.compile('00D[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(expectedOrg).matches()) {
            throw new ConnectionException('Org ID Flosum inválido.');
        }
        Map<String,Object> org = singleOrg(query(credential, '/query', 'SELECT Id, IsSandbox FROM Organization LIMIT 1', 'Identidade REST'), expectedOrg);
        if (!(org.get('IsSandbox') instanceof Boolean)) {
            throw new ConnectionException('Identidade REST: tipo sandbox não confirmado.');
        }
        return (Boolean) org.get('IsSandbox');
    }
    private static String readEdition(String credential, String expectedOrg) {
        Map<String,Object> org = singleOrg(query(credential, '/query', 'SELECT Id, OrganizationType FROM Organization LIMIT 1', 'Classificação da org'), expectedOrg);
        Object raw = org.get('OrganizationType');
        if (!(raw instanceof String) || String.isBlank((String)raw)) {
            throw new ConnectionException('Classificação da org: edição não confirmada. Execução bloqueada.');
        }
        String edition = (String)raw;
        return edition == 'Developer Edition' ? 'Developer Edition' : 'não sandbox';
    }
    private static Map<String,Object> singleOrg(Map<String,Object> payload, String expectedOrg) {
        Object raw = payload.get('records');
        if (!(raw instanceof List<Object>)) throw new ConnectionException('Identidade remota: resposta inválida.');
        List<Object> rows = (List<Object>)raw;
        if (rows.size() != 1 || !(rows[0] instanceof Map<String,Object>)) {
            throw new ConnectionException('Identidade remota não confirmada.');
        }
        Map<String,Object> org = (Map<String,Object>)rows[0];
        Id remoteId;
        try { remoteId = Id.valueOf(String.valueOf(org.get('Id'))); }
        catch (Exception e) { throw new ConnectionException('Identidade remota: Org ID inválido.'); }
        if (remoteId != Id.valueOf(expectedOrg)) {
            throw new ConnectionException('Org ID divergente. Conexão bloqueada.');
        }
        return org;
    }
    private static Map<String,Object> query(String credential, String path, String soql, String stage) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:' + credential + API + path + '?q=' + EncodingUtil.urlEncode(soql, 'UTF-8'));
        request.setMethod('GET');
        request.setTimeout(15000);
        HttpResponse response;
        try {
            response = new Http().send(request);
        } catch (Exception e) {
            throw new ConnectionException(stage + ': ' + transportCategory(e.getMessage()));
        }
        if (response.getStatusCode() != 200) {
            throw new ConnectionException(stage + ': consulta remota falhou (HTTP ' + response.getStatusCode() + ').');
        }
        try {
            Object data = JSON.deserializeUntyped(response.getBody());
            if (data instanceof Map<String,Object>) return (Map<String,Object>)data;
        } catch (Exception e) {
            // Do not return remote payload or exception text.
        }
        throw new ConnectionException(stage + ': resposta JSON inválida.');
    }
    @TestVisible private static String transportCategory(String raw) {
        String message = raw == null ? '' : raw.toLowerCase();
        if (message.contains('timeout') || message.contains('timed out')) return 'tempo limite de comunicação excedido.';
        if (message.contains('oauth') || message.contains('token')) return 'falha ao obter ou renovar autenticação OAuth.';
        if (message.contains('credential') || message.contains('principal')) return 'acesso à credencial externa indisponível.';
        return 'falha de transporte antes da resposta HTTP.';
    }
}
