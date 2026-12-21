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
    @IsTest static void classifiesCorporateProductionAndShowsWarning() {
        RemoteMock mock = new RemoteMock(ORG,200,false);
        mock.edition='Enterprise Edition';
        Test.setMock(HttpCalloutMock.class,mock);
        System.assertEquals('não sandbox',DTO_ConnectionController.verifiedOrgKind('DTO_Test',ORG));
        System.assert(DTO_ConnectionController.probe('DTO_Test',ORG).contains('Atenção: execução em Produção'));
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
    private static User adminActor(){
        Id actor=UserInfo.getUserId();
        PermissionSet ps=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Admin' WITH SYSTEM_MODE LIMIT 1];
        System.runAs(new User(Id=actor)){
            if([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:actor AND PermissionSetId=:ps.Id WITH SYSTEM_MODE]==0)
                insert as system new PermissionSetAssignment(AssigneeId=actor,PermissionSetId=ps.Id);
        }
        return new User(Id=actor);
    }
    @IsTest static void listsManagedTargetsAndBoundsPagination(){
        System.runAs(adminActor()){
            System.assertEquals(true,DTO_ConnectionController.canAdminister());
            System.assertEquals(true,DTO_ConnectionController.managementCapabilities().get('admin'));
            List<DTO_TestTarget__c> fixtures=new List<DTO_TestTarget__c>();
            for(Integer i=0;i<101;i++)fixtures.add(new DTO_TestTarget__c(Name='Fixture '+i,Enabled__c=i==0,NamedCredential__c='DTO_Test'));
            insert as system fixtures;
            Map<String,Object> first=DTO_ConnectionController.managedTargets(null);
            List<Map<String,Object>> rows=(List<Map<String,Object>>)first.get('items');
            System.assertEquals(100,rows.size());
            System.assertNotEquals(null,first.get('nextCursor'));
            System.assertEquals(1,((List<Map<String,Object>>)DTO_ConnectionController.managedTargets((Id)first.get('nextCursor')).get('items')).size());
            System.assertEquals(null,rows[0].get('organizationId'));
            try{DTO_ConnectionController.managedTargets(UserInfo.getUserId());System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Cursor'));}
            try{DTO_ConnectionController.probeManagedTarget(fixtures[0].Id);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('organização'));}
            try{DTO_ConnectionController.saveManagedTarget(null,'',null,'bad',true,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('nome'));}
        }
    }
    @IsTest static void validatesInputAndExecutionEligibility(){
        Id orgId=Id.valueOf(Flosum__Organisation__c.SObjectType.getDescribe().getKeyPrefix()+'000000000001');
        DTO_ConnectionController.validateTargetInput('Test',orgId,'DTO_Test',true);
        try{DTO_ConnectionController.validateTargetInput('Test',UserInfo.getUserId(),'DTO_Test',true);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('organização'));}
        try{DTO_ConnectionController.validateTargetInput('Test',orgId,'Bad/path',true);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Credential'));}
        try{DTO_ConnectionController.validateTargetInput('Test',orgId,'DTO_Test',null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('ativo'));}
        Map<String,Object> prod=DTO_ConnectionController.probeResult('não sandbox',true);
        System.assertEquals(true,prod.get('executionEligible'));System.assertEquals(true,prod.get('production'));
        System.assertEquals(false,DTO_ConnectionController.probeResult('não sandbox',false).get('executionEligible'));
        System.assertEquals(false,DTO_ConnectionController.probeResult('sandbox',true).get('production'));
        System.assertEquals(false,DTO_ConnectionController.probeResult('Developer Edition',true).get('production'));
        System.assertEquals(false,DTO_ConnectionController.executionKindEligible(null));
        System.assertEquals(false,DTO_ConnectionController.executionKindEligible('unknown'));
        System.assertEquals(false,DTO_ConnectionController.probeResult('sandbox',false).get('executionEligible'));
        System.assertEquals(true,DTO_ConnectionController.probeResult('Developer Edition',true).get('executionEligible'));
    }
    private static Flosum__Organisation__c visibleOrganization(){
        // Sandbox fixture only: read a visible managed record, never write it.
        List<Flosum__Organisation__c> orgs=[SELECT Id,Name,Flosum__Organisation_ID__c FROM Flosum__Organisation__c
            WHERE Flosum__Organisation_ID__c!=null WITH USER_MODE ORDER BY Id LIMIT 200];
        for(Flosum__Organisation__c candidate:orgs){
            try{DTO_TestRunner.canonicalOrg(candidate.Flosum__Organisation_ID__c);return candidate;}catch(Exception ignored){}
        }
        System.assert(false,'I6_REQUIRES_VISIBLE_FLOSUM_ORG');return null;
    }
    @IsTest(SeeAllData=true) static void searchesVisibleFlosumOrganization(){
        System.runAs(adminActor()){
            Flosum__Organisation__c org=visibleOrganization();
            System.assertNotEquals(null,DTO_ConnectionController.searchManagedOrganizations(org.Name));
        }
    }
    @IsTest(SeeAllData=true) static void createsManagedTargetWithNativePermissions(){
        System.runAs(adminActor()){
            Flosum__Organisation__c org=visibleOrganization();
            Id id=DTO_ConnectionController.saveManagedTarget(null,'DTO I6 fixture',org.Id,'DTO_Test',true,null);
            DTO_TestTarget__c t=[SELECT Id,Name,Enabled__c,Organization__c,NamedCredential__c FROM DTO_TestTarget__c WHERE Id=:id WITH USER_MODE];
            System.assertEquals('DTO I6 fixture',t.Name);System.assertEquals(true,t.Enabled__c);
            System.assertEquals(org.Id,t.Organization__c);System.assertEquals('DTO_Test',t.NamedCredential__c);
        }
    }
    @IsTest(SeeAllData=true) static void rejectsStaleManagedTargetVersion(){
        System.runAs(adminActor()){
            Flosum__Organisation__c org=visibleOrganization();
            DTO_TestTarget__c t=new DTO_TestTarget__c(Name='DTO I6 fixture',Organization__c=org.Id,Enabled__c=true,NamedCredential__c='DTO_Test');insert as system t;
            t=[SELECT Id,LastModifiedDate FROM DTO_TestTarget__c WHERE Id=:t.Id WITH USER_MODE];
            try{DTO_ConnectionController.saveManagedTarget(t.Id,'DTO I6 conflict',org.Id,'DTO_Test',false,t.LastModifiedDate.addSeconds(-5));System.assert(false);}
            catch(AuraHandledException e){System.assert(e.getMessage().contains('alterado'));}
        }
    }
    @IsTest(SeeAllData=true) static void updatesAndDisablesManagedTargetWithNativePermissions(){
        System.runAs(adminActor()){
            Flosum__Organisation__c org=visibleOrganization();
            DTO_TestTarget__c t=new DTO_TestTarget__c(Name='DTO I6 fixture',Organization__c=org.Id,Enabled__c=true,NamedCredential__c='DTO_Test');insert as system t;
            t=[SELECT Id,LastModifiedDate FROM DTO_TestTarget__c WHERE Id=:t.Id WITH USER_MODE];
            System.assertEquals(t.Id,DTO_ConnectionController.saveManagedTarget(t.Id,'DTO I6 updated',org.Id,'DTO_Test',false,t.LastModifiedDate));
            t=[SELECT Id,Name,Enabled__c FROM DTO_TestTarget__c WHERE Id=:t.Id WITH USER_MODE];
            System.assertEquals(false,t.Enabled__c);System.assertEquals('DTO I6 updated',t.Name);
            try{DTO_ConnectionController.testConnection(t.Id);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('inativo'));}
        }
    }
    @IsTest(SeeAllData=true) static void probesInactiveTargetWithoutAuthorizingExecution(){
        System.runAs(adminActor()){
            Flosum__Organisation__c org=visibleOrganization();
            DTO_TestTarget__c t=new DTO_TestTarget__c(Name='DTO I6 probe fixture',Organization__c=org.Id,Enabled__c=false,NamedCredential__c='DTO_Test');insert as system t;
            Test.startTest();
            RemoteMock mock=new RemoteMock(org.Flosum__Organisation_ID__c,200,true);Test.setMock(HttpCalloutMock.class,mock);
            Map<String,Object> result=DTO_ConnectionController.probeManagedTarget(t.Id);
            System.assertEquals(true,result.get('connected'));System.assertEquals(false,result.get('executionEligible'));System.assertEquals(2,mock.calls);
            mock=new RemoteMock(org.Flosum__Organisation_ID__c,403,true);Test.setMock(HttpCalloutMock.class,mock);
            try{DTO_ConnectionController.probeManagedTarget(t.Id);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('403'));}
            Test.stopTest();
        }
    }
    @IsTest(SeeAllData=true) static void activeProductionTargetReturnsStructuredWarning(){
        System.runAs(adminActor()){
            Flosum__Organisation__c org=visibleOrganization();
            DTO_TestTarget__c t=new DTO_TestTarget__c(Name='DTO production probe fixture',Organization__c=org.Id,Enabled__c=true,NamedCredential__c='DTO_Test');insert as system t;
            Test.startTest();
            RemoteMock mock=new RemoteMock(org.Flosum__Organisation_ID__c,200,false);
            mock.edition='Enterprise Edition';Test.setMock(HttpCalloutMock.class,mock);
            Map<String,Object> result=DTO_ConnectionController.activeTargetProbe(t.Id);
            System.assertEquals(true,result.get('connected'));System.assertEquals(true,result.get('executionEligible'));
            System.assertEquals(true,result.get('production'));System.assert(((String)result.get('message')).contains('Atenção'));
            System.assertEquals(3,mock.calls);
            Test.stopTest();
        }
    }
    @IsTest static void operatorCannotMutateAndNoDtoCannotRead(){
        Profile profile=[SELECT Id FROM Profile WHERE UserLicense.Name='Salesforce' AND PermissionsModifyAllData=false AND PermissionsViewAllData=false WITH SYSTEM_MODE ORDER BY Name LIMIT 1];
        String unique=EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        User actor=new User(Alias='dtoop',LastName='DTO I6 operator',Email='dto.i6@example.invalid',Username='dto.i6.'+unique+'@example.invalid',
            ProfileId=profile.Id,TimeZoneSidKey='America/Sao_Paulo',LocaleSidKey='en_US',EmailEncodingKey='UTF-8',LanguageLocaleKey='en_US',IsActive=true);
        insert as system actor;
        System.runAs(actor){
            try{DTO_ConnectionController.managedTargets(null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('permissão'));}
        }
        PermissionSet ps=[SELECT Id FROM PermissionSet WHERE Name='DTO_Test_Operator' WITH SYSTEM_MODE LIMIT 1];
        insert as system new PermissionSetAssignment(AssigneeId=actor.Id,PermissionSetId=ps.Id);
        System.runAs(actor){
            System.assertEquals(false,DTO_ConnectionController.managementCapabilities().get('admin'));
            try{DTO_ConnectionController.saveManagedTarget(null,'Fixture',null,'DTO_Test',true,null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Admin'));}
            try{DTO_ConnectionController.searchManagedOrganizations(null);System.assert(false);}catch(AuraHandledException e){System.assert(e.getMessage().contains('Admin'));}
            try{DTO_CoverageArchive.setRetentionForBranch(null,null,90);System.assert(false);}catch(Exception e){System.assert(e.getMessage().contains('Admin'));}
        }
    }
}
