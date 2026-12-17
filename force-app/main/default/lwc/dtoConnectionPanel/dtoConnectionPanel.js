import { LightningElement, api } from 'lwc';
import listTargets from '@salesforce/apex/DTO_ConnectionController.listTargets';
import testConnection from '@salesforce/apex/DTO_ConnectionController.testConnection';
import startExecution from '@salesforce/apex/DTO_ExecutionController.startExecution';
import regressionAvailable from '@salesforce/apex/DTO_ExecutionController.regressionAvailable';
import startTest from '@salesforce/apex/DTO_ExecutionController.startTest';
import listExecutions from '@salesforce/apex/DTO_ExecutionController.listExecutions';
import resumeMonitoring from '@salesforce/apex/DTO_ExecutionController.resumeMonitoring';
export default class DtoConnectionPanel extends LightningElement {
    _recordId;
    @api get recordId(){return this._recordId;}
    set recordId(value){this._recordId=value;if(this.isConnected && value)this.refresh();}
    options=[];selected='';busy=false;message='';failed=false;className='';
    regression=false;mode='RunSpecifiedTests';phase='Standalone';coverage=false;confirmed=false;
    modes=[{label:'Uma classe Apex',value:'RunSpecifiedTests'},{label:'Todos os testes locais (RunLocalTests)',value:'RunLocalTests'}];
    phases=[{label:'Standalone — diagnóstico',value:'Standalone'},{label:'Pre-Deployment',value:'Pre-Deployment'},{label:'Post-Deployment',value:'Post-Deployment'}];
    runs=[];historyError='';timer;loadingHistory=false;
    connectedCallback(){this.load();if(this.recordId)this.refresh();this.timer=setInterval(()=>{if(this.hasActive)this.refresh();},15000);}
    disconnectedCallback(){clearInterval(this.timer);}
    get disabled(){return this.busy||!this.selected;}
    get localMode(){return this.mode==='RunLocalTests';}
    get singleMode(){return !this.localMode;}
    get startDisabled(){return this.disabled||!this.recordId||(this.localMode?!this.regression||!this.confirmed:!this.className.trim());}
    get messageClass(){return this.failed?'slds-text-color_error':'slds-text-color_success';}
    get hasActive(){return this.runs.some(r=>['Requested','Queued','Running'].includes(r.State__c));}
    get hasRuns(){return this.runs.length>0;}
    async load(){
        this.busy=true;
        try{const rows=await listTargets();this.options=rows.map(row=>({label:row.Name,value:row.Id}));
            try{this.regression=await regressionAvailable()===true;}catch(e){this.regression=false;}
            if(!this.options.length){this.failed=true;this.message='Nenhum target ativo. Configure DTO Test Targets.';}}
        catch(e){this.failed=true;this.message='Não foi possível carregar targets. Verifique permissões.';}
        finally{this.busy=false;}
    }
    changeTarget(event){this.selected=event.detail.value;this.confirmed=false;this.message='';this.failed=false;}
    changeMode(event){this.mode=event.detail.value;this.confirmed=false;}
    changePhase(event){this.phase=event.detail.value;this.confirmed=false;}
    changeCoverage(event){this.coverage=event.target.checked;this.confirmed=false;}
    changeConfirm(event){this.confirmed=event.target.checked;}
    changeClass(event){this.className=event.target.value;}
    async runProbe(){
        if(this.disabled)return;
        this.busy=true;this.message='';this.failed=false;
        try{this.message=await testConnection({targetId:this.selected});}
        catch(e){this.failed=true;this.message=e?.body?.message||'Conexão indisponível.';}
        finally{this.busy=false;}
    }
    async runTest(){
        if(this.startDisabled)return;
        this.busy=true;this.failed=false;this.message='';
        try{
            if(this.regression){await startExecution({branchId:this.recordId,targetId:this.selected,testLevel:this.mode,className:this.localMode?null:this.className.trim(),phase:this.phase,collectCoverage:this.coverage,confirmed:this.confirmed});}
            else{await startTest({branchId:this.recordId,targetId:this.selected,className:this.className.trim()});}
            this.confirmed=false;
            this.message='Solicitação registrada. O job será acompanhado em segundo plano.';await this.refresh();}
        catch(e){this.failed=true;this.message=e?.body?.message||'Não foi possível solicitar o teste.';}
        finally{this.busy=false;}
    }
    async refresh(){
        if(!this.recordId||this.loadingHistory)return;
        this.loadingHistory=true;this.historyError='';
        try{const rows=await listExecutions({branchId:this.recordId});
            this.runs=rows.map(r=>({...r,targetName:r.Target__r?.Name||'—',canResume:r.State__c==='MonitoringPaused',
                scope:r.TestLevel__c==='RunLocalTests'?'RunLocalTests':(r.ClassName__c||'Escopo não disponível'),
                phaseLabel:r.ExecutionPhase__c||'Fase não informada',coverageLabel:r.CollectCoverage__c===true?'Coleta solicitada':r.CollectCoverage__c===false?'Sem coleta':'Cobertura não informada',
                hasProgress:Number(r.MethodsEnqueued__c)>0,percent:Number(r.MethodsEnqueued__c)>0?Math.min(100,Math.max(0,Math.floor(100*(r.MethodsCompleted__c??0)/r.MethodsEnqueued__c))):0,
                elapsed:this.elapsed(r),
                progress:r.MethodsEnqueued__c!=null?(r.MethodsCompleted__c??0)+' / '+r.MethodsEnqueued__c:'—',
                failures:r.MethodsFailed__c??'—'}));}
        catch(e){this.historyError='Não foi possível consultar o histórico.';}
        finally{this.loadingHistory=false;}
    }
    elapsed(run){const start=Date.parse(run.CreatedDate);const end=run.CompletedAt__c?Date.parse(run.CompletedAt__c):Date.now();if(!Number.isFinite(start)||!Number.isFinite(end))return '—';const sec=Math.max(0,Math.floor((end-start)/1000));return `${Math.floor(sec/3600)}h ${Math.floor(sec%3600/60)}m ${sec%60}s`;}
    async resume(event){
        if(this.busy)return;this.busy=true;this.failed=false;
        try{await resumeMonitoring({executionId:event.target.dataset.id});this.message='Monitoramento solicitado.';await this.refresh();}
        catch(e){this.failed=true;this.message=e?.body?.message||'Não foi possível retomar.';}
        finally{this.busy=false;}
    }
}
