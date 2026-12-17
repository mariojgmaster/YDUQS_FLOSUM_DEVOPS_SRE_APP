import {createElement} from 'lwc';
import Component from 'c/dtoExecutionWorkspace';
import {CurrentPageReference} from 'lightning/navigation';
import branchCapabilities from '@salesforce/apex/DTO_ExecutionController.branchCapabilities';
import branchPanelState from '@salesforce/apex/DTO_ExecutionController.branchPanelState';
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchCapabilities',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.branchPanelState',()=>({default:jest.fn()}),{virtual:true});
const flush=async()=>{for(let i=0;i<20;i++)await Promise.resolve();};
function mount(){const e=createElement('c-dto-execution-workspace',{is:Component});document.body.appendChild(e);return e;}
describe('DTO URL-addressable transition',()=>{
 afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);jest.clearAllMocks();});
 it('never mounts the legacy workspace for an unauthorized branch',async()=>{
  branchCapabilities.mockResolvedValue({allowed:false});const e=mount();CurrentPageReference.emit({state:{c__branchId:'other',c__executionId:'run1'}});await flush();
  expect(branchCapabilities).toHaveBeenCalledWith({branchId:'other'});expect(branchPanelState).not.toHaveBeenCalled();expect(e.shadowRoot.querySelector('c-dto-legacy-workspace')).toBeNull();
 });
 it('rejects a mismatched execution before mounting the history workspace',async()=>{
  branchCapabilities.mockResolvedValue({allowed:true});branchPanelState.mockResolvedValue({run:{id:'run2',state:'Passed'}});
  const e=mount();CurrentPageReference.emit({state:{c__branchId:'branch1',c__executionId:'run1'}});await flush();
  expect(branchPanelState).toHaveBeenCalledWith({branchId:'branch1',preferredExecutionId:'run1'});expect(e.shadowRoot.querySelector('c-dto-legacy-workspace')).toBeNull();
 });
});
