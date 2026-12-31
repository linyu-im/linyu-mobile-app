import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/chat.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

List<Json> _rows(int count) => [
  for (var i = 1; i <= count; i++)
    {
      'id': '$i',
      'sessionId': 'user1',
      'msgType': 'text',
      'fromId': i.isEven ? 'self' : 'he',
      'content': {'text': i % 3 == 0 ? '第 $i 条\n明天一起出发吧。' : '第 $i 条'},
    },
];

class _DelayedRoom extends LayoutSession {
  final response = Completer<List<Json>>();
  @override
  Future<List<Json>> history(Json chat, {int page = 1}) => response.future;
}

class _PreviewRoom extends _DelayedRoom {
  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('chat/list')) {
      return [
        {...LayoutSession.friend, 'lastMsgContent': _rows(45).last},
      ];
    }
    return super.post(path, body);
  }
}

Future<WorkspaceController> _open(WidgetTester t, LayoutSession api, int count) async {
  final container = await start(t, session: api, size: const Size(360, 740));
  final ctrl = container.read(workspaceProvider.notifier);
  final peer = ctrl.current.peer('he');
  ctrl.install(peer.copyWith(messages: _rows(count).map((r) => ctrl.map.message(r)).toList()));
  await settle(t);
  await t.tap(find.text('夏禾').first);
  await t.pump();
  // Navigator may run an offstage layout for hero discovery before showing
  // the route. Don't advance the animation clock during that layout.
  if (find.byType(Chat).evaluate().isEmpty) {
    expect(find.byType(Chat, skipOffstage: false), findsOneWidget);
    await t.pump();
  }
  expect(find.byType(Chat), findsOneWidget);
  return ctrl;
}

Finder _bubble(int id) => find.byKey(ValueKey('bubble-$id'));

void main() {
  testWidgets('已加载的长会话从首帧就显示末条，进场期间纵向位置不变', (t) async {
    final api = LayoutSession()..historyByRoom['user1'] = _rows(160);
    await _open(t, api, 160);
    double? initial;
    for (var frame = 0; frame < 30; frame++) {
      expect(_bubble(160), findsOneWidget, reason: '第 $frame 帧');
      expect(_bubble(1), findsNothing);
      final y = t.getBottomLeft(_bubble(160)).dy;
      expect(t.getTopLeft(find.byType(TextField)).dy - y, inInclusiveRange(15, 60));
      initial ??= y;
      expect(y, closeTo(initial, .5), reason: '第 $frame 帧');
      await t.pump(const Duration(milliseconds: 16));
    }
    await settle(t);
  });

  testWidgets('进入和返回沿水平方向连续移动，短对话靠上排列', (t) async {
    final api = LayoutSession()..historyByRoom['user1'] = _rows(2);
    await _open(t, api, 2);
    final chat = find.byType(Chat);
    double x() => t.getTopLeft(chat).dx;
    final start = x();
    await t.pump(const Duration(milliseconds: 80));
    expect(x(), inExclusiveRange(0, start));
    expect(t.getTopLeft(chat).dy, 0);
    await settle(t);
    expect(x(), 0);
    expect(t.getTopLeft(_bubble(1)).dy, lessThan(220));
    expect(t.getTopLeft(_bubble(2)).dy, greaterThan(t.getBottomLeft(_bubble(1)).dy));
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    expect(x(), inExclusiveRange(0, 360));
    await settle(t);
    expect(chat, findsNothing);
  });

  testWidgets('较旧的磁盘缓存不能让最新消息在联网刷新前消失', (t) async {
    final api = _DelayedRoom()..historyByRoom['user1'] = _rows(19);
    final ctrl = await _open(t, api, 20);
    await settle(t);
    expect(ctrl.current.peer('he').messages.last.id, 20);
    expect(_bubble(20), findsOneWidget);
    final y = t.getBottomLeft(_bubble(20)).dy;
    api.response.complete(_rows(20));
    await settle(t);
    expect(t.getBottomLeft(_bubble(20)).dy, closeTo(y, .5));
  });

  testWidgets('翻看旧消息时收到新消息，当前阅读位置保持不变', (t) async {
    final api = LayoutSession()..historyByRoom['user1'] = _rows(42);
    final ctrl = await _open(t, api, 42);
    await settle(t);
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, 350));
    await settle(t);
    final anchor = [for (var i = 1; i <= 42; i++) _bubble(i)].firstWhere(
      (f) => f.evaluate().isNotEmpty && t.getCenter(f).dy > 180 && t.getCenter(f).dy < 440,
    );
    final y = t.getCenter(anchor).dy;
    api.historyByRoom['user1'] = _rows(43);
    await ctrl.loadHistory('he');
    await settle(t);
    expect(t.getCenter(anchor).dy, closeTo(y, .5));
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, -500));
    await settle(t);
    expect(_bubble(43).hitTestable(), findsOneWidget);
    expect(t.getTopLeft(_bubble(43)).dy - t.getBottomLeft(_bubble(42)).dy, closeTo(14, .5));
    final bottom = t.getBottomLeft(_bubble(43)).dy;
    api.historyByRoom['user1'] = _rows(44);
    await ctrl.loadHistory('he');
    await settle(t);
    expect(t.getBottomLeft(_bubble(44)).dy, closeTo(bottom, .5));
  });

  testWidgets('首次打开只有一条摘要的会话，历史返回前不把末条绘制在顶部', (t) async {
    final api = _PreviewRoom();
    await start(t, session: api);
    await tap(t, '夏禾');
    expect(_bubble(45), findsNothing);
    api.response.complete(_rows(45));
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    expect(_bubble(45).hitTestable(), findsOneWidget);
    expect(
      t.getTopLeft(find.byType(TextField)).dy - t.getBottomLeft(_bubble(45)).dy,
      inInclusiveRange(15, 60),
    );
  });

  testWidgets('断网时仍可阅读磁盘历史和更新的单条摘要', (t) async {
    final api = _PreviewRoom()..historyByRoom['user1'] = _rows(44);
    await start(t, session: api);
    await tap(t, '夏禾');
    expect(_bubble(44).hitTestable(), findsOneWidget);
    expect(_bubble(45).hitTestable(), findsOneWidget);
    api.response.completeError(StateError('offline'));
    await settle(t);
    expect(_bubble(44), findsOneWidget);
    expect(_bubble(45), findsOneWidget);
  });

  testWidgets('已在本机保存的单条消息无需等待服务器，短会话直接靠上', (t) async {
    final api = _PreviewRoom()..historyByRoom['user1'] = [_rows(45).last];
    await start(t, session: api);
    await tap(t, '夏禾');
    expect(_bubble(45).hitTestable(), findsOneWidget);
    expect(t.getTopLeft(_bubble(45)).dy, lessThan(220));
    api.response.complete([_rows(45).last]);
    await settle(t);
  });

  testWidgets('长会话的末条随键盘逐帧移动，收起后恢复到原位', (t) async {
    final api = LayoutSession()..historyByRoom['user1'] = _rows(42);
    await _open(t, api, 42);
    await settle(t);
    final field = find.byType(TextField);
    double bottom() => t.getBottomLeft(_bubble(42)).dy;
    final initial = bottom();
    final gap = t.getTopLeft(field).dy - initial;
    await t.showKeyboard(field);
    for (final height in [64, 140, 240, 296, 210, 128, 60, 0]) {
      t.view.viewInsets = FakeViewPadding(bottom: height.toDouble());
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getTopLeft(field).dy - bottom(), closeTo(gap, .5));
    }
    await settle(t);
    expect(bottom(), closeTo(initial, .5));
  });

  testWidgets('消息内容一致时重进不重复写入整个工作区', (t) async {
    final api = LayoutSession()..historyByRoom['user1'] = _rows(15);
    final container = await start(t, session: api);
    final ctrl = container.read(workspaceProvider.notifier);
    await ctrl.loadHistory('he');
    await settle(t);
    final before = ctrl.current;
    await tap(t, '夏禾');
    expect(identical(before, ctrl.current), isTrue);
  });
}
