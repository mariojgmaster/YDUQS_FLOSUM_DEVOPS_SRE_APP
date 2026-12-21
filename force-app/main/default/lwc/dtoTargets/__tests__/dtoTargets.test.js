import {createElement} from 'lwc';
import DtoTargets from 'c/dtoTargets';
import caps from '@salesforce/apex/DTO_ConnectionController.managementCapabilities';
import list from '@salesforce/apex/DTO_ConnectionController.managedTargets';
import orgs from '@salesforce/apex/DTO_ConnectionController.searchManagedOrganizations';
import save from '@salesforce/apex/DTO_ConnectionController.saveManagedTarget';
import probe from '@salesforce/apex/DTO_ConnectionController.probeManagedTarget';
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.managementCapabilities',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.managedTargets',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.searchManagedOrganizations',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.saveManagedTarget',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ConnectionController.probeManagedTarget',()=>({default:jest.fn()}),{virtual:true});
const row={id:'t1',name:'UAT',organizationId:'o1',organizationName:'Flosum UAT',credential:'DTO_UAT',enabled:false,modifiedAt:'2026-12-17T00:00:00Z'};
const flush=async()=>{for(let i=0;i<30;i++)await Promise.resolve();};
const button=(e,label)=>[...e.shadowRoot.querySelectorAll('lightning-button')].find(b=>b.label===label);
const field=(e,label)=>[...e.shadowRoot.querySelectorAll('lightning-input,lightning-combobox,c-dto-record-lookup')].find(b=>b.label===label);
const mount=async()=>{const e=createElement('c-dto-targets',{is:DtoTargets});document.body.appendChild(e);await flush();return e;};
beforeEach(()=>{jest.clearAllMocks();caps.mockResolvedValue({admin:false});list.mockResolvedValue({items:[row],nextCursor:null});orgs.mockResolvedValue([{id:'o1',name:'Flosum UAT'}]);});
afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);});
it('lists inactive targets and RM can only verify connectivity explicitly',async()=>{
 const e=await mount();expect(probe).not.toHaveBeenCalled();expect(e.shadowRoot.textContent).toContain('Não verificado');expect(button(e,'Novo target').disabled).toBe(true);expect(button(e,'Editar').disabled).toBe(true);
 probe.mockResolvedValue({connected:true,kind:'sandbox',executionEligible:false,checkedAt:'2026-12-17T12:00:00Z'});button(e,'Testar').click();await flush();
 expect(probe).toHaveBeenCalledWith({targetId:'t1'});expect(e.shadowRoot.textContent).toContain('Execução bloqueada');expect(save).not.toHaveBeenCalled();
});
it('shows production connectivity and nonblocking warning',async()=>{
 list.mockResolvedValue({items:[{...row,enabled:true,name:'PRODUÇÃO'}],nextCursor:null});
 const e=await mount();probe.mockResolvedValue({connected:true,kind:'não sandbox',production:true,executionEligible:true,checkedAt:'2026-12-17T12:00:00Z'});
 button(e,'Testar').click();await flush();expect(e.shadowRoot.textContent).toContain('Conectado');expect(e.shadowRoot.textContent).toContain('Atenção: Produção');expect(e.shadowRoot.textContent).not.toContain('Execução bloqueada');
});
it('admin edits a target with optimistic version and no automatic callout',async()=>{
 caps.mockResolvedValue({admin:true});save.mockResolvedValue('t1');const e=await mount();button(e,'Editar').click();await flush();
 expect(orgs).toHaveBeenCalled();const name=field(e,'Nome do target');name.value='UAT updated';name.dispatchEvent(new CustomEvent('change'));await flush();
 button(e,'Salvar target').click();await flush();expect(save).toHaveBeenCalledWith({targetId:'t1',name:'UAT updated',organizationId:'o1',credential:'DTO_UAT',enabled:false,expectedModifiedAt:row.modifiedAt});expect(probe).not.toHaveBeenCalled();
});
it('reports a sanitized connectivity error and keeps refresh available',async()=>{
 const e=await mount();probe.mockRejectedValue({body:{message:'Identidade REST: HTTP 403'}});button(e,'Testar').click();await flush();expect(e.shadowRoot.textContent).toContain('HTTP 403');expect(e.shadowRoot.textContent).toContain('Indisponível');expect(button(e,'Atualizar').disabled).toBe(false);
});

it('searches authorized organizations and ignores a stale response',async()=>{caps.mockResolvedValue({admin:true});const e=await mount();button(e,'Novo target').click();await flush();const org=field(e,'Organização Flosum');let resolveOld;orgs.mockImplementationOnce(()=>new Promise(r=>{resolveOld=r;}));orgs.mockResolvedValueOnce([{id:'o2',name:'Org QA'}]);org.dispatchEvent(new CustomEvent('search',{detail:{term:'UA'}}));org.dispatchEvent(new CustomEvent('search',{detail:{term:'QA'}}));await flush();resolveOld([{id:'o1',name:'Flosum UAT'}]);await flush();expect(org.options).toEqual([{label:'Org QA',value:'o2'}]);expect(org.resultTerm).toBe('QA');expect(probe).not.toHaveBeenCalled();});
