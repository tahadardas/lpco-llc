// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';

class ServicePdfViewer extends StatefulWidget {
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
  State<ServicePdfViewer> createState() => _ServicePdfViewerState();
}

class _ServicePdfViewerState extends State<ServicePdfViewer> {
  static int _nextViewId = 0;

  late final String _viewType;
  late final String _objectUrl;

  @override
  void initState() {
    super.initState();
    _viewType = 'lpco-service-pdf-${_nextViewId++}';
    final blob = html.Blob(<Object>[widget.bytes], 'application/pdf');
    _objectUrl = html.Url.createObjectUrlFromBlob(blob);
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      return html.IFrameElement()
        ..src = _objectUrl
        ..title = widget.filename
        ..setAttribute('aria-label', widget.filename)
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.border = '0'
        ..style.backgroundColor = '#e9eaed';
    });
  }

  @override
  void dispose() {
    html.Url.revokeObjectUrl(_objectUrl);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFE9EAED),
      child: HtmlElementView(viewType: _viewType),
    );
  }
}
