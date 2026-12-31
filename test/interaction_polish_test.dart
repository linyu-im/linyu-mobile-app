import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart' show Reply;

import 'support/harness.dart';

void checkProfileActions(WidgetTester t) {
  Rect action(String text) =>
      t.getRect(find.ancestor(of: find.text(text), matching: find.byType(TextButton)));
  expect(action('发消息').width, action('通话').width);
  for (final title in ['发消息', '通话']) {
    final button = action(title);
    expect(button.height, greaterThanOrEqualTo(48));
    expect(t.getCenter(find.text(title)).dx, closeTo(button.center.dx, .5));
  }
}

void main() {
  testWidgets('鼠标停留不显示聊天工具提示，右侧按钮收紧但触控区域不重叠', (t) async {
    await start(t);
    final divider = find.descendant(
      of: find.byKey(const ValueKey('thread-he')),
      matching: find.byType(Divider),
    );
    expect(t.getRect(divider).left, 16);
    expect(t.getRect(divider).right, t.view.physicalSize.width - 16);
    await snap(t, 'inbox');
    await tap(t, '未读');
    await snap(t, 'unread');
    await tap(t, '查看全部消息');
    await tap(t, '夏禾');
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    final title = find.text('夏禾').first;
    await mouse.moveTo(t.getCenter(title));
    await settle(t);
    expect(Theme.of(t.element(title)).hoverColor, Colors.transparent);
    final centers = <double>[];
    final targets = <Rect>[];
    for (final name in ['通话', '聊天记录', '更多']) {
      final button = find.bySemanticsLabel(name);
      final icon = find.descendant(of: button, matching: find.byType(SvgPicture));
      centers.add(t.getCenter(icon).dx);
      targets.add(t.getRect(button));
      expect(targets.last.width, greaterThanOrEqualTo(44));
      await mouse.moveTo(t.getCenter(icon));
      await t.pump(const Duration(milliseconds: 1200));
      await settle(t);
      expect(find.byType(Tooltip), findsNothing);
      if (name == '聊天记录') await snap(t, 'hover');
    }
    for (var i = 1; i < targets.length; i++) {
      expect(targets[i].overlaps(targets[i - 1]), isFalse);
      expect(centers[i] - centers[i - 1], closeTo(34, .5));
    }
    await t.tap(title);
    await settle(t);
    expect(find.text('好友资料'), findsOneWidget);
  });

  testWidgets('好友和自己的林语号长按可复制，取消时不写入，复制内容不含前缀', (t) async {
    await start(t);
    final writes = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final data = call.arguments as Map<Object?, Object?>;
        writes.add(data['text']! as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tap(t, '夏禾');
    await icon(t, '更多');
    checkProfileActions(t);
    await snap(t, 'friend');
    final account = find.text('林语号 xiahe');
    await t.longPress(account);
    await settle(t);
    final popover = t.getRect(find.byKey(const ValueKey('account-copy-menu')));
    expect(popover.center.dy, closeTo(t.getCenter(account).dy, .5));
    expect(popover.left, greaterThan(t.getRect(account).right));
    expect(popover.overlaps(t.getRect(find.text('夏禾').first)), isFalse);
    await snap(t, 'copy');
    await back(t);
    expect(writes, isEmpty);
    await t.longPress(account);
    await settle(t);
    await tap(t, '复制');
    expect(writes, ['xiahe']);
    await t.pump(const Duration(seconds: 2));
    await back(t);
    await back(t);
    await tap(t, '我的');
    await snap(t, 'profile');
    await t.longPress(find.text('林语号 linyi'));
    await settle(t);
    await tap(t, '复制');
    expect(writes, ['xiahe', 'linyi']);
  });

  testWidgets('深色窄屏大字下，长账号的复制菜单仍在屏内且不挡住林语号', (t) async {
    final container = await start(t, size: const Size(320, 680), dark: true, scale: 1.6);
    await tap(t, '我的');
    final ctrl = container.read(workspaceProvider.notifier);
    const handle = 'linyu_long_account88';
    ctrl.update(ctrl.current.copyWith(me: ctrl.current.me.copyWith(account: handle)));
    await settle(t);
    final account = find.text('林语号 $handle');
    expect(t.widget<Text>(account).overflow, isNot(TextOverflow.ellipsis));
    await t.longPress(account);
    await settle(t);
    final menu = t.getRect(find.byKey(const ValueKey('account-copy-menu')));
    expect(menu.right, lessThanOrEqualTo(320));
    expect(menu.top, greaterThanOrEqualTo(t.getBottomLeft(account).dy));
    expect(menu.overlaps(t.getRect(find.text('林一'))), isFalse);
    await snap(t, 'long-copy');
    await back(t);
  });

  testWidgets('群资料保留两项等宽操作和足够的触控高度，网盘上传按钮也能点击', (t) async {
    final container = await start(t, size: const Size(360, 780), dark: true);
    await tap(t, '林语设计小组');
    await icon(t, '更多');
    checkProfileActions(t);
    await snap(t, 'group-dark');
    await back(t);
    await back(t);
    await tap(t, '联系人');
    await snap(t, 'contacts-dark');
    await tap(t, '网盘');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(ctrl.current.copyWith(files: const [], recent: const []));
    await settle(t);
    final upload = find.ancestor(of: find.text('上传文件'), matching: find.byType(TextButton));
    expect(t.getSize(upload).height, greaterThanOrEqualTo(48));
    expect(find.text('上传文件').hitTestable(), findsOneWidget);
    await snap(t, 'drive-dark');
  });

  testWidgets('过往分隔线等距，触摸正文或空白收起评论键盘，保留回复草稿并可直接发送', (t) async {
    final container = await start(t);
    await tap(t, '过往');
    final ctrl = container.read(workspaceProvider.notifier);
    final first = ctrl.current.posts.first;
    ctrl.update(
      ctrl.current.copyWith(
        posts: [
          first.copyWith(
            comments: const [Reply(id: '51', who: 'he', text: '明天见')],
          ),
          first.copyWith(id: 17, who: 'he', text: '明天是晴天。'),
        ],
        feedIds: [first.id, 17],
      ),
    );
    await settle(t);
    final lines = t.widgetList<Divider>(find.byType(Divider));
    expect(lines.any((line) => line.indent == 16 && line.endIndent == 16), isTrue);
    await snap(t, 'feed');
    await tap(t, first.text);
    final send = find.bySemanticsLabel('发送评论');
    final circle = find.descendant(of: send, matching: find.byType(CircleAvatar));
    expect(t.getSize(send), const Size.square(44));
    expect(t.getSize(circle), const Size.square(26));
    await tap(t, '回复');
    final field = find.byType(TextField);
    bool focused() => t.widget<TextField>(field).focusNode!.hasFocus;
    await t.enterText(field, '一起去');
    await settle(t);
    expect(t.getSize(circle), const Size.square(26));
    await snap(t, 'comment-send');
    t.view.viewInsets = const FakeViewPadding(bottom: 280);
    await settle(t);
    expect(focused(), isTrue);
    await tap(t, first.text);
    expect(focused(), isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    expect(find.text('一起去'), findsOneWidget);
    expect(find.textContaining('回复 夏禾'), findsOneWidget);
    t.view.viewInsets = FakeViewPadding.zero;
    await settle(t);
    await t.tap(field);
    await settle(t);
    expect(focused(), isTrue);
    await t.tapAt(Offset(48, t.getTopLeft(field).dy - 112));
    await settle(t);
    expect(focused(), isFalse);
    await t.tap(field);
    await settle(t);
    expect(focused(), isTrue);
    t.view.viewInsets = const FakeViewPadding(bottom: 280);
    await settle(t);
    await t.tap(find.bySemanticsLabel('发送评论'));
    await settle(t);
    expect(focused(), isFalse);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
  });
}
