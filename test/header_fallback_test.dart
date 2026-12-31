import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/theme.dart';

// Keep this in its own test isolate. The optional MiSans faces must not have
// been registered by the app harness before we exercise the wide Ahem fallback.
void main() {
  testWidgets('未加载可选字体时窄屏大字仍完整显示标题与移除人数', (t) async {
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
            body: head(ctx, '移除成员', trailing: headerAction(ctx, '确定(18)', () {}, danger: true)),
          ),
        ),
      ),
    );

    final title = find.text('移除成员');
    final submit = find.text('确定(18)');
    final button = find.widgetWithText(TextButton, '确定(18)');
    for (final finder in [title, submit]) {
      expect(t.renderObject<RenderParagraph>(finder).didExceedMaxLines, isFalse, reason: '$finder');
    }
    expect(t.getRect(title).right, lessThan(t.getRect(button).left));
    expect(t.getRect(button).right, 304);
    expect(t.getSize(button).height, greaterThanOrEqualTo(48));
    expect(t.getSize(submit).width, greaterThan(125));
  });
}
