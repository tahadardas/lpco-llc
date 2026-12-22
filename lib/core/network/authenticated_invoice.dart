import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:printing/printing.dart';

/// Fetch invoices through the authenticated API. Never put credentials in a URL.
Future<void> showAuthenticatedInvoice(BuildContext context, int orderId) async {
  try {
    final client = DioClient();
    final response = await client.dio.get<List<int>>(
      '/dms/v1/orders/invoice',
      queryParameters: <String, dynamic>{'order_id': orderId},
      options: client.buildNoCacheOptions().copyWith(responseType: ResponseType.bytes),
    );
    final bytes = Uint8List.fromList(response.data ?? const <int>[]);
    if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw const FormatException('Invalid invoice response');
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: const Text('الفاتورة')),
          body: PdfPreview(build: (_) async => bytes, canChangePageFormat: false),
        ),
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تعذر فتح الفاتورة. تحقق من تسجيل الدخول والاتصال.')),
    );
  }
}
