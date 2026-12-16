import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:lpco_llc/core/config/app_config.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:lpco_llc/features/services/data/models/service_content_model.dart';
import 'package:lpco_llc/features/services/data/models/service_page_model.dart';

class ServicesRepository {
  static const String _directoryPath = '/lpco-services/v1/pages';

  final DioClient _client;

  ServicesRepository({DioClient? client}) : _client = client ?? DioClient();

  Future<ServiceDirectory> getDirectory() async {
    final response = await _client.dio.get<dynamic>(
      _directoryPath,
      queryParameters: <String, dynamic>{
        '_t': DateTime.now().millisecondsSinceEpoch,
      },
      options: _client.buildNoCacheOptions(),
    );

    final payload = _asMap(response.data);
    final directory = ServiceDirectory.fromJson(payload);
    if (directory.pages.isEmpty) {
      throw const FormatException('لا توجد خدمات منشورة حالياً.');
    }
    return directory;
  }

  Future<ServicePageDetails> getPage(
    String key, {
    int pageId = 0,
    String detailUrl = '',
  }) async {
    final normalizedKey = key.trim();
    if (normalizedKey.isEmpty) {
      throw const FormatException('معرّف صفحة الخدمة غير صالح.');
    }
    final endpoint = pageId > 0
        ? '/lpco-services/v1/pages/$pageId'
        : detailUrl.trim().isNotEmpty
        ? _trustedServiceEndpoint(detailUrl)
        : '/lpco-services/v1/pages/${Uri.encodeComponent(normalizedKey)}';
    final response = await _client.dio.get<dynamic>(
      endpoint,
      queryParameters: <String, dynamic>{
        '_t': DateTime.now().millisecondsSinceEpoch,
      },
      options: _client.buildNoCacheOptions(),
    );
    final page = ServicePageDetails.fromJson(_asMap(response.data));
    if (page.key.isEmpty || page.title.isEmpty) {
      throw const FormatException('محتوى صفحة الخدمة غير صالح.');
    }
    return page;
  }

  Future<ServiceAssetBytes> loadAsset(ServiceContentAsset asset) async {
    if (asset.isBinaryDelivery) {
      final endpoint = _trustedServiceEndpoint(
        asset.proxyUrl.isNotEmpty ? asset.proxyUrl : asset.url,
      );
      final response = await _client.dio.get<List<int>>(
        endpoint,
        options: _client.buildNoCacheOptions().copyWith(
          responseType: ResponseType.bytes,
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('الملف فارغ أو غير متاح.');
      }
      return ServiceAssetBytes(
        bytes: Uint8List.fromList(bytes),
        mime: response.headers.value(Headers.contentTypeHeader) ?? asset.mime,
        filename: _responseFilename(response.headers) ?? asset.title,
      );
    }

    if (asset.proxyUrl.isNotEmpty) {
      final endpoint = _trustedServiceEndpoint(asset.proxyUrl);
      final response = await _client.dio.get<dynamic>(
        endpoint,
        options: _client.buildNoCacheOptions(),
      );
      final payload = _asMap(response.data);
      final encoded = payload['data_base64']?.toString() ?? '';
      if (encoded.isEmpty) {
        throw const FormatException('بيانات الملف غير متاحة.');
      }
      return ServiceAssetBytes(
        bytes: base64Decode(encoded),
        mime: payload['mime']?.toString() ?? '',
        filename: payload['filename']?.toString() ?? asset.title,
      );
    }

    final options = _client
        .buildNoCacheOptions(skipAuth: true, skipDeviceToken: true)
        .copyWith(responseType: ResponseType.bytes);
    final response = await _client.dio.get<List<int>>(
      asset.url,
      options: options,
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('الملف فارغ أو غير متاح.');
    }
    return ServiceAssetBytes(
      bytes: Uint8List.fromList(bytes),
      mime: response.headers.value(Headers.contentTypeHeader) ?? '',
      filename: asset.title,
    );
  }

  Future<int> submitFeedback({
    required String endpoint,
    required String kind,
    required Map<String, String> values,
    ServiceFeedbackUpload? attachment,
    String attachmentField = 'image',
  }) async {
    if (endpoint.trim().isEmpty) {
      throw const FormatException('خدمة إرسال الطلب غير متاحة.');
    }
    final trustedEndpoint = _trustedServiceEndpoint(endpoint);
    final fields = <String, dynamic>{'kind': kind, ...values, 'website': ''};
    final data = attachment == null
        ? fields
        : FormData.fromMap(<String, dynamic>{
            ...fields,
            attachmentField: MultipartFile.fromBytes(
              attachment.bytes,
              filename: attachment.filename,
              contentType: DioMediaType.parse(attachment.mimeType),
            ),
          });
    final response = await _client.dio.post<dynamic>(
      trustedEndpoint,
      data: data,
      options: _client.buildNoCacheOptions(),
    );
    final payload = _asMap(response.data);
    if (payload['success'] != true) {
      throw const FormatException('تعذر إرسال الطلب.');
    }
    return (payload['reference'] as num?)?.toInt() ?? 0;
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    if (data is String) {
      final normalized = data.replaceFirst('\uFEFF', '').trim();
      final decoded = jsonDecode(normalized);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    }
    throw const FormatException('استجابة مركز الخدمات غير صالحة.');
  }

  String _trustedServiceEndpoint(String endpoint) {
    final candidate = Uri.tryParse(endpoint.trim());
    final apiBase = Uri.tryParse(AppConfig.wpApiBase);
    if (candidate == null || apiBase == null) {
      throw const FormatException('عنوان مركز الخدمات غير صالح.');
    }
    final resolved = candidate.hasScheme
        ? candidate
        : apiBase.resolveUri(candidate);
    final restRoute = resolved.queryParameters['rest_route'] ?? '';
    final isServicesRoute =
        resolved.path.startsWith('/wp-json/lpco-services/') ||
        restRoute.startsWith('/lpco-services/');
    if (resolved.scheme != apiBase.scheme ||
        resolved.userInfo.isNotEmpty ||
        resolved.host.toLowerCase() != apiBase.host.toLowerCase() ||
        resolved.port != apiBase.port ||
        !isServicesRoute) {
      throw const FormatException('عنوان مركز الخدمات غير موثوق.');
    }
    return resolved.toString();
  }

  String? _responseFilename(Headers headers) {
    final disposition = headers.value('content-disposition') ?? '';
    final encoded = RegExp(
      r'''filename\*?=(?:UTF-8''|\")?([^\";]+)''',
      caseSensitive: false,
    ).firstMatch(disposition)?.group(1);
    if (encoded == null || encoded.trim().isEmpty) return null;
    return Uri.decodeComponent(encoded.trim().replaceAll('"', ''));
  }
}
