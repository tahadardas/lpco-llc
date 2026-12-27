import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lpco_llc/core/network/api_contract.dart';
import 'package:lpco_llc/core/navigation/app_back_navigation.dart';
import 'package:lpco_llc/core/widgets/brand_app_bar.dart';
import 'package:lpco_llc/core/widgets/app_network_image.dart';
import 'package:lpco_llc/features/admin/data/models/admin_models.dart';
import 'package:lpco_llc/features/admin/data/repositories/admin_repository.dart';
import 'package:lpco_llc/features/admin/presentation/widgets/admin_module_widgets.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';
import 'package:lpco_llc/features/products/presentation/cubit/product_cubit.dart';

String _orderingErrorMessage(Object error, String fallback) {
  if (error is DioException) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return 'انتهت مهلة الاتصال ولم يتأكد حفظ الترتيب. احتفظ بالتعديلات وتحقق من الاتصال قبل إعادة المحاولة.';
    }
    if (error.type == DioExceptionType.connectionError) {
      return 'تعذر الاتصال بالخادم ولم يتأكد حفظ الترتيب. حاول مجدداً بعد عودة الاتصال.';
    }
  }
  return ApiContract.safeMessageFromException(error, fallback: fallback);
}

class AdminHomeBannerScreen extends StatefulWidget {
  const AdminHomeBannerScreen({super.key});

  @override
  State<AdminHomeBannerScreen> createState() => _AdminHomeBannerScreenState();
}

class _AdminHomeBannerScreenState extends State<AdminHomeBannerScreen> {
  final AdminRepository _repository = AdminRepository();
  late Future<AdminHomeBannersModel> _future;

  List<AdminHomeBannerItemModel> _banners = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<AdminHomeBannersModel> _load() async {
    final model = await _repository.fetchHomeBanners();
    setState(() {
      _banners = List.from(model.items);
      _banners.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    });
    return model;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      // Re-assign sortOrder based on list position
      final updatedList = <AdminHomeBannerItemModel>[];
      for (int i = 0; i < _banners.length; i++) {
        final b = _banners[i];
        updatedList.add(
          AdminHomeBannerItemModel(
            id: b.id,
            enabled: b.enabled,
            imageId: b.imageId,
            imageUrl: b.imageUrl,
            title: b.title,
            subtitle: b.subtitle,
            buttonLabel: b.buttonLabel,
            buttonLink: b.buttonLink,
            actionType: b.actionType,
            actionValue: b.actionValue,
            sortOrder: i,
            startsAt: b.startsAt,
            endsAt: b.endsAt,
            productIds: b.productIds,
            updatedAt: b.updatedAt,
            showTitle: b.showTitle,
            showSubtitle: b.showSubtitle,
            showButton: b.showButton,
            contentAlignment: b.contentAlignment,
            contentVerticalAlignment: b.contentVerticalAlignment,
            imageFit: b.imageFit,
            overlayOpacity: b.overlayOpacity,
            titleColor: b.titleColor,
            subtitleColor: b.subtitleColor,
            buttonBackgroundColor: b.buttonBackgroundColor,
            buttonTextColor: b.buttonTextColor,
          ),
        );
      }

      final saved = await _repository.updateHomeBanners(
        AdminHomeBannersModel(items: updatedList, updatedAt: '', revision: ''),
      );
      if (kDebugMode) {
        debugPrint(
          '[BANNER_ADMIN_SAVE] sent payload ${jsonEncode(updatedList.map((item) => item.toJson()).toList())}',
        );
        debugPrint(
          '[BANNER_ADMIN_SAVE] persisted payload ${jsonEncode(saved.toJson())}',
        );
      }
      final persisted = await _repository.fetchHomeBanners();
      Map<String, dynamic> comparableBanner(AdminHomeBannerItemModel item) {
        final json = item.toJson()..remove('updated_at');
        if ('${json['starts_at'] ?? ''}'.isEmpty) json.remove('starts_at');
        if ('${json['ends_at'] ?? ''}'.isEmpty) json.remove('ends_at');
        return json;
      }

      final expectedJson = updatedList
          .map(comparableBanner)
          .toList(growable: false);
      final persistedJson = persisted.items
          .map(comparableBanner)
          .toList(growable: false);
      if (jsonEncode(expectedJson) != jsonEncode(persistedJson) ||
          saved.revision.isEmpty ||
          persisted.revision != saved.revision) {
        if (kDebugMode) {
          debugPrint('[BANNER_ADMIN_VERIFY] failure');
        }
        throw const FormatException('Banner persistence verification failed');
      }
      if (kDebugMode) {
        debugPrint('[BANNER_ADMIN_VERIFY] success');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تم حفظ البانرات بنجاح.')));
      setState(() {
        _banners = persisted.items;
      });
    } catch (error) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        error,
        fallback: 'تعذر حفظ البانرات حالياً. يرجى إعادة المحاولة.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _addBanner() {
    setState(() {
      _banners.insert(
        0,
        AdminHomeBannerItemModel(
          id: 'new_${DateTime.now().millisecondsSinceEpoch}',
          enabled: true,
          imageId: 0,
          imageUrl: '',
          title: 'بانر جديد',
          subtitle: '',
          buttonLabel: 'تسوق الآن',
          actionType: AdminBannerActionType.none,
          buttonLink: '',
          actionValue: '',
          sortOrder: 0,
          productIds: const [],
          updatedAt: '',
        ),
      );
    });
  }

  void _deleteBanner(int index) {
    setState(() {
      _banners.removeAt(index);
    });
  }

  Future<void> _editBanner(int index) async {
    final banner = _banners[index];
    final result = await showDialog<AdminHomeBannerItemModel>(
      context: context,
      builder: (context) => _AdminBannerEditDialog(banner: banner),
    );
    if (result != null) {
      setState(() {
        _banners[index] = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminModuleScaffold(
      title: 'بانرات الرئيسية',
      floatingActionButton: FloatingActionButton(
        onPressed: _addBanner,
        tooltip: 'إضافة بانر',
        child: const Icon(Icons.add_rounded),
      ),
      body: FutureBuilder<AdminHomeBannersModel>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final safeMessage = ApiContract.safeMessageFromException(
              snapshot.error ?? const FormatException('unknown'),
              fallback: 'تعذر تحميل البانرات. يرجى إعادة المحاولة.',
            );
            return AdminScreenError(
              message: safeMessage,
              onRetry: () => setState(() => _future = _load()),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 92, 16, 24),
            children: <Widget>[
              AdminSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'ترتيب البانرات',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'يمكنك تغيير ترتيب البانرات عبر السحب والإفلات، وإيقاف أو تفعيل البانر عبر مفتاح التفعيل.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
                    if (_banners.isEmpty)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24.0),
                          child: Text('لا توجد بانرات حالياً.'),
                        ),
                      )
                    else
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _banners.length,
                        onReorderItem: (oldIndex, newIndex) {
                          setState(() {
                            final item = _banners.removeAt(oldIndex);
                            _banners.insert(newIndex, item);
                          });
                        },
                        itemBuilder: (context, index) {
                          final banner = _banners[index];
                          return Card(
                            key: ValueKey(banner.id),
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(Icons.drag_handle_rounded),
                              title: Text(
                                banner.title.isNotEmpty
                                    ? banner.title
                                    : 'بدون عنوان',
                              ),
                              subtitle: Text(
                                banner.enabled ? 'مُفعل' : 'مُعطل',
                                style: TextStyle(
                                  color: banner.enabled
                                      ? Colors.green
                                      : Colors.red,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                      Icons.edit_rounded,
                                      color: Colors.blue,
                                    ),
                                    onPressed: () => _editBanner(index),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete_rounded,
                                      color: Colors.red,
                                    ),
                                    onPressed: () => _deleteBanner(index),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.save_rounded),
                        label: Text(
                          _saving ? 'جارٍ الحفظ...' : 'حفظ التعديلات',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AdminBannerEditDialog extends StatefulWidget {
  final AdminHomeBannerItemModel banner;
  const _AdminBannerEditDialog({required this.banner});

  @override
  State<_AdminBannerEditDialog> createState() => _AdminBannerEditDialogState();
}

class _AdminBannerEditDialogState extends State<_AdminBannerEditDialog> {
  late bool _enabled;
  late TextEditingController _titleController;
  late TextEditingController _subtitleController;
  late TextEditingController _imageController;
  late TextEditingController _buttonLabelController;
  late TextEditingController _buttonLinkController;
  late AdminBannerActionType _actionType;
  late TextEditingController _actionValueController;
  late TextEditingController _productIdsController;

  @override
  void initState() {
    super.initState();
    _enabled = widget.banner.enabled;
    _titleController = TextEditingController(text: widget.banner.title);
    _subtitleController = TextEditingController(text: widget.banner.subtitle);
    _imageController = TextEditingController(text: widget.banner.imageUrl);
    _buttonLabelController = TextEditingController(
      text: widget.banner.buttonLabel,
    );
    _buttonLinkController = TextEditingController(
      text: widget.banner.buttonLink,
    );
    _actionType = widget.banner.actionType;
    _actionValueController = TextEditingController(
      text: widget.banner.actionValue,
    );
    _productIdsController = TextEditingController(
      text: widget.banner.productIds.join(', '),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cubit = context.read<ProductCubit>();
      if (cubit.state.categories.isEmpty || cubit.state.brands.isEmpty) {
        cubit.initialize(forceRefresh: false);
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _subtitleController.dispose();
    _imageController.dispose();
    _buttonLabelController.dispose();
    _buttonLinkController.dispose();
    _actionValueController.dispose();
    _productIdsController.dispose();
    super.dispose();
  }

  void _save() {
    final result = AdminHomeBannerItemModel(
      id: widget.banner.id,
      enabled: _enabled,
      imageId: widget.banner.imageId,
      imageUrl: _imageController.text.trim(),
      title: _titleController.text.trim(),
      subtitle: _subtitleController.text.trim(),
      buttonLabel: _buttonLabelController.text.trim(),
      buttonLink: _buttonLinkController.text.trim(),
      actionType: _actionType,
      actionValue: _actionValueController.text.trim(),
      sortOrder: widget.banner.sortOrder,
      startsAt: widget.banner.startsAt,
      endsAt: widget.banner.endsAt,
      productIds: _productIdsController.text
          .split(',')
          .map((value) => int.tryParse(value.trim()) ?? 0)
          .where((value) => value > 0)
          .toList(),
      updatedAt: widget.banner.updatedAt,
      showTitle: widget.banner.showTitle,
      showSubtitle: widget.banner.showSubtitle,
      showButton: widget.banner.showButton,
      contentAlignment: widget.banner.contentAlignment,
      contentVerticalAlignment: widget.banner.contentVerticalAlignment,
      imageFit: widget.banner.imageFit,
      overlayOpacity: widget.banner.overlayOpacity,
      titleColor: widget.banner.titleColor,
      subtitleColor: widget.banner.subtitleColor,
      buttonBackgroundColor: widget.banner.buttonBackgroundColor,
      buttonTextColor: widget.banner.buttonTextColor,
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'تعديل البانر',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _enabled,
              onChanged: (val) => setState(() => _enabled = val),
              title: const Text('مُفعل'),
            ),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(labelText: 'العنوان'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _subtitleController,
              decoration: const InputDecoration(labelText: 'الوصف'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _imageController,
              decoration: const InputDecoration(labelText: 'رابط الصورة'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _buttonLabelController,
              decoration: const InputDecoration(
                labelText: 'نص الزر (مثال: تسوق الآن)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _buttonLinkController,
              decoration: const InputDecoration(
                labelText:
                    '\u0631\u0627\u0628\u0637 \u0627\u0644\u0632\u0631 \u0627\u0644\u0628\u062f\u064a\u0644',
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<AdminBannerActionType>(
              initialValue: _actionType,
              decoration: const InputDecoration(labelText: 'إجراء الزر'),
              items: AdminBannerActionType.values.map((type) {
                String label = '';
                switch (type) {
                  case AdminBannerActionType.none:
                    label = 'لا شيء';
                    break;
                  case AdminBannerActionType.category:
                    label = 'تصنيف';
                    break;
                  case AdminBannerActionType.brand:
                    label = 'علامة تجارية';
                    break;
                  case AdminBannerActionType.product:
                    label = 'منتج';
                    break;
                  case AdminBannerActionType.search:
                    label = 'بحث';
                    break;
                  case AdminBannerActionType.internalRoute:
                    label = 'رابط داخلي';
                    break;
                  case AdminBannerActionType.externalUrl:
                    label = 'رابط خارجي';
                    break;
                }
                return DropdownMenuItem(value: type, child: Text(label));
              }).toList(),
              onChanged: (val) {
                if (val != null) setState(() => _actionType = val);
              },
            ),
            const SizedBox(height: 10),
            _AdminBannerActionValueField(
              actionType: _actionType,
              controller: _actionValueController,
              decoration: const InputDecoration(
                labelText: 'قيمة الإجراء (معرف التصنيف، Slug، الخ)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _productIdsController,
              decoration: const InputDecoration(
                labelText: 'معرفات منتجات (اختياري للظهور فوق البانر)',
                hintText: '12, 34, 56',
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('إلغاء'),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _save, child: const Text('حفظ')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminBannerActionValueField extends StatelessWidget {
  const _AdminBannerActionValueField({
    required this.actionType,
    required this.controller,
    required this.decoration,
  });

  final AdminBannerActionType actionType;
  final TextEditingController controller;
  final InputDecoration decoration;

  @override
  Widget build(BuildContext context) {
    final productState = context.watch<ProductCubit>().state;
    if (actionType == AdminBannerActionType.category) {
      final selected =
          productState.categories.any(
            (category) => '${category.id}' == controller.text,
          )
          ? controller.text
          : null;
      return DropdownButtonFormField<String>(
        initialValue: selected,
        decoration: const InputDecoration(
          labelText: '\u0627\u0644\u062a\u0635\u0646\u064a\u0641',
        ),
        items: productState.categories
            .where((category) => category.id > 0)
            .map(
              (category) => DropdownMenuItem<String>(
                value: '${category.id}',
                child: Text(category.name),
              ),
            )
            .toList(growable: false),
        onChanged: (value) => controller.text = value ?? '',
      );
    }
    if (actionType == AdminBannerActionType.brand) {
      final selected =
          productState.brands.any((brand) => brand.slug == controller.text)
          ? controller.text
          : null;
      return DropdownButtonFormField<String>(
        initialValue: selected,
        decoration: const InputDecoration(
          labelText:
              '\u0627\u0644\u0639\u0644\u0627\u0645\u0629 \u0627\u0644\u062a\u062c\u0627\u0631\u064a\u0629',
        ),
        items: productState.brands
            .where((brand) => brand.slug.trim().isNotEmpty)
            .map(
              (brand) => DropdownMenuItem<String>(
                value: brand.slug,
                child: Text(brand.name),
              ),
            )
            .toList(growable: false),
        onChanged: (value) => controller.text = value ?? '',
      );
    }
    if (actionType == AdminBannerActionType.none) {
      return const SizedBox.shrink();
    }
    return TextField(
      controller: controller,
      keyboardType: actionType == AdminBannerActionType.product
          ? TextInputType.number
          : actionType == AdminBannerActionType.externalUrl
          ? TextInputType.url
          : TextInputType.text,
      decoration: decoration,
    );
  }
}

class AdminHomeLayoutScreen extends StatefulWidget {
  const AdminHomeLayoutScreen({super.key});

  @override
  State<AdminHomeLayoutScreen> createState() => _AdminHomeLayoutScreenState();
}

class _AdminHomeLayoutScreenState extends State<AdminHomeLayoutScreen> {
  final AdminRepository _repository = AdminRepository();
  late Future<AdminHomeLayoutModel> _future;

  String _version = '1.0.0';
  int _cacheTtl = 3600;
  List<Map<String, dynamic>> _sections = <Map<String, dynamic>>[];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<AdminHomeLayoutModel> _load() async {
    final layout = await _repository.fetchHomeLayout();
    _version = layout.version;
    _cacheTtl = layout.cacheTtl;
    _sections = layout.sections
        .map((section) => Map<String, dynamic>.from(section))
        .toList();
    return layout;
  }

  void _addSection() {
    setState(() {
      _sections.add(<String, dynamic>{'type': 'products', 'title': 'قسم جديد'});
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _repository.updateHomeLayout(
        AdminHomeLayoutModel(
          version: _version,
          cacheTtl: _cacheTtl,
          sections: _sections,
          raw: '',
          updatedAt: '',
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ تخطيط الصفحة الرئيسية.')),
      );
    } catch (error) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        error,
        fallback: 'تعذر حفظ تخطيط الصفحة حالياً. يرجى إعادة المحاولة.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminModuleScaffold(
      title: 'تخطيط الرئيسية',
      floatingActionButton: FloatingActionButton(
        onPressed: _addSection,
        child: const Icon(Icons.add_rounded),
      ),
      body: FutureBuilder<AdminHomeLayoutModel>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final safeMessage = ApiContract.safeMessageFromException(
              snapshot.error ?? const FormatException('unknown'),
              fallback: 'تعذر تحميل التخطيط حالياً. يرجى إعادة المحاولة.',
            );
            return AdminScreenError(
              message: safeMessage,
              onRetry: () => setState(() => _future = _load()),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 92, 16, 24),
            children: <Widget>[
              AdminSectionCard(
                child: Column(
                  children: <Widget>[
                    TextField(
                      controller: TextEditingController(text: _version),
                      onChanged: (value) => _version = value.trim(),
                      decoration: const InputDecoration(labelText: 'الإصدار'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: TextEditingController(text: '$_cacheTtl'),
                      keyboardType: TextInputType.number,
                      onChanged: (value) =>
                          _cacheTtl = int.tryParse(value.trim()) ?? 3600,
                      decoration: const InputDecoration(labelText: 'Cache TTL'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ..._sections.asMap().entries.map((entry) {
                final index = entry.key;
                final section = entry.value;
                final typeController = TextEditingController(
                  text: '${section['type'] ?? ''}',
                );
                final titleController = TextEditingController(
                  text: '${section['title'] ?? ''}',
                );
                final jsonController = TextEditingController(
                  text: const JsonEncoder.withIndent('  ').convert(section),
                );

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AdminSectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                'القسم ${index + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () =>
                                  setState(() => _sections.removeAt(index)),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ],
                        ),
                        TextField(
                          controller: typeController,
                          onChanged: (value) => section['type'] = value.trim(),
                          decoration: const InputDecoration(labelText: 'النوع'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: titleController,
                          onChanged: (value) => section['title'] = value.trim(),
                          decoration: const InputDecoration(
                            labelText: 'العنوان',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: jsonController,
                          minLines: 4,
                          maxLines: 8,
                          onChanged: (value) {
                            try {
                              final decoded = jsonDecode(value);
                              if (decoded is Map<String, dynamic>) {
                                _sections[index] = decoded;
                              } else if (decoded is Map) {
                                _sections[index] = Map<String, dynamic>.from(
                                  decoded,
                                );
                              }
                            } catch (_) {}
                          },
                          decoration: const InputDecoration(
                            labelText: 'بيانات القسم',
                            hintText: '{"type":"products","title":"قسم"}',
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ التخطيط'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AdminAppThemeScreen extends StatefulWidget {
  const AdminAppThemeScreen({super.key});

  @override
  State<AdminAppThemeScreen> createState() => _AdminAppThemeScreenState();
}

class _AdminAppThemeScreenState extends State<AdminAppThemeScreen> {
  final AdminRepository _repository = AdminRepository();
  late Future<AdminThemeModel> _future;

  bool _enabled = true;
  Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<AdminThemeModel> _load() async {
    final theme = await _repository.fetchAppTheme();
    _enabled = theme.enabled;
    _controllers = {
      for (final entry in theme.colors.entries)
        entry.key: TextEditingController(text: entry.value),
    };
    return theme;
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _repository.updateAppTheme(
        AdminThemeModel(
          enabled: _enabled,
          colors: {
            for (final entry in _controllers.entries)
              entry.key: entry.value.text.trim(),
          },
          updatedAt: '',
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تم حفظ الثيم بنجاح.')));
    } catch (error) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        error,
        fallback: 'تعذر حفظ الثيم حالياً. يرجى إعادة المحاولة.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminModuleScaffold(
      title: 'ثيم التطبيق',
      body: FutureBuilder<AdminThemeModel>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final safeMessage = ApiContract.safeMessageFromException(
              snapshot.error ?? const FormatException('unknown'),
              fallback: 'تعذر تحميل الثيم حالياً. يرجى إعادة المحاولة.',
            );
            return AdminScreenError(
              message: safeMessage,
              onRetry: () => setState(() => _future = _load()),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 92, 16, 24),
            children: <Widget>[
              AdminSectionCard(
                child: Column(
                  children: <Widget>[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _enabled,
                      onChanged: (value) => setState(() => _enabled = value),
                      title: const Text('تفعيل الثيم'),
                    ),
                    const SizedBox(height: 10),
                    ..._controllers.entries.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextField(
                          controller: entry.value,
                          decoration: InputDecoration(labelText: entry.key),
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.save_rounded),
                      label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الثيم'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AdminPopupConfigScreen extends StatefulWidget {
  const AdminPopupConfigScreen({super.key});

  @override
  State<AdminPopupConfigScreen> createState() => _AdminPopupConfigScreenState();
}

class _AdminPopupConfigScreenState extends State<AdminPopupConfigScreen> {
  final AdminRepository _repository = AdminRepository();
  late Future<AdminPopupConfigModel> _future;

  final TextEditingController _imageController = TextEditingController();
  final TextEditingController _valueController = TextEditingController();
  bool _enabled = false;
  String _actionType = 'none';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<AdminPopupConfigModel> _load() async {
    final popup = await _repository.fetchPopupConfig();
    _enabled = popup.enabled;
    _imageController.text = popup.imageUrl;
    _valueController.text = popup.actionValue;
    _actionType = popup.actionType;
    return popup;
  }

  @override
  void dispose() {
    _imageController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _repository.updatePopupConfig(
        AdminPopupConfigModel(
          enabled: _enabled,
          imageUrl: _imageController.text.trim(),
          actionType: _actionType,
          actionValue: _valueController.text.trim(),
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ إعدادات النافذة المنبثقة.')),
      );
    } catch (error) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        error,
        fallback: 'تعذر حفظ النافذة المنبثقة حالياً. يرجى إعادة المحاولة.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminModuleScaffold(
      title: 'النافذة المنبثقة',
      body: FutureBuilder<AdminPopupConfigModel>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final safeMessage = ApiContract.safeMessageFromException(
              snapshot.error ?? const FormatException('unknown'),
              fallback:
                  'تعذر تحميل إعدادات النافذة المنبثقة حالياً. يرجى إعادة المحاولة.',
            );
            return AdminScreenError(
              message: safeMessage,
              onRetry: () => setState(() => _future = _load()),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 92, 16, 24),
            children: <Widget>[
              AdminSectionCard(
                child: Column(
                  children: <Widget>[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _enabled,
                      onChanged: (value) => setState(() => _enabled = value),
                      title: const Text('تفعيل الإعلان المنبثق'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _imageController,
                      decoration: const InputDecoration(
                        labelText: 'رابط الصورة',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _actionType,
                      decoration: const InputDecoration(
                        labelText: 'نوع الإجراء',
                      ),
                      items: const <DropdownMenuItem<String>>[
                        DropdownMenuItem(
                          value: 'none',
                          child: Text('بدون إجراء'),
                        ),
                        DropdownMenuItem(value: 'product', child: Text('منتج')),
                        DropdownMenuItem(
                          value: 'category',
                          child: Text('تصنيف'),
                        ),
                        DropdownMenuItem(
                          value: 'url',
                          child: Text('رابط خارجي'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _actionType = value ?? 'none'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _valueController,
                      decoration: const InputDecoration(
                        labelText: 'قيمة الإجراء',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.save_rounded),
                      label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الإعدادات'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AdminOrderingScreen extends StatefulWidget {
  const AdminOrderingScreen({super.key, this.repository});

  final AdminRepository? repository;

  @override
  State<AdminOrderingScreen> createState() => _AdminOrderingScreenState();
}

class _AdminOrderingScreenState extends State<AdminOrderingScreen> {
  late final AdminRepository _repository;
  late Future<AdminOrderingConfigModel> _future;
  AdminOrderingConfigModel? _current;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? AdminRepository();
    _future = _load();
  }

  Future<AdminOrderingConfigModel> _load() async {
    final config = await _repository.fetchOrderingConfig();
    _current = config;
    return config;
  }

  List<T> _ordered<T>(
    List<T> allItems,
    List<int> orderedIds,
    int Function(T item) idOf,
  ) {
    final orderMap = {
      for (var i = 0; i < orderedIds.length; i++) orderedIds[i]: i,
    };
    final sorted = [...allItems];
    sorted.sort((a, b) {
      final aOrder = orderMap[idOf(a)] ?? 9999;
      final bOrder = orderMap[idOf(b)] ?? 9999;
      return aOrder.compareTo(bOrder);
    });
    return sorted;
  }

  Future<void> _save() async {
    final config = _current;
    if (config == null) return;
    setState(() => _saving = true);
    try {
      await _repository.updateOrderingConfig(config);
      final persisted = await _repository.fetchOrderingConfig();
      final expected = jsonEncode(config.toJson()..remove('storage_revision'));
      final actual = jsonEncode(persisted.toJson()..remove('storage_revision'));
      if (expected != actual) {
        throw const FormatException(
          'Home layout persistence verification failed',
        );
      }
      if (mounted) {
        setState(() {
          _current = persisted;
        });
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ ترتيب الواجهة بنجاح.')),
      );
    } catch (error) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        error,
        fallback: 'تعذر حفظ ترتيب الواجهة حالياً. يرجى إعادة المحاولة.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminModuleScaffold(
      title: 'محتوى الصفحة الرئيسية',
      body: FutureBuilder<AdminOrderingConfigModel>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final safeMessage = ApiContract.safeMessageFromException(
              snapshot.error ?? const FormatException('unknown'),
              fallback: 'تعذر تحميل الترتيب حالياً. يرجى إعادة المحاولة.',
            );
            return AdminScreenError(
              message: safeMessage,
              onRetry: () => setState(() => _future = _load()),
            );
          }

          final config = _current ?? snapshot.data;
          if (config == null) {
            return const AdminScreenEmpty(label: 'لا توجد بيانات ترتيب.');
          }

          final orderedCategories = _ordered<AdminTermModel>(
            config.availableCategories,
            config.categories,
            (item) => item.id,
          );
          final orderedBrands = _ordered<AdminTermModel>(
            config.availableBrands,
            config.brands,
            (item) => item.id,
          );
          final orderedProducts = _ordered<AdminProductOrderOptionModel>(
            config.availableFeaturedProducts,
            config.featuredProducts,
            (item) => item.id,
          );
          final orderedSliderProducts = _ordered<AdminProductOrderOptionModel>(
            config.availableFeaturedProducts,
            config.sliderProducts,
            (item) => item.id,
          );
          final orderedLatestProducts = _ordered<AdminProductOrderOptionModel>(
            config.availableFeaturedProducts,
            config.latestProducts,
            (item) => item.id,
          );
          final categoryLockedHiddenIds = orderedCategories
              .where(
                (item) =>
                    item.hidden && !config.hiddenCategories.contains(item.id),
              )
              .map((item) => item.id)
              .toList(growable: false);
          final brandLockedHiddenIds = orderedBrands
              .where(
                (item) => item.hidden && !config.hiddenBrands.contains(item.id),
              )
              .map((item) => item.id)
              .toList(growable: false);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 92, 16, 24),
            children: <Widget>[
              const AdminSectionCard(
                child: Text(
                  'أي تغيير تحفظه هنا يُرسل إلى WordPress عبر API ويصبح مصدر الصفحة الرئيسية لجميع الأعضاء بعد التحديث.',
                  style: TextStyle(fontWeight: FontWeight.w800, height: 1.5),
                ),
              ),
              const SizedBox(height: 12),
              _ProductOrderingSection(
                title:
                    '\u0645\u0646\u062a\u062c\u0627\u062a \u0627\u0644\u0633\u0644\u0627\u064a\u062f\u0631',
                items: orderedSliderProducts,
                selectedIds: config.sliderProducts,
                emptyLabel: 'لم يتم اختيار منتجات للسلايدر.',
                onChanged: (ids) => setState(() {
                  _current = config.copyWith(sliderProducts: ids);
                }),
              ),
              const SizedBox(height: 12),
              _ProductOrderingSection(
                title: 'المنتجات المميزة',
                items: orderedProducts,
                selectedIds: config.featuredProducts,
                emptyLabel: 'لم يتم اختيار منتجات مميزة.',
                onChanged: (ids) => setState(() {
                  _current = config.copyWith(featuredProducts: ids);
                }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: config.latestMode,
                decoration: const InputDecoration(
                  labelText:
                      '\u0648\u0636\u0639 \u0623\u062d\u062f\u062b \u0627\u0644\u0645\u0646\u062a\u062c\u0627\u062a',
                ),
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem(
                    value: 'auto',
                    child: Text(
                      '\u062a\u0644\u0642\u0627\u0626\u064a \u062d\u0633\u0628 \u062a\u0627\u0631\u064a\u062e \u0627\u0644\u0625\u0636\u0627\u0641\u0629',
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'manual',
                    child: Text('\u064a\u062f\u0648\u064a'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _current = config.copyWith(latestMode: value ?? 'auto');
                }),
              ),
              const SizedBox(height: 12),
              if (config.latestMode == 'manual')
                _ProductOrderingSection(
                  title:
                      '\u0623\u062d\u062f\u062b \u0627\u0644\u0645\u0646\u062a\u062c\u0627\u062a \u0627\u0644\u064a\u062f\u0648\u064a\u0629',
                  items: orderedLatestProducts,
                  selectedIds: config.latestProducts,
                  emptyLabel: 'لم يتم اختيار أحدث منتجات يدويًا.',
                  onChanged: (ids) => setState(() {
                    _current = config.copyWith(
                      latestProducts: ids,
                      latestMode: 'manual',
                    );
                  }),
                )
              else
                const AdminSectionCard(
                  child: Text(
                    'الوضع التلقائي مفعّل: سيعرض التطبيق أحدث المنتجات المنشورة في WooCommerce حسب تاريخ الإضافة.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              const SizedBox(height: 12),
              ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                title: const Text(
                  'إعدادات ترتيب التصنيفات والعلامات',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
                subtitle: const Text(
                  'إعدادات إضافية لا تؤثر على اختيارات السلايدر والمميزة والأحدث.',
                ),
                children: <Widget>[
                  _OrderingSection<AdminTermModel>(
                    title: 'ترتيب التصنيفات',
                    items: orderedCategories,
                    selectedIds: config.categories,
                    idOf: (item) => item.id,
                    labelOf: (item) => item.name,
                    onChanged: (ids) => setState(() {
                      _current = config.copyWith(categories: ids);
                    }),
                  ),
                  const SizedBox(height: 12),
                  _VisibilitySection<AdminTermModel>(
                    title: 'ظهور التصنيفات داخل التطبيق',
                    helperText:
                        'هذا الإعداد يخص التطبيق فقط، ولن يخفي التصنيف من الموقع.',
                    items: orderedCategories,
                    hiddenIds: config.hiddenCategories,
                    lockedHiddenIds: categoryLockedHiddenIds,
                    idOf: (item) => item.id,
                    labelOf: (item) => item.name,
                    onChanged: (hiddenIds) => setState(() {
                      _current = config.copyWith(hiddenCategories: hiddenIds);
                    }),
                  ),
                  const SizedBox(height: 12),
                  _OrderingSection<AdminTermModel>(
                    title: 'ترتيب العلامات التجارية',
                    items: orderedBrands,
                    selectedIds: config.brands,
                    idOf: (item) => item.id,
                    labelOf: (item) => item.name,
                    onChanged: (ids) => setState(() {
                      _current = config.copyWith(brands: ids);
                    }),
                  ),
                  const SizedBox(height: 12),
                  _VisibilitySection<AdminTermModel>(
                    title: 'ظهور العلامات التجارية داخل التطبيق',
                    helperText:
                        'يمكنك هنا إخفاء علامات محددة من التطبيق فقط مع إبقائها ظاهرة في الموقع.',
                    items: orderedBrands,
                    hiddenIds: config.hiddenBrands,
                    lockedHiddenIds: brandLockedHiddenIds,
                    idOf: (item) => item.id,
                    labelOf: (item) => item.name,
                    onChanged: (hiddenIds) => setState(() {
                      _current = config.copyWith(hiddenBrands: hiddenIds);
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (config.updatedAt.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'آخر تحديث: ${config.updatedAt}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF667085),
                    ),
                  ),
                ),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: Text(
                  _saving ? 'جارٍ الحفظ...' : 'حفظ ونشر لجميع الأعضاء',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AdminBrandOrderingScreen extends StatefulWidget {
  const AdminBrandOrderingScreen({
    super.key,
    this.repository,
    this.productRepository,
    this.onOrderPersisted,
    this.initialBrands = const <AdminTermModel>[],
    this.configLoadTimeout = const Duration(seconds: 35),
  });

  final AdminRepository? repository;
  final ProductRepository? productRepository;
  final Future<void> Function()? onOrderPersisted;
  final List<AdminTermModel> initialBrands;
  final Duration configLoadTimeout;

  @override
  State<AdminBrandOrderingScreen> createState() =>
      _AdminBrandOrderingScreenState();
}

class _AdminBrandOrderingScreenState extends State<AdminBrandOrderingScreen> {
  late final AdminRepository _repository;
  late Future<AdminOrderingConfigModel> _future;
  final TextEditingController _searchController = TextEditingController();

  AdminOrderingConfigModel? _current;
  List<AdminTermModel> _catalogBrands = <AdminTermModel>[];
  List<int> _orderedIds = <int>[];
  bool _saving = false;
  List<int> _savedIds = const [];
  bool get _dirty => _current != null && !listEquals(_orderedIds, _savedIds);
  bool get _editable =>
      !_saving &&
      _current?.supportsConcurrency == true &&
      _current!.storageRevision.trim().isNotEmpty;

  String _loadMessage(Object? error) {
    if (error is BrandOrderingFailure) return error.message;
    if (error != null) return 'تعذر تحميل إعدادات الترتيب. أعد المحاولة.';
    return 'عُرضت العلامات من الخادم للقراءة فقط (HTTP 200). يتطلب الحفظ الآمن إضافة Commerce 7.1.4 أو إصدارًا متوافقًا.';
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تعديلات غير محفوظة'),
          content: const Text('هل تريد مغادرة الصفحة وتجاهل الترتيب الجديد؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('متابعة التعديل'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تجاهل التعديلات'),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    await AppBackNavigation.popOrGo(context, fallbackLocation: '/admin');
  }

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? AdminRepository();
    _catalogBrands = List<AdminTermModel>.from(widget.initialBrands);
    _orderedIds = _catalogBrands.map((brand) => brand.id).toList();
    _future = _load();
    if (_catalogBrands.isEmpty &&
        (widget.repository == null || widget.productRepository != null)) {
      _showCachedBrands();
    }
  }

  Future<void> _showCachedBrands() async {
    try {
      final brands = widget.productRepository == null
          ? context.read<ProductCubit>().state.brands
          : await widget.productRepository!.getCachedBrands();
      final cached = brands.isNotEmpty
          ? brands
          : await (widget.productRepository ?? ProductRepository())
                .getCachedBrands();
      if (!mounted || _current != null || cached.isEmpty) return;
      final terms = <int, AdminTermModel>{
        for (final brand in cached)
          if (brand.id > 0)
            brand.id: AdminTermModel(
              id: brand.id,
              name: brand.name,
              slug: brand.slug,
              imageUrl: brand.imageUrl,
            ),
      };
      setState(() {
        _catalogBrands = terms.values.toList();
        _orderedIds = terms.keys.toList();
      });
    } catch (_) {
      // The admin request remains authoritative if local storage is unavailable.
    }
  }

  void _retryLoading() {
    setState(() {
      _future = _load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<AdminOrderingConfigModel> _load() async {
    final config = await _repository.fetchBrandOrderingConfig().timeout(
      widget.configLoadTimeout,
    );
    if (!mounted) return config;
    _applyConfig(config);
    return config;
  }

  void _applyConfig(AdminOrderingConfigModel config) {
    final brands = <int, AdminTermModel>{
      for (final brand in config.availableBrands)
        if (brand.id > 0) brand.id: brand,
    };
    _current = config;
    _catalogBrands = brands.values.toList(growable: false);
    _savedIds = _normalizedOrder(config, _catalogBrands);
    _orderedIds = _savedIds;
  }

  List<int> _normalizedOrder(
    AdminOrderingConfigModel config,
    List<AdminTermModel> availableBrands,
  ) {
    final availableIds = availableBrands.map((item) => item.id).toSet();
    final ordered = config.brands.where(availableIds.contains).toSet();
    final missing =
        availableBrands
            .where((item) => !ordered.contains(item.id))
            .toList(growable: false)
          ..sort((a, b) {
            if (a.menuOrder != b.menuOrder) {
              return a.menuOrder.compareTo(b.menuOrder);
            }
            return a.name.compareTo(b.name);
          });
    return [...ordered, ...missing.map((item) => item.id)];
  }

  List<AdminTermModel> _orderedBrands(List<AdminTermModel> brands) {
    final byId = <int, AdminTermModel>{
      for (final item in brands) item.id: item,
    };
    return _orderedIds
        .map((id) => byId[id])
        .whereType<AdminTermModel>()
        .toList(growable: false);
  }

  List<AdminTermModel> _visibleBrands(List<AdminTermModel> brands) {
    final query = _searchController.text.trim().toLowerCase();
    final ordered = _orderedBrands(brands);
    if (query.isEmpty) return ordered;
    return ordered
        .where(
          (brand) =>
              brand.name.toLowerCase().contains(query) ||
              brand.slug.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  void _moveBy(int brandId, int delta) {
    if (!_editable) return;
    final oldIndex = _orderedIds.indexOf(brandId);
    final target = oldIndex + delta;
    if (oldIndex < 0 || target < 0 || target >= _orderedIds.length) return;
    final next = List<int>.from(_orderedIds);
    final id = next.removeAt(oldIndex);
    next.insert(target, id);
    setState(() => _orderedIds = next);
  }

  void _moveToPosition(int brandId, int position) {
    if (position < 1 || position > _orderedIds.length) return;
    if (!_editable) return;
    final oldIndex = _orderedIds.indexOf(brandId);
    if (oldIndex < 0 || oldIndex == position - 1) return;
    final next = List<int>.from(_orderedIds);
    final id = next.removeAt(oldIndex);
    next.insert(position - 1, id);
    setState(() => _orderedIds = next);
  }

  void _reorderVisible(
    List<AdminTermModel> visible,
    int oldIndex,
    int newIndex,
  ) {
    if (!_editable || oldIndex == newIndex) return;
    final visibleIds = visible.map((item) => item.id).toList(growable: true);
    final id = visibleIds.removeAt(oldIndex);
    visibleIds.insert(newIndex, id);

    final visibleSet = visibleIds.toSet();
    final positions = <int>[
      for (var index = 0; index < _orderedIds.length; index++)
        if (visibleSet.contains(_orderedIds[index])) index,
    ];
    final next = List<int>.from(_orderedIds);
    for (var index = 0; index < positions.length; index++) {
      next[positions[index]] = visibleIds[index];
    }
    setState(() => _orderedIds = next);
  }

  Future<void> _save() async {
    if (!_editable || _orderedIds.isEmpty) return;
    final config = _current!;
    final expected = List<int>.from(_orderedIds);
    final productCubit = widget.onOrderPersisted == null
        ? context.read<ProductCubit>()
        : null;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    var serverConfirmed = false;
    try {
      final refreshedConfig = await _repository.updateHomeBrandOrder(
        expected,
        currentConfig: config,
      );
      serverConfirmed = true;
      if (!mounted) return;
      setState(() => _applyConfig(refreshedConfig));

      if (widget.onOrderPersisted != null) {
        await widget.onOrderPersisted!();
      } else {
        await productCubit!.refreshBrands().timeout(widget.configLoadTimeout);
        final actualIds = productCubit.state.brands
            .map((brand) => brand.id)
            .where((id) => id > 0)
            .toList(growable: false);
        final actualSet = actualIds.toSet();
        final expectedVisible = expected
            .where(actualSet.contains)
            .toList(growable: false);
        if (actualIds.isEmpty || !listEquals(actualIds, expectedVisible)) {
          throw const FormatException(
            'Brand ordering client refresh verification failed',
          );
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم حفظ ترتيب العلامات وتحديثه لجميع الأعضاء.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      if (!serverConfirmed &&
          error is DioException &&
          error.response?.statusCode == 409) {
        await _resolveConflict();
        return;
      }
      final message = serverConfirmed
          ? 'تم الحفظ على الخادم، لكن تعذر التحقق من تحديث واجهة التطبيق الآن.'
          : _orderingErrorMessage(
              error,
              'تعذر حفظ ترتيب العلامات التجارية حالياً.',
            );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 76),
          content: Text(message),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resolveConflict() async {
    try {
      final fresh = await _repository.fetchBrandOrderingConfig().timeout(
        widget.configLoadTimeout,
      );
      if (!mounted) return;
      final keep = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تغيّر الترتيب على الخادم'),
          content: const Text(
            'حمّل ترتيب الخادم أو احتفظ بتعديلاتك وراجعها قبل الحفظ مجدداً.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('تحميل ترتيب الخادم'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('الاحتفاظ بتعديلاتي'),
            ),
          ],
        ),
      );
      if (!mounted || keep == null) return;
      setState(() {
        final draft = _orderedIds;
        _applyConfig(fresh);
        if (keep) {
          final remaining = _savedIds.toSet();
          _orderedIds = [...draft.where(remaining.remove), ...remaining];
        }
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر جلب الترتيب الأحدث. ما زالت تعديلاتك محفوظة هنا.',
            ),
          ),
        );
      }
    }
  }

  void _preview() {
    final brands = _orderedBrands(_catalogBrands);
    if (brands.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('معاينة ترتيب العلامات التجارية'),
          content: SizedBox(
            width: 420,
            height: 560,
            child: GridView.builder(
              itemCount: brands.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.9,
              ),
              itemBuilder: (context, index) {
                final brand = brands[index];
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4E7EC)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: <Widget>[
                        Align(
                          alignment: AlignmentDirectional.topStart,
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              color: Color(0xFFD31225),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Expanded(child: _BrandLogo(brand: brand, size: 74)),
                        const SizedBox(height: 6),
                        Text(
                          brand.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: BrandAppBar(
          title: 'ترتيب العلامات التجارية',
          showBack: true,
          onBack: _leave,
        ),
        body: FutureBuilder<AdminOrderingConfigModel>(
          future: _future,
          builder: (context, snapshot) {
            final brands = _catalogBrands.isNotEmpty
                ? _catalogBrands
                : (snapshot.data?.availableBrands ?? const <AdminTermModel>[]);
            final waiting = snapshot.connectionState == ConnectionState.waiting;
            if (brands.isEmpty && waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (brands.isEmpty && snapshot.hasError) {
              return AdminScreenError(
                message: _loadMessage(snapshot.error),
                onRetry: _retryLoading,
              );
            }

            if (brands.isEmpty) {
              return const AdminScreenEmpty(
                label: 'لا توجد علامات تجارية قابلة للترتيب.',
              );
            }
            final visible = _visibleBrands(brands);

            final positions = {
              for (var n = 0; n < _orderedIds.length; n++) _orderedIds[n]: n,
            };
            return SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  _editable || _saving
                                      ? 'اكتب رقم المركز ثم اضغط «تم»، أو استخدم الأسهم ومقبض السحب.'
                                      : 'يمكنك البحث في العلامات ومعاينة القائمة.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 12),
                                if (waiting) ...<Widget>[
                                  const AdminSectionCard(
                                    child: Row(
                                      children: <Widget>[
                                        SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                        SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'جارٍ التحقق من إعدادات الترتيب على الخادم...',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ] else if (!_saving && !_editable) ...<Widget>[
                                  AdminSectionCard(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: <Widget>[
                                        Text(
                                          _loadMessage(snapshot.error),
                                          style: const TextStyle(
                                            color: Color(0xFFD31225),
                                            fontWeight: FontWeight.w800,
                                            height: 1.5,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        OutlinedButton.icon(
                                          onPressed: _retryLoading,
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                          ),
                                          label: const Text('إعادة المحاولة'),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                TextField(
                                  controller: _searchController,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'بحث عن علامة تجارية',
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                    ),
                                    suffixIcon: _searchController.text.isEmpty
                                        ? null
                                        : IconButton(
                                            tooltip: 'مسح البحث',
                                            onPressed: () {
                                              _searchController.clear();
                                              setState(() {});
                                            },
                                            icon: const Icon(
                                              Icons.close_rounded,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'العلامات: ${visible.length} من ${brands.length}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (_dirty)
                                      const Text(
                                        'تعديلات غير محفوظة',
                                        style: TextStyle(
                                          color: Color(0xFFD31225),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                              ],
                            ),
                          ),
                        ),
                        if (visible.isEmpty)
                          const SliverToBoxAdapter(
                            child: AdminScreenEmpty(
                              label: 'لا توجد نتائج مطابقة للبحث.',
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            sliver: SliverReorderableList(
                              itemCount: visible.length,
                              onReorderItem: (from, to) =>
                                  _reorderVisible(visible, from, to),
                              itemBuilder: (context, index) {
                                final brand = visible[index];
                                final fullIndex = positions[brand.id]!;
                                return Card(
                                  key: ValueKey<String>(
                                    'brand_order_${brand.id}',
                                  ),
                                  elevation: 0,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? null
                                      : const Color(0xFFF8FAFC),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: const BorderSide(
                                      color: Color(0xFFE4E7EC),
                                    ),
                                  ),
                                  child: AbsorbPointer(
                                    absorbing: !_editable,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        children: [
                                          _OrderNumberField(
                                            key: ValueKey<String>(
                                              'brand_position_${brand.id}',
                                            ),
                                            position: fullIndex + 1,
                                            maxPosition: _orderedIds.length,
                                            categoryName: brand.name,
                                            onPositionChanged: (p) =>
                                                _moveToPosition(brand.id, p),
                                          ),
                                          const SizedBox(width: 6),
                                          _BrandLogo(brand: brand, size: 42),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              brand.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'تحريك للأعلى',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed:
                                                fullIndex == 0 || !_editable
                                                ? null
                                                : () => _moveBy(brand.id, -1),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'تحريك للأسفل',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed:
                                                fullIndex ==
                                                        _orderedIds.length -
                                                            1 ||
                                                    !_editable
                                                ? null
                                                : () => _moveBy(brand.id, 1),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                            ),
                                          ),
                                          ReorderableDragStartListener(
                                            key: ValueKey(
                                              'brand_drag_${brand.id}',
                                            ),
                                            index: index,
                                            enabled: _editable,
                                            child: const Padding(
                                              padding: EdgeInsets.symmetric(
                                                vertical: 10,
                                                horizontal: 6,
                                              ),
                                              child: Icon(
                                                Icons.drag_handle_rounded,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (MediaQuery.viewInsetsOf(context).bottom == 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _saving ? null : _preview,
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('معاينة الترتيب'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: _editable ? _save : null,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_saving)
                                      const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    else
                                      const Icon(Icons.save_rounded, size: 18),
                                    const SizedBox(width: 5),
                                    Text(
                                      _saving
                                          ? 'جارٍ الحفظ...'
                                          : 'حفظ التغييرات',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BrandLogo extends StatelessWidget {
  const _BrandLogo({required this.brand, required this.size});

  final AdminTermModel brand;
  final double size;

  @override
  Widget build(BuildContext context) {
    final normalizedUrl = AppNetworkImage.normalizeUrl(brand.imageUrl);
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: normalizedUrl.isEmpty
            ? const ColoredBox(
                color: Color(0xFFEFF2F5),
                child: Icon(Icons.sell_rounded),
              )
            : _buildImage(normalizedUrl),
      ),
    );
  }

  Widget _buildImage(String normalizedUrl) {
    Widget errorBuilder(
      BuildContext context,
      Object error,
      StackTrace? stackTrace,
    ) {
      return const ColoredBox(
        color: Color(0xFFEFF2F5),
        child: Icon(Icons.broken_image_outlined),
      );
    }

    // ReorderableListView temporarily moves a dragged child into an overlay.
    // Building an HTML image from inside AppNetworkImage's LayoutBuilder while
    // that move is being laid out can mutate the inactive element collection
    // during _RenderLayoutBuilder.performLayout. Brand logos have a known size,
    // so they do not need a constraint-dependent builder here.
    if (kIsWeb) {
      return Image.network(
        normalizedUrl,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
        errorBuilder: errorBuilder,
      );
    }

    return Image(
      image: AppNetworkImage.imageProviderFor(normalizedUrl),
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: errorBuilder,
    );
  }
}

class AdminBrandCategoryLayoutScreen extends StatefulWidget {
  const AdminBrandCategoryLayoutScreen({
    super.key,
    this.repository,
    this.onHomeOrderPersisted,
  });

  final AdminRepository? repository;
  final Future<void> Function()? onHomeOrderPersisted;

  @override
  State<AdminBrandCategoryLayoutScreen> createState() =>
      _AdminBrandCategoryLayoutScreenState();
}

class _AdminBrandCategoryLayoutScreenState
    extends State<AdminBrandCategoryLayoutScreen> {
  late final AdminRepository _repository;
  late Future<AdminBrandCategoryLayoutModel> _future;
  AdminBrandCategoryLayoutModel? _current;
  List<int> _homeCategoryOrder = const <int>[];
  String? _selectedBrandSlug;
  bool _saving = false;
  bool _savingHomeOrder = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? AdminRepository();
    _future = _load();
  }

  Future<AdminBrandCategoryLayoutModel> _load() async {
    final layout = await _repository.fetchBrandCategoryLayout();
    final orderedHomeCategories = [...layout.availableCategories]
      ..sort((a, b) {
        if (a.menuOrder != b.menuOrder) {
          return a.menuOrder.compareTo(b.menuOrder);
        }
        return a.name.compareTo(b.name);
      });
    _current = layout;
    _homeCategoryOrder = orderedHomeCategories
        .map((item) => item.id)
        .where((id) => id > 0)
        .toList(growable: false);
    _selectedBrandSlug =
        _selectedBrandSlug ??
        (layout.availableBrands.isEmpty
            ? null
            : layout.availableBrands.first.slug);
    return layout;
  }

  AdminBrandCategoryLayoutEntry _entryFor(String brandSlug) {
    return _current?.layout[brandSlug] ??
        AdminBrandCategoryLayoutEntry(
          brandSlug: brandSlug,
          categoryIds: const <int>[],
          hiddenCategoryIds: const <int>[],
        );
  }

  void _updateEntry(AdminBrandCategoryLayoutEntry entry) {
    final current = _current;
    if (current == null) return;
    setState(() {
      _current = current.copyWith(
        layout: <String, AdminBrandCategoryLayoutEntry>{
          ...current.layout,
          entry.brandSlug: entry,
        },
      );
    });
  }

  List<AdminTermModel> _orderedCategories(
    List<AdminTermModel> categories,
    List<int> selectedIds,
  ) {
    final orderMap = {
      for (var i = 0; i < selectedIds.length; i++) selectedIds[i]: i,
    };
    final sorted = [...categories];
    sorted.sort((a, b) {
      final aOrder = orderMap[a.id] ?? 9999;
      final bOrder = orderMap[b.id] ?? 9999;
      if (aOrder != bOrder) return aOrder.compareTo(bOrder);
      if (a.menuOrder != b.menuOrder) {
        return a.menuOrder.compareTo(b.menuOrder);
      }
      return a.name.compareTo(b.name);
    });
    return sorted;
  }

  Future<void> _save() async {
    final current = _current;
    if (current == null) return;
    setState(() => _saving = true);
    try {
      final saved = await _repository.updateBrandCategoryLayout(current);
      final refreshed = saved;
      if (!mounted) return;
      setState(() {
        _current = refreshed.copyWith(
          availableBrands: saved.availableBrands.isEmpty
              ? refreshed.availableBrands
              : saved.availableBrands,
          availableCategories: saved.availableCategories.isEmpty
              ? refreshed.availableCategories
              : saved.availableCategories,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ تصنيفات العلامة التجارية.')),
      );
    } catch (error) {
      if (!mounted) return;
      final safeMessage = ApiContract.safeMessageFromException(
        error,
        fallback: 'تعذر حفظ تصنيفات العلامة التجارية حالياً.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _saveHomeCategoryOrder() async {
    final expectedOrder = List<int>.from(_homeCategoryOrder);
    if (expectedOrder.isEmpty) return;
    final productCubit = widget.onHomeOrderPersisted == null
        ? context.read<ProductCubit>()
        : null;
    setState(() => _savingHomeOrder = true);
    var serverConfirmed = false;
    try {
      final current = _current;
      if (current == null) throw const FormatException('Ordering is not loaded');
      await _repository.updateHomeCategoryOrder(expectedOrder,
          storageRevision: current.homeOrderingRevision,
          supportsConcurrency: current.supportsConcurrency);
      final refreshed = await _repository.fetchBrandCategoryLayout();
      final persistedCategories = [...refreshed.availableCategories]
        ..sort((a, b) {
          if (a.menuOrder != b.menuOrder) {
            return a.menuOrder.compareTo(b.menuOrder);
          }
          return a.name.compareTo(b.name);
        });
      final persistedOrder = persistedCategories
          .map((item) => item.id)
          .where((id) => id > 0)
          .toList(growable: false);
      if (!listEquals(persistedOrder, expectedOrder)) {
        throw const FormatException(
          'Home category ordering persistence verification failed',
        );
      }
      serverConfirmed = true;
      if (widget.onHomeOrderPersisted != null) {
        await widget.onHomeOrderPersisted!();
      } else {
        await productCubit!.refresh(forceRemote: true);
        final actualIds = productCubit.state.categories
            .map((category) => category.id)
            .where((id) => id > 0)
            .toList(growable: false);
        final actualSet = actualIds.toSet();
        final expectedVisibleOrder = expectedOrder
            .where(actualSet.contains)
            .toList(growable: false);
        if (actualIds.isEmpty || !listEquals(actualIds, expectedVisibleOrder)) {
          throw const FormatException(
            'Home category ordering client refresh verification failed',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _current = refreshed;
        _homeCategoryOrder = persistedOrder;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم حفظ ترتيب تصنيفات الواجهة الرئيسية لجميع الأعضاء.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final safeMessage = serverConfirmed
          ? 'تم حفظ الترتيب على الخادم، لكن تعذر تحديث الواجهة الرئيسية الآن. اسحب الصفحة الرئيسية للتحديث.'
          : _orderingErrorMessage(error, 'تعذر حفظ ترتيب تصنيفات الواجهة الرئيسية حالياً.');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(safeMessage)));
    } finally {
      if (mounted) setState(() => _savingHomeOrder = false);
    }
  }

  void _previewHomeCategoryOrder() {
    final current = _current;
    if (current == null) return;
    final categories = _orderedCategories(
      current.availableCategories,
      _homeCategoryOrder,
    );
    showDialog<void>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('معاينة ترتيب الواجهة الرئيسية'),
          content: SizedBox(
            width: 420,
            height: 560,
            child: GridView.builder(
              itemCount: categories.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.78,
              ),
              itemBuilder: (context, index) {
                final category = categories[index];
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4E7EC)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: <Widget>[
                        Align(
                          alignment: AlignmentDirectional.topStart,
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              color: Color(0xFFD31225),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: category.imageUrl.isEmpty
                                ? const ColoredBox(
                                    color: Color(0xFFF2F4F7),
                                    child: Center(
                                      child: Icon(Icons.category_rounded),
                                    ),
                                  )
                                : AppNetworkImage(
                                    imageUrl: category.imageUrl,
                                    fit: BoxFit.contain,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          category.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminModuleScaffold(
      title: 'تصنيفات العلامات التجارية',
      body: FutureBuilder<AdminBrandCategoryLayoutModel>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final safeMessage = ApiContract.safeMessageFromException(
              snapshot.error ?? const FormatException('unknown'),
              fallback: 'تعذر تحميل تصنيفات العلامات التجارية حالياً.',
            );
            return AdminScreenError(
              message: safeMessage,
              onRetry: () => setState(() => _future = _load()),
            );
          }

          final current = _current ?? snapshot.data;
          if (current == null) {
            return const AdminScreenEmpty(
              label: 'لا توجد بيانات قابلة للإدارة.',
            );
          }

          final hasBrands = current.availableBrands.isNotEmpty;
          final selectedBrandSlug = hasBrands
              ? (_selectedBrandSlug ?? current.availableBrands.first.slug)
              : '';
          final selectedBrand = hasBrands
              ? current.availableBrands.firstWhere(
                  (brand) => brand.slug == selectedBrandSlug,
                  orElse: () => current.availableBrands.first,
                )
              : null;
          final entry = selectedBrand == null
              ? null
              : _entryFor(selectedBrand.slug);
          final categories = entry == null
              ? const <AdminTermModel>[]
              : _orderedCategories(
                  current.availableCategories,
                  entry.categoryIds,
                );
          final homeCategories = _orderedCategories(
            current.availableCategories,
            _homeCategoryOrder,
          );

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 92, 16, 24),
            children: <Widget>[
              _HomeCategoryOrderingSection(
                items: homeCategories,
                orderedIds: _homeCategoryOrder,
                onChanged: (ids) => setState(() {
                  _homeCategoryOrder = ids;
                }),
                onPreview: _previewHomeCategoryOrder,
                onSave: _savingHomeOrder ? null : _saveHomeCategoryOrder,
                saving: _savingHomeOrder,
              ),
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 18),
              const AdminSectionCard(
                child: Text(
                  'اختر علامة تجارية ثم رتّب التصنيفات التي ستظهر داخل صفحة العلامة في التطبيق. عند ترك القائمة فارغة يستخدم التطبيق التصنيفات المحسوبة من منتجات العلامة.',
                  style: TextStyle(fontWeight: FontWeight.w800, height: 1.5),
                ),
              ),
              const SizedBox(height: 12),
              if (!hasBrands)
                const AdminScreenEmpty(
                  label: 'لا توجد علامات تجارية قابلة للإدارة.',
                )
              else ...<Widget>[
                AdminSectionCard(
                  child: DropdownButtonFormField<String>(
                    initialValue: selectedBrand!.slug,
                    decoration: const InputDecoration(
                      labelText: 'العلامة التجارية',
                    ),
                    items: current.availableBrands
                        .map(
                          (brand) => DropdownMenuItem<String>(
                            value: brand.slug,
                            child: Text(brand.name),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (value) {
                      if (value == null || value.isEmpty) return;
                      setState(() => _selectedBrandSlug = value);
                    },
                  ),
                ),
                const SizedBox(height: 12),
                _OrderingSection<AdminTermModel>(
                  title: 'تصنيفات ${selectedBrand.name}',
                  items: categories,
                  selectedIds: entry!.categoryIds,
                  idOf: (item) => item.id,
                  labelOf: (item) => item.name,
                  onChanged: (ids) =>
                      _updateEntry(entry.copyWith(categoryIds: ids)),
                ),
                const SizedBox(height: 12),
                _VisibilitySection<AdminTermModel>(
                  title: 'إخفاء تصنيفات داخل ${selectedBrand.name}',
                  helperText:
                      'الإخفاء هنا خاص بصفحة هذه العلامة فقط ولا يغيّر ظهور التصنيف العام.',
                  items: categories,
                  hiddenIds: entry.hiddenCategoryIds,
                  idOf: (item) => item.id,
                  labelOf: (item) => item.name,
                  onChanged: (ids) =>
                      _updateEntry(entry.copyWith(hiddenCategoryIds: ids)),
                ),
                const SizedBox(height: 12),
                if (entry.updatedAt.isNotEmpty)
                  Text(
                    'آخر تحديث: ${entry.updatedAt}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF667085),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ التصنيفات'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _HomeCategoryOrderingSection extends StatelessWidget {
  const _HomeCategoryOrderingSection({
    required this.items,
    required this.orderedIds,
    required this.onChanged,
    required this.onPreview,
    required this.onSave,
    required this.saving,
  });

  final List<AdminTermModel> items;
  final List<int> orderedIds;
  final ValueChanged<List<int>> onChanged;
  final VoidCallback onPreview;
  final VoidCallback? onSave;
  final bool saving;

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= orderedIds.length) return;
    final next = List<int>.from(orderedIds);
    final id = next.removeAt(index);
    next.insert(target, id);
    onChanged(next);
  }

  void _moveToPosition(int itemId, int position) {
    if (position < 1 || position > orderedIds.length) return;
    final oldIndex = orderedIds.indexOf(itemId);
    if (oldIndex < 0) return;
    final newIndex = position - 1;
    if (oldIndex == newIndex) return;
    final next = List<int>.from(orderedIds);
    final id = next.removeAt(oldIndex);
    next.insert(newIndex, id);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return AdminSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'ترتيب تصنيفات الواجهة الرئيسية',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          const Text(
            'اكتب رقم المركز مباشرة، أو اسحب التصنيفات، أو استخدم الأسهم. يُحفظ الترتيب مركزياً ويظهر لجميع الأعضاء بعد المزامنة، دون أن يغيّر ترتيب تصنيفات كل علامة تجارية.',
            style: TextStyle(
              color: Color(0xFF667085),
              fontWeight: FontWeight.w700,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'لا توجد تصنيفات متاحة حالياً.',
                textAlign: TextAlign.center,
              ),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              onReorderItem: (oldIndex, newIndex) {
                final next = List<int>.from(orderedIds);
                final id = next.removeAt(oldIndex);
                next.insert(newIndex, id);
                onChanged(next);
              },
              itemBuilder: (context, index) {
                final item = items[index];
                return Card(
                  key: ValueKey<String>('home_category_order_${item.id}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  elevation: 0,
                  color: const Color(0xFFF8FAFC),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFFE4E7EC)),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsetsDirectional.fromSTEB(
                      10,
                      4,
                      6,
                      4,
                    ),
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _OrderNumberField(
                          key: ValueKey<String>(
                            'home_category_position_${item.id}',
                          ),
                          position: index + 1,
                          maxPosition: items.length,
                          categoryName: item.name,
                          onPositionChanged: (position) =>
                              _moveToPosition(item.id, position),
                        ),
                        const SizedBox(width: 8),
                        SizedBox.square(
                          dimension: 46,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: item.imageUrl.isEmpty
                                ? const ColoredBox(
                                    color: Color(0xFFEFF2F5),
                                    child: Icon(Icons.category_rounded),
                                  )
                                : AppNetworkImage(
                                    imageUrl: item.imageUrl,
                                    fit: BoxFit.contain,
                                  ),
                          ),
                        ),
                      ],
                    ),
                    title: Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        IconButton(
                          tooltip: 'تحريك للأعلى',
                          onPressed: index == 0 ? null : () => _move(index, -1),
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        ),
                        IconButton(
                          tooltip: 'تحريك للأسفل',
                          onPressed: index == items.length - 1
                              ? null
                              : () => _move(index, 1),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        const Icon(Icons.drag_handle_rounded),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.end,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: items.isEmpty ? null : onPreview,
                icon: const Icon(Icons.visibility_rounded),
                label: const Text('معاينة الترتيب'),
              ),
              FilledButton.icon(
                onPressed: items.isEmpty ? null : onSave,
                icon: const Icon(Icons.save_rounded),
                label: Text(saving ? 'جارٍ الحفظ...' : 'حفظ الترتيب'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OrderNumberField extends StatefulWidget {
  const _OrderNumberField({
    super.key,
    required this.position,
    required this.maxPosition,
    required this.categoryName,
    required this.onPositionChanged,
  });

  final int position;
  final int maxPosition;
  final String categoryName;
  final ValueChanged<int> onPositionChanged;

  @override
  State<_OrderNumberField> createState() => _OrderNumberFieldState();
}

class _OrderNumberFieldState extends State<_OrderNumberField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.position}');
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant _OrderNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && oldWidget.position != widget.position) {
      _setCurrentPosition();
    }
  }

  void _handleFocusChange() {
    if (_focusNode.hasFocus) {
      _selectAll();
    } else {
      _setCurrentPosition();
    }
  }

  void _selectAll() {
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  void _setCurrentPosition() {
    final text = '${widget.position}';
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _commitPosition(String value) {
    final position = int.tryParse(value);
    if (position == null || position < 1 || position > widget.maxPosition) {
      _setCurrentPosition();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('أدخل رقماً بين 1 و${widget.maxPosition}.')),
      );
      _focusNode.unfocus();
      return;
    }
    widget.onPositionChanged(position);
    _focusNode.unfocus();
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_handleFocusChange)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxDigits = '${widget.maxPosition}'.length;
    final dimension = maxDigits >= 3 ? 44.0 : 38.0;
    return SizedBox.square(
      dimension: dimension,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xFFD31225),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            textAlign: TextAlign.center,
            textAlignVertical: TextAlignVertical.center,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
            cursorColor: Colors.white,
            decoration: const InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              fillColor: Colors.transparent,
              isCollapsed: true,
              contentPadding: EdgeInsets.zero,
              counterText: '',
            ),
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(maxDigits),
            ],
            onTap: _selectAll,
            onSubmitted: _commitPosition,
          ),
        ),
      ),
    );
  }
}

class _OrderingSection<T> extends StatelessWidget {
  const _OrderingSection({
    required this.title,
    required this.items,
    required this.selectedIds,
    required this.idOf,
    required this.labelOf,
    required this.onChanged,
  });

  final String title;
  final List<T> items;
  final List<int> selectedIds;
  final int Function(T item) idOf;
  final String Function(T item) labelOf;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final selectedItems = items
        .where((item) => selectedIds.contains(idOf(item)))
        .toList();
    final unselectedItems = items
        .where((item) => !selectedIds.contains(idOf(item)))
        .toList();

    return AdminSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            onReorderItem: (oldIndex, newIndex) {
              final next = [...selectedIds];
              final item = next.removeAt(oldIndex);
              next.insert(newIndex, item);
              onChanged(next);
            },
            children: selectedItems
                .map(
                  (item) => ListTile(
                    key: ValueKey(idOf(item)),
                    leading: const Icon(Icons.drag_handle_rounded),
                    title: Text(labelOf(item)),
                    trailing: IconButton(
                      onPressed: () => onChanged(
                        selectedIds.where((id) => id != idOf(item)).toList(),
                      ),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                  ),
                )
                .toList(),
          ),
          const Divider(height: 24),
          const Text(
            'إضافة عناصر',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: unselectedItems.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = unselectedItems[index];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(labelOf(item)),
                  trailing: IconButton(
                    onPressed: () => onChanged([...selectedIds, idOf(item)]),
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductOrderingSection extends StatefulWidget {
  const _ProductOrderingSection({
    required this.title,
    required this.items,
    required this.selectedIds,
    required this.emptyLabel,
    required this.onChanged,
  });

  final String title;
  final List<AdminProductOrderOptionModel> items;
  final List<int> selectedIds;
  final String emptyLabel;
  final ValueChanged<List<int>> onChanged;

  @override
  State<_ProductOrderingSection> createState() =>
      _ProductOrderingSectionState();
}

class _ProductOrderingSectionState extends State<_ProductOrderingSection> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final byId = <int, AdminProductOrderOptionModel>{
      for (final item in widget.items) item.id: item,
    };
    final selectedItems = widget.selectedIds
        .map((id) => byId[id])
        .whereType<AdminProductOrderOptionModel>()
        .toList(growable: false);
    final query = _searchController.text.trim().toLowerCase();
    final availableItems = widget.items
        .where((item) => !widget.selectedIds.contains(item.id))
        .where(
          (item) =>
              query.isEmpty ||
              item.name.toLowerCase().contains(query) ||
              '${item.id}'.contains(query),
        )
        .toList(growable: false);

    return AdminSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '${widget.selectedIds.length} مختار',
                style: const TextStyle(
                  color: Color(0xFF667085),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (selectedItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(widget.emptyLabel),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: selectedItems.length,
              onReorderItem: (oldIndex, newIndex) {
                final next = [...widget.selectedIds];
                final id = next.removeAt(oldIndex);
                next.insert(newIndex, id);
                widget.onChanged(next);
              },
              itemBuilder: (context, index) {
                final item = selectedItems[index];
                return ListTile(
                  key: ValueKey<String>('selected_${widget.title}_${item.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: _ProductOptionImage(item.imageUrl),
                  title: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('ID: ${item.id}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'إزالة',
                        onPressed: () => widget.onChanged(
                          widget.selectedIds
                              .where((id) => id != item.id)
                              .toList(growable: false),
                        ),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      ),
                      const Icon(Icons.drag_handle_rounded),
                    ],
                  ),
                );
              },
            ),
          const Divider(height: 28),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'ابحث لإضافة منتج',
              hintText: 'اسم المنتج أو ID',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'مسح البحث',
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          if (availableItems.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('لا توجد منتجات مطابقة للبحث.'),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: availableItems.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = availableItems[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _ProductOptionImage(item.imageUrl),
                    title: Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('ID: ${item.id}'),
                    trailing: IconButton(
                      tooltip: 'إضافة',
                      onPressed: () =>
                          widget.onChanged([...widget.selectedIds, item.id]),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ProductOptionImage extends StatelessWidget {
  const _ProductOptionImage(this.imageUrl);

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 44,
        height: 44,
        child: imageUrl.trim().isEmpty
            ? const ColoredBox(
                color: Color(0xFFF1F4F8),
                child: Icon(Icons.inventory_2_outlined),
              )
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: Color(0xFFF1F4F8),
                  child: Icon(Icons.broken_image_outlined),
                ),
              ),
      ),
    );
  }
}

class _VisibilitySection<T> extends StatelessWidget {
  const _VisibilitySection({
    required this.title,
    required this.helperText,
    required this.items,
    required this.hiddenIds,
    this.lockedHiddenIds = const <int>[],
    required this.idOf,
    required this.labelOf,
    required this.onChanged,
  });

  final String title;
  final String helperText;
  final List<T> items;
  final List<int> hiddenIds;
  final List<int> lockedHiddenIds;
  final int Function(T item) idOf;
  final String Function(T item) labelOf;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final hiddenSet = hiddenIds.toSet();
    final lockedHiddenSet = lockedHiddenIds.toSet();
    final effectiveHiddenSet = <int>{...hiddenSet, ...lockedHiddenSet};
    final visibleCount = items
        .where((item) => !effectiveHiddenSet.contains(idOf(item)))
        .length;

    return AdminSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            helperText,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF667085),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'الظاهر الآن: $visibleCount من ${items.length}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          ...items.map((item) {
            final id = idOf(item);
            final isLocked = lockedHiddenSet.contains(id);
            final isVisible = !effectiveHiddenSet.contains(id);
            return SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: isVisible,
              title: Text(labelOf(item)),
              subtitle: Text(
                isLocked
                    ? 'مخفي من إعداد آخر'
                    : (isVisible ? 'ظاهر في التطبيق' : 'مخفي من التطبيق'),
              ),
              onChanged: isLocked
                  ? null
                  : (value) {
                      final next = hiddenSet.toSet();
                      if (value) {
                        next.remove(id);
                      } else {
                        next.add(id);
                      }
                      onChanged(
                        items
                            .map(idOf)
                            .where(next.contains)
                            .toList(growable: false),
                      );
                    },
            );
          }),
        ],
      ),
    );
  }
}
