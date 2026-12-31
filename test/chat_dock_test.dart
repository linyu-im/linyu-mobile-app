import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

void main() {
  const frame = Duration(milliseconds: 16);
  final field = find.byType(TextField);
  double position(WidgetTester t) => t.getBottomLeft(field).dy;
  Future<void> inset(WidgetTester t, double height) async {
    t.view.viewInsets = FakeViewPadding(bottom: height);
    t.view.padding = FakeViewPadding(top: 54, bottom: height == 0 ? 34 : 0);
    await t.pump(frame);
  }

  testWidgets('表情和收藏使用方形分类底与五列贴纸，更多功能复用面板高度', (t) async {
    await start(t);
    await tap(t, '夏禾');
    final closed = position(t);
    await icon(t, '表情');
    final open = position(t);
    expect(closed - open, greaterThan(280));
    final tab = find.byKey(const ValueKey('sticker-tab-1'));
    expect(t.getSize(tab), const Size.square(32));
    expect(
      t.getSize(find.descendant(of: tab, matching: find.byType(Image))),
      const Size.square(24),
    );
    expect(
      t.getSize(find.ancestor(of: tab, matching: find.byType(InkWell)).first),
      const Size.square(44),
    );
    final grid = t.widget<GridView>(find.byKey(const ValueKey('stickers-1')));
    final layout = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(layout.crossAxisCount, 5);
    expect(
      t.getSize(find.descendant(of: find.byType(GridView), matching: find.byType(Image)).first),
      const Size.square(48),
    );
    await snap(t, 'dock');
    await t.tap(find.byKey(const ValueKey('sticker-tab-2')));
    await settle(t);
    expect(position(t), open);
    await icon(t, '更多功能');
    expect(position(t), open);
    expect(find.text('图片'), findsOneWidget);
    await back(t);
    expect(position(t), closed);
  });

  for (final height in [285.0, 380.0]) {
    testWidgets('键盘高度 $height 与表情双向切换，中间帧始终保留底部空间', (t) async {
      await start(t, size: const Size(360, 780));
      await tap(t, '夏禾');
      t.view.viewPadding = const FakeViewPadding(top: 54, bottom: 34);
      await t.enterText(field, '未发送的文字');
      await inset(t, height);
      await settle(t);
      final keyboard = position(t);
      expect(keyboard, lessThanOrEqualTo(780 - height));
      await t.tap(find.bySemanticsLabel('表情'));
      await t.pump();
      for (var i = 0; i <= 16; i++) {
        await inset(t, height * (16 - i) / 16);
        expect(position(t), lessThanOrEqualTo(keyboard + 1), reason: '键盘收起帧 $i');
      }
      await settle(t);
      final panel = position(t);
      expect(panel, lessThanOrEqualTo(keyboard + 1));
      if (height == 285) expect(keyboard - panel, greaterThan(20));
      await t.tap(height > 300 ? find.bySemanticsLabel('键盘') : field);
      await t.pump();
      expect(find.bySemanticsLabel('表情管理'), findsNothing, reason: '键盘升起前就应移除贴纸栏');
      await t.pump(const Duration(milliseconds: 150));
      expect(position(t), closeTo(panel, 1));
      for (var i = 1; i <= 16; i++) {
        await inset(t, height * i / 16);
        expect(
          position(t),
          closeTo(
            panel + (keyboard - panel) * ((height * i / 16 - 34) / (height - 34)).clamp(0, 1),
            1,
          ),
          reason: '输入框随键盘同步移动，第 $i 帧',
        );
      }
      expect(position(t), closeTo(keyboard, 1), reason: '键盘到位不能再补一段动画');
      await t.pump(const Duration(milliseconds: 120));
      await settle(t);
      expect(position(t), closeTo(keyboard, 1));
      expect(find.bySemanticsLabel('表情管理'), findsNothing);
      expect(t.widget<TextField>(field).controller!.text, '未发送的文字');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('第一次直接从更多切到键盘，使用系统动画终点，途中可反向切回表情', (t) async {
    await start(t, size: const Size(360, 780));
    await tap(t, '夏禾');
    final closed = position(t);
    await icon(t, '更多功能');
    final open = position(t);
    final end = closed - (264 - 34);
    await t.tap(field);
    await t.pump();
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'chat.linyu.mobile/ime',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('height', 264)),
      null,
    );
    await t.pump(const Duration(milliseconds: 125));
    expect(position(t), open);
    expect(find.text('图片'), findsNothing);
    await inset(t, 149);
    final halfway = (open + end) / 2;
    expect(position(t), closeTo(halfway, 1));
    await t.tap(find.bySemanticsLabel('表情'));
    await t.pump();
    expect(position(t), closeTo(halfway, 1));
    await inset(t, 88);
    expect(position(t), inInclusiveRange(open, halfway));
    await inset(t, 0);
    expect(position(t), closeTo(open, 1));
    await t.tap(find.bySemanticsLabel('键盘'));
    await t.pump();
    await inset(t, 264);
    expect(position(t), closeTo(end, 1));
    await inset(t, 0);
    expect(position(t), closed);
    expect(t.takeException(), isNull);
  });

  testWidgets('键盘刚要收起就反向切回，迟到的收起帧不会拖动输入框', (t) async {
    await start(t);
    await tap(t, '夏禾');
    await t.enterText(field, '未发');
    await inset(t, 300);
    await settle(t);
    final keyboard = position(t);
    await t.tap(find.bySemanticsLabel('表情'));
    await t.pump(frame);
    await t.tap(find.bySemanticsLabel('键盘'));
    await t.pump(frame);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'chat.linyu.mobile/ime',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('height', 300)),
      null,
    );
    for (final h in [220.0, 100.0, 0.0, 180.0, 300.0]) {
      await inset(t, h);
      expect(position(t), closeTo(keyboard, 1));
    }
    await inset(t, 0);
    expect(position(t), greaterThan(keyboard));
  });

  testWidgets('表情插入草稿选区，连续选择表情保留光标位置', (t) async {
    final container = await start(t);
    await tap(t, '夏禾');
    await t.enterText(field, '今天下雨了');
    final controller = t.widget<TextField>(field).controller!;
    controller.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
    await icon(t, '表情');
    await t.tap(find.byKey(const ValueKey('sticker-tab-0')));
    await settle(t);
    await tap(t, '😀');
    await tap(t, '😃');
    expect(controller.text, '今天😀😃了');
    expect(controller.selection, const TextSelection.collapsed(offset: 6));
    expect(container.read(workspaceProvider).peer('he').draft, controller.text);
  });

  testWidgets('输入法发送后保持焦点，下一条可继续输入', (t) async {
    final container = await start(t);
    await tap(t, '夏禾');
    await t.enterText(field, '第一条');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await settle(t);
    expect(container.read(workspaceProvider).peer('he').messages.single.text, '第一条');
    expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets('从聊天记录定位消息后修改草稿，返回原会话不恢复旧内容', (t) async {
    final container = await start(t);
    final api = container.read(sessionProvider) as LayoutSession;
    api.historyByRoom['user1'] = [
      for (var i = 1; i <= 32; i++)
        {
          'id': '$i',
          'fromId': 'he',
          'msgType': 'text',
          'content': {'text': '原消息 $i'},
        },
    ];
    await tap(t, '夏禾');
    await t.enterText(field, '旧草稿');
    await icon(t, '聊天记录');
    await t.enterText(field, '消息 12');
    await t.pump(const Duration(milliseconds: 210));
    await settle(t);
    await tap(t, '原消息 12');
    expect(find.text('原消息 12').hitTestable(), findsOneWidget);
    await t.enterText(field, '新草稿');
    await icon(t, '返回');
    await icon(t, '返回');
    expect(container.read(workspaceProvider).peer('he').draft, '新草稿');
    expect(t.widget<TextField>(field).controller!.text, '新草稿');
  });

  testWidgets('快速来回切换后不受旧回调影响，硬件键盘模式也可退出面板', (t) async {
    await start(t, size: const Size(320, 660));
    await tap(t, '林语设计小组');
    final closed = position(t);
    await icon(t, '表情');
    final open = position(t);
    await t.tap(field);
    await t.pump(frame);
    await t.tap(find.bySemanticsLabel('表情'));
    await t.pump(frame);
    await t.pump(const Duration(milliseconds: 800));
    await settle(t);
    expect(position(t), open);
    await icon(t, '键盘');
    await t.pump(const Duration(milliseconds: 600));
    await settle(t);
    expect(position(t), closed);
    expect(t.takeException(), isNull);
  });
}
