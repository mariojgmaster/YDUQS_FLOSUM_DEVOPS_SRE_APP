import USER_ID from '@salesforce/user/Id';
import {csv,download} from 'c/dtoReportUtils';
import associateDeployment from '@salesforce/apex/DTO_ExecutionController.associateDeployment';
import deploymentCandidates from '@salesforce/apex/DTO_ExecutionController.deploymentCandidates';
import compareCoverageIndex from '@salesforce/apex/DTO_ExecutionController.compareCoverageIndex';
import compareMethodIndex from '@salesforce/apex/DTO_ExecutionController.compareMethodIndex';
import compareExecutions from '@salesforce/apex/DTO_ExecutionController.compareExecutions';
import saveRetention from '@salesforce/apex/DTO_ExecutionController.saveRetention';
import historicalCoveragePage from '@salesforce/apex/DTO_ExecutionController.historicalCoveragePage';
import captureCoverage from '@salesforce/apex/DTO_ExecutionController.captureCoverage';
import snapshotManagement from '@salesforce/apex/DTO_ExecutionController.snapshotManagement';
import { LightningElement, api } from 'lwc';
import listTargets from '@salesforce/apex/DTO_ConnectionController.listTargets';
import testConnection from '@salesforce/apex/DTO_ConnectionController.testConnection';
import coveragePage from '@salesforce/apex/DTO_ExecutionController.coveragePage';
import archiveStatus from '@salesforce/apex/DTO_ExecutionController.archiveStatus';
import archiveExecution from '@salesforce/apex/DTO_ExecutionController.archiveExecution';
import executionDetails from '@salesforce/apex/DTO_ExecutionController.executionDetails';
import startExecution from '@salesforce/apex/DTO_ExecutionController.startExecution';
import regressionAvailable from '@salesforce/apex/DTO_ExecutionController.regressionAvailable';
import startTest from '@salesforce/apex/DTO_ExecutionController.startTest';
import listExecutions from '@salesforce/apex/DTO_ExecutionController.listExecutions';
import resumeMonitoring from '@salesforce/apex/DTO_ExecutionController.resumeMonitoring';
export default class DtoLegacyWorkspace extends LightningElement {
    @api historyOnly=false;
    @api requestedExecutionId;
    openedRouteId;
    get showExecutionForm(){return !this.historyOnly;}
    _recordId;
    @api get recordId(){return this._recordId;}
    set recordId(value){if(this._recordId!==value){this.closeDetails();this.closeCoverage();this.closeComparison();this.dashboardOpen=false;}this._recordId=value;if(this.isConnected && value)this.refresh();}
    options=[];selected='';busy=false;message='';failed=false;className='';
    regression=false;mode='RunSpecifiedTests';phase='Standalone';coverage=false;confirmed=false;
    modes=[{label:'Uma classe Apex',value:'RunSpecifiedTests'},{label:'Todos os testes locais (RunLocalTests)',value:'RunLocalTests'}];
    phases=[{label:'Standalone — diagnóstico',value:'Standalone'},{label:'Pre-Deployment',value:'Pre-Deployment'},{label:'Post-Deployment',value:'Post-Deployment'}];
    comparisonOpen=false;comparisonBusy=false;comparisonError='';comparisonResult;preId='';postId='';comparisonGeneration=0;
    nominalBusy=false;nominalError='';nominalResult;nominalLoaded=0;nominalFilter='changes';nominalSearch='';nominalPage=0;nominalGeneration=0;
    nominalOptions=[{label:'Alterações e falhas persistentes',value:'changes'},{label:'Novas falhas',value:'regression'},{label:'Corrigidos',value:'fixed'},{label:'Falhas persistentes',value:'persistent'},{label:'Adicionados',value:'added'},{label:'Ausentes no Post',value:'missing'},{label:'Outras mudanças',value:'changed'},{label:'Sem alteração',value:'unchanged'},{label:'Todos',value:'all'}];
    coverageDiffBusy=false;coverageDiffError='';coverageDiffResult;coverageDiffGeneration=0;coverageDiffFilter='changes';coverageDiffSearch='';coverageDiffPage=0;coverageDiffLoaded=0;
    coverageDiffOptions=[{label:'Alterações',value:'changes'},{label:'Melhorou',value:'improved'},{label:'Reduziu',value:'reduced'},{label:'Adicionado',value:'added'},{label:'Ausente no Post',value:'missing'},{label:'Não comparável',value:'unknown'},{label:'Sem alteração',value:'same'},{label:'Todos',value:'all'}];
    evidenceInfo;evidenceBusy=false;evidenceError='';evidenceSelection='';evidenceGeneration=0;
    dashboardOpen=false;reportBusy=false;reportError='';reportGeneration=0;
    snapshotInfo;managementBusy=false;managementError='';retentionDays='0';managementGeneration=0;coverageRunId;
    retentionOptions=[{label:'Indefinida',value:'0'},{label:'90 dias',value:'90'},{label:'180 dias',value:'180'},{label:'365 dias',value:'365'},{label:'730 dias',value:'730'}];
    coverageOpen=false;coverageBusy=false;coverageError='';coverageRows=[];coverageNext=null;coverageCursor=null;coverageBack=[];coverageGeneration=0;coverageAt='';
    archiveInfo;archiveBusy=false;archiveError='';archivePoll=false;
    detailRunId;detailRows=[];detailSummary;detailError='';detailBusy=false;detailCursor=null;detailNext=null;detailBack=[];detailGeneration=0;
    runs=[];historyError='';timer;loadingHistory=false;
    connectedCallback(){this.load();if(this.recordId)this.refresh();this.timer=setInterval(()=>{if(this.hasActive)this.refresh();if(this.archiveCollecting)this.refreshArchive();if(this.snapshotCollecting||this.archiveCollecting)this.refreshManagement();},15000);}
    disconnectedCallback(){clearInterval(this.timer);this.nominalGeneration++;this.coverageDiffGeneration++;this.evidenceGeneration++;this.reportGeneration++;}
    get disabled(){return this.busy||!this.selected;}
    get localMode(){return this.mode==='RunLocalTests';}
    get singleMode(){return !this.localMode;}
    get startDisabled(){return this.disabled||!this.recordId||(this.localMode?!this.regression||!this.confirmed:!this.className.trim());}
    get messageClass(){return this.failed?'slds-text-color_error':'slds-text-color_success';}
    get hasActive(){return this.runs.some(r=>['Requested','Queued','Running'].includes(r.State__c));}
    get hasRuns(){return this.runs.length>0;}

    resetNominal(){this.nominalGeneration++;this.nominalBusy=false;this.nominalError='';this.nominalResult=undefined;this.nominalLoaded=0;this.nominalPage=0;this.nominalFilter='changes';this.nominalSearch='';}
    get nominalReady(){return this.comparisonResult?.pre?.archiveState==='Complete'&&this.comparisonResult?.post?.archiveState==='Complete';}
    get nominalDisabled(){return !this.nominalReady||this.nominalBusy||this.comparisonBusy;}
    get nominalProgress(){const total=Number(this.comparisonResult?.pre?.completed||0)+Number(this.comparisonResult?.post?.completed||0);return total?Math.min(100,Math.floor(100*this.nominalLoaded/total)):0;}
    async loadNominalSide(side,expected,generation){
        const index=new Map();let offset=0,steps=0,totalPages=null;
        do{
            if(generation!==this.nominalGeneration)return null;
            if(++steps>200)throw new Error('Limite de páginas excedido.');
            const page=await compareMethodIndex({branchId:this.recordId,preId:this.preId,postId:this.postId,side,offset});
            if(generation!==this.nominalGeneration)return null;
            if(!Array.isArray(page?.items)||page.items.length>200||Number(page.expected)!==expected||
               !Number.isInteger(page.totalPages)||page.totalPages<1||page.totalPages>200||
               (totalPages!==null&&totalPages!==page.totalPages))throw new Error('Índice de métodos inconsistente.');
            totalPages=page.totalPages;
            for(const row of page.items){
                if(typeof row.className!=='string'||!row.className.trim()||typeof row.methodName!=='string'||!row.methodName.trim()||
                   typeof row.outcome!=='string'||!row.outcome.trim())throw new Error('Identidade de método incompleta.');
                const key=JSON.stringify([row.namespaceName||'',row.className,row.methodName].map(v=>String(v).toLowerCase()));
                if(index.has(key))throw new Error('Método duplicado no snapshot; comparação não confirmada.');
                index.set(key,{name:[row.namespaceName,row.className,row.methodName].filter(Boolean).join('.'),outcome:row.outcome});
            }
            this.nominalLoaded+=page.items.length;
            if(index.size>expected)throw new Error('Contagem de métodos divergente.');
            const next=page.nextOffset;
            if(next!=null&&(!Number.isInteger(next)||next<=offset||next>=totalPages))throw new Error('Paginação inválida.');
            offset=next;
        }while(offset!=null);
        if(index.size!==expected)throw new Error('Contagem de métodos divergente.');
        return index;
    }
    async compareMethods(){
        if(this.nominalDisabled)return;
        this.resetNominal();const generation=++this.nominalGeneration;this.nominalBusy=true;
        try{
            const a=Number(this.comparisonResult.pre.completed),b=Number(this.comparisonResult.post.completed);
            if(!Number.isInteger(a)||!Number.isInteger(b)||a<1||b<1||a>10000||b>10000)throw new Error('Volume fora do limite do snapshot.');
            const pre=await this.loadNominalSide('Pre',a,generation);if(!pre||generation!==this.nominalGeneration)return;
            const post=await this.loadNominalSide('Post',b,generation);if(!post||generation!==this.nominalGeneration)return;
            const counts={regression:0,fixed:0,persistent:0,added:0,missing:0,changed:0,unchanged:0};
            const labels={regression:'Nova falha',fixed:'Corrigido',persistent:'Falha persistente',added:'Adicionado',missing:'Ausente no Post',changed:'Outra mudança',unchanged:'Sem alteração'};
            const fail=v=>v==='Fail'||v==='CompileFail';
            const rows=[];
            for(const key of new Set([...pre.keys(),...post.keys()])){
                const before=pre.get(key),after=post.get(key);
                const x=before?.outcome,y=after?.outcome;
                let category;
                if(!before)category='added';
                else if(!after)category='missing';
                else if(fail(x)&&fail(y))category='persistent';
                else if((x==='Pass'||x==='Skip')&&fail(y))category='regression';
                else if(fail(x)&&y==='Pass')category='fixed';
                else category=x===y?'unchanged':'changed';
                counts[category]++;rows.push({key,name:after?.name||before.name,pre:x||'—',post:y||'—',category,label:labels[category]});
            }
            rows.sort((x,y)=>x.name.localeCompare(y.name));
            this.nominalResult={counts,rows};
        }catch(e){if(generation===this.nominalGeneration)this.nominalError=e?.body?.message||e?.message||'Não foi possível comparar os métodos.';}
        finally{if(generation===this.nominalGeneration)this.nominalBusy=false;}
    }
    get nominalCounts(){if(!this.nominalResult)return [];return this.nominalOptions.filter(o=>!['changes','all'].includes(o.value)).map(o=>({key:o.value,label:o.label,count:this.nominalResult.counts[o.value]}));}
    get nominalFiltered(){
        const q=this.nominalSearch.trim().toLowerCase();
        return (this.nominalResult?.rows||[]).filter(r=>(this.nominalFilter==='all'||(this.nominalFilter==='changes'?r.category!=='unchanged':r.category===this.nominalFilter))&&(!q||r.name.toLowerCase().includes(q)));
    }
    get nominalRows(){return this.nominalFiltered.slice(this.nominalPage*50,this.nominalPage*50+50);}
    get nominalPageText(){return this.nominalFiltered.length?(this.nominalPage+1)+' / '+Math.ceil(this.nominalFiltered.length/50)+' · '+this.nominalFiltered.length+' métodos':'Nenhum método neste filtro.';}
    get nominalPrevDisabled(){return this.nominalPage===0;}
    get nominalNextDisabled(){return (this.nominalPage+1)*50>=this.nominalFiltered.length;}
    changeNominalFilter(event){this.nominalFilter=event.detail.value;this.nominalPage=0;}
    changeNominalSearch(event){this.nominalSearch=event.target.value||'';this.nominalPage=0;}
    previousNominal(){if(!this.nominalPrevDisabled)this.nominalPage--;}
    nextNominal(){if(!this.nominalNextDisabled)this.nominalPage++;}

    resetCoverageDiff(){this.coverageDiffGeneration++;this.coverageDiffBusy=false;this.coverageDiffError='';this.coverageDiffResult=undefined;this.coverageDiffLoaded=0;this.coverageDiffFilter='changes';this.coverageDiffSearch='';this.coverageDiffPage=0;}
    get coverageDiffReady(){return this.comparisonResult?.pre?.coverage?.state==='Complete'&&this.comparisonResult?.post?.coverage?.state==='Complete';}
    get coverageDiffDisabled(){return !this.coverageDiffReady||this.coverageDiffBusy;}
    get preCaptureStart(){return this.comparisonResult?.pre?.coverage?.firstCapturedAt;}
    get preCaptureEnd(){return this.comparisonResult?.pre?.coverage?.lastCapturedAt;}
    get postCaptureStart(){return this.comparisonResult?.post?.coverage?.firstCapturedAt;}
    get postCaptureEnd(){return this.comparisonResult?.post?.coverage?.lastCapturedAt;}
    get captureWindowWarning(){
        const pre=this.comparisonResult?.pre,post=this.comparisonResult?.post;
        const values=[this.preCaptureStart,this.preCaptureEnd,this.postCaptureStart,this.postCaptureEnd,pre?.completedAt,post?.createdAt,post?.completedAt].map(v=>Date.parse(v));
        if(!values.every(Number.isFinite))return 'Janela temporal não confirmada.';
        const [a,b,c,d,e,f,g]=values;
        if(a<e||b<a||b>f||c<g||d<c)return 'Captura fora da janela esperada. Compare como diagnóstico, não como evidência do deployment.';
        const saved=this.evidenceInfo?.saved;
        if(saved?.startedAt&&Date.parse(saved.startedAt)<b)return 'A captura Pre terminou depois do início do deployment associado. Não comprova cobertura anterior ao deploy.';
        return 'Capturas em ordem temporal compatível; cobertura agregada não prova causalidade.';
    }
    async readCoverageSide(side,expected,generation){
        let offset=0,steps=0,totalPages=null;const rows=new Map();
        do{
            if(generation!==this.coverageDiffGeneration)return null;
            if(++steps>200)throw new Error('Limite de páginas excedido.');
            const page=await compareCoverageIndex({branchId:this.recordId,preId:this.preId,postId:this.postId,side,offset});
            if(generation!==this.coverageDiffGeneration)return null;
            if(!Array.isArray(page?.items)||page.items.length>200||Number(page.expected)!==expected||!Number.isInteger(page.totalPages)||page.totalPages<1||page.totalPages>200||(totalPages!==null&&totalPages!==page.totalPages))throw new Error('Índice de cobertura inconsistente.');
            totalPages=page.totalPages;
            for(const item of page.items){
                if(typeof item.componentId!=='string'||!item.componentId.trim()||item.covered==null||item.uncovered==null)throw new Error('Componente inválido.');
                const key=item.componentId;
                if(rows.has(key))throw new Error('Componente duplicado; comparação não confirmada.');
                const c=Number(item.covered),u=Number(item.uncovered);
                if(!Number.isSafeInteger(c)||!Number.isSafeInteger(u)||c<0||u<0)throw new Error('Contagem inválida.');
                rows.set(key,{name:item.name||key,kind:item.kind||'Apex',covered:c,uncovered:u,percent:c+u?100*c/(c+u):null});
            }
            this.coverageDiffLoaded+=page.items.length;
            if(rows.size>expected)throw new Error('Contagem divergente.');
            const next=page.nextOffset;
            if(next!=null&&(!Number.isInteger(next)||next<=offset||next>=totalPages))throw new Error('Paginação inválida.');
            offset=next;
        }while(offset!=null);
        if(rows.size!==expected)throw new Error('Contagem de componentes divergente.');
        return rows;
    }
    async compareCoverage(){
        if(this.coverageDiffDisabled)return;
        this.resetCoverageDiff();const generation=++this.coverageDiffGeneration;this.coverageDiffBusy=true;
        try{
            const a=Number(this.comparisonResult.pre.coverage.count),b=Number(this.comparisonResult.post.coverage.count);
            if(!Number.isInteger(a)||!Number.isInteger(b)||a<0||b<0||a>10000||b>10000)throw new Error('Volume de cobertura inválido.');
            const pre=await this.readCoverageSide('Pre',a,generation);if(!pre||generation!==this.coverageDiffGeneration)return;
            const post=await this.readCoverageSide('Post',b,generation);if(!post||generation!==this.coverageDiffGeneration)return;
            const counts={improved:0,reduced:0,added:0,missing:0,unknown:0,same:0},rows=[];
            const labels={improved:'Melhorou',reduced:'Reduziu',added:'Adicionado',missing:'Ausente no Post',unknown:'Não comparável',same:'Sem alteração'};
            const fmt=v=>v==null?'—':v.toFixed(2)+'%';
            const lines=v=>v?v.covered+' / '+(v.covered+v.uncovered):'—';
            for(const key of new Set([...pre.keys(),...post.keys()])){
                const x=pre.get(key),y=post.get(key),delta=x?.percent!=null&&y?.percent!=null?Math.round((y.percent-x.percent)*100)/100:null;
                const category=!x?'added':!y?'missing':delta==null?'unknown':delta>0?'improved':delta<0?'reduced':'same';
                counts[category]++;rows.push({key,name:y?.name||x.name,kind:y?.kind||x.kind,pre:fmt(x?.percent),post:fmt(y?.percent),preLines:lines(x),postLines:lines(y),delta:delta==null?'—':(delta>0?'+':'')+delta.toFixed(2)+' pp',category,label:labels[category]});
            }
            rows.sort((x,y)=>x.name.localeCompare(y.name));this.coverageDiffResult={counts,rows};
        }catch(e){if(generation===this.coverageDiffGeneration)this.coverageDiffError=e?.body?.message||e?.message||'Comparação de cobertura indisponível.';}
        finally{if(generation===this.coverageDiffGeneration)this.coverageDiffBusy=false;}
    }
    get coverageDiffCounts(){return this.coverageDiffResult?this.coverageDiffOptions.filter(o=>!['changes','all'].includes(o.value)).map(o=>({key:o.value,label:o.label,count:this.coverageDiffResult.counts[o.value]})):[];}
    get coverageDiffFiltered(){const q=this.coverageDiffSearch.trim().toLowerCase();return (this.coverageDiffResult?.rows||[]).filter(r=>(this.coverageDiffFilter==='all'||(this.coverageDiffFilter==='changes'?r.category!=='same':r.category===this.coverageDiffFilter))&&(!q||r.name.toLowerCase().includes(q)));}
    get coverageDiffRows(){return this.coverageDiffFiltered.slice(this.coverageDiffPage*50,this.coverageDiffPage*50+50);}
    get coverageDiffPageText(){return this.coverageDiffFiltered.length?(this.coverageDiffPage+1)+' / '+Math.ceil(this.coverageDiffFiltered.length/50)+' · '+this.coverageDiffFiltered.length+' componentes':'Nenhum componente neste filtro.';}
    get coverageDiffPrevDisabled(){return this.coverageDiffPage===0;}
    get coverageDiffNextDisabled(){return (this.coverageDiffPage+1)*50>=this.coverageDiffFiltered.length;}
    changeCoverageDiffFilter(e){this.coverageDiffFilter=e.detail.value;this.coverageDiffPage=0;}
    changeCoverageDiffSearch(e){this.coverageDiffSearch=e.target.value||'';this.coverageDiffPage=0;}
    previousCoverageDiff(){if(!this.coverageDiffPrevDisabled)this.coverageDiffPage--;}
    nextCoverageDiff(){if(!this.coverageDiffNextDisabled)this.coverageDiffPage++;}
    resetEvidence(){this.evidenceGeneration++;this.evidenceInfo=undefined;this.evidenceBusy=false;this.evidenceError='';this.evidenceSelection='';}
    get evidenceOptions(){return (this.evidenceInfo?.candidates||[]).map(x=>({label:x.name+' · '+x.completedAt,value:x.id}));}
    get evidenceSaved(){return this.evidenceInfo?.saved&&!this.evidenceInfo.saved.otherPair?this.evidenceInfo.saved:null;}
    get evidenceOtherPair(){return this.evidenceInfo?.saved?.otherPair===true;}
    get evidenceSaveDisabled(){return this.evidenceBusy||!this.evidenceSelection||!!this.evidenceInfo?.saved||this.evidenceInfo?.truncated;}
    get evidenceHasCandidates(){return this.evidenceOptions.length>0;}
    get evidenceAmbiguous(){return this.evidenceInfo?.ambiguous===true;}
    get evidenceLink(){return this.evidenceSaved?'/lightning/r/Flosum__Metadata_Log__c/'+this.evidenceSaved.id+'/view':null;}
    changeEvidence(e){this.evidenceSelection=e.detail.value;}
    async findDeployments(){
        if(this.evidenceBusy)return;
        const generation=++this.evidenceGeneration;this.evidenceBusy=true;this.evidenceError='';this.evidenceSelection='';
        try{const result=await deploymentCandidates({branchId:this.recordId,preId:this.preId,postId:this.postId});if(generation===this.evidenceGeneration)this.evidenceInfo=result;}
        catch(e){if(generation===this.evidenceGeneration)this.evidenceError=e?.body?.message||'Consulta de deployments indisponível.';}
        finally{if(generation===this.evidenceGeneration)this.evidenceBusy=false;}
    }
    async saveEvidence(){
        if(this.evidenceSaveDisabled)return;
        const generation=++this.evidenceGeneration;this.evidenceBusy=true;this.evidenceError='';
        try{const saved=await associateDeployment({branchId:this.recordId,preId:this.preId,postId:this.postId,logId:this.evidenceSelection});if(generation===this.evidenceGeneration)this.evidenceInfo={...this.evidenceInfo,saved};}
        catch(e){if(generation===this.evidenceGeneration)this.evidenceError=e?.body?.message||'Vínculo não confirmado.';}
        finally{if(generation===this.evidenceGeneration)this.evidenceBusy=false;}
    }

    get dashboardLabel(){return this.dashboardOpen?'Fechar dashboard':'Abrir dashboard';}
    toggleDashboard(){this.dashboardOpen=!this.dashboardOpen;}
    saveReport(name,data,mime){try{download(this.template.querySelector('a[data-report-download]'),name,data,mime);}catch(e){this.reportError='Não foi possível gerar o arquivo.';}}
    get comparisonExportDisabled(){return !this.comparisonResult||this.comparisonBusy||this.nominalBusy||this.coverageDiffBusy||this.evidenceBusy;}
    exportComparison(){
        if(this.comparisonExportDisabled)return;
        this.reportError='';
        const data={schema:1,generatedAt:new Date().toISOString(),branchId:this.recordId,preId:this.preId,postId:this.postId,
            summary:this.comparisonResult,indicators:this.comparisonRows,
            methodComparison:this.nominalResult||null,coverageComparison:this.coverageDiffResult||null,
            coverageWindow:this.captureWindowWarning,
            deploymentEvidence:this.evidenceSaved||null,deploymentConsulted:!!this.evidenceInfo,
            notes:'Somente comparações já calculadas estão presentes. Null significa não calculado ou não disponível, não ausência de mudanças. Cobertura agregada, não exclusiva do job; vínculo não comprova causalidade.'};
        this.saveReport('DTO-comparacao.json',JSON.stringify(data,null,2),'application/json');
    }
    exportMethodDiff(){
        if(!this.nominalResult)return;
        this.reportError='';
        this.saveReport('DTO-comparacao-metodos.csv',csv(['Pre execução','Post execução','Método','Pre','Post','Classificação'],
            this.nominalResult.rows.map(r=>[this.comparisonPreName,this.comparisonPostName,r.name,r.pre,r.post,r.label])));
    }
    exportCoverageDiff(){
        if(!this.coverageDiffResult)return;
        this.reportError='';
        this.saveReport('DTO-comparacao-cobertura.csv',csv(['Pre execução','Post execução','Componente','Tipo','Pre cobertura','Post cobertura','Pre linhas cobertas/total','Post linhas cobertas/total','Delta pp','Classificação','Pre captura início UTC','Pre captura fim UTC','Post captura início UTC','Post captura fim UTC','Aviso temporal'],
            this.coverageDiffResult.rows.map(r=>[this.comparisonPreName,this.comparisonPostName,r.name,r.kind,r.pre,r.post,r.preLines,r.postLines,r.delta,r.label,this.preCaptureStart,this.preCaptureEnd,this.postCaptureStart,this.postCaptureEnd,this.captureWindowWarning])));
    }
    get canExportMethods(){return this.archiveInfo?.state==='Complete';}
    get canExportCoverage(){return this.snapshotInfo?.state==='Complete';}
    exportArchivedMethods(){return this.exportSnapshot(false);}
    exportArchivedCoverage(){return this.exportSnapshot(true);}
    async exportSnapshot(isCoverage){
        if(this.reportBusy||!(isCoverage?this.canExportCoverage:this.canExportMethods))return;
        const generation=++this.reportGeneration;this.reportBusy=true;this.reportError='';
        const executionId=this.detailRunId,branchId=this.recordId,expected=Number(isCoverage?this.snapshotInfo.count:this.archiveInfo.count),label=this.detailLabel;
        const seen=new Set(),rows=[];let cursor=null,steps=0,characters=0;
        try{
            if(!Number.isInteger(expected)||expected<0||expected>10000)throw new Error('Contagem do arquivo inválida.');
            do{
                if(++steps>200)throw new Error('Limite de páginas excedido.');
                const result=isCoverage?await historicalCoveragePage({branchId,executionId,afterId:cursor}):await executionDetails({branchId,executionId,afterId:cursor});
                if(generation!==this.reportGeneration)return;
                if(result?.source!==(isCoverage?'CoverageArchive':'Archive')||!Array.isArray(result.items)||result.items.length>50)
                    throw new Error('Snapshot indisponível ou página não verificada.');
                for(const item of result.items){
                    const id=item.id;if(!id||seen.has(id))throw new Error('Registro repetido no snapshot.');seen.add(id);
                    const row=isCoverage?[label,item.name,item.kind,item.componentId,item.covered,item.uncovered,item.total,item.percent,result.capturedAt]:
                        [label,item.namespaceName,item.className,item.methodName,item.outcome,item.message,item.stackTrace,result.startTime,result.endTime];
                    characters+=row.reduce((n,v)=>n+String(v??'').length,0);
                    if(characters>15000000)throw new Error('Exportação excede 15 milhões de caracteres. Consulte as páginas individuais.');
                    rows.push(row);
                }
                if(rows.length>expected||result.nextCursor&&result.nextCursor===cursor)throw new Error('Contagem ou cursor inconsistente.');
                cursor=result.nextCursor;
            }while(cursor);
            if(rows.length!==expected)throw new Error('Contagem final divergente; nenhum arquivo parcial foi gerado.');
            const headers=isCoverage?['Execução','Componente','Tipo','ID Apex','Linhas cobertas','Linhas não cobertas','Total','Cobertura %','Captura UTC']:
                ['Execução','Namespace','Classe','Método','Resultado','Mensagem','Stack Trace','Início remoto UTC','Fim remoto UTC'];
            this.saveReport(label+(isCoverage?'-cobertura.csv':'-metodos.csv'),csv(headers,rows));
        }catch(e){if(generation===this.reportGeneration)this.reportError=e?.body?.message||e?.message||'Exportação indisponível.';}
        finally{if(generation===this.reportGeneration)this.reportBusy=false;}
    }
    comparisonOptions(phase){return this.runs.filter(r=>r.ExecutionPhase__c===phase&&['Passed','Failed'].includes(r.State__c)).map(r=>({label:r.Name+' · '+r.targetName+' · '+r.scope+' · '+r.State__c,value:r.Id}));}
    get preOptions(){return this.comparisonOptions('Pre-Deployment');}
    get postOptions(){return this.comparisonOptions('Post-Deployment');}
    get compareDisabled(){return this.comparisonBusy||this.nominalBusy||!this.preId||!this.postId;}
    get comparisonAvailable(){return this.regression&&this.hasRuns;}
    get comparisonRows(){
        if(!this.comparisonResult)return [];
        const {pre,post,methodsDelta,failuresDelta}=this.comparisonResult;
        const duration=(a,b)=>{const x=Date.parse(a),y=Date.parse(b);return Number.isFinite(x)&&Number.isFinite(y)&&y>=x?Math.round((y-x)/1000):null;};
        const format=n=>n==null?'—':n;
        const delta=n=>n==null?'—':n>0?'+'+n:String(n);
        const a=duration(pre.remoteStart,pre.remoteEnd),b=duration(post.remoteStart,post.remoteEnd);
        return [{key:'state',label:'Resultado',pre:pre.state,post:post.state,delta:'—'},
            {key:'methods',label:'Métodos concluídos',pre:format(pre.completed),post:format(post.completed),delta:delta(methodsDelta)},
            {key:'failures',label:'Métodos com falha',pre:format(pre.failed),post:format(post.failed),delta:delta(failuresDelta)},
            {key:'duration',label:'Tempo remoto (s)',pre:format(a),post:format(b),delta:delta(a==null||b==null?null:b-a)},
            {key:'classes',label:'Classes concluídas',pre:format(pre.classesCompleted),post:format(post.classesCompleted),delta:delta(pre.classesCompleted==null||post.classesCompleted==null?null:Number(post.classesCompleted)-Number(pre.classesCompleted))}];
    }
    get comparisonPreName(){return this.comparisonResult?.pre?.name;}
    get comparisonPostName(){return this.comparisonResult?.post?.name;}
    openComparison(){this.closeComparison();this.comparisonOpen=true;}
    closeComparison(){this.resetCoverageDiff();this.resetEvidence();this.resetNominal();this.comparisonGeneration++;this.comparisonOpen=false;this.comparisonBusy=false;this.comparisonError='';this.comparisonResult=undefined;this.preId='';this.postId='';}
    changePre(event){this.resetCoverageDiff();this.resetEvidence();this.resetNominal();this.preId=event.detail.value;this.comparisonResult=undefined;this.comparisonError='';}
    changePost(event){this.resetCoverageDiff();this.resetEvidence();this.resetNominal();this.postId=event.detail.value;this.comparisonResult=undefined;this.comparisonError='';}
    async runComparison(){
        if(this.compareDisabled)return;
        this.resetCoverageDiff();this.resetEvidence();this.resetNominal();const generation=++this.comparisonGeneration;this.comparisonBusy=true;this.comparisonError='';this.comparisonResult=undefined;
        try{const result=await compareExecutions({branchId:this.recordId,preId:this.preId,postId:this.postId});
            if(generation===this.comparisonGeneration)this.comparisonResult=result;
        }catch(e){if(generation===this.comparisonGeneration)this.comparisonError=e?.body?.message||'Não foi possível comparar as execuções.';}
        finally{if(generation===this.comparisonGeneration)this.comparisonBusy=false;}
    }
    async load(){
        this.busy=true;
        try{const rows=await listTargets();this.options=rows.map(row=>({label:row.Name,value:row.Id}));
            try{this.regression=await regressionAvailable()===true;}catch(e){this.regression=false;}
            if(!this.options.length){this.failed=true;this.message='Nenhum target ativo. Configure DTO Test Targets.';}}
        catch(e){this.failed=true;this.message='Não foi possível carregar targets. Verifique permissões.';}
        finally{this.busy=false;}
    }
    changeTarget(event){this.closeCoverage();this.selected=event.detail.value;this.confirmed=false;this.message='';this.failed=false;}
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
        if(this.historyOnly||this.startDisabled)return;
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
            this.runs=rows.map(r=>({...r,targetName:r.Target__r?.Name||'—',isMine:!r.OwnerId||r.OwnerId===USER_ID,canResume:(!r.OwnerId||r.OwnerId===USER_ID)&&r.State__c==='MonitoringPaused',
                canDetails:!!r.RemoteJobId__c&&['Passed','Failed','Aborted','CompletedUnverified'].includes(r.State__c),
                scope:r.TestLevel__c==='RunLocalTests'?'RunLocalTests':(r.ClassName__c||'Escopo não disponível'),
                phaseLabel:r.ExecutionPhase__c||'Fase não informada',coverageLabel:r.CollectCoverage__c===true?'Coleta solicitada':r.CollectCoverage__c===false?'Sem coleta':'Cobertura não informada',
                hasProgress:Number(r.MethodsEnqueued__c)>0,percent:Number(r.MethodsEnqueued__c)>0?Math.min(100,Math.max(0,Math.floor(100*(r.MethodsCompleted__c??0)/r.MethodsEnqueued__c))):0,
                elapsed:this.elapsed(r),
                progress:r.MethodsEnqueued__c!=null?(r.MethodsCompleted__c??0)+' / '+r.MethodsEnqueued__c:'—',
                failures:r.MethodsFailed__c??'—'}));
            if(this.historyOnly&&this.requestedExecutionId&&this.openedRouteId!==this.requestedExecutionId){
                this.openedRouteId=this.requestedExecutionId;
                this.openDetails({currentTarget:{dataset:{id:this.requestedExecutionId}}});
            }}
        catch(e){this.historyError='Não foi possível consultar o histórico.';}
        finally{this.loadingHistory=false;}
    }
    get coverageButtonDisabled(){return this.disabled||!this.recordId||this.coverageBusy;}
    get hasCoverageRows(){return this.coverageRows.length>0;}
    get coveragePreviousDisabled(){return this.coverageBusy||!this.coverageBack.length;}
    get coverageNextDisabled(){return this.coverageBusy||!this.coverageNext;}
    get coveragePageNumber(){return this.coverageBack.length+1;}
    get coverageTargetName(){return this.coverageRunId?(this.runs.find(r=>r.Id===this.coverageRunId)?.targetName||'Target'):(this.options.find(o=>o.value===this.selected)?.label||'Target');}
    get coverageTitle(){return this.coverageRunId?'Cobertura histórica · '+this.coverageTargetName:'Cobertura atual · '+this.coverageTargetName;}
    get coverageDescription(){return this.coverageRunId?'Snapshot local da cobertura agregada, não exclusiva de um Job Apex. Captura paginada, não atômica.':'Cobertura agregada disponível na org. Não é exclusiva de um Job Apex, nem um snapshot histórico. Componentes sem registro de cobertura podem não aparecer.';}
    openCoverage(){if(this.coverageButtonDisabled)return;this.closeCoverage();this.coverageOpen=true;this.loadCoverage(null,[]);}
    closeCoverage(){this.coverageRunId=undefined;this.coverageGeneration++;this.coverageOpen=false;this.coverageBusy=false;this.coverageError='';this.coverageRows=[];this.coverageNext=null;this.coverageCursor=null;this.coverageBack=[];this.coverageAt='';}
    nextCoverage(){if(!this.coverageNextDisabled)this.loadCoverage(this.coverageNext,[...this.coverageBack,this.coverageCursor]);}
    previousCoverage(){if(!this.coveragePreviousDisabled)this.loadCoverage(this.coverageBack[this.coverageBack.length-1],this.coverageBack.slice(0,-1));}
    async loadCoverage(cursor,back){
        const generation=++this.coverageGeneration;
        this.coverageBusy=true;this.coverageError='';
        try{
            const result=this.coverageRunId?await historicalCoveragePage({branchId:this.recordId,executionId:this.coverageRunId,afterId:cursor}):await coveragePage({branchId:this.recordId,targetId:this.selected,afterId:cursor});
            if(generation!==this.coverageGeneration)return;
            this.coverageRows=(result.items||[]).map(r=>({...r,name:r.name||r.componentId,
                percentLabel:r.percent==null?'N/A':Number(r.percent).toFixed(2)+'%',
                hasPercent:r.percent!=null,barPercent:r.percent==null?0:Number(r.percent)}));
            this.coverageNext=result.nextCursor;this.coverageCursor=cursor;this.coverageBack=back;this.coverageAt=result.capturedAt;
        }catch(e){if(generation===this.coverageGeneration)this.coverageError=e?.body?.message||'Não foi possível consultar a cobertura.';}
        finally{if(generation===this.coverageGeneration)this.coverageBusy=false;}
    }
    get archiveCollecting(){return this.archiveInfo?.state==='Collecting';}
    get detailOwned(){return this.runs.find(r=>r.Id===this.detailRunId)?.isMine!==false;}
    get canArchive(){return this.detailOwned&&!!this.archiveInfo&&['NotArchived','Paused','Collecting'].includes(this.archiveInfo.state);}
    get archiveDisabled(){return this.archiveBusy||this.detailBusy;}
    get archiveLabel(){return this.archiveInfo?.state==='NotArchived'?'Arquivar resultados':'Verificar / retomar arquivo';}
    get archiveText(){const a=this.archiveInfo;if(!a)return '—';const labels={NotArchived:'Não arquivado',Collecting:'Arquivando',Paused:'Pausado',Incomplete:'Incompleto',Complete:'Arquivado'};return (labels[a.state]||a.state)+' · '+a.count+' / '+(a.expected??'—')+' métodos · '+a.pages+' páginas';}
    get sourceLabel(){return this.detailSummary?.source==='Archive'?'Snapshot local verificado':'Consulta ao histórico remoto';}
    get hasDetails(){return !!this.detailRunId;}
    get hasDetailRows(){return this.detailRows.length>0;}
    get previousDisabled(){return this.detailBusy||!this.detailBack.length;}
    get nextDisabled(){return this.detailBusy||!this.detailNext;}
    get detailPage(){return this.detailBack.length+1;}
    get remoteDuration(){
        const start=Date.parse(this.detailSummary?.startTime),end=Date.parse(this.detailSummary?.endTime);
        if(!Number.isFinite(start)||!Number.isFinite(end)||end<start)return 'Não disponível';
        const sec=Math.floor((end-start)/1000);return `${Math.floor(sec/3600)}h ${Math.floor(sec%3600/60)}m ${sec%60}s`;
    }
    get detailLabel(){return this.runs.find(r=>r.Id===this.detailRunId)?.Name||'Execução';}
    get expectedDetailMethods(){return this.detailSummary?.expectedMethods??'—';}
    get remoteDetailMethods(){return this.detailSummary?.remoteMethods??'—';}
    get detailClasses(){return (this.detailSummary?.classesCompleted??'—')+' / '+(this.detailSummary?.classesEnqueued??'—');}
    openDetails(event){
        this.closeDetails();this.detailRunId=event.currentTarget.dataset.id;
        this.loadDetails(null,[]);this.refreshArchive();this.refreshManagement();
    }
    closeDetails(){
        this.reportGeneration++;this.reportBusy=false;this.reportError='';
        if(this.coverageRunId)this.closeCoverage();
        this.managementGeneration++;this.snapshotInfo=undefined;this.managementBusy=false;this.managementError='';this.retentionDays='0';
        this.archiveInfo=undefined;this.archiveBusy=false;this.archiveError='';this.archivePoll=false;
        this.detailGeneration++;this.detailRunId=undefined;this.detailRows=[];this.detailSummary=undefined;
        this.detailError='';this.detailBusy=false;this.detailCursor=null;this.detailNext=null;this.detailBack=[];
    }
    get snapshotCollecting(){return this.snapshotInfo?.state==='Collecting';}
    get canCapture(){return this.detailOwned&&!!this.snapshotInfo&&['NotArchived','Paused','Collecting'].includes(this.snapshotInfo.state);}
    get canReadHistorical(){return this.snapshotInfo?.state==='Complete';}
    get snapshotText(){const s=this.snapshotInfo;if(!s)return '—';const labels={NotArchived:'Não capturada',Collecting:'Capturando',Paused:'Pausada',Incomplete:'Incompleta',Complete:'Capturada'};return (labels[s.state]||s.state)+' · '+s.count+' componentes · '+s.pages+' páginas';}
    get storageText(){const s=this.snapshotInfo;if(!s)return '—';const bytes=s.visibleBytes;const size=bytes==null?'Tamanho indisponível':bytes<1024?bytes+' B':bytes<1048576?(bytes/1024).toFixed(2)+' KiB':(bytes/1048576).toFixed(2)+' MiB';return size+' · '+(s.visibleFiles??'—')+' / '+s.fileCount+' arquivos acessíveis'+(s.sizeComplete?'':' · inventário parcial');}
    get retentionDue(){return this.snapshotInfo?.retention?.due===true;}
    get retentionReview(){return this.snapshotInfo?.retention?.reviewAt;}
    get captureLabel(){return this.snapshotInfo?.state==='NotArchived'?'Capturar cobertura atual':'Verificar / retomar cobertura';}
    async refreshManagement(){
        if(!this.detailRunId||this.managementBusy)return;
        const generation=++this.managementGeneration;
        const initial=!this.snapshotInfo;this.managementBusy=true;this.managementError='';
        try{
            const result=await snapshotManagement({branchId:this.recordId,executionId:this.detailRunId});
            if(generation!==this.managementGeneration)return;
            this.snapshotInfo=result;
            if(initial)this.retentionDays=String(result?.retention?.days??0);
        }catch(e){if(generation===this.managementGeneration)this.managementError=e?.body?.message||'Gestão dos snapshots indisponível.';}
        finally{if(generation===this.managementGeneration)this.managementBusy=false;}
    }
    async requestCoverageSnapshot(){
        if(this.managementBusy||!this.canCapture)return;
        const generation=++this.managementGeneration;this.managementBusy=true;this.managementError='';
        try{
            const result=await captureCoverage({branchId:this.recordId,executionId:this.detailRunId});
            if(generation===this.managementGeneration)this.snapshotInfo={...this.snapshotInfo,...result};
        }catch(e){if(generation===this.managementGeneration)this.managementError=e?.body?.message||'Captura indisponível.';}
        finally{if(generation===this.managementGeneration){this.managementBusy=false;this.refreshManagement();}}
    }
    openHistoricalCoverage(){
        if(!this.canReadHistorical)return;
        this.closeCoverage();this.coverageRunId=this.detailRunId;this.coverageOpen=true;this.loadCoverage(null,[]);
    }
    changeRetention(event){this.retentionDays=event.detail.value;}
    async persistRetention(){
        if(this.managementBusy||!this.snapshotInfo?.canManageRetention)return;
        const generation=++this.managementGeneration;this.managementBusy=true;this.managementError='';
        try{
            const policy=await saveRetention({branchId:this.recordId,executionId:this.detailRunId,days:Number(this.retentionDays)});
            if(generation===this.managementGeneration)this.snapshotInfo={...this.snapshotInfo,retention:policy};
        }catch(e){if(generation===this.managementGeneration)this.managementError=e?.body?.message||'Não foi possível salvar a política.';}
        finally{if(generation===this.managementGeneration)this.managementBusy=false;}
    }
    async refreshArchive(){
        if(!this.detailRunId||this.archivePoll)return;
        const id=this.detailRunId,branch=this.recordId;this.archivePoll=true;
        try{
            const previous=this.archiveInfo?.state;
            const result=await archiveStatus({branchId:branch,executionId:id});
            if(this.detailRunId!==id||this.recordId!==branch)return;
            this.archiveInfo=result;
            if(result?.state==='Complete'&&(previous==='Collecting'||this.detailSummary?.source==='Remote')&&!this.detailBusy)await this.loadDetails(null,[]);
        }catch(e){if(this.detailRunId===id)this.archiveError=e?.body?.message||'Status do arquivo indisponível.';}
        finally{if(this.detailRunId===id)this.archivePoll=false;}
    }
    async requestArchive(){
        if(this.archiveDisabled||!this.canArchive)return;
        const id=this.detailRunId,branch=this.recordId;this.archiveBusy=true;this.archiveError='';
        try{
            const result=await archiveExecution({branchId:branch,executionId:id});
            if(this.detailRunId!==id||this.recordId!==branch)return;
            this.archiveInfo=result;
            if(result?.state==='Complete')await this.loadDetails(null,[]);
        }catch(e){if(this.detailRunId===id)this.archiveError=e?.body?.message||'Não foi possível iniciar o arquivo.';}
        finally{if(this.detailRunId===id)this.archiveBusy=false;}
    }
    nextDetails(){if(!this.nextDisabled)this.loadDetails(this.detailNext,[...this.detailBack,this.detailCursor]);}
    previousDetails(){if(!this.previousDisabled)this.loadDetails(this.detailBack[this.detailBack.length-1],this.detailBack.slice(0,-1));}
    async loadDetails(cursor,back){
        const generation=++this.detailGeneration;
        this.detailBusy=true;this.detailError='';
        try{
            const result=await executionDetails({branchId:this.recordId,executionId:this.detailRunId,afterId:cursor});
            if(generation!==this.detailGeneration)return;
            this.detailRows=(result.items||[]).map(r=>({...r,
                qualifiedClass:[r.namespaceName,r.className].filter(Boolean).join('.')||'Classe indisponível',
                outcomeLabel:r.outcome||'Não informado',
                hasFailure:!!(r.message||r.stackTrace),message:r.message||'',stackTrace:r.stackTrace||''}));
            this.detailSummary=result;this.detailNext=result.nextCursor;this.detailCursor=cursor;this.detailBack=back;
        }catch(e){if(generation===this.detailGeneration)this.detailError=e?.body?.message||'Não foi possível consultar os detalhes.';}
        finally{if(generation===this.detailGeneration)this.detailBusy=false;}
    }
    elapsed(run){const start=Date.parse(run.CreatedDate);const end=run.CompletedAt__c?Date.parse(run.CompletedAt__c):Date.now();if(!Number.isFinite(start)||!Number.isFinite(end))return '—';const sec=Math.max(0,Math.floor((end-start)/1000));return `${Math.floor(sec/3600)}h ${Math.floor(sec%3600/60)}m ${sec%60}s`;}
    async resume(event){
        if(this.busy)return;this.busy=true;this.failed=false;
        try{await resumeMonitoring({executionId:event.target.dataset.id});this.message='Monitoramento solicitado.';await this.refresh();}
        catch(e){this.failed=true;this.message=e?.body?.message||'Não foi possível retomar.';}
        finally{this.busy=false;}
    }
}
