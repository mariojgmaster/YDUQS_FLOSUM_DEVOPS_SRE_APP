// Dependency-free check of component logic; not a substitute for Jest/LWC compilation.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';

const path = new URL('../force-app/main/default/lwc/dtoConnectionPanel/dtoConnectionPanel.js',import.meta.url);
const source=fs.readFileSync(path,'utf8')
  .replace(/^import .*;$/gm,'')
  .replace('export default class','class')
  .replace('@api get recordId()','get recordId()')+
  '\nthis.Component = DtoConnectionPanel;';
const calls={abort:[],recover:[],live:[]};
let remote={available:true,remoteState:'Completed',enqueued:3258,completed:3216,failed:0,remoteDurationMs:971000};
const context=vm.createContext({
  LightningElement:class{},NavigationMixin:b=>b,hasDto:true,userId:'actor',
  branchLiveProgress:async args=>{calls.live.push(args);return remote;},
  recoverExecution:async args=>{calls.recover.push(args);return true;},
  requestAbort:async args=>{calls.abort.push(args);},
  setTimeout,clearTimeout,console
});
vm.runInContext(source,context);
const panel=new context.Component();
panel.authorized=true;panel._recordId='branch';
panel.run={id:'run',state:'Running',canAbort:true,enqueued:3258,completed:3216,failed:0,methodState:'NotArchived'};
panel.refreshState=async()=>{};
assert.equal(panel.canAbort,true);
panel.openAbort();
assert.equal(panel.showAbortConfirm,true);
panel.cancelAbort();
assert.equal(calls.abort.length,0);
panel.openAbort();
await panel.confirmAbort();
assert.equal(calls.abort.length,1);
assert.equal(calls.abort[0].confirmed,true);
assert.equal(panel.abortPending,true);
assert.equal(panel.canAbort,false);
await panel.refreshLive(0,0);
assert.equal(panel.stateLabel,'Finalizando');
assert.equal(panel.progressPercent,98);
remote={...remote,completed:3258};
panel.lastTerminalRead=Date.now()-16000;
await panel.refreshLive(0,0);
assert.equal(panel.progressPercent,98);
assert.equal(calls.live.length,1);
assert.equal(panel.timelineSteps[2].state,"done");
panel.run={...panel.run,state:'CompletedUnverified',completed:3216,methodState:'Incomplete'};
assert.ok(panel.diagnosticText.includes('42 métodos'));
assert.equal(panel.progressPercent,98);
assert.equal(panel.canAbort,false);
panel.run={...panel.run,state:'Running',monitorStalled:true};
await panel.recoverIfStalled(0);
await panel.recoverIfStalled(0);
assert.equal(calls.recover.length,1);
assert.equal(calls.recover[0].manual,false);
console.log('PASS: Abort consent, sticky terminal status, 42 missing methods, recovery throttle.');
panel.run={...panel.run,state:'CompletedUnverified',methodState:'Collecting',archiveRecoverable:true,archiveMessage:'Reconciliando métodos: 6000 registros.',enqueued:6000,completed:5900};
assert.equal(panel.stateLabel,'Reconciliando');
assert.ok(panel.diagnosticText.includes('6000'));
panel.lastRecoveryId=undefined;
await panel.recoverIfStalled(0);await panel.recoverIfStalled(0);
assert.equal(calls.recover.length,2);
panel.run={...panel.run,state:'Passed',methodState:'Complete',completed:6000,archiveRecoverable:false};
assert.equal(panel.progressPercent,100);
assert.equal(panel.stateLabel,'Passed');
console.log('PASS: 6000-method reconciliation status and foreground retry throttle.');

panel.live=undefined;
panel.liveUnavailable=false;
for(const [total,done,ms] of [[6000,0,20000],[6000,4200,20000],[6000,4800,10000],[6000,5500,5000],[6000,5950,3000],[6000,5995,1000],[10000,9996,1000],[32,10,5000]]){
    panel.run={state:'Running',enqueued:total,completed:done};
    assert.equal(panel.pollInterval,ms);
}
panel.run={state:'CompletedUnverified',methodState:'Collecting',archivePhase:'archive',archiveCount:2450,archiveExpected:3466};
assert.equal(panel.timelineSteps[3].percent,70);
assert.equal(panel.timelineSteps[2].state,'done');
panel.run={state:'Running',enqueued:6000,completed:5995};
panel.liveUnavailable=true;assert.equal(panel.pollInterval,15000);
console.log('PASS: adaptive polling including 1s, outage backoff, and archive progress.');
