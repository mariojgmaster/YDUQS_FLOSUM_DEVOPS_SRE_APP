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
    @AuraEnabled(cacheable=true)
    public static List<DTO_TestTarget__c> listTargets() {
        requireOperator();
        return [SELECT Id, Name FROM DTO_TestTarget__c WHERE Enabled__c = true
            WITH USER_MODE ORDER BY Name LIMIT 200];
    }
    @AuraEnabled
    public static String testConnection(Id targetId) {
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
            return probe(targets[0].NamedCredential__c,
                targets[0].Organization__r.Flosum__Organisation_ID__c);
        } catch (ConnectionException e) {
            throw error(e.getMessage());
        } catch (Exception e) {
            throw error('Conexão indisponível. Verifique Named Credential, principal e permissões.');
        }
    }
    @TestVisible private static String probe(String credential, String expectedOrg) {
        Boolean sandbox = readIdentity(credential, expectedOrg);
        Map<String,Object> tooling = query(credential, '/tooling/query', 'SELECT Id FROM ApexClass LIMIT 1', 'Tooling API');
        if (!(tooling.get('records') instanceof List<Object>)) {
            throw new ConnectionException('Tooling API: resposta inválida.');
        }
        String kind = sandbox ? 'sandbox' : readEdition(credential, expectedOrg);
        return 'Conexão validada: identidade confirmada e Tooling API disponível (' + kind + ').';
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
