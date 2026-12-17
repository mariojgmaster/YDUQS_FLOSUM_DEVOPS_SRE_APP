import {createElement} from 'lwc';
import Component from 'c/dtoComparisons';
jest.mock('@salesforce/customPermission/DTO_Operate',()=>({default:true}),{virtual:true});
it('identifies the planned delivery without fabricated values',()=>{const e=createElement('c-dto-comparisons',{is:Component});document.body.appendChild(e);expect(e.shadowRoot.textContent).toContain('Disponível no incremento I5');document.body.removeChild(e);});
