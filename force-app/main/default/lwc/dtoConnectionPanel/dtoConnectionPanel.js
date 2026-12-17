import {LightningElement,api} from 'lwc';
import {NavigationMixin} from 'lightning/navigation';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import userId from '@salesforce/user/Id';
import branchCapabilities from '@salesforce/apex/DTO_ExecutionController.branchCapabilities';
import branchTargets from '@salesforce/apex/DTO_ExecutionController.branchTargets';
import branchProbe from '@salesforce/apex/DTO_ExecutionController.branchProbe';
import branchPanelState from '@salesforce/apex/DTO_ExecutionController.branchPanelState';
import startExecution from '@salesforce/apex/DTO_ExecutionController.startExecution';
import resumeMonitoring from '@salesforce/apex/DTO_ExecutionController.resumeMonitoring';

const PENDING=new Set(['Requested','Queued','Running','MonitoringPaused','UnknownSubmission']);
const TERMINAL=new Set(['Passed','Failed','Aborted','CompletedUnverified','OperationalError']);
const STATE_LABELS={Requested:'Solicitada',Queued:'Na fila',Running:'Em execução',MonitoringPaused:'Monitoramento pausado',UnknownSubmission:'Envio inconclusivo',Passed:'Aprovada',Failed:'Falhas nos testes',Aborted:'Interrompida',CompletedUnverified:'Resultado não confirmado',OperationalError:'Erro operacional'};
const ARCHIVE_LABELS={NotArchived:'Não iniciado',Collecting:'Coletando',Complete:'Manifesto completo',Incomplete:'Incompleto',Paused:'Pausado',Failed:'Falha',Unavailable:'Indisponível'};
const ACTIVE_POLL=15000;
const STORAGE_PREFIX='dto.branch.dismissed.v1';
const safeCount=v=>v!==null&&v!==undefined&&Number.isInteger(Number(v))&&Number(v)>=0?Number(v):null;

export default class DtoConnectionPanel extends NavigationMixin(LightningElement) {
    _recordId;connected=false;generation=0;probeGeneration=0;stateGeneration=0;timer;
    authorized=false;fullOptions=false;expanded=false;loadingTargets=false;options=[];selected='';
    phase='Standalone';mode='RunSpecifiedTests';className='';coverage=false;confirmed=false;
    probeState='idle';probeMessage='';submitting=false;loadingState=false;error='';targetError='';run;pendingCount=0;
    preferredId;dismissedId;storageWarning=false;historyHref;detailsHref;uncertainSubmission=false;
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
        this.stopTimer();this.authorized=false;this.fullOptions=false;this.expanded=false;this.loadingTargets=false;
        this.options=[];this.selected='';this.phase='Standalone';this.mode='RunSpecifiedTests';this.className='';this.coverage=false;this.confirmed=false;
        this.probeState='idle';this.probeMessage='';this.submitting=false;this.loadingState=false;this.error='';this.targetError='';
        this.run=undefined;this.preferredId=undefined;this.pendingCount=0;this.historyHref=undefined;this.detailsHref=undefined;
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
        const state={c__branchId:this.recordId};if(executionId)state.c__executionId=executionId;
        return {type:'standard__component',attributes:{componentName:'c__dtoExecutionWorkspace'},state};
    }
    async generateHistoryUrl(g){
        try{const href=await this[NavigationMixin.GenerateUrl](this.pageRef());if(g===this.generation)this.historyHref=href;}catch(e){/* Link remains unavailable. */}
    }
    async generateDetailsUrl(g,id){
        this.detailsHref=undefined;
        if(!id||!TERMINAL.has(this.run?.state)||this.run?.state==='OperationalError')return;
        try{const href=await this[NavigationMixin.GenerateUrl](this.pageRef(id));if(g===this.generation&&this.run?.id===id)this.detailsHref=href;}catch(e){/* Link remains unavailable. */}
    }
    async toggleExpanded(){
        if(!this.authorized||this.submitting)return;
        this.expanded=!this.expanded;
        if(this.expanded&&!this.options.length&&!this.loadingTargets)await this.loadTargets();
    }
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
            this.probeState=result?.executable===true?'ready':'blocked';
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
    get probeReady(){return this.probeState==='ready';}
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
            this.expanded=false;this.run=undefined;this.detailsHref=undefined;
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
            const old=this.run?.id;this.pendingCount=Number(data?.pendingCount)||0;
            this.run=data?.run&&data.run.id!==this.dismissedId?data.run:undefined;
            if(this.run?.id!==old||(!this.detailsHref&&this.isTerminal))this.generateDetailsUrl(g,this.run?.id);
        }catch(e){
            if(g!==this.generation||sg!==this.stateGeneration)return;
            this.run=undefined;this.pendingCount=0;this.detailsHref=undefined;
            this.handleError(e,'Não foi possível atualizar a execução.');
        }finally{
            if(g===this.generation&&sg===this.stateGeneration){this.loadingState=false;
                // Revalidate the active/visible summary until it is dismissed or this view closes.
                if(this.authorized&&(this.run||this.preferredId||this.pendingCount>0))this.timer=setTimeout(()=>this.refreshState(),ACTIVE_POLL);
            }
        }
    }
    async reconcile(){
        if(!this.authorized)return;
        this.error='';this.preferredId=undefined;await this.refreshState();
        if(!this.error&&this.authorized)this.uncertainSubmission=false;
    }
    get hasRun(){return !!this.run;}
    get runTitle(){return this.run?.name||'Execução DTO';}
    get stateLabel(){return STATE_LABELS[this.run?.state]||'Estado não confirmado';}
    get stateClass(){return this.run?.state==='Passed'?'state success':this.run?.state==='Failed'||this.run?.state==='OperationalError'?'state error':PENDING.has(this.run?.state)?'state pending':'state neutral';}
    get isPending(){return PENDING.has(this.run?.state);}
    get isTerminal(){return TERMINAL.has(this.run?.state);}
    get collecting(){return this.run?.methodState==='Collecting'||this.run?.coverageState==='Collecting';}
    get canDismiss(){return this.isTerminal&&!this.collecting&&!this.loadingState;}
    get canResume(){return this.run?.state==='MonitoringPaused'&&!this.submitting;}
    get submissionLabel(){return this.run?.state==='UnknownSubmission'?'Envio sem confirmação — não repetir':this.run?.state==='Requested'?'Solicitação registrada':this.run?.state==='OperationalError'?'Consulte o estado da execução':'Solicitação registrada';}
    get progressKnown(){
        const done=safeCount(this.run?.completed),total=safeCount(this.run?.enqueued);
        return done!==null&&total!==null&&total>0&&done<=total;
    }
    get progressPercent(){return this.progressKnown?Math.floor(Number(this.run.completed)*100/Number(this.run.enqueued)):0;}
    get progressText(){const done=safeCount(this.run?.completed),total=safeCount(this.run?.enqueued);
        return this.progressKnown?done+' / '+total+' métodos':done===null?'Total não confirmado':done+' métodos concluídos · total não confirmado';}
    get completedText(){return safeCount(this.run?.completed)??'—';}
    get failedText(){return safeCount(this.run?.failed)??'—';}
    get targetText(){return this.run?.targetName||'Target indisponível';}
    get phaseText(){return this.run?.phase||'Fase não informada';}
    get scopeText(){return this.run?.testLevel==='RunLocalTests'?'Todos os testes locais':this.run?.className||'Escopo não informado';}
    get methodLabel(){return ARCHIVE_LABELS[this.run?.methodState]||'Indisponível';}
    get coverageLabel(){if(this.run?.coverageRequested===false&&this.run?.coverageState==='NotArchived')return 'Não solicitada';
        if(this.run?.coverageRequested===true&&this.run?.coverageState==='NotArchived')return 'Aguardando captura';
        return ARCHIVE_LABELS[this.run?.coverageState]||'Indisponível';}
    get multiplePending(){return this.pendingCount>1;}
    get pendingText(){return this.pendingCount+' execuções pendentes nesta Branch.';}
    get detailLinkAvailable(){return !!this.detailsHref;}
    dismiss(){
        if(!this.canDismiss)return;
        this.dismissedId=this.run.id;this.persistMarker();this.run=undefined;this.preferredId=undefined;this.detailsHref=undefined;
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
