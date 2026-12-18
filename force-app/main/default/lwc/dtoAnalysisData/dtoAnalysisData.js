import {csv,dashboardMetrics,dailyTrend} from 'c/dtoReportUtils';
export const MAX_ROWS=10000,MAX_CHARS=15000000;
const count=n=>n!==null&&n!==undefined&&n!==''&&Number.isSafeInteger(Number(n))&&Number(n)>=0;
const invalid=()=>new Error('Contagem, integridade ou paginação inconsistente. Nenhum resultado parcial será publicado.');
const ensure=alive=>{if(alive&&!alive())throw new Error('Consulta substituída.');};
export async function historyPages(endpoint,days,alive,progress){
    const rows=[],ids=new Set(),cursors=new Set();let afterId=null,asOf=null,fromTime=null,scanned=0,steps=0;
    do{ensure(alive);const page=await endpoint({days:Number(days),afterId,asOf});ensure(alive);
        if(++steps>100||!Array.isArray(page?.items)||!page.asOf||!page.fromTime||!Number.isInteger(page.scanned)||page.scanned<page.items.length||page.scanned>50||(asOf&&page.asOf!==asOf)||(fromTime&&page.fromTime!==fromTime))throw invalid();
        asOf=page.asOf;fromTime=page.fromTime;scanned+=page.scanned;
        for(const r of page.items){if(!r.id||!r.branchId||ids.has(r.id))throw invalid();ids.add(r.id);rows.push(r);}
        const next=page.nextCursor;if(next&&(cursors.has(next)||scanned>=5000||page.scanned===0))throw new Error('Histórico excede o limite seguro ou tem cursor repetido. Reduza o período.');
        if(next)cursors.add(next);afterId=next;if(progress)progress(scanned);
    }while(afterId);
    rows.sort((a,b)=>String(b.createdAt).localeCompare(String(a.createdAt))||String(b.id).localeCompare(String(a.id)));
    return {rows,asOf,fromTime,scanned};
}
export async function offsetPages(endpoint,args,expectedValue,alive,progress){
    let offset=0,steps=0,totalPages=null,expected=expectedValue==null?null:Number(expectedValue);const rows=[];
    if(expected!==null&&(!count(expected)||expected>MAX_ROWS))throw invalid();
    do{ensure(alive);if(++steps>200)throw invalid();const page=await endpoint({...args,offset});ensure(alive);
        if(!Array.isArray(page?.items)||page.items.length>200||!count(page.expected)||Number(page.expected)>MAX_ROWS||
            !Number.isInteger(page.totalPages)||page.totalPages<1||page.totalPages>200||(totalPages!==null&&page.totalPages!==totalPages)||(expected!==null&&Number(page.expected)!==expected))throw invalid();
        totalPages=page.totalPages;expected=Number(page.expected);rows.push(...page.items);if(rows.length>expected)throw invalid();
        const next=page.nextOffset;
        if(next!=null&&(!Number.isInteger(next)||next<=offset||next>=totalPages||next-offset>4))throw invalid();
        if(next==null&&totalPages-offset>4)throw invalid();
        offset=next;if(progress)progress(rows.length);
    }while(offset!=null);
    if(rows.length!==expected)throw invalid();return rows;
}
export function coverageRow(r){
    if(typeof r?.componentId!=='string'||!r.componentId||!count(r.covered)||!count(r.uncovered))throw invalid();
    const covered=Number(r.covered),uncovered=Number(r.uncovered),total=covered+uncovered;
    if(!Number.isSafeInteger(total)||(r.total!=null&&(!count(r.total)||Number(r.total)!==total)))throw invalid();
    const percent=total?100*covered/total:null;return {key:r.componentId,id:r.id,componentId:r.componentId,name:r.name||r.componentId,kind:r.kind||'Apex',covered,uncovered,total,percent,percentLabel:percent===null?'N/A':percent.toFixed(2)+'%',barStyle:'width:'+(percent??0)+'%',barClass:'bar '+(percent!==null&&percent<75?'low':'high')};
}
export function coverageRows(raw){
    const ids=new Set(),components=new Set();return raw.map(r=>{if(!r.id||ids.has(r.id)||components.has(r.componentId))throw invalid();ids.add(r.id);components.add(r.componentId);return coverageRow(r);});
}
export function methodIndex(raw){
    const index=new Map();for(const row of raw){
        if(typeof row.className!=='string'||!row.className.trim()||typeof row.methodName!=='string'||!row.methodName.trim()||typeof row.outcome!=='string'||!row.outcome.trim())throw invalid();
        const key=JSON.stringify([row.namespaceName||'',row.className,row.methodName].map(v=>String(v).toLowerCase()));
        if(index.has(key))throw new Error('Método duplicado no snapshot; comparação bloqueada.');
        index.set(key,{name:[row.namespaceName,row.className,row.methodName].filter(Boolean).join('.'),outcome:row.outcome});
    }return index;
}
export const METHOD_LABELS={regression:'Nova falha',fixed:'Corrigido',persistent:'Falha persistente',added:'Adicionado',missing:'Ausente no Post',changed:'Outra mudança',unchanged:'Sem alteração'};
export const COVERAGE_LABELS={improved:'Melhorou',reduced:'Reduziu',added:'Adicionado',missing:'Ausente no Post',unknown:'Não comparável',same:'Sem alteração'};
const makeCounts=labels=>Object.fromEntries(Object.keys(labels).map(k=>[k,0]));
const sortNames=(a,b)=>a.name.localeCompare(b.name)||a.key.localeCompare(b.key);
export function methodDiff(before,after){
    const pre=methodIndex(before),post=methodIndex(after),counts=makeCounts(METHOD_LABELS),rows=[],fail=v=>v==='Fail'||v==='CompileFail';
    for(const key of new Set([...pre.keys(),...post.keys()])){
        const x=pre.get(key),y=post.get(key),a=x?.outcome,b=y?.outcome;
        const category=!x?'added':!y?'missing':fail(a)&&fail(b)?'persistent':(a==='Pass'||a==='Skip')&&fail(b)?'regression':fail(a)&&b==='Pass'?'fixed':a===b?'unchanged':'changed';
        counts[category]++;rows.push({key,name:y?.name||x.name,pre:a??null,post:b??null,preLabel:a??'—',postLabel:b??'—',category,label:METHOD_LABELS[category]});
    }return {counts,rows:rows.sort(sortNames)};
}
export function coverageDiff(before,after){
    const make=raw=>new Map(coverageRows(raw).map(r=>[r.componentId,r]));const pre=make(before),post=make(after),counts=makeCounts(COVERAGE_LABELS),rows=[];
    for(const key of new Set([...pre.keys(),...post.keys()])){
        const x=pre.get(key),y=post.get(key);const delta=x?.percent!=null&&y?.percent!=null?Math.round((y.percent-x.percent)*100)/100:null;
        const category=!x?'added':!y?'missing':delta==null?'unknown':delta>0?'improved':delta<0?'reduced':'same';
        counts[category]++;rows.push({key,name:y?.name||x.name,kind:y?.kind||x.kind,pre:x?.percent??null,post:y?.percent??null,preLabel:x?.percentLabel??'N/A',postLabel:y?.percentLabel??'N/A',preLines:x?x.covered+' / '+x.total:'—',postLines:y?y.covered+' / '+y.total:'—',deltaPp:delta,delta:delta==null?'N/A':(delta>0?'+':'')+delta.toFixed(2)+' pp',category,label:COVERAGE_LABELS[category]});
    }return {counts,rows:rows.sort(sortNames)};
}
export function comparisonRows(summary){
    const {pre,post,methodsDelta,failuresDelta}=summary;const dur=r=>{const a=Date.parse(r.remoteStart),b=Date.parse(r.remoteEnd);return Number.isFinite(a)&&Number.isFinite(b)&&b>=a?Math.round((b-a)/1000):null;};
    const row=(key,label,a,b,delta)=>({key,label,pre:a??null,post:b??null,delta:delta??null,preLabel:a??'—',postLabel:b??'—',deltaLabel:delta==null?'—':delta>0?'+'+delta:String(delta)});
    const a=dur(pre),b=dur(post);
    return [row('state','Resultado',pre.state,post.state,null),row('methods','Métodos concluídos',pre.completed,post.completed,methodsDelta),row('failures','Métodos com falha',pre.failed,post.failed,failuresDelta),row('duration','Tempo remoto (s)',a,b,a==null||b==null?null:b-a),row('classes','Classes concluídas',pre.classesCompleted,post.classesCompleted,pre.classesCompleted==null||post.classesCompleted==null?null:Number(post.classesCompleted)-Number(pre.classesCompleted))];
}
export function filterHistory(rows,filters){return rows.filter(r=>(!filters.branch||filters.branch==='all'||r.branchId===filters.branch)&&(!filters.target||filters.target==='all'||r.targetId===filters.target)&&(!filters.state||filters.state==='all'||r.state===filters.state)&&(!filters.phase||filters.phase==='all'||r.phase===filters.phase));}
export function checkedCsv(headers,rows){const result=csv(headers,rows);if(result.length>MAX_CHARS)throw new Error('Arquivo excede o limite seguro de 15 milhões de caracteres.');return result;}
export function checkedJson(data){const result=JSON.stringify(data,null,2);if(result.length>MAX_CHARS)throw new Error('Arquivo excede o limite seguro de 15 milhões de caracteres.');return result;}
export function historyCsv(rows,asOf){return checkedCsv(['Execução','Branch','Solicitante','Target','Fase','Escopo','Classe','Estado','Confirmada','Métodos','Falhas','Solicitado UTC','Concluído UTC','Tempo orquestração (s)','Coleta solicitada','Metadata Log ID','Consulta UTC'],rows.map(r=>[r.name,r.branchName,r.requesterName,r.targetName,r.phase,r.scope,r.className,r.state,r.confirmed,r.methods,r.failed,r.createdAt,r.completedAt,r.elapsedSeconds,r.coverageRequested,r.deploymentId,asOf]));}
export function indicators(history,filters){
    const rows=filterHistory(history.rows,filters),groups=new Map();
    for(const r of rows){const key=r.targetId||'unknown';if(!groups.has(key))groups.set(key,{targetId:r.targetId??null,name:r.targetName||'Não informado',rows:[]});groups.get(key).rows.push(r);}
    return {schema:1,source:'DTO',scope:'authorized-branch-history',fromTime:history.fromTime,asOf:history.asOf,filters,metrics:dashboardMetrics(rows),targets:[...groups.values()].map(g=>({targetId:g.targetId,name:g.name,...dashboardMetrics(g.rows)})),trend:dailyTrend(rows),notes:'Tempo de orquestração local. Métodos e sucesso somente confirmados. Cobertura solicitada não significa capturada.'};
}
export function methodDiffCsv(summary,diff){return checkedCsv(['Pre execução','Post execução','Método','Pre','Post','Classificação'],diff.rows.map(r=>[summary.pre.name,summary.post.name,r.name,r.pre,r.post,r.label]));}
export function coverageDiffCsv(summary,diff){const a=summary.pre.coverage,b=summary.post.coverage;return checkedCsv(['Pre execução','Post execução','Componente','Tipo','Pre cobertura','Post cobertura','Pre linhas cobertas/total','Post linhas cobertas/total','Delta pp','Classificação','Pre captura início UTC','Pre captura fim UTC','Post captura início UTC','Post captura fim UTC','Aviso temporal'],diff.rows.map(r=>[summary.pre.name,summary.post.name,r.name,r.kind,r.preLabel,r.postLabel,r.preLines,r.postLines,r.deltaPp,r.label,a.firstCapturedAt,a.lastCapturedAt,b.firstCapturedAt,b.lastCapturedAt,'Cobertura agregada, captura não atômica; ausência não significa zero.']));}
export async function archiveCsv(endpoint,args,expectedValue,name,coverage,alive,progress){
    const expected=Number(expectedValue);if(!count(expectedValue)||expected>MAX_ROWS)throw invalid();let cursor=null,steps=0,chars=0;const ids=new Set(),components=new Set(),cursors=new Set(),rows=[];
    do{ensure(alive);if(++steps>200)throw invalid();const page=await endpoint({...args,afterId:cursor});ensure(alive);
        if(page?.source!==(coverage?'CoverageArchive':'Archive')||!Array.isArray(page.items)||page.items.length>50)throw invalid();
        for(const item of page.items){if(!item.id||ids.has(item.id))throw invalid();ids.add(item.id);let row;
            if(coverage){if(components.has(item.componentId))throw invalid();components.add(item.componentId);const r=coverageRow(item);row=[name,r.name,r.kind,r.componentId,r.covered,r.uncovered,r.total,r.percentLabel,page.capturedAt];}
            else{if(!item.className||!item.methodName||!item.outcome)throw invalid();row=[name,item.namespaceName,item.className,item.methodName,item.outcome,item.message,item.stackTrace,page.startTime,page.endTime];}
            chars+=row.reduce((n,v)=>n+String(v??'').length,0);if(chars>MAX_CHARS)throw invalid();rows.push(row);
        }
        if(rows.length>expected||(page.nextCursor&&(cursors.has(page.nextCursor)||!page.items.length)))throw invalid();cursor=page.nextCursor;if(cursor)cursors.add(cursor);if(progress)progress(rows.length);
    }while(cursor);
    if(rows.length!==expected)throw invalid();
    return checkedCsv(coverage?['Execução','Componente','Tipo','ID Apex','Linhas cobertas','Linhas não cobertas','Total','Cobertura %','Captura UTC']:['Execução','Namespace','Classe','Método','Resultado','Mensagem','Stack Trace','Início remoto UTC','Fim remoto UTC'],rows);
}

export async function currentCoveragePages(endpoint,targetId,alive,progress){
    const raw=[],ids=new Set(),cursors=new Set();let cursor=null,first=null,last=null,steps=0;
    do{ensure(alive);if(++steps>50)throw invalid();const page=await endpoint({targetId,afterId:cursor});ensure(alive);
        if(page?.source!=='ApexCodeCoverageAggregate'||!Array.isArray(page.items)||page.items.length>200||!page.capturedAt)throw invalid();
        if(!first)first=page.capturedAt;last=page.capturedAt;
        for(const r of page.items){if(!r.id||ids.has(r.id))throw invalid();ids.add(r.id);raw.push(r);}
        if(raw.length>MAX_ROWS||(page.nextCursor&&(cursors.has(page.nextCursor)||!page.items.length||raw.length>=MAX_ROWS)))throw invalid();
        cursor=page.nextCursor;if(cursor)cursors.add(cursor);if(progress)progress(raw.length);
    }while(cursor);return {rows:coverageRows(raw),first,last};
}
