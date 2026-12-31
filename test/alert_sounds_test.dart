import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/calls/controller.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _Events extends LayoutSession {
  final bus = StreamController<Json>.broadcast();
  @override
  Stream<Json> get events => bus.stream;
  void message(String id, {String from = 'he'}) => bus.add({
    'type': 'message',
    'content': {
      'id': id,
      'fromId': from,
      'toId': 'self',
      'sceneType': 'user',
      'sessionId': 'user1',
    },
  });
}

void main() {
  testWidgets('前台只为新收到的消息发声，过滤本人、重发、连发、当前会话和关闭提醒', (t) async {
    const channel = MethodChannel('chat.linyu.mobile/background');
    final bridge = t.binding.defaultBinaryMessenger;
    final methods = <MethodCall>[];
    bridge.setMockMethodCallHandler(channel, (call) async {
      methods.add(call);
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    final api = _Events();
    addTearDown(api.bus.close);
    final scope = await start(t, session: api);
    final ctrl = scope.read(workspaceProvider.notifier);
    api.message('me', from: 'self');
    await t.pump();
    expect(methods.where((e) => e.method == 'tone'), isEmpty);
    api
      ..message('a')
      ..message('a')
      ..message('b');
    await t.pump();
    expect(methods.where((e) => e.method == 'tone').map((e) => e.arguments), ['message']);
    await tap(t, '夏禾');
    expect(ctrl.visibleChatId, 'he');
    api.message('c');
    await t.pump();
    ctrl.update(ctrl.current.copyWith(alerts: false));
    await back(t);
    api.message('d');
    await t.pump();
    expect(methods.where((e) => e.method == 'tone'), hasLength(1));
  });

  testWidgets('静音消息仍可接听，来电铃声跟随独立开关并及时停铃', (t) async {
    const channel = MethodChannel('chat.linyu.mobile/background');
    final bridge = t.binding.defaultBinaryMessenger;
    final sounds = <String>[];
    bridge.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'tone') sounds.add(call.arguments! as String);
      if (call.method == 'silence') sounds.add('stop');
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    final api = _Events();
    addTearDown(api.bus.close);
    final scope = await start(t, session: api);
    final ctrl = scope.read(workspaceProvider.notifier);
    final calls = scope.read(callsProvider);
    ctrl.update(ctrl.current.copyWith(messageSound: false, callAlerts: true));
    api.message('silent');
    await t.pump();
    expect(sounds, isEmpty);
    ctrl.update(ctrl.current.copyWith(alerts: false));
    calls.receive(const {
      'action': 'invite',
      'sessionId': 'user1',
      'fromId': 'he',
      'sceneType': 'user',
      'callType': 'audio',
    });
    await t.pump();
    expect(sounds, ['audio']);
    ctrl.update(ctrl.current.copyWith(callSound: false));
    await t.pump();
    expect(sounds, ['audio', 'stop']);
    expect(calls.active, isNotNull);
    await calls.end(remote: true);
    await settle(t);
  });

  testWidgets('音视频邀请不会重复起铃，切到后台、回前台和远端挂断及时停铃', (t) async {
    const channel = MethodChannel('chat.linyu.mobile/background');
    final bridge = t.binding.defaultBinaryMessenger;
    final sounds = <String>[];
    bridge.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'tone' || call.method == 'silence') {
        sounds.add('${call.method}/${call.arguments}');
      }
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    const invite = {
      'action': 'invite',
      'sessionId': 'user1',
      'fromId': 'he',
      'sceneType': 'user',
      'callType': 'video',
    };
    calls
      ..receive(invite)
      ..receive(invite);
    await t.pump();
    expect(sounds, ['tone/video']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(sounds.last, 'silence/null');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(sounds.last, 'tone/video');
    calls.receive({...invite, 'action': 'hangup'});
    await t.pump();
    expect(sounds, ['tone/video', 'silence/null', 'tone/video', 'silence/null']);
    await settle(t);
    calls.receive({...invite, 'callType': 'audio'});
    await t.pump();
    expect(sounds.last, 'tone/audio');
    await calls.end(remote: true);
    await settle(t);
    expect(sounds.last, 'silence/null');
  });

  testWidgets('主叫语音和视频独立于消息通知，邀请成功起铃，等待不重播，接通或拒接停铃', (t) async {
    const channel = MethodChannel('chat.linyu.mobile/background');
    final bridge = t.binding.defaultBinaryMessenger;
    final sounds = <Object?>[];
    bridge.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'tone' || call.method == 'ringback') sounds.add(call.method);
      if (call.method == 'silence') sounds.add('stop');
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    void resume() {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    final ctrl = scope.read(workspaceProvider.notifier);
    ctrl.update(ctrl.current.copyWith(alerts: false));
    await settle(t);
    for (final video in [false, true]) {
      sounds.clear();
      final outgoing = Conversation('he', false, video);
      calls.active = outgoing;
      resume();
      await t.pump();
      expect(sounds, isEmpty);
      outgoing.sid = 'user1';
      resume();
      await t.pump();
      expect(sounds, ['ringback']);
      outgoing.phase = Phase.waiting;
      resume();
      await t.pump();
      expect(sounds, ['ringback']);
      if (video) {
        outgoing.phase = Phase.talking;
        resume();
      } else {
        calls.receive({'action': 'hangup', 'sessionId': 'user1'});
      }
      await settle(t);
      expect(sounds, ['ringback', 'stop']);
      await calls.end(remote: true);
      await settle(t);
    }
    sounds.clear();
    calls.active = Conversation('he', false, true, sid: 'user1')..phase = Phase.waiting;
    resume();
    await t.pump();
    expect(sounds, isEmpty);
    await calls.end(remote: true);
    await settle(t);
  });
}
