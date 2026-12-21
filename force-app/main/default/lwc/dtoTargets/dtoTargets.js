import {LightningElement} from 'lwc';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import capabilities from '@salesforce/apex/DTO_ConnectionController.managementCapabilities';
import list from '@salesforce/apex/DTO_ConnectionController.managedTargets';
import searchOrgs from '@salesforce/apex/DTO_ConnectionController.searchManagedOrganizations';
import save from '@salesforce/apex/DTO_ConnectionController.saveManagedTarget';
import probe from '@salesforce/apex/DTO_ConnectionController.probeManagedTarget';
const message=e=>e?.body?.message||e?.message||'Não foi possível concluir a operação.';
const blank=()=>({id:null,name:'',organizationId:'',organizationName:'',credential:'',enabled:true,modifiedAt:null});
export default class DtoTargets extends LightningElement {
    busy=false;error='';success='';loaded=false;cap=null;rows=[];health={};checkingId='';form=null;organizationOptions=[];orgResultTerm='';orgLoading=false;orgError='';orgSearchGen=0;afterId=null;nextCursor=null;previous=[];generation=0;
    get allowed(){return !!hasDto;}
    get admin(){return this.cap?.admin===true;}
    get roleMessage(){return this.admin?'Gerencie o vínculo Flosum e o API Name da Named Credential.':'Consulta e teste de conectividade. Apenas DTO Admin pode criar ou editar targets.';}
    get newDisabled(){return this.busy||!this.admin||!!this.form;}
    get tableEmpty(){return this.loaded&&!this.rows.length;}
    get tableRows(){return this.rows.map(r=>{const h=this.health[r.id];const checking=this.checkingId===r.id;return {...r,organizationLabel:r.organizationName||'Não disponível',enabledLabel:r.enabled?'Sim':'Não',connection:checking?'Verificando…':h?.title||'Não verificado',connectionClass:checking?'status checking':h?.css||'status neutral',checkedAt:h?.checkedAt||null,detail:h?.detail||'',testDisabled:this.busy||!!this.form,editDisabled:this.busy||!this.admin||!!this.form};});}
    get prevDisabled(){return this.busy||!!this.form||!this.previous.length;}
    get nextDisabled(){return this.busy||!!this.form||!this.nextCursor;}
    get refreshDisabled(){return this.busy||!!this.form;}
    get pageLabel(){return 'Página '+(this.previous.length+1)+' · '+this.rows.length+' targets';}
    get formTitle(){return this.form?.id?'Editar target':'Novo target';}
    get saveDisabled(){return this.busy||!this.admin||!this.form?.name?.trim()||!this.form?.organizationId||!/^DTO_[A-Za-z0-9_]{1,75}$/.test(this.form?.credential||'');}
    connectedCallback(){if(this.allowed)this.refresh();}
    disconnectedCallback(){this.generation++;this.orgSearchGen++;}
    async work(fn){if(this.busy)return;const token=++this.generation;this.busy=true;this.error='';this.success='';const alive=()=>token===this.generation&&this.isConnected;try{await fn(alive);}catch(e){if(alive())this.error=message(e);}finally{if(alive())this.busy=false;}}
    async loadPage(cursor,alive){
        const page=await list({afterId:cursor});if(!alive())return;
        if(!Array.isArray(page?.items)||page.items.length>100||new Set(page.items.map(r=>r.id)).size!==page.items.length||page.nextCursor&&page.nextCursor===cursor)throw new Error('Lista de targets inconsistente.');
        const updated={...this.health};for(const r of page.items)if(updated[r.id]&&updated[r.id].modifiedAt!==r.modifiedAt)delete updated[r.id];
        this.health=updated;this.rows=page.items;this.afterId=cursor;this.nextCursor=page.nextCursor||null;this.loaded=true;
    }
    refresh(){return this.work(async alive=>{this.loaded=false;this.rows=[];this.health={};this.cap=null;const cap=await capabilities();if(!alive())return;this.cap=cap;await this.loadPage(null,alive);if(alive())this.previous=[];});}
    next(){if(this.nextDisabled)return;return this.work(async alive=>{const previous=[...this.previous,this.afterId];await this.loadPage(this.nextCursor,alive);if(alive())this.previous=previous;});}
    prev(){if(this.prevDisabled)return;return this.work(async alive=>{const previous=[...this.previous];const cursor=previous.pop();await this.loadPage(cursor,alive);if(alive())this.previous=previous;});}
    newTarget(){if(this.newDisabled)return;this.form=blank();this.orgResultTerm='';this.orgError='';this.organizationOptions=[];return this.findOrganizations();}
    editTarget(e){if(!this.admin||this.busy||this.form)return;const row=this.rows.find(r=>r.id===e.currentTarget.dataset.id);if(!row)return;this.form={...row,organizationId:row.organizationId||'',organizationName:row.organizationName||''};this.orgResultTerm='';this.orgError='';this.organizationOptions=row.organizationId?[{label:row.organizationName,value:row.organizationId}]:[];return this.findOrganizations();}
    cancelForm(){if(this.busy)return;this.orgSearchGen++;this.orgLoading=false;this.orgError='';this.form=null;this.organizationOptions=[];this.error='';}
    changeName(e){this.form={...this.form,name:e.target.value};}
    changeCredential(e){this.form={...this.form,credential:e.target.value};}
    changeEnabled(e){this.form={...this.form,enabled:e.target.checked};}
    changeOrganization(e){const option=this.organizationOptions.find(r=>r.value===e.detail.value);this.form={...this.form,organizationId:e.detail.value,organizationName:option?.label||''};}
    async findOrganizations(e){
        if(!this.form||!this.admin||this.busy)return;
        const term=e?.detail?.term||'', token=++this.orgSearchGen;
        this.orgLoading=true;this.orgError='';this.orgResultTerm=term;
        const alive=()=>token===this.orgSearchGen&&this.isConnected&&!!this.form;
        try{
            const rows=await searchOrgs({search:term});
            if(!alive())return;
            if(!Array.isArray(rows))throw new Error('Organizações indisponíveis.');
            const options=rows.map(r=>({label:r.name,value:r.id}));
            if(this.form.organizationId&&!options.some(r=>r.value===this.form.organizationId))options.unshift({label:this.form.organizationName||'Organização selecionada',value:this.form.organizationId});
            this.organizationOptions=options;
        }catch(e){if(alive()){this.orgError=message(e);this.organizationOptions=this.form.organizationId?[{label:this.form.organizationName,value:this.form.organizationId}]:[];}}
        finally{if(alive())this.orgLoading=false;}
    }
    persist(){if(this.saveDisabled)return;this.orgSearchGen++;this.orgLoading=false;return this.work(async alive=>{const f=this.form;const id=await save({targetId:f.id||null,name:f.name.trim(),organizationId:f.organizationId,credential:f.credential,enabled:f.enabled,expectedModifiedAt:f.modifiedAt||null});if(!alive())return;const health={...this.health};delete health[id];this.health=health;this.form=null;this.organizationOptions=[];this.loaded=false;this.rows=[];try{await this.loadPage(null,alive);if(alive()){this.previous=[];this.success='Target salvo. Verifique a conexão antes de executar testes.';}}catch(e){if(alive()){this.success='Target salvo; atualize a lista.';this.error=message(e);}}});}
    testTarget(e){const id=e.currentTarget.dataset.id;if(this.busy||this.form)return;const r=this.rows.find(x=>x.id===id);if(!r)return;return this.work(async alive=>{this.checkingId=id;try{const result=await probe({targetId:id});if(!alive())return;if(result?.connected!==true)throw new Error('Identidade remota não confirmada.');
        this.health={...this.health,[id]:{title:'Conectado',css:'status ok',detail:'Identidade e Tooling API confirmadas ('+result.kind+'). '+(result.executionEligible?(result.production===true?'Atenção: Produção. Execução permitida; pode consumir capacidade do ambiente.':'Tipo elegível; cada execução é validada novamente.'):'Execução bloqueada: target inativo ou organização não autorizada.'),checkedAt:result.checkedAt,modifiedAt:r.modifiedAt}};
        }catch(e){if(alive())this.health={...this.health,[id]:{title:'Indisponível',css:'status bad',detail:message(e),checkedAt:new Date().toISOString(),modifiedAt:r.modifiedAt}};}finally{if(alive())this.checkingId='';}});}
}
