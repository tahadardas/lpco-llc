import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

class ServicePdfViewer extends StatelessWidget {
  final Uint8List bytes;
  final String filename;
  final double maxPageWidth;
  final VoidCallback onRetry;

  const ServicePdfViewer({
    super.key,
    required this.bytes,
    required this.filename,
    required this.maxPageWidth,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return PdfPreview(
      build: (_) async => bytes,
      pdfFileName: filename,
      allowSharing: false,
      allowPrinting: false,
      useActions: false,
      canChangeOrientation: false,
      canChangePageFormat: false,
      canDebug: false,
      dynamicLayout: false,
      maxPageWidth: maxPageWidth,
      scrollViewDecoration: const BoxDecoration(color: Color(0xFFE9EAED)),
      pdfPreviewPageDecoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      loadingWidget: const Center(child: CircularProgressIndicator()),
      onError: (context, _) => Center(
        child: FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('إعادة تحميل ملف PDF'),
        ),
      ),
    );
  }
}
