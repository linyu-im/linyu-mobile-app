import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/app_version.dart';

void main() {
  test('关于林语和登录默认构建号与移动端安装包一致', () {
    final manifest = File('pubspec.yaml').readAsLinesSync();
    expect(manifest, contains('version: $appVersion+$appBuildNumber'));
  });
}
