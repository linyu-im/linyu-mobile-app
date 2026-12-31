import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/features/chats/hold_to_talk.dart';

class FakeVoiceInput implements VoiceInput {
  late final interrupted = StreamController<void>(onCancel: () async {});
  late final level = StreamController<double>(onCancel: () async {});
  Completer<bool>? permission;
  Completer<void>? starting;
  bool started = false;
  bool canceled = false;
  bool disposed = false;

  @override
  Future<bool> hasPermission() => permission?.future ?? Future.value(true);
  @override
  Future<void> start() async {
    started = true;
    await starting?.future;
    for (final v in [.2, .4, .8, .5, .1, .7, .9, .4, .8, .2, .3, .8, .6, .2, .8, .5]) {
      level.add(v);
    }
  }

  @override
  Stream<void> get interruptions => interrupted.stream;
  @override
  Stream<double> get levels => level.stream;
  @override
  Future<String?> stop() async => 'voice.m4a';
  @override
  Future<void> cancel() async {
    canceled = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    // No listener when permission is denied, so do not await stream completion.
    unawaited(interrupted.close());
    unawaited(level.close());
  }
}

void main() {
  late FakeVoiceInput mic;
  late List<int> sent;
  setUp(() {
    mic = FakeVoiceInput();
    sent = [];
  });

  Future<TestGesture> press(WidgetTester tester, {int ms = 200}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: HoldToTalk(
            onStart: () async {},
            createInput: () => mic,
            onSend: (path, seconds) async {
              expect(path, 'voice.m4a');
              expect(mic.disposed, isFalse);
              sent.add(seconds);
            },
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(tester.getCenter(find.text('按住说话')));
    await tester.pump(Duration(milliseconds: ms));
    return gesture;
  }

  testWidgets('quick tap never starts recording', (tester) async {
    final finger = await press(tester, ms: 80);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(mic.started, isFalse);
    expect(sent, isEmpty);
  });

  testWidgets('press, slide up then back down, release sends once', (tester) async {
    final finger = await press(tester);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('00:01'), findsOneWidget);
    await finger.moveBy(const Offset(0, -82));
    await tester.pump();
    expect(find.text('松开取消'), findsOneWidget);
    await finger.moveBy(const Offset(0, 75));
    await tester.pump();
    expect(find.text('松开发送'), findsOneWidget);
    await finger.up();
    await tester.pump();
    expect(sent, [1]);
    expect(mic.disposed, isTrue);
    expect(find.text('松开发送'), findsNothing);
  });

  for (final cancel in [false, true]) {
    testWidgets('limit waits for release, cancel=$cancel', (tester) async {
      final finger = await press(tester);
      await tester.pump(const Duration(seconds: 62));
      expect(find.text('已录满 60 秒'), findsOneWidget);
      expect(sent, isEmpty);
      if (cancel) await finger.moveBy(const Offset(0, -90));
      await finger.up();
      await tester.pump();
      expect(sent, cancel ? <int>[] : [60]);
      expect(mic.disposed, isTrue);
    });
  }

  for (final reason in ['swipe', 'pointer', 'short', 'interrupt', 'inactive', 'dispose']) {
    testWidgets('discard on $reason', (tester) async {
      final finger = await press(tester);
      await tester.pump(Duration(seconds: reason == 'short' ? 0 : 2));
      switch (reason) {
        case 'swipe':
          await finger.moveBy(const Offset(0, -90));
        case 'pointer':
          await finger.cancel();
        case 'interrupt':
          mic.interrupted.add(null);
          await tester.pump();
        case 'inactive':
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        case 'dispose':
          await tester.pumpWidget(const SizedBox());
      }
      if (reason != 'pointer') await finger.up();
      await tester.pump();
      expect(mic.canceled, isTrue);
      expect(mic.disposed, isTrue);
      expect(sent, isEmpty);
      expect(find.text('松开发送'), findsNothing);
    });
  }

  testWidgets('release during permission prompt never starts the microphone', (tester) async {
    mic.permission = Completer<bool>();
    final finger = await press(tester);
    await finger.up();
    mic.permission!.complete(true);
    await tester.pump();
    expect(mic.started, isFalse);
    expect(mic.disposed, isTrue);
    expect(sent, isEmpty);
  });

  testWidgets('release during native startup discards pending recording', (tester) async {
    mic.starting = Completer<void>();
    final finger = await press(tester);
    await finger.up();
    mic.starting!.complete();
    await tester.pump();
    expect(mic.canceled, isTrue);
    expect(mic.disposed, isTrue);
    expect(sent, isEmpty);
  });
}
