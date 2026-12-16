import { LightningElement, api } from 'lwc';
import listTargets from '@salesforce/apex/DTO_ConnectionController.listTargets';
import testConnection from '@salesforce/apex/DTO_ConnectionController.testConnection';
export default class DtoConnectionPanel extends LightningElement {
    @api recordId;
    options = [];
    selected = '';
    busy = false;
    message = '';
    failed = false;
    connectedCallback() { this.load(); }
    get disabled() { return this.busy || !this.selected; }
    get messageClass() { return this.failed ? 'slds-text-color_error' : 'slds-text-color_success'; }
    async load() {
        this.busy = true;
        try {
            const rows = await listTargets();
            this.options = rows.map(row => ({ label: row.Name, value: row.Id }));
            if (!this.options.length) { this.failed = true; this.message = 'Nenhum target ativo. Configure DTO Test Targets.'; }
        } catch (e) { this.failed = true; this.message = 'Não foi possível carregar targets. Verifique permissões.'; }
        finally { this.busy = false; }
    }
    changeTarget(event) { this.selected = event.detail.value; this.message = ''; this.failed = false; }
    async runProbe() {
        if (this.disabled) return;
        this.busy = true; this.message = ''; this.failed = false;
        try { this.message = await testConnection({ targetId: this.selected }); }
        catch (e) { this.failed = true; this.message = e?.body?.message || 'Conexão indisponível.'; }
        finally { this.busy = false; }
    }
}
