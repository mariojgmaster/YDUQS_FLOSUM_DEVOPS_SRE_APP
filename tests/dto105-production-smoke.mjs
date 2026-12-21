import fs from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const source=fs.readFileSync(new URL('../force-app/main/default/lwc/dtoConnectionPanel/dtoConnectionPanel.js',import.meta.url),'utf8')
  .replace(/^import .*;$/gm,'').replace('export default class','class').replace('@api get recordId()','get recordId()')+'\nthis.Component = DtoConnectionPanel;';
let result={executable:true,production:true};
const ctx=vm.createContext({LightningElement:class{},NavigationMixin:x=>x,branchProbe:async()=>result,console});
vm.runInContext(source,ctx);
const p=new ctx.Component();p.authorized=true;p.fullOptions=true;p._recordId='branch';p.selected='prod';p.className='SampleTest';await p.probe();
assert.equal(p.probeReady,true);assert.equal(p.probeProduction,true);assert.equal(p.startDisabled,false);
p.mode='RunLocalTests';assert.equal(p.startDisabled,true);p.confirmed=true;assert.equal(p.startDisabled,false);
p.selected='sandbox';result={executable:true,production:false};await p.probe();assert.equal(p.probeProduction,false);assert.equal(p.probeReady,true);
p.selected='inactive';result={executable:false,production:true};await p.probe();assert.equal(p.probeReady,false);assert.equal(p.startDisabled,true);assert.equal(p.probeProduction,false);
console.log('PASS: production warning is nonblocking; local confirmation and unavailable target gate preserved.');
