import {createElement} from 'lwc';
import Component from 'c/dtoJobRecovery';
import findSubmissionCandidates from '@salesforce/apex/DTO_ExecutionController.findSubmissionCandidates';
import attachSubmissionJob from '@salesforce/apex/DTO_ExecutionController.attachSubmissionJob';
jest.mock('@salesforce/apex/DTO_ExecutionController.findSubmissionCandidates',()=>({default:jest.fn()}),{virtual:true});
jest.mock('@salesforce/apex/DTO_ExecutionController.attachSubmissionJob',()=>({default:jest.fn()}),{virtual:true});
const flush=async()=>{for(let i=0;i<15;i++)await Promise.resolve();};
const job='707000000000001', other='707000000000002';
const candidate=jobId=>({jobId,createdAt:'2026-12-21T14:29:30.000Z',status:'Processing'});
const button=(e,label)=>Array.from(e.shadowRoot.querySelectorAll('lightning-button')).find(b=>b.label===label);
function mount(){const e=createElement('c-dto-job-recovery',{is:Component});e.branchId='branch';e.executionId='run';document.body.appendChild(e);return e;}
function confirm(e){const input=e.shadowRoot.querySelector('lightning-input[type="checkbox"]')||Array.from(e.shadowRoot.querySelectorAll('lightning-input')).find(i=>i.type==='checkbox');input.checked=true;input.dispatchEvent(new CustomEvent('change'));}
function manual(e,value){const input=Array.from(e.shadowRoot.querySelectorAll('lightning-input')).find(i=>i.type==='text');input.value=value;input.dispatchEvent(new CustomEvent('change'));}
describe('recovery of an existing remote job',()=>{
 beforeEach(()=>{jest.resetAllMocks();findSubmissionCandidates.mockResolvedValue({candidates:[candidate(job)]});attachSubmissionJob.mockResolvedValue(true);});
 afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);});
 it('suggests one candidate but requires explicit confirmation before attachment',async()=>{
  const e=mount();const recovered=jest.fn();e.addEventListener('recovered',recovered);button(e,'Recuperar Job').click();await flush();
  expect(findSubmissionCandidates).toHaveBeenCalledWith({branchId:'branch',executionId:'run'});
  expect(e.shadowRoot.querySelector('lightning-combobox').value).toBe(job);
  expect(button(e,'Vincular e retomar').disabled).toBe(true);expect(attachSubmissionJob).not.toHaveBeenCalled();
  confirm(e);await flush();expect(button(e,'Vincular e retomar').disabled).toBe(false);
  button(e,'Vincular e retomar').click();await flush();
  expect(attachSubmissionJob).toHaveBeenCalledWith({branchId:'branch',executionId:'run',remoteJobId:job,confirmed:true});
  expect(recovered).toHaveBeenCalledTimes(1);
 });
 it('never selects multiple candidates automatically and resets confirmation when ID changes',async()=>{
  findSubmissionCandidates.mockResolvedValue({candidates:[candidate(job),candidate(other)]});
  const e=mount();button(e,'Recuperar Job').click();await flush();
  expect(e.shadowRoot.querySelector('lightning-combobox').value).toBe('');
  manual(e,job);confirm(e);await flush();expect(button(e,'Vincular e retomar').disabled).toBe(false);
  manual(e,other);await flush();expect(button(e,'Vincular e retomar').disabled).toBe(true);
  confirm(e);await flush();manual(e,'invalid');confirm(e);await flush();
  expect(button(e,'Vincular e retomar').disabled).toBe(true);expect(attachSubmissionJob).not.toHaveBeenCalled();
 });
});
