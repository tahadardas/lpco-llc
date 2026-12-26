import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:lpco_llc/app/router/app_routes.dart';
import 'package:lpco_llc/core/widgets/app_network_image.dart';
import 'package:lpco_llc/core/widgets/brand_app_bar.dart';
import 'package:lpco_llc/features/auth/data/models/user_model.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/services/data/models/service_content_model.dart';
import 'package:lpco_llc/features/services/data/models/service_page_model.dart';
import 'package:lpco_llc/features/services/data/repositories/services_repository.dart';
import 'package:lpco_llc/features/services/presentation/widgets/service_pdf_viewer.dart';
import 'package:lpco_llc/features/services/presentation/widgets/service_pdf_zoom_viewport.dart';

class ServicePageScreen extends StatefulWidget {
  final String serviceKey;
  final ServicePageModel? summary;
  final Future<ServicePageDetails>? initialPage;

  const ServicePageScreen({
    super.key,
    required this.serviceKey,
    this.summary,
    this.initialPage,
  });

  @override
  State<ServicePageScreen> createState() => _ServicePageScreenState();
}

class _ServicePageScreenState extends State<ServicePageScreen> {
  final ServicesRepository _repository = ServicesRepository();
  Future<ServicePageDetails>? _pageFuture;
  String? _pageUserScope;

  Future<ServicePageDetails> _pageFor(UserModel user) {
    final scope = user.id?.toString() ?? user.username;
    if (_pageFuture == null || _pageUserScope != scope) {
      _pageUserScope = scope;
      _pageFuture =
          widget.initialPage ??
          _repository.getPage(
            widget.serviceKey,
            pageId: widget.summary?.id ?? 0,
            detailUrl: widget.summary?.detailUrl ?? '',
          );
    }
    return _pageFuture!;
  }

  Future<void> _refresh() async {
    final future = _repository.getPage(
      widget.serviceKey,
      pageId: widget.summary?.id ?? 0,
      detailUrl: widget.summary?.detailUrl ?? '',
    );
    setState(() => _pageFuture = future);
    await future;
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        if (authState is AuthInitial || authState is AuthLoading) {
          return const Scaffold(
            backgroundColor: Color(0xFFF7F8FA),
            appBar: BrandAppBar(title: 'الخدمة', showBack: true),
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (authState is! Authenticated) {
          _pageFuture = null;
          _pageUserScope = null;
          return Scaffold(
            backgroundColor: const Color(0xFFF7F8FA),
            appBar: BrandAppBar(
              title: widget.summary?.title.trim().isNotEmpty == true
                  ? widget.summary!.title
                  : 'الخدمة',
              showBack: true,
              onBack: () => context.pop(),
            ),
            body: const _ServiceLoginRequiredView(),
          );
        }

        return FutureBuilder<ServicePageDetails>(
          future: _pageFor(authState.user),
          builder: (context, snapshot) {
            final title = snapshot.data?.title ?? widget.summary?.title ?? '';
            final details = snapshot.data;
            final showOffersEntrance =
                details != null &&
                details.key == 'offers' &&
                _hasPublishedOfferContent(details);
            final body = _buildBody(snapshot);
            final page = Scaffold(
              backgroundColor: const Color(0xFFF7F8FA),
              appBar: BrandAppBar(
                title: title.isEmpty ? 'الخدمة' : title,
                showBack: true,
                onBack: () => context.pop(),
              ),
              body: Directionality(
                textDirection: TextDirection.rtl,
                child: showOffersEntrance
                    ? _OfferContentReveal(child: body)
                    : body,
              ),
            );
            if (!showOffersEntrance) return page;
            return Stack(
              children: <Widget>[
                page,
                const Positioned.fill(child: _OfferCenterConfettiOverlay()),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildBody(AsyncSnapshot<ServicePageDetails> snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError || !snapshot.hasData) {
      return _ServicePageError(onRetry: _refresh);
    }
    return _ServicePageBody(
      page: snapshot.data!,
      repository: _repository,
      onRefresh: _refresh,
    );
  }
}

class _FeaturedOffersBadge extends StatelessWidget {
  const _FeaturedOffersBadge();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey<String>('featured_offers_badge'),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3C4),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFE9AC13)),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x33F4B400), blurRadius: 10, spreadRadius: 1),
        ],
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.auto_awesome_rounded,
              size: 17,
              color: Color(0xFFC88A00),
            ),
            SizedBox(width: 6),
            Text(
              'عروض مميزة',
              style: TextStyle(
                color: Color(0xFF8A5B00),
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfferContentReveal extends StatefulWidget {
  final Widget child;

  const _OfferContentReveal({required this.child});

  @override
  State<_OfferContentReveal> createState() => _OfferContentRevealState();
}

class _OfferContentRevealState extends State<_OfferContentReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..forward();
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = Tween<double>(begin: 0, end: 1).animate(curve);
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).animate(curve);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      key: const ValueKey<String>('offer_content_reveal'),
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}

class _OfferCenterConfettiOverlay extends StatefulWidget {
  const _OfferCenterConfettiOverlay();

  @override
  State<_OfferCenterConfettiOverlay> createState() =>
      _OfferCenterConfettiOverlayState();
}

class _OfferCenterConfettiOverlayState
    extends State<_OfferCenterConfettiOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3900),
    );
    _controller.forward().whenComplete(() {
      if (mounted) setState(() => _finished = true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return const SizedBox.shrink();
    return SizedBox.expand(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            key: const ValueKey<String>('offer_center_confetti_overlay'),
            animation: _controller,
            builder: (context, _) => CustomPaint(
              isComplex: true,
              willChange: true,
              painter: _OfferCenterConfettiPainter(_controller.value),
            ),
          ),
        ),
      ),
    );
  }
}

class _OfferCenterConfettiPainter extends CustomPainter {
  final double progress;

  const _OfferCenterConfettiPainter(this.progress);

  static const List<Color> _colors = <Color>[
    Color(0xFFD31225),
    Color(0xFFF04452),
    Color(0xFFFFC928),
    Color(0xFFE9AC13),
    Color(0xFF00A8E8),
    Color(0xFF29C7AC),
    Color(0xFF9B6BFF),
    Color(0xFFFF7A2F),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = progress.clamp(0.0, 1.0);
    final center = Offset(size.width / 2, size.height / 2);
    final globalOpacity = t < 0.025
        ? (t / 0.025).clamp(0.0, 1.0)
        : t < 0.70
        ? 1.0
        : ((1 - t) / 0.30).clamp(0.0, 1.0);
    final flash = (1 - (t / 0.22)).clamp(0.0, 1.0);
    if (flash > 0) {
      final flashRadius = 38 + (t * 150);
      canvas.drawCircle(
        center,
        flashRadius,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              Colors.white.withValues(alpha: 0.86 * flash),
              const Color(0xFFFFD75A).withValues(alpha: 0.52 * flash),
              const Color(0x00FFD75A),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: flashRadius)),
      );
    }

    final diagonal = math.sqrt(
      (size.width * size.width) + (size.height * size.height),
    );
    final expansion = 1 - math.pow(1 - t, 2.15).toDouble();
    for (var index = 0; index < 104; index++) {
      final angleSeed = _confettiSeed(index, 13.17);
      final speedSeed = _confettiSeed(index, 37.41);
      final sizeSeed = _confettiSeed(index, 61.83);
      final spinSeed = _confettiSeed(index, 91.27);
      final angle = (angleSeed * math.pi * 2) - (math.pi / 2);
      final direction = Offset(math.cos(angle), math.sin(angle));
      final travel = diagonal * (0.20 + (speedSeed * 0.50)) * expansion;
      final gravity = size.height * (0.10 + (sizeSeed * 0.30)) * t * t;
      final sway =
          math.sin((t * math.pi * 5) + (index * 0.73)) *
          (4 + (spinSeed * 15)) *
          t;
      final position = center + (direction * travel) + Offset(sway, gravity);
      final stripWidth = 4.5 + (sizeSeed * 4.5);
      final stripLength = 17 + (speedSeed * 21);
      final rotation =
          angle + (t * math.pi * (4 + (spinSeed * 11))) + (index * 0.19);
      final color = _colors[index % _colors.length].withValues(
        alpha: (0.86 + (sizeSeed * 0.14)) * globalOpacity,
      );

      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate(rotation);
      if (index % 6 == 0) {
        final previousTravel =
            diagonal *
            (0.22 + (speedSeed * 0.56)) *
            (1 - math.pow(1 - math.max(0, t - 0.025), 2.35).toDouble());
        final trailLength = math.max(5.0, travel - previousTravel + 8);
        canvas.drawLine(
          Offset(0, -trailLength),
          Offset.zero,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = math.max(1.0, stripWidth * 0.42)
            ..color = color.withValues(alpha: color.a * 0.42),
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: stripWidth,
            height: stripLength,
          ),
          const Radius.circular(1.5),
        ),
        Paint()..color = color,
      );
      canvas.drawLine(
        Offset(-stripWidth * 0.2, -stripLength * 0.35),
        Offset(-stripWidth * 0.2, stripLength * 0.35),
        Paint()
          ..strokeWidth = 0.7
          ..color = Colors.white.withValues(alpha: 0.34 * globalOpacity),
      );
      canvas.restore();
    }
  }

  static double _confettiSeed(int index, double salt) {
    final value = math.sin((index + 1) * salt) * 43758.5453;
    return value - value.floorToDouble();
  }

  @override
  bool shouldRepaint(covariant _OfferCenterConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _ServicePageBody extends StatelessWidget {
  final ServicePageDetails page;
  final ServicesRepository repository;
  final Future<void> Function() onRefresh;

  const _ServicePageBody({
    required this.page,
    required this.repository,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final content = page.content;
    final showOfferEffects = page.key == 'offers';
    final introHtml =
        showOfferEffects && _isStandaloneOffersWelcome(content.introHtml)
        ? ''
        : content.introHtml;
    final pdfs = content.assets.where((asset) => asset.isPdf).toList();
    final protectedImages = content.assets
        .where((asset) => asset.isImage && asset.isBinaryDelivery)
        .toList();
    final files = content.assets
        .where((asset) => !asset.isImage && !asset.isPdf)
        .toList();
    final pageHtml = pdfs.isEmpty
        ? content.html
        : _withoutPdfAnchors(content.html);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 36),
        children: <Widget>[
          if (page.highlightActive)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Align(
                alignment: Alignment.center,
                child: _FeaturedOffersBadge(),
              ),
            ),
          if (introHtml.isNotEmpty)
            _ContentSurface(
              child: _ServiceHtml(
                html: introHtml,
                assets: content.assets,
                centeredImages: page.layout == 'centered_media',
              ),
            ),
          if (introHtml.isNotEmpty &&
              (pageHtml.isNotEmpty ||
                  protectedImages.isNotEmpty ||
                  pdfs.isNotEmpty ||
                  content.cards.isNotEmpty))
            const SizedBox(height: 14),
          if (pageHtml.isNotEmpty)
            _ContentSurface(
              child: _ServiceHtml(
                html: pageHtml,
                assets: content.assets,
                centeredImages: page.layout == 'centered_media',
              ),
            ),
          if (pageHtml.isNotEmpty &&
              (protectedImages.isNotEmpty ||
                  pdfs.isNotEmpty ||
                  content.cards.isNotEmpty))
            const SizedBox(height: 14),
          for (var index = 0; index < protectedImages.length; index++) ...[
            _InlineServiceImage(
              key: ValueKey<String>(
                '${page.contentVersion}:${protectedImages[index].url}',
              ),
              asset: protectedImages[index],
              repository: repository,
            ),
            const SizedBox(height: 14),
          ],
          for (var index = 0; index < pdfs.length; index++) ...[
            _InlineServicePdf(
              key: ValueKey<String>(
                '${page.contentVersion}:${pdfs[index].url}',
              ),
              asset: pdfs[index],
              repository: repository,
            ),
            if (index != pdfs.length - 1 || content.cards.isNotEmpty)
              const SizedBox(height: 14),
          ],
          for (var index = 0; index < content.cards.length; index++) ...[
            _ServiceContentCardWidget(
              card: content.cards[index],
              assets: content.assets,
              centered: page.layout == 'centered_media',
              digitalPlatformLayout: page.key == 'digital-platform',
            ),
            if (index != content.cards.length - 1) const SizedBox(height: 12),
          ],
          if (files.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text(
              'الملفات المرفقة',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            for (final asset in files)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _AssetTile(asset: asset, repository: repository),
              ),
          ],
          if (content.form.enabled) ...[
            const SizedBox(height: 18),
            ServiceFeedbackFormView(form: content.form, repository: repository),
          ],
          if (pageHtml.isEmpty &&
              introHtml.isEmpty &&
              protectedImages.isEmpty &&
              pdfs.isEmpty &&
              content.cards.isEmpty &&
              files.isEmpty &&
              !content.form.enabled)
            const _EmptyServiceContent(),
        ],
      ),
    );
  }
}

bool _isStandaloneOffersWelcome(String html) {
  final plainText = _serviceHtmlPlainText(html);
  return plainText == 'مرحبا' || plainText == 'مرحباً';
}

bool _hasPublishedOfferContent(ServicePageDetails page) {
  if (page.key != 'offers') return false;
  final content = page.content;
  if (content.cards.isNotEmpty || content.assets.isNotEmpty) return true;
  if (_serviceHtmlPlainText(content.html).isNotEmpty) return true;
  return !_isStandaloneOffersWelcome(content.introHtml) &&
      _serviceHtmlPlainText(content.introHtml).isNotEmpty;
}

String _serviceHtmlPlainText(String html) {
  return html
      .replaceAll(RegExp(r'<[^>]*>', caseSensitive: false), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&#160;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _withoutPdfAnchors(String html) {
  var cleaned = html.replaceAll(
    RegExp(
      r'''<a\b[^>]*href\s*=\s*(["'])[^"']*\.pdf(?:\?[^"']*)?\1[^>]*>[\s\S]*?<\/a>''',
      caseSensitive: false,
    ),
    '',
  );
  cleaned = cleaned.replaceAll(
    RegExp(r'<p\b[^>]*>\s*<\/p>', caseSensitive: false),
    '',
  );
  return cleaned.trim();
}

class _InlineServiceImage extends StatefulWidget {
  final ServiceContentAsset asset;
  final ServicesRepository repository;

  const _InlineServiceImage({
    super.key,
    required this.asset,
    required this.repository,
  });

  @override
  State<_InlineServiceImage> createState() => _InlineServiceImageState();
}

class _InlineServiceImageState extends State<_InlineServiceImage> {
  late Future<ServiceAssetBytes> _assetFuture;

  @override
  void initState() {
    super.initState();
    _assetFuture = widget.repository.loadAsset(widget.asset);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ServiceAssetBytes>(
      future: _assetFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const _ContentSurface(
            child: SizedBox(
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _ContentSurface(
            child: Center(
              child: FilledButton.icon(
                onPressed: () => setState(
                  () =>
                      _assetFuture = widget.repository.loadAsset(widget.asset),
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة تحميل الصورة'),
              ),
            ),
          );
        }
        return _ContentSurface(
          child: Column(
            children: <Widget>[
              if (widget.asset.title.trim().isNotEmpty) ...<Widget>[
                Text(
                  widget.asset.title.trim(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: Image.memory(
                  snapshot.data!.bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  semanticLabel: widget.asset.title,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InlineServicePdf extends StatefulWidget {
  final ServiceContentAsset asset;
  final ServicesRepository repository;

  const _InlineServicePdf({
    super.key,
    required this.asset,
    required this.repository,
  });

  @override
  State<_InlineServicePdf> createState() => _InlineServicePdfState();
}

class _InlineServicePdfState extends State<_InlineServicePdf> {
  late Future<ServiceAssetBytes> _assetFuture;
  bool _downloading = false;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _assetFuture = widget.repository.loadAsset(widget.asset);
  }

  void _retry() {
    setState(() => _assetFuture = widget.repository.loadAsset(widget.asset));
  }

  Future<void> _download(ServiceAssetBytes data) async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final filename = data.filename.trim().isNotEmpty
          ? data.filename.trim()
          : '${widget.asset.title.trim().isEmpty ? 'service' : widget.asset.title.trim()}.pdf';
      final success = await Printing.sharePdf(
        bytes: data.bytes,
        filename: filename.toLowerCase().endsWith('.pdf')
            ? filename
            : '$filename.pdf',
      );
      if (!success && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذر تحميل ملف PDF.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذر تحميل ملف PDF.')));
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _print(ServiceAssetBytes data) async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      await Printing.layoutPdf(
        name: data.filename,
        onLayout: (_) async => data.bytes,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذرت طباعة ملف PDF على هذا الجهاز.')),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ServiceAssetBytes>(
      future: _assetFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const _ContentSurface(
            child: SizedBox(
              height: 240,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 44,
                      color: Color(0xFFD31225),
                    ),
                    SizedBox(height: 10),
                    Text('جارٍ تحميل ملف PDF...'),
                  ],
                ),
              ),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _ContentSurface(
            child: SizedBox(
              height: 220,
              child: Center(
                child: FilledButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة تحميل ملف PDF'),
                ),
              ),
            ),
          );
        }

        final data = snapshot.data!;
        final screen = MediaQuery.sizeOf(context);
        final viewerHeight = screen.height < 720
            ? 520.0
            : screen.height > 1120
            ? 860.0
            : screen.height * 0.74;
        final availableWidth = screen.width - 64;
        final pageWidth = availableWidth > 820
            ? 820.0
            : availableWidth < 240
            ? 240.0
            : availableWidth;

        return _ContentSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      widget.asset.title.trim().isEmpty
                          ? 'ملف PDF'
                          : widget.asset.title.trim(),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 128,
                        child: FilledButton.icon(
                          key: const ValueKey<String>(
                            'service_pdf_download_button',
                          ),
                          onPressed: _downloading
                              ? null
                              : () => _download(data),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          icon: _downloading
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 18),
                          label: const Text(
                            'تحميل PDF',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 128,
                        child: FilledButton.icon(
                          key: const ValueKey<String>(
                            'service_pdf_print_button',
                          ),
                          onPressed: _printing ? null : () => _print(data),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          icon: _printing
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.print_rounded, size: 18),
                          label: const Text(
                            'طباعة PDF',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ServicePdfZoomViewport(
                height: viewerHeight,
                child: ServicePdfViewer(
                  bytes: data.bytes,
                  filename: data.filename,
                  maxPageWidth: pageWidth,
                  onRetry: _retry,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'يمكنك التكبير والتصغير والتمرير داخل الملف.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ContentSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _ContentSurface({
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7E9ED)),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _ServiceHtml extends StatelessWidget {
  final String html;
  final List<ServiceContentAsset> assets;
  final bool centeredImages;

  const _ServiceHtml({
    required this.html,
    required this.assets,
    required this.centeredImages,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Html(
        data: html,
        onLinkTap: (url, attributes, element) => _openUrl(context, url),
        extensions: <HtmlExtension>[
          TagExtension(
            tagsToExtend: const <String>{'table'},
            builder: _buildTable,
          ),
          ImageExtension(
            handleAssetImages: false,
            handleDataImages: false,
            builder: (extensionContext) {
              final source = extensionContext.attributes['src'] ?? '';
              if (source.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: centeredImages ? 360 : 760,
                      maxHeight: centeredImages ? 420 : 520,
                    ),
                    child: AppNetworkImage(
                      imageUrl: source,
                      fit: BoxFit.contain,
                      width: double.infinity,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
        style: <String, Style>{
          'body': Style(
            direction: TextDirection.rtl,
            textAlign: TextAlign.right,
            color: const Color(0xFF29313D),
            fontSize: FontSize(15),
            lineHeight: LineHeight.number(1.7),
            margin: Margins.zero,
            padding: HtmlPaddings.zero,
          ),
          'p': Style(margin: Margins.only(bottom: 9)),
          'table': Style(
            width: Width.auto(),
            border: Border.all(color: const Color(0xFFD8DCE3)),
          ),
          'th': Style(
            backgroundColor: const Color(0xFFF4F5F7),
            padding: HtmlPaddings.all(8),
            fontWeight: FontWeight.w700,
          ),
          'td': Style(
            padding: HtmlPaddings.all(8),
            border: Border.all(color: const Color(0xFFE3E5E9)),
          ),
          'a': Style(
            color: const Color(0xFFD31225),
            textDecoration: TextDecoration.underline,
          ),
        },
      ),
    );
  }

  Widget _buildTable(ExtensionContext extensionContext) {
    final rows = extensionContext.element?.querySelectorAll('tr') ?? const [];
    final parsedRows = rows
        .map(
          (row) => row.children
              .where((cell) => cell.localName == 'th' || cell.localName == 'td')
              .map(
                (cell) =>
                    (text: cell.text.trim(), isHeader: cell.localName == 'th'),
              )
              .toList(growable: false),
        )
        .where((row) => row.isNotEmpty)
        .toList(growable: false);

    if (parsedRows.isEmpty) return const SizedBox.shrink();
    final columnCount = parsedRows
        .map((row) => row.length)
        .reduce((current, next) => current > next ? current : next);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final minimumWidth = columnCount * 120.0;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth > minimumWidth
                    ? constraints.maxWidth
                    : minimumWidth,
              ),
              child: Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder.all(color: const Color(0xFFD8DCE3)),
                children: parsedRows
                    .map(
                      (row) => TableRow(
                        children: List<Widget>.generate(columnCount, (index) {
                          if (index >= row.length) {
                            return const SizedBox(height: 42);
                          }
                          final cell = row[index];
                          return ColoredBox(
                            color: cell.isHeader
                                ? const Color(0xFFF4F5F7)
                                : Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Text(
                                cell.text,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: const Color(0xFF29313D),
                                  fontWeight: cell.isHeader
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openUrl(BuildContext context, String? rawUrl) async {
    final url = rawUrl?.trim() ?? '';
    if (url.isEmpty) return;
    for (final candidate in assets) {
      if (_sameUrl(candidate.url, url) && candidate.isPdf) return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(
      uri,
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
      webOnlyWindowName: kIsWeb ? '_blank' : null,
    );
  }
}

class _ServiceContentCardWidget extends StatelessWidget {
  final ServiceContentCard card;
  final List<ServiceContentAsset> assets;
  final bool centered;
  final bool digitalPlatformLayout;

  const _ServiceContentCardWidget({
    required this.card,
    required this.assets,
    required this.centered,
    required this.digitalPlatformLayout,
  });

  @override
  Widget build(BuildContext context) {
    final linksToInlinePdf = assets.any(
      (asset) => asset.isPdf && _sameUrl(asset.url, card.url),
    );
    return _ContentSurface(
      padding: digitalPlatformLayout
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
          : const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.stretch,
        children: <Widget>[
          if (digitalPlatformLayout)
            _DigitalPlatformBrandHeader(card: card)
          else ...[
            if (card.usesImageIcon)
              Align(
                alignment: centered ? Alignment.center : Alignment.centerRight,
                child: AppNetworkImage(
                  imageUrl: card.iconUrl,
                  width: 72,
                  height: 56,
                  fit: BoxFit.contain,
                  errorWidget: card.emoji.isEmpty
                      ? const Icon(Icons.image_not_supported_outlined, size: 30)
                      : Text(card.emoji, style: const TextStyle(fontSize: 30)),
                ),
              )
            else if (card.emoji.isNotEmpty)
              Text(
                card.emoji,
                textAlign: centered ? TextAlign.center : TextAlign.right,
                style: const TextStyle(fontSize: 30),
              ),
            if (card.title.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                card.title,
                textAlign: centered ? TextAlign.center : TextAlign.right,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
          if (card.descriptionHtml.isNotEmpty) ...[
            const SizedBox(height: 8),
            _ServiceHtml(
              html: card.descriptionHtml,
              assets: assets,
              centeredImages: centered,
            ),
          ],
          if (card.imageUrl.isNotEmpty) ...[
            const SizedBox(height: 12),
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: centered ? 360 : 760,
                  maxHeight: centered ? 420 : 520,
                ),
                child: AppNetworkImage(
                  imageUrl: card.imageUrl,
                  fit: BoxFit.contain,
                  width: double.infinity,
                ),
              ),
            ),
          ],
          if (card.url.isNotEmpty && !linksToInlinePdf) ...[
            const SizedBox(height: 12),
            Align(
              alignment: centered ? Alignment.center : Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => _openCardUrl(context),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('فتح الرابط'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openCardUrl(BuildContext context) async {
    for (final asset in assets) {
      if (_sameUrl(asset.url, card.url) && asset.isPdf) {
        return;
      }
    }
    final uri = Uri.tryParse(card.url);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(
      uri,
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
      webOnlyWindowName: kIsWeb ? '_blank' : null,
    );
  }
}

class _DigitalPlatformBrandHeader extends StatelessWidget {
  final ServiceContentCard card;

  const _DigitalPlatformBrandHeader({required this.card});

  @override
  Widget build(BuildContext context) {
    final hasLogo = card.usesImageIcon || card.emoji.isNotEmpty;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        key: const ValueKey<String>('digital_platform_brand_header'),
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (hasLogo) ...[
            SizedBox(
              width: 88,
              height: 68,
              child: ClipRect(
                child: card.usesImageIcon
                    ? AppNetworkImage(
                        imageUrl: card.iconUrl,
                        width: 88,
                        height: 68,
                        fit: BoxFit.contain,
                        errorWidget: card.emoji.isEmpty
                            ? const Icon(
                                Icons.image_not_supported_outlined,
                                size: 34,
                              )
                            : Text(
                                card.emoji,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 40),
                              ),
                      )
                    : Center(
                        child: Text(
                          card.emoji,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 40),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              card.title,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                height: 1.25,
                color: Color(0xFF17191D),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssetTile extends StatefulWidget {
  final ServiceContentAsset asset;
  final ServicesRepository repository;

  const _AssetTile({required this.asset, required this.repository});

  @override
  State<_AssetTile> createState() => _AssetTileState();
}

class _AssetTileState extends State<_AssetTile> {
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: ListTile(
        leading: Icon(
          asset.isPdf
              ? Icons.picture_as_pdf_rounded
              : Icons.attach_file_rounded,
          color: const Color(0xFFD31225),
        ),
        title: Text(
          asset.title.isEmpty ? 'ملف مرفق' : asset.title,
          textAlign: TextAlign.right,
        ),
        trailing: _loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.download_rounded),
        onTap: _loading ? null : _openOrDownload,
      ),
    );
  }

  Future<void> _openOrDownload() async {
    final asset = widget.asset;
    if (!asset.isBinaryDelivery) {
      final uri = Uri.tryParse(asset.url);
      if (uri != null && uri.hasScheme) {
        await launchUrl(
          uri,
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
          webOnlyWindowName: kIsWeb ? '_blank' : null,
        );
      }
      return;
    }
    setState(() => _loading = true);
    try {
      final data = await widget.repository.loadAsset(asset);
      final filename = data.filename.trim().isNotEmpty
          ? data.filename.trim()
          : asset.title.trim().isNotEmpty
          ? asset.title.trim()
          : 'service-file';
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[
            XFile.fromData(
              data.bytes,
              mimeType: data.mime.isNotEmpty ? data.mime : asset.mime,
              name: filename,
            ),
          ],
          fileNameOverrides: <String>[filename],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذر تحميل الملف.')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
}

class ServiceFeedbackFormView extends StatefulWidget {
  final ServiceFeedbackForm form;
  final ServicesRepository repository;

  const ServiceFeedbackFormView({
    super.key,
    required this.form,
    required this.repository,
  });

  @override
  State<ServiceFeedbackFormView> createState() =>
      _ServiceFeedbackFormViewState();
}

class _ServiceFeedbackFormViewState extends State<ServiceFeedbackFormView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final ImagePicker _imagePicker = ImagePicker();
  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};
  String _kind = '';
  bool _submitting = false;
  bool _pickingImage = false;
  int? _reference;
  ServiceFeedbackUpload? _attachment;
  String _attachmentError = '';

  @override
  void initState() {
    super.initState();
    for (final field in widget.form.fields) {
      _controllers[field.key] = TextEditingController();
    }
    if (widget.form.kinds.isNotEmpty) {
      _kind = widget.form.kinds.first.value;
    }
    if (widget.form.attachment.enabled &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      Future<void>.microtask(_restoreLostImage);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ContentSurface(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.form.intro.isNotEmpty)
              Text(
                widget.form.intro,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            if (widget.form.kinds.isNotEmpty) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: const InputDecoration(
                  labelText: 'نوع الطلب',
                  border: OutlineInputBorder(),
                ),
                items: widget.form.kinds
                    .map(
                      (kind) => DropdownMenuItem<String>(
                        value: kind.value,
                        child: Text(kind.label),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) => setState(() => _kind = value ?? ''),
              ),
            ],
            for (final field in widget.form.fields) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _controllers[field.key],
                maxLength: field.maxLength > 0 ? field.maxLength : null,
                maxLines: field.type == 'multiline' ? 5 : 1,
                keyboardType: field.type == 'phone'
                    ? TextInputType.phone
                    : TextInputType.text,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(
                  labelText: field.label,
                  alignLabelWithHint: field.type == 'multiline',
                  border: const OutlineInputBorder(),
                ),
                validator: field.required
                    ? (value) => value == null || value.trim().isEmpty
                          ? 'هذا الحقل مطلوب'
                          : null
                    : null,
              ),
            ],
            if (widget.form.attachment.enabled) ...[
              const SizedBox(height: 12),
              _buildAttachmentPicker(),
            ],
            if (widget.form.privacy.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                widget.form.privacy,
                textAlign: TextAlign.right,
                style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ],
            if (_reference != null) ...[
              const SizedBox(height: 12),
              Text(
                '${widget.form.successMessage} رقم المرجع: $_reference',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF15803D),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(widget.form.submitLabel),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _kind.isEmpty) return;
    setState(() {
      _submitting = true;
      _reference = null;
    });
    try {
      final reference = await widget.repository.submitFeedback(
        endpoint: widget.form.endpoint,
        kind: _kind,
        values: <String, String>{
          for (final entry in _controllers.entries)
            entry.key: entry.value.text.trim(),
        },
        attachment: _attachment,
        attachmentField: widget.form.attachment.field,
      );
      if (!mounted) return;
      setState(() => _reference = reference);
      for (final controller in _controllers.values) {
        controller.clear();
      }
      setState(() {
        _attachment = null;
        _attachmentError = '';
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر إرسال الطلب. حاول مرة أخرى.')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildAttachmentPicker() {
    final attachment = _attachment;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE1E4EA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          OutlinedButton.icon(
            onPressed: _pickingImage ? null : _chooseImageSource,
            icon: _pickingImage
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_photo_alternate_rounded),
            label: Text(attachment == null ? 'إرفاق صورة' : 'استبدال الصورة'),
          ),
          const SizedBox(height: 6),
          const Text(
            'اختياري — JPG أو PNG أو WebP، وبحجم لا يتجاوز 5 ميغابايت.',
            textAlign: TextAlign.right,
            style: TextStyle(color: Color(0xFF667085), fontSize: 12),
          ),
          if (_attachmentError.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _attachmentError,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Color(0xFFD31225),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (attachment != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: Image.memory(
                  attachment.bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const SizedBox(
                    height: 120,
                    child: Center(child: Text('تعذر عرض معاينة الصورة.')),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${attachment.filename} — ${_formatBytes(attachment.bytes.length)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Color(0xFF475467)),
            ),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: _submitting ? null : _removeAttachment,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('حذف الصورة'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFD31225),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _chooseImageSource() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('اختيار من معرض الصور'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('التقاط صورة بالكاميرا'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source != null) await _pickImage(source);
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_pickingImage) return;
    setState(() {
      _pickingImage = true;
      _attachmentError = '';
    });
    try {
      final file = await _imagePicker.pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 88,
      );
      if (file != null) await _acceptImage(file);
    } catch (_) {
      if (mounted) {
        setState(
          () => _attachmentError =
              'تعذر اختيار الصورة. تحقق من الصلاحيات وحاول مجدداً.',
        );
      }
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  Future<void> _restoreLostImage() async {
    try {
      final response = await _imagePicker.retrieveLostData();
      final files = response.files;
      if (files != null && files.isNotEmpty) await _acceptImage(files.first);
    } catch (_) {
      // The form remains usable when Android has no lost picker result.
    }
  }

  Future<void> _acceptImage(XFile file) async {
    final bytes = await file.readAsBytes();
    final maxBytes = widget.form.attachment.maxBytes > 0
        ? widget.form.attachment.maxBytes
        : 5 * 1024 * 1024;
    if (bytes.isEmpty || bytes.length > maxBytes) {
      if (mounted) {
        setState(() {
          _attachmentError =
              'حجم الصورة يجب ألا يتجاوز ${_formatBytes(maxBytes)}.';
          _attachment = null;
        });
      }
      return;
    }

    final mimeType = _imageMimeType(bytes);
    if (mimeType == null ||
        !widget.form.attachment.mimeTypes.contains(mimeType)) {
      if (mounted) {
        setState(() {
          _attachmentError = 'نوع الصورة غير مدعوم. استخدم JPG أو PNG أو WebP.';
          _attachment = null;
        });
      }
      return;
    }

    final extension = switch (mimeType) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => 'jpg',
    };
    final rawName = file.name.trim();
    final filename = rawName.isEmpty ? 'complaint-image.$extension' : rawName;
    if (!mounted) return;
    setState(() {
      _attachment = ServiceFeedbackUpload(
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
      );
      _attachmentError = '';
    });
  }

  void _removeAttachment() {
    setState(() {
      _attachment = null;
      _attachmentError = '';
    });
  }

  String? _imageMimeType(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return null;
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).ceil()} KB';
  }
}

class _ServicePageError extends StatelessWidget {
  final Future<void> Function() onRetry;

  const _ServicePageError({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.cloud_off_rounded, size: 52, color: Colors.grey),
            const SizedBox(height: 12),
            const Text(
              'تعذر تحميل محتوى الخدمة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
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

class _ServiceLoginRequiredView extends StatelessWidget {
  const _ServiceLoginRequiredView();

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

class _EmptyServiceContent extends StatelessWidget {
  const _EmptyServiceContent();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 80),
      child: Column(
        children: <Widget>[
          Icon(Icons.article_outlined, size: 52, color: Colors.grey),
          SizedBox(height: 12),
          Text('لا يوجد محتوى منشور حالياً.'),
        ],
      ),
    );
  }
}

bool _sameUrl(String first, String second) {
  return first.trim() == second.trim();
}
