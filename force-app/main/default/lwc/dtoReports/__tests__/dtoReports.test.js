import {createElement} from 'lwc';
import Component from 'c/dtoReports';
it('monta a experiência Relatórios',()=>{const e=createElement('c-dto-reports',{is:Component});document.body.appendChild(e);expect(e.shadowRoot.querySelector('c-dto-analysis-workspace').mode).toBe('reports');document.body.removeChild(e);});
