import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _BinSession extends LayoutSession {
  static const prefix = 'cloud-drive/v1/space-recycle/user/';
  final writes = <(String, List<String>)>[];
  bool failList = false;
  bool failWrite = false;
  final files = <Json>[
    {'id': 'source', 'fileName': '活动预算.xlsx', 'fileSize': 1024},
  ];
  final bin = <Json>[];

  String date(int days) =>
      DateTime.now().toUtc().add(Duration(days: days, hours: 8)).toString().substring(0, 19);

  void seed() {
    bin.addAll([
      {
        'id': 'r2',
        'spaceFileId': 'photo',
        'fileName': '海边的清晨.png',
        'fileSize': 2621440,
        'createdAt': date(-1),
        'expireAt': date(29),
      },
      {
        'id': 'r3',
        'spaceFileId': 'dir',
        'fileName': '周末出游计划',
        'isDir': true,
        'createdAt': date(-3),
        'expireAt': date(27),
      },
    ]);
  }

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('/space/user/file/list/all')) return files;
    if (path.endsWith('/space/user/file/delete')) {
      final file = files.removeAt(0);
      bin.insert(0, {
        ...file,
        'id': 'r1',
        'spaceFileId': file['id'],
        'createdAt': date(0),
        'expireAt': date(30),
      });
      return null;
    }
    if (!path.startsWith(prefix)) return super.post(path, body);
    final command = path.substring(prefix.length);
    if (command == 'list') {
      if (failList) throw const ServiceError('网络暂时不可用');
      return bin;
    }
    final ids = body == null ? <String>[] : (body as Json)['spaceRecycleIds']! as List<String>;
    writes.add((command, ids));
    if (failWrite) throw const ServiceError('操作未完成');
    if (command == 'restore') {
      for (final entry in bin.where((e) => ids.contains(e['id']))) {
        files.add({...entry, 'id': entry['spaceFileId']});
      }
    }
    bin.removeWhere((e) => command == 'clear' || ids.contains(e['id']));
    return null;
  }
}

void main() {
  testWidgets('窄屏双倍字号下网盘分类与群资料可用，回收站入口保持可见', (t) async {
    await start(t, size: const Size(320, 740), scale: 2);
    await tap(t, '网盘');
    await snap(t, 'drive-2x');
    final bin = find.text('回收站');
    expect(bin.hitTestable(), findsOneWidget);
    expect(t.getSize(bin).height, lessThan(40));
    await tap(t, '回收站');
    expect(find.text('回收站为空'), findsOneWidget);
    await back(t);
    await tap(t, '消息');
    await tap(t, '林语设计小组');
    await snap(t, 'chat-2x');
    await icon(t, '更多');
    await snap(t, 'group-2x');
    expect(find.text('发消息').hitTestable(), findsOneWidget);
  });

  testWidgets('网盘普通删除进入回收站，取消还原不写入，确认后回到文件列表', (t) async {
    final api = _BinSession();
    await start(t, session: api, size: const Size(360, 760));
    await tap(t, '网盘');
    await tap(t, '活动预算.xlsx');
    await t.ensureVisible(find.text('删除文件'));
    await tap(t, '删除文件');
    await tap(t, '移入回收站');
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('活动预算.xlsx'), findsNothing);
    await snap(t, 'drive-empty');
    await tap(t, '回收站');
    await tap(t, '活动预算.xlsx');
    await tap(t, '还原');
    await tap(t, '取消');
    expect(api.writes, isEmpty);
    await tap(t, '活动预算.xlsx');
    await tap(t, '还原');
    await tap(t, '还原');
    expect(api.writes.single.$1, 'restore');
    expect(api.writes.single.$2, ['r1']);
    expect(find.text('回收站为空'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    await snap(t, 'recycle-empty');
    await back(t);
    expect(find.text('活动预算.xlsx'), findsOneWidget);
  });

  testWidgets('回收站批量选择、返回、彻底删除和清空均有取消路径', (t) async {
    final api = _BinSession()..seed();
    await start(t, session: api);
    await tap(t, '网盘');
    await tap(t, '回收站');
    expect(find.textContaining('天后过期'), findsNWidgets(2));
    await snap(t, 'recycle');
    await t.longPress(find.text('海边的清晨.png'));
    await settle(t);
    expect(find.text('已选 1 项'), findsOneWidget);
    await tap(t, '全选');
    expect(find.text('已选 2 项'), findsOneWidget);
    await snap(t, 'recycle-select');
    await tap(t, '彻底删除');
    await tap(t, '取消');
    await back(t);
    expect(find.text('选择'), findsOneWidget);
    await tap(t, '清空回收站');
    await tap(t, '取消');
    expect(api.writes, isEmpty);
    await tap(t, '选择');
    await tap(t, '海边的清晨.png');
    await tap(t, '彻底删除');
    await tap(t, '彻底删除');
    expect(api.writes.single.$1, 'delete');
    expect(api.writes.single.$2, ['r2']);
    expect(find.text('海边的清晨.png'), findsNothing);
    expect(find.text('周末出游计划'), findsOneWidget);
    await tap(t, '清空回收站');
    await tap(t, '清空');
    expect(api.writes.last.$1, 'clear');
    expect(find.text('回收站为空'), findsOneWidget);
  });

  testWidgets('深色大字下云盘与回收站可重试，失败不清空，批量还原使用回收记录 ID', (t) async {
    final api = _BinSession()
      ..seed()
      ..failList = true;
    final container = await start(
      t,
      session: api,
      dark: true,
      size: const Size(320, 680),
      scale: 1.5,
    );
    await tap(t, '网盘');
    await snap(t, 'drive-large');
    await tap(t, '回收站');
    expect(find.text('回收站加载失败'), findsOneWidget);
    api.failList = false;
    await tap(t, '重新加载');
    await snap(t, 'recycle-large');
    api.failWrite = true;
    await tap(t, '清空回收站');
    await tap(t, '清空');
    expect(find.text('周末出游计划'), findsOneWidget);
    api.failWrite = false;
    await tap(t, '选择');
    await tap(t, '全选');
    await tap(t, '还原');
    await tap(t, '还原');
    expect(api.writes.last.$1, 'restore');
    expect(api.writes.last.$2, ['r2', 'r3']);
    expect(find.text('回收站为空'), findsOneWidget);
    final ctrl = container.read(workspaceProvider.notifier);
    expect(await ctrl.changeRecycle(RecycleAction.delete, []), isFalse);
    expect(await ctrl.changeRecycle(RecycleAction.clear, ['r3']), isFalse);
    expect(api.writes, hasLength(2));
    expect(t.takeException(), isNull);
  });
}
