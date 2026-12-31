import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/harness.dart';

void main() {
  testWidgets('窄屏和放大字体下的二级界面', (t) async {
    await start(t, size: const Size(320, 660), scale: 1.35);
    await tap(t, '林语设计小组');
    await icon(t, '表情');
    await back(t);
    await icon(t, '更多');
    await tap(t, '群公告');
    await back(t);
    await back(t);
    await back(t);
    for (final name in ['联系人', '网盘', '我的']) {
      await tap(t, name);
    }
  });
}
