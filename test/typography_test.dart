import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/typography.dart';

import 'support/harness.dart';

// Compare actual glyph coverage, since two logical weights may resolve to
// the same face on a device with only a single static font installed.
Future<int> _coverage(FontWeight weight) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  final painter = TextPainter(
    text: TextSpan(
      text: '我的过往 查找聊天记录',
      style: style(15, weight: weight),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, Offset.zero);
  painter.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage(400, 64);
  picture.dispose();
  try {
    final bytes = (await image.toByteData())!;
    var alpha = 0;
    for (var i = 3; i < bytes.lengthInBytes; i += 4) {
      alpha += bytes.getUint8(i);
    }
    return alpha;
  } finally {
    image.dispose();
  }
}

void main() {
  testWidgets('可选字体缺失时沿用系统字重，加载双字重时正文笔画更清晰', (t) async {
    await t.runAsync(() async {
      await loadTypography();
      final assets = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets();
      expect(
        hasCustomFont,
        assets.contains('assets/typography/MiSans-Normal.ttf') ||
            assets.contains('assets/typography/MiSans-Medium.ttf'),
      );
      if (!assets.contains('assets/typography/MiSans-Medium.ttf')) {
        expect(style(15, weight: medium).fontFamily, normalFamily);
        return;
      }
      if (assets.contains('assets/typography/MiSans-Normal.ttf')) {
        final caption = await _coverage(FontWeight.normal);
        final body = await _coverage(medium);
        expect(caption, greaterThan(0));
        expect(body, greaterThan(caption));
      }
    });
  });

  testWidgets('我的过往与菜单标题字重和起点一致', (t) async {
    await start(t, size: const Size(320, 740), scale: 1.3);
    await tap(t, '我的');
    final startX = t.getTopLeft(find.text('我的过往')).dx;
    for (final title in ['我的过往', '表情管理', '查找聊天记录', '设置']) {
      final label = find.text(title);
      expect(t.widget<Text>(label).style!.fontWeight, FontWeight.w500);
      expect(t.getTopLeft(label).dx, closeTo(startX, .5));
    }
  });

  testWidgets('过往作者与正文间距一致，深色大字下评论层次清晰', (t) async {
    final container = await start(t, size: const Size(320, 740), scale: 1.3, dark: true);
    await tap(t, '过往');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(
      ctrl.current.copyWith(
        posts: const [
          Moment(
            id: 16,
            who: 'me',
            text: '整理相册',
            time: '12-28',
            comments: [Reply(who: 'he', text: '明天见！')],
          ),
          Moment(id: 17, who: 'he', text: '今天的咖啡', time: '12-27'),
        ],
        feedIds: [16, 17],
      ),
    );
    await settle(t);
    double offset(String name, String text) =>
        t.getTopLeft(find.text(text)).dy - t.getTopLeft(find.text(name)).dy;
    expect(offset('林一', '整理相册'), closeTo(offset('夏禾', '今天的咖啡'), .5));
    expect(t.widget<Text>(find.text('整理相册')).style!.fontWeight, medium);
    expect(t.widget<Text>(find.text('12-28')).style!.fontWeight, isNot(medium));
    expect(t.widget<Text>(find.textContaining('明天见！')).textSpan!.style!.fontWeight, medium);
    expect(
      t.getCenter(find.bySemanticsLabel('管理过往')).dy,
      closeTo(t.getCenter(find.text('赞').first).dy, 1),
    );
  });
}
