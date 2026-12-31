import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/features/calls/call_view.dart';
import 'package:linyu/features/calls/controller.dart';

import 'support/harness.dart';

void main() {
  const channel = MethodChannel('chat.linyu.mobile/display');
  const local = ValueKey('test-local');
  const remote = ValueKey('test-remote');
  const tile = ValueKey('local-view');
  const other = ValueKey('remote-view');
  const screen = Size(360, 780);

  Future<void> show(
    WidgetTester t,
    Conversation call, {
    bool dark = false,
    bool camera = false,
    bool peer = false,
    bool group = false,
    double scale = 1,
    ValueChanged<String>? control,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(
            size: t.view.physicalSize,
            padding: const EdgeInsets.only(top: 26, bottom: 18),
            textScaler: TextScaler.linear(scale),
          ),
          child: CallView(
            key: ObjectKey(call),
            call: call,
            name: '夏禾',
            status: '等待对方接听…',
            portrait: (size) => SizedBox.square(
              dimension: size,
              child: const ColoredBox(color: Colors.green),
            ),
            remote: [
              if (peer) const ColoredBox(key: remote, color: Colors.blue),
              if (group) const ColoredBox(color: Colors.blueGrey),
            ],
            local: camera ? const ColoredBox(key: local, color: Colors.pink) : null,
            members: const [],
            onEnd: () {},
            onAnswer: (_) {},
            onControl: control ?? (_) {},
          ),
        ),
      ),
    );
    await settle(t);
  }

  testWidgets('点击小窗可双向交换，视频渲染组件保持挂载，关摄像头后恢复对方主画面', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = screen;
    addTearDown(t.view.reset);
    final call = Conversation('he', false, true)
      ..phase = Phase.talking
      ..camera = true;
    final taps = <String>[];
    await show(t, call, camera: true, peer: true, control: taps.add);
    final first = t.element(find.byKey(local));
    final second = t.element(find.byKey(remote));
    expect(t.getSize(find.byKey(other)), screen);
    expect(t.getSize(find.byKey(tile)).width, lessThan(100));
    await t.tap(find.byKey(tile));
    await settle(t);
    expect(t.getSize(find.byKey(tile)), screen);
    expect(t.getSize(find.byKey(other)).width, lessThan(100));
    expect(t.element(find.byKey(local)), same(first));
    expect(t.element(find.byKey(remote)), same(second));
    await tap(t, '翻转');
    expect(taps, ['flip']);
    await t.tap(find.byKey(other));
    await settle(t);
    expect(t.getSize(find.byKey(other)), screen);
    await t.tap(find.byKey(tile));
    await settle(t);
    call.camera = false;
    await show(t, call, peer: true);
    expect(find.byKey(tile), findsNothing);
    expect(t.getSize(find.byKey(other)), screen);
    expect(t.takeException(), isNull);
  });

  testWidgets('视频来电仅前台常亮，后台和结束释放，语音不申请', (t) async {
    final log = <Object?>[];
    final bridge = t.binding.defaultBinaryMessenger;
    bridge.setMockMethodCallHandler(channel, (m) async {
      if (m.method == 'keepScreenOn') log.add(m.arguments);
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final scope = await start(t);
    final calls = scope.read(callsProvider);
    const invite = {
      'action': 'invite',
      'sessionId': 'call1',
      'fromId': 'he',
      'sceneType': 'user',
      'callType': 'video',
    };
    calls.receive(invite);
    await settle(t);
    expect(log, [true]);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
      await t.pump();
    }
    expect(log, [true, false, true]);
    await calls.end(remote: true);
    await settle(t);
    expect(log, [true, false, true, false]);
    calls.receive({...invite, 'callType': 'audio'});
    await settle(t);
    expect(find.text('语音通话'), findsOneWidget);
    await calls.end(remote: true);
    await settle(t);
    expect(log, [true, false, true, false]);
  });

  testWidgets('来电界面跟随浅深色和系统栏，小屏横屏可点，视频恢复时主副画面互换仍有效', (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final call = Conversation('he', false, true, sid: 'sid');
    for (final size in [const Size(320, 568), const Size(667, 320)]) {
      t.view.physicalSize = size;
      for (final dark in [false, true]) {
        await show(t, call, dark: dark, scale: 1.3);
        final overlay = t.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find
              .descendant(
                of: find.byType(CallView),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .first,
        );
        expect(overlay.value.statusBarIconBrightness, dark ? Brightness.light : Brightness.dark);
        final text = t.widget<Text>(find.text('夏禾'));
        expect(text.style!.color!.computeLuminance(), dark ? greaterThan(.65) : lessThan(.18));
        expect(find.text('接听').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    }
    call
      ..phase = Phase.talking
      ..camera = true;
    await show(t, call, camera: true, scale: 1.3);
    await t.tap(find.byKey(tile));
    await settle(t);
    expect(t.getSize(find.byKey(tile)), t.view.physicalSize);
    await show(t, call, camera: true, peer: true, group: true, scale: 1.3);
    await t.tap(find.byKey(other));
    await settle(t);
    expect(t.getSize(find.byKey(other)), t.view.physicalSize);
    expect(find.text('挂断').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
