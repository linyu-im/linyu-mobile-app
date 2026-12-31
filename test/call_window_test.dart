import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/calls/call_window.dart';
import 'package:linyu/features/calls/controller.dart';

import 'support/harness.dart';

void main() {
  const channel = MethodChannel('chat.linyu.mobile/callWindow');
  const invite = {
    'action': 'invite',
    'fromId': 'he',
    'sessionId': 's',
    'sceneType': 'user',
    'callType': 'video',
  };

  testWidgets('返回收起通话，底层聊天可导航和输入，拖动贴边，恢复后仍是同一通话', (t) async {
    final scope = await start(t);
    await tap(t, '夏禾');
    final calls = scope.read(callsProvider);
    final ctrl = scope.read(workspaceProvider.notifier);
    calls.receive(invite);
    final call = calls.active!;
    await settle(t);
    expect(ctrl.visibleChatId, isNull);
    await back(t);
    expect(calls.active, same(call));
    expect(call.minimized, isTrue);
    expect(ctrl.visibleChatId, 'he');
    final window = find.byKey(const ValueKey('call-surface'));
    expect(find.bySemanticsLabel('返回通话'), findsOneWidget);
    expect(t.getSize(window).width, lessThan(104));
    await t.drag(window, const Offset(-235, 300));
    await settle(t);
    expect(t.getTopLeft(window).dx, closeTo(12, 1));
    t.view.viewInsets = const FakeViewPadding(bottom: 360);
    await settle(t);
    expect(t.getBottomRight(window).dy, lessThanOrEqualTo(492));
    t.view.resetViewInsets();
    await settle(t);
    await t.enterText(find.byType(EditableText).first, '仍可输入');
    await settle(t);
    expect(find.text('仍可输入'), findsOneWidget);
    await back(t);
    expect(find.text('消息'), findsWidgets);
    expect(window, findsOneWidget);
    await t.tap(window);
    await settle(t);
    expect(calls.active, same(call));
    expect(find.text('接听').hitTestable(), findsOneWidget);
    await icon(t, '缩小通话');
    expect(window, findsOneWidget);
    calls.receive({...invite, 'action': 'hangup'});
    await settle(t);
    expect(find.byType(CallWindow), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('返回时先请求系统通知，不抢占当前页面，授权后接管应用内小窗', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(channel, (m) async {
      requests.add(m.method);
      return m.method == 'configure' ? 'permission' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    calls.receive(invite);
    calls.active!.phase = Phase.talking;
    await settle(t);
    await back(t);
    expect(find.bySemanticsLabel('返回通话'), findsOneWidget);
    expect(requests, ['configure', 'overlayNotice']);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('visible', true)),
      (_) {},
    );
    await settle(t);
    expect(find.bySemanticsLabel('返回通话'), findsNothing);
    await calls.end(remote: true);
    await settle(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('点缩小也先通知，暂不授权保留小窗，同一通话不重复打扰，下一通可以重试', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    var opened = 0;
    messenger.setMockMethodCallHandler(channel, (m) async {
      if (m.method == 'overlayNotice') opened++;
      return m.method == 'configure' ? 'permission' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    for (final video in [false, true]) {
      calls.receive({...invite, 'callType': video ? 'video' : 'audio'});
      final call = calls.active!..phase = Phase.talking;
      await settle(t);
      await icon(t, '缩小通话');
      expect(opened, video ? 2 : 1);
      await icon(t, '返回通话');
      await back(t);
      expect(opened, video ? 2 : 1);
      expect(calls.active, same(call));
      expect(find.bySemanticsLabel('返回通话'), findsOneWidget);
      await calls.end(remote: true);
      await settle(t);
    }
  });

  testWidgets('退到后台时不在 Flutter 侧唤起弹窗，留给系统通知处理', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(channel, (m) async {
      requests.add(m.method);
      return m.method == 'configure' ? 'permission' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    calls.receive(invite);
    calls.active!.phase = Phase.waiting;
    calls.ctrl.foreground = false;
    calls.minimize();
    await settle(t);
    expect(requests, ['configure']);
    calls.ctrl.foreground = true;
    calls.restore();
    await settle(t);
    await back(t);
    expect(requests.last, 'overlayNotice');
    await calls.end(remote: true);
    await settle(t);
  });

  testWidgets('权限结果迟到时已挂断，不再打开说明弹窗', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    final pending = Completer<String>();
    final requests = <String>[];
    messenger.setMockMethodCallHandler(channel, (m) async {
      requests.add(m.method);
      if (m.arguments != null) return pending.future;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    calls.receive(invite);
    calls.active!.phase = Phase.talking;
    await settle(t);
    await back(t);
    await calls.end(remote: true);
    pending.complete('permission');
    await settle(t);
    expect(requests, ['configure', 'configure']);
    expect(find.byType(CallWindow), findsNothing);
  });

  for (final video in [false, true]) {
    testWidgets('${video ? '视频' : '语音'}系统悬浮窗不重复显示，单击恢复，挂断时通知原生释放', (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final configs = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (m) async {
        if (m.method != 'configure') return null;
        configs.add(m.arguments);
        return m.arguments is Map && (m.arguments as Map)['small'] == true ? 'visible' : 'hidden';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final scope = await start(t);
      final calls = scope.read(callsProvider);
      calls.receive({...invite, 'callType': video ? 'video' : 'audio'});
      final call = calls.active!..phase = Phase.talking;
      calls.minimize();
      await settle(t);
      expect((configs.last as Map)['video'], video);
      expect(call.nativeWindow, isTrue);
      expect(find.bySemanticsLabel('返回通话'), findsNothing);
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('restore')),
        (_) {},
      );
      await settle(t);
      expect(call.minimized, isFalse);
      expect(calls.active, same(call));
      expect(find.text('挂断').hitTestable(), findsOneWidget);
      await icon(t, '缩小通话');
      expect(call.nativeWindow, isTrue);
      await calls.end(remote: true);
      await settle(t);
      expect(configs.last, isNull);
      expect(t.takeException(), isNull);
    });
  }
}
