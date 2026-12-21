jest.mock('@salesforce/apex/DTO_ExecutionController.findSubmissionCandidates',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.attachSubmissionJob',()=>({default:jest.fn()}),{virtual:true});
import {createElement} from 'lwc';
import Component from 'c/dtoExecutionWorkspace';
import {CurrentPageReference} from 'lightning/navigation';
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
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchCapabilities',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.appDetailSummary',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.appMethodIndex',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.appMethodDetail',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.appCoverageIndex',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchLiveProgress',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.archiveStatus',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.migrateHistoricalArchive',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.archiveExecution',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.snapshotManagement',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.captureCoverage',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.resumeMonitoring',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.executionDetails',()=>({default:jest.fn()}),{virtual:true});
const flush=async(n=70)=>{for(let i=0;i<n;i++)await Promise.resolve();};
const run={id:'run1',name:'DTO-1',state:'Passed',branchName:'Branch 1',targetName:'UAT',createdAt:'2026-01-01T00:00:00Z',completedAt:'2026-01-01T00:01:10Z',remoteDurationMs:50000,methodState:'Complete',coverageState:'Complete',completed:3400,enqueued:3400,failed:1};
const mount=()=>{const e=createElement('c-dto-execution-workspace',{is:Component});document.body.appendChild(e);return e;};
const route=(branch='branch1',id='run1')=>CurrentPageReference.emit({state:{c__branchId:branch,c__executionId:id}});
const activate=(e,value)=>{const tab=[...e.shadowRoot.querySelectorAll('lightning-tab')].find(x=>x.value===value);expect(tab).toBeTruthy();tab.dispatchEvent(new CustomEvent('active'));};
const row=(i,cls='ClassA',outcome='Pass')=>({id:'method'+i,className:cls,methodName:'test'+i,namespaceName:'ns',outcome,pageCursor:i<50?null:'cursor'});
beforeEach(()=>{appDetailSummary.mockResolvedValue(run);branchLiveProgress.mockResolvedValue({available:false});archiveStatus.mockResolvedValue({state:'Complete',count:3400,pages:68});snapshotManagement.mockResolvedValue({state:'Complete',count:2,pages:1,visibleBytes:1024,visibleFiles:2,fileCount:2,sizeComplete:true,retention:{days:90}});});
afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);jest.resetAllMocks();});
it('denies a mismatched execution without exposing detail or calling archive',async()=>{
 appDetailSummary.mockResolvedValue({...run,id:'run2'});const e=mount();route();await flush();
 expect(e.shadowRoot.textContent).toContain('Execução indisponível');expect(e.shadowRoot.querySelector('lightning-tabset')).toBeNull();expect(appMethodIndex).not.toHaveBeenCalled();
});
it('keeps previous history URL behind native branch check',async()=>{
 branchCapabilities.mockResolvedValue({allowed:false});const e=mount();CurrentPageReference.emit({state:{c__branchId:'other'}});await flush();
 expect(branchCapabilities).toHaveBeenCalledWith({branchId:'other'});expect(e.shadowRoot.querySelector('c-dto-legacy-workspace')).toBeNull();
});
it('renders four tabs and separately reports local and remote duration',async()=>{
 const e=mount();route();await flush();expect(e.shadowRoot.querySelectorAll('lightning-tab')).toHaveLength(4);
 expect(e.shadowRoot.textContent).toContain('0m 50s');expect(e.shadowRoot.textContent).toContain('1m 10s');expect(appMethodIndex).not.toHaveBeenCalled();
});
it('loads 3400 methods across all 68 pages before grouping; stack trace is requested on demand',async()=>{
 appMethodIndex.mockImplementation(({offset})=>Promise.resolve({items:Array.from({length:200},(_,j)=>{const i=offset*50+j;return row(i,i<300?'ClassA':'ClassB',i===299?'Fail':i===300?'Skip':'Pass');}),nextOffset:offset+4<68?offset+4:null,totalPages:68,expected:3400}));
 appMethodDetail.mockResolvedValue({id:'method0',message:'<script>literal</script>',stackTrace:'line 12'});
 const e=mount();route();await flush();activate(e,'methods');await flush(200);
 expect(appMethodIndex).toHaveBeenCalledTimes(17);expect(e.shadowRoot.textContent).toContain('300 métodos · 299 Pass · 1 falhas');expect(e.shadowRoot.textContent).toContain('3100 métodos · 3099 Pass · 0 falhas · 1 outros');expect(appMethodDetail).not.toHaveBeenCalled();
 e.shadowRoot.querySelector('button[data-key="ns.ClassA"]').click();await flush();
 e.shadowRoot.querySelector('button[data-id="method0"]').click();await flush();
 expect(appMethodDetail).toHaveBeenCalledWith({branchId:'branch1',executionId:'run1',cursor:null,resultId:'method0'});expect(e.shadowRoot.textContent).toContain('<script>literal</script>');expect(e.shadowRoot.querySelector('script')).toBeNull();
});
it('fails closed on duplicate methods across pages and blocks export',async()=>{
 appMethodIndex.mockResolvedValueOnce({items:[row(0)],nextOffset:1,totalPages:2,expected:2}).mockResolvedValueOnce({items:[row(0)],nextOffset:null,totalPages:2,expected:2});
 const e=mount();route();await flush();activate(e,'methods');await flush();
 expect(e.shadowRoot.textContent).toContain('integridade não confirmada');const btn=[...e.shadowRoot.querySelectorAll('lightning-button')].find(b=>b.label==='Exportar métodos CSV');expect(btn.disabled).toBe(true);expect(e.shadowRoot.querySelector('button[data-key]')).toBeNull();
});
it('shows historical coverage including N/A and verifies before enabling CSV',async()=>{
 appCoverageIndex.mockResolvedValue({items:[{id:'one',componentId:'c1',name:'Alpha',kind:'Apex Class',covered:8,uncovered:2,total:10},{id:'two',componentId:'c2',name:'Empty',kind:'Apex Trigger',covered:0,uncovered:0,total:0}],nextOffset:null,totalPages:1,expected:2});
 const e=mount();route();await flush();activate(e,'coverage');await flush();expect(e.shadowRoot.textContent).toContain('80.00%');expect(e.shadowRoot.textContent).toContain('N/A');const btn=[...e.shadowRoot.querySelectorAll('lightning-button')].find(b=>b.label==='Exportar cobertura CSV');expect(btn.disabled).toBe(false);
});
it('distinguishes an incomplete archive from the passed test result',async()=>{
 appDetailSummary.mockResolvedValue({...run,methodState:'Incomplete'});const e=mount();route();await flush();activate(e,'methods');await flush();expect(e.shadowRoot.textContent).toContain('Passed');expect(e.shadowRoot.textContent).toContain('Incompleto');expect(appMethodIndex).not.toHaveBeenCalled();
});

it('offers legacy migration only to the owner and processes bounded pages',async()=>{
 appDetailSummary.mockResolvedValue({...run,isOwner:true,legacyPending:2});
 migrateHistoricalArchive.mockResolvedValueOnce({remaining:1,complete:false}).mockResolvedValueOnce({remaining:0,complete:true});
 const e=mount();route();await flush();
 const button=[...e.shadowRoot.querySelectorAll('lightning-button')].find(x=>x.label==='Disponibilizar histórico anterior');
 expect(button).toBeTruthy();button.click();await flush();
 expect(migrateHistoricalArchive).toHaveBeenCalledTimes(2);
 expect(e.shadowRoot.textContent).toContain('Histórico disponibilizado');
});
it('shows legacy status to another authorized requester without migration or remote action',async()=>{
 appDetailSummary.mockResolvedValue({...run,isOwner:false,legacyPending:2,remoteDurationMs:null});
 const e=mount();route();await flush();
 expect(e.shadowRoot.textContent).toContain('aguardam disponibilização pelo solicitante');
 expect([...e.shadowRoot.querySelectorAll('lightning-button')].some(x=>x.label==='Disponibilizar histórico anterior')).toBe(false);
 expect(branchLiveProgress).not.toHaveBeenCalled();
});
