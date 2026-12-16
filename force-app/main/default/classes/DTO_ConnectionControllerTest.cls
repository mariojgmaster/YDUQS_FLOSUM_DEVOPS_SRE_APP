@IsTest
private class DTO_ConnectionControllerTest {
    private static final String ORG = '00D000000000001';
    private class RemoteMock implements HttpCalloutMock {
        private String remote;
        private Integer status;
        private Boolean sandbox;
        public String edition = 'Developer Edition';
        public Boolean invalidJson = false;
        public Boolean oauthError = false;
        public Integer calls = 0;
        RemoteMock(String remote, Integer status, Boolean sandbox) {
            this.remote = remote; this.status = status; this.sandbox = sandbox;
        }
        public HttpResponse respond(HttpRequest request) {
            calls++;
            if (oauthError) throw new CalloutException('Unable to fetch OAuth token: PRIVATE_VALUE');
            System.assertEquals('GET', request.getMethod());
            System.assert(request.getEndpoint().startsWith('callout:DTO_Test/'));
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            if (invalidJson) {
                response.setBody('invalid response');
            } else if (request.getEndpoint().contains('/tooling/query')) {
                response.setBody('{"records":[]}');
            } else {
                response.setBody(JSON.serialize(new Map<String,Object>{
                    'records' => new List<Object>{new Map<String,Object>{'Id'=>remote,'IsSandbox'=>sandbox,'OrganizationType'=>edition}}
                }));
            }
            return response;
        }
    }
    @IsTest static void verifiesIdentityAndTooling() {
        Test.setMock(HttpCalloutMock.class, new RemoteMock(ORG,200,true));
        System.assert(DTO_ConnectionController.probe('DTO_Test', ORG).contains('sandbox'));
    }
    @IsTest static void rejectsWrongOrg() {
        Test.setMock(HttpCalloutMock.class, new RemoteMock('00D000000000002',200,true));
        try { DTO_ConnectionController.probe('DTO_Test',ORG); System.assert(false,'Expected rejection'); }
        catch (Exception e) { System.assert(e.getMessage().contains('divergente')); }
    }
    @IsTest static void rejectsInvalidConfig() {
        try { DTO_ConnectionController.probe('Bad/path',ORG); System.assert(false); }
        catch (Exception e) { System.assert(e.getMessage().contains('Credential')); }
        try { DTO_ConnectionController.probe('DTO_Test','bad'); System.assert(false); }
        catch (Exception e) { System.assert(e.getMessage().contains('Org ID')); }
    }
    @IsTest static void sanitizesRemoteErrors() {
        Test.setMock(HttpCalloutMock.class,new RemoteMock(ORG,403,true));
        try { DTO_ConnectionController.probe('DTO_Test',ORG); System.assert(false); }
        catch (Exception e) { System.assert(e.getMessage().contains('HTTP 403')); }
    }
    @IsTest static void listsOnlyEnabledAndRejectsMissingTarget() {
        Id actor=UserInfo.getUserId();
        PermissionSet ps=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Admin' LIMIT 1];
        System.runAs(new User(Id=actor)) {
            if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:actor AND PermissionSetId=:ps.Id]==0) {
                insert new PermissionSetAssignment(AssigneeId=actor,PermissionSetId=ps.Id);
            }
        }
        System.runAs(new User(Id=actor)) {
            insert new List<DTO_TestTarget__c>{
                new DTO_TestTarget__c(Name='Enabled',Enabled__c=true),
                new DTO_TestTarget__c(Name='Disabled',Enabled__c=false)
            };
            List<DTO_TestTarget__c> rows=DTO_ConnectionController.listTargets();
            System.assertEquals(1,rows.size());
            try { DTO_ConnectionController.testConnection(rows[0].Id); System.assert(false); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('organização')); }
            try { DTO_ConnectionController.testConnection(null); System.assert(false); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('Selecione')); }
        }
    }
    @IsTest static void classifiesDeveloperEditionAfterIdentityAndTooling() {
        RemoteMock mock = new RemoteMock(ORG,200,false);
        Test.setMock(HttpCalloutMock.class,mock);
        System.assert(DTO_ConnectionController.probe('DTO_Test',ORG).contains('Developer Edition'));
        System.assertEquals(3,mock.calls);
    }
    @IsTest static void classifiesCorporateProductionWithoutAuthorizingIt() {
        RemoteMock mock = new RemoteMock(ORG,200,false);
        mock.edition='Enterprise Edition';
        Test.setMock(HttpCalloutMock.class,mock);
        System.assertEquals('não sandbox',DTO_ConnectionController.verifiedOrgKind('DTO_Test',ORG));
    }
    @IsTest static void reportsUnknownEditionWithoutGuessing() {
        RemoteMock mock = new RemoteMock(ORG,200,false);
        mock.edition=null;
        Test.setMock(HttpCalloutMock.class,mock);
        try { DTO_ConnectionController.probe('DTO_Test',ORG); System.assert(false); }
        catch (DTO_ConnectionController.ConnectionException e) { System.assert(e.getMessage().contains('edição não confirmada')); }
    }
    @IsTest static void reportsInvalidJsonByStage() {
        RemoteMock mock = new RemoteMock(ORG,200,true);
        mock.invalidJson=true;
        Test.setMock(HttpCalloutMock.class,mock);
        try { DTO_ConnectionController.probe('DTO_Test',ORG); System.assert(false); }
        catch (DTO_ConnectionController.ConnectionException e) { System.assertEquals('Identidade REST: resposta JSON inválida.',e.getMessage()); }
    }
    @IsTest static void sanitizesOAuthFailure() {
        RemoteMock mock = new RemoteMock(ORG,200,true);
        mock.oauthError=true;
        Test.setMock(HttpCalloutMock.class,mock);
        try { DTO_ConnectionController.probe('DTO_Test',ORG); System.assert(false); }
        catch (DTO_ConnectionController.ConnectionException e) {
            System.assert(e.getMessage().contains('OAuth'));
            System.assert(!e.getMessage().contains('PRIVATE_VALUE'));
        }
        System.assert(DTO_ConnectionController.transportCategory('Read timed out').contains('limite'));
        System.assert(DTO_ConnectionController.transportCategory('credential unavailable').contains('credencial'));
        System.assert(DTO_ConnectionController.transportCategory('other').contains('transporte'));
    }
}
