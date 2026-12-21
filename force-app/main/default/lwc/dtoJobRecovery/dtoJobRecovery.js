import {LightningElement,api} from 'lwc';
import findSubmissionCandidates from '@salesforce/apex/DTO_ExecutionController.findSubmissionCandidates';
import attachSubmissionJob from '@salesforce/apex/DTO_ExecutionController.attachSubmissionJob';
const validJob=value=>/^707[A-Za-z0-9]{12}([A-Za-z0-9]{3})?$/.test(value||'');
export default class DtoJobRecovery extends LightningElement {
    @api branchId;
    @api executionId;
    open=false;
    busy=false;
    rows=[];
    selected='';
    manual='';
    confirmed=false;
    message='';
    error='';
    generation=0;
    get options(){return this.rows.map(row=>({value:row.jobId,label:row.jobId+' · '+String(row.createdAt||'').replace('T',' ').replace(/\.\d+.*$/,' UTC')+' · '+row.status}));}
    get hasCandidates(){return this.options.length>0;}
    get jobId(){return this.manual.trim()||this.selected;}
    get disabled(){return this.busy||!this.confirmed||!validJob(this.jobId);}
    get args(){return {branchId:this.branchId,executionId:this.executionId};}
    disconnectedCallback(){this.generation++;}
    toggle(){if(this.busy)return;this.open=!this.open;if(this.open)this.search();}
    async search(){
        if(this.busy)return;
        const g=++this.generation;
        this.busy=true;this.error='';this.message='';this.rows=[];this.confirmed=false;this.selected='';this.manual='';
        try{
            const result=await findSubmissionCandidates(this.args);
            if(g!==this.generation)return;
            this.rows=Array.isArray(result?.candidates)?result.candidates:[];
            if(this.rows.length===1)this.selected=this.rows[0].jobId;
            this.message=this.rows.length===0?'Nenhum candidato encontrado. Confira o Job ID no target ou consulte novamente.':
                result?.truncated?'Há mais candidatos; informe o ID exato confirmado no target.':'Compare o horário, o status e o escopo com o job no target antes de confirmar.';
        }catch(e){if(g===this.generation)this.error=e?.body?.message||'Consulta indisponível. Tente novamente.';}
        finally{if(g===this.generation)this.busy=false;}
    }
    select(e){this.selected=e.detail.value;this.manual='';this.confirmed=false;}
    input(e){this.manual=e.target.value||'';this.selected='';this.confirmed=false;}
    confirm(e){this.confirmed=e.target.checked===true;}
    async attach(){
        if(this.disabled)return;
        const g=++this.generation;
        this.busy=true;this.error='';
        try{
            const ok=await attachSubmissionJob({...this.args,remoteJobId:this.jobId,confirmed:true});
            if(g!==this.generation)return;
            if(ok!==true)throw new Error('not attached');
            this.open=false;this.dispatchEvent(new CustomEvent('recovered'));
        }catch(e){if(g===this.generation)this.error=e?.body?.message||'Não foi possível vincular o job. Atualize antes de tentar novamente.';}
        finally{if(g===this.generation)this.busy=false;}
    }
}
