import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _DelayedInvite extends LayoutSession {
  final started = Completer<void>();
  final response = Completer<Json>();
  Completer<void>? mediaDelay;
  final hangups = <Object?>[];
  final records = <Json>[];
  int tokenRequests = 0;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    switch (path) {
      case 'voip/v1/livekit/info':
        return {'enabled': true, 'host': 'wss://media.invalid'};
      case 'voip/v1/av-call/user/invite':
        started.complete();
        return response.future;
      case 'voip/v1/livekit/token/user':
        tokenRequests++;
        await mediaDelay?.future;
        throw const ServiceError('测试中禁止建立媒体连接');
      case 'voip/v1/av-call/user/hangup':
        hangups.add(body);
        return null;
      case 'basic/v1/message/send':
        records.add((body! as Json)['content']! as Json);
        return null;
      default:
        return super.post(path, body);
    }
  }
}

Future<Calls> _start(_DelayedInvite api) async {
  final container = ProviderContainer(
    overrides: [
      sessionProvider.overrideWithValue(api),
      initialProvider.overrideWithValue(await restore(api)),
    ],
  );
  final ctrl = container.read(workspaceProvider.notifier);
  ctrl.foreground = false;
  addTearDown(() async {
    await ctrl.persisted;
    container.dispose();
    api.close();
  });
  await ctrl.refresh();
  return container.read(callsProvider);
}

void main() {
  for (final action in ['hangup', 'taskRemoved']) {
    testWidgets('后台 $action 只结束本次通话，重复操作和旧通知不能误挂下一通', (t) async {
      final api = _DelayedInvite();
      final scope = await start(t, session: api);
      final calls = scope.read(callsProvider);
      final peer = calls.ctrl.current.peer('he');
      Future<void> dispatch(String token) async {
        await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          'chat.linyu.mobile/background',
          const StandardMethodCodec().encodeMethodCall(MethodCall(action, token)),
          (_) {},
        );
        await settle(t);
      }

      Conversation begin() {
        final call = Conversation(peer.id, false, true, sid: peer.session)..phase = Phase.talking;
        call.elapsed.start();
        calls.active = call;
        calls.minimize();
        return call;
      }

      final first = begin();
      await dispatch(first.controlId);
      expect(calls.active, isNull);
      expect(api.hangups, [
        {'userId': peer.id},
      ]);
      expect(api.records.single['callStatus'], 'ended');
      final second = begin();
      await dispatch(first.controlId);
      expect(calls.active, same(second));
      expect(api.hangups, hasLength(1));
      await calls.end(remote: true);
      await settle(t);
    });
  }
  for (final outcome in ['取消', '无人接听', '媒体连接失败', '邀请返回前取消']) {
    testWidgets('拨出后$outcome，延迟返回也不会留下回铃音', (t) async {
      const channel = MethodChannel('chat.linyu.mobile/background');
      final bridge = t.binding.defaultBinaryMessenger;
      final sounds = <String>[];
      bridge.setMockMethodCallHandler(channel, (call) async {
        if (['ringback', 'tone', 'silence'].contains(call.method)) sounds.add(call.method);
        return null;
      });
      addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
      final media = Completer<void>();
      final api = _DelayedInvite()..mediaDelay = media;
      final scope = await start(t, session: api);
      final calls = scope.read(callsProvider);
      final peer = calls.ctrl.current.peer('he');
      final dial = calls.dial(peer, outcome == '无人接听', []);
      await t.pump();
      expect(api.started.isCompleted, isTrue);
      expect(sounds, isEmpty);
      final early = outcome == '邀请返回前取消';
      final cancel = early ? calls.end() : null;
      api.response.complete({'sessionId': peer.session});
      await t.pump();
      expect(sounds, early ? isEmpty : equals(['ringback']));
      if (outcome == '取消') await calls.end();
      if (outcome == '无人接听') await t.pump(const Duration(seconds: 46));
      if (outcome != '媒体连接失败') expect(calls.active, isNull);
      media.complete();
      await t.pump();
      await dial;
      await cancel;
      await settle(t);
      expect(calls.active, isNull);
      expect(sounds, early ? isEmpty : equals(['ringback', 'silence']));
    });
  }

  for (final video in [false, true]) {
    test('对端在${video ? '视频' : '语音'}邀请响应之前拒接，不再进入媒体房间或重复挂断', () async {
      final api = _DelayedInvite();
      final calls = await _start(api);
      final peer = calls.ctrl.current.peer('he');
      final dial = calls.dial(peer, video, []);
      await api.started.future;
      calls.receive({'action': 'hangup', 'sessionId': 'other', 'fromId': 'another'});
      expect(calls.active?.id, peer.id);
      calls.receive({'action': 'hangup', 'sessionId': peer.session, 'fromId': peer.id});
      final dismissed = calls.active == null;
      api.response.complete({'sessionId': peer.session});
      await dial;
      expect(dismissed, isTrue);
      expect(api.tokenRequests, 0);
      expect(api.hangups, isEmpty);
      expect(api.records, isEmpty);
    });
  }

  test('本人在邀请响应之前取消，邀请成功后只挂断一次并保留取消记录', () async {
    final api = _DelayedInvite();
    final calls = await _start(api);
    final peer = calls.ctrl.current.peer('he');
    final dial = calls.dial(peer, false, []);
    await api.started.future;
    final cancel = calls.end();
    expect(calls.active, isNull);
    expect(api.hangups, isEmpty);
    api.response.complete({'sessionId': peer.session});
    await Future.wait([dial, cancel]);
    expect(api.tokenRequests, 0);
    expect(api.hangups, [
      {'userId': peer.id},
    ]);
    expect(api.records.map((r) => r['callStatus']), ['canceled']);
  });

  test('取消后等待邀请响应时，其他人的来电仍可接收，旧请求不能结束新来电', () async {
    final api = _DelayedInvite();
    final calls = await _start(api);
    final peer = calls.ctrl.current.peer('he');
    final dial = calls.dial(peer, true, []);
    await api.started.future;
    final cancel = calls.end();
    calls.receive({'action': 'invite', 'sessionId': 'other', 'sceneType': 'user', 'fromId': 'new'});
    api.response.complete({'sessionId': peer.session});
    await Future.wait([dial, cancel]);
    expect(calls.active?.id, 'new');
    expect(calls.active?.phase, Phase.incoming);
    expect(api.hangups, [
      {'userId': peer.id},
    ]);
    await calls.end(remote: true);
  });

  test('取消后邀请本身失败，不挂断其他会话，不留下虚假记录', () async {
    final api = _DelayedInvite();
    final calls = await _start(api);
    final peer = calls.ctrl.current.peer('he');
    final dial = calls.dial(peer, true, []);
    await api.started.future;
    final cancel = calls.end();
    api.response.completeError(const ServiceError('邀请失败'));
    await Future.wait([dial, cancel]);
    expect(calls.active, isNull);
    expect(api.tokenRequests, 0);
    expect(api.hangups, isEmpty);
    expect(api.records, isEmpty);
  });

  test('来电响铃时其他好友呼入只回忙线，同一会话重推不打断', () async {
    final api = _DelayedInvite();
    final calls = await _start(api);
    const invite = {'action': 'invite', 'sessionId': 'user1', 'sceneType': 'user', 'fromId': 'he'};
    calls.receive(invite);
    final current = calls.active;
    calls.receive(invite);
    calls.receive({'action': 'invite', 'sessionId': 'other', 'sceneType': 'user', 'fromId': 'new'});
    expect(calls.active, same(current));
    expect(api.hangups, [
      {'userId': 'new'},
    ]);
    await calls.end(remote: true);
    expect(api.records, isEmpty);
  });

  test('未接来电超时不重复挂断和写通话记录，下一通仍可拒接', () async {
    final api = _DelayedInvite();
    final calls = await _start(api);
    const invite = {'action': 'invite', 'sessionId': 'user1', 'sceneType': 'user', 'fromId': 'he'};
    calls.receive(invite);
    await calls.end(timeout: true);
    expect(calls.active, isNull);
    expect(api.hangups, isEmpty);
    expect(api.records, isEmpty);
    calls.receive(invite);
    await calls.end();
    expect(api.hangups, hasLength(1));
    expect(api.records.map((r) => r['callStatus']), ['rejected']);
  });
}
