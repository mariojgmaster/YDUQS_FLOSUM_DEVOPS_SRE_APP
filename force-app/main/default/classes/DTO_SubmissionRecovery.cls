/** Read-only remote discovery and owner-confirmed attachment; never submits tests.
 * Elevated visibility is used only for the global duplicate check, not to expose records.
 */
public without sharing class DTO_SubmissionRecovery {
    private static final String API='/services/data/v67.0';
    private static final Integer MAX_CANDIDATES=10;
    public class RecoveryException extends Exception {}
    private static RecoveryException fail(String message){return new RecoveryException(message);}
    private static Boolean validUser(String value){
        return !String.isBlank(value)&&Pattern.compile('005[A-Za-z0-9]{12}([A-Za-z0-9]{3})?').matcher(value).matches();
    }
    private static Boolean sameId(String a,String b){
        if(String.isBlank(a)||String.isBlank(b))return false;
        try{return Id.valueOf(a)==Id.valueOf(b);}catch(Exception e){return false;}
    }
    private static HttpResponse read(String credential,String path,Integer timeout){
        if(!DTO_TestRunner.validCredential(credential))throw fail('Named Credential inválida.');
        HttpRequest req=new HttpRequest();
        req.setEndpoint('callout:'+credential+path);req.setMethod('GET');req.setTimeout(timeout);
        return new Http().send(req);
    }
    // Version resource includes an identity URL with org/user IDs; never follow
    // that URL or store the URL/token. A missing identity does not block normal POST.
    public static String tryPrincipal(String credential,String orgId){
        try{
            HttpResponse response=read(credential,API+'/',3000);
            if(response.getStatusCode()!=200)return null;
            Map<String,Object> body=(Map<String,Object>)JSON.deserializeUntyped(response.getBody());
            return principalFromIdentity((String)body.get('identity'),orgId);
        }catch(Exception ignored){return null;}
    }
    @TestVisible private static String principalFromIdentity(String value,String orgId){
        if(String.isBlank(value))return null;
        Matcher m=Pattern.compile('^https://[^/]+/id/(00D[A-Za-z0-9]{12}([A-Za-z0-9]{3})?)/(005[A-Za-z0-9]{12}([A-Za-z0-9]{3})?)/?$').matcher(value);
        if(!m.matches()||!sameId(m.group(1),orgId))return null;
        return String.valueOf(Id.valueOf(m.group(3)));
    }
    @TestVisible private static String recoveryPrincipal(DTO_TestExecution__c run){
        String principal=tryPrincipal(run.CredentialSnapshot__c,run.OrgIdSnapshot__c);
        if(principal==null){
            // Optional OAuth identity endpoint; only IDs are used. No scope
            // change is required for successful normal execution.
            try{
                HttpResponse response=read(run.CredentialSnapshot__c,'/services/oauth2/userinfo',5000);
                if(response.getStatusCode()==200){
                    Map<String,Object> body=(Map<String,Object>)JSON.deserializeUntyped(response.getBody());
                    String actor=(String)body.get('user_id');
                    if(validUser(actor)&&sameId((String)body.get('organization_id'),run.OrgIdSnapshot__c))
                        principal=String.valueOf(Id.valueOf(actor));
                }
            }catch(Exception ignored){}
        }
        if(!validUser(principal))throw fail('Não foi possível confirmar o usuário de integração do target. A vinculação está bloqueada.');
        String submitted=(String)DTO_Recovery.control(run).get('submissionPrincipal');
        if(submitted!=null&&!sameId(submitted,principal))throw fail('O usuário de integração mudou desde a solicitação. Vinculação bloqueada.');
        return principal;
    }
    private static DTO_TestExecution__c load(Id branchId,Id executionId,Boolean lockRow){
        DTO_AccessPolicy.requireExecution(branchId,executionId,true);
        Id actor=UserInfo.getUserId();
        String q='SELECT Id,Branch__c,OwnerId,Target__c,State__c,RemoteJobId__c,RunResultId__c,ActiveKey__c,'+
            'MonitorJobId__c,MonitorData__c,OrgIdSnapshot__c,CredentialSnapshot__c,CreatedDate,LastModifiedDate,TestLevel__c,ClassName__c,PollCount__c,Message__c,CompletedAt__c'+
            ' FROM DTO_TestExecution__c WHERE Id=:executionId AND Branch__c=:branchId AND OwnerId=:actor';
        if(lockRow)q+=' FOR UPDATE';
        List<DTO_TestExecution__c> rows=Database.query(q,AccessLevel.SYSTEM_MODE);
        if(rows.size()!=1)throw fail('Execução indisponível.');
        DTO_TestExecution__c run=rows[0];
        if(run.State__c!='UnknownSubmission'||!String.isBlank(run.RemoteJobId__c)||!String.isBlank(run.RunResultId__c)||
            !sameId(run.ActiveKey__c,run.OrgIdSnapshot__c)||DTO_Recovery.jobActive(run.MonitorJobId__c))
            throw fail('Somente uma submissão não confirmada, sem monitor ativo e com bloqueio preservado pode ser recuperada.');
        return run;
    }
    private static void verifyTarget(DTO_TestExecution__c run){
        List<DTO_TestTarget__c> targets=[
            SELECT NamedCredential__c,Organization__r.Flosum__Organisation_ID__c FROM DTO_TestTarget__c
            WHERE Id=:run.Target__c AND Enabled__c=true WITH USER_MODE LIMIT 1
        ];
        if(targets.size()!=1||targets[0].Organization__r==null||targets[0].NamedCredential__c!=run.CredentialSnapshot__c||
            !sameId(targets[0].Organization__r.Flosum__Organisation_ID__c,run.OrgIdSnapshot__c))
            throw fail('Configuração do target alterada ou desativada.');
    }
    private static String verifyRemote(DTO_TestExecution__c run){
        verifyTarget(run);
        String kind=DTO_ConnectionController.verifiedOrgKind(run.CredentialSnapshot__c,run.OrgIdSnapshot__c);
        if(!DTO_ConnectionController.executionKindEligible(kind))throw fail('Tipo de target não autorizado.');
        return recoveryPrincipal(run);
    }
    @TestVisible private static Datetime parseTime(Object raw){
        try{return raw==null?null:(Datetime)JSON.deserialize(JSON.serialize(raw),Datetime.class);}
        catch(Exception e){return null;}
    }
    @TestVisible private static List<Datetime> window(DTO_TestExecution__c run){
        Datetime started=parseTime(DTO_Recovery.control(run).get('submissionStartedAt'));
        if(started!=null)return new List<Datetime>{started.addSeconds(-5),started.addSeconds(120)};
        // Legacy and interrupted workers lack a persisted exact POST timestamp.
        // The bounded window is only a candidate search, never proof of identity.
        Datetime earliest=run.CreatedDate,latest=run.LastModifiedDate;
        if(earliest==null)throw fail('Horário da solicitação indisponível.');
        Datetime windowEnd=earliest.addMinutes(3);
        if(latest!=null&&latest.addMinutes(2)>windowEnd)windowEnd=latest.addMinutes(2);
        if(windowEnd>earliest.addMinutes(30))windowEnd=earliest.addMinutes(30);
        return new List<Datetime>{earliest.addSeconds(-5),windowEnd};
    }
    private static String literal(Datetime dt){return dt.formatGMT('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');}
    private static List<Object> query(DTO_TestExecution__c run,String path,String soql,Integer maxRows){
        HttpResponse response=read(run.CredentialSnapshot__c,API+path+'?q='+EncodingUtil.urlEncode(soql,'UTF-8'),10000);
        if(response.getStatusCode()!=200)throw fail('Consulta de recuperação indisponível (HTTP '+response.getStatusCode()+').');
        Map<String,Object> body=(Map<String,Object>)JSON.deserializeUntyped(response.getBody());
        List<Object> rows=(List<Object>)body.get('records');
        if(rows==null||rows.size()>maxRows||body.get('done')!=true)throw fail('Resposta de recuperação incompleta. Tente novamente.');
        return rows;
    }
    private static String jobsQuery(String principal,List<Datetime> range,String job){
        String q='SELECT Id,JobType,CreatedById,CreatedDate,Status FROM AsyncApexJob WHERE JobType = \'TestRequest\''+
            ' AND CreatedById = \''+principal+'\' AND CreatedDate >= '+literal(range[0])+' AND CreatedDate <= '+literal(range[1]);
        if(job!=null)q+=' AND Id = \''+job+'\'';
        return q+' ORDER BY CreatedDate ASC,Id ASC LIMIT '+(job==null?String.valueOf(MAX_CANDIDATES+1):'2');
    }
    @TestVisible private static Boolean matchesJob(Map<String,Object> row,String principal,List<Datetime> range,String expectedJob){
        String job=(String)row.get('Id');
        Datetime created=parseTime(row.get('CreatedDate'));
        return DTO_TestRunner.validRemoteJob(job)&&row.get('JobType')=='TestRequest'&&sameId((String)row.get('CreatedById'),principal)&&
            created!=null&&created>=range[0]&&created<=range[1]&&(expectedJob==null||sameId(job,expectedJob));
    }
    private static Set<String> variants(String raw){
        String normalized=String.valueOf(Id.valueOf(raw));
        return new Set<String>{normalized,normalized.substring(0,15)};
    }
    @TestVisible private static Boolean alreadyLinked(Id executionId,String orgId,String job){
        Set<String> orgIds=variants(orgId),jobIds=variants(job);
        return ![SELECT Id FROM DTO_TestExecution__c WHERE Id!=:executionId
            AND OrgIdSnapshot__c IN :orgIds AND RemoteJobId__c IN :jobIds WITH SYSTEM_MODE LIMIT 1].isEmpty();
    }
    public static Map<String,Object> candidates(Id branchId,Id executionId){
        DTO_TestExecution__c run=load(branchId,executionId,false);
        String principal=verifyRemote(run);
        Map<String,Object> result=candidatesForVerified(run,principal);
        DTO_AccessPolicy.requireExecution(branchId,executionId,true);
        return result;
    }
    @TestVisible private static Map<String,Object> candidatesForVerified(DTO_TestExecution__c run,String principal){
        List<Datetime> range=window(run);
        List<Object> rows=query(run,'/query',jobsQuery(principal,range,null),MAX_CANDIDATES+1);
        List<Object> candidates=new List<Object>();
        for(Object item:rows){
            Map<String,Object> row=(Map<String,Object>)item;
            if(!matchesJob(row,principal,range,null))throw fail('Identidade de candidato divergente.');
            if(candidates.size()>=MAX_CANDIDATES)break;
            String job=String.valueOf(Id.valueOf((String)row.get('Id')));
            if(alreadyLinked(run.Id,run.OrgIdSnapshot__c,job))continue;
            candidates.add(new Map<String,Object>{'jobId'=>job,'createdAt'=>row.get('CreatedDate'),'status'=>row.get('Status')});
        }
        return new Map<String,Object>{'candidates'=>candidates,'truncated'=>rows.size()>MAX_CANDIDATES,
            'legacy'=>DTO_Recovery.control(run).get('submissionStartedAt')==null};
    }
    @TestVisible private static void validateQueueScope(DTO_TestExecution__c run,List<Object> rows,String job){
        if(rows.isEmpty())throw fail('A fila Apex ainda não está disponível. Tente novamente.');
        Boolean single=run.TestLevel__c!='RunLocalTests'&&!String.isBlank(run.ClassName__c);
        if(!single&&run.TestLevel__c!='RunLocalTests')throw fail('Escopo local não reconhecido.');
        if(single&&rows.size()!=1)throw fail('O job contém mais de uma classe; escopo divergente.');
        Map<String,Object> row=(Map<String,Object>)rows[0];
        Map<String,Object> cls=(Map<String,Object>)row.get('ApexClass');
        if(!sameId((String)row.get('ParentJobId'),job)||cls==null||String.isBlank((String)cls.get('Name')))
            throw fail('A fila não comprova um teste Apex do job informado.');
        if(single){
            String namespaceName=(String)cls.get('NamespacePrefix');
            String name=(String)cls.get('Name');
            String qualified=String.isBlank(namespaceName)?name:namespaceName+'.'+name;
            if(!qualified.equalsIgnoreCase(run.ClassName__c))throw fail('Classe Apex divergente do escopo solicitado.');
        }
    }
    @TestVisible private static String verifiedResultId(DTO_TestExecution__c run,String principal,List<Datetime> range,String job){
        List<Object> jobs=query(run,'/query',jobsQuery(principal,range,job),2);
        if(jobs.size()!=1||!matchesJob((Map<String,Object>)jobs[0],principal,range,job))
            throw fail('Job não encontrado na janela da solicitação e no usuário de integração.');
        List<Object> items=query(run,'/tooling/query',
            'SELECT Id,ParentJobId,ApexClass.Name,ApexClass.NamespacePrefix FROM ApexTestQueueItem WHERE ParentJobId = \''+job+'\' ORDER BY Id LIMIT '+(run.TestLevel__c=='RunLocalTests'?'1':'2'),2);
        validateQueueScope(run,items,job);
        List<Object> summaries=query(run,'/tooling/query','SELECT Id,AsyncApexJobId FROM ApexTestRunResult WHERE AsyncApexJobId = \''+job+'\' LIMIT 2',2);
        String resultId;
        if(summaries.size()>1)throw fail('Resumo remoto ambíguo.');
        if(summaries.size()==1){
            Map<String,Object> summary=(Map<String,Object>)summaries[0];
            resultId=(String)summary.get('Id');
            if(!DTO_ExecutionController.safeRemoteId(resultId)||!sameId((String)summary.get('AsyncApexJobId'),job))throw fail('Identidade do resumo divergente.');
        }
        return resultId;
    }
    public static Boolean attach(Id branchId,Id executionId,String remoteJobId,Boolean confirmed){
        if(confirmed!=true||!DTO_TestRunner.validRemoteJob(remoteJobId))throw fail('Confirme um Job ID válido.');
        String job=String.valueOf(Id.valueOf(remoteJobId));
        DTO_TestExecution__c snapshot=load(branchId,executionId,false);
        String principal=verifyRemote(snapshot);
        List<Datetime> range=window(snapshot);
        String resultId=verifiedResultId(snapshot,principal,range,job);
        // All remote reads precede DML. Lock and revalidate authorization/state
        // and target snapshot so concurrent clicks cannot attach twice.
        DTO_TestExecution__c current=load(branchId,executionId,true);
        verifyTarget(current);
        if(current.Target__c!=snapshot.Target__c||current.OrgIdSnapshot__c!=snapshot.OrgIdSnapshot__c||
            current.CredentialSnapshot__c!=snapshot.CredentialSnapshot__c||current.TestLevel__c!=snapshot.TestLevel__c||
            current.ClassName__c!=snapshot.ClassName__c||current.MonitorData__c!=snapshot.MonitorData__c)
            throw fail('A solicitação mudou. Atualize e tente novamente.');
        return persistAttachment(current,principal,job,resultId);
    }
    @TestVisible private static Boolean persistAttachment(DTO_TestExecution__c current,String principal,String job,String resultId){
        if(alreadyLinked(current.Id,current.OrgIdSnapshot__c,job))throw fail('Job já associado a outra execução DTO.');
        Map<String,Object> data=DTO_Recovery.control(current);
        data.put('submissionRecovery','OwnerConfirmed');data.put('recoveredJobAt',System.now());
        data.put('recoveryPrincipal',principal);data.put('recoveries',0);data.put('consecutiveErrors',0);
        DTO_Recovery.saveControl(current,data);
        current.RemoteJobId__c=job;current.RunResultId__c=resultId;current.State__c='Queued';
        current.PollCount__c=0;current.CompletedAt__c=null;current.Message__c='Job existente vinculado; monitoramento retomado.';
        update as system current;
        DTO_Recovery.enqueue(current,0);
        DTO_Recovery.ensureWatchdog();
        return true;
    }
}
