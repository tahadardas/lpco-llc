import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/services/data/models/service_content_model.dart';

void main() {
  test('service page parses dynamic content, assets, and feedback schema', () {
    final page = ServicePageDetails.fromJson(<String, dynamic>{
      'api_version': 2,
      'id': 42,
      'key': 'custom-42',
      'title': 'خدمة جديدة',
      'layout': 'centered_media',
      'content': <String, dynamic>{
        'html': '<p>نص من WordPress</p>',
        'intro_html': '<p>مقدمة</p>',
        'cards': <Map<String, dynamic>>[
          <String, dynamic>{
            'title': 'بطاقة',
            'emoji': '⭐',
            'icon_type': 'image',
            'icon_url': 'https://example.com/brand.png',
            'description_html': '<p>وصف</p>',
          },
        ],
        'assets': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'pdf',
            'url': 'https://example.com/file.pdf',
            'proxy_url': 'https://example.com/wp-json/asset?url=file.pdf',
            'title': 'ملف',
          },
        ],
        'form': <String, dynamic>{
          'enabled': true,
          'endpoint': 'https://example.com/wp-json/feedback',
          'kinds': <Map<String, dynamic>>[
            <String, dynamic>{'value': 'complaint', 'label': 'شكوى'},
          ],
          'fields': <Map<String, dynamic>>[
            <String, dynamic>{
              'key': 'name',
              'label': 'الاسم',
              'required': true,
              'max_length': 100,
            },
          ],
        },
      },
    });

    expect(page.key, 'custom-42');
    expect(page.layout, 'centered_media');
    expect(page.content.cards.single.title, 'بطاقة');
    expect(page.content.cards.single.usesImageIcon, isTrue);
    expect(page.content.cards.single.iconUrl, 'https://example.com/brand.png');
    expect(page.content.assets.single.isPdf, isTrue);
    expect(page.content.form.enabled, isTrue);
    expect(page.content.form.fields.single.required, isTrue);
  });

  test('offer detail uses explicit state and legacy content fallback', () {
    final legacy = ServicePageDetails.fromJson(<String, dynamic>{
      'api_version': 3,
      'key': 'offers',
      'title': 'عروضات مستمرة',
      'content': <String, dynamic>{'intro_html': '<p>عرض حالي</p>'},
    });
    final inactive = ServicePageDetails.fromJson(<String, dynamic>{
      'api_version': 4,
      'key': 'offers',
      'title': 'عروضات مستمرة',
      'highlight': <String, dynamic>{'active': false},
      'content': <String, dynamic>{'intro_html': '<p>محتوى محفوظ</p>'},
    });

    expect(legacy.offerEffectsActive, isTrue);
    expect(inactive.offerEffectsActive, isFalse);
  });

  test('parses protected binary assets and access revision', () {
    final page = ServicePageDetails.fromJson(<String, dynamic>{
      'api_version': 6,
      'access_revision': 19,
      'key': 'discounts',
      'title': 'الحسومات',
      'content': <String, dynamic>{
        'assets': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 77,
            'type': 'pdf',
            'url':
                'https://lpco-llc.com/wp-json/lpco-services/v1/protected-assets/uuid',
            'proxy_url':
                'https://lpco-llc.com/wp-json/lpco-services/v1/protected-assets/uuid',
            'download_url':
                'https://lpco-llc.com/wp-json/lpco-services/v1/protected-assets/uuid?download=1',
            'title': 'كشف خاص',
            'mime': 'application/pdf',
            'size': 2048,
            'delivery': 'binary',
            'protected': true,
          },
        ],
      },
    });

    final asset = page.content.assets.single;
    expect(page.accessRevision, 19);
    expect(asset.id, 77);
    expect(asset.isBinaryDelivery, isTrue);
    expect(asset.isPdf, isTrue);
    expect(asset.mime, 'application/pdf');
    expect(asset.size, 2048);
    expect(asset.downloadUrl, endsWith('download=1'));
  });
}
