import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';

class _ControlledSession extends LayoutSession {
  final hiddenIds = <String>{};
  @override
  Future<bool> isHidden(String session, String id) async => hiddenIds.contains(id);
  final reads = <String>[];
  final readStarted = Completer<void>();
  Completer<void>? readGate;
  Completer<List<Json>>? snapshot;
  Completer<List<Json>>? inbox;
  @override
  Future<List<Json>> list(String path, [Json? body]) =>
      path == 'chat/list' && inbox != null ? inbox!.future : super.list(path, body);
  PendingText? saved;

  @override
  Future<List<Json>> history(Json chat, {int page = 1}) =>
      snapshot?.future ?? super.history(chat, page: page);
  @override
  Future<PendingText?> pending(String session) async => saved;
  @override
  Future<void> markRead(Json chat, String latest) async {
    reads.add(latest);
    if (!readStarted.isCompleted) readStarted.complete();
    await readGate?.future;
  }
}

Json incoming(int i) => {
  'id': '$i',
  'sessionId': 'user1',
  'fromId': 'he',
  'msgType': 'text',
  'content': {'text': '第$i条'},
};

Future<WorkspaceController> _setup(_ControlledSession api) async {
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
  return ctrl;
}

void main() {
  test('进聊天与后台刷新同一条消息时，立即退出也不丢已读回执', () async {
    final first = Completer<List<Json>>();
    final second = Completer<List<Json>>();
    final api = _ControlledSession()..snapshot = first;
    final ctrl = await _setup(api);
    ctrl.install(
      ctrl.current.peer('he').copyWith(unread: 1, messages: [ctrl.map.message(incoming(1))]),
    );
    final opening = ctrl.enter('he');
    await Future<void>.delayed(Duration.zero);
    api.snapshot = second;
    final refresh = ctrl.loadHistory('he');
    first.complete([incoming(1)]);
    expect(await opening, isTrue);
    ctrl.leave('he');
    second.complete([incoming(1)]);
    await refresh;
    expect(api.reads, ['1']);
    expect(ctrl.current.peer('he').unread, 0);
  });

  test('进入聊天期间收到下一条时，按新消息位置刷新并只确认最新一条', () async {
    final first = Completer<List<Json>>();
    final second = Completer<List<Json>>();
    final api = _ControlledSession()..snapshot = first;
    final ctrl = await _setup(api);
    void preview(int id) => ctrl.install(
      ctrl.current.peer('he').copyWith(unread: id, messages: [ctrl.map.message(incoming(id))]),
    );
    preview(1);
    final opening = ctrl.enter('he');
    await Future<void>.delayed(Duration.zero);
    preview(2);
    api.snapshot = second;
    final refresh = ctrl.loadHistory('he');
    second.complete([incoming(1), incoming(2)]);
    first.complete([incoming(1)]);
    await refresh;
    expect(await opening, isTrue);
    expect(api.reads, ['2']);
    expect(ctrl.current.peer('he').messages.map((m) => m.id), [1, 2]);
    expect(ctrl.current.peer('he').unread, 0);
  });

  test('未读总数不变和已有置顶未读时均提示实际新增的会话，跳过静音和当前页', () async {
    final ctrl = await _setup(_ControlledSession());
    final pinned = ctrl.current.peer('he').copyWith(unread: 3, pinned: true);
    final group = ctrl.current.peer('design');
    final old = ctrl.current.copyWith(threads: [pinned, group]);
    final received = group.copyWith(unread: 1);
    final next = old.copyWith(threads: [pinned.copyWith(unread: 2), received]);
    expect(next.unread, old.unread);
    expect(next.newUnreadSince(old), received);
    expect(next.newUnreadSince(old, visibleChatId: received.id), isNull);
    expect(old.copyWith(threads: [pinned, received]).newUnreadSince(old), received);
    expect(
      old.copyWith(threads: [pinned, received.copyWith(muted: true)]).newUnreadSince(old),
      isNull,
    );
  });

  test('旧的已读请求完成时保留新到消息', () async {
    final api = _ControlledSession()..readGate = Completer<void>();
    final ctrl = await _setup(api);
    final original = ctrl.current
        .peer('he')
        .copyWith(messages: [ctrl.map.message(incoming(1))], unread: 1);
    ctrl.install(original);
    final call = ctrl.readChat('he');
    await api.readStarted.future;
    ctrl.install(
      original.copyWith(messages: [...original.messages, ctrl.map.message(incoming(2))], unread: 1),
    );
    api.readGate!.complete();
    expect(await call, isTrue);
    expect(api.reads, ['1']);
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('迟到的会话列表不得恢复已读红点或隐藏刚创建的会话', () async {
    final api = _ControlledSession();
    final ctrl = await _setup(api);
    ctrl.install(
      ctrl.current.peer('he').copyWith(messages: [ctrl.map.message(incoming(1))], unread: 1),
    );
    ctrl.install(ctrl.current.peer('design').copyWith(hidden: true));
    api.inbox = Completer<List<Json>>();
    final sync = ctrl.refresh(chatOnly: true);
    await Future<void>.delayed(Duration.zero);
    expect(await ctrl.readChat('he'), isTrue);
    ctrl.install(ctrl.current.peer('design').copyWith(hidden: false, chatId: 'new'));
    api.inbox!.complete([
      {...LayoutSession.friend, 'lastMsgContent': incoming(1), 'unreadNum': 1},
    ]);
    await sync;
    expect(ctrl.current.peer('he').unread, 0);
    expect(ctrl.current.peer('design').hidden, isFalse);
  });

  test('本机隐藏了最新一条普通消息，旧的已读群提醒不会重新亮起', () async {
    final api = _ControlledSession();
    final ctrl = await _setup(api);
    final old = {
      ...incoming(1),
      'sessionId': 'group1',
      'mentions': [
        {'id': 'self', 'mentionType': 'user'},
      ],
    };
    final latest = {...incoming(2), 'sessionId': 'group1'};
    ctrl.install(ctrl.current.peer('design').copyWith(messages: [ctrl.map.message(old)]));
    api.hiddenIds.add('2');
    api.inbox = Completer<List<Json>>()
      ..complete([
        {...LayoutSession.group, 'lastMsgContent': latest, 'unreadNum': 1, 'unreadMentionId': ''},
      ]);
    await ctrl.refresh(chatOnly: true);
    expect(ctrl.current.peer('design').mention, isFalse);
    expect(ctrl.current.peer('design').messages.single.mentions, ['me']);
  });

  test('历史快照迟到不覆盖新消息、不替新消息发送已读', () async {
    final api = _ControlledSession()..snapshot = Completer<List<Json>>();
    final ctrl = await _setup(api);
    final entering = ctrl.enter('he');
    await Future<void>.delayed(Duration.zero);
    ctrl.install(
      ctrl.current.peer('he').copyWith(messages: [ctrl.map.message(incoming(2))], unread: 1),
    );
    api.snapshot!.complete([incoming(1)]);
    expect(await entering, isTrue);
    expect(ctrl.current.peer('he').messages.map((m) => m.id), [1, 2]);
    expect(ctrl.current.peer('he').unread, 1);
    expect(api.reads, isEmpty);
  });

  test('历史搜索、向上翻页、后台与通话期间均不能清未读', () async {
    final api = _ControlledSession()..historyByRoom['user1'] = [incoming(1)];
    final ctrl = await _setup(api);
    await ctrl.enter('he');
    ctrl.install(ctrl.current.peer('he').copyWith(unread: 1));
    expect(await ctrl.syncSearch('he'), isTrue);
    await ctrl.loadHistory('he', earlier: true);
    ctrl.foreground = false;
    await ctrl.loadHistory('he');
    ctrl.foreground = true;
    ctrl.inCall = true;
    await ctrl.loadHistory('he');
    expect(api.reads, isEmpty);
    ctrl.inCall = false;
    await ctrl.loadHistory('he');
    expect(api.reads, ['1']);
  });

  for (final keepDraft in [true, false]) {
    test('迟到的本人回执清除待确认状态，保留草稿=$keepDraft', () async {
      final api = _ControlledSession()
        ..saved = PendingText('once', '待确认', const {}, keepDraft: keepDraft);
      final ctrl = await _setup(api);
      ctrl.draft('he', '待确认');
      await ctrl.enter('he');
      expect(ctrl.pendingFor('he')?.clientId, 'once');
      api.saved = null;
      api.historyByRoom['user1'] = [
        {
          ...incoming(3),
          'fromId': api.userId,
          'clientMsgId': 'once',
          'content': {'text': '待确认'},
        },
      ];
      await ctrl.loadHistory('he');
      expect(ctrl.pendingFor('he'), isNull);
      expect(ctrl.current.peer('he').draft, keepDraft ? '待确认' : '');
    });
  }

  test('回执先于重试到达，不会重发或误清下一条草稿', () async {
    final api = _ControlledSession()..saved = const PendingText('late', '第一条', {});
    final ctrl = await _setup(api);
    await ctrl.enter('he');
    ctrl.draft('he', '第二条');
    api.saved = null;
    api.historyByRoom['user1'] = [
      {
        ...incoming(4),
        'fromId': api.userId,
        'clientMsgId': 'late',
        'content': {'text': '第一条'},
      },
    ];
    expect(await ctrl.send('he', const Message(id: 0, text: '第一条'), retry: true), isTrue);
    expect(ctrl.pendingFor('he'), isNull);
    expect(ctrl.current.peer('he').messages.single.text, '第一条');
    expect(ctrl.current.peer('he').draft, '第二条');
  });
}
