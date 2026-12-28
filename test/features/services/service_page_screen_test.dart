import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/widgets/app_network_image.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/services/data/models/service_content_model.dart';
import 'package:lpco_llc/features/services/data/repositories/services_repository.dart';
import 'package:lpco_llc/features/services/presentation/screens/service_page_screen.dart';

void main() {
  testWidgets('empty quality page keeps its title without a placeholder', (
    tester,
  ) async {
    final page = ServicePageDetails.fromJson({
      'key': 'quality',
      'title': 'ضمان الجودة',
      'content': <String, dynamic>{},
    });
    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeAuthCubit(),
        child: MaterialApp(
          home: ServicePageScreen(
            serviceKey: 'quality',
            initialPage: Future<ServicePageDetails>.value(page),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ضمان الجودة'), findsOneWidget);
    expect(find.text('لا يوجد محتوى منشور حالياً.'), findsNothing);
  });

  testWidgets('dynamic service page renders WordPress content and cards', (
    tester,
  ) async {
    const page = ServicePageDetails(
      apiVersion: 2,
      id: 9,
      key: 'dynamic',
      slug: 'dynamic',
      title: 'صفحة ديناميكية',
      emoji: '⭐',
      order: 1,
      modifiedGmt: '',
      contentVersion: 'v1',
      layout: 'standard',
      content: ServiceContent(
        html: '''
          <p>المحتوى الفعلي</p>
          <table>
            <tr><th>الحالة</th><th>النتيجة</th></tr>
            <tr><td>التحديث</td><td>ظاهر في التطبيق</td></tr>
          </table>
        ''',
        introHtml: '<p>مقدمة الصفحة</p>',
        cards: <ServiceContentCard>[
          ServiceContentCard(
            title: 'بطاقة من API',
            emoji: '📄',
            descriptionHtml: '<p>وصف البطاقة</p>',
            url: '',
            imageUrl: '',
          ),
        ],
        assets: <ServiceContentAsset>[],
        form: ServiceFeedbackForm(
          enabled: false,
          endpoint: '',
          intro: '',
          privacy: '',
          submitLabel: 'إرسال',
          successMessage: '',
          kinds: <ServiceFeedbackKind>[],
          fields: <ServiceFeedbackField>[],
        ),
      ),
    );

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeAuthCubit(),
        child: MaterialApp(
          home: ServicePageScreen(
            serviceKey: 'dynamic',
            initialPage: Future<ServicePageDetails>.value(page),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('صفحة ديناميكية'), findsOneWidget);
    expect(find.text('المحتوى الفعلي'), findsOneWidget);
    expect(find.text('الحالة'), findsOneWidget);
    expect(find.text('ظاهر في التطبيق'), findsOneWidget);
    expect(find.text('مقدمة الصفحة'), findsOneWidget);
    expect(find.text('بطاقة من API'), findsOneWidget);

    expect(
      find.byKey(const ValueKey<String>('service_page_zoom_viewport')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('service_page_zoom_controls')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('service_page_zoom_in')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('service_page_zoom_out')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('service_page_zoom_reset')),
      findsNothing,
    );

    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('feedback form exposes optional image attachment controls', (
    tester,
  ) async {
    const form = ServiceFeedbackForm(
      enabled: true,
      endpoint: 'https://lpco-llc.com/wp-json/lpco-services/v1/feedback',
      intro: '',
      privacy: '',
      submitLabel: 'إرسال الطلب',
      successMessage: 'تم الإرسال',
      kinds: <ServiceFeedbackKind>[
        ServiceFeedbackKind(value: 'complaint', label: 'شكوى'),
      ],
      fields: <ServiceFeedbackField>[],
      attachment: ServiceFeedbackAttachmentConfig(
        enabled: true,
        field: 'image',
        maxBytes: 5 * 1024 * 1024,
        mimeTypes: <String>['image/jpeg', 'image/png', 'image/webp'],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ServiceFeedbackFormView(
              form: form,
              repository: ServicesRepository(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('إرفاق صورة'), findsOneWidget);
    expect(find.textContaining('اختياري'), findsOneWidget);
    expect(find.text('إرسال الطلب'), findsOneWidget);
  });

  testWidgets('digital platform cards show logo right of a bold brand name', (
    tester,
  ) async {
    const page = ServicePageDetails(
      apiVersion: 4,
      id: 29858,
      key: 'digital-platform',
      slug: 'digital-platform',
      title: 'المنصة الرقمية',
      emoji: '🌐',
      order: 6,
      modifiedGmt: '',
      contentVersion: 'digital-v1',
      layout: 'standard',
      content: ServiceContent(
        html: '',
        introHtml: '',
        cards: <ServiceContentCard>[
          ServiceContentCard(
            title: 'DELI',
            emoji: '',
            iconType: 'image',
            iconUrl: 'https://lpco-llc.com/deli.png',
            descriptionHtml: '<p>صفحتنا على فيسبوك</p>',
            url: 'https://example.com/deli',
            imageUrl: '',
          ),
        ],
        assets: <ServiceContentAsset>[],
        form: ServiceFeedbackForm(
          enabled: false,
          endpoint: '',
          intro: '',
          privacy: '',
          submitLabel: 'إرسال',
          successMessage: '',
          kinds: <ServiceFeedbackKind>[],
          fields: <ServiceFeedbackField>[],
        ),
      ),
    );

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeAuthCubit(),
        child: MaterialApp(
          home: ServicePageScreen(
            serviceKey: 'digital-platform',
            initialPage: Future<ServicePageDetails>.value(page),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.byKey(const ValueKey<String>('digital_platform_brand_header')),
      findsOneWidget,
    );
    expect(find.text('صفحتنا على فيسبوك'), findsOneWidget);
    expect(find.text('فتح الرابط'), findsOneWidget);

    final title = tester.widget<Text>(find.text('DELI'));
    expect(title.style?.fontWeight, FontWeight.w900);
    expect(
      tester.getCenter(find.byType(AppNetworkImage)).dx,
      greaterThan(tester.getCenter(find.text('DELI')).dx),
    );
  });

  testWidgets(
    'published offers show a center confetti burst for under four seconds',
    (tester) async {
      const page = ServicePageDetails(
        apiVersion: 4,
        id: 12,
        key: 'offers',
        slug: 'offers',
        title: 'عروضات مستمرة',
        emoji: '🎁',
        order: 2,
        modifiedGmt: '',
        contentVersion: 'offers-v1',
        layout: 'standard',
        highlightConfigured: true,
        highlightActive: true,
        highlightLabel: 'عرض جديد',
        content: ServiceContent(
          html: '',
          introHtml: '<p>العروض الفعالة</p>',
          cards: <ServiceContentCard>[
            ServiceContentCard(
              title: 'عرض خاص',
              emoji: '✨',
              descriptionHtml: '<p>تفاصيل العرض</p>',
              url: '',
              imageUrl: '',
            ),
          ],
          assets: <ServiceContentAsset>[],
          form: ServiceFeedbackForm(
            enabled: false,
            endpoint: '',
            intro: '',
            privacy: '',
            submitLabel: 'إرسال',
            successMessage: '',
            kinds: <ServiceFeedbackKind>[],
            fields: <ServiceFeedbackField>[],
          ),
        ),
      );

      await tester.pumpWidget(
        BlocProvider<AuthCubit>.value(
          value: _FakeAuthCubit(),
          child: MaterialApp(
            home: ServicePageScreen(
              serviceKey: 'offers',
              initialPage: Future<ServicePageDetails>.value(page),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('offer_center_confetti_overlay')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('offer_content_reveal')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('offer_effects_layer')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('featured_offers_badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('offer_card_glow')),
        findsNothing,
      );
      final ignorePointers = tester.widgetList<IgnorePointer>(
        find.ancestor(
          of: find.byKey(
            const ValueKey<String>('offer_center_confetti_overlay'),
          ),
          matching: find.byType(IgnorePointer),
        ),
      );
      expect(ignorePointers.any((widget) => widget.ignoring), isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(
        find.byKey(const ValueKey<String>('offer_center_confetti_overlay')),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('offer_center_confetti_overlay')),
        findsNothing,
      );
      expect(find.text('عرض خاص'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'offers animate without an active highlight and hide standalone welcome',
    (tester) async {
      const page = ServicePageDetails(
        apiVersion: 4,
        id: 12,
        key: 'offers',
        slug: 'offers',
        title: 'عروضات مستمرة',
        emoji: '🎁',
        order: 2,
        modifiedGmt: '',
        contentVersion: 'offers-v2',
        layout: 'standard',
        highlightConfigured: true,
        highlightActive: false,
        highlightLabel: 'عرض جديد',
        content: ServiceContent(
          html: '<p>محتوى العروض</p>',
          introHtml: '<p>مرحبا</p>',
          cards: <ServiceContentCard>[],
          assets: <ServiceContentAsset>[],
          form: ServiceFeedbackForm(
            enabled: false,
            endpoint: '',
            intro: '',
            privacy: '',
            submitLabel: 'إرسال',
            successMessage: '',
            kinds: <ServiceFeedbackKind>[],
            fields: <ServiceFeedbackField>[],
          ),
        ),
      );

      await tester.pumpWidget(
        BlocProvider<AuthCubit>.value(
          value: _FakeAuthCubit(),
          child: MaterialApp(
            home: ServicePageScreen(
              serviceKey: 'offers',
              initialPage: Future<ServicePageDetails>.value(page),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('مرحبا'), findsNothing);
      expect(find.text('محتوى العروض'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('offer_center_confetti_overlay')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('offer_content_reveal')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('offer_effects_layer')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('featured_offers_badge')),
        findsNothing,
      );
      expect(find.text('محتوى العروض'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('empty offers page does not start center confetti', (
    tester,
  ) async {
    const page = ServicePageDetails(
      apiVersion: 4,
      id: 12,
      key: 'offers',
      slug: 'offers',
      title: 'عروضات مستمرة',
      emoji: '🎁',
      order: 2,
      modifiedGmt: '',
      contentVersion: 'offers-empty',
      layout: 'standard',
      content: ServiceContent(
        html: '',
        introHtml: '<p>مرحبا</p>',
        cards: <ServiceContentCard>[],
        assets: <ServiceContentAsset>[],
        form: ServiceFeedbackForm(
          enabled: false,
          endpoint: '',
          intro: '',
          privacy: '',
          submitLabel: 'إرسال',
          successMessage: '',
          kinds: <ServiceFeedbackKind>[],
          fields: <ServiceFeedbackField>[],
        ),
      ),
    );

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: _FakeAuthCubit(),
        child: MaterialApp(
          home: ServicePageScreen(
            serviceKey: 'offers',
            initialPage: Future<ServicePageDetails>.value(page),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مرحبا'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('offer_center_confetti_overlay')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('offer_content_reveal')),
      findsNothing,
    );
  });
}

class _FakeAuthCubit extends Cubit<AuthState> implements AuthCubit {
  static final UserModel _user = UserModel(
    id: 8,
    username: 'library',
    email: 'library@example.com',
    firstName: '',
    lastName: '',
    displayName: 'Library User',
    userNicename: 'library',
    companyName: 'مكتبة الاختبار',
  );

  _FakeAuthCubit() : super(Authenticated(_user));

  @override
  UserModel? get currentUser => _user;

  @override
  bool get isGuest => false;

  @override
  bool get isLoggedIn => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
