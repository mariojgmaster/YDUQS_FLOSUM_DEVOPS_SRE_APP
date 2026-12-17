import {offsetPages,historyPages,methodDiff,coverageDiff,archiveCsv,historyCsv,indicators} from 'c/dtoAnalysisData';
const m=(name,outcome)=>({className:'Test',methodName:name,namespaceName:'ns',outcome});
const cov=(id,c,u)=>({id:'r'+id,componentId:id,name:id,kind:'Apex Class',covered:c,uncovered:u,total:c+u});
it('classifies all method categories using nominal identity and preserves Skip/CompileFail',()=>{
 const a=[m('a','Pass'),m('b','Fail'),m('c','CompileFail'),m('d','Pass'),m('e','Skip'),m('f','Pass')];
 const b=[m('a','Fail'),m('b','Pass'),m('c','Fail'),m('g','Pass'),m('e','Pass'),m('f','Pass')];
 expect(methodDiff(a,b).counts).toEqual({regression:1,fixed:1,persistent:1,added:1,missing:1,changed:1,unchanged:1});
 expect(()=>methodDiff([m('a','Pass'),m('A','Skip')],[])).toThrow('duplicado');
});
it('compares coverage without treating absent or zero denominator as zero percent',()=>{
 const r=coverageDiff([cov('same',8,2),cov('rise',1,9),cov('drop',8,2),cov('zero',0,0),cov('missing',0,10)],[cov('same',8,2),cov('rise',2,8),cov('drop',2,8),cov('zero',0,0),cov('new',0,10)]);
 expect(r.counts).toEqual({improved:1,reduced:1,added:1,missing:1,unknown:1,same:1});
 expect(r.rows.find(x=>x.key==='new').preLabel).toBe('N/A');expect(r.rows.find(x=>x.key==='zero').deltaPp).toBeNull();
});
it('collects 3400 items in 17 bounded batches before comparison',async()=>{
 const read=jest.fn(({offset})=>Promise.resolve({items:Array.from({length:200},(_,j)=>m('m'+(offset*50+j),'Pass')),expected:3400,totalPages:68,nextOffset:offset+4<68?offset+4:null}));
 const rows=await offsetPages(read,{},3400,()=>true);expect(rows).toHaveLength(3400);expect(read).toHaveBeenCalledTimes(17);expect(methodDiff(rows,rows).counts.unchanged).toBe(3400);
});
it('rejects inconsistent indexes and duplicate history cursors',async()=>{
 await expect(offsetPages(jest.fn().mockResolvedValue({items:[m('x','Pass')],expected:2,totalPages:1,nextOffset:null}),{},2)).rejects.toThrow();
 const p={items:[{id:'a',branchId:'b'}],asOf:'2026-01-01',fromTime:'2025-12-01',scanned:1,nextCursor:'A'};
 await expect(historyPages(jest.fn().mockResolvedValue(p),30)).rejects.toThrow();
});
it('exports complete archived methods with CSV BOM and formula neutralization; aborts remote fallback',async()=>{
 const page={source:'Archive',items:[{id:'a',...m('foo','Fail'),message:'=SUM(1)',stackTrace:'line;1'}],nextCursor:null};
 const out=await archiveCsv(jest.fn().mockResolvedValue(page),{},1,'DTO-1',false);expect(out.charCodeAt(0)).toBe(0xfeff);expect(out).toContain("'=SUM(1)");expect(out).toContain('"line;1"');
 await expect(archiveCsv(jest.fn().mockResolvedValue({...page,source:'Remote'}),{},1,'DTO-1',false)).rejects.toThrow();
 await expect(archiveCsv(jest.fn().mockResolvedValue(page),{},2,'DTO-1',false)).rejects.toThrow();
});
it('reports only real filtered indicators and explicit nulls',()=>{
 const data={rows:[{id:'i',branchId:'b',targetId:'t',name:'DTO-1',state:'Passed',confirmed:true,methods:2,failed:0}],fromTime:'2026-01-01',asOf:'2026-02-01'};
 expect(indicators(data,{branch:'other'}).metrics.successRate).toBeNull();expect(historyCsv(data.rows,data.asOf)).toContain('DTO-1');
});
