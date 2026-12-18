import {createElement} from 'lwc';
import DtoRecordLookup from 'c/dtoRecordLookup';
const flush=async()=>{for(let i=0;i<20;i++)await Promise.resolve();};
const items=[{label:'Organização UAT',value:'uat'},{label:'Branch B-2409',value:'branch'},{label:'Org QA',value:'qa'}];
const mount=async(props={})=>{const el=createElement('c-dto-record-lookup',{is:DtoRecordLookup});Object.assign(el,{label:'Registro',options:items},props);document.body.appendChild(el);await flush();return el;};
const input=e=>e.shadowRoot.querySelector('input');
const type=async(e,term)=>{const i=input(e);i.value=term;i.dispatchEvent(new Event('input'));await flush();};
const options=e=>[...e.shadowRoot.querySelectorAll('[role="option"]')];
const key=async(e,k)=>{input(e).dispatchEvent(new KeyboardEvent('keydown',{key:k}));await flush();};
afterEach(()=>{while(document.body.firstChild)document.body.removeChild(document.body.firstChild);jest.useRealTimers();});
it('filters case and accents, selects a record with the keyboard, and clears to the configured sentinel',async()=>{
 const e=await mount({emptyValue:'all',value:'all'});const change=jest.fn(ev=>{e.value=ev.detail.value;});e.addEventListener('change',change);
 await type(e,'ORGANIZACAO');expect(options(e)).toHaveLength(1);await key(e,'ArrowDown');await key(e,'Enter');
 expect(change.mock.calls[0][0].detail.value).toBe('uat');expect(e.shadowRoot.textContent).toContain('Organização UAT');expect(input(e)).toBeNull();expect(e.shadowRoot.querySelector('.selected-field .selected-label').textContent).toBe('Organização UAT');expect(e.shadowRoot.querySelector('.selected-list')).toBeNull();
 e.shadowRoot.querySelector('lightning-button-icon').click();await flush();expect(change.mock.calls[1][0].detail.value).toBe('all');expect(input(e)).not.toBeNull();
});
it('does not accept unmatched text and supports multi-select without duplicates',async()=>{
 const e=await mount({multiple:true,value:[]});const change=jest.fn(ev=>{e.value=ev.detail.value;});e.addEventListener('change',change);
 await type(e,'inventado');expect(options(e)).toHaveLength(0);await key(e,'Enter');expect(change).not.toHaveBeenCalled();
 await type(e,'UAT');options(e)[0].click();await flush();expect(e.value).toEqual(['uat']);
 await type(e,'UAT');expect(options(e)).toHaveLength(0);
 await type(e,'QA');options(e)[0].click();await flush();expect(e.value).toEqual(['uat','qa']);expect(e.shadowRoot.querySelector('.selected-field')).toBeNull();expect(input(e)).not.toBeNull();expect(e.shadowRoot.querySelectorAll('.selected-list .slds-pill')).toHaveLength(2);expect(input(e).compareDocumentPosition(e.shadowRoot.querySelector('.selected-list')) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
});
it('debounces remote lookup and never presents old results for a new term',async()=>{
 jest.useFakeTimers();const e=await mount({remote:true,resultTerm:'',options:items});const search=jest.fn();e.addEventListener('search',search);
 await type(e,'UAT');expect(options(e)).toHaveLength(0);expect(search).not.toHaveBeenCalled();jest.advanceTimersByTime(250);expect(search.mock.calls[0][0].detail.term).toBe('UAT');
 e.resultTerm='UAT';e.options=[items[0]];await flush();expect(options(e)).toHaveLength(1);
 await type(e,'QA');expect(options(e)).toHaveLength(0);e.resultTerm='UAT';await flush();expect(options(e)).toHaveLength(0);
});
it('keeps the disabled lookup noninteractive',async()=>{const e=await mount({disabled:true});expect(input(e).disabled).toBe(true);input(e).dispatchEvent(new Event('focus'));await flush();expect(options(e)).toHaveLength(0);});

it('uses record icons in results and selected field, preserves optional descriptions and disables clearing when disabled',async()=>{const e=await mount({label:'Branch',options:[{label:'Branch B-2409',value:'branch',description:'Release UAT',iconName:'standard:folder'}]});await type(e,'2409');expect(options(e)[0].textContent).toContain('Release UAT');expect(options(e)[0].querySelector('lightning-icon').iconName).toBe('standard:folder');e.value='branch';e.disabled=true;await flush();expect(e.shadowRoot.querySelector('.selected-field_disabled')).not.toBeNull();expect(e.shadowRoot.querySelector('.selected-icon').iconName).toBe('standard:folder');expect(e.shadowRoot.querySelector('lightning-button-icon').disabled).toBe(true);});
