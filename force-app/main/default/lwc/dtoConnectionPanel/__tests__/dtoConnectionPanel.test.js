import {createElement} from 'lwc';
import Component from 'c/dtoConnectionPanel';
import branchCapabilities from '@salesforce/apex/DTO_ExecutionController.branchCapabilities';
import branchTargets from '@salesforce/apex/DTO_ExecutionController.branchTargets';
import branchProbe from '@salesforce/apex/DTO_ExecutionController.branchProbe';
import branchPanelState from '@salesforce/apex/DTO_ExecutionController.branchPanelState';
import startExecution from '@salesforce/apex/DTO_ExecutionController.startExecution';
import resumeMonitoring from '@salesforce/apex/DTO_ExecutionController.resumeMonitoring';
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
jest.mock('@salesforce/user/Id',()=>({default:'actor1'}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchCapabilities',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchTargets',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchProbe',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchPanelState',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.startExecution',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.resumeMonitoring',()=>({default:jest.fn()}),{virtual:true});
jest.mock('lightning/navigation',()=>{
    const GenerateUrl=Symbol('GenerateUrl');
    const mixin=Base=>class extends Base{[GenerateUrl](page){return Promise.resolve('/lightning/cmp/'+page.attributes.componentName);}};
    mixin.GenerateUrl=GenerateUrl;return {NavigationMixin:mixin};
},{virtual:true});
const flush=async()=>{for(let i=0;i<20;i++)await Promise.resolve();};
const button=(e,label)=>Array.from(e.shadowRoot.querySelectorAll('lightning-button')).find(b=>b.label===label);
function mount(branch='branch1'){const e=createElement('c-dto-connection-panel',{is:Component});e.recordId=branch;document.body.appendChild(e);return e;}
function combo(e,label,value){const c=Array.from(e.shadowRoot.querySelectorAll('lightning-combobox')).find(x=>x.label===label);c.dispatchEvent(new CustomEvent('change',{detail:{value}}));}
function input(e,label,value,checked){const c=Array.from(e.shadowRoot.querySelectorAll('lightning-input')).find(x=>x.label===label);c.value=value;if(checked!==undefined)c.checked=checked;c.dispatchEvent(new CustomEvent('change'));}
async function expand(e){button(e,'Executar testes').click();await flush();}
const doneRun={id:'run1',name:'DTO-1',state:'Passed',completed:4,enqueued:4,failed:0,targetName:'Sandbox',phase:'Standalone',methodState:'Complete',coverageState:'NotArchived',coverageRequested:false};
describe('I2 Branch launch and persisted progress',()=>{
 beforeEach(()=>{jest.clearAllMocks();window.localStorage.clear();branchCapabilities.mockResolvedValue({allowed:true,fullOptions:true});branchTargets.mockResolvedValue([{Id:'target1',Name:'Sandbox A'},{Id:'target2',Name:'Sandbox B'}]);branchProbe.mockResolvedValue({executable:true});branchPanelState.mockResolvedValue({run:null,pendingCount:0});});
 afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);});
 it('hides the panel and never loads data when the Branch capability is denied',async()=>{
  branchCapabilities.mockResolvedValue({allowed:false});const e=mount();await flush();
  expect(e.shadowRoot.querySelector('article')).toBeNull();expect(branchTargets).not.toHaveBeenCalled();expect(branchPanelState).not.toHaveBeenCalled();
 });
 it('starts collapsed, no target probe or POST, then expands with blank manual selection',async()=>{
  const e=mount();await flush();expect(button(e,'Executar testes')).toBeDefined();
  expect(e.shadowRoot.querySelector('lightning-combobox')).toBeNull();expect(branchTargets).not.toHaveBeenCalled();expect(branchProbe).not.toHaveBeenCalled();expect(startExecution).not.toHaveBeenCalled();
  await expand(e);expect(branchTargets).toHaveBeenCalledWith({branchId:'branch1'});expect(button(e,'Iniciar execução').disabled).toBe(true);expect(branchProbe).not.toHaveBeenCalled();
 });
 it('probes automatically, retains current result after out-of-order response, and requires explicit submit',async()=>{
  let resolveA;branchProbe.mockImplementationOnce(()=>new Promise(resolve=>{resolveA=resolve;})).mockResolvedValueOnce({executable:true});
  const e=mount();await flush();await expand(e);combo(e,'Target','target1');combo(e,'Target','target2');await flush();
  resolveA({executable:false});await flush();input(e,'Classe Apex de teste','SampleTest');await flush();
  expect(branchProbe).toHaveBeenLastCalledWith({branchId:'branch1',targetId:'target2'});expect(button(e,'Iniciar execução').disabled).toBe(false);expect(startExecution).not.toHaveBeenCalled();
  startExecution.mockResolvedValue('run1');branchPanelState.mockResolvedValue({run:{...doneRun,state:'Running',completed:1},pendingCount:1});
  button(e,'Iniciar execução').click();await flush();
  expect(startExecution).toHaveBeenCalledTimes(1);expect(startExecution).toHaveBeenCalledWith({branchId:'branch1',targetId:'target2',testLevel:'RunSpecifiedTests',phase:'Standalone',className:'SampleTest',collectCoverage:false,confirmed:false});
  expect(branchPanelState).toHaveBeenLastCalledWith({branchId:'branch1',preferredExecutionId:'run1'});expect(button(e,'Dispensar').disabled).toBe(true);expect(e.shadowRoot.textContent).toContain('Running');expect(e.shadowRoot.querySelectorAll('.step')).toHaveLength(5);expect(e.shadowRoot.querySelector('[role="progressbar"]').getAttribute('aria-valuenow')).toBe('25');
 });
 it('blocks production/unavailable target and requires RunLocalTests confirmation',async()=>{
  branchProbe.mockResolvedValueOnce({executable:false}).mockResolvedValueOnce({executable:true});
  const e=mount();await flush();await expand(e);combo(e,'Target','target1');await flush();input(e,'Classe Apex de teste','SampleTest');await flush();
  expect(button(e,'Iniciar execução').disabled).toBe(true);combo(e,'Target','target2');await flush();combo(e,'Escopo dos testes','RunLocalTests');await flush();
  expect(button(e,'Iniciar execução').disabled).toBe(true);input(e,'Confirmo a execução de todos os testes locais no target selecionado','',true);await flush();expect(button(e,'Iniciar execução').disabled).toBe(false);
 });
 it('opens historical completion only on request, shows compact results and persists dismissal without DML',async()=>{
  branchPanelState.mockResolvedValue({run:doneRun,pendingCount:0});
  const e=mount();await flush();expect(e.shadowRoot.querySelector('.summary')).toBeNull();expect(button(e,'Executar testes')).toBeDefined();button(e,'Última execução').click();await flush();expect(e.shadowRoot.textContent).toContain('Passed');expect(e.shadowRoot.textContent).toContain('Resultados arquivados');expect(e.shadowRoot.querySelector('.steps')).toBeNull();e.shadowRoot.querySelector('.steps-toggle').click();await flush();expect(e.shadowRoot.querySelectorAll('.step')).toHaveLength(5);expect(e.shadowRoot.textContent).toContain('Manifesto completo');
  expect(button(e,'Dispensar')).toBeDefined();button(e,'Dispensar').click();await flush();
  expect(e.shadowRoot.textContent).not.toContain('DTO-1');expect(startExecution).not.toHaveBeenCalled();
  document.body.removeChild(e);const next=mount();await flush();expect(next.shadowRoot.textContent).not.toContain('DTO-1');expect(button(next,'Executar testes')).toBeDefined();
 });
 it('does not dismiss while archive is collecting and clears state on Branch change',async()=>{
  branchPanelState.mockResolvedValueOnce({run:{...doneRun,methodState:'Collecting'},pendingCount:0}).mockResolvedValueOnce({run:null,pendingCount:0});
  const e=mount();await flush();expect(button(e,'Dispensar').disabled).toBe(true);expect(e.shadowRoot.textContent).toContain('Gravando páginas de resultados');
  e.recordId='branch2';await flush();expect(branchCapabilities).toHaveBeenLastCalledWith({branchId:'branch2'});expect(e.shadowRoot.textContent).not.toContain('DTO-1');
 });
 it('restores active execution with five vertical steps and honest progress without a total',async()=>{
  branchPanelState.mockResolvedValue({run:{...doneRun,state:'Running',enqueued:null,completed:2,methodState:'NotArchived',coverageRequested:true},pendingCount:1});
  const e=mount();await flush();expect(e.shadowRoot.querySelectorAll('.step')).toHaveLength(5);expect(e.shadowRoot.querySelector('[role="progressbar"]')).toBeNull();expect(e.shadowRoot.textContent).toContain('total não confirmado');expect(button(e,'Dispensar').disabled).toBe(true);expect(e.shadowRoot.querySelector('.mark.running')).toBeTruthy();
 });
 it('preserves a confirmed test outcome separately from failed snapshot capture',async()=>{
  branchPanelState.mockResolvedValue({run:{...doneRun,methodState:'Failed',coverageRequested:true,coverageState:'NotArchived'},pendingCount:0});
  const e=mount();await flush();button(e,'Última execução').click();await flush();expect(e.shadowRoot.textContent).toContain('Passed');expect(e.shadowRoot.textContent).toContain('Arquivamento não concluído');expect(e.shadowRoot.querySelector('.mark.failed')).toBeTruthy();expect(e.shadowRoot.querySelector('.kpis')).toBeNull();
 });
});
