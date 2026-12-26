import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui';
import 'package:web/web.dart' as web;

VoidCallback guardPdfWheel(bool Function(Offset) inside) {
  final listener = ((web.WheelEvent e) {
    if ((e.ctrlKey || e.metaKey) &&
        inside(Offset(e.clientX.toDouble(), e.clientY.toDouble()))) {
      e.preventDefault();
    }
  }).toJS;
  web.window.addEventListener(
    'wheel',
    listener,
    web.AddEventListenerOptions(passive: false, capture: true),
  );
  return () => web.window.removeEventListener('wheel', listener, true.toJS);
}

Future<void> printServicePdf(Uint8List bytes, String name) async {
  if (!web.window.navigator.pdfViewerEnabled) {
    throw UnsupportedError('PDF printing');
  }
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);
  final frame = web.HTMLIFrameElement()
    ..title = name
    ..style.cssText =
        'position:fixed;left:0;top:0;width:1px;height:1px;opacity:0;pointer-events:none;border:0';
  try {
    final loaded = frame.onLoad.first.timeout(const Duration(seconds: 12));
    frame.src = url;
    web.document.body!.append(frame);
    await loaded;
    final target = frame.contentWindow!;
    final done = Completer<void>();
    target.addEventListener(
      'afterprint',
      ((web.Event e) {
        if (!done.isCompleted) done.complete();
      }).toJS,
    );
    target.print();
    // Some built-in viewers never emit afterprint.
    await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
  } finally {
    frame.remove();
    web.URL.revokeObjectURL(url);
  }
}
