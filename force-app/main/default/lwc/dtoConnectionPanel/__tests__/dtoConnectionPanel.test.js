import { createElement } from 'lwc';
import Component from 'c/dtoConnectionPanel';
import listTargets from '@salesforce/apex/DTO_ConnectionController.listTargets';
import testConnection from '@salesforce/apex/DTO_ConnectionController.testConnection';
jest.mock('@salesforce/apex/DTO_ConnectionController.listTargets',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.testConnection',()=>({default:jest.fn()}),{virtual:true});
const flush=async()=>{for(let i=0;i<12;i++)await Promise.resolve();};
function mount(){const e=createElement('c-dto-connection-panel',{is:Component});document.body.appendChild(e);return e;}
describe('DTO connectivity',()=>{
 beforeEach(()=>{jest.clearAllMocks();listTargets.mockResolvedValue([{Id:'target1',Name:'Sandbox'}]);});
 afterEach(()=>{document.body.innerHTML='';});
 it('requires a target and probes only on click',async()=>{
  const e=mount(); await flush();
  const combo=e.shadowRoot.querySelector('lightning-combobox');
  expect(combo.options).toEqual([{label:'Sandbox',value:'target1'}]);
  expect(testConnection).not.toHaveBeenCalled();
  combo.dispatchEvent(new CustomEvent('change',{detail:{value:'target1'}}));await flush();
  testConnection.mockResolvedValue('Conexão validada');
  e.shadowRoot.querySelector('lightning-button').click();await flush();
  expect(testConnection).toHaveBeenCalledWith({targetId:'target1'});
  expect(e.shadowRoot.textContent).toContain('Conexão validada');
 });
 it('shows empty configuration',async()=>{
  listTargets.mockResolvedValue([]);const e=mount();await flush();
  expect(e.shadowRoot.textContent).toContain('Nenhum target ativo');
 });
});
