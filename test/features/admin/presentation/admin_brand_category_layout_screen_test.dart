import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/admin/data/models/admin_models.dart';
import 'package:lpco_llc/features/admin/data/repositories/admin_repository.dart';
import 'package:lpco_llc/features/admin/presentation/screens/admin_content_management_screens.dart';

class _FakeBrandCategoryRepository extends AdminRepository {
  _FakeBrandCategoryRepository({this.itemCount = 3})
    : savedOrder = itemCount == 3
          ? <int>[2, 1, 3]
          : List<int>.generate(itemCount, (index) => index + 1),
      super(dio: Dio());

  final int itemCount;
  String? submittedLayoutRevision;
  String? submittedHomeRevision;
  String remoteLayoutRevision = 'brand-original';

  @override
  Future<AdminBrandCategoryLayoutModel> updateBrandCategoryLayout(
    AdminBrandCategoryLayoutModel layout,
  ) async {
    submittedLayoutRevision = layout.layoutRevision;
    return (await fetchBrandCategoryLayout()).copyWith(
      homeOrderingRevision: 'home-remote',
    );
  }

  Object? saveError;
  int orderingSaveCount = 0;
  List<int> savedOrder;

  @override
  Future<void> updateHomeCategoryOrder(List<int> categoryIds, {
    String storageRevision = '',
    bool supportsConcurrency = false,
  }) async {
    if (saveError != null) throw saveError!;
    submittedHomeRevision = storageRevision;
    orderingSaveCount++;
    savedOrder = List<int>.from(categoryIds);
  }

  @override
  Future<AdminBrandCategoryLayoutModel> fetchBrandCategoryLayout() async {
    const names = <int, String>{1: 'الأقلام', 2: 'الدفاتر', 3: 'الحقائب'};
    const slugs = <int, String>{1: 'pens', 2: 'books', 3: 'bags'};
    return AdminBrandCategoryLayoutModel(
      layoutRevision: remoteLayoutRevision,
      homeOrderingRevision: 'test-revision',
      supportsConcurrency: true,
      layout: const <String, AdminBrandCategoryLayoutEntry>{},
      availableBrands: itemCount == 3
          ? const <AdminTermModel>[
              AdminTermModel(
                id: 11,
                name: 'علامة تجريبية',
                slug: 'sample-brand',
                imageUrl: '',
              ),
            ]
          : const <AdminTermModel>[],
      availableCategories: <AdminTermModel>[
        for (var index = 0; index < savedOrder.length; index++)
          AdminTermModel(
            id: savedOrder[index],
            name: names[savedOrder[index]] ?? 'تصنيف ${savedOrder[index]}',
            slug: slugs[savedOrder[index]] ?? 'category-${savedOrder[index]}',
            imageUrl: '',
            menuOrder: index,
          ),
      ],
    );
  }
}

void main() {
  testWidgets('saving one scope never adopts the other remote revision', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _FakeBrandCategoryRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: AdminBrandCategoryLayoutScreen(
          repository: repository,
          onHomeOrderPersisted: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    repository.remoteLayoutRevision = 'brand-remote';
    await tester.tap(find.byTooltip('تحريك للأسفل').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ الترتيب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التصنيفات'));
    await tester.pumpAndSettle();
    expect(repository.submittedLayoutRevision, 'brand-original');
    repository.submittedHomeRevision = null;
    await tester.tap(find.text('حفظ الترتيب'));
    await tester.pumpAndSettle();
    expect(repository.submittedHomeRevision, 'test-revision');
  });


  for (final failure in <Object, String>{
    const OrderingRevisionException(): 'رقم المراجعة',
    DioException(
      requestOptions: RequestOptions(),
      response: Response(requestOptions: RequestOptions(), statusCode: 409),
    ): 'تغيّر الترتيب',
  }.entries) {
    testWidgets('rejects unsafe save: ${failure.value}', (tester) async {
      final repository = _FakeBrandCategoryRepository();
      var refreshCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: AdminBrandCategoryLayoutScreen(
            repository: repository,
            onHomeOrderPersisted: () async => refreshCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      repository.saveError = failure.key;
      await tester.tap(find.byTooltip('تحريك للأسفل').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ الترتيب'));
      await tester.pumpAndSettle();
      expect(find.textContaining(failure.value), findsOneWidget);
      expect(repository.savedOrder, [2, 1, 3]);
      expect(refreshCount, 0);
    });
  }

  testWidgets(
    'home category ordering supports arrows, preview, and central save',
    (tester) async {
      final repository = _FakeBrandCategoryRepository();
      var refreshCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: AdminBrandCategoryLayoutScreen(
            repository: repository,
            onHomeOrderPersisted: () async => refreshCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ترتيب تصنيفات الواجهة الرئيسية'), findsOneWidget);
      expect(find.text('الدفاتر'), findsOneWidget);
      expect(find.text('الأقلام'), findsOneWidget);
      expect(find.text('الحقائب'), findsOneWidget);

      await tester.tap(find.byTooltip('تحريك للأسفل').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('معاينة الترتيب'));
      await tester.pumpAndSettle();
      expect(find.text('معاينة ترتيب الواجهة الرئيسية'), findsOneWidget);
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ الترتيب'));
      await tester.pumpAndSettle();

      expect(repository.orderingSaveCount, 1);
      expect(refreshCount, 1);
      expect(repository.savedOrder, <int>[1, 2, 3]);
      expect(
        find.text('تم حفظ ترتيب تصنيفات الواجهة الرئيسية لجميع الأعضاء.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('typing a valid position reorders and renumbers categories', (
    tester,
  ) async {
    final repository = _FakeBrandCategoryRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: AdminBrandCategoryLayoutScreen(
          repository: repository,
          onHomeOrderPersisted: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bagsBadge = find.byKey(
      const ValueKey<String>('home_category_position_3'),
    );
    final bagsPositionField = find.descendant(
      of: bagsBadge,
      matching: find.byType(TextField),
    );
    await tester.enterText(bagsPositionField, '1');
    await tester.pumpAndSettle();

    final booksBadge = find.byKey(
      const ValueKey<String>('home_category_position_2'),
    );
    final pensBadge = find.byKey(
      const ValueKey<String>('home_category_position_1'),
    );
    expect(
      tester.getTopLeft(bagsBadge).dy,
      greaterThan(tester.getTopLeft(pensBadge).dy),
    );

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(bagsBadge).dy,
      lessThan(tester.getTopLeft(booksBadge).dy),
    );

    final movedBagsPositionField = find.descendant(
      of: bagsBadge,
      matching: find.byType(TextField),
    );
    await tester.enterText(movedBagsPositionField, '9');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(movedBagsPositionField).controller?.text,
      '1',
    );
    expect(find.text('أدخل رقماً بين 1 و3.'), findsOneWidget);

    await tester.tap(find.text('حفظ الترتيب'));
    await tester.pumpAndSettle();

    expect(repository.savedOrder, <int>[3, 2, 1]);
  });

  testWidgets('two and three digit positions commit only on Done', (
    tester,
  ) async {
    final repository = _FakeBrandCategoryRepository(itemCount: 120);

    await tester.pumpWidget(
      MaterialApp(
        home: AdminBrandCategoryLayoutScreen(
          repository: repository,
          onHomeOrderPersisted: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final category15Badge = find.byKey(
      const ValueKey<String>('home_category_position_15'),
    );
    final category15Field = find.descendant(
      of: category15Badge,
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(category15Field);
    await tester.enterText(category15Field, '12');
    await tester.pump();
    expect(
      tester.getTopLeft(category15Badge).dy,
      greaterThan(
        tester
            .getTopLeft(
              find.byKey(const ValueKey<String>('home_category_position_12')),
            )
            .dy,
      ),
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final category120Badge = find.byKey(
      const ValueKey<String>('home_category_position_120'),
    );
    final category120Field = find.descendant(
      of: category120Badge,
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(category120Field);
    await tester.enterText(category120Field, '100');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final category99Badge = find.byKey(
      const ValueKey<String>('home_category_position_99'),
    );
    final category100Badge = find.byKey(
      const ValueKey<String>('home_category_position_100'),
    );
    expect(
      tester.getTopLeft(category99Badge).dy,
      lessThan(tester.getTopLeft(category120Badge).dy),
    );
    expect(
      tester.getTopLeft(category120Badge).dy,
      lessThan(tester.getTopLeft(category100Badge).dy),
    );
  });
}
