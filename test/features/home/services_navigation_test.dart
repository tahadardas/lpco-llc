import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lpco_llc/app/router/app_router.dart';
import 'package:lpco_llc/app/router/app_routes.dart';
import 'package:lpco_llc/core/widgets/services_icon.dart';
import 'package:lpco_llc/core/widgets/lpco_logo.dart';
import 'package:lpco_llc/core/theme/app_theme.dart';
import 'package:lpco_llc/features/home/presentation/screens/home_screen.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/cart/presentation/cubit/cart_cubit.dart';
import 'package:lpco_llc/features/home/presentation/screens/app_shell.dart';
import 'package:lpco_llc/features/services/data/models/service_page_model.dart';
import 'package:lpco_llc/features/services/presentation/screens/services_center_screen.dart';

class _Cart extends Cubit<CartState> implements CartCubit {
  _Cart() : super(const CartLoading());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends Cubit<AuthState> implements AuthCubit {
  _Auth() : super(const AuthInitial());
  void authenticate() => emit(Authenticated(_user()));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final rtl in [true, false]) {
    testWidgets(
      'Six destinations, guest return and service selection rtl=$rtl',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(rtl ? 320 : 1024, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var scans = 0;
        final auth = _Auth();
        final cart = _Cart();
        final shell = AppRouter.router.configuration.routes
            .whereType<StatefulShellRoute>()
            .single;
        final router = GoRouter(
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, state, nav) => MainShellScreen(navigationShell: nav),
              branches: [
                for (final branch in shell.branches)
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: (branch.routes.first as GoRoute).path,
                        builder: (context, state) =>
                            state.uri.path == AppRoutePaths.services
                            ? ServicesCenterScreen(
                                initialDirectory: Future.value(
                                  const ServiceDirectory(columns: 3, pages: []),
                                ),
                              )
                            : state.uri.path == AppRoutePaths.home
                            ? TickerMode(
                                enabled: false,
                                child: Scaffold(
                                  appBar: homeAppBar(
                                    context,
                                    onScan: () => scans++,
                                    notifications: const Icon(
                                      Icons.notifications_active_rounded,
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
              ],
            ),
            GoRoute(
              path: AppRoutePaths.login,
              builder: (_, state) => const Text('login'),
            ),
          ],
        );
        addTearDown(router.dispose);
        addTearDown(auth.close);
        addTearDown(cart.close);
        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<AuthCubit>.value(value: auth),
              BlocProvider<CartCubit>.value(value: cart),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              theme: rtl ? ThemeData.light() : ThemeData.dark(),
              builder: (_, child) => Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final labels = rtl
            ? [
                'الرئيسية',
                'التصنيفات',
                'العلامات\nالتجارية',
                'السلة',
                'مركز\nالخدمات',
                'حسابي',
              ]
            : [
                'Home',
                'Categories',
                'Brands',
                'Cart',
                'Service\nCenter',
                'Account',
              ];
        final paths = [
          '/',
          '/categories',
          '/brands',
          '/cart',
          '/services',
          '/account',
        ];
        for (var i = 1; i < labels.length; i++) {
          final a = tester.getCenter(find.text(labels[i - 1])).dx;
          final b = tester.getCenter(find.text(labels[i])).dx;
          expect(rtl ? a > b : b > a, isTrue);
        }
        await tester.tap(find.text(labels[4]));
        await tester.pumpAndSettle();
        final login = router.routerDelegate.currentConfiguration.last;
        expect(find.text('login'), findsOneWidget);
        expect(login.matchedLocation, AppRoutePaths.login);
        final target = GoRouterState.of(
          tester.element(find.text('login')),
        ).uri.queryParameters['redirect'];
        expect(target, AppRoutePaths.services);
        auth.authenticate();
        router.go(target!);
        await tester.pumpAndSettle();
        expect(find.byType(ServicesCenterScreen), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is ServicesIcon && w.color == AppTheme.primaryColor,
          ),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutePaths.home,
        );
        for (final width in [320.0, 375.0, 430.0, 768.0, 1024.0]) {
          tester.view.physicalSize = Size(width, 780);
          await tester.pumpAndSettle();
          router.go(AppRoutePaths.home);
          await tester.pumpAndSettle();
          final top = find.byTooltip(labels[4].replaceAll('\n', ' '));
          final scan = find.byIcon(Icons.qr_code_scanner_rounded);
          final logo = tester.getCenter(find.byType(LpcoLogo));
          final menu = tester.getCenter(find.byIcon(Icons.menu_rounded));
          expect(menu.dx, greaterThan(width - 52));
          expect(menu.dx - logo.dx, closeTo(61, 6));
          expect(
            tester.getRect(find.byType(LpcoLogo)).left,
            greaterThan(tester.getRect(top).right),
          );
          final icon = tester.widget<ServicesIcon>(
            find.descendant(of: top, matching: find.byType(ServicesIcon)),
          );
          expect(icon.color, IconTheme.of(tester.element(scan)).color);
          expect(find.byType(ServicesIcon), findsNWidgets(2));
          final delta = tester.getCenter(top).dx - tester.getCenter(scan).dx;
          expect(delta, greaterThanOrEqualTo(28));
          final before = scans;
          await tester.tap(scan);
          expect(scans, before + 1);
          await tester.tap(top);
          await tester.pumpAndSettle();
          expect(find.byType(ServicesCenterScreen), findsOneWidget);
          expect(router.canPop(), isFalse);
          for (final index in [4, 3, 4, 5, 0, 1, 2]) {
            await tester.tap(find.text(labels[index]));
            await tester.pumpAndSettle();
            expect(
              router.routerDelegate.currentConfiguration.uri.path,
              paths[index],
            );
            if (index == 3) {
              expect(find.byIcon(Icons.shopping_bag_rounded), findsOneWidget);
            }
            if (index == 4) {
              expect(
                find.byWidgetPredicate(
                  (w) => w is ServicesIcon && w.color == AppTheme.primaryColor,
                ),
                findsOneWidget,
              );
            }
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  }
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
