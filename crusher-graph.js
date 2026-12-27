/* Compact labels for the campaign curve; calculations stay in the model. */
(function(root){'use strict';const M=root.ACRCrusherModel,E=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function render(c,m,{primary=false,readings=[],report=false}={}){
 const rows=new Map();for(const r of readings)if(M.within(r,c)&&(r.value!=null||r.setting!=null))rows.set(r.at,{...r});for(const r of m.rows||[])rows.set(r.at,{...rows.get(r.at),...r});
 const points=[{at:c.start,value:Number(c.initial),entry:true},...[...rows.values()].sort((a,b)=>a.at.localeCompare(b.at))].filter(p=>p.entry||M.within(p,c));
 const values=points.filter(p=>p.value!=null).map(p=>Number(p.value)).filter(Number.isFinite),lo=Math.min(...values,primary?c.initial:c.initial-c.limit),hi=Math.max(...values,primary?c.limit:c.initial),chunks=[];
 for(let i=0;i<points.length;i+=7){chunks.push(points.slice(i,i+8));if(i+8>=points.length)break;}
 const unit=primary?'%':' mm';return chunks.map((group,section)=>{
  const start=+new Date(group[0].at),end=+new Date(group.at(-1).at),xy=p=>({x:45+650*(+new Date(p.at)-start)/Math.max(1,end-start),y:p.value==null?88:78-60*(Number(p.value)-lo)/Math.max(1,hi-lo)}),curve=group.filter(p=>p.value!=null).map(p=>{const a=xy(p);return a.x+','+a.y;}).join(' ');
  return `<svg class="cw-graph" viewBox="0 0 750 140" style="width:100%;height:${report?130:160}px;background:#173748" role="img" aria-label="Histórico de mediciones con valores y fechas · Tramo ${section+1} de ${chunks.length}"><title>Valores registrados y fechas. Op. = setting operacional en milímetros. Las lecturas solo de apertura se muestran fuera de la curva de altura.</title><path d="M45 15V82H715" fill="none" stroke="#4b687a"/><text x="4" y="23" fill="#9fb9c9" font-size="10">${M.fmt(hi)}</text><text x="4" y="82" fill="#9fb9c9" font-size="10">${M.fmt(lo)}</text><polyline points="${curve}" fill="none" stroke="#e8c776" stroke-width="2"/>${group.map((p,i)=>{
   const a=xy(p),labelX=25+(i+.5)*700/group.length,date=M.local(p.at),value=p.value==null?'Op. '+M.fmt(p.setting)+' mm':M.fmt(Number(p.value))+unit;
   return `<line data-point-leader x1="${a.x}" y1="${a.y+3}" x2="${labelX}" y2="94" stroke="#6c8fa2" stroke-width=".6"/><circle data-measurement-point cx="${a.x}" cy="${a.y}" r="2.5" fill="${p.value==null?'#82b7dc':'#e8c776'}"><title>${E((p.entry?'Entrada · ':'')+M.date(p.at)+' · '+value+(p.value!=null&&p.setting!=null?' · Op. '+M.fmt(p.setting)+' mm':''))}</title></circle><text data-point-value x="${labelX}" y="105" text-anchor="middle" fill="#f3d88e" font-size="10" font-weight="bold">${E(value)}</text>${p.value!=null&&p.setting!=null?`<text data-point-setting x="${labelX}" y="119" text-anchor="middle" fill="#b6dbef" font-size="8">Op. ${E(M.fmt(p.setting))} mm</text>`:p.value==null?`<text x="${labelX}" y="119" text-anchor="middle" fill="#b6dbef" font-size="8">Sin dato de altura</text>`:''}<text data-point-date x="${labelX}" y="134" text-anchor="middle" fill="#c0d1dc" font-size="9">${E(date.slice(8,10)+'/'+date.slice(5,7)+'/'+date.slice(2,4))}</text>`;
  }).join('')}</svg>`;
 }).join('');
}
root.ACRCrusherGraph={render};if(typeof module!=='undefined')module.exports=root.ACRCrusherGraph;
})(typeof window==='undefined'?globalThis:window);
