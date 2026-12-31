import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _ContactsSession extends LayoutSession {
  _ContactsSession({this.owner = 'self', this.admins = const {}, this.fourth = false});

  final String owner;
  final Set<String> admins;
  final bool fourth;
  final removed = <String>[];
  bool showRequests = false;
  int notificationsRead = 0;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    switch (path.split('?').first) {
      case 'basic/v1/apply/list/friend':
        return [
          if (showRequests)
            for (final id in ['he', 'qiao'])
              {
                'type': 'friend',
                'userId': id,
                'peerId': userId,
                'userName': id == 'he' ? '夏禾' : '小乔',
                'describe': id == 'he' ? '你好，我是夏禾' : '我是小乔，来自林语设计小组',
                'status': 'agree',
              },
        ];
      case 'basic/v1/notice/list/group':
        notificationsRead++;
        return [
          if (showRequests)
            for (final id in ['1', '2'])
              {
                'id': id,
                'extra': {'groupId': 'design', 'status': 'leave'},
                'createdAt': '2026-12-0$id 12:00:00',
              },
        ];
      case 'basic/v1/group/info':
        return {
          'info': {'id': 'design', 'ownerUserId': owner, 'name': '林语设计小组'},
        };
      case 'basic/v1/group/notice/list':
        return <Json>[];
      case 'basic/v1/group/member/list':
        return [
          if (fourth) {'userId': 'sen', 'username': '林森', 'memberRole': 'member'},
          for (final id in ['self', 'he', 'qiao'])
            if (!removed.contains(id))
              {
                'userId': id,
                'username': id == 'qiao' ? '小乔' : '夏禾',
                'memberRole': id == owner || admins.contains(id) ? 'admin' : 'member',
              },
        ];
      case 'basic/v1/group/remove-member':
        removed.addAll((body! as Json)['groupMemberList']! as List<String>);
        return null;
    }
    return super.post(path, body);
  }
}

Future<void> _openGroup(WidgetTester t) async {
  await tap(t, '林语设计小组');
  await icon(t, '更多');
}

void main() {
  testWidgets('Empty notifications center the whole illustration and support pull-to-refresh', (
    t,
  ) async {
    final api = _ContactsSession();
    await start(t, session: api);
    await tap(t, '联系人');
    for (final (title, message) in [('群聊通知', '还没有群聊通知'), ('新的好友', '还没有好友申请')]) {
      await tap(t, title);
      final content = find.ancestor(of: find.text(message), matching: find.byType(Column)).first;
      final viewport = find.byType(RefreshIndicator);
      expect(t.getCenter(content), t.getCenter(viewport));
      if (title == '群聊通知') await snap(t, 'notifications-empty');
      final before = api.notificationsRead;
      await t.drag(viewport, const Offset(0, 380));
      await settle(t);
      expect(api.notificationsRead, greaterThan(before));
      await back(t);
    }
  });

  testWidgets('Request and notice cards have matching top, side and inter-card gaps', (t) async {
    await start(t, session: _ContactsSession()..showRequests = true);
    await tap(t, '联系人');
    for (final title in ['新的好友', '群聊通知']) {
      await tap(t, title);
      final list = t.getRect(find.byType(RefreshIndicator));
      final cards = find.descendant(
        of: find.byType(RefreshIndicator),
        matching: find.byWidgetPredicate((w) => w is Material && w.borderRadius != null),
      );
      final first = t.getRect(cards.at(0));
      final second = t.getRect(cards.at(1));
      expect(first.top - list.top, 10);
      expect(first.left - list.left, 10);
      expect(second.top - first.bottom, 10);
      if (title == '新的好友') await snap(t, 'friend-requests');
      await back(t);
    }
  });

  testWidgets('Owner can remove an admin after confirmation, but never self', (t) async {
    final api = _ContactsSession(admins: {'he'});
    await start(t, session: api);
    await _openGroup(t);
    expect(find.text('移除成员'), findsNothing);
    expect(t.getCenter(find.text('添加')).dy, t.getCenter(find.text('移除')).dy);
    await snap(t, 'group-owner');
    await tap(t, '群公告');
    await snap(t, 'announcements-empty');
    await back(t);
    await tap(t, '移除');
    expect(find.text('林一'), findsNothing);
    await tap(t, '夏禾');
    await tap(t, '确定(1)');
    await tap(t, '取消');
    expect(api.removed, isEmpty);
    await tap(t, '确定(1)');
    await tap(t, '移除');
    expect(api.removed, ['he']);
    expect(find.text('群聊信息'), findsOneWidget);
    expect(find.text('夏禾'), findsNothing);
    expect(find.text('2 位成员'), findsOneWidget);
  });

  testWidgets('A regular member sees only add, and cannot remove via the controller', (t) async {
    final api = _ContactsSession(owner: 'he');
    final container = await start(t, session: api);
    await _openGroup(t);
    expect(find.text('移除'), findsNothing);
    await snap(t, 'group-normal');
    await tap(t, '添加');
    expect(find.text('添加成员'), findsOneWidget);
    expect(
      await container.read(workspaceProvider.notifier).members('design', ['qiao'], remove: true),
      isFalse,
    );
    expect(api.removed, isEmpty);
  });

  testWidgets('Member actions wrap as a pair when the last row has a single free slot', (t) async {
    await start(t, session: _ContactsSession(fourth: true));
    await _openGroup(t);
    final add = t.getCenter(find.text('添加'));
    final remove = t.getCenter(find.text('移除'));
    expect(add.dy, greaterThan(t.getCenter(find.text('小乔')).dy));
    expect(add.dy, remove.dy);
    expect(add.dx, lessThan(remove.dx));
    await snap(t, 'group-wrap');
  });

  testWidgets(
    'Admin sees eligible members only, including on a narrow screen after a role change',
    (t) async {
      final api = _ContactsSession(owner: 'he', admins: {'self'});
      final container = await start(
        t,
        session: api,
        size: const Size(320, 640),
        dark: true,
        scale: 1.3,
      );
      final ctrl = container.read(workspaceProvider.notifier);
      await _openGroup(t);
      expect(t.getCenter(find.text('添加')).dy, t.getCenter(find.text('移除')).dy);
      expect(t.getCenter(find.text('小乔')).dy, t.getCenter(find.text('移除')).dy);
      await snap(t, 'group-admin-narrow');
      await tap(t, '移除');
      expect(find.text('夏禾'), findsNothing);
      expect(find.text('林一'), findsNothing);
      await tap(t, '小乔');
      expect(find.text('确定(1)'), findsOneWidget);
      api.admins.add('qiao');
      await ctrl.loadGroup('design');
      await settle(t);
      expect(find.text('确定(1)'), findsNothing);
      expect(find.text('暂无可移除的成员'), findsOneWidget);
      await t.showKeyboard(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 338);
      await settle(t);
      await t.ensureVisible(find.text('暂无可移除的成员'));
      await settle(t);
      expect(t.getBottomLeft(find.text('暂无可移除的成员')).dy, lessThanOrEqualTo(640 - 338));
      expect(await ctrl.members('design', ['qiao'], remove: true), isFalse);
      expect(api.removed, isEmpty);
    },
  );
}
