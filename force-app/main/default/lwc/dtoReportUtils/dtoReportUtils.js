export function csvCell(value){
    if(value==null)return '""';
    let text=String(value);
    // Protect spreadsheet consumers against formula injection from text fields.
    if(typeof value!=='number'&&/^[\s\uFEFF]*[=+\-@]|^[\t\r\n]/.test(text))text="'"+text;
    return '"'+text.replace(/"/g,'""')+'"';
}
export function csv(headers,rows){
    return '\uFEFF'+[headers,...rows].map(row=>row.map(csvCell).join(';')).join('\r\n')+'\r\n';
}
export function download(anchor,name,content,mime='application/octet-stream'){
    if(!anchor)throw new Error('Download indisponível.');
    // LWS blocks text/csv and MIME parameters. Keep CSV bytes and extension intact.
    // Only the two DTO export formats are allowed; all CSV callers use binary.
    const type=/\.json$/i.test(name)&&mime==='application/json'?'application/json':'application/octet-stream';
    const url=URL.createObjectURL(new Blob([content],{type}));
    try{anchor.href=url;anchor.download=name.replace(/[^A-Za-z0-9_.-]/g,'_');anchor.click();}
    finally{setTimeout(()=>URL.revokeObjectURL(url),30000);}
}
export function dashboardMetrics(rows){
    const confirmed=rows.filter(r=>r.confirmed===true);
    const passed=confirmed.filter(r=>r.state==='Passed').length;
    const failed=confirmed.filter(r=>r.state==='Failed').length;
    const durations=confirmed.filter(r=>r.elapsedSeconds!=null&&Number.isFinite(Number(r.elapsedSeconds))&&Number(r.elapsedSeconds)>=0).map(r=>Number(r.elapsedSeconds)).sort((a,b)=>a-b);
    const average=durations.length?durations.reduce((a,b)=>a+b,0)/durations.length:null;
    const median=durations.length?(durations[Math.floor((durations.length-1)/2)]+durations[Math.floor(durations.length/2)])/2:null;
    const methods=confirmed.reduce((n,r)=>n+Number(r.methods||0),0);
    const failures=confirmed.reduce((n,r)=>n+Number(r.failed||0),0);
    const active=rows.filter(r=>['Requested','Queued','Running','MonitoringPaused'].includes(r.state)).length;
    const linked=new Set(rows.map(r=>r.deploymentId).filter(Boolean)).size;
    return {total:rows.length,passed,failed,confirmed:confirmed.length,active,other:rows.length-confirmed.length-active,
        successRate:confirmed.length?100*passed/confirmed.length:null,methods,failures,average,median,
        durationSample:durations.length,coverageRequested:rows.filter(r=>r.coverageRequested===true).length,linked};
}
export function dailyTrend(rows){
    const days=new Map();
    for(const r of rows){
        if(!r.createdAt)continue;
        const day=String(r.createdAt).slice(0,10);
        const t=days.get(day)||{day,total:0,passed:0,failed:0};
        t.total++;if(r.confirmed&&r.state==='Passed')t.passed++;if(r.confirmed&&r.state==='Failed')t.failed++;
        days.set(day,t);
    }
    const sorted=[...days.values()].sort((a,b)=>a.day.localeCompare(b.day));
    const max=Math.max(1,...sorted.map(d=>d.total));
    return sorted.map(d=>({...d,barStyle:'width:'+100*d.total/max+'%'}));
}
