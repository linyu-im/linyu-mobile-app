import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _MembershipSession extends LayoutSession {
  bool joined = true;
  Completer<Object?>? pendingInfo;
  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('group/info') && pendingInfo != null) return pendingInfo!.future;
    if (!joined && path.endsWith('contacts/group/list')) return <Json>[];
    if (!joined && path.endsWith('chat/list')) return [LayoutSession.friend];
    return super.post(path, body);
  }
}

void main() {
  test('离线被移出群后重连，旧详情响应不得恢复权限或重新发消息', () async {
    final api = _MembershipSession();
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWithValue(api),
        initialProvider.overrideWithValue(await restore(api)),
      ],
    );
    final ctrl = container.read(workspaceProvider.notifier);
    addTearDown(() async {
      await ctrl.persisted;
      container.dispose();
      api.close();
    });
    await ctrl.refresh();
    expect(await ctrl.enter('design'), isTrue);
    Peer room() => ctrl.current.peer('design');
    expect(room().admin, isTrue);
    expect(room().notices, isNotEmpty);
    api.pendingInfo = Completer<Object?>();
    final loading = ctrl.loadGroup('design');
    api.joined = false;
    await ctrl.refresh();
    api.pendingInfo!.complete({
      'info': {'id': 'design', 'ownerUserId': 'self', 'name': '旧群名'},
    });
    await loading;
    expect(room().removed, isTrue);
    expect(room().admin, isFalse);
    expect(room().hidden, isTrue);
    expect(room().notices, isEmpty);
    expect(await ctrl.send('design', const Message(id: 0, text: '失效后发送')), isFalse);
    expect(await ctrl.saveNotice('design', '失效后公告', true), isFalse);
    api.joined = true;
    api.pendingInfo = null;
    await ctrl.refresh();
    expect(room().removed, isFalse);
    expect(await ctrl.enter('design'), isTrue);
    expect(await ctrl.send('design', const Message(id: 0, text: '重新加入')), isTrue);
  });

  testWidgets('群资料页失去成员资格后不可把群当成好友添加', (t) async {
    final container = await start(t);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '林语设计小组');
    await icon(t, '更多');
    expect(find.text('群聊信息'), findsOneWidget);
    ctrl.install(ctrl.current.peer('design').copyWith(guest: true, hidden: true, removed: true));
    await settle(t);
    expect(find.text('添加好友'), findsNothing);
    expect(find.text('发消息'), findsNothing);
    expect(find.text('群聊信息'), findsOneWidget);
  });
}
