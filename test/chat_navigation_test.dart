import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/home.dart';
import 'package:linyu/features/chats/chat.dart';
import 'package:linyu/features/profile/profile.dart';

import 'support/harness.dart';

// Send the same events as Android so a missing gesture detector cannot pass
// this test by falling back to a regular Navigator.pop on commit.
Future<void> _backEvent(
  WidgetTester t,
  String method, {
  double? progress,
  bool right = false,
}) async {
  const channel = SystemChannels.backGesture;
  final data = progress == null
      ? null
      : <String, Object>{
          'touchOffset': <double>[right ? 388 - 300 * progress : 5 + 300 * progress, 300],
          'progress': progress,
          'swipeEdge': right ? 1 : 0,
        };
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method, data)),
    null,
  );
  await t.pump();
}

// Both fixtures have light surfaces. Sample the composited frame, since a page
// can still have the right bounds when a fade exposes the Android window.
Future<void> _checkRightEdge(WidgetTester t) async {
  final surface = t.renderObject<RenderRepaintBoundary>(find.byKey(captureKey));
  final brightness = await t.runAsync(() async {
    final image = await surface.toImage(pixelRatio: .5);
    try {
      final rgba = (await image.toByteData())!;
      var sum = 0;
      for (var i = 1; i <= 9; i++) {
        final offset = ((image.height * i ~/ 10) * image.width + image.width - 2) * 4;
        // rawRgba is premultiplied, so transparent gaps also read as dark.
        sum += rgba.getUint8(offset) + rgba.getUint8(offset + 1) + rgba.getUint8(offset + 2);
      }
      return sum / (9 * 3);
    } finally {
      image.dispose();
    }
  });
  expect(brightness, greaterThan(150), reason: '浅色页面返回时右侧不应露出黑底');
}

Future<void> _dragBack(WidgetTester t, Finder page, {bool right = false}) async {
  final navigator = Navigator.of(t.element(page));
  await _backEvent(t, 'startBackGesture', progress: 0, right: right);
  expect(navigator.userGestureInProgress, isTrue);
  var left = 0.0;
  for (final progress in [.18, .42]) {
    await _backEvent(t, 'updateBackGestureProgress', progress: progress, right: right);
    await settle(t);
    final front = t.getRect(page);
    final behind = t.getRect(find.byType(Home));
    expect(front.left, closeTo(front.width * progress, .5), reason: '手势阶段应按手指进度平移');
    expect(front.left, greaterThan(left));
    expect(behind.left, lessThanOrEqualTo(0));
    expect(behind.right, greaterThanOrEqualTo(front.left));
    await _checkRightEdge(t);
    left = front.left;
  }
}

Future<void> _commitBack(WidgetTester t, Finder page) async {
  var left = t.getTopLeft(page).dx;
  await _backEvent(t, 'commitBackGesture');
  var moved = false;
  // Releasing at 42% leaves 58% of the 160 ms duration, plus a frame to unmount.
  for (var frame = 0; frame < 7 && page.evaluate().isNotEmpty; frame++) {
    final x = t.getTopLeft(page).dx;
    expect(x, greaterThanOrEqualTo(left - .5), reason: '松手后第 $frame 帧不应回弹');
    if (x > left) moved = true;
    left = x;
    await _checkRightEdge(t);
    await t.pump(const Duration(milliseconds: 16));
  }
  expect(moved, isTrue, reason: '松手后前景应继续向右滑出');
  expect(page, findsNothing, reason: '松手后应按剩余距离完成，不重新播放整段返回动画');
  await settle(t);
  expect(page, findsNothing);
  expect(t.getTopLeft(find.byType(Home)), Offset.zero);
}

void _expectInbox(WidgetTester t) {
  expect(find.byType(Chat, skipOffstage: false), findsNothing);
  expect(t.getTopLeft(find.byType(Home)), Offset.zero);
  expect(find.text('夏禾').hitTestable(), findsOneWidget);
}

void main() {
  testWidgets('普通返回立即起步，160 毫秒向右滑出且全程无黑边', (t) async {
    await start(t);
    await tap(t, '夏禾');
    final chat = find.byType(Chat);
    final route = ModalRoute.of(t.element(chat))!;
    expect(route.reverseTransitionDuration, const Duration(milliseconds: 160));
    await t.binding.handlePopRoute();
    await t.pump();
    var left = 0.0;
    for (var frame = 1; frame <= 9; frame++) {
      await t.pump(const Duration(milliseconds: 16));
      final front = t.getRect(chat);
      final behind = t.getRect(find.byType(Home));
      expect(front.left, greaterThan(left));
      expect(behind.right, greaterThanOrEqualTo(front.left));
      final progress = front.left / front.width;
      if (frame == 1) expect(progress, inInclusiveRange(.10, .24));
      if (frame == 5) expect(progress, inInclusiveRange(.60, .80));
      left = front.left;
      await _checkRightEdge(t);
    }
    await t.pump(const Duration(milliseconds: 17));
    await t.pump();
    _expectInbox(t);
  });

  testWidgets('Android 预测返回取消后保留当前会话，再次滑动提交返回消息列表', (t) async {
    await start(t);
    await tap(t, '夏禾');
    final chat = find.byType(Chat);
    final state = t.state<State<Chat>>(chat);
    await _dragBack(t, chat);
    await _backEvent(t, 'cancelBackGesture');
    await settle(t);
    expect(t.state<State<Chat>>(chat), same(state));
    expect(t.getTopLeft(chat), Offset.zero);
    expect(Navigator.of(t.element(chat)).userGestureInProgress, isFalse);

    await _dragBack(t, chat);
    await _commitBack(t, chat);
    _expectInbox(t);
  });

  testWidgets('设置页预测返回也连续向右滑出，返回后停留在我的', (t) async {
    await start(t);
    await tap(t, '我的');
    await tap(t, '设置');
    final settings = find.byType(Settings);
    await _dragBack(t, settings, right: true);
    await _commitBack(t, settings);
    expect(find.text('设置').hitTestable(), findsOneWidget);
  });

  testWidgets('系统关闭动画时聊天首帧已就位，返回没有残留位移', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await start(t);
    await t.tap(find.text('夏禾').first);
    await t.pump();
    final chat = find.byType(Chat);
    expect(t.getTopLeft(chat), Offset.zero);
    final route = ModalRoute.of(t.element(chat))!;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    await back(t);
    _expectInbox(t);
  });

  testWidgets('深色模式入场未完成就返回，列表归位且能立即再进聊天', (t) async {
    await start(t, dark: true);
    await t.tap(find.text('夏禾').first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 64));
    final chat = find.byType(Chat);
    final left = t.getTopLeft(chat).dx;
    expect(left, inExclusiveRange(0, t.getSize(chat).width));
    await t.binding.handlePopRoute();
    await t.pump();
    expect(t.getTopLeft(chat).dx, closeTo(left, .5), reason: '入场中途折返不应切换曲线造成跳帧');
    await settle(t);
    _expectInbox(t);
    await tap(t, '夏禾');
    expect(t.getTopLeft(chat), Offset.zero);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });
}
