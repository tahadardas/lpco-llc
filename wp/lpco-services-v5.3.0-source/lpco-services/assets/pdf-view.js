(async()=>{
 const viewers=[...document.querySelectorAll('.lpco42-pdf')];if(!viewers.length)return;
 let lib;try{lib=await import('https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.min.mjs');lib.GlobalWorkerOptions.workerSrc='https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.worker.min.mjs';}catch(e){for(const el of viewers)el.querySelector('.lpco42-status').textContent='تعذر عرض المستند. يمكنك تحميل الملف الأصلي.';return;}
 for(const el of viewers){const host=el.querySelector('.lpco42-pages'),status=el.querySelector('.lpco42-status'),link=el.querySelector('.lpco42-download');try{
 const doc=await lib.getDocument({url:link.href,isEvalSupported:false}).promise;
 for(let i=1;i<=doc.numPages;i++){const page=await doc.getPage(i),base=page.getViewport({scale:1}),width=Math.max(1,host.clientWidth),scale=Math.min(width/base.width*2,Math.sqrt(6000000/(base.width*base.height))),viewport=page.getViewport({scale});const sheet=document.createElement('span');sheet.className='lpco42-sheet';const canvas=document.createElement('canvas');canvas.width=Math.ceil(viewport.width);canvas.height=Math.ceil(viewport.height);canvas.setAttribute('role','img');canvas.setAttribute('aria-label','صفحة '+i+' من '+doc.numPages);await page.render({canvasContext:canvas.getContext('2d'),viewport}).promise;sheet.append(canvas);host.append(sheet);}
 status.textContent='';
 }catch(e){status.textContent='تعذر عرض المستند بالكامل. يمكنك تحميل الملف الأصلي.';}}
})();
