
import {LightningElement,api} from 'lwc';
import dashboardPage from '@salesforce/apex/DTO_ExecutionController.dashboardPage';
import {csv,download,dashboardMetrics,dailyTrend} from 'c/dtoReportUtils';
const ALL={label:'Todos',value:'all'};
const opt=(label,value)=>({label,value});
const fmt=n=>n==null?'—':Number(n).toFixed(1);
export default class DtoDashboard extends LightningElement{
    _recordId;generation=0;busy=false;error='';rows=[];ready=false;asOf;fromTime;scanned=0;page=0;
    scope='branch';days='30';target='all';phase='all';state='all';level='all';search='';
    scopeOptions=[opt('Branch atual','branch'),opt('Minhas execuções em Branches acessíveis','all')];
    periodOptions=[7,30,90,180,365,730].map(n=>opt(n+' dias',String(n)));
    phaseOptions=[ALL,...['Pre-Deployment','Post-Deployment','Standalone','Não informado'].map(v=>opt(v,v))];
    levelOptions=[ALL,opt('RunLocalTests','RunLocalTests'),opt('RunSpecifiedTests','RunSpecifiedTests'),opt('Não informado','Não informado')];
    @api get recordId(){return this._recordId;}
    set recordId(v){if(v===this._recordId)return;this._recordId=v;if(this.isConnected&&v)this.load();}
    connectedCallback(){if(this.recordId)this.load();}
    disconnectedCallback(){this.generation++;}
    get targets(){const unique=new Map();for(const r of this.rows)unique.set(r.targetId||'unknown',r.targetName||'Não informado');return [ALL,...[...unique].map(([value,label])=>opt(label,value)).sort((a,b)=>a.label.localeCompare(b.label))];}
    get states(){return [ALL,...[...new Set(this.rows.map(r=>r.state||'Não informado'))].sort().map(v=>opt(v,v))];}
    get filtered(){
        const q=this.search.trim().toLowerCase();
        return this.rows.filter(r=>(this.target==='all'||(r.targetId||'unknown')===this.target)&&
          (this.phase==='all'||(r.phase||'Não informado')===this.phase)&&
          (this.state==='all'||(r.state||'Não informado')===this.state)&&
          (this.level==='all'||(r.scope||'Não informado')===this.level)&&
          (!q||[r.name,r.branchName,r.targetName,r.className].some(v=>String(v||'').toLowerCase().includes(q))));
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
    get visibleRows(){return this.filtered.slice(this.page*25,this.page*25+25).map(r=>({...r,branchUrl:'/lightning/r/Flosum__Branch__c/'+r.branchId+'/view',runUrl:'/lightning/r/DTO_TestExecution__c/'+r.id+'/view',
        duration:r.elapsedSeconds==null?'—':fmt(Number(r.elapsedSeconds)/60)+' min',methodsLabel:r.methods??'—',failedLabel:r.failed??'—',
        evidenceLabel:r.deploymentId?'Vinculado':'—',confirmationLabel:r.confirmed?'Confirmada':'Não confirmada'}));}
    get pageLabel(){return this.filtered.length?(this.page+1)+' / '+Math.ceil(this.filtered.length/25)+' · '+this.filtered.length+' execuções':'Nenhuma execução para os filtros.';}
    get prevDisabled(){return this.page===0;}
    get nextDisabled(){return (this.page+1)*25>=this.filtered.length;}
    get exportDisabled(){return this.busy||!this.ready||!this.filtered.length;}
    changeScope(e){this.scope=e.detail.value;this.load();}
    changeDays(e){this.days=e.detail.value;this.load();}
    changeFilter(e){const field=e.currentTarget.dataset.filter;if(!['target','phase','state','level'].includes(field))return;this[field]=e.detail.value;this.page=0;}
    changeSearch(e){this.search=e.target.value||'';this.page=0;}
    clearFilters(){this.target='all';this.phase='all';this.state='all';this.level='all';this.search='';this.page=0;}
    previous(){if(!this.prevDisabled)this.page--;}
    next(){if(!this.nextDisabled)this.page++;}
    async load(){
        const gen=++this.generation;this.busy=true;this.error='';this.ready=false;this.rows=[];this.scanned=0;this.clearFilters();
        const branchId=this.recordId,allBranches=this.scope==='all',days=Number(this.days);
        let afterId=null,asOf=null,fromTime=null,steps=0,scanned=0;
        const rows=[],ids=new Set();
        try{
            do{
                const result=await dashboardPage({branchId,allBranches,days,afterId,asOf});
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
            this.asOf=asOf;this.fromTime=fromTime;this.ready=true;
        }catch(e){if(gen===this.generation)this.error=e?.body?.message||e?.message||'Dashboard indisponível.';}
        finally{if(gen===this.generation)this.busy=false;}
    }
    exportHistory(){
        if(this.exportDisabled)return;
        const headers=['Execução','Branch','Target','Fase','Escopo','Classe','Estado','Confirmada','Métodos','Falhas','Solicitado UTC','Concluído UTC','Tempo orquestração (s)','Coleta solicitada','Metadata Log ID','Consulta UTC'];
        const rows=this.filtered.map(r=>[r.name,r.branchName,r.targetName,r.phase,r.scope,r.className,r.state,r.confirmed,r.methods,r.failed,r.createdAt,r.completedAt,r.elapsedSeconds,r.coverageRequested,r.deploymentId,this.asOf]);
        this.save('DTO-historico.csv',csv(headers,rows));
    }
    exportIndicators(){
        if(this.exportDisabled)return;
        const payload={schema:1,source:'DTO',scope:this.scope,fromTime:this.fromTime,asOf:this.asOf,filters:{target:this.target,phase:this.phase,state:this.state,level:this.level,search:this.search},metrics:this.metrics,targets:this.targetBreakdown,trend:dailyTrend(this.filtered),notes:'Execuções próprias em Branches acessíveis; aprovação e métodos somente confirmados; tempo de orquestração, não remoto; coleta solicitada não equivale a cobertura obtida; vínculos distintos, não total de deployments.'};
        this.save('DTO-indicadores.json',JSON.stringify(payload,null,2),'application/json');
    }
    save(name,content,mime){try{download(this.template.querySelector('a[data-download]'),name,content,mime);}catch(e){this.error='Não foi possível gerar o arquivo.';}}
}
