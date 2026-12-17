
import {csv,download,dashboardMetrics,dailyTrend} from 'c/dtoReportUtils';
it('creates a permitted Blob and revokes its URL',()=>{
 const oldCreate=URL.createObjectURL,oldRevoke=URL.revokeObjectURL;
 URL.createObjectURL=jest.fn(()=> 'blob:local-fixture');URL.revokeObjectURL=jest.fn();
 jest.useFakeTimers();
 try{
  const anchor=document.createElement('a');const click=jest.spyOn(anchor,'click').mockImplementation(()=>{});
  download(anchor,'DTO report.csv',csv(['name'],[['value']]));
  expect(URL.createObjectURL.mock.calls[0][0].type).toBe('application/octet-stream');
  expect(anchor.download).toBe('DTO_report.csv');expect(click).toHaveBeenCalledTimes(1);
  jest.advanceTimersByTime(30000);expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:local-fixture');
 }finally{jest.useRealTimers();URL.createObjectURL=oldCreate;URL.revokeObjectURL=oldRevoke;}
});
it('does not count partial runs or duplicate deployment links',()=>{
 const items=[{confirmed:true,state:'Passed',methods:10,failed:0,elapsedSeconds:12,deploymentId:'log'},
 {confirmed:true,state:'Failed',methods:10,failed:2,elapsedSeconds:18,deploymentId:'log'},
 {confirmed:false,state:'CompletedUnverified',methods:40,failed:9,elapsedSeconds:1}];
 const m=dashboardMetrics(items);expect(m.total).toBe(3);expect(m.confirmed).toBe(2);expect(m.other).toBe(1);expect(m.linked).toBe(1);
 expect(m.average).toBe(15);expect(m.median).toBe(15);expect(m.methods).toBe(20);
 expect(dailyTrend([])).toEqual([]);
});

it('maps explicit CSV MIME and parameters to LWS-safe binary but preserves JSON',()=>{
 const create=URL.createObjectURL,revoke=URL.revokeObjectURL;
 URL.createObjectURL=jest.fn(()=> 'blob:fixture');URL.revokeObjectURL=jest.fn();jest.useFakeTimers();
 try{
  const anchor=document.createElement('a');jest.spyOn(anchor,'click').mockImplementation(()=>{});
  const source=csv(['nome'],[['ação; teste']]);
  download(anchor,'test.csv',source,'text/csv;charset=utf-8');
  expect(URL.createObjectURL.mock.calls[0][0].type).toBe('application/octet-stream');
  expect(anchor.download).toBe('test.csv');
  download(anchor,'test.json','{"ok":true}','application/json');
  expect(URL.createObjectURL.mock.calls[1][0].type).toBe('application/json');
  expect(anchor.download).toBe('test.json');
 }finally{jest.runOnlyPendingTimers();jest.useRealTimers();URL.createObjectURL=create;URL.revokeObjectURL=revoke;}
});
