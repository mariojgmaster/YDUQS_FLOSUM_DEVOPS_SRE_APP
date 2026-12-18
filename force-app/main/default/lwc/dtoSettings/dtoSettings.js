import {LightningElement} from 'lwc';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import capabilities from '@salesforce/apex/DTO_ConnectionController.managementCapabilities';
import listTargets from '@salesforce/apex/DTO_ConnectionController.managedTargets';
import historyEndpoint from '@salesforce/apex/DTO_ExecutionController.appHistoryPage';
import inventory from '@salesforce/apex/DTO_ExecutionController.settingsInventory';
import saveRetention from '@salesforce/apex/DTO_ExecutionController.saveRetention';
import {historyPages} from 'c/dtoAnalysisData';
const opt=(label,value)=>({label,value});
const terminal=r=>['Passed','Failed','Aborted','CompletedUnverified'].includes(r.state);
const errorText=e=>e?.body?.message||e?.message||'Não foi possível concluir a consulta.';
const number=n=>typeof n==='number'&&Number.isFinite(n)&&n>=0;
export default class DtoSettings extends LightningElement {
    busy=false;error='';success='';progress='';cap=null;section='general';days='30';history=[];inventoryReady=false;page=0;items=[];missing=0;edit=null;retentionDays='0';diagnostics=null;generation=0;
    get allowed(){return !!hasDto;}
    get admin(){return this.cap?.admin===true;}
    get roleMessage(){return this.admin?'DTO Admin · configuração administrativa.':'DTO Operator · consulta somente; alterações restritas ao Admin.';}
    get general(){return this.section==='general';}get storage(){return this.section==='storage';}get retention(){return this.section==='retention';}get permissions(){return this.section==='permissions';}get diagnostic(){return this.section==='diagnostic';}get inventoryTab(){return this.storage||this.retention;}
    get periods(){return [7,30,90,180,365,730].map(n=>opt(n+' dias',String(n)));}
    get retentionOptions(){return [opt('Indefinida','0'),...([90,180,365,730].map(n=>opt(n+' dias',String(n))))];}
    get editOptions(){return this.retentionOptions.map(o=>({...o,selected:o.value===this.retentionDays}));}
    get periodDisabled(){return this.busy||!!this.edit;}
    get prevDisabled(){return this.busy||!!this.edit||this.page===0;}
    get nextDisabled(){return this.busy||!!this.edit||(this.page+1)*10>=this.history.length;}
    get pageLabel(){return 'Página '+(this.page+1)+' de '+Math.max(1,Math.ceil(this.history.length/10))+' · '+this.history.length+' execuções concluídas no recorte';}
    get empty(){return this.inventoryReady&&this.items.length===0;}
    get retentionSaveDisabled(){return this.busy||!this.admin||!this.edit||!['0','90','180','365','730'].includes(this.retentionDays);}
    get rows(){return this.items.map(r=>({...r,editing:this.edit?.id===r.id,filesLabel:r.available&&number(r.visibleFiles)?r.visibleFiles+' / '+r.fileCount:'—',bytesLabel:r.available&&number(r.visibleBytes)?this.formatBytes(r.visibleBytes):'—',methodLabel:r.available?r.methodState||'Indisponível':'Indisponível',coverageLabel:r.available?r.coverageState||'Indisponível':'Indisponível',daysLabel:r.retention?.days===0?'Indefinida':r.retention?.days==null?'—':r.retention.days+' dias',reviewLabel:r.retention?.reviewAt||null,reviewStatus:r.retention?.due?'Revisão pendente':r.retention?.reviewAt?'Aguardando revisão':'—',editDisabled:this.busy||!this.admin||!!this.edit||!r.available||!r.retention}));}
    formatBytes(n){if(n<1024)return n+' B';if(n<1048576)return (n/1024).toFixed(2)+' KiB';return (n/1048576).toFixed(2)+' MiB';}
    get metrics(){const visible=this.items.filter(r=>r.available&&number(r.visibleFiles)&&number(r.visibleBytes));const totalFiles=visible.reduce((n,r)=>n+r.visibleFiles,0);const bytes=visible.reduce((n,r)=>n+r.visibleBytes,0);const manifests=this.items.reduce((n,r)=>n+(r.methodState==='Complete'?1:0)+(r.coverageState==='Complete'?1:0),0);const partial=this.history.length>10||this.missing>0||visible.length!==this.items.length||visible.some(r=>r.sizeComplete!==true);return {files:visible.length||!this.history.length?totalFiles:'—',bytes:visible.length||!this.history.length?this.formatBytes(bytes):'—',complete:manifests,scope:partial?'Parcial':'Recorte consultado'};}
    get hasMissing(){return this.missing>0;}
    get permissionRows(){const c=this.cap;const ok=b=>b===true?'Disponível':b===false?'Não disponível':'Não verificado';return [
        {name:'Executar pela Branch',rm:'Sim',admin:'Sim',effective:ok(c?.operate&&c?.branchRead&&c?.targetRead)},
        {name:'Consultar histórico em Branches autorizadas',rm:'Sim',admin:'Sim',effective:ok(c?.executionRead&&c?.branchRead)},
        {name:'Comparar e exportar',rm:'Com grants de regressão',admin:'Sim',effective:ok(c?.comparisonRead&&c?.executionRead&&c?.branchRead)},
        {name:'Consultar / testar targets',rm:'Sim',admin:'Sim',effective:ok(c?.targetRead&&c?.organizationRead)},
        {name:'Criar / editar targets',rm:'Não',admin:'Sim',effective:ok(c?.admin&&c?.organizationRead)},
        {name:'Alterar retenção',rm:'Não',admin:'Sim',effective:ok(c?.admin&&c?.executionRead&&c?.branchRead)},
        {name:'Atribuir permissões, excluir arquivos, executar em PROD',rm:'Não',admin:'Não',effective:'Bloqueado pelo DTO'}];}
    connectedCallback(){if(this.allowed)this.refreshCapabilities();}
    disconnectedCallback(){this.generation++;}
    async work(fn){if(this.busy)return;const g=++this.generation;this.busy=true;this.error='';this.success='';this.progress='Consultando…';const alive=()=>g===this.generation&&this.isConnected;try{await fn(alive);}catch(e){if(alive())this.error=errorText(e);}finally{if(alive()){this.busy=false;this.progress='';}}}
    refreshCapabilities(){return this.work(async alive=>{const c=await capabilities();if(alive())this.cap=c;});}
    changeSection(e){const value=e.target.value;if(!value||value===this.section)return;if(this.edit&&!this.busy)this.edit=null;this.section=value;this.error='';this.success='';}
    changePeriod(e){this.days=e.detail.value;this.inventoryReady=false;this.history=[];this.items=[];this.page=0;this.missing=0;}
    async readPage(index,alive){
        const selected=this.history.slice(index*10,index*10+10),loaded=[];
        for(let i=0;i<selected.length;i+=5){if(!alive())return;const batch=selected.slice(i,i+5);const result=await inventory({executionIds:batch.map(r=>r.id)});if(!alive())return;
            if(!Array.isArray(result)||result.some(r=>!batch.some(b=>b.id===r.id))||new Set(result.map(r=>r.id)).size!==result.length)throw new Error('Inventário inconsistente.');
            for(const source of batch){const r=result.find(x=>x.id===source.id);if(r)loaded.push({...source,...r});}
            this.progress='Inventário: '+Math.min(i+5,selected.length)+' / '+selected.length+' execuções.';
        }
        if(alive()){this.items=loaded;this.page=index;this.missing=selected.length-loaded.length;this.inventoryReady=true;}
    }
    consultInventory(){return this.work(async alive=>{this.inventoryReady=false;this.items=[];this.history=[];this.page=0;this.missing=0;const h=await historyPages(historyEndpoint,this.days,alive,n=>{if(alive())this.progress=n+' registros examinados…';});if(!alive())return;this.history=h.rows.filter(r=>terminal(r)&&r.isOwner!==false);await this.readPage(0,alive);});}
    next(){if(!this.nextDisabled)return this.work(async alive=>{this.inventoryReady=false;this.items=[];await this.readPage(this.page+1,alive);});}
    prev(){if(!this.prevDisabled)return this.work(async alive=>{this.inventoryReady=false;this.items=[];await this.readPage(this.page-1,alive);});}
    beginRetention(e){if(!this.admin||this.busy||this.edit)return;const row=this.items.find(r=>r.id===e.currentTarget.dataset.id);if(!row?.retention)return;this.edit=row;this.retentionDays=String(row.retention.days);}
    changeRetention(e){this.retentionDays=e.target.value;}
    cancelRetention(){if(!this.busy)this.edit=null;}
    persistRetention(){if(this.retentionSaveDisabled)return;return this.work(async alive=>{const r=this.edit;await saveRetention({branchId:r.branchId,executionId:r.id,days:Number(this.retentionDays)});if(!alive())return;this.edit=null;this.items=[];this.inventoryReady=false;try{await this.readPage(this.page,alive);if(alive())this.success='Prazo de revisão salvo. Nenhum arquivo foi excluído.';}catch(e){if(alive()){this.success='Prazo salvo. Atualize o inventário para conferir.';this.error=errorText(e);}}});}
    runDiagnostics(){return this.work(async alive=>{this.diagnostics=null;const results=await Promise.allSettled([capabilities(),listTargets({afterId:null}),historyEndpoint({days:7,afterId:null,asOf:null})]);if(!alive())return;const c=results[0].status==='fulfilled'?results[0].value:null;if(c)this.cap=c;
        const label=(ok,pass,fail)=>ok?pass:fail;
        this.diagnostics={checkedAt:new Date().toISOString(),rows:[
            {label:'Custom Permission DTO_Operate',value:label(c?.operate,'Confirmada','Não confirmada')},
            {label:'Capacidade administrativa',value:label(c?.admin,'DTO Admin','Não confirmada / somente consulta')},
            {label:'Leitura de targets',value:label(results[1].status==='fulfilled'&&Array.isArray(results[1].value?.items),'Consulta autorizada concluída','Indisponível')},
            {label:'Histórico próprio / Branches autorizadas',value:label(results[2].status==='fulfilled'&&Array.isArray(results[2].value?.items),'Consulta autorizada concluída','Indisponível')},
            {label:'Campos de regressão',value:label(c?.comparisonRead,'Disponíveis','Indisponíveis')},
            {label:'Autenticação remota',value:'Não consultada — use Testar na aba Targets'},
            {label:'Credenciais secretas',value:'Não consultadas / não exibidas'}]};});}
}
