import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/admin/data/models/admin_order_details_model.dart';
import 'package:lpco_llc/features/admin/data/services/admin_invoice_pdf_service.dart';

void main() {
  test(
    'invoice sharing uses in-memory PDF data without a persistent path',
    () async {
      final order = AdminOrderDetailsModel(
        id: 12,
        number: 'INV-12',
        status: 'processing',
        statusLabel: 'قيد التنفيذ',
        currency: 'syp',
        dateCreated: '2026-12-16',
        paymentMethod: 'cash',
        customerId: 7,
        customer: const AdminOrderCustomer(
          name: 'Customer',
          email: 'customer@example.test',
          phone: '',
          company: '',
          address: '',
          city: '',
          state: '',
          country: '',
        ),
        totals: const AdminOrderTotals(
          subtotal: 100,
          shippingTotal: 0,
          taxTotal: 0,
          discountTotal: 0,
          total: 100,
        ),
        items: const <AdminOrderItem>[],
        invoiceUrl: '',
        warehouseCode: '',
        warehouseLabel: '',
        warehouseCodes: const <String>[],
      );
      final bytes = Uint8List.fromList(<int>[37, 80, 68, 70]);

      final params = AdminInvoicePdfService.buildShareParams(
        order: order,
        bytes: bytes,
      );

      expect(params.files, hasLength(1));
      expect(await params.files!.single.readAsBytes(), bytes);
      expect(params.fileNameOverrides, <String>['invoice-INV-12.pdf']);
      expect(params.files!.single.path, isEmpty);
      expect(params.subject, 'فاتورة طلب #INV-12');
    },
  );
}
