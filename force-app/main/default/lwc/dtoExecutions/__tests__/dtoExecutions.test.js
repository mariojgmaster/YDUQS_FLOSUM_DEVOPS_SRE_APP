import {createElement} from 'lwc';
import Component from 'c/dtoExecutions';
it('mounts history mode',()=>{const e=createElement('c-dto-executions',{is:Component});document.body.appendChild(e);expect(e.shadowRoot.querySelector('c-dto-overview').mode).toBe('executions');document.body.removeChild(e);});
