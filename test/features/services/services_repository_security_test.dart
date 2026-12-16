import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/services/data/models/service_content_model.dart';
import 'package:lpco_llc/features/services/data/repositories/services_repository.dart';

void main() {
  group('ServicesRepository authenticated endpoint policy', () {
    test('rejects a cross-origin detail URL before sending a request', () {
      final repository = ServicesRepository();

      expect(
        repository.getPage(
          'discounts',
          detailUrl:
              'https://attacker.example/wp-json/lpco-services/v1/pages/1',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a protected asset URL outside the services API', () {
      final repository = ServicesRepository();
      const asset = ServiceContentAsset(
        type: 'pdf',
        url: 'https://lpco-llc.com/wp-json/wp/v2/media/77',
        proxyUrl: '',
        title: 'كشف خاص',
        delivery: 'binary',
        protected: true,
      );

      expect(repository.loadAsset(asset), throwsA(isA<FormatException>()));
    });

    test('rejects a feedback endpoint with embedded credentials', () {
      final repository = ServicesRepository();

      expect(
        repository.submitFeedback(
          endpoint:
              'https://user:secret@lpco-llc.com/wp-json/lpco-services/v1/feedback',
          kind: 'complaint',
          values: const <String, String>{'details': 'test'},
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
