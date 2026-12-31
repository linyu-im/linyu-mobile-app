import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/drive/drive.dart';

import 'support/harness.dart';

void main() {
  testWidgets('分类从右侧进入，返回时向右退出，底部网盘始终不动', (t) async {
    await start(t);
    await tap(t, '网盘');
    final home = find.text('我的云盘');
    final category = find.text('共 1 项');
    final tab = find.text('网盘');
    final tabRect = t.getRect(tab);
    final homeX = t.getTopLeft(home).dx;
    await t.tap(find.text('表格'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(t.getTopLeft(home).dx, lessThan(homeX));
    expect(t.getRect(tab), tabRect);
    final entering = t.getTopLeft(category).dx;
    await settle(t);
    final atRest = t.getTopLeft(category).dx;
    expect(entering, greaterThan(atRest));
    expect(home, findsNothing);
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    expect(t.getTopLeft(category).dx, greaterThan(atRest));
    expect(t.getTopLeft(home).dx, lessThan(homeX));
    expect(t.getRect(tab), tabRect);
    await settle(t);
    expect(category, findsNothing);
    expect(t.getTopLeft(home).dx, homeX);
  });

  testWidgets('网盘搜索返回子文件夹后保持原滚动位置，并逐级回到首页', (t) async {
    final container = await start(t, dark: true, size: const Size(320, 648));
    await tap(t, '网盘');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(
      ctrl.current.copyWith(
        files: [
          const DriveFile(id: 'd', name: '旅行', kind: 'folder', size: '', directory: true),
          for (var i = 0; i < 28; i++)
            DriveFile(id: '$i', name: '清单$i.pdf', kind: 'pdf', parent: 'd', size: '4 KB'),
        ],
      ),
    );
    await settle(t);
    await tap(t, '全部文件');
    await tap(t, '旅行');
    final list = find.descendant(of: find.byType(Drive), matching: find.byType(CustomScrollView));
    await t.drag(list, const Offset(0, -340));
    await settle(t);
    final row = find.text('清单8.pdf');
    final offset = t.getTopLeft(row);
    await icon(t, '搜索网盘');
    await t.enterText(find.byType(TextField), '清单21');
    await settle(t);
    expect(find.text('清单21.pdf'), findsOneWidget);
    await icon(t, '返回');
    expect(t.getTopLeft(row), offset);
    await back(t);
    expect(find.text('全部文件'), findsOneWidget);
    await back(t);
    expect(find.text('我的云盘'), findsOneWidget);
  });

  testWidgets('关闭系统动效后最近访问和返回直接切换', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await start(t);
    await tap(t, '网盘');
    await t.tap(find.text('查看全部'));
    await t.pump();
    expect(find.text('我的云盘'), findsNothing);
    expect(find.text('共 1 项'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.text('我的云盘'), findsOneWidget);
    expect(find.text('共 1 项'), findsNothing);
  });
}
