import {LightningElement,wire} from 'lwc';
import {NavigationMixin,CurrentPageReference} from 'lightning/navigation';
import hasDto from '@salesforce/customPermission/DTO_Operate';
import branchCapabilities from '@salesforce/apex/DTO_ExecutionController.branchCapabilities';
import appDetailSummary from '@salesforce/apex/DTO_ExecutionController.appDetailSummary';
import appMethodIndex from '@salesforce/apex/DTO_ExecutionController.appMethodIndex';
import appMethodDetail from '@salesforce/apex/DTO_ExecutionController.appMethodDetail';
import appCoverageIndex from '@salesforce/apex/DTO_ExecutionController.appCoverageIndex';
import branchLiveProgress from '@salesforce/apex/DTO_ExecutionController.branchLiveProgress';
import archiveStatus from '@salesforce/apex/DTO_ExecutionController.archiveStatus';
import migrateHistoricalArchive from '@salesforce/apex/DTO_ExecutionController.migrateHistoricalArchive';
import archiveExecution from '@salesforce/apex/DTO_ExecutionController.archiveExecution';
import snapshotManagement from '@salesforce/apex/DTO_ExecutionController.snapshotManagement';
import captureCoverage from '@salesforce/apex/DTO_ExecutionController.captureCoverage';
import resumeMonitoring from '@salesforce/apex/DTO_ExecutionController.resumeMonitoring';
import executionDetails from '@salesforce/apex/DTO_ExecutionController.executionDetails';
import {csv,download} from 'c/dtoReportUtils';
const TERMINAL=new Set(['Passed','Failed','Aborted','CompletedUnverified']);
const ACTIVE=new Set(['Requested','Queued','Running']);
const ALL={label:'Todos',value:'all'};
const opt=(label,value)=>({label,value});
const text=v=>v==null||v===''?'—':String(v);
const duration=ms=>{if(ms==null||!Number.isFinite(Number(ms))||Number(ms)<0)return 'Indisponível';const n=Math.floor(Number(ms)/1000);return (Math.floor(n/3600)?Math.floor(n/3600)+'h ':'')+Math.floor(n%3600/60)+'m '+n%60+'s';};
const statusLabel=s=>({Complete:'Completo',NotArchived:'Não arquivado',Collecting:'Em andamento',Paused:'Pausado',Incomplete:'Incompleto',Failed:'Falha',Unavailable:'Indisponível'}[s]||text(s));
const tag=s=>'badge '+(s==='Passed'||s==='Pass'||s==='Complete'?'good':s==='Failed'||s==='Fail'||s==='CompileFail'||s==='Incomplete'||s==='OperationalError'?'bad':s==='Running'||s==='Queued'||s==='Collecting'||s==='MonitoringPaused'?'working':'neutral');
const MSG='Snapshot indisponível ou integridade não confirmada.';
const isCount=n=>Number.isInteger(Number(n))&&n!==null&&n!==''&&Number(n)>=0;
function qualified(r){return [r.namespaceName,r.className].filter(Boolean).join('.')||'Classe não informada';}
function methodRow(r){return {...r,key:r.id,qualified:qualified(r),outcome:text(r.outcome),outcomeClass:tag(r.outcome),duration:'—'};}
function normalizeCoverage(r){if(!r.id||!r.componentId||!r.name||!isCount(r.covered)||!isCount(r.uncovered)||!isCount(r.total)||Number(r.total)!==Number(r.covered)+Number(r.uncovered))throw new Error(MSG);const pct=Number(r.total)===0?null:100*Number(r.covered)/Number(r.total);return {...r,key:r.id,percentLabel:pct===null?'N/A':pct.toFixed(2)+'%',barStyle:'width:'+(pct??0)+'%',barClass:'bar '+(pct!==null&&pct<75?'low':'high')};}
export default class DtoExecutionWorkspace extends NavigationMixin(LightningElement) {
    route;branchId;executionId;run;ready=false;loading=false;legacy=false;generation=0;error='';timing;timer;
    activeTab='summary';methods=[];coverage=[];methodReady=false;coverageReady=false;methodBusy=false;coverageBusy=false;methodError='';coverageError='';methodLoaded=0;coverageLoaded=0;
    methodSearch='';outcome='all';methodMode='grouped';methodPage=0;groupPage=0;expanded={};coverageSearch='';coverageKind='all';coveragePage=0;
    storageBusy=false;archiveInfo;coverageInfo;archiveError='';storageError='';actionBusy=false;actionMessage='';actionError='';exportBusy=false;exportError='';
    selectedMethod;detailBusy=false;detailError='';trace;detailGeneration=0;remoteRows=[];remoteNext;remoteCursor;remoteBusy=false;remoteError='';remoteOpen=false;
    methodModeOptions=[opt('Agrupado','grouped'),opt('Lista plana','flat')];
    @wire(CurrentPageReference)
    readRoute(page){
        if(!page)return;
        this.route={...(page.state||{})};this.activeTab='summary';this.reload();
    }
    disconnectedCallback(){this.generation++;this.detailGeneration++;clearTimeout(this.timer);}
    get args(){return {branchId:this.branchId,executionId:this.executionId};}
    get terminal(){return TERMINAL.has(this.run?.state);}
    get canRecoverSubmission(){return this.run?.isOwner===true&&this.run?.state==='UnknownSubmission';}
    submissionRecovered(){this.reload();}
    get canResume(){return this.run?.isOwner!==false&&this.run?.state==='MonitoringPaused';}
    get isPaused(){return this.canResume||this.run?.state==='UnknownSubmission';}
    get reconciling(){return this.run?.state==='CompletedUnverified'&&['NotArchived','Collecting'].includes(this.methodState);}
    get stateLabel(){return this.reconciling?'Reconciliando':this.run?.state;}
    get archiveNotice(){return this.run?.archiveMessage||this.archiveInfo?.message||'';}
    get unverified(){return !this.reconciling&&['CompletedUnverified','UnknownSubmission','OperationalError'].includes(this.run?.state);}
    get runStateClass(){return tag(this.run?.state);}
    get runTitle(){return this.run?.testLevel||this.run?.className||'Execução Apex';}
    get runSubTitle(){return [this.run?.name,this.run?.branchName,this.run?.targetName,this.run?.phase].filter(Boolean).join(' · ');}
    get methodState(){return this.archiveInfo?.state||this.run?.methodState||'Unavailable';}
    get coverageState(){return this.coverageInfo?.state||this.run?.coverageState||'Unavailable';}
    get methodStateLabel(){return statusLabel(this.methodState);}
    get coverageStateLabel(){return statusLabel(this.coverageState);}
    get methodComplete(){return this.methodState==='Complete';}
    get coverageComplete(){return this.coverageState==='Complete';}
    get canArchive(){return this.run?.isOwner!==false&&this.terminal&&(['NotArchived','Collecting','Paused'].includes(this.methodState)||this.methodState==='Incomplete'&&this.run?.archiveRecoverable===true);}
    get canCapture(){return this.run?.isOwner!==false&&this.terminal&&['NotArchived','Collecting','Paused'].includes(this.coverageState);}
    get canRemote(){return this.run?.isOwner!==false&&this.terminal&&this.methodState!=='Complete';}
    get remoteTime(){return duration(this.run?.remoteDurationMs??this.timing?.remoteDurationMs??this.timing?.elapsedMs);}
    get timingSource(){return this.run?.remoteDurationMs!=null?'Snapshot local · tempo Apex':this.timing?.available?(this.timing.source==='Archive'?'Snapshot local · tempo Apex':'Consulta remota · tempo Apex'):'Tempo remoto indisponível';}
    get localTime(){const begin=Date.parse(this.run?.createdAt),end=Date.parse(this.run?.completedAt);return Number.isFinite(begin)&&Number.isFinite(end)&&end>=begin?duration(end-begin):'Indisponível';}
    get counters(){const t=this.timing?.source==='Remote'&&ACTIVE.has(this.run?.state)&&this.timing?.available?this.timing:this.run||{};return t;}
    get metrics(){const t=this.counters,done=t.completed,total=t.enqueued,failed=t.failed;const classes=this.run?.classesWithResults!=null?text(this.run.classesWithResults):this.run?.classesCompleted!=null?text(this.run.classesCompleted)+(this.run.classesEnqueued!=null?' / '+this.run.classesEnqueued:''):this.methodReady?String(new Set(this.methods.map(qualified)).size):'—';return [
        {label:this.run?.classesWithResults!=null?'Classes com resultados':'Classes',value:classes,style:'metric-value'},
        {label:'Métodos',value:done==null?'—':text(done)+(total==null?'':' / '+total),style:'metric-value'},
        {label:'Falhas',value:text(failed),style:'metric-value '+(Number(failed)>0?'red':failed!=null?'green':'')},
        {label:'Tempo remoto',value:this.remoteTime,style:'metric-value'}];}
    get identification(){const r=this.run||{};return [
        {label:'Branch',value:text(r.branchName||this.branchId)},{label:'Target',value:text(r.targetName)},{label:'Fase',value:text(r.phase)},{label:'Escopo',value:text(r.testLevel)},{label:'Solicitante',value:text(r.requesterName)},{label:'Solicitado em (UTC)',value:text(r.createdAt)},{label:'Job remoto',value:text(r.remoteJobId)},{label:'Tempo de orquestração',value:this.localTime},{label:'Fonte',value:this.timingSource}];}
    get steps(){const r=this.run||{},s=r.state,pending=ACTIVE.has(s),terminal=this.terminal;
        const archiveStep=(state,requested)=>state==='Complete'?'complete':state==='Collecting'?'active':state==='Paused'?'warning':['Incomplete','Failed','Unavailable'].includes(state)?'warning':requested===false?'waiting':'waiting';
        const row=(key,label,description,state)=>({key,label,description,css:'step '+state,symbol:state==='complete'?'✓':state==='warning'?'!':state==='active'?'●':'○'});
        return [row('connection','Conexão com o target',r.targetName||'Target da solicitação','complete'),
            row('request','Solicitação registrada',r.name||'Execução registrada','complete'),
            row('apex','Execução Apex',s==='Passed'||s==='Failed'?s+' · '+text(r.completed)+' métodos':text(s),s==='Passed'?'complete':s==='Failed'||s==='Aborted'||this.unverified||this.isPaused?'warning':pending?'active':'waiting'),
            row('archive','Arquivamento dos resultados',this.archiveNotice||this.methodStateLabel,archiveStep(this.methodState,true)),
            row('coverage','Captura de Code Coverage',r.coverageRequested===false&&this.coverageState==='NotArchived'?'Não solicitada':this.coverageStateLabel,archiveStep(this.coverageState,r.coverageRequested))];}
    async reload(){
        clearTimeout(this.timer);const g=++this.generation;this.detailGeneration++;this.ready=false;this.legacy=false;this.error='';this.loading=true;this.run=undefined;this.timing=undefined;this.methods=[];this.coverage=[];this.methodReady=false;this.coverageReady=false;this.methodBusy=false;this.coverageBusy=false;this.methodError='';this.coverageError='';this.methodLoaded=0;this.coverageLoaded=0;this.archiveInfo=undefined;this.coverageInfo=undefined;this.storageBusy=false;this.archiveError='';this.storageError='';this.actionError='';this.actionMessage='';this.actionBusy=false;this.exportBusy=false;this.exportError='';this.closeTrace();this.remoteOpen=false;this.remoteBusy=false;this.remoteError='';this.remoteRows=[];this.expanded={};this.methodPage=0;this.groupPage=0;this.coveragePage=0;
        this.branchId=this.route?.c__branchId;this.executionId=this.route?.c__executionId;
        if(!hasDto||!this.branchId){this.error='Execução indisponível.';this.loading=false;return;}
        try{
            if(!this.executionId){const cap=await branchCapabilities({branchId:this.branchId});if(g!==this.generation)return;if(!cap?.allowed)throw new Error('denied');this.legacy=true;this.ready=true;return;}
            const r=await appDetailSummary(this.args);if(g!==this.generation)return;
            if(r?.id!==this.executionId)throw new Error('denied');
            this.run=r;this.ready=true;
            this.loadTiming(g);
            this.activateCurrent();
        }catch(e){if(g===this.generation)this.error='Execução indisponível. Verifique o acesso à Branch e à execução.';}
        finally{if(g===this.generation){this.loading=false;this.schedule();}}
    }
    schedule(){clearTimeout(this.timer);if(this.ready&&(ACTIVE.has(this.run?.state)||this.methodState==='Collecting'||this.coverageState==='Collecting')&&this.isConnected)this.timer=setTimeout(()=>this.poll(),10000);}
    async poll(){const g=this.generation;if(!this.ready||this.actionBusy)return this.schedule();try{const r=await appDetailSummary(this.args);if(g!==this.generation)return;if(r?.id!==this.executionId)throw new Error('denied');this.run=r;this.archiveInfo=undefined;this.coverageInfo=undefined;await this.loadTiming(g);if(g!==this.generation)return;this.activateCurrent();}catch(e){if(g===this.generation){this.ready=false;this.run=undefined;this.error='Execução indisponível. Atualize após verificar o acesso.';}}finally{if(g===this.generation)this.schedule();}}
    async loadTiming(g){if(this.run?.isOwner===false||this.run?.remoteDurationMs!=null)return;try{const t=await branchLiveProgress(this.args);if(g===this.generation)this.timing=t;}catch(e){if(g===this.generation)this.timing=undefined;}}
    refresh(){this.reload();}
    back(){const route=this.route||{},state={};for(const field of ['days','target','branch','requester','phase','state','level','search','sort'])if(typeof route['c__'+field]==='string'&&route['c__'+field].length<=255)state['c__'+field]=route['c__'+field];if(!state.c__branch&&route.c__returnBranch)state.c__branch=route.c__returnBranch;
        this[NavigationMixin.Navigate]({type:'standard__app',attributes:{appTarget:'c__DTO_DevOps_Test_Orchestrator',pageRef:{type:'standard__navItemPage',attributes:{apiName:'DTO_Executions'},state}}});}
    openBranch(){this[NavigationMixin.Navigate]({type:'standard__recordPage',attributes:{recordId:this.branchId,objectApiName:'Flosum__Branch__c',actionName:'view'}});}
    activate(e){const value=e.target.value;if(!['summary','methods','coverage','storage'].includes(value))return;this.activeTab=value;this.activateCurrent();}
    activateCurrent(){
        if(!this.ready||this.legacy||!this.terminal)return;
        if(this.activeTab==='methods'&&this.methodComplete&&!this.methodReady&&!this.methodBusy&&!this.methodError)this.loadMethods();
        if(this.activeTab==='coverage'){if(this.coverageComplete&&!this.coverageReady&&!this.coverageBusy&&!this.coverageError)this.loadCoverage();if(!this.coverageInfo&&!this.storageBusy&&!this.storageError)this.loadStorage();}
        if(this.activeTab==='storage'&&!this.storageBusy&&!this.archiveInfo&&!this.coverageInfo&&!this.archiveError&&!this.storageError)this.loadStorage();
    }
    // Verify the entire index in bounded offset batches before rendering any aggregate.
    async collectIndex(endpoint,g,progress){
        const ids=new Set(),rows=[];let offset=0,expected=null,pages=null,steps=0;
        do{if(++steps>200)throw new Error(MSG);const p=await endpoint({...this.args,offset});if(g!==this.generation)throw new Error('stale');
            if(!Array.isArray(p?.items)||!isCount(p.expected)||Number(p.expected)>10000||!isCount(p.totalPages)||Number(p.totalPages)<1||Number(p.totalPages)>200||p.items.length>200)throw new Error(MSG);
            if(pages!==null&&(pages!==Number(p.totalPages)||expected!==Number(p.expected)))throw new Error(MSG);pages=Number(p.totalPages);expected=Number(p.expected);
            for(const r of p.items){if(!r.id||ids.has(r.id))throw new Error(MSG);ids.add(r.id);rows.push(r);}
            const next=p.nextOffset;if(next!=null&&(!Number.isInteger(next)||next<=offset||next>=pages||next-offset>4))throw new Error(MSG);if(next==null&&pages-offset>4)throw new Error(MSG);
            if(rows.length>expected)throw new Error(MSG);offset=next;if(progress)progress(rows.length);
        }while(offset!=null);
        if(rows.length!==expected)throw new Error(MSG);return rows;
    }
    async loadMethods(){if(this.methodBusy||!this.methodComplete)return;const g=this.generation;this.methodBusy=true;this.methodError='';this.methodReady=false;this.methods=[];this.methodLoaded=0;
        try{const rows=await this.collectIndex(appMethodIndex,g,n=>{this.methodLoaded=n;});if(g!==this.generation)return;
            if(rows.some(r=>!r.className||!r.methodName||!r.outcome))throw new Error(MSG);
            this.methods=rows.map(methodRow);this.methodReady=true;this.methodPage=0;this.groupPage=0;
        }catch(e){if(g===this.generation)this.methodError=MSG;}finally{if(g===this.generation)this.methodBusy=false;}}
    async loadCoverage(){if(this.coverageBusy||!this.coverageComplete)return;const g=this.generation;this.coverageBusy=true;this.coverageError='';this.coverageReady=false;this.coverage=[];this.coverageLoaded=0;
        try{const rows=await this.collectIndex(appCoverageIndex,g,n=>{this.coverageLoaded=n;});if(g!==this.generation)return;const ids=new Set();this.coverage=rows.map(r=>{if(ids.has(r.componentId))throw new Error(MSG);ids.add(r.componentId);return normalizeCoverage(r);});this.coverageReady=true;this.coveragePage=0;}
        catch(e){if(g===this.generation)this.coverageError=MSG;}finally{if(g===this.generation)this.coverageBusy=false;}}
    get filteredMethods(){const q=this.methodSearch.trim().toLowerCase();return this.methods.filter(r=>(this.outcome==='all'||this.outcome===r.outcome)&&(!q||r.qualified.toLowerCase().includes(q)||r.methodName.toLowerCase().includes(q)));}
    get outcomeOptions(){return [ALL,...[...new Set(this.methods.map(r=>r.outcome))].sort().map(v=>opt(v,v))];}
    get grouped(){return this.methodMode==='grouped';}
    get methodGroups(){const groups=new Map();for(const m of this.methods){const k=m.qualified;const x=groups.get(k)||{total:0,pass:0,fail:0,other:0,rows:[]};x.total++;if(m.outcome==='Pass')x.pass++;else if(['Fail','CompileFail'].includes(m.outcome))x.fail++;else x.other++;groups.set(k,x);}
        for(const m of this.filteredMethods)groups.get(m.qualified).rows.push(m);
        return [...groups.entries()].filter(([,x])=>x.rows.length).sort(([a],[b])=>a.localeCompare(b)).map(([key,x])=>({...x,key,open:!!this.expanded[key],summary:x.total+' métodos · '+x.pass+' Pass · '+x.fail+' falhas · '+x.other+' outros',matched:x.rows.length+' no filtro',rows:x.rows.slice(0,this.expanded[key]||50),more:x.rows.length>(this.expanded[key]||50)}));}
    get visibleGroups(){return this.methodGroups.slice(this.groupPage*20,this.groupPage*20+20);}
    get visibleMethods(){return this.filteredMethods.slice(this.methodPage*50,this.methodPage*50+50);}
    get hasMethods(){return this.filteredMethods.length>0;}
    get methodPageText(){return this.grouped?(this.methodGroups.length?this.groupPage+1:0)+' / '+Math.ceil(this.methodGroups.length/20)+' · '+this.filteredMethods.length+' métodos':(this.filteredMethods.length?this.methodPage+1:0)+' / '+Math.ceil(this.filteredMethods.length/50)+' · '+this.filteredMethods.length+' métodos';}
    get methodPrevDisabled(){return this.grouped?this.groupPage===0:this.methodPage===0;}
    get methodNextDisabled(){return this.grouped?(this.groupPage+1)*20>=this.methodGroups.length:(this.methodPage+1)*50>=this.filteredMethods.length;}
    changeMethodSearch(e){this.methodSearch=e.target.value||'';this.resetMethodPage();}
    changeOutcome(e){this.outcome=e.detail.value;this.resetMethodPage();}
    changeMode(e){this.methodMode=e.detail.value;this.resetMethodPage();}
    resetMethodPage(){this.groupPage=0;this.methodPage=0;this.expanded={};}
    previousMethods(){if(!this.methodPrevDisabled){if(this.grouped)this.groupPage--;else this.methodPage--;}}
    nextMethods(){if(!this.methodNextDisabled){if(this.grouped)this.groupPage++;else this.methodPage++;}}
    toggleGroup(e){const k=e.currentTarget.dataset.key;this.expanded={...this.expanded,[k]:this.expanded[k]?0:50};}
    moreGroup(e){const k=e.currentTarget.dataset.key;this.expanded={...this.expanded,[k]:(this.expanded[k]||50)+50};}
    async openTrace(e){const r=this.methods.find(m=>m.id===e.currentTarget.dataset.id);if(!r||!this.methodReady)return;const g=this.generation,d=++this.detailGeneration;this.selectedMethod=r;this.trace=undefined;this.detailBusy=true;this.detailError='';
        try{const v=await appMethodDetail({...this.args,cursor:r.pageCursor??null,resultId:r.id});if(g!==this.generation||d!==this.detailGeneration)return;if(v?.id!==r.id)throw new Error(MSG);this.trace={message:v.message||'Nenhuma mensagem registrada.',stackTrace:v.stackTrace||'Nenhum stack trace registrado.'};}
        catch(e){if(g===this.generation&&d===this.detailGeneration)this.detailError=MSG;}finally{if(g===this.generation&&d===this.detailGeneration)this.detailBusy=false;}}
    closeTrace(){this.detailGeneration++;this.selectedMethod=undefined;this.trace=undefined;this.detailError='';this.detailBusy=false;}
    async remotePage(e){if(!this.canRemote||this.remoteBusy)return;const g=this.generation;const cursor=e?.currentTarget?.dataset?.next==='true'?this.remoteNext:null;this.remoteOpen=true;this.remoteBusy=true;this.remoteError='';this.remoteRows=[];
        try{const p=await executionDetails({...this.args,afterId:cursor});if(g!==this.generation)return;if(!['Remote','PartialArchive'].includes(p?.source)||!Array.isArray(p.items)||p.items.length>50)throw new Error('changed');this.remoteRows=p.items.map(r=>({...methodRow(r),message:r.message||'',stackTrace:r.stackTrace||''}));this.remoteNext=p.nextCursor;}
        catch(e){if(g===this.generation)this.remoteError='Consulta remota indisponível. Atualize os status do arquivo.';}finally{if(g===this.generation)this.remoteBusy=false;}}
    get remoteNextDisabled(){return this.remoteBusy||!this.remoteNext;}
    get filteredCoverage(){const q=this.coverageSearch.trim().toLowerCase();return this.coverage.filter(r=>(this.coverageKind==='all'||r.kind===this.coverageKind)&&(!q||r.name.toLowerCase().includes(q)));}
    get coverageKindOptions(){return [ALL,...[...new Set(this.coverage.map(r=>r.kind).filter(Boolean))].sort().map(v=>opt(v,v))];}
    get visibleCoverage(){return this.filteredCoverage.slice(this.coveragePage*50,this.coveragePage*50+50);}
    get hasCoverage(){return this.filteredCoverage.length>0;}
    get coveragePageText(){return (this.filteredCoverage.length?this.coveragePage+1:0)+' / '+Math.ceil(this.filteredCoverage.length/50)+' · '+this.filteredCoverage.length+' componentes';}
    get coveragePrevDisabled(){return this.coveragePage===0;}
    get coverageNextDisabled(){return (this.coveragePage+1)*50>=this.filteredCoverage.length;}
    changeCoverageSearch(e){this.coverageSearch=e.target.value||'';this.coveragePage=0;}
    changeCoverageKind(e){this.coverageKind=e.detail.value;this.coveragePage=0;}
    previousCoverage(){if(!this.coveragePrevDisabled)this.coveragePage--;}
    nextCoverage(){if(!this.coverageNextDisabled)this.coveragePage++;}
    get captureWindow(){return text(this.coverageInfo?.firstCapturedAt)+' — '+text(this.coverageInfo?.lastCapturedAt)+' (UTC)';}
    async loadStorage(){if(this.storageBusy||!this.terminal)return;const g=this.generation;this.storageBusy=true;this.archiveError='';this.storageError='';
        const [a,b]=await Promise.allSettled([archiveStatus(this.args),snapshotManagement(this.args)]);if(g!==this.generation)return;
        if(a.status==='fulfilled')this.archiveInfo=a.value;else{this.archiveInfo=undefined;this.archiveError='Status do arquivo de métodos indisponível.';}
        if(b.status==='fulfilled')this.coverageInfo=b.value;else{this.coverageInfo=undefined;this.storageError='Inventário de armazenamento indisponível.';}
        this.storageBusy=false;}
    get storageMetrics(){const s=this.coverageInfo||{},v=s.visibleBytes;const size=v==null?'—':Number(v)<1024?v+' B':Number(v)<1048576?(v/1024).toFixed(2)+' KiB':(v/1048576).toFixed(2)+' MiB';return [
        {label:'Armazenamento acessível',value:size},{label:'Arquivos acessíveis',value:text(s.visibleFiles)+' / '+text(s.fileCount)},{label:'Retenção',value:s.retention?.days===0?'Indefinida':s.retention?.days==null?'—':s.retention.days+' dias'},{label:'Revisão (UTC)',value:text(s.retention?.reviewAt)}];}
    get storageRows(){return [{key:'methods',label:'Métodos',status:this.methodStateLabel,pages:text(this.archiveInfo?.pages),count:text(this.archiveInfo?.count),integrity:this.methodReady?'Verificada':this.methodError?'Não confirmada':'Verificar em Métodos'},
        {key:'coverage',label:'Cobertura',status:this.coverageStateLabel,pages:text(this.coverageInfo?.pages),count:text(this.coverageInfo?.count),integrity:this.coverageReady?'Verificada':this.coverageError?'Não confirmada':'Verificar em Code Coverage'}];}
    get partialInventory(){return this.coverageInfo?.sizeComplete===false;}
    get retentionDue(){return this.coverageInfo?.retention?.due===true;}
    get legacyPending(){return Number(this.run?.legacyPending||0)>0;}
    get canMigrate(){return this.terminal&&this.run?.isOwner===true&&this.legacyPending;}
    get legacyUnavailable(){return this.legacyPending&&this.run?.isOwner===false;}
    async migrateHistory(){
        if(!this.canMigrate||this.actionBusy)return;
        const g=this.generation;this.actionBusy=true;this.actionError='';this.actionMessage='';
        try{
            let previous=Number(this.run.legacyPending);
            for(let i=0;i<400;i++){
                const status=await migrateHistoricalArchive(this.args);
                if(g!==this.generation)return;
                const remaining=Number(status?.remaining);
                if(!Number.isInteger(remaining)||remaining<0||remaining>=previous)throw new Error('Migração sem progresso.');
                this.run={...this.run,legacyPending:remaining};
                this.actionMessage=remaining?'Disponibilizando histórico. Páginas restantes: '+remaining:'Histórico disponibilizado para usuários autorizados da Branch.';
                if(status.complete===true&&remaining===0){
                    this.methodError='';this.coverageError='';this.methodReady=false;this.coverageReady=false;
                    await this.loadStorage();this.activateCurrent();return;
                }
                previous=remaining;
            }
            throw new Error('Limite de páginas; retome para concluir.');
        }catch(e){if(g===this.generation)this.actionError=e?.body?.message||e?.message||'Migração interrompida. Retome para concluir.';}
        finally{if(g===this.generation)this.actionBusy=false;}
    }
    async action(e){if(this.actionBusy)return;const type=e.currentTarget.dataset.action;if(type==='archive'&&!this.canArchive||type==='coverage'&&!this.canCapture||type==='resume'&&!this.canResume)return;const g=this.generation;this.actionBusy=true;this.actionError='';this.actionMessage='';
        try{let result;if(type==='archive')result=await archiveExecution(this.args);else if(type==='coverage')result=await captureCoverage(this.args);else if(type==='resume')await resumeMonitoring({executionId:this.executionId});else return;
            if(g!==this.generation)return;if(type==='archive')this.archiveInfo=result;if(type==='coverage')this.coverageInfo=result;this.actionMessage='Solicitação registrada. Acompanhando processamento.';this.schedule();if(type==='resume')this.reload();else{await this.loadStorage();this.activateCurrent();}}
        catch(e){if(g===this.generation)this.actionError='Não foi possível executar a ação. Verifique as permissões e o estado da execução.';}finally{if(g===this.generation)this.actionBusy=false;}}
    get disableMethodExport(){return !this.methodReady||this.exportBusy;}
    get disableCoverageExport(){return !this.coverageReady||this.exportBusy;}
    async exportMethods(){if(this.disableMethodExport)return;const g=this.generation;this.exportBusy=true;this.exportError='';const ids=new Set(),rows=[];let cursor=null,steps=0,characters=0;
        try{const expected=new Set(this.methods.map(m=>m.id));do{if(++steps>200)throw new Error(MSG);const p=await executionDetails({...this.args,afterId:cursor});if(g!==this.generation)return;if(p?.source!=='Archive'||!Array.isArray(p.items)||p.items.length>50)throw new Error(MSG);for(const r of p.items){if(!expected.has(r.id)||ids.has(r.id))throw new Error(MSG);ids.add(r.id);const row=[this.run.name,r.namespaceName,r.className,r.methodName,r.outcome,r.message,r.stackTrace,p.startTime,p.endTime];characters+=row.reduce((n,v)=>n+String(v??'').length,0);if(characters>15000000)throw new Error('size');rows.push(row);}if(p.nextCursor&&p.nextCursor===cursor)throw new Error(MSG);cursor=p.nextCursor;}while(cursor);if(ids.size!==expected.size)throw new Error(MSG);this.save('DTO-'+this.run.name+'-metodos.csv',csv(['Execução','Namespace','Classe','Método','Resultado','Mensagem','Stack trace','Início remoto UTC','Fim remoto UTC'],rows));}
        catch(e){if(g===this.generation)this.exportError='Exportação bloqueada: integridade ou limite do arquivo não confirmado.';}finally{if(g===this.generation)this.exportBusy=false;}}
    async exportCoverage(){if(this.disableCoverageExport)return;const g=this.generation;this.exportBusy=true;this.exportError='';try{const rows=await this.collectIndex(appCoverageIndex,g);if(g!==this.generation)return;const expected=new Set(this.coverage.map(r=>r.id));if(rows.length!==expected.size||rows.some(r=>!expected.has(r.id)))throw new Error(MSG);this.save('DTO-'+this.run.name+'-cobertura.csv',csv(['Execução','Componente','Tipo','Linhas cobertas','Não cobertas','Total','Cobertura','Início captura UTC','Fim captura UTC'],rows.map(raw=>{const r=normalizeCoverage(raw);return [this.run.name,r.name,r.kind,r.covered,r.uncovered,r.total,r.percentLabel,this.coverageInfo?.firstCapturedAt,this.coverageInfo?.lastCapturedAt];})));}
        catch(e){if(g===this.generation)this.exportError='Exportação bloqueada: integridade não confirmada.';}finally{if(g===this.generation)this.exportBusy=false;}}
    save(name,content){download(this.template.querySelector('a[data-download]'),name,content);}
}
