import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/network/device_registration_guard.dart';
import 'package:lpco_llc/core/network/dio_client.dart';
import 'package:lpco_llc/features/products/data/repositories/product_repository.dart';

void main() {
  test('refreshes that differ only by the cache buster share a request', () {
    String key(String url) =>
        DioClient.inFlightKeyFor('public', 'GET', Uri.parse(url));
    expect(
      key('https://a.test/x?guest=1&_t=1'),
      key('https://a.test/x?guest=1&_t=2'),
    );
    expect(
      key('https://a.test/x?page=1&_t=1'),
      isNot(key('https://a.test/x?page=2&_t=1')),
    );
  });

  test('one registration is sent once, also while it is running', () async {
    final guard = DeviceRegistrationGuard();
    var sent = 0;
    final gate = Completer<void>();
    Future<Object?> send() async {
      sent++;
      await gate.future;
      return null;
    }

    final first = guard.run('a', send);
    final second = guard.run('a', send);
    gate.complete();
    await Future.wait([first, second]);
    await guard.run('a', send);
    expect(sent, 1);

    await guard.run('b', send);
    await guard.run('a', send);
    await guard.run('a', send, force: true);
    expect(sent, 4);
  });

  test('a failed registration is tried again', () async {
    final guard = DeviceRegistrationGuard();
    var sent = 0;
    Future<Object?> fail() async {
      sent++;
      throw StateError('offline');
    }

    await expectLater(guard.run('a', fail), throwsStateError);
    await expectLater(guard.run('a', fail), throwsStateError);
    expect(sent, 2);
  });

  test('the full catalogue waits for Wi-Fi only while it is recent', () {
    final now = DateTime.utc(2026, 12, 29);
    bool postpone({
      bool mobile = true,
      bool local = true,
      Object? last = '2026-12-28T00:00:00Z',
    }) => ProductRepository.shouldPostponeFullSync(
      onMobileData: mobile,
      hasLocalProducts: local,
      lastFullSyncAt: last,
      now: now,
    );
    expect(postpone(), isTrue);
    expect(postpone(mobile: false), isFalse);
    expect(postpone(local: false), isFalse);
    expect(postpone(last: null), isFalse);
    expect(postpone(last: '2026-12-20T00:00:00Z'), isFalse);
  });
}
