import {LightningElement,api} from 'lwc';
import {NavigationMixin} from 'lightning/navigation';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import userId from '@salesforce/user/Id';
import branchCapabilities from '@salesforce/apex/DTO_ExecutionController.branchCapabilities';
import branchTargets from '@salesforce/apex/DTO_ExecutionController.branchTargets';
import branchProbe from '@salesforce/apex/DTO_ExecutionController.branchProbe';
import branchPanelState from '@salesforce/apex/DTO_ExecutionController.branchPanelState';
import branchLiveProgress from '@salesforce/apex/DTO_ExecutionController.branchLiveProgress';
import startExecution from '@salesforce/apex/DTO_ExecutionController.startExecution';
import resumeMonitoring from '@salesforce/apex/DTO_ExecutionController.resumeMonitoring';
import recoverExecution from '@salesforce/apex/DTO_ExecutionController.recoverExecution';
import requestAbort from '@salesforce/apex/DTO_ExecutionController.requestAbort';

const PENDING=new Set(['Requested','Queued','Running','MonitoringPaused','UnknownSubmission']);
const TERMINAL=new Set(['Passed','Failed','Aborted','CompletedUnverified','OperationalError']);
const STATE_LABELS={Requested:'Solicitada',Queued:'Queued',Running:'Running',MonitoringPaused:'Paused',UnknownSubmission:'Inconclusivo',Passed:'Passed',Failed:'Failed',Aborted:'Interrompida',CompletedUnverified:'Inconclusivo',OperationalError:'Erro operacional'};
const ARCHIVE_ISSUES=new Set(['Incomplete','Paused','Failed','Unavailable']);
const formatCount=n=>n===null?'—':n.toLocaleString('pt-BR');
const marker=(state)=>({done:'✓',failed:'×',wait:'○',skip:'–',paused:'!',running:''})[state];
const makeStep=(key,title,state,description,progress=null)=>({key,title,state,description,markClass:'mark '+state,mark:marker(state),spinning:state==='running',hasProgress:progress!==null,percent:progress??0,progressClass:'progress '+state,progressStyle:'width:'+(progress??0)+'%'});
const ARCHIVE_LABELS={NotArchived:'Não iniciado',Collecting:'Coletando',Complete:'Manifesto completo',Incomplete:'Incompleto',Paused:'Pausado',Failed:'Falha',Unavailable:'Indisponível'};
const ACTIVE_POLL=5000;
const LARGE_RUN=500;
const adaptivePoll=(total,done)=>{
    if(total===null||done===null||total<=0||done>total)return ACTIVE_POLL;
    const remaining=total-done;
    if(remaining<=5)return 1000;
    if(total<LARGE_RUN)return ACTIVE_POLL;
    if(remaining<=50)return 3000;
    if(done/total>0.9)return ACTIVE_POLL;
    return done/total>0.7?10000:20000;
};
const REQUEST_POLL=2000;
const IDLE_POLL=15000;
const REMOTE_TERMINAL=new Set(['Completed','Failed','Aborted']);
const LIVE_STATES=new Set(['Queued','Running']);
const formatDuration=ms=>{const n=Math.max(0,Math.floor(ms/1000)),h=Math.floor(n/3600),m=Math.floor(n/60)%60,s=n%60;return n===0?(ms>0?' < 1s':'0s').trim():[h?h+'h':'',m?m+'m':'',s+'s'].filter(Boolean).join(' ');};
const STORAGE_PREFIX='dto.branch.dismissed.v1';
const safeCount=v=>v!==null&&v!==undefined&&Number.isInteger(Number(v))&&Number(v)>=0?Number(v):null;

export default class DtoConnectionPanel extends NavigationMixin(LightningElement) {
    _recordId;connected=false;generation=0;probeGeneration=0;stateGeneration=0;timer;
    authorized=false;fullOptions=false;expanded=false;runOpen=false;stepsOpen=false;loadingTargets=false;options=[];selected='';
    phase='Standalone';mode='RunSpecifiedTests';className='';coverage=false;confirmed=false;
    probeState='idle';probeMessage='';submitting=false;loadingState=false;error='';targetError='';run;pendingCount=0;live;liveUnavailable=false;timingAttemptKey;liveGeneration=0;
    preferredId;dismissedId;storageWarning=false;historyHref;detailsHref;uncertainSubmission=false;
    abortConfirm=false;abortInFlight=false;abortSentId;lastTerminalRead=0;lastRecoveryId;lastRecoveryAt=0;
    phases=[{label:'Pre-Deployment',value:'Pre-Deployment'},{label:'Post-Deployment',value:'Post-Deployment'},{label:'Standalone',value:'Standalone'}];
    modes=[{label:'Uma classe Apex',value:'RunSpecifiedTests'},{label:'Todos os testes locais (RunLocalTests)',value:'RunLocalTests'}];
    @api get recordId(){return this._recordId;}
    set recordId(value){if(value===this._recordId)return;this._recordId=value;if(this.connected)this.initialize();}
    connectedCallback(){this.connected=true;this.initialize();}
    disconnectedCallback(){this.connected=false;this.generation++;this.probeGeneration++;this.stateGeneration++;this.stopTimer();}
    stopTimer(){if(this.timer){clearTimeout(this.timer);this.timer=undefined;}}
    key(){return STORAGE_PREFIX+':'+userId+':'+this.recordId;}
    restoreMarker(){try{this.dismissedId=window.localStorage.getItem(this.key());}catch(e){this.storageWarning=true;}}
    persistMarker(){try{window.localStorage.setItem(this.key(),this.dismissedId);}catch(e){this.storageWarning=true;}}
    clearView(){
        this.stopTimer();this.authorized=false;this.fullOptions=false;this.expanded=false;this.runOpen=false;this.stepsOpen=false;this.loadingTargets=false;
        this.options=[];this.selected='';this.phase='Standalone';this.mode='RunSpecifiedTests';this.className='';this.coverage=false;this.confirmed=false;
        this.probeState='idle';this.probeMessage='';this.submitting=false;this.loadingState=false;this.error='';this.targetError='';
        this.run=undefined;this.live=undefined;this.liveUnavailable=false;this.timingAttemptKey=undefined;this.liveGeneration++;this.abortConfirm=false;this.abortInFlight=false;this.abortSentId=undefined;this.lastTerminalRead=0;this.lastRecoveryId=undefined;this.lastRecoveryAt=0;this.preferredId=undefined;this.pendingCount=0;this.historyHref=undefined;this.detailsHref=undefined;
        this.dismissedId=undefined;this.storageWarning=false;this.uncertainSubmission=false;
    }
    async initialize(){
        const g=++this.generation;this.probeGeneration++;this.stateGeneration++;this.clearView();
        const branchId=this.recordId;if(!hasDto||!branchId||!this.connected)return;
        this.restoreMarker();
        try{
            const cap=await branchCapabilities({branchId});
            if(g!==this.generation||!cap?.allowed)return;
            this.authorized=true;this.fullOptions=cap.fullOptions===true;
            this.generateHistoryUrl(g);await this.refreshState();
        }catch(e){if(g===this.generation)this.clearView();}
    }
    pageRef(executionId){
        const pageRef=executionId?{type:'standard__component',attributes:{componentName:'c__dtoExecutionWorkspace'},state:{c__branchId:this.recordId,c__executionId:executionId,c__returnBranch:this.recordId}}:
            {type:'standard__navItemPage',attributes:{apiName:'DTO_Executions'},state:{c__branch:this.recordId}};
        return {type:'standard__app',attributes:{appTarget:'c__DTO_DevOps_Test_Orchestrator',pageRef}};
    }
    async generateHistoryUrl(g){
        try{const href=await this[NavigationMixin.GenerateUrl](this.pageRef());if(g===this.generation)this.historyHref=href;}catch(e){/* Link remains unavailable. */}
    }
    async generateDetailsUrl(g,id){
        this.detailsHref=undefined;
        if(!id||(!TERMINAL.has(this.run?.state)&&!['MonitoringPaused','UnknownSubmission'].includes(this.run?.state))||this.run?.state==='OperationalError')return;
        try{const href=await this[NavigationMixin.GenerateUrl](this.pageRef(id));if(g===this.generation&&this.run?.id===id)this.detailsHref=href;}catch(e){/* Link remains unavailable. */}
    }
    async toggleExpanded(){
        if(!this.authorized||this.submitting)return;
        this.expanded=!this.expanded;
        if(this.expanded)this.runOpen=false;
        if(this.expanded&&!this.options.length&&!this.loadingTargets)await this.loadTargets();
    }
    openLastRun(){if(this.run){this.expanded=false;this.runOpen=true;this.stepsOpen=false;this.refreshState();}}
    toggleSteps(){this.stepsOpen=!this.stepsOpen;}
    async loadTargets(){
        if(!this.authorized||this.loadingTargets)return;
        const g=this.generation,branchId=this.recordId;this.loadingTargets=true;this.targetError='';
        try{
            const rows=await branchTargets({branchId});
            if(g!==this.generation)return;
            this.options=(rows||[]).map(r=>({label:r.Name,value:r.Id}));
            if(!this.options.length)this.targetError='Nenhum target ativo. Configure os Targets do DTO.';
        }catch(e){if(g===this.generation)this.handleError(e,'Não foi possível carregar os targets.');}
        finally{if(g===this.generation)this.loadingTargets=false;}
    }
    handleError(e,fallback){
        const msg=e?.body?.message||'';
        if(msg.includes('Branch indisponível')||msg.includes('Sem permissão')||msg.includes('DTO_ACCESS_DENIED')){
            this.generation++;this.stateGeneration++;this.probeGeneration++;this.clearView();return;
        }
        this.error=fallback;
    }
    changeTarget(event){this.selected=event.detail.value;this.confirmed=false;this.error='';this.uncertainSubmission=false;this.probe();}
    changePhase(event){this.phase=event.detail.value;this.confirmed=false;}
    changeMode(event){this.mode=event.detail.value;this.confirmed=false;}
    changeClass(event){this.className=event.target.value||'';}
    changeCoverage(event){this.coverage=event.target.checked;this.confirmed=false;}
    changeConfirm(event){this.confirmed=event.target.checked;}
    async probe(){
        const pg=++this.probeGeneration,g=this.generation,branchId=this.recordId,targetId=this.selected;
        this.probeState='idle';this.probeMessage='';
        if(!targetId||!this.authorized)return;
        this.probeState='checking';
        try{
            const result=await branchProbe({branchId,targetId});
            if(g!==this.generation||pg!==this.probeGeneration||targetId!==this.selected)return;
            this.probeState=result?.executable===true?(result?.production===true?'production':'ready'):'blocked';
            this.probeMessage=result?.executable===true?'Conexão validada. Identidade e Tooling API confirmadas.':'Target não autorizado para execução.';
        }catch(e){
            if(g!==this.generation||pg!==this.probeGeneration||targetId!==this.selected)return;
            this.probeState='failed';this.probeMessage='Conexão indisponível. Verifique o target e tente novamente.';
            this.handleError(e,'');
        }
    }
    get localMode(){return this.mode==='RunLocalTests';}
    get singleMode(){return !this.localMode;}
    get fullDisabled(){return !this.fullOptions||this.submitting;}
    get basicOnly(){return !this.fullOptions;}
    get controlDisabled(){return this.submitting||this.loadingTargets;}
    get expandLabel(){return this.expanded?'Recolher':'Executar testes';}
    get expandIcon(){return this.expanded?'utility:chevronup':'utility:chevrondown';}
    get probeChecking(){return this.probeState==='checking';}
    get probeReady(){return this.probeState==='ready'||this.probeState==='production';}
    get probeProduction(){return this.probeState==='production';}
    get probeProblem(){return this.probeState==='failed'||this.probeState==='blocked';}
    get targetEmpty(){return !this.options.length&&!this.loadingTargets;}
    get startDisabled(){return !this.authorized||this.submitting||this.uncertainSubmission||!this.selected||!this.probeReady||
        (this.localMode?(!this.fullOptions||!this.confirmed):!this.className.trim());}
    async submit(){
        if(this.startDisabled)return;
        const g=this.generation,branchId=this.recordId,targetId=this.selected;
        this.submitting=true;this.error='';this.uncertainSubmission=false;
        try{
            const id=await startExecution({branchId,targetId,testLevel:this.mode,className:this.localMode?null:this.className.trim(),
                phase:this.phase,collectCoverage:this.coverage,confirmed:this.confirmed});
            if(g!==this.generation)return;
            if(!id)throw new Error('missing execution id');
            this.preferredId=id;this.dismissedId=undefined;this.confirmed=false;this.probeState='idle';this.selected='';this.probeMessage='';
            this.expanded=false;this.runOpen=true;this.stepsOpen=false;this.run=undefined;this.live=undefined;this.liveUnavailable=false;this.timingAttemptKey=undefined;this.liveGeneration++;this.detailsHref=undefined;
            this.stateGeneration++;this.loadingState=false;this.stopTimer();
            await this.refreshState();
        }catch(e){
            if(g!==this.generation)return;
            // Do not automatically retry an unknown result. Refresh the persisted state first.
            this.uncertainSubmission=true;
            this.handleError(e,'Solicitação não confirmada. Verifique a execução antes de tentar outra vez.');
            if(this.authorized)await this.refreshState();
        }finally{if(g===this.generation)this.submitting=false;}
    }
    async refreshState(){
        if(!this.authorized||this.loadingState||!this.connected)return;
        const g=this.generation,sg=++this.stateGeneration,branchId=this.recordId,preferredExecutionId=this.preferredId||null;
        this.loadingState=true;this.stopTimer();
        try{
            const data=await branchPanelState({branchId,preferredExecutionId});
            if(g!==this.generation||sg!==this.stateGeneration)return;
            if(this.error==='Não foi possível atualizar a execução.')this.error='';
            const old=this.run?.id;this.pendingCount=Number(data?.pendingCount)||0;
            this.run=data?.run&&data.run.id!==this.dismissedId?data.run:undefined;
            if(this.run?.id!==old){
                this.stepsOpen=false;this.live=undefined;this.liveUnavailable=false;this.timingAttemptKey=undefined;this.liveGeneration++;
                this.abortConfirm=false;this.abortInFlight=false;this.abortSentId=undefined;this.lastTerminalRead=0;this.lastRecoveryId=undefined;this.lastRecoveryAt=0;
                if(this.run&&(this.isPending||this.collecting||this.run.id===this.preferredId)){this.expanded=false;this.runOpen=true;}
                else if(!this.run||this.run.id!==this.preferredId)this.runOpen=false;
            }else if(this.run&&(this.isPending||this.collecting)&&!this.expanded)this.runOpen=true;
            if(this.run?.id!==old||(!this.detailsHref&&(this.isTerminal||this.canResume||this.run?.state==='UnknownSubmission')))this.generateDetailsUrl(g,this.run?.id);
            if(this.showRun){
                await this.refreshLive(g,sg);
                if(g===this.generation&&sg===this.stateGeneration)await this.recoverIfStalled(g);
            }
        }catch(e){
            if(g!==this.generation||sg!==this.stateGeneration)return;
            // Keep the last confirmed view on transient refresh failures; authorization errors still clear it.
            this.handleError(e,'Não foi possível atualizar a execução.');
        }finally{
            if(g===this.generation&&sg===this.stateGeneration){this.loadingState=false;
                // Revalidate the active/visible summary until it is dismissed or this view closes.
                if(this.authorized&&(this.run||this.preferredId||this.pendingCount>0)){
                    const delay=this.pollInterval;
                    this.timer=setTimeout(()=>this.refreshState(),delay);
                }
            }
        }
    }
    get pollInterval(){
        if(this.run?.state==='Requested'||(!this.run&&this.preferredId))return REQUEST_POLL;
        if(this.remoteFinished||this.collecting||this.reconciling)return ACTIVE_POLL;
        if(this.liveUnavailable&&this.liveActive)return IDLE_POLL;
        if(this.liveActive)return adaptivePoll(safeCount(this.progressData.enqueued),safeCount(this.progressData.completed));
        return IDLE_POLL;
    }
    get liveActive(){return LIVE_STATES.has(this.run?.state);}
    get remoteFinished(){return this.liveActive&&REMOTE_TERMINAL.has(this.live?.remoteState);}
    get remoteTimingKey(){return this.run?.id+':'+this.run?.state+':'+this.run?.methodState;}
    async refreshLive(g,sg){
        const id=this.run?.id,lg=this.liveGeneration;
        if(!id||(!this.liveActive&&!this.isTerminal))return;
        // A confirmed terminal status is sticky for this execution. Background
        // reconciliation owns all subsequent remote reads; UI polls local state.
        if(this.remoteFinished)return;
        if(this.isTerminal&&(this.remoteDurationMs!==null||this.timingAttemptKey===this.remoteTimingKey))return;
        if(this.isTerminal)this.timingAttemptKey=this.remoteTimingKey;
        try{
            const data=await branchLiveProgress({branchId:this.recordId,executionId:id});
            if(g!==this.generation||sg!==this.stateGeneration||lg!==this.liveGeneration||id!==this.run?.id)return;
            if(data?.available){
                this.live=data;this.liveUnavailable=false;
                if(REMOTE_TERMINAL.has(data.remoteState))this.lastTerminalRead=Date.now();
            }
            else if(this.liveActive&&this.live)this.liveUnavailable=true;
        }catch(e){
            if(g!==this.generation||sg!==this.stateGeneration||lg!==this.liveGeneration||id!==this.run?.id)return;
            const msg=e?.body?.message||'';
            if(msg.includes('Branch indisponível')||msg.includes('Sem permissão')||msg.includes('Execução indisponível')||msg.includes('DTO_ACCESS_DENIED')){this.generation++;this.stateGeneration++;this.probeGeneration++;this.clearView();return;}
            this.liveUnavailable=true;
        }
    }
    async reconcile(){
        if(!this.authorized)return;
        this.error='';this.preferredId=undefined;await this.refreshState();
        if(!this.error&&this.authorized)this.uncertainSubmission=false;
    }
    get showRun(){return !!this.run&&this.runOpen&&!this.expanded;}
    get showLastRun(){return !!this.run&&!this.runOpen&&!this.expanded&&!this.isPending&&!this.collecting;}
    get showRunHeader(){return this.showRun;}
    get dismissDisabled(){return !this.canDismiss;}
    get showCompact(){return ['Passed','Failed'].includes(this.run?.state)&&this.run?.methodState==='Complete'&&(this.run?.coverageState==='Complete'||this.run?.coverageRequested===false||(this.run?.coverageRequested===undefined&&this.run?.coverageState==='NotArchived'));}
    get showTimeline(){return !this.showCompact||this.stepsOpen;}
    get stepsLabel(){return this.stepsOpen?'Recolher etapas da execução':'Ver etapas da execução';}
    get coverageCaptured(){return this.run?.coverageState==='Complete';}
    get archiveSummary(){return '✓ Resultados arquivados'+(this.coverageCaptured?' · cobertura capturada':'');}
    get summaryFailureClass(){return safeCount(this.run?.failed)>0?'value red':safeCount(this.run?.failed)===0?'value green':'value';}
    get archiveProblem(){return this.isTerminal&&ARCHIVE_ISSUES.has(this.run?.methodState);}
    get coverageProblem(){return this.isTerminal&&this.run?.coverageRequested!==false&&ARCHIVE_ISSUES.has(this.run?.coverageState);}
    get reconciling(){return this.run?.state==='CompletedUnverified'&&['NotArchived','Collecting'].includes(this.run?.methodState);}
    get statusSpinning(){return this.reconciling||['Requested','Queued','Running'].includes(this.run?.state);}
    get statusMarker(){return this.run?.state==='Passed'?'✓':['Failed','OperationalError','Aborted'].includes(this.run?.state)?'×':'!';}
    get runTitle(){return this.run?.name||'Execução DTO';}
    get stateLabel(){if(this.reconciling)return 'Reconciliando';if(this.remoteFinished)return 'Finalizando';if(this.liveActive&&this.live?.remoteState==='Processing')return 'Running';return STATE_LABELS[this.run?.state]||'Estado não confirmado';}
    get stateClass(){return this.run?.state==='Passed'?'status green':['Failed','OperationalError','Aborted'].includes(this.run?.state)?'status red':this.statusSpinning?'status blue':'status amber';}
    get isPending(){return PENDING.has(this.run?.state);}
    get isTerminal(){return TERMINAL.has(this.run?.state);}
    get collecting(){return this.run?.methodState==='Collecting'||this.run?.coverageState==='Collecting';}
    get canDismiss(){return this.isTerminal&&!this.collecting&&!this.reconciling&&!this.loadingState;}
    get canRecoverSubmission(){return this.run?.state==='UnknownSubmission';}
    get recoveryExecutionId(){return this.run?.id;}
    async submissionRecovered(){await this.refreshState();}
    get canResume(){return this.run?.state==='MonitoringPaused'&&!this.submitting;}
    get canRecover(){return !this.submitting&&!this.abortInFlight&&(this.run?.monitorStalled===true||
        (this.isTerminal&&this.run?.state!=='OperationalError'&&(
            ((this.run?.archiveRecoverable===true||safeCount(this.run?.completed)>0)&&['NotArchived','Paused','Failed'].includes(this.run?.methodState))||
            (this.run?.methodState==='Complete'&&this.run?.coverageRequested===true&&['NotArchived','Paused','Failed'].includes(this.run?.coverageState)))));}
    get canAbort(){return this.run?.canAbort===true&&!this.remoteFinished&&!this.run?.abortRequested&&
        this.abortSentId!==this.run?.id&&!this.abortInFlight&&!this.submitting;}
    get showAbortConfirm(){return this.abortConfirm&&this.canAbort;}
    get abortPending(){return this.isPending&&(this.run?.abortRequested===true||this.abortSentId===this.run?.id);}
    get abortText(){return this.run?.abortExhausted?'Abort não confirmado pelo target; o monitoramento continua.':'Abort solicitado · aguardando confirmação do target.';}
    get diagnosticText(){
        if(this.run?.state==='UnknownSubmission'){
            const labels={POST_TIMEOUT:'Tempo limite da solicitação',POST_CALLOUT:'Conexão interrompida',POST_HTTP_UNCONFIRMED:'Resposta HTTP não confirmada',POST_RESPONSE_INVALID:'Identificador não confirmado'};
            return (labels[this.run?.submissionDiagnostic]||'Envio sem confirmação')+' · recupere o job existente, sem executar novamente.';
        }
        if(this.reconciling)return this.run?.archiveMessage||'Job remoto encerrado. Conferindo resultados individuais.';
        if(this.run?.reconciliationReason||this.run?.archiveMessage&&['Paused','Incomplete'].includes(this.run?.methodState))return this.run?.archiveMessage||'';
        if(this.run?.state==='CompletedUnverified'){
            const errors=safeCount(this.run?.remoteErrors)||0;
            const queue=this.run?.queueStatusSample;
            const issueText=queue&&Object.keys(queue).length?' · classes não concluídas (amostra): '+Object.entries(queue).map(([status,count])=>status+' '+count).join(', '):'';
            const logText=errors?' · '+formatCount(errors)+' indisponibilidade(s) registradas':'';
            const total=safeCount(this.run?.enqueued),done=safeCount(this.run?.completed);
            if(total!==null&&done!==null&&total>done)return formatCount(total-done)+' métodos não contabilizados. Resultado inconclusivo.'+issueText+logText;
            return 'Contadores remotos não comprovam aprovação.';
        }
        if(this.run?.monitorStalled)return 'Monitor local interrompido · recuperação do mesmo job disponível.';
        if(this.remoteFinished||this.run?.terminalSamples>0&&this.liveActive)return 'Job remoto encerrado. Aguardando reconciliação dos resultados.';
        if(this.liveActive&&this.run?.watchdogUnavailable)return 'Watchdog agendado indisponível; recuperação local continua disponível.';
        if(this.liveUnavailable&&this.liveActive)return 'Reconectando ao target · último progresso confirmado.';
        return '';
    }
    get hasDiagnostic(){return !!this.diagnosticText;}
    async recoverIfStalled(g){
        const id=this.run?.id;
        if(!id||!(this.run?.monitorStalled||this.isTerminal&&this.run?.archiveRecoverable===true)||this.submitting||this.abortInFlight)return;
        if(this.lastRecoveryId===id&&Date.now()-this.lastRecoveryAt<60000)return;
        this.lastRecoveryId=id;this.lastRecoveryAt=Date.now();
        try{await recoverExecution({branchId:this.recordId,executionId:id,manual:false});}
        catch(e){if(g===this.generation)this.handleError(e,'Recuperação automática indisponível. Retome o monitoramento.');}
    }
    async recover(){
        if(!this.canRecover||!this.authorized)return;
        const g=this.generation,id=this.run.id;this.submitting=true;this.error='';
        try{await recoverExecution({branchId:this.recordId,executionId:id,manual:true});if(g===this.generation)await this.refreshState();}
        catch(e){if(g===this.generation)this.handleError(e,'Não foi possível recuperar o job ou snapshot existente.');}
        finally{if(g===this.generation)this.submitting=false;}
    }
    openAbort(){if(this.canAbort)this.abortConfirm=true;}
    cancelAbort(){this.abortConfirm=false;}
    async confirmAbort(){
        if(!this.canAbort||!this.abortConfirm)return;
        const g=this.generation,id=this.run.id;this.abortConfirm=false;this.abortInFlight=true;this.error='';
        try{
            await requestAbort({branchId:this.recordId,executionId:id,confirmed:true});
            if(g===this.generation&&this.run?.id===id){this.abortSentId=id;await this.refreshState();}
        }catch(e){
            if(g===this.generation){this.handleError(e,'Abort não confirmado. Atualize a execução antes de tentar novamente.');await this.refreshState();}
        }finally{if(g===this.generation)this.abortInFlight=false;}
    }
    get submissionLabel(){return this.run?.state==='UnknownSubmission'?'Envio sem confirmação — não repetir':this.run?.state==='Requested'?'Solicitação registrada':this.run?.state==='OperationalError'?'Consulte o estado da execução':'Solicitação registrada';}
    // Use only the observed remote sample when available, not predicted progress.
    get progressData(){return this.liveActive&&this.live?.remoteState?this.live:this.run||{};}
    get progressKnown(){
        const done=safeCount(this.progressData.completed),total=safeCount(this.progressData.enqueued);
        return done!==null&&total!==null&&total>0&&done<=total;
    }
    get progressPercent(){return this.progressKnown?Math.floor(Number(this.progressData.completed)*100/Number(this.progressData.enqueued)):0;}
    get progressText(){const done=safeCount(this.progressData.completed),total=safeCount(this.progressData.enqueued);
        return this.progressKnown?formatCount(done)+' / '+formatCount(total)+' métodos · '+this.progressPercent+'%':done===null?'Contagem prevista indisponível':formatCount(done)+' métodos concluídos · total não confirmado';}
    get completedText(){return formatCount(safeCount(this.progressData.completed));}
    get failedText(){return formatCount(safeCount(this.progressData.failed));}
    get remoteDurationMs(){return safeCount(this.live?.remoteDurationMs);}
    get durationText(){return this.remoteDurationMs!==null?formatDuration(this.remoteDurationMs):'Indisponível';}
    get durationClass(){return this.remoteDurationMs!==null?'value':'value unavailable';}
    get remoteElapsedText(){const ms=safeCount(this.live?.elapsedMs);return this.remoteDurationMs!==null?formatDuration(this.remoteDurationMs):this.liveActive&&ms!==null?formatDuration(ms):null;}
    get targetText(){return this.run?.targetName||'Target indisponível';}
    get phaseText(){return this.run?.phase||'Fase não informada';}
    get scopeText(){return this.run?.testLevel==='RunLocalTests'?'RunLocalTests':this.run?.className||'Escopo não informado';}
    get methodLabel(){return ARCHIVE_LABELS[this.run?.methodState]||'Indisponível';}
    get coverageLabel(){if(this.run?.coverageRequested===false&&this.run?.coverageState==='NotArchived')return 'Não solicitada';
        if(this.run?.coverageRequested===true&&this.run?.coverageState==='NotArchived')return 'Aguardando captura';
        return ARCHIVE_LABELS[this.run?.coverageState]||'Indisponível';}
    get timelineSteps(){
        const r=this.run||{},state=r.state,known=this.progressKnown,remote=this.liveActive?this.live?.remoteState:null;
        const processing=remote==='Processing'||(!remote&&state==='Running'),queued=!this.remoteFinished&&!processing&&['Requested','Queued'].includes(state),paused=['MonitoringPaused','UnknownSubmission','CompletedUnverified'].includes(state);
        const remoteFailed=remote==='Failed'||remote==='Aborted'||safeCount(this.progressData.failed)>0;
        const apexMark=this.remoteFinished?(remoteFailed?'failed':'done'):this.reconciling?'done':queued?'wait':processing?'running':paused?'paused':state==='Passed'?'done':['Failed','Aborted','OperationalError'].includes(state)?'failed':'wait';
        let apexText=queued?(known?this.progressText+' · aguardando capacidade do target':'Aguardando capacidade do target'):state==='UnknownSubmission'?'Envio sem confirmação — não repetir':state==='CompletedUnverified'?(this.reconciling?'Job remoto encerrado; conferindo métodos':'Resultado remoto não confirmado · '+this.progressText):state==='MonitoringPaused'?'Último progresso confirmado: '+this.progressText+' · monitoramento pausado':this.progressText;
        if((processing||this.remoteFinished||['Passed','Failed'].includes(state))&&safeCount(this.progressData.failed)!==null)apexText+=' · '+this.failedText+' falhas';
        if(this.remoteElapsedText)apexText+=' · '+this.remoteElapsedText+(this.remoteDurationMs!==null?' (tempo remoto)':' (decorrido no target)');
        if(this.remoteFinished)apexText='Job remoto encerrado · '+this.progressText+(safeCount(this.progressData.failed)!==null?' · '+this.failedText+' falhas':'')+' · resultado em verificação'+(this.remoteElapsedText?' · '+this.remoteElapsedText+' (tempo remoto)':'');
        if(this.liveUnavailable&&this.liveActive)apexText+=' · atualização remota indisponível; último progresso confirmado';
        if(['Aborted','OperationalError'].includes(state))apexText=this.stateLabel+' · '+apexText;
        const archiveMark=(s)=>s==='Complete'?'done':s==='Collecting'?'running':s==='Paused'?'paused':ARCHIVE_ISSUES.has(s)&&this.isTerminal?'failed':'wait';
        const methodMark=archiveMark(r.methodState),covMark=r.coverageRequested===false&&r.coverageState==='NotArchived'?'skip':archiveMark(r.coverageState);
        const archived=safeCount(r.archiveCount),expected=safeCount(r.archiveExpected);
        const archivePercent=r.archivePhase==='archive'&&archived!==null&&expected!==null&&expected>0&&archived<=expected?Math.floor(archived*100/expected):null;
        const archiveProgress=archivePercent!==null?formatCount(archived)+' / '+formatCount(expected)+' métodos arquivados · '+archivePercent+'%':r.archiveMessage;
        const methodText=methodMark==='done'?'Manifesto completo · resultados arquivados':methodMark==='running'?(archiveProgress||'Gravando páginas de resultados…'):methodMark==='wait'?(this.isTerminal||this.remoteFinished?'Aguardando arquivamento':'Aguardando execução'):r.archiveMessage||this.methodLabel+' · consulte os detalhes';
        const covText=covMark==='skip'?'Não solicitada':covMark==='done'?'Manifesto completo · cobertura capturada':covMark==='running'?'Consultando cobertura agregada…':covMark==='wait'?'Aguardando arquivamento':this.coverageLabel+' · consulte os detalhes';
        return [makeStep('connection','Conexão com o target','done',this.targetText+' · target da solicitação'),makeStep('request','Solicitação registrada',state==='UnknownSubmission'?'paused':'done',this.runTitle+' · '+this.submissionLabel),makeStep('apex','Execução Apex',apexMark,apexText,known?this.progressPercent:null),makeStep('methods','Arquivamento dos resultados',methodMark,methodText,methodMark==='running'?archivePercent:null),makeStep('coverage','Captura de Code Coverage',covMark,covText)];
    }
    get multiplePending(){return this.pendingCount>1;}
    get pendingText(){return this.pendingCount+' execuções pendentes nesta Branch.';}
    get detailLinkAvailable(){return !!this.detailsHref;}
    dismiss(){
        if(!this.canDismiss)return;
        this.dismissedId=this.run.id;this.persistMarker();this.runOpen=false;this.stepsOpen=false;this.run=undefined;this.live=undefined;this.liveUnavailable=false;this.timingAttemptKey=undefined;this.liveGeneration++;this.preferredId=undefined;this.detailsHref=undefined;
        if(!this.pendingCount)this.stopTimer();
    }
    async resume(){
        if(!this.canResume||!this.authorized)return;
        const g=this.generation,id=this.run.id;this.submitting=true;this.error='';
        try{await resumeMonitoring({executionId:id});if(g===this.generation)await this.refreshState();}
        catch(e){if(g===this.generation)this.handleError(e,'Não foi possível retomar o monitoramento.');}
        finally{if(g===this.generation)this.submitting=false;}
    }
}
