public with sharing class DTO_ConnectionController {
    private static final String API = '/services/data/v67.0';
    private class ConnectionException extends Exception {}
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
        if (String.isBlank(credential) || !Pattern.compile('DTO_[A-Za-z0-9_]{1,75}').matcher(credential).matches()) {
            throw new ConnectionException('Named Credential DTO inválida.');
        }
        if (String.isBlank(expectedOrg) || !Pattern.compile('00D[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(expectedOrg).matches()) {
            throw new ConnectionException('Org ID Flosum inválido.');
        }
        Map<String,Object> identity = query(credential, '/query', 'SELECT Id, IsSandbox, OrganizationType FROM Organization LIMIT 1');
        List<Object> rows = (List<Object>) identity.get('records');
        if (rows == null || rows.size() != 1) throw new ConnectionException('Identidade remota não confirmada.');
        Map<String,Object> org = (Map<String,Object>) rows[0];
        if (org.get('Id') == null || Id.valueOf(String.valueOf(org.get('Id'))) != Id.valueOf(expectedOrg)) {
            throw new ConnectionException('Org ID divergente. Conexão bloqueada.');
        }
        if (!(org.get('IsSandbox') instanceof Boolean)) throw new ConnectionException('Tipo da organização não confirmado.');
        Map<String,Object> tooling = query(credential, '/tooling/query', 'SELECT Id FROM ApexClass LIMIT 1');
        if (!(tooling.get('records') instanceof List<Object>)) {
            throw new ConnectionException('Resposta Tooling API inválida.');
        }
        return 'Conexão validada: identidade confirmada e Tooling API disponível (' +
            (((Boolean) org.get('IsSandbox')) ? 'sandbox' : (org.get('OrganizationType') == 'Developer Edition' ? 'Developer Edition' : 'não sandbox')) + ').';
    }
    private static Map<String,Object> query(String credential, String path, String soql) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:' + credential + API + path + '?q=' + EncodingUtil.urlEncode(soql, 'UTF-8'));
        request.setMethod('GET');
        request.setTimeout(15000);
        HttpResponse response = new Http().send(request);
        if (response.getStatusCode() != 200) {
            throw new ConnectionException('Consulta remota falhou (HTTP ' + response.getStatusCode() + ').');
        }
        return (Map<String,Object>) JSON.deserializeUntyped(response.getBody());
    }
}
