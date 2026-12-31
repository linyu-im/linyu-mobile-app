import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/media.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _Session extends LayoutSession {
  Completer<void>? hold;
  bool offline = false;
  int sends = 0;
  @override
  Future<void> sendPayload(
    String session,
    String text,
    Json payload, {
    required String clientId,
    bool keepDraft = false,
  }) async {
    sends++;
    if (offline) throw Exception('offline');
    await hold?.future;
    await super.sendPayload(session, text, payload, clientId: clientId, keepDraft: keepDraft);
  }
}

Future<void> _open(WidgetTester t, Message message) async {
  unawaited(t.element(find.text('消息').first).push<void>('/forward', extra: message));
  await settle(t);
  await tap(t, '林语设计小组');
}

void main() {
  final dialog = find.byType(Dialog);
  Finder inDialog(String text) => find.descendant(of: dialog, matching: find.text(text));

  test('发送公开昵称，转发未添加的联系人名片时保留原始身份', () async {
    final api = _Session();
    addTearDown(api.close);
    final w = await restore(api);
    final state = w.copyWith(
      threads: const [Peer(id: 'he', name: '夏禾', remark: '客户A')],
    );
    final media = MediaApi(api);
    final mine = await media.payload(const Message(id: 0, card: 'he', text: '[名片] 客户A'), state);
    expect(mine['content'], {'userId': 'he', 'userName': '夏禾'});
    final guest = await media.payload(const Message(id: 3, card: 'qiao', text: '[名片] 小乔'), state);
    expect(guest['content'], {'userId': 'qiao', 'userName': '小乔'});
  });

  testWidgets('资料页分享名片时分开显示收件人和内容，取消不发出', (t) async {
    final api = _Session();
    final container = await start(t, session: api);
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.install(ctrl.current.peer('he').copyWith(remark: '客户A'));
    await settle(t);
    unawaited(t.element(find.text('消息').first).push<void>('/person/he'));
    await settle(t);
    await tap(t, '分享名片');
    await tap(t, '林语设计小组');
    expect(inDialog('林语设计小组'), findsOneWidget);
    expect(inDialog('个人名片'), findsOneWidget);
    expect(inDialog('夏禾'), findsOneWidget);
    expect(inDialog('客户A'), findsNothing);
    await tap(t, '取消');
    expect(api.sends, 0);
    expect(find.text('转发给'), findsOneWidget);
    await tap(t, '林语设计小组');
    await tap(t, '发送');
    expect(api.sends, 1);
    expect(api.historyByRoom['group1']!.single['content'], {'userId': 'he', 'userName': '夏禾'});
    expect(find.text('好友资料'), findsOneWidget);
  });

  testWidgets('从会话长按转发不会夹带引用、提醒和目标会话草稿，重复点击只发送一次', (t) async {
    final api = _Session()..hold = Completer<void>();
    api.historyByRoom['user1'] = [
      {
        'id': '81',
        'fromId': 'he',
        'sessionId': 'user1',
        'msgType': 'text',
        'content': {'text': '不要带走的内容'},
      },
      {
        'id': '82',
        'fromId': 'he',
        'sessionId': 'user1',
        'quoteMsgId': '81',
        'msgType': 'text',
        'content': {'text': '今晚见'},
      },
    ];
    final container = await start(t, session: api);
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.draft('design', '草稿保留');
    await tap(t, '夏禾');
    await t.longPress(find.byKey(const ValueKey('bubble-82')));
    await settle(t);
    await tap(t, '转发');
    await tap(t, '林语设计小组');
    expect(inDialog('今晚见'), findsOneWidget);
    expect(inDialog('不要带走的内容'), findsNothing);
    final send = inDialog('发送');
    await t.tap(send);
    await t.pump();
    await t.tapAt(t.getBottomRight(dialog) - const Offset(60, 35));
    await t.pump();
    api.hold!.complete();
    await settle(t);
    expect(api.sends, 1);
    final sent = api.historyByRoom['group1']!.single;
    expect(sent.containsKey('quoteMsgId'), isFalse);
    expect(sent.containsKey('mentions'), isFalse);
    expect(ctrl.current.peer('design').draft, '草稿保留');
    expect(find.byKey(const ValueKey('bubble-82')), findsOneWidget);
  });

  testWidgets('发送失败保留预览，不自动重复发送，仍可取消', (t) async {
    final api = _Session()..offline = true;
    await start(t, session: api);
    await _open(t, const Message(id: 9, text: '晚点见'));
    await tap(t, '发送');
    expect(inDialog('未能确认发送，请检查聊天记录'), findsOneWidget);
    expect(inDialog('晚点见'), findsOneWidget);
    await tap(t, '取消');
    expect(api.sends, 1);
    expect(api.historyByRoom['group1'], isNull);
  });

  testWidgets('从视频消息进入文件详情再分享，保留视频类型、文件信息和封面', (t) async {
    final api = _Session();
    api.historyByRoom['user1'] = [
      {
        'id': '345',
        'sessionId': 'user1',
        'fromId': 'he',
        'msgType': 'video',
        'content': {
          'videoName': '海边.mp4',
          'videoSize': 2048,
          'videoUrl': '/coast.mp4',
          'VideoThumbUrl': '/sunset.jpg',
        },
      },
    ];
    await start(t, session: api);
    await tap(t, '夏禾');
    await tap(t, '海边.mp4');
    expect(find.text('查看视频封面'), findsOneWidget);
    await tap(t, '分享给好友');
    await tap(t, '林语设计小组');
    expect(inDialog('海边.mp4'), findsOneWidget);
    await tap(t, '发送');
    final sent = api.historyByRoom['group1']!.single;
    expect(sent['msgType'], 'video');
    expect(sent['content'], {
      'videoName': '海边.mp4',
      'videoSize': 2048,
      'videoUrl': '/coast.mp4',
      'videoThumbUrl': '/sunset.jpg',
    });
  });

  testWidgets('小屏深色大字体可以预览文本、图片、表情、语音、云盘文件并取消', (t) async {
    final api = _Session();
    await start(t, session: api, dark: true, scale: 1.4, size: const Size(320, 630));
    const file = DriveFile(id: 'd', name: '出行计划.pdf', size: '23 KB', kind: 'pdf');
    for (final message in [
      Message(id: 1, text: '周末出行的建议。' * 160),
      const Message(id: 2, text: '[图片]', image: 'https://test.invalid/pic.jpg'),
      const Message(id: 3, text: '[表情] 比心', sticker: 1),
      const Message(id: 4, text: '[云盘分享]', file: file, cloud: true),
      const Message(id: 5, text: '[语音]', voice: 7, voicePath: 'https://test.invalid/note.aac'),
    ]) {
      await _open(t, message);
      expect(inDialog('林语设计小组'), findsOneWidget);
      expect(inDialog('发送').hitTestable(), findsOneWidget);
      if (message.image != null || message.sticker != null) {
        expect(find.descendant(of: dialog, matching: find.byType(Image)), findsWidgets);
        expect(inDialog(message.text), findsNothing);
      } else if (message.cloud) {
        expect(inDialog(file.name), findsOneWidget);
      } else if (message.voice != null) {
        expect(inDialog('7″'), findsOneWidget);
      } else {
        expect(inDialog(message.text), findsOneWidget);
      }
      await tap(t, '取消');
      await back(t);
      expect(t.takeException(), isNull);
    }
    expect(api.sends, 0);
  });
}
