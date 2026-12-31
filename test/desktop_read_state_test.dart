import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';

/// Like the gateway, a bounded receipt cannot clear newer incoming messages.
class _ReadSession extends LayoutSession {
  final pendingIds = <int>{99};
  final hidden = <int>{};
  final receipts = <String>[];
  String chatId = '1';
  int latest = 99;
  bool disconnected = false;
  Completer<void>? gate;
  Completer<void>? started;
  Completer<void>? listStarted;
  Completer<void>? listGate;

  Json message(int id) => {
    'id': '$id',
    'sessionId': 'user1',
    'fromId': 'he',
    'msgType': 'text',
    'content': {'text': '消息$id'},
  };

  void incoming(int id) {
    latest = id;
    pendingIds.add(id);
  }

  @override
  Future<bool> isHidden(String session, String id) async => hidden.contains(int.parse(id));

  @override
  Future<List<Json>> list(String path, [Json? body]) async {
    if (path != 'chat/list') return super.list(path, body);
    if (listStarted?.isCompleted == false) listStarted!.complete();
    await listGate?.future;
    return [
      {
        ...LayoutSession.friend,
        'id': chatId,
        'lastMsgContent': message(latest),
        'unreadNum': pendingIds.length,
      },
    ];
  }

  @override
  Future<List<Json>> history(Json chat, {int page = 1}) async => [
    for (var id = 99; id <= latest; id++)
      if (!hidden.contains(id)) message(id),
  ];

  @override
  Future<void> markRead(Json chat, String latest) async {
    receipts.add('${chat['id']}/$latest');
    if (started?.isCompleted == false) started!.complete();
    await gate?.future;
    if (disconnected) throw const ServiceError('已读提交中断');
    if (chat['id'] == chatId) pendingIds.removeWhere((id) => id <= int.parse(latest));
  }
}

Future<WorkspaceController> _open(_ReadSession api) async {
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

Future<void> _loseReceiptAndLeave(WorkspaceController ctrl, _ReadSession api) async {
  api.disconnected = true;
  await ctrl.enter('he');
  expect(ctrl.current.peer('he').messages.last.remoteId, '99');
  ctrl.leave('he');
  expect(api.receipts, ['1/99']);
  api.disconnected = false;
}

void main() {
  test('已读回执丢失后退出聊天，重连时只补发实际展示的位置，保留随后新到的消息', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    await _loseReceiptAndLeave(ctrl, api);
    api.incoming(100);
    await ctrl.refresh(chatOnly: true);
    expect(api.pendingIds, {100});
    expect(ctrl.current.peer('he').unread, 1);
    await ctrl.refresh();
    expect(api.receipts, ['1/99', '1/99']);
  });

  test('补发仍失败也保留最新预览，网络恢复后自动完成已读', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    await _loseReceiptAndLeave(ctrl, api);
    api.disconnected = true;
    api.incoming(100);
    await ctrl.refresh(chatOnly: true);
    expect(ctrl.current.peer('he').messages.last.remoteId, '100');
    api.disconnected = false;
    await ctrl.refresh();
    expect(api.pendingIds, {100});
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('桌面已读后不再补发旧回执，也不误清下一条', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    await _loseReceiptAndLeave(ctrl, api);
    api.pendingIds.clear();
    await ctrl.refresh();
    api.incoming(100);
    await ctrl.refresh();
    expect(api.receipts, ['1/99']);
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('桌面删除会话后新会话沿用 sessionId，不能补发到新 chatId', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    await _loseReceiptAndLeave(ctrl, api);
    api.chatId = '2';
    api.pendingIds.clear();
    api.incoming(100);
    await ctrl.refresh();
    await ctrl.refresh();
    expect(api.receipts, ['1/99']);
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('补发和手动已读同时到达，同一位置只发一次且新消息保留', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    await _loseReceiptAndLeave(ctrl, api);
    api.gate = Completer<void>();
    api.started = Completer<void>();
    final refresh = ctrl.refresh(chatOnly: true);
    await api.started!.future.timeout(const Duration(seconds: 2));
    final manual = ctrl.readChat('he');
    api.incoming(100);
    api.gate!.complete();
    await refresh;
    expect(await manual, isTrue);
    expect(api.receipts, ['1/99', '1/99']);
    expect(api.pendingIds, {100});
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('不同账号沿用相同会话标识，不能提交前一账号的已读进度', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    await _loseReceiptAndLeave(ctrl, api);
    api.userId = 'other';
    await ctrl.refresh();
    expect(api.receipts, ['1/99']);
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('两次自动已读均失败，补发最高已读位置而非最后一条未读预览', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    api.disconnected = true;
    await ctrl.enter('he');
    api.incoming(100);
    await ctrl.refresh(chatOnly: true);
    ctrl.leave('he');
    api.incoming(101);
    api.disconnected = false;
    await ctrl.refresh();
    expect(api.receipts, ['1/99', '1/100', '1/100']);
    expect(api.pendingIds, {101});
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('手动标已读失败不会自动重放用户操作', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    api.disconnected = true;
    expect(await ctrl.readChat('he'), isFalse);
    api.disconnected = false;
    await ctrl.refresh();
    expect(api.receipts, ['1/99']);
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('删除后重建新 chatId，前一会话已读完成不能压掉新会话同一预览的红点', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    api.started = Completer<void>();
    api.gate = Completer<void>();
    final manual = ctrl.readChat('he');
    await api.started!.future.timeout(const Duration(seconds: 2));
    api.chatId = '2';
    api.listStarted = Completer<void>();
    api.listGate = Completer<void>();
    final refresh = ctrl.refresh(chatOnly: true);
    await api.listStarted!.future.timeout(const Duration(seconds: 2));
    api.gate!.complete();
    await manual;
    api.listGate!.complete();
    await refresh;
    expect(ctrl.current.peer('he').chatId, '2');
    expect(ctrl.current.peer('he').unread, 1);
  });

  test('手动标已读以会话列表的真实最新位置为界，隐藏末条不导致红点反复出现', () async {
    final api = _ReadSession();
    final ctrl = await _open(api);
    api.incoming(100);
    api.hidden.add(100);
    await ctrl.refresh(chatOnly: true);
    expect(ctrl.current.peer('he').messages.last.remoteId, '99');
    api.incoming(101);
    expect(await ctrl.readChat('he'), isTrue);
    expect(api.receipts, ['1/100']);
    await ctrl.refresh(chatOnly: true);
    expect(api.pendingIds, {101});
    expect(ctrl.current.peer('he').unread, 1);
  });
}
