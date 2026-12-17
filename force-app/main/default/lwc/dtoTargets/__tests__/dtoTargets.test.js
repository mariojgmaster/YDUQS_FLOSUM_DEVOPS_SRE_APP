import {createElement} from 'lwc';
import Component from 'c/dtoTargets';
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
it('identifies the planned delivery without fabricated values',()=>{const e=createElement('c-dto-targets',{is:Component});document.body.appendChild(e);expect(e.shadowRoot.textContent).toContain('Disponível no incremento I6');document.body.removeChild(e);});
