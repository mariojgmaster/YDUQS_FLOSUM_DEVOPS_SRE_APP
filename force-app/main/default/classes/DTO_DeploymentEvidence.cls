public with sharing class DTO_DeploymentEvidence {
    private static AuraHandledException error(String message){
        AuraHandledException e=new AuraHandledException(message);e.setMessage(message);return e;
    }
    private static final String LOG_COLUMNS='Id, Name, Flosum__Branch__c, Flosum__Organisation__c, Flosum__Process_Type__c, Flosum__Status__c, Flosum__Job_Completed__c, Flosum__Succeed__c, Flosum__Is_Error__c, Flosum__Start_Date__c, Flosum__Completed_Date__c, Flosum__Async_Request_Id__c, Flosum__Parent_Log__c';
    @TestVisible private static Id mappedOrganization(DTO_TestExecution__c pre,DTO_TestExecution__c post,DTO_TestTarget__c target){
        if(target==null||target.Organization__r==null||target.Organization__c==null||
            target.Id!=pre.Target__c||target.Id!=post.Target__c||
            DTO_TestRunner.canonicalOrg(target.Organization__r.Flosum__Organisation_ID__c)!=pre.OrgIdSnapshot__c||
            pre.OrgIdSnapshot__c!=post.OrgIdSnapshot__c)throw error('Identidade histórica do target não confirmada.');
        return target.Organization__c;
    }
    @TestVisible private static Id organization(DTO_TestExecution__c pre,DTO_TestExecution__c post){
        List<DTO_TestTarget__c> targets=[SELECT Id,Organization__c,Organization__r.Flosum__Organisation_ID__c
            FROM DTO_TestTarget__c WHERE Id=:pre.Target__c WITH USER_MODE];
        if(targets.size()!=1)throw error('Target histórico indisponível.');
        return mappedOrganization(pre,post,targets[0]);
    }
    @TestVisible private static Boolean eligible(Flosum__Metadata_Log__c log,Id branchId,Id orgId,Datetime fromTime,Datetime toTime){
        return log.Flosum__Branch__c==branchId && branchId!=null && log.Flosum__Organisation__c==orgId && orgId!=null &&
            log.Flosum__Process_Type__c=='Deployment' && log.Flosum__Status__c=='Completed' &&
            log.Flosum__Job_Completed__c==true && log.Flosum__Succeed__c==true && log.Flosum__Is_Error__c!=true &&
            log.Flosum__Parent_Log__c==null && !String.isBlank(log.Flosum__Async_Request_Id__c) &&
            log.Flosum__Start_Date__c!=null && log.Flosum__Completed_Date__c!=null &&
            log.Flosum__Start_Date__c>=fromTime && log.Flosum__Completed_Date__c>=log.Flosum__Start_Date__c &&
            log.Flosum__Completed_Date__c<=toTime;
    }
    @TestVisible private static Map<String,Object> describeLog(Flosum__Metadata_Log__c log){
        return new Map<String,Object>{'id'=>log.Id,'name'=>log.Name,'startedAt'=>log.Flosum__Start_Date__c,
            'completedAt'=>log.Flosum__Completed_Date__c,'status'=>log.Flosum__Status__c};
    }
    @TestVisible private static List<Flosum__Metadata_Log__c> windowLogs(Id orgId,Datetime fromTime,Datetime toTime){
        return Database.queryWithBinds('SELECT '+LOG_COLUMNS+' FROM Flosum__Metadata_Log__c WHERE Flosum__Organisation__c = :orgId AND Flosum__Process_Type__c = \'Deployment\' AND ((Flosum__Start_Date__c <= :toTime AND (Flosum__Completed_Date__c >= :fromTime OR Flosum__Completed_Date__c = null)) OR (Flosum__Start_Date__c = null AND Flosum__Completed_Date__c >= :fromTime AND Flosum__Completed_Date__c <= :toTime) OR (Flosum__Start_Date__c = null AND Flosum__Completed_Date__c = null AND CreatedDate >= :fromTime AND CreatedDate <= :toTime)) ORDER BY CreatedDate DESC LIMIT 201',
            new Map<String,Object>{'orgId'=>orgId,'fromTime'=>fromTime,'toTime'=>toTime},AccessLevel.USER_MODE);
    }
    @TestVisible private static Map<String,Object> analyzeWindow(List<Flosum__Metadata_Log__c> logs,Id branchId,Id orgId,Datetime fromTime,Datetime toTime){
        List<Map<String,Object>> candidates=new List<Map<String,Object>>();
        Set<String> jobs=new Set<String>();
        Integer unconfirmed=0;
        for(Flosum__Metadata_Log__c log:logs){
            if(log.Flosum__Parent_Log__c!=null)continue;
            if(String.isBlank(log.Flosum__Async_Request_Id__c)){unconfirmed++;continue;}
            jobs.add(log.Flosum__Async_Request_Id__c);
            if(eligible(log,branchId,orgId,fromTime,toTime))candidates.add(describeLog(log));
        }
        return new Map<String,Object>{'candidates'=>candidates,'observedJobs'=>jobs.size(),
            'unconfirmedLogs'=>unconfirmed,'truncated'=>logs.size()>200,
            'ambiguous'=>jobs.size()!=1||unconfirmed>0||logs.size()>200||candidates.size()!=1};
    }
    public static Map<String,Object> candidates(DTO_TestExecution__c pre,DTO_TestExecution__c post){
        Id orgId=organization(pre,post);
        return candidateResult(pre,post,orgId,windowLogs(orgId,pre.CompletedAt__c,post.CreatedDate));
    }
    @TestVisible private static Map<String,Object> candidateResult(DTO_TestExecution__c pre,DTO_TestExecution__c post,Id orgId,List<Flosum__Metadata_Log__c> logs){
        Map<String,Object> result=analyzeWindow(logs,
            pre.Branch__c,orgId,pre.CompletedAt__c,post.CreatedDate);
        Map<String,Object> saved=savedEvidence(pre,post);
        if(saved!=null&&saved.get('otherPair')!=true){
            Boolean visible=false;
            for(Flosum__Metadata_Log__c log:logs){
                if(String.valueOf(log.Id)==String.valueOf(saved.get('id'))&&eligible(log,pre.Branch__c,orgId,pre.CompletedAt__c,post.CreatedDate)){
                    visible=true;break;
                }
            }
            if(!visible)saved=new Map<String,Object>{'unavailable'=>true};
        }
        result.put('saved',saved);
        return result;
    }
    @TestVisible private static Map<String,Object> savedEvidence(DTO_TestExecution__c pre,DTO_TestExecution__c post){
        if(String.isBlank(post.DeploymentEvidence__c))return null;
        Map<String,Object> evidence=(Map<String,Object>)JSON.deserializeUntyped(post.DeploymentEvidence__c);
        if((String)evidence.get('preId')!=String.valueOf(pre.Id))return new Map<String,Object>{'otherPair'=>true};
        return evidence;
    }
    @TestVisible private static Map<String,Object> buildEvidence(DTO_TestExecution__c pre,DTO_TestExecution__c post,Flosum__Metadata_Log__c log,Id orgId,Boolean ambiguous){
        if(!eligible(log,pre.Branch__c,orgId,pre.CompletedAt__c,post.CreatedDate))
            throw error('Deployment incompatível com a Branch, target ou janela.');
        Map<String,Object> evidence=describeLog(log);
        evidence.put('preId',String.valueOf(pre.Id));evidence.put('postId',String.valueOf(post.Id));
        evidence.put('associatedAt',System.now());evidence.put('ambiguous',ambiguous);
        return evidence;
    }
    @TestVisible private static Map<String,Object> persist(DTO_TestExecution__c pre,DTO_TestExecution__c post,Map<String,Object> evidence){
        Id actor=UserInfo.getUserId();
        List<DTO_TestExecution__c> rows=[SELECT Id,DeploymentEvidence__c FROM DTO_TestExecution__c
            WHERE Id=:post.Id AND OwnerId=:actor WITH SYSTEM_MODE FOR UPDATE];
        if(rows.size()!=1)throw error('Execução Post indisponível.');
        post.DeploymentEvidence__c=rows[0].DeploymentEvidence__c;
        Map<String,Object> prior=savedEvidence(pre,post);
        if(prior!=null){
            if(prior.get('otherPair')==true||String.valueOf(prior.get('id'))!=String.valueOf(evidence.get('id')))
                throw error('A execução Post já possui vínculo histórico. Não é permitido sobrescrevê-lo.');
            return prior;
        }
        DTO_TestExecution__c patch=new DTO_TestExecution__c(Id=post.Id,DeploymentEvidence__c=JSON.serialize(evidence));
        update as system patch;
        return evidence;
    }
    public static Map<String,Object> associate(DTO_TestExecution__c pre,DTO_TestExecution__c post,Id logId){
        if(logId==null||logId.getSObjectType()!=Flosum__Metadata_Log__c.SObjectType)throw error('Selecione um Metadata Log válido.');
        Id orgId=organization(pre,post);
        List<Flosum__Metadata_Log__c> logs=windowLogs(orgId,pre.CompletedAt__c,post.CreatedDate);
        return associateFromLogs(pre,post,logId,orgId,logs);
    }
    @TestVisible private static Map<String,Object> associateFromLogs(DTO_TestExecution__c pre,DTO_TestExecution__c post,Id logId,Id orgId,List<Flosum__Metadata_Log__c> logs){
        Map<String,Object> result=analyzeWindow(logs,pre.Branch__c,orgId,pre.CompletedAt__c,post.CreatedDate);
        if(result.get('truncated')==true)throw error('Janela contém muitos logs. Associação não confirmada.');
        for(Flosum__Metadata_Log__c log:logs){
            if(log.Id==logId)return persist(pre,post,buildEvidence(pre,post,log,orgId,result.get('ambiguous')==true));
        }
        throw error('Metadata Log indisponível na janela.');
    }
}
