import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/features/moments/photo_viewer.dart';

void main() {
  Future<void> open(WidgetTester t, int count, int index) async {
    final paths = List.generate(count, (i) => 'assets/sticker/$i.png');
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('过往'))));
    showMomentPhotos(t.element(find.text('过往')), paths, index);
    await t.pumpAndSettle();
  }

  final viewer = find.byType(InteractiveViewer);

  testWidgets('从选中图片打开，左右滑动更新圆点，到末张后不再翻页', (t) async {
    await open(t, 9, 7);
    expect(find.bySemanticsLabel('第 8 张，共 9 张'), findsOneWidget);
    expect(find.byType(AnimatedContainer), findsNWidgets(9));
    for (final (direction, number) in [(-1, 9), (-1, 9), (1, 8)]) {
      await t.fling(viewer, Offset(480.0 * direction, 0), 1000);
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('第 $number 张，共 9 张'), findsOneWidget);
      final dots = t.widgetList<AnimatedContainer>(find.byType(AnimatedContainer));
      for (final (i, dot) in dots.indexed) {
        final color = (dot.decoration! as BoxDecoration).color;
        expect(color == Colors.white, i == number - 1);
      }
      final image = t.widget<Image>(find.byType(Image).hitTestable());
      expect((image.image as FileImage).file.path, 'assets/sticker/${number - 1}.png');
    }
    await t.tap(viewer);
    await t.pumpAndSettle();
    expect(viewer, findsNothing);
  });

  testWidgets('单张无圆点，关闭按钮可返回', (t) async {
    await open(t, 1, 0);
    expect(find.byType(AnimatedContainer), findsNothing);
    await t.tap(find.bySemanticsLabel('关闭'));
    await t.pumpAndSettle();
    expect(viewer, findsNothing);
  });

  testWidgets('双指放大后横拖只平移，缩回原图后可继续翻页', (t) async {
    await open(t, 3, 1);
    final center = t.getCenter(viewer);
    final zoom = t.widget<InteractiveViewer>(viewer).transformationController!;
    Future<void> pinch(double start, double end) async {
      final left = await t.startGesture(center - Offset(start, 0));
      final right = await t.startGesture(center + Offset(start, 0));
      for (var i = 1; i <= 12; i++) {
        final offset = Offset(start + i * (end - start) / 12, 0);
        await left.moveTo(center - offset);
        await right.moveTo(center + offset);
        await t.pump(const Duration(milliseconds: 16));
      }
      await left.up();
      await right.up();
      await t.pumpAndSettle();
    }

    await pinch(70, 175);
    expect(zoom.value.getMaxScaleOnAxis(), greaterThan(1.2));
    final before = zoom.value.getTranslation().x;
    await t.fling(viewer, const Offset(-280, 0), 1000);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('第 2 张，共 3 张'), findsOneWidget);
    expect(zoom.value.getTranslation().x, lessThan(before));
    await pinch(220, 30);
    expect(zoom.value.getMaxScaleOnAxis(), closeTo(1, .001));
    await t.fling(viewer, const Offset(-280, 0), 1000);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('第 3 张，共 3 张'), findsOneWidget);
  });
}
