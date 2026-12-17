import {createElement} from 'lwc';
import Component from 'c/dtoCoverage';
it('monta a experiência Code Coverage',()=>{const e=createElement('c-dto-coverage',{is:Component});document.body.appendChild(e);expect(e.shadowRoot.querySelector('c-dto-analysis-workspace').mode).toBe('coverage');document.body.removeChild(e);});
