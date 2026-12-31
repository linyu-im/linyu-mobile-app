import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/theme.dart';

import 'support/harness.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05;
  final y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  const night = Colorset(true);
  const day = Colorset(false);

  test('夜间正文、辅助信息和操作文字在实际底色上保留足够对比度', () {
    for (final surface in [
      night.page,
      night.bg,
      night.panel,
      night.raised,
      night.control,
      night.chat,
      night.pinned,
      night.bubble,
    ]) {
      for (final color in [night.ink, night.sub, night.muted, night.link, night.danger]) {
        expect(_contrast(color, surface), greaterThanOrEqualTo(4.5), reason: '$color / $surface');
      }
    }
    for (final (text, fill) in [
      (night.byline, night.inset),
      (night.liked, night.bg),
      (night.link, night.tint),
      (night.accent, night.bg),
      (night.sub, night.onRaisedControl),
      (night.draft, night.pinned),
      (Colors.white, night.outgoing),
      (Colors.white, night.primaryFill),
      (Colors.white, night.destructive),
      (Colors.white, unreadColor),
    ]) {
      expect(_contrast(text, fill), greaterThanOrEqualTo(4.5), reason: '$text / $fill');
    }
    expect(_contrast(night.switchOff, night.sub), greaterThanOrEqualTo(3));
    expect(_contrast(night.switchOn, Colors.white), greaterThanOrEqualTo(3));
  });

  test('夜间页面、分组和弹层逐级提亮，Material 与应用颜色一致', () {
    final theme = mobileTheme(night);
    final levels = [night.page, night.bg, night.panel, night.raised, night.control];
    for (var i = 1; i < levels.length; i++) {
      expect(levels[i].computeLuminance(), greaterThan(levels[i - 1].computeLuminance()));
    }
    expect(theme.scaffoldBackgroundColor, night.bg);
    expect(theme.colorScheme.surfaceContainer, night.panel);
    expect(theme.bottomSheetTheme.backgroundColor, night.raised);
    expect(theme.snackBarTheme.backgroundColor, night.control);
    expect(theme.textTheme.bodyMedium!.color, night.ink);
    expect(day.bg, Colors.white);
    expect(day.panel, day.bg);
    expect(day.outgoing, action);
  });

  testWidgets('切换深浅外观后，个人中心、确认框与底部菜单使用对应的表面色', (t) async {
    await start(t);
    await tap(t, '我的');
    for (final c in [night, day]) {
      await tap(t, '设置');
      await tap(t, c.dark ? '深色' : '浅色');
      await back(t);
      final title = find.text('我的过往');
      expect(Theme.of(t.element(title)).scaffoldBackgroundColor, c.bg);
      final card = find.ancestor(of: title, matching: find.byType(Material)).first;
      expect(t.widget<Material>(card).color, c.panel);
      await tap(t, '退出登录');
      expect(t.widget<Dialog>(find.byType(Dialog)).backgroundColor, c.raised);
      await tap(t, '取消');
      await tap(t, '设置心情');
      expect(t.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor, c.raised);
      await back(t);
    }
  });
}
