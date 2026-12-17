import dashboardPage from '@salesforce/apex/DTO_ExecutionController.dashboardPage';
import associateDeployment from '@salesforce/apex/DTO_ExecutionController.associateDeployment';
import deploymentCandidates from '@salesforce/apex/DTO_ExecutionController.deploymentCandidates';
import compareCoverageIndex from '@salesforce/apex/DTO_ExecutionController.compareCoverageIndex';
import compareMethodIndex from '@salesforce/apex/DTO_ExecutionController.compareMethodIndex';
import compareExecutions from '@salesforce/apex/DTO_ExecutionController.compareExecutions';
import saveRetention from '@salesforce/apex/DTO_ExecutionController.saveRetention';
import historicalCoveragePage from '@salesforce/apex/DTO_ExecutionController.historicalCoveragePage';
import captureCoverage from '@salesforce/apex/DTO_ExecutionController.captureCoverage';
import snapshotManagement from '@salesforce/apex/DTO_ExecutionController.snapshotManagement';
import { createElement } from 'lwc';
import Component from 'c/dtoLegacyWorkspace';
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
jest.mock('@salesforce/apex/DTO_ConnectionController.listTargets',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.testConnection',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.coveragePage',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.archiveStatus',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.archiveExecution',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.executionDetails',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.startExecution',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.regressionAvailable',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.startTest',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.listExecutions',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.resumeMonitoring',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.snapshotManagement',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.captureCoverage',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.historicalCoveragePage',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.saveRetention',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.compareExecutions',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.compareMethodIndex',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.compareCoverageIndex',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.deploymentCandidates',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.associateDeployment',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.dashboardPage',()=>({default:jest.fn()}),{virtual:true});
const flush=async()=>{for(let i=0;i<16;i++)await Promise.resolve();};
function mount(){const e=createElement('c-dto-legacy-workspace',{is:Component});e.recordId='branch1';document.body.appendChild(e);return e;}
function button(e,label){return [...e.shadowRoot.querySelectorAll('lightning-button')].find(b=>b.label===label);}
function select(e){e.shadowRoot.querySelector('c-dto-record-lookup').dispatchEvent(new CustomEvent('change',{detail:{value:'target1'}}));}
describe('DTO connectivity and runner',()=>{
 beforeEach(()=>{jest.clearAllMocks();snapshotManagement.mockResolvedValue({state:'NotArchived',count:0,pages:0,fileCount:0,visibleFiles:0,visibleBytes:0,sizeComplete:true,canManageRetention:true,retention:{days:0,due:false}});archiveStatus.mockResolvedValue({state:'NotArchived',count:0,pages:0,expected:32});regressionAvailable.mockResolvedValue(false);listTargets.mockResolvedValue([{Id:'target1',Name:'Sandbox'}]);listExecutions.mockResolvedValue([]);});
 afterEach(()=>{document.body.innerHTML='';});
 it('requires a target and probes only on click',async()=>{
  const e=mount();await flush();expect(testConnection).not.toHaveBeenCalled();
  select(e);await flush();testConnection.mockResolvedValue('Conexão validada');
  button(e,'Testar conexão').click();await flush();
  expect(testConnection).toHaveBeenCalledWith({targetId:'target1'});
  expect(e.shadowRoot.textContent).toContain('Conexão validada');
 });
 it('shows empty configuration',async()=>{
  listTargets.mockResolvedValue([]);const e=mount();await flush();expect(e.shadowRoot.textContent).toContain('Nenhum target ativo');
 });
 it('submits only on explicit click with class and branch',async()=>{
  const e=mount();await flush();expect(startTest).not.toHaveBeenCalled();
  select(e);const input=e.shadowRoot.querySelector('lightning-input');input.value='SampleTest';
  input.dispatchEvent(new CustomEvent('change'));await flush();
  expect(button(e,'Executar teste').disabled).toBe(false);
  startTest.mockResolvedValue('run1');button(e,'Executar teste').click();await flush();
  expect(startTest).toHaveBeenCalledWith({branchId:'branch1',targetId:'target1',className:'SampleTest'});
 });
 it('renders persisted status and counts',async()=>{
  listExecutions.mockResolvedValue([{Id:'r1',Name:'DTO-000001',Target__r:{Name:'Sandbox'},ClassName__c:'SampleTest',State__c:'Passed',MethodsEnqueued__c:2,MethodsCompleted__c:2,MethodsFailed__c:0}]);
  const e=mount();await flush();expect(e.shadowRoot.textContent).toContain('Passed');expect(e.shadowRoot.textContent).toContain('2 / 2');
 });
 it('requires explicit confirmation and omits class for RunLocalTests',async()=>{
  regressionAvailable.mockResolvedValue(true);startExecution.mockResolvedValue('run2');
  const e=mount();await flush();select(e);await flush();
  const combo=[...e.shadowRoot.querySelectorAll('lightning-combobox,c-dto-record-lookup')].find(c=>c.label==='Escopo dos testes');
  combo.dispatchEvent(new CustomEvent('change',{detail:{value:'RunLocalTests'}}));await flush();
  expect(button(e,'Executar teste').disabled).toBe(true);
  const input=[...e.shadowRoot.querySelectorAll('lightning-input')].find(c=>c.label==='Confirmo a execução completa no target selecionado');
  input.checked=true;input.dispatchEvent(new CustomEvent('change'));await flush();
  expect(button(e,'Executar teste').disabled).toBe(false);
  button(e,'Executar teste').click();await flush();
  expect(startExecution).toHaveBeenCalledWith({branchId:'branch1',targetId:'target1',testLevel:'RunLocalTests',className:null,phase:'Standalone',collectCoverage:false,confirmed:true});
  expect(startTest).not.toHaveBeenCalled();
 });
 it('opens remote method details only on click and paginates',async()=>{
  listExecutions.mockResolvedValue([{Id:'r1',Name:'DTO-000001',State__c:'Passed',RemoteJobId__c:'707job',MethodsCompleted__c:51}]);
  executionDetails.mockResolvedValueOnce({items:[{id:'one',className:'ExampleTest',methodName:'test1',outcome:'Fail',message:'Failure',stackTrace:'line 2'}],nextCursor:'one',expectedMethods:51,remoteMethods:51,startTime:'2026-01-01T00:00:00Z',endTime:'2026-01-01T00:00:02Z'}).mockResolvedValueOnce({items:[{id:'two',className:'ExampleTest',methodName:'test2',outcome:'Pass'}]});
  const e=mount();await flush();expect(executionDetails).not.toHaveBeenCalled();
  button(e,'Ver resultados').click();await flush();
  expect(executionDetails).toHaveBeenCalledWith({branchId:'branch1',executionId:'r1',afterId:null});
  expect(e.shadowRoot.textContent).toContain('ExampleTest.test1');
  expect(e.shadowRoot.textContent).toContain('Failure');
  expect(e.shadowRoot.textContent).toContain('0h 0m 2s');
  button(e,'Próxima').click();await flush();
  expect(executionDetails).toHaveBeenLastCalledWith({branchId:'branch1',executionId:'r1',afterId:'one'});
  expect(e.shadowRoot.textContent).toContain('ExampleTest.test2');
 });
 it('archives only after explicit click',async()=>{
  listExecutions.mockResolvedValue([{Id:'r1',Name:'DTO-000001',State__c:'Passed',RemoteJobId__c:'707job',MethodsCompleted__c:32}]);
  executionDetails.mockResolvedValue({items:[],source:'Remote'});
  archiveExecution.mockResolvedValue({state:'Collecting',count:0,pages:0,expected:32});
  const e=mount();await flush();button(e,'Ver resultados').click();await flush();
  expect(archiveExecution).not.toHaveBeenCalled();
  button(e,'Arquivar resultados').click();await flush();
  expect(archiveExecution).toHaveBeenCalledWith({branchId:'branch1',executionId:'r1'});
  expect(e.shadowRoot.textContent).toContain('Arquivando');
 });
 it('queries live coverage on demand and separates it from history',async()=>{
  coveragePage.mockResolvedValueOnce({items:[{id:'a',name:'AccountService',kind:'Apex Class',covered:8,uncovered:2,total:10,percent:80}],nextCursor:'a',capturedAt:'2026-01-01T00:00:00Z'}).mockResolvedValueOnce({items:[{id:'b',name:'ExampleTrigger',kind:'Apex Trigger',covered:0,uncovered:0,total:0,percent:null}],nextCursor:null});
  const e=mount();await flush();select(e);await flush();
  expect(coveragePage).not.toHaveBeenCalled();
  button(e,'Ver cobertura atual').click();await flush();
  expect(coveragePage).toHaveBeenCalledWith({branchId:'branch1',targetId:'target1',afterId:null});
  expect(e.shadowRoot.textContent).toContain('80.00%');
  expect(e.shadowRoot.textContent).toContain('Não é exclusiva de um Job Apex');
  button(e,'Próxima página').click();await flush();
  expect(coveragePage).toHaveBeenLastCalledWith({branchId:'branch1',targetId:'target1',afterId:'a'});
  expect(e.shadowRoot.textContent).toContain('ExampleTrigger');
  expect(e.shadowRoot.textContent).toContain('N/A');
  expect(startTest).not.toHaveBeenCalled();expect(startExecution).not.toHaveBeenCalled();
 });
 it('shows stored coverage and saves a review period without starting tests',async()=>{
  listExecutions.mockResolvedValue([{Id:'r1',Name:'DTO-000001',State__c:'Passed',RemoteJobId__c:'707job'}]);
  executionDetails.mockResolvedValue({items:[],source:'Archive'});
  snapshotManagement.mockResolvedValue({state:'Complete',count:1,pages:1,fileCount:2,visibleFiles:2,visibleBytes:2048,sizeComplete:true,canManageRetention:true,retention:{days:0,due:false}});
  historicalCoveragePage.mockResolvedValue({items:[{id:'a',name:'Example',percent:80}],source:'CoverageArchive'});
  saveRetention.mockResolvedValue({days:90,due:true,reviewAt:'2026-01-01T00:00:00Z'});
  const e=mount();await flush();button(e,'Ver resultados').click();await flush();
  expect(e.shadowRoot.textContent).toContain('2.00 KiB');
  button(e,'Ver cobertura histórica').click();await flush();
  expect(historicalCoveragePage).toHaveBeenCalledWith({branchId:'branch1',executionId:'r1',afterId:null});
  expect(coveragePage).not.toHaveBeenCalled();
  const combo=[...e.shadowRoot.querySelectorAll('lightning-combobox,c-dto-record-lookup')].find(c=>c.label==='Prazo para revisão');
  combo.dispatchEvent(new CustomEvent('change',{detail:{value:'90'}}));await flush();
  button(e,'Salvar política').click();await flush();
  expect(saveRetention).toHaveBeenCalledWith({branchId:'branch1',executionId:'r1',days:90});
  expect(e.shadowRoot.textContent).toContain('Prazo de revisão atingido');
  expect(startTest).not.toHaveBeenCalled();expect(startExecution).not.toHaveBeenCalled();
 });
 it('compares explicitly selected phases without remote tests',async()=>{
  regressionAvailable.mockResolvedValue(true);
  listExecutions.mockResolvedValue([{Id:'pre',Name:'DTO-001',ExecutionPhase__c:'Pre-Deployment',State__c:'Passed',TestLevel__c:'RunLocalTests'},{Id:'post',Name:'DTO-002',ExecutionPhase__c:'Post-Deployment',State__c:'Failed',TestLevel__c:'RunLocalTests'}]);
  compareExecutions.mockResolvedValue({pre:{name:'DTO-001',state:'Passed',completed:32,failed:0},post:{name:'DTO-002',state:'Failed',completed:33,failed:2},methodsDelta:1,failuresDelta:2});
  const e=mount();await flush();button(e,'Comparar Pre × Post').click();await flush();
  const combos=[...e.shadowRoot.querySelectorAll('lightning-combobox,c-dto-record-lookup')];
  combos.find(c=>c.label==='Pre-Deployment').dispatchEvent(new CustomEvent('change',{detail:{value:'pre'}}));
  combos.find(c=>c.label==='Post-Deployment').dispatchEvent(new CustomEvent('change',{detail:{value:'post'}}));await flush();
  expect(compareExecutions).not.toHaveBeenCalled();
  button(e,'Comparar execuções').click();await flush();
  expect(compareExecutions).toHaveBeenCalledWith({branchId:'branch1',preId:'pre',postId:'post'});
  expect(e.shadowRoot.textContent).toContain('Métodos com falha');expect(e.shadowRoot.textContent).toContain('+2');
  expect(startExecution).not.toHaveBeenCalled();expect(startTest).not.toHaveBeenCalled();
 });
 function method(name,outcome){return {className:'ExampleTest',methodName:name,outcome};}
 async function compared(preCount,postCount,coverage){
  regressionAvailable.mockResolvedValue(true);
  listExecutions.mockResolvedValue([{Id:'pre',Name:'DTO-001',ExecutionPhase__c:'Pre-Deployment',State__c:'Passed',TestLevel__c:'RunLocalTests'},{Id:'post',Name:'DTO-002',ExecutionPhase__c:'Post-Deployment',State__c:'Failed',TestLevel__c:'RunLocalTests'}]);
  compareExecutions.mockResolvedValue({pre:{name:'DTO-001',state:'Passed',completed:preCount,archiveState:'Complete',coverage},post:{name:'DTO-002',state:'Failed',completed:postCount,archiveState:'Complete',coverage}});
  const e=mount();await flush();button(e,'Comparar Pre × Post').click();await flush();
  const combos=[...e.shadowRoot.querySelectorAll('lightning-combobox,c-dto-record-lookup')];
  combos.find(c=>c.label==='Pre-Deployment').dispatchEvent(new CustomEvent('change',{detail:{value:'pre'}}));
  combos.find(c=>c.label==='Post-Deployment').dispatchEvent(new CustomEvent('change',{detail:{value:'post'}}));await flush();
  button(e,'Comparar execuções').click();await flush();return e;
 }
 it('classifies nominal changes from all verified pages',async()=>{
  const e=await compared(4,4);
  compareMethodIndex.mockResolvedValueOnce({items:[method('regressed','Pass'),method('fixed','Fail')],expected:4,totalPages:2,nextOffset:1})
   .mockResolvedValueOnce({items:[method('missing','Pass'),method('same','Pass')],expected:4,totalPages:2,nextOffset:null})
   .mockResolvedValueOnce({items:[method('regressed','Fail'),method('fixed','Pass'),method('added','Pass'),method('same','Pass')],expected:4,totalPages:1,nextOffset:null});
  button(e,'Comparar métodos').click();await flush();await flush();
  expect(compareMethodIndex).toHaveBeenCalledTimes(3);
  expect(e.shadowRoot.textContent).toContain('ExampleTest.regressed');expect(e.shadowRoot.textContent).toContain('ExampleTest.fixed');
  expect(e.shadowRoot.textContent).toContain('ExampleTest.missing');expect(e.shadowRoot.textContent).toContain('ExampleTest.added');
  expect(e.shadowRoot.textContent).not.toContain('ExampleTest.same');
  expect(startExecution).not.toHaveBeenCalled();
 });
 it('rejects duplicate identities instead of showing a partial diff',async()=>{
  const e=await compared(2,2);
  compareMethodIndex.mockResolvedValueOnce({items:[method('dup','Pass'),method('DUP','Fail')],expected:2,totalPages:1,nextOffset:null});
  button(e,'Comparar métodos').click();await flush();await flush();
  expect(e.shadowRoot.textContent).toContain('Método duplicado');
  expect(e.shadowRoot.textContent).not.toContain('ExampleTest.dup');
 });
 it('compares coverage without inventing absent zero values',async()=>{
  const e=await compared(2,2,{state:'Complete',count:2});
  const row=(id,name,covered,uncovered)=>({componentId:id,name,covered,uncovered});
  compareCoverageIndex.mockResolvedValueOnce({items:[row('a','Example',8,2),row('b','Absent',1,1)],expected:2,totalPages:1,nextOffset:null})
    .mockResolvedValueOnce({items:[row('a','Example',9,1),row('c','Added',0,10)],expected:2,totalPages:1,nextOffset:null});
  button(e,'Comparar cobertura histórica').click();await flush();await flush();
  expect(e.shadowRoot.textContent).toContain('+10.00 pp');expect(e.shadowRoot.textContent).toContain('Absent');
  expect(e.shadowRoot.textContent).toContain('Added');expect(startExecution).not.toHaveBeenCalled();
 });
 it('lists and explicitly associates a verified deployment',async()=>{
  const e=await compared(2,2);
  deploymentCandidates.mockResolvedValue({candidates:[{id:'log1',name:'Deployment fixture',completedAt:'2026-01-01'}],observedJobs:1,ambiguous:false,unconfirmedLogs:0});
  associateDeployment.mockResolvedValue({id:'log1',name:'Deployment fixture',associatedAt:'2026-01-01'});
  button(e,'Consultar deployments').click();await flush();
  const combo=[...e.shadowRoot.querySelectorAll('lightning-combobox,c-dto-record-lookup')].find(x=>x.label==='Metadata Log');
  combo.dispatchEvent(new CustomEvent('change',{detail:{value:'log1'}}));await flush();
  expect(associateDeployment).not.toHaveBeenCalled();
  button(e,'Confirmar vínculo').click();await flush();
  expect(associateDeployment).toHaveBeenCalledWith({branchId:'branch1',preId:'pre',postId:'post',logId:'log1'});
  expect(e.shadowRoot.textContent).toContain('Vínculo registrado');expect(startExecution).not.toHaveBeenCalled();
 });
 it('opens dashboard on demand without triggering Apex tests',async()=>{
  regressionAvailable.mockResolvedValue(true);
  dashboardPage.mockResolvedValue({items:[],nextCursor:null,scanned:0,asOf:'2026-01-20T00:00:00Z',fromTime:'2025-12-21T00:00:00Z'});
  const e=mount();await flush();
  expect(e.shadowRoot.querySelector('c-dto-dashboard')).toBeNull();
  button(e,'Abrir dashboard').click();await flush();
  expect(e.shadowRoot.querySelector('c-dto-dashboard').recordId).toBe('branch1');
  button(e,'Fechar dashboard').click();await flush();
  expect(e.shadowRoot.querySelector('c-dto-dashboard')).toBeNull();
  expect(startExecution).not.toHaveBeenCalled();expect(startTest).not.toHaveBeenCalled();
 });
 it('exports a selected comparison without starting remote tests',async()=>{
  const e=await compared(2,2);
  const oldCreate=URL.createObjectURL,oldRevoke=URL.revokeObjectURL;
  URL.createObjectURL=jest.fn(()=> 'blob:fixture');URL.revokeObjectURL=jest.fn();
  const timer=jest.spyOn(global,'setTimeout').mockImplementation(()=>0);
  const anchor=e.shadowRoot.querySelector('a[data-report-download]');
  const click=jest.spyOn(anchor,'click').mockImplementation(()=>{});
  try{
   button(e,'Exportar comparação JSON').click();await flush();
   expect(URL.createObjectURL.mock.calls[0][0].type).toBe('application/json');
   expect(anchor.download).toBe('DTO-comparacao.json');expect(click).toHaveBeenCalledTimes(1);
   expect(startExecution).not.toHaveBeenCalled();
  }finally{timer.mockRestore();URL.createObjectURL=oldCreate;URL.revokeObjectURL=oldRevoke;}
 });
});
