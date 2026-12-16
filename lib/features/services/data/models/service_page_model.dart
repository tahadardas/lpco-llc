class ServiceDirectory {
  final int apiVersion;
  final int accessRevision;
  final int columns;
  final List<ServicePageModel> pages;

  const ServiceDirectory({
    this.apiVersion = 1,
    this.accessRevision = 0,
    required this.columns,
    required this.pages,
  });

  factory ServiceDirectory.fromJson(Map<String, dynamic> json) {
    final apiVersion = (json['api_version'] as num?)?.toInt() ?? 1;
    final rawPages = json['pages'];
    final pages = rawPages is List
        ? rawPages
              .whereType<Map>()
              .map(
                (item) => ServicePageModel.fromJson(
                  Map<String, dynamic>.from(item),
                  apiVersion: apiVersion,
                ),
              )
              .where((item) => item.key.isNotEmpty)
              .toList(growable: false)
        : const <ServicePageModel>[];

    pages.sort((a, b) => a.order.compareTo(b.order));

    return ServiceDirectory(
      apiVersion: apiVersion,
      accessRevision: (json['access_revision'] as num?)?.toInt() ?? 0,
      columns: (json['columns'] as num?)?.toInt().clamp(1, 3) ?? 3,
      pages: pages,
    );
  }
}

class ServicePageModel {
  final int apiVersion;
  final int id;
  final String key;
  final String slug;
  final String title;
  final String emoji;
  final String iconType;
  final String iconUrl;
  final int order;
  final String url;
  final String detailUrl;
  final String modifiedGmt;
  final String contentVersion;
  final bool highlightConfigured;
  final bool highlightActive;
  final String highlightLabel;

  const ServicePageModel({
    this.apiVersion = 1,
    this.id = 0,
    required this.key,
    this.slug = '',
    required this.title,
    required this.emoji,
    this.iconType = 'emoji',
    this.iconUrl = '',
    required this.order,
    this.url = '',
    this.detailUrl = '',
    this.modifiedGmt = '',
    this.contentVersion = '',
    this.highlightConfigured = false,
    this.highlightActive = false,
    this.highlightLabel = '',
  });

  factory ServicePageModel.fromJson(
    Map<String, dynamic> json, {
    int apiVersion = 1,
  }) {
    final rawHighlight = json['highlight'];
    final highlight = rawHighlight is Map
        ? Map<String, dynamic>.from(rawHighlight)
        : const <String, dynamic>{};
    return ServicePageModel(
      apiVersion: apiVersion,
      id: (json['id'] as num?)?.toInt() ?? 0,
      key: json['key']?.toString().trim() ?? '',
      slug: json['slug']?.toString().trim() ?? '',
      title: json['title']?.toString().trim() ?? '',
      emoji: json['emoji']?.toString().trim() ?? '',
      iconType: json['icon_type']?.toString().trim().toLowerCase() == 'image'
          ? 'image'
          : 'emoji',
      iconUrl: json['icon_url']?.toString().trim() ?? '',
      order: (json['order'] as num?)?.toInt() ?? 0,
      url: json['url']?.toString().trim() ?? '',
      detailUrl: json['detail_url']?.toString().trim() ?? '',
      modifiedGmt: json['modified_gmt']?.toString().trim() ?? '',
      contentVersion: json['content_version']?.toString().trim() ?? '',
      highlightConfigured: rawHighlight is Map,
      highlightActive: highlight['active'] == true,
      highlightLabel: highlight['label']?.toString().trim() ?? '',
    );
  }

  bool get usesImageIcon => iconType == 'image' && iconUrl.isNotEmpty;

  bool get offerEffectsActive =>
      key == 'offers' &&
      (highlightConfigured ? highlightActive : apiVersion < 4);
}
