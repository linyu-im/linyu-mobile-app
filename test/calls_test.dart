import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/platform/notifications.dart';
import 'package:linyu/ui/components.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

void main() {
  test('自建媒体服务仅接受加密地址，未配中继时不继承公共 STUN', () {
    const origin = 'https://im.example.test';
    expect(
      callHost({'enabled': true, 'host': 'https://video.example.test'}, origin),
      'wss://video.example.test',
    );
    expect(
      () => callHost({'enabled': true, 'host': 'ws://video.example.test'}, origin),
      throwsA(isA<ServiceError>()),
    );
    expect(
      () => callHost({'enabled': false, 'host': 'wss://video.example.test'}, origin),
      throwsA(isA<ServiceError>()),
    );
    expect(iceServers({}), isEmpty);
    final servers = iceServers({
      'iceServers': [
        {
          'urls': ['stun:stun.l.google.com:19302'],
        },
        {
          'urls': ['turns:turn.example.test:5349'],
          'username': 'test',
          'credential': 'temp',
        },
      ],
    });
    expect(servers.single.urls, ['turns:turn.example.test:5349']);
  });
  test('消息通知识别群、本人消息和免打扰', () async {
    final api = LayoutSession();
    addTearDown(api.close);
    final w = await restore(api);
    final muted = w.me.copyWith(id: 'group', muted: true, members: ['me', 'friend']);
    const msg = {'sceneType': 'group', 'fromId': 'friend', 'toId': 'group'};
    expect(notificationPeer(msg, w, 'self'), 'group');
    expect(notificationPeer(msg, w, 'friend'), isNull);
    expect(notificationPeer(msg, w.copyWith(alerts: false), 'self'), isNull);
    expect(notificationPeer(msg, w.copyWith(threads: [muted]), 'self'), isNull);
    expect(notificationPeer({'fromId': 'friend'}, w, 'self'), 'friend');
  });
  test('通话记录与桌面端秒数、未接状态一致', () {
    expect(
      messageBody({
        'msgType': 'call_record',
        'content': {'callType': 'video', 'duration': 65, 'callStatus': 'ended'},
      }),
      '视频通话 · 1:05',
    );
    expect(
      messageBody({
        'msgType': 'call_record',
        'content': {'callType': 'audio', 'duration': 0, 'callStatus': 'missed'},
      }),
      '语音通话 · 未接听',
    );
  });
  testWidgets('来电覆盖当前页面、重复邀请和其他会话挂断不会覆盖通话', (t) async {
    final provider = await start(t, size: const Size(320, 600), scale: 1.15);
    final c = provider.read(callsProvider);
    c.receive({
      'fromId': 'he',
      'sceneType': 'user',
      'sessionId': 'first',
      'action': 'invite',
      'callType': 'video',
    });
    await t.pump();
    expect(find.text('接听'), findsOneWidget);
    expect(find.text('仅接收'), findsOneWidget);
    c.receive({'fromId': 'other', 'sessionId': 'second', 'action': 'invite'});
    c.receive({'sessionId': 'second', 'action': 'hangup'});
    expect(c.active!.id, 'he');
    c.receive({'sessionId': 'first', 'action': 'hangup'});
    await settle(t);
    expect(c.active, isNull);
    expect(find.text('消息'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('预览区域铺满屏幕，点击图片关闭', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => preview(context, const ColoredBox(color: Colors.blue)),
            child: const Text('图片'),
          ),
        ),
      ),
    );
    await t.tap(find.text('图片'));
    await settle(t);
    final viewer = find.byType(InteractiveViewer);
    expect(t.getSize(viewer), t.view.physicalSize / t.view.devicePixelRatio);
    await t.tap(viewer);
    await settle(t);
    expect(viewer, findsNothing);
  });
}
