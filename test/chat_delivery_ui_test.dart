import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/hold_to_talk.dart';
import 'package:linyu/im/session.dart';

import 'hold_to_talk_test.dart' show FakeVoiceInput;
import 'support/fixtures.dart';
import 'support/harness.dart';

class _DeliverySession extends LayoutSession {
  Completer<void>? delay;
  bool failOnce = false;
  PendingText? saved;
  final sent = <PendingText>[];
  final reads = <String>[];

  @override
  Future<void> markRead(Json chat, String latest) async => reads.add(latest);

  @override
  Future<PendingText?> pending(String session) async => saved;

  @override
  Future<void> sendPayload(
    String session,
    String text,
    Json payload, {
    required String clientId,
    bool keepDraft = false,
  }) async {
    final message = PendingText(clientId, text, payload, keepDraft: keepDraft);
    sent.add(message);
    if (delay != null) await delay!.future;
    if (failOnce) {
      failOnce = false;
      saved = message;
      throw const ServiceError('等待回执超时');
    }
    saved = null;
    await super.sendPayload(session, text, payload, clientId: clientId, keepDraft: keepDraft);
  }
}

class _SameNameSession extends LayoutSession {
  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('group/member/list')) {
      return [
        {'userId': userId},
        {'userId': 'he', 'groupNickName': '阿禾'},
        {'userId': 'qiao', 'username': '小乔', 'groupNickName': '阿禾'},
      ];
    }
    return super.post(path, body);
  }
}

class _DelayedStop extends FakeVoiceInput {
  final stopped = Completer<String>();

  @override
  Future<String?> stop() => stopped.future;
}

Json _incoming() => {
  'id': '1',
  'sessionId': 'user1',
  'msgType': 'text',
  'fromId': 'he',
  'content': {'text': '周六见'},
};

void main() {
  final editor = find.byType(TextField);

  testWidgets('被移出群聊后关闭语音输入、隐藏操作与消息，保留返回入口', (t) async {
    final api = _DeliverySession();
    final container = await start(t, session: api);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '林语设计小组');
    await icon(t, '语音');
    expect(find.byType(HoldToTalk), findsOneWidget);
    ctrl.install(ctrl.current.peer('design').copyWith(removed: true, hidden: true));
    await settle(t);
    expect(find.text('你已不在该群聊中'), findsOneWidget);
    expect(find.byType(HoldToTalk), findsNothing);
    expect(editor, findsNothing);
    expect(find.bySemanticsLabel('通话'), findsNothing);
    expect(find.bySemanticsLabel('更多'), findsNothing);
    await icon(t, '返回');
    expect(find.text('夏禾'), findsOneWidget);
    expect(api.sent, isEmpty);
  });

  testWidgets('保存录音期间切换到别处又返回，不会补发旧录音', (t) async {
    final mic = _DelayedStop();
    final sent = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: HoldToTalk(
            onStart: () async {},
            createInput: () => mic,
            onSend: (path, _) async => sent.add(path),
          ),
        ),
      ),
    );
    final hold = find.byType(HoldToTalk);
    final finger = await t.startGesture(t.getCenter(hold));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 1200));
    await finger.up();
    await t.pump();
    expect(mic.started, isTrue);
    final navigator = Navigator.of(t.element(hold));
    unawaited(navigator.push<void>(MaterialPageRoute(builder: (_) => const Scaffold())));
    await settle(t);
    navigator.pop();
    await settle(t);
    mic.stopped.complete('voice.m4a');
    await settle(t);
    expect(mic.disposed, isTrue);
    expect(sent, isEmpty);
  });

  testWidgets('转发回执晚于新会话打开，不会把新会话弹出', (t) async {
    final api = _DeliverySession()..delay = Completer<void>();
    await start(t, session: api);
    final router = GoRouter.of(t.element(find.text('消息').first));
    unawaited(router.push<void>('/forward', extra: const Message(id: 8, text: '周六见')));
    await settle(t);
    await tap(t, '林语设计小组');
    await t.tap(find.text('发送'));
    await t.pump();
    expect(api.sent, hasLength(1));
    unawaited(router.push<void>('/chat/he'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    api.delay!.complete();
    await settle(t);
    expect(editor, findsOneWidget);
    expect(find.text('夏禾'), findsOneWidget);
    await icon(t, '返回');
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('转发给'), findsNothing);
    expect(api.historyByRoom['group1']!.single['content'], {'text': '周六见'});
    expect(api.sent, hasLength(1));
  });

  for (final deleteFirst in [true, false]) {
    testWidgets('同名提醒删除${deleteFirst ? "前" : "后"}一个后只通知保留的人', (t) async {
      final api = _SameNameSession();
      await start(t, session: api);
      await tap(t, '林语设计小组');
      await t.enterText(editor, '   @');
      await settle(t);
      await tap(t, '阿禾（he）');
      await t.enterText(editor, '   @阿禾 @');
      await settle(t);
      await tap(t, '阿禾（qiao）');
      expect(t.widget<TextField>(editor).controller!.text, '   @阿禾 @阿禾 ');
      await t.showKeyboard(editor);
      t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: '   @阿禾 ',
          selection: TextSelection.collapsed(offset: deleteFirst ? 3 : 7),
        ),
      );
      await settle(t);
      await icon(t, '发送');
      expect(api.historyByRoom['group1']!.single['mentions'], [
        {'id': deleteFirst ? 'qiao' : 'he', 'mentionType': 'user'},
      ]);
    });
  }

  testWidgets('等待回执时拦截键盘重复发送，收到回执后保留新草稿', (t) async {
    final api = _DeliverySession()..delay = Completer<void>();
    final container = await start(t, session: api);
    await tap(t, '夏禾');
    await t.enterText(editor, '第一条');
    await settle(t);
    await icon(t, '发送');
    await t.enterText(editor, '第二条');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await settle(t);
    expect(find.text('上一条消息正在发送'), findsOneWidget);
    expect(api.sent.map((e) => e.text), ['第一条']);
    api.delay!.complete();
    await settle(t);
    expect(t.widget<TextField>(editor).controller!.text, '第二条');
    expect(container.read(workspaceProvider).peer('he').draft, '第二条');
    expect(find.bySemanticsLabel('发送'), findsOneWidget);
  });

  testWidgets('引用重试沿用原标识，发送成功后不再引用上一条', (t) async {
    final api = _DeliverySession()
      ..historyByRoom['user1'] = [_incoming()]
      ..failOnce = true;
    await start(t, session: api);
    await tap(t, '夏禾');
    await t.longPress(find.byKey(const ValueKey('bubble-1')));
    await settle(t);
    await tap(t, '引用回复');
    await t.enterText(editor, '好');
    await settle(t);
    await icon(t, '发送');
    expect(find.byKey(const ValueKey('reply-draft')), findsOneWidget);
    await tap(t, '重试');
    expect(api.sent, hasLength(2));
    expect(api.sent.last.clientId, api.sent.first.clientId);
    expect(api.sent.last.payload['quoteMsgId'], '1');
    expect(find.byKey(const ValueKey('reply-draft')), findsNothing);
    expect(t.widget<TextField>(editor).controller!.text, isEmpty);
  });

  testWidgets('超时后收到原消息回执，输入框及引用一起清除且无需重发', (t) async {
    final api = _DeliverySession()
      ..historyByRoom['user1'] = [_incoming()]
      ..failOnce = true;
    final container = await start(t, session: api);
    await tap(t, '夏禾');
    await t.longPress(find.byKey(const ValueKey('bubble-1')));
    await settle(t);
    await tap(t, '引用回复');
    await t.enterText(editor, '好');
    await settle(t);
    await icon(t, '发送');
    final pending = api.saved!;
    api.saved = null;
    api.historyByRoom['user1']!.add({
      ...pending.payload,
      'fromId': api.userId,
      'id': '100',
      'sessionId': 'user1',
      'clientMsgId': pending.clientId,
    });
    await container.read(workspaceProvider.notifier).loadHistory('he');
    await settle(t);
    expect(api.sent, hasLength(1));
    expect(find.byKey(const ValueKey('reply-draft')), findsNothing);
    expect(find.text('重试'), findsNothing);
    expect(t.widget<TextField>(editor).controller!.text, isEmpty);
  });

  testWidgets('资料页覆盖聊天时不发送已读，返回聊天后确认最新消息', (t) async {
    final api = _DeliverySession();
    final container = await start(t, session: api);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '夏禾');
    await icon(t, '更多');
    api.historyByRoom['user1'] = [_incoming()];
    ctrl.install(ctrl.current.peer('he').copyWith(unread: 1));
    await ctrl.loadHistory('he');
    await settle(t);
    expect(api.reads, isEmpty);
    expect(ctrl.current.peer('he').unread, 1);
    await back(t);
    expect(api.reads, ['1']);
    expect(ctrl.current.peer('he').unread, 0);
  });

  testWidgets('发送后立即退出再进入，回执到达前不会重复提交', (t) async {
    final api = _DeliverySession()..delay = Completer<void>();
    await start(t, session: api);
    await tap(t, '夏禾');
    await t.enterText(editor, '稍后到');
    await settle(t);
    await icon(t, '发送');
    await icon(t, '返回');
    await tap(t, '夏禾');
    await icon(t, '发送');
    expect(api.sent, hasLength(1));
    expect(find.text('上一条消息正在发送'), findsOneWidget);
    api.delay!.complete();
    await settle(t);
    expect(t.widget<TextField>(editor).controller!.text, isEmpty);
    expect(find.byKey(const ValueKey('bubble-100')), findsOneWidget);
  });

  testWidgets('重试转发消息时保留同内容的输入框草稿', (t) async {
    final api = _DeliverySession()
      ..saved = const PendingText('forward-id', '你好', {
        'msgType': 'text',
        'content': {'text': '你好'},
      }, keepDraft: true);
    final container = await start(t, session: api);
    container.read(workspaceProvider.notifier).draft('he', '你好');
    await settle(t);
    await tap(t, '夏禾');
    expect(container.read(workspaceProvider.notifier).pendingFor('he')?.clientId, 'forward-id');
    expect(find.text('待确认  你好'), findsOneWidget);
    await tap(t, '重试');
    expect(api.sent.single.clientId, 'forward-id');
    expect(api.sent.single.keepDraft, isTrue);
    expect(t.widget<TextField>(editor).controller!.text, '你好');
    expect(find.text('重试'), findsNothing);
  });
}
