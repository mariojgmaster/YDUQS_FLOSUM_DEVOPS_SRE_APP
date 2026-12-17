import {createElement} from 'lwc';
import Component from 'c/dtoComparisons';
it('monta a experiência Comparações',()=>{const e=createElement('c-dto-comparisons',{is:Component});document.body.appendChild(e);expect(e.shadowRoot.querySelector('c-dto-analysis-workspace').mode).toBe('comparison');document.body.removeChild(e);});
