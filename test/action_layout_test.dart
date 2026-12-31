import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/theme.dart';
import 'package:linyu/ui/typography.dart';

import 'support/harness.dart';

Finder _button(String text) => find.widgetWithText(TextButton, text);

Rect _surface(WidgetTester t, String text) =>
    t.getRect(find.descendant(of: _button(text), matching: find.byType(Material)).first);

void main() {
  testWidgets('公告按钮与正文右侧对齐，蓝色底块高 28，点击范围含上下留白', (t) async {
    await start(t, size: const Size(360, 780));
    await tap(t, '林语设计小组');
    await icon(t, '更多');
    await tap(t, '群公告');
    final publish = _surface(t, '发布');
    expect(publish.height, 28);
    expect(publish.right, 344);
    expect(t.getSize(_button('发布')).height, greaterThanOrEqualTo(48));
    await t.tapAt(publish.topCenter - const Offset(0, 5));
    await settle(t);
    expect(find.text('发布公告'), findsOneWidget);
    expect(t.widget<TextButton>(_button('发布')).enabled, isFalse);
    await back(t);
    await icon(t, '编辑公告');
    final disabled = _surface(t, '保存');
    expect(disabled, publish);
    await t.enterText(find.byType(TextFormField), '周五下午开会  ');
    await settle(t);
    expect(t.widget<TextButton>(_button('保存')).enabled, isFalse);
    await t.enterText(find.byType(TextFormField), '时间改到周六早上。');
    await settle(t);
    expect(t.widget<TextButton>(_button('保存')).enabled, isTrue);
    expect(_surface(t, '保存'), disabled);
    expect(t.getCenter(find.text('编辑公告')).dx, 180);
    expect(t.getRect(find.byType(TextFormField)).right, disabled.right);
  });

  testWidgets('窄屏大字号下标题与操作分离，三种按钮保留完整触控范围', (t) async {
    await t.runAsync(loadTypography);
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      MaterialApp(
        theme: mobileTheme(const Colorset(true)),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Column(
              children: [
                head(ctx, '移除成员', trailing: headerAction(ctx, '确定(18)', () {}, danger: true)),
                compactAction(ctx, '同意', () {}),
                pill(ctx, '发消息', () {}),
              ],
            ),
          ),
        ),
      ),
    );
    final title = find.text('移除成员');
    final submit = find.text('确定(18)');
    expect(t.getRect(title).right, lessThan(_surface(t, '确定(18)').left));
    for (final finder in [title, submit]) {
      expect(t.renderObject<RenderParagraph>(finder).didExceedMaxLines, isFalse, reason: '$finder');
    }
    for (final text in ['确定(18)', '同意', '发消息']) {
      expect(t.getSize(_button(text)).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('编辑时未改变不可保存，失败保留内容，重试成功只关闭编辑页', (t) async {
    await start(t);
    final writes = <String>[];
    final pending = Completer<bool>();
    unawaited(
      editText(
        t.element(find.text('消息').first),
        '备注',
        '夏禾',
        allowEmpty: true,
        onSave: (value) async {
          writes.add(value);
          return writes.length == 1 ? pending.future : true;
        },
      ),
    );
    await settle(t);
    expect(t.widget<TextButton>(_button('保存')).enabled, isFalse);
    await t.enterText(find.byType(TextFormField), '  小夏  ');
    await settle(t);
    final idle = _surface(t, '保存');
    await t.tapAt(idle.center);
    await t.pump();
    expect(_surface(t, '保存'), idle);
    expect(t.widget<TextButton>(_button('保存')).enabled, isFalse);
    await t.tapAt(idle.center);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(writes, ['小夏']);
    pending.complete(false);
    await settle(t);
    expect(find.text('  小夏  '), findsOneWidget);
    expect(t.widget<TextButton>(_button('保存')).enabled, isTrue);
    await t.enterText(find.byType(TextFormField), '');
    await settle(t);
    await tap(t, '保存');
    expect(writes, ['小夏', '']);
    expect(find.text('备注'), findsNothing);
    expect(find.text('林语设计小组'), findsOneWidget);
  });
}
