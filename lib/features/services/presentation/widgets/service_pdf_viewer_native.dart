import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'service_pdf_zoom_viewport.dart';

class ServicePdfViewer extends StatelessWidget {
  final Uint8List bytes;
  final double height;
  final VoidCallback onRetry;

  const ServicePdfViewer({
    super.key,
    required this.bytes,
    required this.height,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    // Use a lightweight preview for geometry and while a sharper page is rendering.
    return PdfPreviewCustom(
      scrollViewDecoration: const BoxDecoration(),
      key: ObjectKey(bytes),
      build: (_) async => Uint8List.fromList(bytes),
      dpi: 48,
      loadingWidget: SizedBox(
        height: height,
        child: const Center(child: CircularProgressIndicator()),
      ),
      onError: (context, _) => Center(
        child: FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(
            Directionality.of(context) == TextDirection.rtl
                ? 'إعادة تحميل ملف PDF'
                : 'Retry PDF',
          ),
        ),
      ),
      pagesBuilder: (context, pages) => ServicePdfZoomViewport(
        height: height,
        builder: (controller, physics) => Scrollbar(
          controller: controller,
          child: ListView.builder(
            controller: controller,
            physics: physics,
            padding: EdgeInsets.zero,
            itemCount: pages.length,
            itemBuilder: (context, i) {
              final page = pages[i];
              return AspectRatio(
                aspectRatio: page.aspectRatio,
                child: LayoutBuilder(
                  builder: (context, c) {
                    final pixels =
                        c.maxWidth * MediaQuery.devicePixelRatioOf(context);
                    final dpi = (48 * pixels / page.width).ceil().clamp(
                      72,
                      288,
                    );
                    return _Page(
                      bytes: bytes,
                      index: i,
                      dpi: dpi,
                      preview: page.image,
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Page extends StatefulWidget {
  final Uint8List bytes;
  final int index;
  final int dpi;
  final ImageProvider preview;
  const _Page({
    required this.bytes,
    required this.index,
    required this.dpi,
    required this.preview,
  });
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  Timer? _timer;
  ui.Image? _image;
  bool _busy = false;
  int _rendered = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_Page oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dpi != oldWidget.dpi) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!_busy && widget.dpi > _rendered) {
      _timer = Timer(const Duration(milliseconds: 160), _render);
    }
  }

  Future<void> _render() async {
    _busy = true;
    final dpi = widget.dpi;
    try {
      // PDF.js can transfer its input buffer to a worker. Keep the original for printing.
      final page = await Printing.raster(
        Uint8List.fromList(widget.bytes),
        pages: [widget.index],
        dpi: dpi.toDouble(),
      ).single;
      if (!mounted) return;
      final image = await page.toImage();
      if (!mounted) {
        image.dispose();
        return;
      }
      _image?.dispose();
      setState(() {
        _image = image;
        _rendered = dpi;
      });
    } catch (_) {
      // Keep the preview visible if this device cannot raster at the requested size.
    } finally {
      _busy = false;
      if (mounted && widget.dpi != dpi) _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: _image == null
        ? Image(image: widget.preview, fit: BoxFit.fill)
        : RawImage(image: _image, fit: BoxFit.fill),
  );
}
