import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/reply_excerpt.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

Json row(int i, {int? quote}) => {
  'id': '$i',
  'sessionId': 'user1',
  'msgType': 'text',
  'fromId': i.isEven ? 'self' : 'he',
  'content': {'text': '消息内容 $i'},
  if (quote != null) 'quoteMsgId': '$quote',
};

class _Earlier extends LayoutSession {
  _Earlier() {
    historyByRoom['user1'] = [row(2, quote: 1)];
  }
  int pages = 0;
  @override
  bool hasMoreHistory(String session) => pages == 1;
  @override
  Future<List<Json>> history(Json chat, {int page = 1}) async {
    pages = page;
    if (page == 2) historyByRoom['user1']!.insert(0, row(1));
    return super.history(chat, page: page);
  }
}

void main() {
  final field = find.byType(TextField);
  final excerpt = find.byType(ReplyExcerpt);
  final highlight = find.byKey(const ValueKey('message-focus-row'));
  Finder bubble(int i) => find.byKey(ValueKey('bubble-$i'));

  testWidgets('轻触只收起输入，长按引用可取消，发送后摘要嵌在回复气泡内', (t) async {
    final api = LayoutSession()..historyByRoom['user1'] = [row(1)];
    await start(t, session: api);
    await tap(t, '夏禾');
    await t.enterText(field, '保留草稿');
    await tap(t, '消息内容 1');
    expect(find.text('消息操作'), findsNothing);
    expect(t.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    for (var i = 0; i < 2; i++) {
      await t.longPress(bubble(1));
      await settle(t);
      await tap(t, '引用回复');
      expect(find.descendant(of: excerpt, matching: find.text('夏禾')), findsOneWidget);
      expect(find.descendant(of: excerpt, matching: find.text('消息内容 1')), findsOneWidget);
      if (i == 0) {
        await icon(t, '取消引用');
        expect(excerpt, findsNothing);
        expect(t.widget<TextField>(field).controller!.text, '保留草稿');
      }
    }
    await icon(t, '发送');
    expect(api.historyByRoom['user1']!.last['quoteMsgId'], '1');
    expect(find.descendant(of: bubble(100), matching: excerpt), findsOneWidget);
    expect(find.byKey(const ValueKey('reply-draft')), findsNothing);
    await t.longPress(excerpt);
    await settle(t);
    expect(find.text('消息操作'), findsOneWidget);
    expect(highlight, findsNothing);
  });

  testWidgets('点击引用回到屏外原文，整行高亮后自动淡出且气泡不移动', (t) async {
    final api = LayoutSession()
      ..historyByRoom['user1'] = [for (int i = 1; i <= 65; i++) row(i), row(66, quote: 7)];
    await start(t, session: api, dark: true, size: const Size(320, 650));
    await tap(t, '夏禾');
    await t.scrollUntilVisible(excerpt, 300, scrollable: find.byType(Scrollable).first);
    await settle(t);
    expect(bubble(7), findsNothing);
    await t.tap(excerpt);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 55));
    }
    expect(bubble(7).hitTestable(), findsOneWidget);
    expect(highlight, findsOneWidget);
    final rect = t.getRect(bubble(7));
    final band = t.getRect(highlight);
    expect(band.left, 0);
    expect(band.right, 320);
    expect(band.contains(rect.center), isTrue);
    expect(band.overlaps(t.getRect(bubble(8))), isFalse);
    await settle(t);
    expect(highlight, findsNothing);
    expect(t.getRect(bubble(7)), rect);
  });

  testWidgets('群聊搜索定位同时标明头像、发言人和消息，不覆盖下一行', (t) async {
    final api = LayoutSession()
      ..historyByRoom['group1'] = [
        for (var i = 1; i <= 2; i++) {...row(i), 'sessionId': 'group1'},
      ];
    await start(t, session: api);
    final context = t.element(find.text('林语设计小组').first);
    unawaited(context.push<void>('/chat/design', extra: 1));
    await t.pump();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final band = t.getRect(highlight);
    expect(band.contains(t.getCenter(find.bySemanticsLabel('查看夏禾的资料').first)), isTrue);
    expect(band.contains(t.getCenter(find.text('夏禾').hitTestable().first)), isTrue);
    expect(band.contains(t.getCenter(bubble(1))), isTrue);
    expect(band.overlaps(t.getRect(bubble(2))), isFalse);
    await settle(t);
    expect(highlight, findsNothing);
  });

  testWidgets('关闭动效时静态标记，重复点击引用会重新计时', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final api = LayoutSession()..historyByRoom['user1'] = [row(1), row(2, quote: 1)];
    await start(t, session: api);
    await tap(t, '夏禾');
    final before = t.getRect(bubble(1));
    await t.tap(excerpt);
    await settle(t);
    final steady = t.widget<DecoratedBox>(highlight).decoration;
    await t.pump(const Duration(milliseconds: 950));
    expect(t.widget<DecoratedBox>(highlight).decoration, steady);
    await t.tap(excerpt);
    await settle(t);
    await t.pump(const Duration(milliseconds: 750));
    expect(highlight, findsOneWidget);
    expect(t.getRect(bubble(1)), before);
    await t.pump(const Duration(seconds: 2));
    expect(highlight, findsNothing);
  });

  testWidgets('不在本地的原消息按会话补页后可定位，删除的原文保留提示', (t) async {
    final session = _Earlier();
    final container = await start(t, session: session);
    await tap(t, '夏禾');
    await t.tap(excerpt);
    await settle(t);
    expect(session.pages, 2);
    expect(bubble(1).hitTestable(), findsOneWidget);
    expect(find.descendant(of: excerpt, matching: find.text('夏禾')), findsOneWidget);
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.install(
      ctrl.current
          .peer('he')
          .copyWith(
            messages: const [Message(id: 5, quoteId: '4', text: '回复', quote: '原消息暂不可用')],
          ),
    );
    await settle(t);
    await t.tap(excerpt);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('可能已删除'), findsOneWidget);
    expect(find.text('消息操作'), findsNothing);
  });

  testWidgets('语音长按不播放也不显示转文字，按住说话可切回输入并保留草稿', (t) async {
    final container = await start(t, size: const Size(320, 642), scale: 1.25);
    await tap(t, '夏禾');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.install(
      ctrl.current
          .peer('he')
          .copyWith(
            messages: const [
              Message(id: 8, remoteId: '8', text: '[语音]', voice: 4, transcript: '旧数据'),
            ],
          ),
    );
    await settle(t);
    await t.longPress(bubble(8));
    await settle(t);
    expect(find.text('消息操作'), findsOneWidget);
    expect(find.text('复制'), findsNothing);
    expect(find.text('转文字'), findsNothing);
    expect(find.text('暂无音频'), findsNothing);
    await back(t);
    await t.enterText(field, '一会儿见');
    await icon(t, '语音');
    await tap(t, '按住说话');
    expect(find.text('按住说话'), findsOneWidget);
    await icon(t, '键盘');
    expect(t.widget<TextField>(field).controller!.text, '一会儿见');
  });

  testWidgets('提醒谁显示真实成员头像并排除本人', (t) async {
    final container = await start(t);
    await tap(t, '林语设计小组');
    await t.enterText(field, '@');
    await settle(t);
    final ctrl = container.read(workspaceProvider.notifier);
    const portrait = 'https://test.invalid/he.png';
    ctrl.install(ctrl.current.peer('he').copyWith(avatarUrl: portrait));
    await settle(t);
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.image(const NetworkImage(portrait))),
      findsOneWidget,
    );
    expect(find.descendant(of: sheet, matching: find.text('林一')), findsNothing);
    await tap(t, '夏禾');
    expect(t.widget<TextField>(field).controller!.text, '@夏禾 ');
  });
}
