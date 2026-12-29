import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/admin/domain/admin_module.dart';
import 'package:lpco_llc/features/admin/presentation/screens/admin_module_screen.dart';
import 'package:lpco_llc/features/admin/presentation/widgets/admin_module_widgets.dart';

void main() {
  test('dashboard omits brand ordering and keeps related modules', () {
    final ids = kAdminModuleDefinitions.map((module) => module.id);
    expect(ids, isNot(contains('brand-ordering')));
    expect(ids, containsAll(['ordering', 'brand-category-layout']));
  });

  testWidgets('old brand ordering link resolves to the unavailable module', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AdminModuleScreen(moduleId: 'brand-ordering')),
    );
    expect(find.byType(AdminScreenEmpty), findsOneWidget);
    expect(find.text('ترتيب العلامات التجارية'), findsNothing);
  });
}
