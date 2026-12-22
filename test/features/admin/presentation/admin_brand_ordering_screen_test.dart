import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/admin/data/models/admin_models.dart';
import 'package:lpco_llc/features/admin/data/repositories/admin_repository.dart';
import 'package:lpco_llc/features/admin/presentation/screens/admin_content_management_screens.dart';

class _FakeBrandOrderingRepository extends AdminRepository {
  _FakeBrandOrderingRepository()
    : savedOrder = <int>[11, 12, 13],
      super(dio: Dio());

  List<int> savedOrder;
  int saveCount = 0;
  bool failSave = false;

  AdminOrderingConfigModel _config() {
    return AdminOrderingConfigModel(
      storageRevision: 'test-revision',
      supportsConcurrency: true,
      categories: const <int>[1, 2],
      brands: List<int>.from(savedOrder),
      hiddenCategories: const <int>[2],
      hiddenBrands: const <int>[13],
      featuredProducts: const <int>[101],
      sliderProducts: const <int>[102],
      latestProducts: const <int>[103],
      latestMode: 'manual',
      updatedAt: '',
      availableCategories: const <AdminTermModel>[],
      availableBrands: const <AdminTermModel>[
        AdminTermModel(
          id: 11,
          name: 'ألفا',
          slug: 'alpha',
          imageUrl: 'https://example.invalid/alpha.png',
        ),
        AdminTermModel(id: 12, name: 'بيتا', slug: 'beta', imageUrl: ''),
        AdminTermModel(id: 13, name: 'جاما', slug: 'gamma', imageUrl: ''),
      ],
      availableFeaturedProducts: const <AdminProductOrderOptionModel>[],
    );
  }

  @override
  Future<AdminOrderingConfigModel> fetchBrandOrderingConfig() async =>
      _config();

  @override
  Future<AdminOrderingConfigModel> updateHomeBrandOrder(
    List<int> brandIds, {
    AdminOrderingConfigModel? currentConfig,
  }) async {
    saveCount++;
    if (failSave) {
      throw DioException(
        requestOptions: RequestOptions(path: '/term-ordering'),
        type: DioExceptionType.receiveTimeout,
      );
    }
    savedOrder = List<int>.from(brandIds);
    return _config();
  }
}

class _DelayedBrandOrderingRepository extends AdminRepository {
  _DelayedBrandOrderingRepository()
    : completer = Completer<AdminOrderingConfigModel>(),
      super(dio: Dio());

  final Completer<AdminOrderingConfigModel> completer;

  @override
  Future<AdminOrderingConfigModel> fetchBrandOrderingConfig() =>
      completer.future;
}

void main() {
  testWidgets('timeout keeps edits and allows retry without reporting success', (
    tester,
  ) async {
    final repository = _FakeBrandOrderingRepository()..failSave = true;
    await tester.pumpWidget(MaterialApp(
      home: AdminBrandOrderingScreen(
        repository: repository,
        onOrderPersisted: () async {},
      ),
    ));
    await tester.pumpAndSettle();
    final position = find.descendant(
      of: find.byKey(const ValueKey<String>('brand_position_13')),
      matching: find.byType(TextField),
    );
    await tester.enterText(position, '1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لم يتأكد حفظ الترتيب'), findsOneWidget);
    expect(find.text('تم حفظ ترتيب العلامات وتحديثه لجميع الأعضاء.'), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey<String>('brand_order_13'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey<String>('brand_order_11'))).dy),
    );
    repository.failSave = false;
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(repository.savedOrder, <int>[13, 11, 12]);
  });
  testWidgets(
    'cached catalog brands stay visible while admin config is loading or fails',
    (tester) async {
      final repository = _DelayedBrandOrderingRepository();
      const cachedBrands = <AdminTermModel>[
        AdminTermModel(id: 11, name: 'ألفا', slug: 'alpha', imageUrl: ''),
        AdminTermModel(id: 12, name: 'بيتا', slug: 'beta', imageUrl: ''),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: AdminBrandOrderingScreen(
            repository: repository,
            initialBrands: cachedBrands,
            configLoadTimeout: const Duration(minutes: 1),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('ألفا'), findsOneWidget);
      expect(find.text('بيتا'), findsOneWidget);
      expect(
        find.text(
          'ظهرت العلامات من الكاش، وجارٍ تحميل صلاحيات الحفظ في الخلفية...',
        ),
        findsOneWidget,
      );

      repository.completer.completeError(TimeoutException('test timeout'));
      await tester.pumpAndSettle();

      expect(find.text('ألفا'), findsOneWidget);
      expect(find.text('بيتا'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
    },
  );

  testWidgets(
    'brand order supports direct position, preview, and verified save',
    (tester) async {
      final repository = _FakeBrandOrderingRepository();
      var refreshCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: AdminBrandOrderingScreen(
            repository: repository,
            onOrderPersisted: () async => refreshCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ترتيب العلامات التجارية'), findsWidgets);
      expect(find.text('ألفا'), findsOneWidget);
      expect(find.text('بيتا'), findsOneWidget);
      expect(find.text('جاما'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('brand_order_11')),
          matching: find.byType(LayoutBuilder),
        ),
        findsNothing,
      );

      final gammaPosition = find.descendant(
        of: find.byKey(const ValueKey<String>('brand_position_13')),
        matching: find.byType(TextField),
      );
      await tester.enterText(gammaPosition, '1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey<String>('brand_order_13')))
            .dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const ValueKey<String>('brand_order_11')))
              .dy,
        ),
      );

      await tester.tap(find.text('معاينة الترتيب'));
      await tester.pumpAndSettle();
      expect(find.text('معاينة ترتيب العلامات التجارية'), findsOneWidget);
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ التغييرات'));
      await tester.pumpAndSettle();

      expect(repository.saveCount, 1);
      expect(repository.savedOrder, <int>[13, 11, 12]);
      expect(refreshCount, 1);
      expect(
        find.text('تم حفظ ترتيب العلامات وتحديثه لجميع الأعضاء.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('brand search filters without changing the saved full order', (
    tester,
  ) async {
    final repository = _FakeBrandOrderingRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: AdminBrandOrderingScreen(
          repository: repository,
          onOrderPersisted: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'بحث عن علامة تجارية'),
      'بيتا',
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('brand_order_12')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('brand_order_11')), findsNothing);
    expect(find.byKey(const ValueKey<String>('brand_order_13')), findsNothing);

    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(repository.savedOrder, <int>[11, 12, 13]);
  });
}
