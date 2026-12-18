
import {LightningElement,api,wire} from 'lwc';
import {NavigationMixin,CurrentPageReference} from 'lightning/navigation';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import appHistoryPage from '@salesforce/apex/DTO_ExecutionController.appHistoryPage';
import {csv,download,dashboardMetrics,dailyTrend} from 'c/dtoReportUtils';
const ALL={label:'Todos',value:'all'};
const opt=(label,value)=>({label,value});
const fmt=n=>n==null?'—':Number(n).toFixed(1);
export default class DtoOverview extends NavigationMixin(LightningElement){
    @api mode='overview';generation=0;busy=false;error='';rows=[];ready=false;asOf;fromTime;scanned=0;page=0;
    days='30';target='all';branch='all';requester='all';phase='all';state='all';level='all';search='';sort='desc';
    sortOptions=[opt('Mais recentes','desc'),opt('Mais antigas','asc')];
    periodOptions=[7,30,90,180,365,730].map(n=>opt(n+' dias',String(n)));
    phaseOptions=[ALL,...['Pre-Deployment','Post-Deployment','Standalone','Não informado'].map(v=>opt(v,v))];
    levelOptions=[ALL,opt('RunLocalTests','RunLocalTests'),opt('RunSpecifiedTests','RunSpecifiedTests'),opt('Não informado','Não informado')];
    get allowed(){return !!hasDto;}
    get overview(){return this.mode!=='executions';}
    get title(){return this.overview?'Overview':'Execuções';}
    get hasRows(){return this.filtered.length>0;}
    @wire(CurrentPageReference)
    readRoute(page){
        if(!this.allowed||this.overview||page?.attributes?.apiName!=='DTO_Executions')return;
        const s=page.state||{};
        const days=String(s.c__days||this.days);
        for(const field of ['target','branch','requester','phase','state','level','search']){
            const value=s['c__'+field];if(typeof value==='string'&&value.length<=255)this[field]=value;
        }
        this.page=0;
        if(['asc','desc'].includes(s.c__sort))this.sort=s.c__sort;
        if(this.periodOptions.some(o=>o.value===days)&&days!==this.days){this.days=days;if(this.isConnected)this.load();}
    }
    connectedCallback(){if(this.allowed)this.load();}
    disconnectedCallback(){this.generation++;}
    get targets(){const unique=new Map();for(const r of this.rows)unique.set(r.targetId||'unknown',r.targetName||'Não informado');return [ALL,...[...unique].map(([value,label])=>opt(label,value)).sort((a,b)=>a.label.localeCompare(b.label))];}
    get branches(){const unique=new Map();for(const r of this.rows)unique.set(r.branchId||'unknown',r.branchName||'Não informado');return [ALL,...[...unique].map(([value,label])=>opt(label,value)).sort((a,b)=>a.label.localeCompare(b.label))];}
    get requesters(){const unique=new Map();for(const r of this.rows)unique.set(r.requesterId||'unknown',r.requesterName||'Não informado');return [ALL,...[...unique].map(([value,label])=>opt(label,value)).sort((a,b)=>a.label.localeCompare(b.label))];}
    get states(){return [ALL,...[...new Set(this.rows.map(r=>r.state||'Não informado'))].sort().map(v=>opt(v,v))];}
    get filtered(){
        const q=this.search.trim().toLowerCase();
        return this.rows.filter(r=>(this.branch==='all'||(r.branchId||'unknown')===this.branch)&&(this.requester==='all'||(r.requesterId||'unknown')===this.requester)&&(this.target==='all'||(r.targetId||'unknown')===this.target)&&
          (this.phase==='all'||(r.phase||'Não informado')===this.phase)&&
          (this.state==='all'||(r.state||'Não informado')===this.state)&&
          (this.level==='all'||(r.scope||'Não informado')===this.level)&&
          (!q||[r.name,r.branchName,r.targetName,r.className,r.requesterName].some(v=>String(v||'').toLowerCase().includes(q))));
    }
    get metrics(){return dashboardMetrics(this.filtered);}
    get cards(){const m=this.metrics;return [
        {label:'Execuções',value:m.total},{label:'Aprovadas confirmadas',value:m.passed},{label:'Reprovadas confirmadas',value:m.failed},
        {label:'Taxa de aprovação',value:m.successRate==null?'—':fmt(m.successRate)+'%'},{label:'Em andamento / pausadas',value:m.active},
        {label:'Outras / não confirmadas',value:m.other},{label:'Métodos concluídos confirmados',value:m.methods},
        {label:'Métodos com falha',value:m.failures},{label:'Tempo médio de orquestração',value:m.average==null?'—':fmt(m.average/60)+' min'},
        {label:'Mediana de orquestração',value:m.median==null?'—':fmt(m.median/60)+' min'},
        {label:'Coleta de cobertura solicitada',value:m.coverageRequested},{label:'Deployments distintos vinculados',value:m.linked}];}
    get durationSample(){return this.metrics.durationSample;}
    get trend(){return dailyTrend(this.filtered).slice(-30);}
    get targetBreakdown(){const groups=new Map();for(const r of this.filtered){const key=r.targetId||'unknown';if(!groups.has(key))groups.set(key,{key,name:r.targetName||'Não informado',rows:[]});groups.get(key).rows.push(r);}return [...groups.values()].map(g=>{const m=dashboardMetrics(g.rows);return {key:g.key,name:g.name,total:m.total,passed:m.passed,failed:m.failed,rate:m.successRate==null?'—':fmt(m.successRate)+'%',average:m.average==null?'—':fmt(m.average/60)+' min',linked:m.linked};}).sort((a,b)=>b.total-a.total||a.name.localeCompare(b.name));}
    get visibleRows(){const sorted=this.sort==='asc'?[...this.filtered].reverse():this.filtered;const selected=this.overview?sorted.slice(0,5):sorted.slice(this.page*25,this.page*25+25);return selected.map(r=>({...r,branchUrl:'/lightning/r/Flosum__Branch__c/'+r.branchId+'/view',runUrl:'/lightning/r/DTO_TestExecution__c/'+r.id+'/view',
        duration:r.elapsedSeconds==null?'—':fmt(Number(r.elapsedSeconds)/60)+' min',methodsLabel:(r.methods??'—')+' / '+(r.enqueued??'—'),failedLabel:r.failed??'—', stateClass:'state '+(r.state==='Passed'&&r.confirmed?'passed':r.state==='Failed'&&r.confirmed?'failed':['Requested','Queued','Running','MonitoringPaused'].includes(r.state)?'active':''),requester:r.requesterName||'—',
        evidenceLabel:r.deploymentId?'Vinculado':'—',confirmationLabel:r.confirmed?'Confirmada':'Não confirmada'}));}
    get pageLabel(){return this.filtered.length?(this.page+1)+' / '+Math.ceil(this.filtered.length/25)+' · '+this.filtered.length+' execuções':'Nenhuma execução para os filtros.';}
    get prevDisabled(){return this.page===0;}
    get nextDisabled(){return (this.page+1)*25>=this.filtered.length;}
    get exportDisabled(){return this.busy||!this.ready||!this.filtered.length;}
    changeSort(e){this.sort=e.detail.value;this.page=0;}
    changeDays(e){this.days=e.detail.value;this.load();}
    changeFilter(e){const field=e.currentTarget.dataset.filter;if(!['branch','target','requester','phase','state','level'].includes(field))return;this[field]=e.detail.value;this.page=0;}
    changeSearch(e){this.search=e.target.value||'';this.page=0;}
    clearFilters(){this.branch='all';this.requester='all';this.target='all';this.phase='all';this.state='all';this.level='all';this.search='';this.page=0;}
    previous(){if(!this.prevDisabled)this.page--;}
    next(){if(!this.nextDisabled)this.page++;}
    async load(){
        if(!this.allowed)return;
        const gen=++this.generation;this.busy=true;this.error='';this.ready=false;this.rows=[];this.scanned=0;this.page=0;
        const days=Number(this.days);
        let afterId=null,asOf=null,fromTime=null,steps=0,scanned=0;
        const rows=[],ids=new Set();
        try{
            do{
                const result=await appHistoryPage({days,afterId,asOf});
                if(gen!==this.generation)return;
                if(++steps>100||!Array.isArray(result?.items)||!result.asOf||!result.fromTime||
                    !Number.isInteger(result.scanned)||result.scanned<result.items.length||result.scanned>50||
                    (asOf&&result.asOf!==asOf))throw new Error('Página de indicadores inválida.');
                asOf=result.asOf;fromTime=result.fromTime;scanned+=result.scanned;this.scanned=scanned;
                for(const row of result.items){if(!row.id||ids.has(row.id))throw new Error('Histórico duplicado; atualize a consulta.');ids.add(row.id);rows.push(row);}
                const cursor=result.nextCursor;if(cursor&&cursor===afterId)throw new Error('Cursor repetido.');
                if(cursor&&scanned>=5000)throw new Error('Mais de 5.000 registros no período. Reduza o intervalo para obter indicadores completos.');
                afterId=cursor;
            }while(afterId);
            if(gen!==this.generation)return;
            this.rows=rows.sort((a,b)=>String(b.createdAt).localeCompare(String(a.createdAt))||String(b.id).localeCompare(String(a.id)));
            this.asOf=asOf;this.fromTime=fromTime;this.ready=true;return true;
        }catch(e){if(gen===this.generation)this.error=e?.body?.message||e?.message||'Dashboard indisponível.';}
        finally{if(gen===this.generation)this.busy=false;}
    }
    async exportHistory(){
        if(this.exportDisabled||!(await this.load())||this.exportDisabled)return;
        const headers=['Execução','Branch','Solicitante','Target','Fase','Escopo','Classe','Estado','Confirmada','Métodos','Falhas','Solicitado UTC','Concluído UTC','Tempo orquestração (s)','Coleta solicitada','Metadata Log ID','Consulta UTC'];
        const rows=this.filtered.map(r=>[r.name,r.branchName,r.requesterName,r.targetName,r.phase,r.scope,r.className,r.state,r.confirmed,r.methods,r.failed,r.createdAt,r.completedAt,r.elapsedSeconds,r.coverageRequested,r.deploymentId,this.asOf]);
        this.save('DTO-historico.csv',csv(headers,rows));
    }
    async exportIndicators(){
        if(this.exportDisabled||!(await this.load())||this.exportDisabled)return;
        const payload={schema:1,source:'DTO',scope:'authorized-branch-history',fromTime:this.fromTime,asOf:this.asOf,filters:{branch:this.branch,requester:this.requester,target:this.target,phase:this.phase,state:this.state,level:this.level,search:this.search},metrics:this.metrics,targets:this.targetBreakdown,trend:dailyTrend(this.filtered),notes:'Histórico de execuções em Branches acessíveis; aprovação e métodos somente confirmados; tempo de orquestração, não remoto; coleta solicitada não equivale a cobertura obtida; vínculos distintos, não total de deployments.'};
        this.save('DTO-indicadores.json',JSON.stringify(payload,null,2),'application/json');
    }
    get attention(){return [
        {label:'Execuções reprovadas',value:this.filtered.filter(r=>r.state==='Failed'&&r.confirmed).length,state:'Failed'},
        {label:'Monitoramento pausado',value:this.filtered.filter(r=>r.state==='MonitoringPaused').length,state:'MonitoringPaused'},
        {label:'Erros operacionais',value:this.filtered.filter(r=>r.state==='OperationalError').length,state:'OperationalError'}];}
    openExecutions(event){
        const state={c__days:this.days,c__branch:this.branch,c__target:this.target,c__requester:this.requester,c__phase:this.phase,c__state:event.currentTarget.dataset.state||this.state,c__level:this.level,c__search:this.search};
        this[NavigationMixin.Navigate]({type:'standard__navItemPage',attributes:{apiName:'DTO_Executions'},state});
    }
    openExecution(event){
        this[NavigationMixin.Navigate]({type:'standard__component',attributes:{componentName:'c__dtoExecutionWorkspace'},state:{c__branchId:event.currentTarget.dataset.branch,c__executionId:event.currentTarget.dataset.id,c__days:this.days,c__target:this.target,c__branch:this.branch,c__requester:this.requester,c__phase:this.phase,c__state:this.state,c__level:this.level,c__search:this.search,c__sort:this.sort}});
    }
    openBranch(event){
        this[NavigationMixin.Navigate]({type:'standard__recordPage',attributes:{recordId:event.currentTarget.dataset.id,objectApiName:'Flosum__Branch__c',actionName:'view'}});
    }
    save(name,content,mime){try{download(this.template.querySelector('a[data-download]'),name,content,mime);}catch(e){this.error='Não foi possível gerar o arquivo.';}}
}
