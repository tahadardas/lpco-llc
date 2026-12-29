(async () => {
  const viewers = document.querySelectorAll('.lpco42-pdf');
  if (!viewers.length) return;
  const base = document.currentScript.src;
  const english = document.documentElement.lang.startsWith('en');
  const message = english ? 'Unable to open the document. Download the original PDF.' : 'تعذر فتح المستند. يمكنك تحميل الملف الأصلي.';
  const library = import(new URL('pdfjs/pdf.min.js', base));
  for (const viewer of viewers) {
    const host = viewer.querySelector('.lpco42-pages');
    const status = viewer.querySelector('.lpco42-status');
    const source = viewer.dataset.source;
    let zoom = 100;
    const change = step => {
      const previous = zoom;
      zoom = Math.max(50, Math.min(300, zoom + step * 25));
      const center = host.scrollTop + host.clientHeight / 2;
      host.style.setProperty('--lpco-zoom', zoom + '%');
      host.scrollTop = center * zoom / previous - host.clientHeight / 2;
      viewer.querySelector('output').textContent = zoom + '%';
      viewer.querySelector('[data-zoom="-1"]').disabled = zoom === 50;
      viewer.querySelector('[data-zoom="1"]').disabled = zoom === 300;
    };
    viewer.querySelectorAll('[data-zoom]').forEach(button => {
      button.onclick = () => change(Number(button.dataset.zoom));
    });
    host.addEventListener('wheel', event => {
      if (!event.ctrlKey && !event.metaKey) return;
      event.preventDefault();
      change(Math.sign(-event.deltaY));
    }, { passive: false });
    const print = viewer.querySelector('[data-print]');
    print.onclick = async () => {
      print.disabled = true;
      try {
        const response = await fetch(source, { cache: 'no-store', credentials: 'same-origin' });
        if (!response.ok) throw Error();
        const bytes = await response.arrayBuffer();
        if (new TextDecoder().decode(bytes.slice(0, 5)) !== '%PDF-') throw Error();
        const url = URL.createObjectURL(new Blob([bytes], {type:'application/pdf'}));
        const frame = document.createElement('iframe');
        frame.style.cssText = 'position:fixed;left:-10000px;width:1px;height:1px;border:0';
        frame.onload = () => {
          try { frame.contentWindow.print(); } catch { status.textContent = message; }
        };
        frame.src = url;
        document.body.append(frame);
        setTimeout(() => { frame.remove(); URL.revokeObjectURL(url); }, 120000);
      } catch { status.textContent = message; }
      finally { print.disabled = false; }
    };
    try {
      const lib = await library;
      lib.GlobalWorkerOptions.workerSrc = new URL('pdfjs/pdf.worker.min.js', base).href;
      const doc = await lib.getDocument({url:source, isEvalSupported:false}).promise;
      for (let i=1; i<=doc.numPages; i++) {
        const page = await doc.getPage(i);
        const size = page.getViewport({scale:1});
        const scale = Math.min(Math.max(1,host.clientWidth)*2/size.width, Math.sqrt(6000000/(size.width*size.height)));
        const viewport = page.getViewport({scale});
        const sheet = document.createElement('span');
        sheet.className = 'lpco42-sheet';
        const canvas = document.createElement('canvas');
        canvas.width = Math.ceil(viewport.width);
        canvas.height = Math.ceil(viewport.height);
        canvas.setAttribute('role','img');
        canvas.setAttribute('aria-label',(english?'Page ':'صفحة ')+i+' / '+doc.numPages);
        await page.render({canvasContext:canvas.getContext('2d'),viewport}).promise;
        sheet.append(canvas);
        host.append(sheet);
      }
      status.textContent = '';
    } catch { status.textContent = message; }
  }
})();
