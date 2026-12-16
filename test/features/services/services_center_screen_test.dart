import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/services/data/models/service_page_model.dart';
import 'package:lpco_llc/features/services/presentation/screens/services_center_screen.dart';

void main() {
  testWidgets('service center renders all API cards in a three-column grid', (
    tester,
  ) async {
    final pages = List<ServicePageModel>.generate(
      9,
      (index) => ServicePageModel(
        key: 'service-$index',
        title: index == 0
            ? 'خدمة مطابقة الحسابات والفواتير الإلكترونية الطويلة'
            : 'الخدمة ${index + 1}',
        emoji: '⭐',
        order: index,
        url: 'https://lpco-llc.com/service-$index/',
      ),
    );

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeAuthCubit(_user()),
        child: MaterialApp(
          home: ServicesCenterScreen(
            initialDirectory: Future<ServiceDirectory>.value(
              ServiceDirectory(columns: 3, pages: pages),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;

    expect(delegate.crossAxisCount, 3);
    expect(find.text('مرحباً بكم، مكتبة الاختبار'), findsOneWidget);
    expect(
      find.text('يسعدنا تقديم الخدمات التي تلبي احتياجاتكم'),
      findsOneWidget,
    );
    final welcome = tester.widget<Text>(
      find.text('يسعدنا تقديم الخدمات التي تلبي احتياجاتكم'),
    );
    expect(welcome.style?.fontWeight, FontWeight.w700);
    final longTitle = tester.widget<Text>(
      find.text('خدمة مطابقة الحسابات\nوالفواتير الإلكترونية الطويلة'),
    );
    expect(longTitle.maxLines, 2);
    expect(longTitle.overflow, isNull);
    expect(find.text('الخدمة\n9'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SliverGrid),
        matching: find.byType(InkWell),
      ),
      findsNWidgets(9),
    );
  });

  testWidgets(
    'service titles split dynamically into balanced two-line labels',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const titles = <String>[
        'الحسومات',
        'عروضات مستمرة',
        'الشكاوى والمقترحات',
        'مطابقة الحسابات',
        'المنصة الرقمية',
        'ضمان الجودة',
        'الشحن المجاني',
        'الدفع الإلكتروني',
        'المرتجعات',
      ];
      final pages = List<ServicePageModel>.generate(
        titles.length,
        (index) => ServicePageModel(
          key: 'service-$index',
          title: titles[index],
          emoji: '⭐',
          order: index,
        ),
      );

      await tester.pumpWidget(
        BlocProvider<AuthCubit>.value(
          value: _FakeAuthCubit(_user()),
          child: MaterialApp(
            home: ServicesCenterScreen(
              initialDirectory: Future<ServiceDirectory>.value(
                ServiceDirectory(columns: 3, pages: pages),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final title in const <String>[
        'عروضات\nمستمرة',
        'الشكاوى\nوالمقترحات',
        'مطابقة\nالحسابات',
        'المنصة\nالرقمية',
        'ضمان\nالجودة',
        'الشحن\nالمجاني',
        'الدفع\nالإلكتروني',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('الحسومات'), findsOneWidget);
      expect(find.text('المرتجعات'), findsOneWidget);

      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 3);
      expect(delegate.mainAxisExtent, 128);
      expect(pages[1].title, 'عروضات مستمرة');
    },
  );

  testWidgets('active offer shows the new-offer badge and sparkle', (
    tester,
  ) async {
    const offer = ServicePageModel(
      key: 'offers',
      title: 'عروضات مستمرة',
      emoji: '🎁',
      order: 1,
      highlightActive: true,
      highlightLabel: 'عرض جديد',
    );

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeAuthCubit(_user()),
        child: MaterialApp(
          home: ServicesCenterScreen(
            initialDirectory: Future<ServiceDirectory>.value(
              const ServiceDirectory(
                columns: 3,
                pages: <ServicePageModel>[offer],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('عرض جديد'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('service center hides cards from unauthenticated users', (
    tester,
  ) async {
    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeGuestAuthCubit(),
        child: const MaterialApp(home: ServicesCenterScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SliverGrid), findsNothing);
    expect(
      find.text('يرجى تسجيل الدخول للاستفادة من خدماتنا الإلكترونية'),
      findsOneWidget,
    );
    expect(find.text('تسجيل الدخول'), findsOneWidget);
  });
}

UserModel _user() => UserModel(
  id: 7,
  username: 'library',
  email: 'library@example.com',
  firstName: '',
  lastName: '',
  displayName: 'Library User',
  userNicename: 'library',
  companyName: 'مكتبة الاختبار',
);

class _FakeAuthCubit extends Cubit<AuthState> implements AuthCubit {
  final UserModel user;

  _FakeAuthCubit(this.user) : super(Authenticated(user));

  @override
  UserModel? get currentUser => user;

  @override
  bool get isGuest => false;

  @override
  bool get isLoggedIn => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGuestAuthCubit extends Cubit<AuthState> implements AuthCubit {
  _FakeGuestAuthCubit() : super(const Unauthenticated());

  @override
  UserModel? get currentUser => null;

  @override
  bool get isGuest => false;

  @override
  bool get isLoggedIn => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
