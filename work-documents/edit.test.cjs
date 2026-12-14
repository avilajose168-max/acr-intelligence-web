const {JSDOM}=require('jsdom'),{webcrypto,randomUUID,createHash}=require('node:crypto'),fs=require('fs'),assert=require('node:assert/strict');
const dom=new JSDOM('<div id="mainApp"><nav class="nav"><div class="workspace-step-label"></div></nav></div>',{url:'https://acrintegrity.cl',runScripts:'outside-only'}),w=dom.window;
Object.defineProperty(w,'crypto',{value:webcrypto});w.Blob=Blob;w.File=File;let urls=0,revoked=[];w.URL.createObjectURL=()=> 'blob:qa-'+(++urls);w.URL.revokeObjectURL=u=>revoked.push(u);w.confirm=()=>true;w.HTMLDialogElement.prototype.showModal=function(){this.open=true};w.HTMLDialogElement.prototype.close=function(){this.open=false};w.eval(fs.readFileSync('work-documents.js','utf8'));
const api=w.ACRWorkDocuments,root=w.document.querySelector('#documentos'),q=s=>root.querySelector(s),form=q('form'),tick=()=>new Promise(r=>setTimeout(r,10));let rows=[],files=new Map(),jobs=new Map(),corrupt=false,failUpload=false,published=0,connected=true,consumed=0,autoVerify=true;
async function until(predicate){const end=Date.now()+2500;while(!predicate()){if(Date.now()>end)throw Error('Timed out: '+q('[data-message]').textContent);await tick();}}
const assets=[{area:'Área Seca',sector:'Chancado',name:'CHANCADOR PRIMARIO',sap:'10027327'},{area:'Área Húmeda',sector:'AGUAS CALAMA',name:'BBA AGUA CALAMA #1',sap:'51 PMP001'}];
let options;
async function request(path,method,body){
 if(path.startsWith('/rest/v1/acr_work_documents?')){const u=new URL('https://test'+path);return rows.filter(r=>r.organization_id===u.searchParams.get('organization_id').slice(3)&&r.category===u.searchParams.get('category').slice(3)&&(options.platform||r.status==='published'));}
 if(path.endsWith('acr_work_document_transfer')){
  const r=rows.find(r=>r.id===body.p_id),job=jobs.get(body.p_job);
  switch(body.p_op){
   case 'status':return {connected,configured:true};
   case 'begin_upload':if(failUpload)throw Error('Carga interrumpida');files.set(r.id,[]);return {ready:true};
   case 'append_upload':files.get(r.id).push(Buffer.from(body.p_data,'base64'));return {};
   case 'queue_upload':files.set(r.id,new Blob(files.get(r.id),{type:r.mime_type}));if(autoVerify)verify(r);return {state:'queued'};
   case 'retrieve':{const id=randomUUID();jobs.set(id,{id,r});return {id,state:connected?'verified':'queued',connected};}
   case 'read_chunk':{const raw=Buffer.from(await files.get(job.r.id).arrayBuffer()).subarray(body.p_offset,body.p_offset+262144);return {data:corrupt?Buffer.from('changed').toString('base64'):raw.toString('base64'),size:job.r.byte_size,checksum:job.r.sha256};}
   case 'consume':jobs.delete(body.p_job);consumed++;return {cleared:true};
   default:throw Error(body.p_op);
  }
 }
 assert.equal(path,'/rest/v1/rpc/acr_manage_work_document');if(body.p_op==='reserve'){const p=body.p_data,r={...p,id:randomUUID(),organization_id:body.p_organization,status:'draft',storage_backend:'local',created_at:new Date().toISOString(),mime_type:'application/pdf',storage_path:'companyA/'+randomUUID()+'/documento.pdf'};rows.push(r);return {...r};}
 const r=rows.find(r=>r.id===body.p_id);if(body.p_op==='withdraw'){r.status='withdrawn';return {...r};}throw Error(body.p_op);
}
async function fileRequest(){throw Error('Local documents must never use cloud Storage');}
function verify(r){for(const old of rows)if(old.id!==r.id&&old.organization_id===r.organization_id&&old.category===r.category&&old.code===r.code&&old.status==='published')old.status='withdrawn';r.status='published';r.local_saved_at='2026-12-14';published++;}
function configure(platform=true,uid='general',orgId='companyA'){options={userId:uid,platform,orgId,organizations:[{id:'companyA',name:'Compañía A'},{id:'companyB',name:'Compañía B'}],catalog:()=>assets,request,fileRequest,navigate:name=>api.open(name==='protocolos'?'protocolo':'procedimiento')};api.configure(options);}
function setFile(file){Object.defineProperty(form.elements.file,'files',{configurable:true,value:[file]});}
function prepare(code='PR-001'){form.elements.code.value=code;form.elements.title.value='Protocolo de cambio de revestimientos';form.elements.area.value='Área Seca';form.elements.area.dispatchEvent(new w.Event('change'));form.elements.sector.value='Chancado';form.elements.sector.dispatchEvent(new w.Event('change'));form.elements.equipment.value='CHANCADOR PRIMARIO · 10027327';form.elements.equipment.dispatchEvent(new w.Event('change'));const file=new Blob(['%PDF-1.4\nDocument QA\n%%EOF'],{type:'application/pdf'});file.name='protocolo.pdf';setFile(file);}

(async()=>{
 configure();api.open('protocolo');await until(()=>q('[data-message]').textContent==='');
 prepare();form.elements.description.value='Descripción original';form.elements.plant.value='Lomas I';form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>published===1&&!form.querySelector('button').disabled);
 const first=rows[0],original=Buffer.from(await files.get(first.id).arrayBuffer());
 q('[data-edit-document]').click();setFile(undefined);
 assert.equal(form.elements.title.value,first.title);assert.equal(form.elements.description.value,'Descripción original');assert.equal(form.elements.plant.value,'Lomas I');assert.equal(form.elements.sector.value,'Chancado');assert.equal(form.elements.sap.value,'10027327');assert.equal(form.elements.equipment.value,'CHANCADOR PRIMARIO · 10027327');assert.equal(form.elements.revision.value,'1.1');assert(!form.elements.file.required);assert(form.elements.code.readOnly);assert(form.elements.category.disabled);
 // No replacement: verified retrieval of the original, new metadata and unchanged bytes.
 form.elements.description.value='Descripción actualizada';autoVerify=false;form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>rows.length===2&&!form.querySelector('button').disabled);
 const second=rows[1];assert.equal(second.status,'draft');assert.equal(first.status,'published');assert.equal(second.description,'Descripción actualizada');assert.equal(second.sha256,first.sha256);assert.deepEqual(Buffer.from(await files.get(second.id).arrayBuffer()),original);assert.equal(consumed,1);
 verify(second);q('[data-refresh]').click();await until(()=>q('[data-message]').textContent==='');assert.equal(first.status,'withdrawn');assert.equal(q('.wd-list').querySelectorAll('article').length,1);
 q('[data-edit-document]').click();setFile(undefined);form.elements.revision.value='1.0';form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>q('[data-upload-message]').textContent.includes('versión nueva'));assert.equal(rows.length,2);assert.equal(second.status,'published');
 // Cancellation clears edit state and does not change stored documents.
 q('[data-cancel-edit]').click();assert(form.elements.file.required);assert(!form.elements.code.readOnly);assert(!form.elements.category.disabled);assert.equal(form.elements.title.value,'');assert.equal(rows.length,2);
 // Replacement file keeps the code/classification and preserves old disk bytes.
 q('[data-edit-document]').click();const replacement=new File(['%PDF-1.4\nUpdated protocol\n%%EOF'],'actualizado.pdf',{type:'application/pdf'});setFile(replacement);autoVerify=true;form.elements.title.value='Protocolo actualizado';form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>rows.length===3&&!form.querySelector('button').disabled);
 const third=rows[2];assert.equal(third.revision,'1.2');assert.equal(third.code,first.code);assert.notEqual(third.sha256,second.sha256);assert.equal(third.original_name,'actualizado.pdf');assert.equal(second.status,'withdrawn');assert.equal(third.status,'published');assert.deepEqual(Buffer.from(await files.get(first.id).arrayBuffer()),original);
 // Failed read cannot create a draft or retire the current version.
 q('[data-edit-document]').click();setFile(undefined);corrupt=true;form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>q('[data-upload-message]').textContent.includes('incompleta'));assert.equal(rows.length,3);assert.equal(third.status,'published');corrupt=false;
 connected=false;form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>q('[data-upload-message]').textContent.includes('desconectado'));assert.equal(rows.length,3);connected=true;
 // Moving to a different company discards edit identity and unlocks inputs.
 q('[data-company]').value='companyB';q('[data-company]').dispatchEvent(new w.Event('change'));await until(()=>q('[data-message]').textContent==='');assert(q('[data-cancel-edit]').hidden);assert.equal(form.elements.title.value,'');assert(form.elements.file.required);assert(!form.elements.title.disabled);
 // Both document categories share the editor; non-admin has no Edit action.
 api.open('procedimiento');await until(()=>q('[data-message]').textContent==='');prepare('PT-001');setFile(replacement);form.elements.category.value='procedimiento';form.dispatchEvent(new w.Event('submit',{cancelable:true}));await until(()=>rows.length===4&&!form.querySelector('button').disabled);q('[data-edit-document]').click();assert.equal(q('[data-form-heading]').textContent,'Editar procedimiento');assert.equal(form.elements.category.value,'procedimiento');assert.equal(form.elements.code.value,'PT-001');
 configure(false,'supervisor','companyB');api.open('procedimiento');await until(()=>q('[data-message]').textContent==='');assert(!q('[data-edit-document]'));assert(q('[data-admin]').hidden);assert.equal(rows.length,4);
 api.reset();assert(q('[data-cancel-edit]').hidden);assert.equal(form.elements.title.value,'');w.close();console.log('PASS editing: prefilled metadata/SAP, verified original reuse, replacement, duplicate revisions, deferred publication, immutable history, cancellation, corrupt/offline source, company change, procedures and supervisor permissions');
})().catch(e=>{w.close();console.error(e);process.exitCode=1});
