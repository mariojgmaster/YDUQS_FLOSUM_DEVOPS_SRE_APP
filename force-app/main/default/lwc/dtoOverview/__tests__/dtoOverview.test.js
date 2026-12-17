
import {createElement} from 'lwc';
import Component from 'c/dtoOverview';
import appHistoryPage from '@salesforce/apex/DTO_ExecutionController.appHistoryPage';
import {csv,dashboardMetrics,dailyTrend} from 'c/dtoReportUtils';
jest.mock('@salesforce/apex/DTO_ExecutionController.appHistoryPage',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
const flush=async()=>{for(let i=0;i<24;i++)await Promise.resolve();};
const at='2026-01-20T00:00:00Z',from='2025-12-21T00:00:00Z';
const rows=[
 {id:'one',name:'DTO-1',branchId:'b',branchName:'Example',targetId:'t',targetName:'Target A',state:'Passed',phase:'Pre-Deployment',scope:'RunLocalTests',confirmed:true,methods:10,failed:0,elapsedSeconds:60,createdAt:'2026-01-01T00:00:00Z'},
 {id:'two',name:'DTO-2',branchId:'b',branchName:'Example',targetId:'t',targetName:'Target A',state:'Failed',phase:'Post-Deployment',scope:'RunLocalTests',confirmed:true,methods:10,failed:2,elapsedSeconds:180,createdAt:'2026-01-02T00:00:00Z',coverageRequested:true,deploymentId:'log1'},
 {id:'three',name:'DTO-3',branchId:'b',branchName:'Example',targetId:'t',targetName:'Target A',state:'Running',confirmed:false,methods:2,failed:0,createdAt:'2026-01-02T00:00:00Z'}];
const page=(items,nextCursor=null)=>({items,nextCursor,asOf:at,fromTime:from,scanned:items.length});
function mount(){const e=createElement('c-dto-overview',{is:Component});document.body.appendChild(e);return e;}
afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);jest.clearAllMocks();});
it('calculates confirmed metrics and daily trend',()=>{
 const m=dashboardMetrics(rows);expect(m.total).toBe(3);expect(m.successRate).toBe(50);expect(m.methods).toBe(20);expect(m.failures).toBe(2);expect(m.active).toBe(1);expect(m.median).toBe(120);expect(m.linked).toBe(1);
 expect(dashboardMetrics([]).successRate).toBeNull();expect(dailyTrend(rows)[1].total).toBe(2);
});
it('escapes CSV cells and neutralizes spreadsheet formulas',()=>{
 const output=csv(['name','count'],[['=HYPERLINK("x")',-2],['a;b',null],['  @SUM(A1)',3]]);
 expect(output).toContain("'=HYPERLINK");expect(output).toContain('"a;b"');expect(output).toContain('"-2"');expect(output).toContain("'  @SUM");
});
it('loads all pages before showing indicators and filters by phase',async()=>{
 appHistoryPage.mockResolvedValueOnce(page(rows.slice(0,2),'two')).mockResolvedValueOnce(page(rows.slice(2)));
 const e=mount();await flush();
 expect(appHistoryPage).toHaveBeenCalledTimes(2);expect(e.shadowRoot.textContent).toContain('50.0%');expect(e.shadowRoot.textContent).toContain('DTO-3');
 const combo=[...e.shadowRoot.querySelectorAll('lightning-combobox')].find(x=>x.label==='Fase');
 combo.dispatchEvent(new CustomEvent('change',{detail:{value:'Post-Deployment'}}));await flush();
 expect(e.shadowRoot.textContent).toContain('DTO-2');expect(e.shadowRoot.textContent).not.toContain('DTO-3');
});
it('fails closed when a page repeats a record',async()=>{
 appHistoryPage.mockResolvedValueOnce(page(rows.slice(0,1),'one')).mockResolvedValueOnce(page(rows.slice(0,1)));
 const e=mount();await flush();expect(e.shadowRoot.textContent).toContain('Histórico duplicado');expect(e.shadowRoot.textContent).not.toContain('Execuções recentes');
});
