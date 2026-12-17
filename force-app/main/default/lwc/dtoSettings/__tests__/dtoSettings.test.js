import {createElement} from 'lwc';
import DtoSettings from 'c/dtoSettings';
import caps from '@salesforce/apex/DTO_ConnectionController.managementCapabilities';
import list from '@salesforce/apex/DTO_ConnectionController.managedTargets';
import history from '@salesforce/apex/DTO_ExecutionController.appHistoryPage';
import inv from '@salesforce/apex/DTO_ExecutionController.settingsInventory';
import save from '@salesforce/apex/DTO_ExecutionController.saveRetention';
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.managementCapabilities',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.managedTargets',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.appHistoryPage',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.settingsInventory',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.saveRetention',()=>({default:jest.fn()}),{virtual:true});
const flush=async()=>{for(let i=0;i<40;i++)await Promise.resolve();};
const button=(e,label)=>[...e.shadowRoot.querySelectorAll('lightning-button')].find(b=>b.label===label);
const pencil=e=>e.shadowRoot.querySelector('lightning-button-icon');
const activate=async(e,value)=>{const tab=[...e.shadowRoot.querySelectorAll('lightning-tab')].find(x=>x.value===value);tab.dispatchEvent(new CustomEvent('active'));await flush();};
const mount=async()=>{const e=createElement('c-dto-settings',{is:DtoSettings});document.body.appendChild(e);await flush();return e;};
beforeEach(()=>{jest.clearAllMocks();caps.mockResolvedValue({admin:false,operate:true,targetRead:true,organizationRead:true,branchRead:true,executionRead:true,comparisonRead:false});list.mockResolvedValue({items:[]});history.mockResolvedValue({items:[{id:'r1',branchId:'b1',branchName:'Branch 1',name:'DTO-1',state:'Passed',createdAt:'2026-12-17'}],scanned:1,asOf:'2026-12-17',fromTime:'2026-11-17',nextCursor:null});inv.mockResolvedValue([{id:'r1',available:true,methodState:'Complete',coverageState:'Complete',fileCount:2,visibleFiles:1,visibleBytes:2048,sizeComplete:false,retention:{days:90,due:false}}]);});
afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);});
it('shows the five sections and performs no remote or inventory call on load',async()=>{
 const e=await mount();expect(e.shadowRoot.querySelectorAll('lightning-tab')).toHaveLength(5);expect(history).not.toHaveBeenCalled();expect(inv).not.toHaveBeenCalled();expect(list).not.toHaveBeenCalled();expect(e.shadowRoot.textContent).toContain('0.4.0');
});
it('reports partial visible inventory and prevents RM retention mutation',async()=>{
 const e=await mount();await activate(e,'storage');button(e,'Consultar inventário').click();await flush();
 expect(inv).toHaveBeenCalledWith({executionIds:['r1']});expect(e.shadowRoot.textContent).toContain('Parcial');expect(e.shadowRoot.textContent).toContain('2.00 KiB');
 await activate(e,'retention');expect(pencil(e).disabled).toBe(true);expect(save).not.toHaveBeenCalled();
});
it('admin saves review policy without capture or deletion',async()=>{
 caps.mockResolvedValue({admin:true,operate:true});save.mockResolvedValue({days:90});const e=await mount();await activate(e,'retention');button(e,'Consultar inventário').click();await flush();pencil(e).click();await flush();expect(e.shadowRoot.querySelector('td.retention-cell select')).not.toBeNull();expect([...e.shadowRoot.querySelectorAll('tr lightning-button')].some(b=>b.label==='Salvar prazo')).toBe(true);button(e,'Salvar prazo').click();await flush();
 expect(save).toHaveBeenCalledWith({branchId:'b1',executionId:'r1',days:90});expect(e.shadowRoot.textContent).toContain('Nenhum arquivo foi excluído');
});
it('diagnostics runs on demand and preserves zero results as a successful read',async()=>{
 const e=await mount();await activate(e,'diagnostic');expect(list).not.toHaveBeenCalled();button(e,'Executar diagnóstico').click();await flush();expect(list).toHaveBeenCalledWith({afterId:null});expect(e.shadowRoot.textContent).toContain('Consulta autorizada concluída');expect(e.shadowRoot.textContent).toContain('Não consultada');expect(save).not.toHaveBeenCalled();
});

it('cancels the inline draft without saving',async()=>{caps.mockResolvedValue({admin:true,operate:true});const e=await mount();await activate(e,'retention');button(e,'Consultar inventário').click();await flush();pencil(e).click();await flush();const editor=e.shadowRoot.querySelector('td.retention-cell select');editor.value='180';editor.dispatchEvent(new Event('change'));await flush();button(e,'Cancelar').click();await flush();expect(e.shadowRoot.querySelector('td.retention-cell select')).toBeNull();expect(e.shadowRoot.querySelector('td.retention-cell').textContent).toContain('90 dias');expect(save).not.toHaveBeenCalled();});
