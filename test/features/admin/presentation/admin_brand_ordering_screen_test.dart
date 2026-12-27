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
  bool conflict = false;
  bool legacy = false;

  AdminOrderingConfigModel _config() {
    return AdminOrderingConfigModel(
      storageRevision: legacy ? '' : 'test-revision',
      supportsConcurrency: !legacy,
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
    if (conflict) {
      final options = RequestOptions(path: '/term-ordering');
      throw DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 409),
      );
    }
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
      completer.isCompleted
          ? _FakeBrandOrderingRepository().fetchBrandOrderingConfig()
          : completer.future;
}

void main() {
  testWidgets('legacy ordering response stays read only until safe retry', (tester) async {
    final repo = _FakeBrandOrderingRepository()..legacy = true;
    await tester.pumpWidget(MaterialApp(
      home: AdminBrandOrderingScreen(repository: repo),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('7.1.4'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'حفظ التغييرات');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(repo.saveCount, 0);
    repo.legacy = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('7.1.4'), findsNothing);
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
  });

  testWidgets(
    'timeout keeps edits and allows retry without reporting success',
    (tester) async {
      final repository = _FakeBrandOrderingRepository()..failSave = true;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminBrandOrderingScreen(
            repository: repository,
            onOrderPersisted: () async {},
          ),
        ),
      );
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
      expect(
        find.text('تم حفظ ترتيب العلامات وتحديثه لجميع الأعضاء.'),
        findsNothing,
      );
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
      repository.failSave = false;
      await tester.tap(find.text('حفظ التغييرات'));
      await tester.pumpAndSettle();
      expect(repository.savedOrder, <int>[13, 11, 12]);
    },
  );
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
          'جارٍ التحقق من إعدادات الترتيب على الخادم...',
        ),
        findsOneWidget,
      );

      repository.completer.completeError(TimeoutException('test timeout'));
      await tester.pumpAndSettle();

      expect(find.text('ألفا'), findsOneWidget);
      expect(find.text('بيتا'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('جاما'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsNothing);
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

  testWidgets('phone: arrows, drag, unsaved navigation and reopen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _FakeBrandOrderingRepository();
    Widget screen() => MaterialApp(
      home: AdminBrandOrderingScreen(
        repository: repo,
        onOrderPersisted: () async {},
      ),
    );
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    Finder row(int id) => find.byKey(ValueKey('brand_order_$id'));
    double y(int id) => tester.getCenter(row(id)).dy;
    expect(
      find.descendant(of: row(11), matching: find.byType(Image)),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: row(12), matching: find.byTooltip('تحريك للأعلى')),
    );
    await tester.pumpAndSettle();
    expect(y(12), lessThan(y(11)));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('متابعة التعديل'));
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('brand_drag_13'));
    final drag = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    await drag.moveBy(const Offset(0, -24));
    await tester.pump();
    for (var n = 0; n < 9; n++) {
      await drag.moveBy(const Offset(0, -16));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(y(13), lessThan(y(12)));
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(repo.savedOrder, [13, 12, 11]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(y(13), lessThan(y(12)));
    expect(y(12), lessThan(y(11)));
  });

  testWidgets('number waits for Done and a stale save keeps the draft', (
    tester,
  ) async {
    final repo = _FakeBrandOrderingRepository()..conflict = true;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminBrandOrderingScreen(
          repository: repo,
          onOrderPersisted: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byKey(const ValueKey('brand_position_13')),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, '1');
    await tester.pump();
    expect(find.text('تعديلات غير محفوظة'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('تعديلات غير محفوظة'), findsOneWidget);
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.savedOrder, [11, 12, 13]);
    await tester.tap(find.text('الاحتفاظ بتعديلاتي'));
    await tester.pumpAndSettle();
    repo.conflict = false;
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(repo.savedOrder, [13, 11, 12]);
  });
}
