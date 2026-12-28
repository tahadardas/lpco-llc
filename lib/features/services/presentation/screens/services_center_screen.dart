import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:lpco_llc/app/router/app_routes.dart';
import 'package:lpco_llc/core/widgets/app_network_image.dart';
import 'package:lpco_llc/core/widgets/brand_app_bar.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/services/data/models/service_page_model.dart';
import 'package:lpco_llc/features/services/data/repositories/services_repository.dart';
import 'service_title.dart';

String _balancedServiceTitle(String value) {
  final normalized = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  final words = normalized
      .split(' ')
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  if (words.length < 2) return normalized;

  var splitAt = 1;
  var smallestDifference = 1 << 30;
  for (var index = 1; index < words.length; index++) {
    final firstLength = words.take(index).join(' ').runes.length;
    final secondLength = words.skip(index).join(' ').runes.length;
    final difference = (firstLength - secondLength).abs();
    if (difference < smallestDifference) {
      smallestDifference = difference;
      splitAt = index;
    }
  }

  return '${words.take(splitAt).join(' ')}\n${words.skip(splitAt).join(' ')}';
}

class ServicesCenterScreen extends StatefulWidget {
  final Future<ServiceDirectory>? initialDirectory;

  const ServicesCenterScreen({super.key, this.initialDirectory});

  @override
  State<ServicesCenterScreen> createState() => _ServicesCenterScreenState();
}

class _ServicesCenterScreenState extends State<ServicesCenterScreen> {
  final ServicesRepository _repository = ServicesRepository();
  Future<ServiceDirectory>? _directoryFuture;
  String? _directoryUserScope;

  Future<ServiceDirectory> _directoryFor(UserModel user) {
    final scope = user.id?.toString() ?? user.username;
    if (_directoryFuture == null || _directoryUserScope != scope) {
      _directoryUserScope = scope;
      _directoryFuture = widget.initialDirectory ?? _repository.getDirectory();
    }
    return _directoryFuture!;
  }

  Future<void> _refresh() async {
    final future = _repository.getDirectory();
    setState(() => _directoryFuture = future);
    await future;
  }

  void _openService(ServicePageModel page) {
    context.push(AppRoutePaths.serviceDetails(page.key), extra: page);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),
      appBar: const BrandAppBar(title: 'مركز الخدمات', showBack: true),
      body: BlocBuilder<AuthCubit, AuthState>(
        builder: (context, authState) {
          if (authState is AuthInitial || authState is AuthLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (authState is! Authenticated) {
            _directoryFuture = null;
            _directoryUserScope = null;
            return const _ServicesLoginRequiredView();
          }

          return FutureBuilder<ServiceDirectory>(
            future: _directoryFor(authState.user),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError || !snapshot.hasData) {
                return _ServicesErrorView(onRetry: _refresh);
              }

              return _ServicesGrid(
                directory: snapshot.data!,
                commercialName: authState.user.companyName.trim(),
                onRefresh: _refresh,
                onOpen: _openService,
              );
            },
          );
        },
      ),
    );
  }
}

class _ServicesGrid extends StatelessWidget {
  final ServiceDirectory directory;
  final String commercialName;
  final Future<void> Function() onRefresh;
  final ValueChanged<ServicePageModel> onOpen;

  const _ServicesGrid({
    required this.directory,
    required this.commercialName,
    required this.onRefresh,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 420;
        final cardHeight = width >= 900
            ? 148.0
            : width >= 600
            ? 144.0
            : compact
            ? 128.0
            : 134.0;
        final spacing = compact ? 8.0 : 14.0;
        final titleSize = width >= 900
            ? 14.5
            : width >= 600
            ? 13.5
            : compact
            ? 11.5
            : 12.5;

        return RefreshIndicator(
          onRefresh: onRefresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 10),
                sliver: SliverToBoxAdapter(
                  child: _ServicesWelcome(commercialName: commercialName),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final page = directory.pages[index];
                    return _ServiceCard(
                      page: page,
                      titleSize: titleSize,
                      onTap: () => onOpen(page),
                    );
                  }, childCount: directory.pages.length),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: spacing,
                    mainAxisSpacing: spacing,
                    mainAxisExtent: cardHeight,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ServiceCard extends StatefulWidget {
  final ServicePageModel page;
  final double titleSize;
  final VoidCallback onTap;

  const _ServiceCard({
    required this.page,
    required this.titleSize,
    required this.onTap,
  });

  @override
  State<_ServiceCard> createState() => _ServiceCardState();
}

class _ServiceCardState extends State<_ServiceCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _highlightController;

  @override
  void initState() {
    super.initState();
    _highlightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    _syncHighlightAnimation();
  }

  @override
  void didUpdateWidget(covariant _ServiceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.offerEffectsActive != widget.page.offerEffectsActive) {
      _syncHighlightAnimation();
    }
  }

  void _syncHighlightAnimation() {
    if (widget.page.offerEffectsActive) {
      _highlightController.repeat();
    } else {
      _highlightController.stop();
      _highlightController.value = 0;
    }
  }

  @override
  void dispose() {
    _highlightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = _buildCard();
    if (!widget.page.offerEffectsActive) return card;

    return AnimatedBuilder(
      animation: _highlightController,
      builder: (context, child) {
        final phase = _highlightController.value;
        final pulse = (math.sin(phase * math.pi * 2) + 1) / 2;
        final sparkle = (math.sin((phase + 0.18) * math.pi * 4) + 1) / 2;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Color.lerp(
                        const Color(0x20F5B800),
                        const Color(0x55F2C94C),
                        pulse,
                      )!,
                      blurRadius: 9 + (pulse * 8),
                      spreadRadius: 0.5 + (pulse * 1.5),
                    ),
                  ],
                ),
              ),
            ),
            child!,
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Align(
                    alignment: Alignment(-1.6 + (phase * 3.2), 0),
                    child: Container(
                      width: 22,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[
                            Colors.transparent,
                            Color(0x66FFF4C2),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 7,
              right: 7,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: <Color>[Color(0xFFFFD86F), Color(0xFFF6B91B)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(color: Color(0x26A16207), blurRadius: 5),
                  ],
                ),
                child: Text(
                  widget.page.highlightLabel.isEmpty
                      ? 'عرض جديد'
                      : widget.page.highlightLabel,
                  style: const TextStyle(
                    color: Color(0xFF5F3900),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 7,
              top: 8,
              child: Opacity(
                opacity: 0.45 + (sparkle * 0.55),
                child: Transform.scale(
                  scale: 0.75 + (sparkle * 0.35),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    size: 17,
                    color: Color(0xFFF4B400),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: Opacity(
                opacity: 0.35 + ((1 - sparkle) * 0.55),
                child: Transform.scale(
                  scale: 0.7 + ((1 - sparkle) * 0.3),
                  child: const Icon(
                    Icons.star_rounded,
                    size: 14,
                    color: Color(0xFFFFC83D),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: card,
    );
  }

  Widget _buildCard() {
    final page = widget.page;
    final serviceTitle = serviceDisplayTitle(page.title);
    final displayTitle = _balancedServiceTitle(serviceTitle);
    return Semantics(
      button: true,
      label: page.offerEffectsActive
          ? '${serviceTitle}، ${page.highlightLabel.isEmpty ? 'عرض جديد' : page.highlightLabel}'
          : serviceTitle,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE8E9ED)),
        ),
        elevation: 1,
        shadowColor: const Color(0x12172033),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          hoverColor: const Color(0x0AB51D32),
          splashColor: const Color(0x14B51D32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  constraints: const BoxConstraints(
                    minWidth: 46,
                    minHeight: 42,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF1F2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: page.usesImageIcon
                      ? AppNetworkImage(
                          imageUrl: page.iconUrl,
                          width: 48,
                          height: 42,
                          fit: BoxFit.contain,
                          placeholder: const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          errorWidget: Text(
                            page.emoji.isEmpty ? '•' : page.emoji,
                            style: const TextStyle(fontSize: 27, height: 1.2),
                          ),
                        )
                      : Text(
                          page.emoji.isEmpty ? '•' : page.emoji,
                          style: const TextStyle(fontSize: 27, height: 1.2),
                        ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(
                      displayTitle,
                      maxLines: 2,
                      textHeightBehavior: const TextHeightBehavior(
                        applyHeightToFirstAscent: false,
                        applyHeightToLastDescent: false,
                      ),
                      softWrap: true,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFF222936),
                        fontSize: widget.titleSize,
                        height: displayTitle.contains('\n') ? 1.5 : 1.3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServicesWelcome extends StatelessWidget {
  final String commercialName;

  const _ServicesWelcome({required this.commercialName});

  @override
  Widget build(BuildContext context) {
    final greeting = commercialName.isEmpty
        ? 'مرحباً بكم'
        : 'مرحباً بكم، $commercialName';
    return Column(
      children: <Widget>[
        Text(
          greeting,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF30343B),
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'يسعدنا تقديم الخدمات التي تلبي احتياجاتكم',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xFF30343B),
            fontSize: 15,
            height: 1.6,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ServicesLoginRequiredView extends StatelessWidget {
  const _ServicesLoginRequiredView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE8E9ED)),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x10172033),
                blurRadius: 22,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.lock_person_rounded,
                size: 54,
                color: Color(0xFFD31225),
              ),
              const SizedBox(height: 16),
              const Text(
                'يرجى تسجيل الدخول للاستفادة من خدماتنا الإلكترونية',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF222936),
                  fontSize: 18,
                  height: 1.6,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => context.push(
                    AppRoutePaths.loginRedirect(AppRoutePaths.services),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('تسجيل الدخول'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServicesErrorView extends StatelessWidget {
  final Future<void> Function() onRetry;

  const _ServicesErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.cloud_off_rounded, size: 52, color: Colors.grey),
            const SizedBox(height: 14),
            const Text(
              'تعذر تحميل مركز الخدمات.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
