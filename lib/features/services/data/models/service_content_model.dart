import 'dart:typed_data';

class ServicePageDetails {
  final int apiVersion;
  final int accessRevision;
  final int id;
  final String key;
  final String slug;
  final String title;
  final String emoji;
  final int order;
  final String modifiedGmt;
  final String contentVersion;
  final String layout;
  final bool highlightConfigured;
  final bool highlightActive;
  final String highlightLabel;
  final ServiceContent content;

  const ServicePageDetails({
    required this.apiVersion,
    this.accessRevision = 0,
    required this.id,
    required this.key,
    required this.slug,
    required this.title,
    required this.emoji,
    required this.order,
    required this.modifiedGmt,
    required this.contentVersion,
    required this.layout,
    this.highlightConfigured = false,
    this.highlightActive = false,
    this.highlightLabel = '',
    required this.content,
  });

  factory ServicePageDetails.fromJson(Map<String, dynamic> json) {
    final rawHighlight = json['highlight'];
    final highlight = rawHighlight is Map
        ? Map<String, dynamic>.from(rawHighlight)
        : const <String, dynamic>{};
    return ServicePageDetails(
      apiVersion: (json['api_version'] as num?)?.toInt() ?? 1,
      accessRevision: (json['access_revision'] as num?)?.toInt() ?? 0,
      id: (json['id'] as num?)?.toInt() ?? 0,
      key: _text(json['key']),
      slug: _text(json['slug']),
      title: _text(json['title']),
      emoji: _text(json['emoji']),
      order: (json['order'] as num?)?.toInt() ?? 0,
      modifiedGmt: _text(json['modified_gmt']),
      contentVersion: _text(json['content_version']),
      layout: _text(json['layout'], fallback: 'standard'),
      highlightConfigured: rawHighlight is Map,
      highlightActive: highlight['active'] == true,
      highlightLabel: _text(highlight['label'], fallback: 'عرض جديد'),
      content: ServiceContent.fromJson(_map(json['content'])),
    );
  }

  bool get offerEffectsActive {
    if (key != 'offers') return false;
    if (highlightConfigured) return highlightActive;
    return apiVersion < 4 &&
        (content.html.isNotEmpty ||
            content.introHtml.isNotEmpty ||
            content.cards.isNotEmpty);
  }
}

class ServiceContent {
  final String html;
  final String introHtml;
  final List<ServiceContentCard> cards;
  final List<ServiceContentAsset> assets;
  final ServiceFeedbackForm form;

  const ServiceContent({
    required this.html,
    required this.introHtml,
    required this.cards,
    required this.assets,
    required this.form,
  });

  factory ServiceContent.fromJson(Map<String, dynamic> json) {
    return ServiceContent(
      html: _text(json['html']),
      introHtml: _text(json['intro_html']),
      cards: _listOfMaps(
        json['cards'],
      ).map(ServiceContentCard.fromJson).toList(growable: false),
      assets: _listOfMaps(json['assets'])
          .map(ServiceContentAsset.fromJson)
          .where((asset) => asset.url.isNotEmpty)
          .toList(growable: false),
      form: ServiceFeedbackForm.fromJson(_map(json['form'])),
    );
  }
}

class ServiceContentCard {
  final String title;
  final String emoji;
  final String iconType;
  final String iconUrl;
  final String descriptionHtml;
  final String url;
  final String imageUrl;

  const ServiceContentCard({
    required this.title,
    required this.emoji,
    this.iconType = 'emoji',
    this.iconUrl = '',
    required this.descriptionHtml,
    required this.url,
    required this.imageUrl,
  });

  factory ServiceContentCard.fromJson(Map<String, dynamic> json) {
    return ServiceContentCard(
      title: _text(json['title']),
      emoji: _text(json['emoji']),
      iconType: _text(json['icon_type']).toLowerCase() == 'image'
          ? 'image'
          : 'emoji',
      iconUrl: _text(json['icon_url']),
      descriptionHtml: _text(json['description_html']),
      url: _text(json['url']),
      imageUrl: _text(json['image_url']),
    );
  }

  bool get usesImageIcon => iconType == 'image' && iconUrl.isNotEmpty;
}

class ServiceContentAsset {
  final int id;
  final String type;
  final String url;
  final String proxyUrl;
  final String downloadUrl;
  final String title;
  final String mime;
  final int size;
  final String delivery;
  final bool protected;

  const ServiceContentAsset({
    this.id = 0,
    required this.type,
    required this.url,
    required this.proxyUrl,
    this.downloadUrl = '',
    required this.title,
    this.mime = '',
    this.size = 0,
    this.delivery = '',
    this.protected = false,
  });

  factory ServiceContentAsset.fromJson(Map<String, dynamic> json) {
    return ServiceContentAsset(
      id: (json['id'] as num?)?.toInt() ?? 0,
      type: _text(json['type'], fallback: 'file').toLowerCase(),
      url: _text(json['url']),
      proxyUrl: _text(json['proxy_url']),
      downloadUrl: _text(json['download_url']),
      title: _text(json['title']),
      mime: _text(json['mime']),
      size: (json['size'] as num?)?.toInt() ?? 0,
      delivery: _text(json['delivery']).toLowerCase(),
      protected: json['protected'] == true,
    );
  }

  bool get isPdf => type == 'pdf';
  bool get isImage => type == 'image';
  bool get isBinaryDelivery => protected || delivery == 'binary';
}

class ServiceFeedbackForm {
  final bool enabled;
  final String endpoint;
  final String intro;
  final String privacy;
  final String submitLabel;
  final String successMessage;
  final List<ServiceFeedbackKind> kinds;
  final List<ServiceFeedbackField> fields;
  final ServiceFeedbackAttachmentConfig attachment;

  const ServiceFeedbackForm({
    required this.enabled,
    required this.endpoint,
    required this.intro,
    required this.privacy,
    required this.submitLabel,
    required this.successMessage,
    required this.kinds,
    required this.fields,
    this.attachment = const ServiceFeedbackAttachmentConfig.disabled(),
  });

  factory ServiceFeedbackForm.fromJson(Map<String, dynamic> json) {
    return ServiceFeedbackForm(
      enabled: json['enabled'] == true,
      endpoint: _text(json['endpoint']),
      intro: _text(json['intro']),
      privacy: _text(json['privacy']),
      submitLabel: _text(json['submit_label'], fallback: 'إرسال'),
      successMessage: _text(json['success_message']),
      kinds: _listOfMaps(json['kinds'])
          .map(ServiceFeedbackKind.fromJson)
          .where((kind) => kind.value.isNotEmpty)
          .toList(growable: false),
      fields: _listOfMaps(json['fields'])
          .map(ServiceFeedbackField.fromJson)
          .where((field) => field.key.isNotEmpty)
          .toList(growable: false),
      attachment: ServiceFeedbackAttachmentConfig.fromJson(
        _map(json['attachment']),
      ),
    );
  }
}

class ServiceFeedbackAttachmentConfig {
  final bool enabled;
  final String field;
  final int maxBytes;
  final List<String> mimeTypes;

  const ServiceFeedbackAttachmentConfig({
    required this.enabled,
    required this.field,
    required this.maxBytes,
    required this.mimeTypes,
  });

  const ServiceFeedbackAttachmentConfig.disabled()
    : enabled = false,
      field = 'image',
      maxBytes = 5 * 1024 * 1024,
      mimeTypes = const <String>['image/jpeg', 'image/png', 'image/webp'];

  factory ServiceFeedbackAttachmentConfig.fromJson(Map<String, dynamic> json) {
    final rawMimeTypes = json['mime_types'];
    return ServiceFeedbackAttachmentConfig(
      enabled: json['enabled'] == true,
      field: _text(json['field'], fallback: 'image'),
      maxBytes: (json['max_bytes'] as num?)?.toInt() ?? 5 * 1024 * 1024,
      mimeTypes: rawMimeTypes is List
          ? rawMimeTypes
                .map(_text)
                .where((value) => value.isNotEmpty)
                .toList(growable: false)
          : const <String>['image/jpeg', 'image/png', 'image/webp'],
    );
  }
}

class ServiceFeedbackUpload {
  final Uint8List bytes;
  final String filename;
  final String mimeType;

  const ServiceFeedbackUpload({
    required this.bytes,
    required this.filename,
    required this.mimeType,
  });
}

class ServiceFeedbackKind {
  final String value;
  final String label;

  const ServiceFeedbackKind({required this.value, required this.label});

  factory ServiceFeedbackKind.fromJson(Map<String, dynamic> json) {
    return ServiceFeedbackKind(
      value: _text(json['value']),
      label: _text(json['label']),
    );
  }
}

class ServiceFeedbackField {
  final String key;
  final String label;
  final String type;
  final bool required;
  final int maxLength;

  const ServiceFeedbackField({
    required this.key,
    required this.label,
    required this.type,
    required this.required,
    required this.maxLength,
  });

  factory ServiceFeedbackField.fromJson(Map<String, dynamic> json) {
    return ServiceFeedbackField(
      key: _text(json['key']),
      label: _text(json['label']),
      type: _text(json['type'], fallback: 'text'),
      required: json['required'] == true,
      maxLength: (json['max_length'] as num?)?.toInt() ?? 400,
    );
  }
}

class ServiceAssetBytes {
  final Uint8List bytes;
  final String mime;
  final String filename;

  const ServiceAssetBytes({
    required this.bytes,
    required this.mime,
    required this.filename,
  });
}

Map<String, dynamic> _map(dynamic value) {
  return value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
}

List<Map<String, dynamic>> _listOfMaps(dynamic value) {
  if (value is! List) return const <Map<String, dynamic>>[];
  return value
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList(growable: false);
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}
