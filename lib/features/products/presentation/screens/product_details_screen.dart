import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import 'package:lpco_llc/app/router/app_routes.dart';
import 'package:lpco_llc/core/network/api_contract.dart';
import 'package:lpco_llc/core/utils/formatters.dart';
import 'package:lpco_llc/core/utils/price_parser.dart';
import 'package:lpco_llc/core/widgets/app_network_image.dart';
import 'package:lpco_llc/core/widgets/brand_app_bar.dart';
import 'package:lpco_llc/core/widgets/glass.dart';
import 'package:lpco_llc/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:lpco_llc/features/cart/data/models/cart_item_model.dart';
import 'package:lpco_llc/features/cart/presentation/cubit/cart_cubit.dart';
import 'package:lpco_llc/features/cart/presentation/widgets/cart_currency_conflict_dialog.dart';
import 'package:lpco_llc/features/products/data/models/product_model.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';
import 'package:lpco_llc/features/products/presentation/cubit/product_cubit.dart';
import 'package:lpco_llc/features/products/presentation/utils/product_share_link.dart';
import 'package:lpco_llc/features/products/presentation/utils/product_description_formatter.dart';
import 'package:lpco_llc/features/products/presentation/utils/product_units_resolver.dart';
import 'package:lpco_llc/features/products/presentation/screens/product_image_viewer_screen.dart';

class ProductDetailsScreen extends StatefulWidget {
  final ProductModel product;

  const ProductDetailsScreen({super.key, required this.product});

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  final Map<String, String> _selectedAttributes = <String, String>{};
  final ProductRepository _productRepository = ProductRepository();
  final PageController _galleryPageController = PageController();
  late List<_UnitOption> _unitOptions;
  String? _selectedUnitType;
  String? _selectedColorSlug;
  String? _selectedColorName;
  int _quantity = 1;
  int _imageIndex = 0;
  late ProductModel _product;
  bool _isHydratingProduct = false;
  Object? _hydrationError;

  @override
  void initState() {
    super.initState();
    _product = widget.product;
    final user = context.read<AuthCubit>().currentUser;
    final currency = user?.currency ?? 'syp';
    final group = user?.group ?? '';
    _unitOptions = _buildUnits(widget.product, currency, group);
    _selectedUnitType = _unitOptions.length == 1
        ? _unitOptions.first.type
        : null;
    _hydrateProduct();
  }

  @override
  void dispose() {
    _galleryPageController.dispose();
    super.dispose();
  }

  Future<void> _refreshProduct() async {
    try {
      final isGuest = context.read<AuthCubit>().state is! Authenticated;
      await context.read<ProductCubit>().refresh(forceRemote: true);
      final refreshed = await _productRepository.getProductById(
        _product.id,
        guest: isGuest,
        forceRefresh: true,
      );
      if (!mounted) return;
      if (refreshed != null) {
        _applyHydratedProduct(refreshed);
        if (kDebugMode) {
          debugPrint('[PRODUCT_DETAILS] Product refreshed: id=${refreshed.id}');
        }
      }
    } catch (e) {
      if (mounted && kDebugMode) {
        debugPrint('[PRODUCT_DETAILS] Refresh failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final user = context.read<AuthCubit>().currentUser;
    final isGuest = context.read<AuthCubit>().state is! Authenticated;
    final selectedVariation = _resolveVariation(product);
    final currentUnit = _effectiveUnitOption;
    final unitPrice = currentUnit?.price ?? product.basePrice;
    final price = selectedVariation != null
        ? PriceParser.parse(selectedVariation.price, fallback: unitPrice)
        : unitPrice;
    final regularPrice = PriceParser.parse(product.regularPrice);
    final hasDiscount = regularPrice > price && price > 0;
    final systemBottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return BlocListener<CartCubit, CartState>(
      listenWhen: (previous, current) => current is CartCurrencyConflict,
      listener: (context, state) async {
        if (state is CartCurrencyConflict) {
          await showCartCurrencyConflictDialog(context, state);
        }
      },
      child: Scaffold(
        appBar: BrandAppBar(
          showBack: true,
          actions: [
            IconButton(
              icon: Icon(
                context.read<ProductCubit>().isSaved(product.id)
                    ? Icons.favorite
                    : Icons.favorite_border,
              ),
              onPressed: () {
                context.read<ProductCubit>().toggleSaved(product.id);
                setState(() {});
              },
            ),
            IconButton(
              icon: const Icon(Icons.share_outlined),
              onPressed: () {
                SharePlus.instance.share(
                  ShareParams(text: buildProductShareText(product)),
                );
              },
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () => _refreshProduct(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(14, 14, 14, 20 + systemBottomInset),
            children: [
              _gallery(product),
              if (_isHydratingProduct) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(minHeight: 2),
              ] else if (_hydrationError != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _hydrateProduct,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text(
                    '\u0625\u0639\u0627\u062f\u0629 \u062a\u062d\u062f\u064a\u062b \u0628\u064a\u0627\u0646\u0627\u062a \u0627\u0644\u0645\u0646\u062a\u062c',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _headerDetails(
                product: product,
                price: price,
                regularPrice: regularPrice,
                hasDiscount: hasDiscount,
                isGuest: isGuest,
                currency: user?.currency ?? 'syp',
                unitOptions: _unitOptions,
                selectedUnitType: _selectedUnitType,
                onUnitSelected: (type) =>
                    setState(() => _selectedUnitType = type),
              ),
              const SizedBox(height: 10),
              _colorSection(),
              const SizedBox(height: 10),
              _attributesSection(),
              const SizedBox(height: 10),
              _quantitySection(),
              const SizedBox(height: 10),
              _descriptionSection(product),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: FrostedGlassPanel(
            radius: 30,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isGuest ? 'السعر' : 'الإجمالي:',
                        style: TextStyle(
                          color: Color(0xFF6F7786),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        isGuest
                            ? 'سجل لعرض السعر'
                            : price > 0
                            ? PriceFormatter.format(
                                price * _quantity,
                                currencyCode: user?.currency ?? 'syp',
                              )
                            : '\u0627\u0644\u0633\u0639\u0631 \u063a\u064a\u0631 \u0645\u062a\u0627\u062d',
                        style: TextStyle(
                          color: GlassStyle.fireRed,
                          fontWeight: FontWeight.w900,
                          fontSize: isGuest ? 15 : 22,
                          height: isGuest ? 1.4 : 1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: isGuest
                        ? () => context.push(AppRoutePaths.login)
                        : _canAddToCart
                        ? _addToCart
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD31225),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFB9C1CD),
                      disabledForegroundColor: const Color(0xFFF4F7FB),
                    ),
                    child: Text(isGuest ? 'تسجيل الدخول' : 'أضف إلى السلة'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _gallery(ProductModel product) {
    final imageUrls = _resolveGalleryImageUrls(product);
    final activeImageIndex = _imageIndex >= imageUrls.length ? 0 : _imageIndex;
    if (imageUrls.isEmpty) {
      return Container(
        height: 280,
        decoration: GlassStyle.acrylicDecoration(radius: 24),
        alignment: Alignment.center,
        child: const Icon(Icons.image_not_supported, size: 48),
      );
    }

    return Column(
      children: [
        Container(
          height: 280,
          decoration: GlassStyle.acrylicDecoration(radius: 24),
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: PageView.builder(
                  key: ValueKey<int>(product.id),
                  controller: _galleryPageController,
                  itemCount: imageUrls.length,
                  onPageChanged: (value) => setState(() => _imageIndex = value),
                  itemBuilder: (context, index) {
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ProductImageViewerScreen(
                            imageUrls: imageUrls,
                            initialIndex: index,
                            productName: product.name,
                          ),
                        ),
                      ),
                      child: AppNetworkImage(
                        imageUrl: imageUrls[index],
                        fit: BoxFit.contain,
                        errorWidget: const Center(
                          child: Icon(Icons.image_not_supported),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (imageUrls.length > 1) ...[
                PositionedDirectional(
                  start: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _galleryNavigationButton(
                      icon: Directionality.of(context) == TextDirection.rtl
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      label: 'Previous image',
                      onPressed: () => _moveGalleryBy(-1, imageUrls.length),
                    ),
                  ),
                ),
                PositionedDirectional(
                  end: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _galleryNavigationButton(
                      icon: Directionality.of(context) == TextDirection.rtl
                          ? Icons.chevron_left_rounded
                          : Icons.chevron_right_rounded,
                      label: 'Next image',
                      onPressed: () => _moveGalleryBy(1, imageUrls.length),
                    ),
                  ),
                ),
              ],
              if (imageUrls.length > 1)
                Positioned(
                  bottom: 10,
                  child: Row(
                    children: List.generate(
                      imageUrls.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: activeImageIndex == index ? 18 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: activeImageIndex == index
                              ? GlassStyle.fireRed
                              : const Color(0xFFCCD2DC),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (imageUrls.length > 1) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: imageUrls.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final selected = activeImageIndex == index;
                return GestureDetector(
                  onTap: () {
                    _animateGalleryTo(index, imageUrls.length);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? GlassStyle.fireRed
                            : const Color(0xFFD9DFEA),
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: AppNetworkImage(
                        imageUrl: imageUrls[index],
                        fit: BoxFit.contain,
                        errorWidget: const Icon(Icons.image_not_supported),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _galleryNavigationButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.88),
              foregroundColor: const Color(0xFF1F2937),
              shape: const CircleBorder(),
              elevation: 2,
              shadowColor: const Color(0x33000000),
            ),
            icon: Icon(icon, size: 30),
          ),
        ),
      ),
    );
  }

  void _moveGalleryBy(int delta, int imageCount) {
    if (imageCount <= 1) {
      return;
    }
    final currentIndex = _imageIndex >= imageCount ? 0 : _imageIndex;
    _animateGalleryTo(currentIndex + delta, imageCount);
  }

  void _animateGalleryTo(int rawIndex, int imageCount) {
    if (imageCount <= 0) {
      return;
    }

    var targetIndex = rawIndex % imageCount;
    if (targetIndex < 0) {
      targetIndex += imageCount;
    }

    if (!_galleryPageController.hasClients) {
      setState(() => _imageIndex = targetIndex);
      return;
    }

    _galleryPageController.animateToPage(
      targetIndex,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  List<String> _resolveGalleryImageUrls(ProductModel product) {
    return _extractImageUrls(product);
  }

  List<String> _extractImageUrls(ProductModel product) {
    final urls = <String>[];
    for (final image in product.images) {
      final src = image.src.trim();
      if (src.isEmpty || urls.contains(src)) {
        continue;
      }
      urls.add(src);
    }
    if (urls.isEmpty && product.firstImage.trim().isNotEmpty) {
      urls.add(product.firstImage.trim());
    }
    return urls;
  }

  Future<void> _hydrateProduct() async {
    final authState = context.read<AuthCubit>().state;
    final isGuest = authState is! Authenticated;
    setState(() {
      _isHydratingProduct = true;
      _hydrationError = null;
    });
    try {
      final products = await _productRepository.getProductsByIds(
        <int>[_product.id],
        guest: isGuest,
        includeGallery: true,
        forceRefresh: true,
      );
      if (!mounted) return;
      if (products.isEmpty) throw StateError('Product not found');
      _applyHydratedProduct(products.first);
    } catch (error) {
      if (mounted) setState(() => _hydrationError = error);
    } finally {
      if (mounted) setState(() => _isHydratingProduct = false);
    }
  }

  void _applyHydratedProduct(ProductModel product) {
    final user = context.read<AuthCubit>().currentUser;
    final units = _buildUnits(
      product,
      user?.currency ?? 'syp',
      user?.group ?? '',
    );
    setState(() {
      _product = product;
      _unitOptions = units;
      if (_selectedUnitType != null &&
          !units.any((unit) => unit.type == _selectedUnitType)) {
        _selectedUnitType = units.length == 1 ? units.first.type : null;
      }
      final imageCount = _extractImageUrls(product).length;
      if (_imageIndex >= imageCount) _imageIndex = 0;
    });
  }

  Widget _headerDetails({
    required ProductModel product,
    required num price,
    required num regularPrice,
    required bool hasDiscount,
    required bool isGuest,
    required String currency,
    required List<_UnitOption> unitOptions,
    required String? selectedUnitType,
    required ValueChanged<String> onUnitSelected,
  }) {
    final shortDescriptionHtml = _shortDescriptionHtml(product);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: GlassStyle.acrylicDecoration(radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            product.name,
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 24,
              height: 1.2,
            ),
          ),
          if (shortDescriptionHtml.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              '\u0627\u0644\u0648\u0635\u0641 \u0627\u0644\u0645\u062e\u062a\u0635\u0631',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
            ),
            const SizedBox(height: 6),
            Directionality(
              textDirection: TextDirection.rtl,
              child: Html(
                data: shortDescriptionHtml,
                style: {
                  'body': Style(
                    direction: TextDirection.rtl,
                    textAlign: TextAlign.right,
                    color: const Color(0xFF4C5565),
                    fontWeight: FontWeight.w600,
                    fontSize: FontSize(14),
                    lineHeight: LineHeight.number(1.45),
                    margin: Margins.zero,
                    padding: HtmlPaddings.zero,
                  ),
                  'p': Style(margin: Margins.only(bottom: 6)),
                  'ul': Style(margin: Margins.only(bottom: 6)),
                  'li': Style(margin: Margins.only(bottom: 4)),
                },
              ),
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                product.inStock
                    ? Icons.check_circle_rounded
                    : Icons.remove_circle_rounded,
                size: 18,
                color: product.inStock
                    ? const Color(0xFF1B8E4B)
                    : const Color(0xFFD31225),
              ),
              const SizedBox(width: 6),
              Text(
                product.inStock ? 'متوفر في المخزون' : 'غير متوفر حالياً',
                style: TextStyle(
                  color: product.inStock
                      ? const Color(0xFF1B8E4B)
                      : const Color(0xFFD31225),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (unitOptions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              unitOptions.length > 1 ? 'اختر الوحدة' : 'الوحدة المتاحة',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: Color(0xFF374151),
              ),
            ),
            const SizedBox(height: 8),
            Column(
              children: unitOptions
                  .map((unit) {
                    final selected = unit.type == selectedUnitType;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onUnitSelected(unit.type),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration:
                              GlassStyle.acrylicDecoration(
                                radius: 14,
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.94)
                                    : Colors.white.withValues(alpha: 0.76),
                              ).copyWith(
                                border: Border.all(
                                  color: selected
                                      ? GlassStyle.fireRed
                                      : const Color(0xFFE1E6EE),
                                ),
                              ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                selected
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                color: selected
                                    ? GlassStyle.fireRed
                                    : const Color(0xFF8C95A4),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      unit.label,
                                      style: TextStyle(
                                        color: selected
                                            ? GlassStyle.fireRed
                                            : const Color(0xFF343A45),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isGuest
                                          ? 'سجل لعرض السعر'
                                          : PriceFormatter.format(
                                              unit.price,
                                              currencyCode: currency,
                                            ),
                                      style: TextStyle(
                                        color: isGuest
                                            ? const Color(0xFF7A8392)
                                            : const Color(0xFF111317),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (selected)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFE3E6),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'محدد',
                                    style: TextStyle(
                                      color: GlassStyle.fireRed,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  })
                  .toList(growable: false),
            ),
          ],
          const SizedBox(height: 16),
          if (isGuest)
            const Text(
              'سجل لعرض السعر',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            )
          else if (price > 0) ...[
            if (hasDiscount)
              Text(
                PriceFormatter.format(regularPrice, currencyCode: currency),
                style: const TextStyle(
                  color: Color(0xFF9198A6),
                  decoration: TextDecoration.lineThrough,
                  fontWeight: FontWeight.w700,
                ),
              ),
            Text(
              PriceFormatter.format(price, currencyCode: currency),
              style: const TextStyle(
                color: GlassStyle.fireRed,
                fontSize: 30,
                fontWeight: FontWeight.w900,
                height: 1,
              ),
            ),
          ] else
            const Text(
              '\u0627\u0644\u0633\u0639\u0631 \u063a\u064a\u0631 \u0645\u062a\u0627\u062d',
              style: TextStyle(
                color: Color(0xFF6F7786),
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            children: <Widget>[
              Text(
                'SKU: ${product.sku.isEmpty ? 'N/A' : product.sku}',
                style: const TextStyle(
                  color: Color(0xFF6F7786),
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_selectedUnitType != null)
                Text(
                  'الوحدة: ${_unitOptions.firstWhere((u) => u.type == _selectedUnitType).label}',
                  style: const TextStyle(
                    color: Color(0xFF6F7786),
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          if (!product.inStock) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE8EB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'غير متوفر حاليًا',
                style: TextStyle(
                  color: GlassStyle.fireRed,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _colorSection() {
    if (_product.colorOptions.isEmpty) return const SizedBox.shrink();

    return _section(
      title: 'اللون',
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: _product.colorOptions.map((color) {
          final selected = color.colorSlug == _selectedColorSlug;
          // Clean the hex, assuming it might have a '#' prefix or just be a word. We'll try to parse it.
          // If empty, map to a default grey.
          Color parsedColor = Colors.grey.shade300;
          if (color.colorHex.isNotEmpty) {
            final hexVal = color.colorHex.replaceAll('#', '');
            if (hexVal.length == 6 || hexVal.length == 8) {
              parsedColor = Color(int.parse('FF$hexVal', radix: 16));
            }
          }

          return TapScale(
            onTap: color.isInStock
                ? () {
                    setState(() {
                      _selectedColorSlug = color.colorSlug;
                      _selectedColorName = color.colorName;
                    });
                  }
                : null,
            child: Opacity(
              opacity: color.isInStock ? 1.0 : 0.4,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: parsedColor,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? GlassStyle.fireRed
                        : const Color(0xFFE1E6EE),
                    width: selected ? 2.5 : 1,
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: GlassStyle.fireRed.withValues(alpha: 0.3),
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        color: parsedColor.computeLuminance() > 0.5
                            ? Colors.black
                            : Colors.white,
                        size: 24,
                      )
                    : null,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _attributesSection() {
    if (_product.attributes.isEmpty) return const SizedBox.shrink();

    return _section(
      title: 'الخيارات',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final attribute in _product.attributes) ...[
            Text(
              '${attribute.name}${attribute.required ? ' *' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: attribute.options.map((option) {
                final selected =
                    _selectedAttributes[attribute.slug] == option ||
                    _selectedAttributes[attribute.name] == option;
                return ChoiceChip(
                  selected: selected,
                  showCheckmark: false,
                  backgroundColor: Colors.white.withValues(alpha: 0.68),
                  selectedColor: Colors.white.withValues(alpha: 0.92),
                  side: BorderSide(
                    color: selected
                        ? GlassStyle.fireRed
                        : const Color(0xFFE1E6EE),
                  ),
                  label: Text(
                    option,
                    style: TextStyle(
                      color: selected
                          ? GlassStyle.fireRed
                          : const Color(0xFF343A45),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onSelected: (_) {
                    setState(() {
                      _selectedAttributes[attribute.slug] = option;
                      _selectedAttributes[attribute.name] = option;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _quantitySection() {
    return _section(
      title: 'الكمية',
      child: Row(
        children: [
          _qtyButton(
            icon: Icons.remove_rounded,
            onTap: _quantity > 1 ? () => setState(() => _quantity--) : null,
          ),
          const SizedBox(width: 8),
          Tooltip(
            message:
                '\u062a\u0639\u062f\u064a\u0644 \u0627\u0644\u0643\u0645\u064a\u0629',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: const ValueKey<String>('product_details_quantity_button'),
                onTap: _editQuantity,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 52,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2F4F8),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$_quantity',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 20,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _qtyButton(
            icon: Icons.add_rounded,
            onTap: () => setState(() => _quantity++),
          ),
        ],
      ),
    );
  }

  Widget _descriptionSection(ProductModel product) {
    return _section(
      title: 'وصف المنتج',
      child: Text(
        product.description.isNotEmpty
            ? ProductDescriptionFormatter.toPlainText(product.description)
            : 'لا يوجد وصف متاح',
        style: const TextStyle(
          color: Color(0xFF4C5565),
          fontWeight: FontWeight.w700,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _section({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: GlassStyle.acrylicDecoration(radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _qtyButton({required IconData icon, required VoidCallback? onTap}) {
    return SizedBox(
      width: 40,
      height: 40,
      child: FilledButton.tonal(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Icon(icon),
      ),
    );
  }

  Future<void> _editQuantity() async {
    final unitLabel = _effectiveUnitOption?.label.trim();
    final quantity = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return _QuantityInputDialog(
          initialQuantity: _quantity,
          unitLabel: unitLabel == null || unitLabel.isEmpty ? null : unitLabel,
        );
      },
    );

    if (!mounted || quantity == null) {
      return;
    }

    setState(() => _quantity = quantity);
  }

  ProductVariation? _resolveVariation(ProductModel product) {
    if (product.variations.isEmpty || _selectedAttributes.isEmpty) {
      return null;
    }

    for (final variation in product.variations) {
      bool match = true;
      if (_selectedColorSlug != null &&
          variation.colorSlug != _selectedColorSlug) {
        match = false;
      }
      if (match && _selectedAttributes.isNotEmpty) {
        for (final entry in _selectedAttributes.entries) {
          final attrValue = variation.attributes[entry.key];
          if (attrValue == null) continue;
          if (attrValue.toString() != entry.value) {
            match = false;
            break;
          }
        }
      }
      if (match) return variation;
    }
    return null;
  }

  _UnitOption? get _selectedUnitOption {
    final selectedType = _selectedUnitType;
    if (selectedType == null) {
      return null;
    }
    for (final unit in _unitOptions) {
      if (unit.type == selectedType) {
        return unit;
      }
    }
    return null;
  }

  _UnitOption? get _effectiveUnitOption {
    return _selectedUnitOption ??
        (_unitOptions.length == 1 ? _unitOptions.first : null);
  }

  bool get _canAddToCart {
    if (!_product.inStock) return false;

    final selectedUnit = _effectiveUnitOption;
    if (selectedUnit == null || selectedUnit.price <= 0) return false;
    if (_product.colorOptions.isNotEmpty && _selectedColorSlug == null) {
      return false;
    }

    for (final attr in _product.attributes.where(
      (a) => a.required || a.variation,
    )) {
      final value =
          _selectedAttributes[attr.slug] ?? _selectedAttributes[attr.name];
      if (value == null || value.isEmpty) {
        return false;
      }
    }

    return true;
  }

  Future<void> _addToCart() async {
    final authState = context.read<AuthCubit>().state;
    if (authState is! Authenticated) {
      await context.push(AppRoutePaths.login);
      return;
    }

    final variation = _resolveVariation(_product);
    final unit = _effectiveUnitOption;
    if (unit == null) {
      return;
    }

    try {
      await context.read<CartCubit>().addToCart(
        CartItemModel(
          productId: _product.id,
          name: _product.name,
          price: unit.price.toString(),
          image: _product.firstImage,
          selectedVariants: Map<String, dynamic>.from(_selectedAttributes),
          quantity: _quantity,
          unitType: unit.type,
          unitLabel: unit.label,
          currency: authState.user.currency,
          piecesCount: unit.piecesCount,
          variationId: variation?.id,
          colorSlug: _selectedColorSlug ?? variation?.colorSlug,
          colorName: _selectedColorName ?? variation?.colorName,
        ),
      );

      if (!mounted || context.read<CartCubit>().state is CartCurrencyConflict) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تمت إضافة المنتج إلى السلة')),
      );
    } catch (e) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        e,
        fallback: 'تعذر إضافة المنتج إلى السلة حالياً. يرجى إعادة المحاولة.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    }
  }

  List<_UnitOption> _buildUnits(
    ProductModel product,
    String currencyCode,
    String userGroup,
  ) {
    final units =
        resolveProductUnits(
          product: product,
          currencyCode: currencyCode,
          userGroup: userGroup,
        ).map((unit) {
          return _UnitOption(
            type: unit.type,
            label: unit.label,
            price: unit.price,
            piecesCount: unit.piecesCount,
          );
        }).toList();

    units.sort((a, b) {
      final priorityCompare = _unitPriority(
        a.type,
      ).compareTo(_unitPriority(b.type));
      if (priorityCompare != 0) {
        return priorityCompare;
      }
      return a.label.compareTo(b.label);
    });

    if (units.isEmpty && product.basePrice > 0) {
      units.add(
        _UnitOption(
          type: 'piece',
          label: product.unitDisplayDefaultAr.trim().isNotEmpty
              ? product.unitDisplayDefaultAr.trim()
              : 'قطعة',
          price: product.basePrice,
          piecesCount: 1,
        ),
      );
    }

    return units;
  }

  int _unitPriority(String rawType) {
    final normalized = rawType.trim().toLowerCase();
    if (normalized == 'piece' ||
        normalized == 'unit' ||
        normalized == 'single') {
      return 0;
    }
    if (normalized == 'pack' ||
        normalized == 'package' ||
        normalized == 'box' ||
        normalized == 'carton' ||
        normalized == 'case') {
      return 1;
    }
    return 2;
  }

  String _shortDescriptionHtml(ProductModel product) {
    final raw = product.shortDescription.trim().isNotEmpty
        ? product.shortDescription
        : product.description;
    return raw.trim();
  }
}

class _QuantityInputDialog extends StatefulWidget {
  final int initialQuantity;
  final String? unitLabel;

  const _QuantityInputDialog({
    required this.initialQuantity,
    required this.unitLabel,
  });

  @override
  State<_QuantityInputDialog> createState() => _QuantityInputDialogState();
}

class _QuantityInputDialogState extends State<_QuantityInputDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialQuantity}');
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(
        '\u062a\u0639\u062f\u064a\u0644 \u0627\u0644\u0643\u0645\u064a\u0629',
      ),
      content: TextField(
        key: const ValueKey<String>('product_details_quantity_input'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        textInputAction: TextInputAction.done,
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.digitsOnly,
        ],
        decoration: InputDecoration(
          labelText: '\u0627\u0644\u0643\u0645\u064a\u0629',
          suffixText: widget.unitLabel,
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('\u0625\u0644\u063a\u0627\u0621'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('\u062a\u062d\u062f\u064a\u062b'),
        ),
      ],
    );
  }

  void _submit() {
    final parsed = _parseQuantityInput(_controller.text);
    if (parsed == null) {
      setState(() {
        _errorText =
            '\u0623\u062f\u062e\u0644 \u0643\u0645\u064a\u0629 \u0635\u062d\u064a\u062d\u0629';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  int? _parseQuantityInput(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null || parsed <= 0) {
      return null;
    }
    return parsed > 999999 ? 999999 : parsed;
  }
}

class _UnitOption {
  final String type;
  final String label;
  final num price;
  final int? piecesCount;

  const _UnitOption({
    required this.type,
    required this.label,
    required this.price,
    required this.piecesCount,
  });
}
