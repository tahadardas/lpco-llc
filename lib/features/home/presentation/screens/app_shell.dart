import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:lpco_llc/app/router/app_routes.dart';
import 'package:lpco_llc/app/router/app_router.dart';
import 'package:lpco_llc/core/layout/shell_layout.dart';
import 'package:lpco_llc/core/theme/app_animations.dart';
import 'package:lpco_llc/core/theme/app_theme.dart';
import 'package:lpco_llc/core/utils/text_sanitizer.dart';
import 'package:lpco_llc/core/widgets/services_icon.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/cart/presentation/cubit/cart_cubit.dart';

class MainShellScreen extends StatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainShellScreen({super.key, required this.navigationShell});

  static final List<_ShellItemData> _items = <_ShellItemData>[
    _ShellItemData.branch(
      label: 'الرئيسية',
      englishLabel: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      branchIndex: 0,
    ),
    _ShellItemData.branch(
      label: 'التصنيفات',
      englishLabel: 'Categories',
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view,
      branchIndex: 1,
    ),
    _ShellItemData.branch(
      label: 'العلامات التجارية',
      englishLabel: 'Brands',
      icon: Icons.storefront_outlined,
      activeIcon: Icons.storefront,
      branchIndex: 2,
    ),
    _ShellItemData.branch(
      label: 'السلة',
      englishLabel: 'Cart',
      icon: Icons.shopping_bag_outlined,
      activeIcon: Icons.shopping_bag_rounded,
      branchIndex: 4,
      isCart: true,
    ),
    _ShellItemData.branch(
      label: 'مركز الخدمات',
      englishLabel: 'Service Center',
      isServices: true,
      branchIndex: 6,
    ),
    _ShellItemData.branch(
      label: 'حسابي',
      englishLabel: 'Account',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      branchIndex: 5,
    ),
  ];

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  DateTime? _lastExitAttemptAt;

  bool _isPrimaryPath(String path) {
    return path == AppRoutePaths.home ||
        path == AppRoutePaths.categories ||
        path == AppRoutePaths.catalog ||
        path == AppRoutePaths.brands ||
        path == AppRoutePaths.services ||
        path == AppRoutePaths.saved ||
        path == AppRoutePaths.cart ||
        path == AppRoutePaths.account;
  }

  GlobalKey<NavigatorState>? _currentBranchNavigatorKey(int branchIndex) {
    switch (branchIndex) {
      case 0:
        return AppRouter.homeBranchNavigatorKey;
      case 1:
        return AppRouter.catalogBranchNavigatorKey;
      case 2:
        return AppRouter.brandsBranchNavigatorKey;
      case 3:
        return AppRouter.favoritesBranchNavigatorKey;
      case 4:
        return AppRouter.cartBranchNavigatorKey;
      case 5:
        return AppRouter.profileBranchNavigatorKey;
      case 6:
        return AppRouter.servicesBranchNavigatorKey;
      default:
        return null;
    }
  }

  bool _isNestedInBranch(int branchIndex) {
    final key = _currentBranchNavigatorKey(branchIndex);
    return key?.currentState?.canPop() ?? false;
  }

  bool _shouldShowBottomNav(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;
    if (!_isPrimaryPath(path)) {
      return false;
    }
    return !_isNestedInBranch(widget.navigationShell.currentIndex);
  }

  int _resolveSelectedIndex(BuildContext context) {
    final uri = GoRouterState.of(context).uri;
    final path = uri.path;

    if (path == AppRoutePaths.home) return 0;
    if (path == AppRoutePaths.categories ||
        path == AppRoutePaths.categoriesCatalog ||
        path == AppRoutePaths.catalog) {
      return 1;
    }
    if (path == AppRoutePaths.brands || path == AppRoutePaths.brandsCatalog) {
      return 2;
    }
    if (path == AppRoutePaths.services) return 4;
    if (path == AppRoutePaths.cart) return 3;
    if (path == AppRoutePaths.account) return 5;

    return switch (widget.navigationShell.currentIndex) {
      0 => 0,
      1 => 1,
      2 => 2,
      3 => 1, // Favorites/Saved highlights Categories/Catalog
      4 => 3,
      5 => 5,
      6 => 4,
      _ => 0,
    };
  }

  Future<void> _handleSystemBack() async {
    final currentPath = GoRouterState.of(context).uri.path;
    final isHomeTab = currentPath == AppRoutePaths.home;

    // 1. If we can pop the internal branch navigator, do it
    final key = _currentBranchNavigatorKey(widget.navigationShell.currentIndex);
    if (key?.currentState?.canPop() ?? false) {
      key?.currentState?.pop();
      return;
    }

    // 2. If we are NOT on the Home tab root, navigate to Home tab root first
    if (!isHomeTab) {
      HapticFeedback.mediumImpact();
      widget.navigationShell.goBranch(0, initialLocation: true);
      return;
    }

    // 3. We are on the Home tab root. Handle double-back to exit.
    final now = DateTime.now();
    final shouldConfirmExit =
        _lastExitAttemptAt == null ||
        now.difference(_lastExitAttemptAt!) > const Duration(seconds: 2);

    if (shouldConfirmExit) {
      _lastExitAttemptAt = now;
      HapticFeedback.heavyImpact(); // Corrected from warningImpact
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.exit_to_app_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Text(
                  TextSanitizer.fix('اضغط مرة أخرى للخروج من التطبيق'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF2D3748),
            duration: const Duration(seconds: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            margin: const EdgeInsets.fromLTRB(
              20,
              0,
              20,
              100,
            ), // Elevated above nav
          ),
        );
      return;
    }

    // 4. Second press within time limit - actually exit
    if (!kIsWeb) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showBottomNav = _shouldShowBottomNav(context);
    final selectedIndex = _resolveSelectedIndex(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }
        _handleSystemBack();
      },
      child: Scaffold(
        body: widget.navigationShell,
        bottomNavigationBar: showBottomNav
            ? Padding(
                padding: EdgeInsets.fromLTRB(
                  ShellLayout.navHorizontalPadding,
                  ShellLayout.navTopPadding,
                  ShellLayout.navHorizontalPadding,
                  ShellLayout.navBottomInset(context),
                ),
                child: _FloatingShellNav(
                  items: MainShellScreen._items,
                  currentIndex: selectedIndex,
                  onTap: (item, index) {
                    HapticFeedback.selectionClick();
                    final branchIndex = item.branchIndex;
                    if (branchIndex == null) {
                      return;
                    }
                    if (branchIndex == 6 &&
                        context.read<AuthCubit>().state is! Authenticated) {
                      context.push(
                        AppRoutePaths.loginRedirect(AppRoutePaths.services),
                      );
                      return;
                    }
                    widget.navigationShell.goBranch(
                      branchIndex,
                      initialLocation:
                          branchIndex == widget.navigationShell.currentIndex,
                    );
                  },
                ),
              )
            : null,
      ),
    );
  }
}

class _FloatingShellNav extends StatelessWidget {
  final List<_ShellItemData> items;
  final int currentIndex;
  final void Function(_ShellItemData item, int index) onTap;

  const _FloatingShellNav({
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  int _cartCountOf(CartState state) {
    if (state is CartLoaded) {
      return state.totalCount;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: ShellLayout.navHeight,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surface
            : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE6EAF1)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x150B1524),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: List<Widget>.generate(items.length, (int index) {
          final item = items[index];
          if (item.isCart) {
            return Expanded(
              child: BlocBuilder<CartCubit, CartState>(
                buildWhen: (previous, current) =>
                    _cartCountOf(previous) != _cartCountOf(current),
                builder: (context, state) {
                  return _ShellNavItem(
                    data: item,
                    selected: currentIndex == index,
                    badgeCount: _cartCountOf(state),
                    onTap: () => onTap(item, index),
                  );
                },
              ),
            );
          }
          return Expanded(
            child: _ShellNavItem(
              data: item,
              selected: currentIndex == index,
              onTap: () => onTap(item, index),
            ),
          );
        }),
      ),
    );
  }
}

class _ShellNavItem extends StatelessWidget {
  final _ShellItemData data;
  final bool selected;
  final int? badgeCount;
  final VoidCallback onTap;

  const _ShellNavItem({
    required this.data,
    required this.selected,
    this.badgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = AppTheme.primaryColor;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final idleColor = dark
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : const Color(0xFF7C8695);
    final label = Directionality.of(context) == TextDirection.rtl
        ? data.label
        : data.englishLabel;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: AppAnimations.resolveDuration(context, AppAnimations.fast),
        curve: AppAnimations.smooth,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 2),
        decoration: BoxDecoration(
          color: selected
              ? (dark
                    ? activeColor.withValues(alpha: 0.16)
                    : const Color(0xFFFFEEF0))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                if (data.isServices)
                  ServicesIcon(
                    size: 21,
                    color: selected ? activeColor : idleColor,
                  )
                else
                  Icon(
                    selected ? data.activeIcon : data.icon,
                    size: 21,
                    color: selected ? activeColor : idleColor,
                  ),
                if (data.isCart)
                  PositionedDirectional(
                    top: -8,
                    end: -11,
                    child: _CartBadge(count: badgeCount ?? 0),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label.replaceAll(' ', '\n'),
                  semanticsLabel: label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                    color: selected ? activeColor : idleColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShellItemData {
  final String label;
  final String englishLabel;
  final IconData? icon;
  final IconData? activeIcon;
  final bool isServices;
  final int? branchIndex;
  final bool isCart;

  const _ShellItemData.branch({
    required this.label,
    required this.englishLabel,
    this.icon,
    this.activeIcon,
    this.isServices = false,
    required this.branchIndex,
    this.isCart = false,
  });
}

class _CartBadge extends StatelessWidget {
  final int count;

  const _CartBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final duration = AppAnimations.resolveDuration(context, AppAnimations.fast);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppAnimations.emphasized,
      switchOutCurve: AppAnimations.smoothIn,
      transitionBuilder: (Widget child, Animation<double> animation) {
        return ScaleTransition(
          scale: animation,
          child: FadeTransition(opacity: animation, child: child),
        );
      },
      child: count <= 0
          ? const SizedBox.shrink(key: ValueKey<String>('empty-badge'))
          : Container(
              key: ValueKey<int>(count),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor,
                borderRadius: BorderRadius.circular(999),
              ),
              alignment: Alignment.center,
              child: Text(
                count > 99 ? '99+' : '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
                textAlign: TextAlign.center,
              ),
            ),
    );
  }
}
