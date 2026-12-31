import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/moments/likers.dart';
import 'package:linyu/ui/components.dart';

import 'support/album.dart';
import 'support/harness.dart';

void main() {
  testWidgets('详情点赞名单显示备注、完整名单和自己的点赞，点击好友可返回详情', (t) async {
    final box = await start(t, size: const Size(320, 740), dark: true, scale: 1.5);
    await tap(t, '过往');
    final ctrl = box.read(workspaceProvider.notifier);
    const guest = Peer(id: 'visitor', name: '小乔', hidden: true, guest: true);
    // Opening a profile loads its own timeline, using the fixture's post #16.
    const post = Moment(id: 18, who: 'me', text: '树下', likerIds: ['he', 'visitor'], count: 2);
    ctrl.update(
      ctrl.current.copyWith(
        posts: [post],
        feedIds: [post.id],
        threads: [
          ctrl.current.peer('he').copyWith(remark: '夏禾同学'),
          guest,
        ],
      ),
    );
    await settle(t);
    expect(find.byType(MomentLikers), findsNothing);
    await tap(t, post.text);
    expect(find.text('夏禾同学、小乔 赞了'), findsOneWidget);
    await tap(t, '2');
    expect(ctrl.current.posts.first.likerIds, ['he', 'visitor', 'me']);
    await t.tap(find.byType(MomentLikers));
    await settle(t);
    expect(find.text('点赞的人（3）'), findsOneWidget);
    expect(find.text('小乔'), findsOneWidget);
    expect(find.text('我'), findsOneWidget);
    await tap(t, '夏禾同学');
    expect(find.text('好友资料'), findsOneWidget);
    await back(t);
    expect(find.text('过往详情'), findsOneWidget);
    await tap(t, '3');
    expect(ctrl.current.posts.first.likerIds, ['he', 'visitor']);
    expect(t.takeException(), isNull);
  });

  testWidgets('过往0到9张均无孤立末行，点中第七张后从对应位置滑动', (t) async {
    final box = await start(t, size: const Size(320, 720));
    await tap(t, '过往');
    final ctrl = box.read(workspaceProvider.notifier);
    final base = ctrl.current.posts.first;
    const layouts = [
      <int>[],
      [1],
      [2],
      [3],
      [2, 2],
      [2, 3],
      [3, 3],
      [2, 2, 3],
      [2, 3, 3],
      [3, 3, 3],
    ];
    for (var n = 0; n <= Moment.maxPhotos; n++) {
      final paths = [for (var i = 0; i < n; i++) 'assets/sticker/$i.png'];
      ctrl.update(ctrl.current.copyWith(posts: [base.copyWith(images: paths)]));
      await settle(t);
      final cells = find.bySemanticsLabel(RegExp(r'^查看(第 \d+ 张)?原图$'));
      expect(cells, findsNWidgets(n));
      final rows = <double, int>{};
      for (var i = 0; i < n; i++) {
        final rect = t.getRect(cells.at(i));
        rows[rect.top] = (rows[rect.top] ?? 0) + 1;
      }
      expect(rows.values, layouts[n]);
    }
    await icon(t, '查看第 7 张原图');
    expect(find.bySemanticsLabel('第 7 张，共 9 张'), findsOneWidget);
    await t.fling(find.byType(InteractiveViewer), const Offset(260, 0), 1000);
    await settle(t);
    expect(find.bySemanticsLabel('第 6 张，共 9 张'), findsOneWidget);
    await back(t);
    expect(find.text('过往详情'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('多选最多九张，移除、单张补选和取消选择均保留当前顺序', (t) async {
    await start(t, size: const Size(360, 800), album: TestAlbum());
    await tap(t, '过往');
    await icon(t, '发布过往');
    await tap(t, '0 / 9');
    for (var i = 1; i <= 10; i++) {
      await icon(t, '选择第 $i 项');
    }
    expect(find.text('最多选择 9 项'), findsOneWidget);
    await tap(t, '完成 (9)');
    expect(find.bySemanticsLabel('移除第 9 张照片'), findsOneWidget);
    expect(find.bySemanticsLabel('移除第 10 张照片'), findsNothing);
    await icon(t, '移除第 3 张照片');
    await tap(t, '8 / 9');
    await t.tap(find.byTooltip('关闭'));
    await settle(t);
    expect(find.text('8 / 9'), findsOneWidget);
    await tap(t, '8 / 9');
    await icon(t, '选择第 11 项');
    await tap(t, '完成');
    expect(find.text('8 / 9'), findsNothing);
    await icon(t, '预览第 9 张照片');
    expect(find.bySemanticsLabel('第 9 张，共 9 张'), findsOneWidget);
    final visible = t.widget<Image>(find.byType(Image).hitTestable());
    expect((visible.image as FileImage).file.path, 'assets/sticker/10.png');
    await back(t);
    expect(find.text('发布过往'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('无赞不留空行，首次点赞后可见自己，取消后恢复', (t) async {
    await start(t);
    await tap(t, '过往');
    await tap(t, '把闹钟调早一小时，刚好赶上这片海。');
    expect(find.byType(MomentLikers), findsNothing);
    await tap(t, '赞');
    expect(find.text('林一 赞了'), findsOneWidget);
    await tap(t, '1');
    expect(find.byType(MomentLikers), findsNothing);
  });

  testWidgets('退出登录在浅色页面使用暖红文字，保留按钮深色底', (t) async {
    await start(t);
    await tap(t, '我的');
    final logout = t.widget<Text>(find.text('退出登录'));
    const c = Colorset(false);
    expect(logout.style?.color, c.danger);
    expect(c.danger, c.draft);
    expect(c.danger.computeLuminance(), greaterThan(c.destructive.computeLuminance()));
    expect(1.05 / (c.warningText.computeLuminance() + .05), greaterThanOrEqualTo(4.5));
  });
}
