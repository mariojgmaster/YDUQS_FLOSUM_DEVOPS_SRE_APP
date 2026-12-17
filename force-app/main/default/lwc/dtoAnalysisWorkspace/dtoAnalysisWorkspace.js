import { LightningElement, api } from 'lwc';
import operate from '@salesforce/customPermission/DTO_Operate';
import historyEndpoint from '@salesforce/apex/DTO_ExecutionController.appHistoryPage';
import compare from '@salesforce/apex/DTO_ExecutionController.compareExecutions';
import methodIndex from '@salesforce/apex/DTO_ExecutionController.compareMethodIndex';
import coverageIndex from '@salesforce/apex/DTO_ExecutionController.compareCoverageIndex';
import candidates from '@salesforce/apex/DTO_ExecutionController.deploymentCandidates';
import associate from '@salesforce/apex/DTO_ExecutionController.associateDeployment';
import currentPage from '@salesforce/apex/DTO_ExecutionController.appCurrentCoveragePage';
import historicalIndex from '@salesforce/apex/DTO_ExecutionController.appCoverageIndex';
import snapshotStatus from '@salesforce/apex/DTO_ExecutionController.snapshotManagement';
import archiveStatus from '@salesforce/apex/DTO_ExecutionController.archiveStatus';
import resultPage from '@salesforce/apex/DTO_ExecutionController.executionDetails';
import snapshotPage from '@salesforce/apex/DTO_ExecutionController.historicalCoveragePage';
import listTargets from '@salesforce/apex/DTO_ConnectionController.listTargets';
import {historyPages,offsetPages,coverageRows,currentCoveragePages,methodDiff,coverageDiff,comparisonRows,METHOD_LABELS,COVERAGE_LABELS,filterHistory,historyCsv,indicators,checkedJson,methodDiffCsv,coverageDiffCsv,archiveCsv} from 'c/dtoAnalysisData';
import {download} from 'c/dtoReportUtils';
const opt=(label,value)=>({label,value});
const all=opt('Todos','all');
const options=(rows,id,label)=>[...new Map(rows.filter(r=>r[id]).map(r=>[r[id],opt(r[label]||r[id],r[id])])).values()].sort((a,b)=>a.label.localeCompare(b.label));
const completed=r=>r.confirmed&&['Passed','Failed'].includes(r.state);
const reports=[
    {id:'history',title:'Histórico de execuções',format:'CSV',description:'Execuções visíveis no período e filtros selecionados.'},
    {id:'indicators',title:'Indicadores',format:'JSON',description:'Indicadores, tendência e distribuição por target.'},
    {id:'comparison',title:'Comparação consolidada',format:'JSON',description:'Resumo Pre × Post e seções selecionadas.'},
    {id:'methods',title:'Comparação de métodos',format:'CSV',description:'Diferenças nominais entre dois arquivos completos.'},
    {id:'coverage',title:'Comparação de cobertura',format:'CSV',description:'Variação por componente em pontos percentuais.'},
    {id:'archiveMethods',title:'Métodos arquivados',format:'CSV',description:'Resultados individuais, mensagens e stack traces arquivados.'},
    {id:'archiveCoverage',title:'Cobertura arquivada',format:'CSV',description:'Linhas e percentual do snapshot histórico.'}
];
const message=e=>e?.body?.message||e?.message||'Não foi possível concluir a consulta.';
const requireComplete=s=>{if(s?.state!=='Complete')throw new Error('Snapshot indisponível ou incompleto. Conclua a coleta na execução.');};
export default class DtoAnalysisWorkspace extends LightningElement {
    @api mode='comparison';
    days='30';history=[];targets=[];historyReady=false;busy=false;error='';progress='';success='';generation=0;
    branch='';pairTarget='';preId='';postId='';summary=null;methods=null;coverageComparison=null;evidence=null;logId='';confirmed=false;
    comparisonTab='summary'; coverageTab='current'; coverageTarget='';coverageRun='';coverageResult=null;
    reportType='history';reportBranch='all';reportTarget='all';reportState='all';reportPhase='all';archiveTarget='';archiveRun='';
    includeMethods=false;includeCoverage=false;includeEvidence=false;search='';category='all';kind='all';page=1;
    get allowed(){return !!operate;}
    get comparisonMode(){return this.mode==='comparison';} get coverageMode(){return this.mode==='coverage';} get reportsMode(){return this.mode==='reports';}
    get title(){return this.comparisonMode?'Comparações':this.coverageMode?'Code Coverage':'Relatórios';}
    get subtitle(){return this.comparisonMode?'Compare execuções Pre e Post da mesma Branch e target.':this.coverageMode?'Consulte cobertura agregada atual ou snapshots arquivados.':'Exporte somente dados autorizados em CSV e JSON.';}
    connectedCallback(){if(this.allowed)this.refresh();}
    disconnectedCallback(){this.generation++;}
    async work(fn){if(this.busy)return;const g=++this.generation;this.busy=true;this.error='';this.success='';this.progress='Processando…';const alive=()=>g===this.generation&&this.isConnected;try{await fn(alive);}catch(e){if(alive())this.error=message(e);}finally{if(alive()){this.busy=false;this.progress='';}}}
    tick= n=>{this.progress=n+' registros lidos…';};
    refresh(){return this.work(async alive=>{this.historyReady=false;this.history=[];this.targets=[];this.resetPair();this.resetCoverage();this.archiveTarget='';this.archiveRun='';this.reportBranch='all';this.reportTarget='all';const h=await historyPages(historyEndpoint,this.days,alive,this.tick);const t=this.coverageMode?await listTargets():[];if(alive()){this.history=h.rows;this.targets=Array.isArray(t)?t:[];this.historyReady=true;}});}
    resetFilters(){this.search='';this.category='all';this.kind='all';this.page=1;}
    resetPair(){this.branch='';this.pairTarget='';this.preId='';this.postId='';this.clearPair();}
    clearPair(){this.summary=null;this.methods=null;this.coverageComparison=null;this.evidence=null;this.logId='';this.confirmed=false;this.comparisonTab='summary';this.error='';this.success='';this.resetFilters();}
    resetCoverage(){this.coverageTarget='';this.coverageRun='';this.coverageResult=null;this.resetFilters();}
    get periods(){return [7,30,90,180,365,730].map(n=>opt(n+' dias',String(n)));}
    changePeriod(e){this.days=e.detail.value;this.refresh();}
    get branchOptions(){return options(this.history.filter(completed),'branchId','branchName');}
    get pairTargetOptions(){return options(this.history.filter(r=>completed(r)&&r.branchId===this.branch),'targetId','targetName');}
    runOptions(rows){return rows.map(r=>opt([r.name,r.phase,r.state,r.createdAt?.slice(0,10)].filter(Boolean).join(' · '),r.id));}
    get pairRows(){return this.history.filter(r=>completed(r)&&r.branchId===this.branch&&r.targetId===this.pairTarget);}
    get preOptions(){return this.runOptions(this.pairRows.filter(r=>r.phase==='Pre-Deployment'));}
    get postOptions(){return this.runOptions(this.pairRows.filter(r=>r.phase==='Post-Deployment'));}
    get pairTargetDisabled(){return this.busy||!this.branch;}
    get pairRunDisabled(){return this.busy||!this.pairTarget;}
    get pairDisabled(){return this.busy||!this.historyReady||!this.branch||!this.pairTarget||!this.preId||!this.postId;}
    get pairArgs(){return {branchId:this.branch,preId:this.preId,postId:this.postId};}
    get showPairForm(){return this.comparisonMode||this.reportsMode&&this.pairReport;}
    changeBranch(e){this.branch=e.detail.value;this.pairTarget='';this.preId='';this.postId='';this.clearPair();}
    changePairTarget(e){this.pairTarget=e.detail.value;this.preId='';this.postId='';this.clearPair();}
    changePre(e){this.preId=e.detail.value;this.clearPair();}
    changePost(e){this.postId=e.detail.value;this.clearPair();}
    async readPair(){const s=await compare(this.pairArgs);if(!s?.pre||!s?.post)throw new Error('Resumo indisponível.');return s;}
    runComparison(){if(this.pairDisabled)return;this.clearPair();return this.work(async alive=>{const s=await this.readPair();if(alive())this.summary=s;});}
    get summaryRows(){return this.summary?comparisonRows(this.summary):[];}
    get methodAvailable(){return this.summary?.pre?.archiveState==='Complete'&&this.summary?.post?.archiveState==='Complete';}
    get diffCoverageAvailable(){return this.summary?.pre?.coverage?.state==='Complete'&&this.summary?.post?.coverage?.state==='Complete';}
    get methodDisabled(){return this.busy||!this.methodAvailable;}
    get diffCoverageDisabled(){return this.busy||!this.diffCoverageAvailable;}
    async readMethods(s,alive){if(s.pre.archiveState!=='Complete'||s.post.archiveState!=='Complete')throw new Error('Arquive as duas execuções antes de comparar métodos.');const a=await offsetPages(methodIndex,{...this.pairArgs,side:'Pre'},s.pre.completed,alive,this.tick);const b=await offsetPages(methodIndex,{...this.pairArgs,side:'Post'},s.post.completed,alive,this.tick);return methodDiff(a,b);}
    async readCoverageDiff(s,alive){requireComplete(s.pre.coverage);requireComplete(s.post.coverage);const a=await offsetPages(coverageIndex,{...this.pairArgs,side:'Pre'},s.pre.coverage.count,alive,this.tick);const b=await offsetPages(coverageIndex,{...this.pairArgs,side:'Post'},s.post.coverage.count,alive,this.tick);return coverageDiff(a,b);}
    loadMethods(){if(this.methodDisabled)return;return this.work(async alive=>{this.methods=null;const s=await this.readPair(),r=await this.readMethods(s,alive);if(alive()){this.summary=s;this.methods=r;this.resetFilters();}});}
    loadCoverageDiff(){if(this.diffCoverageDisabled)return;return this.work(async alive=>{this.coverageComparison=null;const s=await this.readPair(),r=await this.readCoverageDiff(s,alive);if(alive()){this.summary=s;this.coverageComparison=r;this.resetFilters();}});}
    changeComparisonTab(e){if(this.comparisonTab!==e.target.value){this.comparisonTab=e.target.value;this.resetFilters();}}
    get methodTab(){return this.comparisonTab==='methods';}
    get coverageDiffTab(){return this.comparisonTab==='coverage';}
    get methodCounts(){return Object.entries(METHOD_LABELS).map(([key,label])=>({key,label,value:this.methods?.counts[key]??'—'}));}
    get coverageCounts(){return Object.entries(COVERAGE_LABELS).map(([key,label])=>({key,label,value:this.coverageComparison?.counts[key]??'—'}));}
    get categoryOptions(){return [all,...Object.entries(this.methodTab?METHOD_LABELS:COVERAGE_LABELS).map(([key,label])=>opt(label,key))];}
    get kinds(){return [all,opt('Classe Apex','Apex Class'),opt('Trigger Apex','Apex Trigger'),opt('Apex (tipo não informado)','Apex')];}
    get displayRows(){const rows=this.coverageMode?this.coverageResult?.rows:this.methodTab?this.methods?.rows:this.coverageComparison?.rows;const q=this.search.trim().toLowerCase();return (rows||[]).filter(r=>(!q||r.name.toLowerCase().includes(q))&&(this.category==='all'||r.category===this.category)&&(this.kind==='all'||r.kind===this.kind));}
    get pageRows(){return this.displayRows.slice((this.page-1)*50,this.page*50);}
    get pageInfo(){return this.displayRows.length+' registros · página '+this.page+' de '+Math.max(1,Math.ceil(this.displayRows.length/50));}
    get prevDisabled(){return this.page<=1||this.busy;}
    get nextDisabled(){return this.page*50>=this.displayRows.length||this.busy;}
    next(){if(!this.nextDisabled)this.page++;}
    prev(){if(!this.prevDisabled)this.page--;}
    changeSearch(e){this.search=e.target.value||'';this.page=1;}
    changeCategory(e){this.category=e.detail.value;this.page=1;}
    changeKind(e){this.kind=e.detail.value;this.page=1;}
    findDeployments(){return this.work(async alive=>{this.evidence=null;this.logId='';this.confirmed=false;const result=await candidates(this.pairArgs);if(alive())this.evidence=result;});}
    get candidateOptions(){return (this.evidence?.candidates||[]).map(r=>opt(r.name+' · '+r.startedAt+' → '+r.completedAt,r.id));}
    get evidenceLocked(){return this.busy||!!this.evidence?.saved||!!this.evidence?.truncated;}
    get associationDisabled(){return this.evidenceLocked||!this.logId||!this.confirmed;}
    get savedEvidence(){return this.evidence?.saved;}
    get savedHref(){return this.savedEvidence?.id?'/lightning/r/Flosum__Metadata_Log__c/'+this.savedEvidence.id+'/view':null;}
    changeLog(e){this.logId=e.detail.value;this.confirmed=false;}
    changeConfirmed(e){this.confirmed=e.target.checked;}
    linkDeployment(){if(this.associationDisabled)return;return this.work(async alive=>{await associate({...this.pairArgs,logId:this.logId});const result=await candidates(this.pairArgs);if(alive()){this.evidence=result;this.confirmed=false;this.success='Vínculo histórico confirmado.';}});}
    get historical(){return this.coverageTab==='historical';}
    get coverageTargetOptions(){return this.historical?options(this.history.filter(completed),'targetId','targetName'):this.targets.map(t=>opt(t.Name,t.Id));}
    get coverageRunOptions(){return this.runOptions(this.history.filter(r=>completed(r)&&r.targetId===this.coverageTarget));}
    get coverageRunDisabled(){return this.busy||!this.coverageTarget;}
    get consultDisabled(){return this.busy||!this.coverageTarget||this.historical&&!this.coverageRun;}
    changeCoverageTab(e){if(this.coverageTab!==e.target.value){this.coverageTab=e.target.value;this.resetCoverage();this.error='';this.success='';}}
    changeCoverageTarget(e){this.coverageTarget=e.detail.value;this.coverageRun='';this.coverageResult=null;this.error='';this.resetFilters();}
    changeCoverageRun(e){this.coverageRun=e.detail.value;this.coverageResult=null;this.error='';this.resetFilters();}
    get selectedCoverageRun(){return this.history.find(r=>r.id===this.coverageRun);}
    consultCoverage(){if(this.consultDisabled)return;return this.work(async alive=>{this.coverageResult=null;let result;if(this.historical){const run=this.selectedCoverageRun;if(!run)throw new Error('Execução indisponível.');const args={branchId:run.branchId,executionId:run.id};const s=await snapshotStatus(args);requireComplete(s);const raw=await offsetPages(historicalIndex,args,s.count,alive,this.tick);result={rows:coverageRows(raw),first:s.firstCapturedAt,last:s.lastCapturedAt};}else result=await currentCoveragePages(currentPage,this.coverageTarget,alive,this.tick);if(alive()){this.coverageResult=result;this.resetFilters();}});}
    get coverageSummary(){const rows=this.coverageResult?.rows||[];const covered=rows.reduce((n,r)=>n+r.covered,0),total=rows.reduce((n,r)=>n+r.total,0);return {components:rows.length,covered,total,percent:total?(100*covered/total).toFixed(2)+'%':'N/A'};}
    get coverageExportDisabled(){return this.busy||!this.historical||!this.coverageResult;}
    get reportCards(){return reports.map(r=>({...r,css:r.id===this.reportType?'report-card selected':'report-card'}));}
    get selectedReport(){return reports.find(r=>r.id===this.reportType);}
    get pairReport(){return ['comparison','methods','coverage'].includes(this.reportType);}
    get historyReport(){return ['history','indicators'].includes(this.reportType);}
    get archiveReport(){return ['archiveMethods','archiveCoverage'].includes(this.reportType);}
    get consolidatedReport(){return this.reportType==='comparison';}
    get reportBranchOptions(){return [all,...options(this.history,'branchId','branchName')];}
    get reportTargetOptions(){return [all,...options(this.history.filter(r=>this.reportBranch==='all'||r.branchId===this.reportBranch),'targetId','targetName')];}
    get reportStateOptions(){return [all,...options(this.history,'state','state')];}
    get reportPhaseOptions(){return [all,...options(this.history,'phase','phase')];}
    get archiveTargetOptions(){return options(this.history.filter(completed),'targetId','targetName');}
    get archiveRunOptions(){return this.runOptions(this.history.filter(r=>completed(r)&&r.targetId===this.archiveTarget));}
    get archiveRunDisabled(){return this.busy||!this.archiveTarget;}
    get reportDisabled(){return this.busy||!this.historyReady||this.pairReport&&this.pairDisabled||this.archiveReport&&!this.archiveRun;}
    chooseReport(e){if(this.busy)return;this.reportType=e.currentTarget.dataset.type;this.error='';this.success='';}
    changeReportBranch(e){this.reportBranch=e.detail.value;this.reportTarget='all';}
    changeReportTarget(e){this.reportTarget=e.detail.value;}
    changeReportState(e){this.reportState=e.detail.value;}
    changeReportPhase(e){this.reportPhase=e.detail.value;}
    changeArchiveTarget(e){this.archiveTarget=e.detail.value;this.archiveRun='';}
    changeArchiveRun(e){this.archiveRun=e.detail.value;}
    changeIncludeMethods(e){this.includeMethods=e.target.checked;}
    changeIncludeCoverage(e){this.includeCoverage=e.target.checked;}
    changeIncludeEvidence(e){this.includeEvidence=e.target.checked;}
    async archiveFor(run,isCoverage,alive){if(!run)throw new Error('Execução indisponível.');const args={branchId:run.branchId,executionId:run.id};const s=await (isCoverage?snapshotStatus:archiveStatus)(args);requireComplete(s);if(!isCoverage&&(s.expected==null||Number(s.expected)!==Number(s.count)))throw new Error('Contagem do arquivo não confirmada.');return archiveCsv(isCoverage?snapshotPage:resultPage,args,s.count,run.name,isCoverage,alive,this.tick);}
    save(name,content,json,alive){if(!alive())return;download(this.template.querySelector('[data-download]'),name+(json?'.json':'.csv'),content,json?'application/json':'text/csv;charset=utf-8');this.success='Relatório gerado com sucesso.';}
    async pairReportData(type,alive){const s=await this.readPair();if(type==='methods')return methodDiffCsv(s,await this.readMethods(s,alive));if(type==='coverage')return coverageDiffCsv(s,await this.readCoverageDiff(s,alive));const m=this.reportsMode?this.includeMethods:!!this.methods,c=this.reportsMode?this.includeCoverage:!!this.coverageComparison,e=this.reportsMode?this.includeEvidence:!!this.evidence;
        return checkedJson({schema:1,generatedAt:new Date().toISOString(),...this.pairArgs,summary:s,indicators:comparisonRows(s),methodComparison:m?await this.readMethods(s,alive):null,coverageComparison:c?await this.readCoverageDiff(s,alive):null,deploymentEvidence:e?await candidates(this.pairArgs):null,deploymentConsulted:e,notes:'Cobertura agregada, captura não atômica; ausência não significa zero. Vínculo de deployment não prova causalidade.'});}
    generateReport(){if(this.reportDisabled)return;return this.work(async alive=>{const type=this.reportType;let content,json=['indicators','comparison'].includes(type);if(this.historyReport){const h=await historyPages(historyEndpoint,this.days,alive,this.tick);const filters={branch:this.reportBranch,target:this.reportTarget,state:this.reportState,phase:this.reportPhase};content=json?checkedJson(indicators(h,filters)):historyCsv(filterHistory(h.rows,filters),h.asOf);}else if(this.archiveReport){content=await this.archiveFor(this.history.find(r=>r.id===this.archiveRun),type==='archiveCoverage',alive);}else content=await this.pairReportData(type,alive);this.save('DTO-'+type,content,json,alive);});}
    exportComparison(){return this.work(async alive=>this.save('DTO-comparacao',await this.pairReportData('comparison',alive),true,alive));}
    exportMethods(){return this.work(async alive=>this.save('DTO-metodos-diferencas',await this.pairReportData('methods',alive),false,alive));}
    exportCoverageDiff(){return this.work(async alive=>this.save('DTO-cobertura-diferencas',await this.pairReportData('coverage',alive),false,alive));}
    exportCoverage(){if(this.coverageExportDisabled)return;return this.work(async alive=>this.save('DTO-cobertura-arquivada',await this.archiveFor(this.selectedCoverageRun,true,alive),false,alive));}
}
