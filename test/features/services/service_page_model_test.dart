import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/services/data/models/service_page_model.dart';

void main() {
  test('service directory keeps API order and three-column setting', () {
    final directory = ServiceDirectory.fromJson(<String, dynamic>{
      'columns': 3,
      'pages': <Map<String, dynamic>>[
        <String, dynamic>{
          'key': 'shipping',
          'title': 'الشحن المجاني',
          'emoji': '🚚',
          'order': 8,
          'url': 'https://lpco-llc.com/shipping/',
        },
        <String, dynamic>{
          'key': 'discounts',
          'title': 'الحسومات',
          'emoji': '💰',
          'order': 2,
          'url': 'https://lpco-llc.com/discounts/',
        },
      ],
    });

    expect(directory.columns, 3);
    expect(directory.pages.map((item) => item.key), <String>[
      'discounts',
      'shipping',
    ]);
  });

  test('service directory accepts v2 entries without a website URL', () {
    final directory = ServiceDirectory.fromJson(<String, dynamic>{
      'api_version': 2,
      'pages': <Map<String, dynamic>>[
        <String, dynamic>{'key': '', 'url': 'https://example.com'},
        <String, dynamic>{
          'key': 'offers',
          'detail_url': 'https://example.com/wp-json/services/offers',
          'icon_type': 'image',
          'icon_url': 'https://example.com/logo.png',
          'highlight': <String, dynamic>{'active': true, 'label': 'عرض جديد'},
        },
        <String, dynamic>{'key': 'quality', 'title': 'ضمان الجودة'},
      ],
    });

    expect(directory.apiVersion, 2);
    expect(directory.pages, hasLength(2));
    expect(directory.pages.map((item) => item.key), <String>[
      'offers',
      'quality',
    ]);
    expect(directory.pages.first.usesImageIcon, isTrue);
    expect(directory.pages.first.highlightActive, isTrue);
    expect(directory.pages.first.highlightLabel, 'عرض جديد');
  });

  test('service directory parses the account-scoped access revision', () {
    final directory = ServiceDirectory.fromJson(<String, dynamic>{
      'api_version': 6,
      'access_revision': 31,
      'columns': 3,
      'pages': <Map<String, dynamic>>[
        <String, dynamic>{'key': 'discounts', 'title': 'الحسومات'},
      ],
    });

    expect(directory.apiVersion, 6);
    expect(directory.accessRevision, 31);
  });

  test(
    'legacy offers stay highlighted until the API supplies an explicit state',
    () {
      final legacy = ServiceDirectory.fromJson(<String, dynamic>{
        'api_version': 3,
        'pages': <Map<String, dynamic>>[
          <String, dynamic>{'key': 'offers', 'title': 'عروضات مستمرة'},
        ],
      });
      final inactive = ServiceDirectory.fromJson(<String, dynamic>{
        'api_version': 4,
        'pages': <Map<String, dynamic>>[
          <String, dynamic>{
            'key': 'offers',
            'title': 'عروضات مستمرة',
            'highlight': <String, dynamic>{'active': false},
          },
        ],
      });

      expect(legacy.pages.single.offerEffectsActive, isTrue);
      expect(inactive.pages.single.offerEffectsActive, isFalse);
    },
  );
}
