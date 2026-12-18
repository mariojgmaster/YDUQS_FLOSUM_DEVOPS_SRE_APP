import { LightningElement, api } from 'lwc';
const normalize = x => String(x ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLocaleLowerCase().trim();
const LIMIT = 50;
export default class DtoRecordLookup extends LightningElement {
    @api label = 'Registro';
    @api options = [];
    @api iconName = '';
    @api value = '';
    @api emptyValue = '';
    @api placeholder = 'Buscar registros…';
    @api disabled = false;
    @api required = false;
    @api multiple = false;
    @api remote = false;
    @api loading = false;
    @api searchError = '';
    @api resultTerm = '';
    @api minChars = 0;
    term = ''; opened = false; activeIndex = -1; timer;
    get selectedValues() {
        return this.multiple ? (Array.isArray(this.value) ? this.value : []) :
            (this.value && this.value !== this.emptyValue ? [this.value] : []);
    }
    get defaultIcon() {
        if (this.iconName) return this.iconName;
        const label=normalize(this.label);
        if (label.includes('branch')) return 'standard:folder';
        if (label.includes('solicitante')) return 'standard:user';
        if (label.includes('target') || label.includes('organizacao')) return 'standard:account';
        if (label.includes('execucao') || label.includes('deployment') || label.includes('metadata log')) return 'standard:task';
        return 'standard:record';
    }
    get selected() {
        return this.selectedValues.map(value => {
            const option=(this.options || []).find(o => o.value === value);
            return {value,label:option?.label || 'Registro selecionado',iconName:option?.iconName || this.defaultIcon};
        });
    }
    get selectedSingle() { return this.selected[0]; }
    get showSingleSelection() { return !this.multiple && this.hasSelected; }
    get showMultipleSelection() { return this.multiple && this.hasSelected; }
    get singleFieldClass() { return 'slds-input selected-field' + (this.disabled ? ' selected-field_disabled' : ''); }
    get hasSelected() { return this.selectedValues.length > 0; }
    get showInput() { return this.multiple || !this.hasSelected; }
    get effectivePlaceholder() { return this.emptyValue === 'all' ? 'Todos · Buscar registros…' : this.placeholder; }
    get expanded() { return this.opened && !this.disabled && this.showInput; }
    get tooShort() { return this.remote && this.term.trim().length < Number(this.minChars); }
    get waiting() { return this.remote && !this.tooShort && (this.loading || this.resultTerm !== this.term.trim()); }
    get visibleError() { return !this.waiting && !this.tooShort ? this.searchError : ''; }
    get matched() {
        if (this.tooShort || this.waiting || this.visibleError) return [];
        const q = normalize(this.term);
        return (this.options || []).filter(o => o && o.value != null && (!this.multiple || !this.selectedValues.includes(o.value)) &&
            (this.remote || !q || normalize(o.label + ' ' + (o.description || '')).includes(q)));
    }
    get rows() {
        return this.matched.slice(0, LIMIT).map((o, i) => ({...o, iconName:o.iconName || this.defaultIcon, domId: 'lookup-option-' + i,
            selected: this.selectedValues.includes(o.value), css: 'slds-media slds-media_center slds-listbox__option slds-listbox__option_entity' + (i === this.activeIndex ? ' slds-has-focus' : '')}));
    }
    get hasRows() { return this.rows.length > 0; }
    get truncated() { return this.matched.length > LIMIT; }
    get activeId() { return this.activeIndex >= 0 && this.activeIndex < this.rows.length ? this.rows[this.activeIndex].domId : null; }
    get minimumHint() { return 'Digite pelo menos ' + this.minChars + ' caracteres.'; }
    get rootClass() { return 'slds-combobox slds-dropdown-trigger slds-dropdown-trigger_click' + (this.expanded ? ' slds-is-open' : ''); }
    disconnectedCallback() { clearTimeout(this.timer); }
    queueSearch(immediate = false) {
        clearTimeout(this.timer);
        if (!this.remote || this.tooShort || this.disabled) return;
        const term = this.term.trim();
        const fire = () => { if (this.expanded && term === this.term.trim()) this.dispatchEvent(new CustomEvent('search', {detail:{term}})); };
        if (immediate) fire(); else this.timer = setTimeout(fire, 250);
    }
    open() { if (this.disabled || this.opened) return; this.opened = true; this.activeIndex = -1; if (this.remote && (this.resultTerm !== this.term.trim() || this.searchError)) this.queueSearch(true); }
    close() { this.opened = false; this.activeIndex = -1; clearTimeout(this.timer); }
    handleInput(e) { e.stopPropagation(); this.term = e.target.value; this.opened = true; this.activeIndex = -1; this.queueSearch(); }
    stopNativeChange(e) { e.stopPropagation(); }
    preventBlur(e) { e.preventDefault(); }
    selectOption(e) { const row = this.rows.find(o => String(o.value) === e.currentTarget.dataset.value); if (row) this.choose(row); }
    choose(row) {
        if (this.disabled || !row) return;
        this.term = ''; this.close();
        const value = this.multiple ? [...this.selectedValues, row.value] : row.value;
        this.dispatchEvent(new CustomEvent('change', {detail:{value,label:row.label}}));
        Promise.resolve().then(() => {
            if (this.multiple) this.template.querySelector('input')?.focus();
            else this.template.querySelector('.clear-selection')?.focus?.();
        });
    }
    remove(e) {
        if (this.disabled) return;
        const removed = e.currentTarget.dataset.value;
        const value = this.multiple ? this.selectedValues.filter(v => String(v) !== removed) : this.emptyValue;
        this.term = ''; this.close();
        this.dispatchEvent(new CustomEvent('change', {detail:{value,label:''}}));
        Promise.resolve().then(() => this.template.querySelector('input')?.focus());
    }
    handleKey(e) {
        if (this.disabled) return;
        if (e.key === 'Escape' || e.key === 'Tab') { this.close(); if (e.key === 'Escape') e.preventDefault(); return; }
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
            e.preventDefault(); this.open(); const count = this.rows.length;
            if (count) this.activeIndex = e.key === 'ArrowDown' ? (this.activeIndex + 1) % count : (this.activeIndex <= 0 ? count - 1 : this.activeIndex - 1);
        } else if (e.key === 'Enter' && this.expanded) {
            e.preventDefault(); if (this.activeIndex >= 0) this.choose(this.rows[this.activeIndex]);
        }
    }
}
