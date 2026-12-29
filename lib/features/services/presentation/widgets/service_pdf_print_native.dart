import 'dart:ui';
import 'dart:typed_data';
import 'package:printing/printing.dart';

Future<void> printServicePdf(Uint8List bytes, String name) async {
  if (!(await Printing.info()).canPrint) throw UnsupportedError('PDF printing');
  await Printing.layoutPdf(
    name: name,
    dynamicLayout: false,
    onLayout: (_) async => bytes,
  );
}

VoidCallback guardPdfWheel(bool Function(Offset) inside) => () {};
