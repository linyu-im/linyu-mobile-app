import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';

import 'support/harness.dart';

void main() {
  testWidgets('五个主入口、好友、群聊与二级页面可往返', (t) async {
    final original = debugDisableShadows;
    try {
      if (const bool.fromEnvironment('CAPTURE')) debugDisableShadows = false;
      await start(t);
      await snap(t, 'inbox');
      await icon(t, '新建');
      await snap(t, 'menu');
      await back(t);
      await tap(t, '林语设计小组');
      await snap(t, 'chat');
      await icon(t, '表情');
      await snap(t, 'emoji');
      await icon(t, '键盘');
      await t.pump(const Duration(milliseconds: 700));
      await settle(t);
      await icon(t, '更多');
      await snap(t, 'group');
      await tap(t, '群公告');
      await snap(t, 'announcements');
      await back(t);
      await back(t);
      await back(t);
      await tap(t, '联系人');
      await snap(t, 'contacts');
      await tap(t, '消息');
      await tap(t, '夏禾');
      await icon(t, '更多');
      await snap(t, 'friend');
      await back(t);
      await back(t);
      await tap(t, '过往');
      await snap(t, 'feed');
      await tap(t, '把闹钟调早一小时，刚好赶上这片海。');
      await snap(t, 'detail');
      await back(t);
      await tap(t, '我的');
      await snap(t, 'mine');
      await tap(t, '网盘');
      await snap(t, 'drive');
      await tap(t, '我的');
      await snap(t, 'me');
      await tap(t, '表情管理');
      await snap(t, 'stickers');
      expect(find.text('添加收藏'), findsOneWidget);
    } finally {
      debugDisableShadows = original;
    }
  });
  testWidgets('会话草稿、发送、收藏和深色模式跨页面一致', (t) async {
    final container = await start(t);
    await tap(t, '夏禾');
    await t.enterText(find.byType(TextField), '只保留草稿');
    await settle(t);
    await icon(t, '返回');
    expect(find.text('只保留草稿'), findsOneWidget);
    await tap(t, '夏禾');
    await icon(t, '发送');
    expect(container.read(workspaceProvider).peer('he').messages.last.text, '只保留草稿');
    await icon(t, '返回');
    await tap(t, '我的');
    await tap(t, '表情管理');
    await tap(t, '添加收藏');
    await tap(t, '点赞');
    await tap(t, '完成');
    expect(container.read(workspaceProvider).favorites, [4]);
    await back(t);
    await tap(t, '设置');
    await tap(t, '深色');
    expect(container.read(workspaceProvider).dark, isTrue);
    await snap(t, 'settings-dark');
  });
  for (final width in [320.0, 430.0]) {
    testWidgets('宽度 $width 下的深色导航', (t) async {
      await start(t, size: Size(width, 720), dark: true);
      for (final name in ['联系人', '过往', '网盘', '我的', '消息']) {
        await tap(t, name);
        expect(t.takeException(), isNull);
      }
    });
  }
}
