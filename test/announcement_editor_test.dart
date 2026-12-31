import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _Notices extends LayoutSession {
  final writes = <Json>[];
  Completer<void>? pendingWrite;
  Completer<List<Json>>? pendingList;
  String content = '周五下午开会';
  bool fail = false;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path == 'basic/v1/group/notice/list') {
      if (pendingList != null) return pendingList!.future;
      return [
        {'id': '114', 'publisherUserId': userId, 'content': content, 'isTop': true},
      ];
    }
    if (path.startsWith('basic/v1/group/notice/')) {
      writes.add({'path': path, ...body! as Json});
      if (fail) throw const ServiceError('公告发布失败');
      await pendingWrite?.future;
      if (path.endsWith('/update')) content = writes.last['content']! as String;
      return null;
    }
    return super.post(path, body);
  }
}

Future<WorkspaceController> _open(WidgetTester t, _Notices api) async {
  final container = await start(t, session: api, size: const Size(320, 660), scale: 1.35);
  await tap(t, '林语设计小组');
  await icon(t, '更多');
  await tap(t, '群公告');
  return container.read(workspaceProvider.notifier);
}

void main() {
  testWidgets('先发后到的旧公告列表不会覆盖刚保存的正文', (t) async {
    final api = _Notices();
    final ctrl = await _open(t, api);
    final slow = api.pendingList = Completer<List<Json>>();
    final refresh = ctrl.loadGroup('design');
    await t.pump();
    api.pendingList = null;
    await icon(t, '编辑公告');
    await t.enterText(find.byType(TextFormField), '周六早上开会');
    await settle(t);
    await tap(t, '保存');
    expect(find.text('周六早上开会'), findsOneWidget);
    slow.complete([]);
    await refresh;
    await settle(t);
    expect(find.text('周六早上开会'), findsOneWidget);
  });

  testWidgets('编辑公告在小屏键盘下仍可操作，仅置顶状态变更也可保存且不能重复提交', (t) async {
    final api = _Notices()..pendingWrite = Completer<void>();
    await _open(t, api);
    await icon(t, '编辑公告');
    t.view.viewInsets = const FakeViewPadding(bottom: 270);
    await settle(t);
    await tap(t, '保存');
    expect(api.writes, isEmpty);
    await t.ensureVisible(find.text('置顶公告'));
    await settle(t);
    await tap(t, '置顶公告');
    final save = t.getCenter(find.text('保存'));
    await t.tapAt(save);
    await t.pump();
    await t.tapAt(save);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.text('编辑公告'), findsOneWidget);
    expect(api.writes.single, {
      'path': 'basic/v1/group/notice/update',
      'noticeId': '114',
      'content': '周五下午开会',
      'isTop': false,
    });
    api.pendingWrite!.complete();
    await settle(t);
    expect(find.text('编辑公告'), findsNothing);
  });

  testWidgets('发布公告拒绝空白，替换置顶须确认，失败保留草稿并允许重试', (t) async {
    final api = _Notices();
    await _open(t, api);
    await tap(t, '发布');
    await t.enterText(find.byType(TextFormField), '   ');
    await settle(t);
    await tap(t, '发布');
    expect(api.writes, isEmpty);
    await t.enterText(find.byType(TextFormField), '  改到周六  ');
    await settle(t);
    await tap(t, '置顶公告');
    await tap(t, '发布');
    await tap(t, '取消');
    expect(api.writes, isEmpty);
    api.fail = true;
    await tap(t, '发布');
    await tap(t, '替换');
    expect(find.text('  改到周六  '), findsOneWidget);
    expect(api.writes.single, {
      'path': 'basic/v1/group/notice/add',
      'groupId': 'design',
      'content': '改到周六',
      'isTop': true,
    });
    api.fail = false;
    await tap(t, '发布');
    await tap(t, '替换');
    expect(api.writes, hasLength(2));
    expect(find.text('发布公告'), findsNothing);
  });

  testWidgets('权限撤销后编辑和删除均不可提交', (t) async {
    final api = _Notices();
    final controller = await _open(t, api);
    await icon(t, '编辑公告');
    await t.enterText(find.byType(TextFormField), '改到周六');
    controller.install(controller.current.peer('design').copyWith(ownerId: 'he'));
    await settle(t);
    expect(find.text('你已没有维护群公告的权限'), findsOneWidget);
    await tap(t, '保存');
    expect(await controller.saveNotice('design', '', false, editing: 114, delete: true), isFalse);
    expect(api.writes, isEmpty);
  });

  testWidgets('删除确认中公告已变化时不删除，重新确认只提交公告 ID', (t) async {
    final api = _Notices();
    final controller = await _open(t, api);
    await icon(t, '删除公告');
    final group = controller.current.peer('design');
    controller.install(group.copyWith(notices: [group.notices.single.copyWith(text: '时间已变更')]));
    await settle(t);
    await tap(t, '删除');
    expect(api.writes, isEmpty);
    await icon(t, '删除公告');
    await tap(t, '删除');
    expect(api.writes.single, {'path': 'basic/v1/group/notice/delete', 'noticeId': '114'});
  });
}
