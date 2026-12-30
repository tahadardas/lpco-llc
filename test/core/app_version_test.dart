import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/core/config/app_config.dart';

void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('version:'));
    expect(line.split(':').last.trim().split('+').first, AppConfig.appVersion);
  });
}
