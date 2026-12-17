import {LightningElement,wire} from 'lwc';
import {CurrentPageReference} from 'lightning/navigation';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import branchCapabilities from '@salesforce/apex/DTO_ExecutionController.branchCapabilities';
import branchPanelState from '@salesforce/apex/DTO_ExecutionController.branchPanelState';
export default class DtoExecutionWorkspace extends LightningElement {
    branchId;executionId;ready=false;loading=false;generation=0;error='';
    @wire(CurrentPageReference)
    async readRoute(page){
        const g=++this.generation;
        this.ready=false;this.error='';this.branchId=undefined;this.executionId=undefined;
        const branch=page?.state?.c__branchId,execution=page?.state?.c__executionId;
        if(!hasDto||!branch){this.error='Histórico indisponível.';this.loading=false;return;}
        this.loading=true;
        try{
            const cap=await branchCapabilities({branchId:branch});
            if(g!==this.generation)return;
            if(!cap?.allowed)throw new Error('denied');
            if(execution){
                const result=await branchPanelState({branchId:branch,preferredExecutionId:execution});
                if(g!==this.generation)return;
                if(result?.run?.id!==execution)throw new Error('denied');
                if(['Passed','Failed','Aborted','CompletedUnverified'].includes(result.run.state))this.executionId=execution;
            }
            this.branchId=branch;this.ready=true;
        }catch(e){if(g===this.generation)this.error='Histórico indisponível.';}
        finally{if(g===this.generation)this.loading=false;}
    }
    disconnectedCallback(){this.generation++;}
}
