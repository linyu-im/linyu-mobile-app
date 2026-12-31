import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

Json message(int id, String from, String text) => {
  'id': '$id',
  'fromId': from,
  'createdAt': '2025-05-17 08:00:0$id',
  'msgType': 'text',
  'content': {'text': text},
};

class _RoomSession extends LayoutSession {
  _RoomSession() {
    historyByRoom['user1'] = [
      message(1, 'he', '周六想去湖边走走，你有空吗？'),
      message(2, 'self', '好呀！'),
      message(3, 'self', '几点出发？'),
      message(4, 'he', '九点，在咖啡馆门口碰面吧。'),
      message(5, 'he', '记得带上你上次说的那台相机。'),
      message(6, 'self', '没问题，我带相机，你带三脚架。'),
      message(7, 'self', '周六见！'),
    ];
    historyByRoom['group1'] = [
      message(1, 'he', '周末拍的照片都整理好啦。'),
      message(2, 'he', '挑了几张适合做封面的。'),
      message(3, 'self', '我喜欢有树林的那张。'),
      message(4, 'self', '可以把原图放到网盘吗？'),
      message(5, 'qiao', '已经放在「五月」文件夹里了。'),
    ];
  }
  bool duplicates = false;
  Completer<void>? delay;
  int guestAvatarRequests = 0;
  bool newcomer = false;
  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('user/avatar/get') && (body as Json)['userId'] == 'qiao') {
      guestAvatarRequests++;
    }
    if (path.endsWith('group/member/list')) {
      await delay?.future;
      return [
        {'userId': userId, 'groupNickName': ' 林一 · 摄影 '},
        {'userId': 'he', 'groupNickName': '阿禾'},
        {'userId': 'qiao', 'username': '小乔', 'groupNickName': duplicates ? '阿禾' : '  '},
        if (newcomer) {'userId': 'chen', 'username': '陈屿', 'groupNickName': '阿屿'},
      ];
    }
    return super.post(path, body);
  }
}

void checkPair(WidgetTester t, String first, String second) {
  final a = find.bySemanticsLabel(first).hitTestable().first;
  final b = find.bySemanticsLabel(second).hitTestable().first;
  double center(Finder parent) =>
      t.getCenter(find.descendant(of: parent, matching: find.byType(SvgPicture))).dx;
  expect(center(b) - center(a), closeTo(34, .5));
  expect(t.getRect(a).overlaps(t.getRect(b)), isFalse);
  expect(t.getSize(a), const Size.square(44));
  expect(t.getSize(b), const Size.square(44));
}

void main() {
  testWidgets('工具栏按绘制出来的轮廓对齐，不能只比较 SVG 画布', (t) async {
    const icons = [
      'search',
      'create',
      'phone',
      'record',
      'more',
      'microphone',
      'emotion',
      'keyboard',
      'Camera',
      'List',
      'SquaresFour',
      'user-plus',
    ];
    const cell = 32, scale = 4;
    const key = ValueKey('toolbar-ink');
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final icon in icons)
                  SizedBox.square(
                    dimension: cell.toDouble(),
                    child: Center(child: toolGlyph(icon)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
    final rgba = await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: scale.toDouble());
      try {
        return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        image.dispose();
      }
    });
    const side = cell * scale;
    for (final (i, name) in icons.indexed) {
      int left = side, top = side, right = -1, bottom = -1;
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final offset = (y * icons.length + i) * side + x;
          if (rgba!.getUint8(offset * 4 + 3) < 128) continue;
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
      final ink = Size((right - left + 1) / scale, (bottom - top + 1) / scale);
      if (const bool.fromEnvironment('CAPTURE')) debugPrint('$name $ink');
      expect(ink.longestSide, closeTo(18.7, .5), reason: '$name $ink');
    }
  });

  test('群昵称优先，按群隔离，空值回退备注或用户名，旧快照可读', () {
    const user = Peer(id: 'a', name: '夏禾', remark: '  小夏 ');
    const group = Peer(id: 'one', name: '群一', members: ['a'], memberAliases: {'a': ' 群昵称 '});
    final other = Peer.fromJson({
      'id': 'two',
      'name': '群二',
      'members': ['a'],
    });
    expect(Peer.fromJson(group.toJson()).memberLabel(user), '群昵称');
    expect(other.memberLabel(user), '小夏');
    expect(other.memberLabel(user.copyWith(remark: ' ')), '夏禾');
  });

  testWidgets('私聊保留标题头像，气泡独立对齐，连续消息比换人间隔小，发送时输入区宽度稳定', (t) async {
    await start(t, session: _RoomSession());
    checkPair(t, '搜索', '新建');
    await tap(t, '夏禾');
    expect(find.byType(ClipOval), findsOneWidget);
    final a = t.getRect(find.text('好呀！'));
    final b = t.getRect(find.text('几点出发？'));
    final c = t.getRect(find.text('九点，在咖啡馆门口碰面吧。'));
    expect(a.right, 393 - 16 - 14);
    expect(b.right, a.right);
    expect(c.left, 16 + 14);
    expect(b.top - a.bottom, closeTo(26, .5));
    expect(c.top - b.bottom, closeTo(32, .5));
    checkPair(t, '表情', '更多功能');
    await snap(t, 'direct');
    final field = find.byType(TextField);
    final before = t.getRect(field);
    expect(before.left, 44);
    expect(before.right, 393 - 88);
    final decoration = t.widget<TextField>(field).decoration!;
    final border = decoration.border! as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(13));
    expect(decoration.contentPadding!.horizontal, 24);
    await t.enterText(field, '回头见');
    await settle(t);
    expect(t.getRect(field), before);
    checkPair(t, '表情', '发送');
    final send = find.bySemanticsLabel('发送');
    expect(
      t.getSize(find.descendant(of: send, matching: find.byType(CircleAvatar))),
      const Size.square(26),
    );
    expect(
      t.getSize(find.descendant(of: send, matching: find.byType(SvgPicture))),
      const Size.square(17),
    );
    await snap(t, 'direct-send');
    await icon(t, '表情');
    await snap(t, 'direct-emoji');
  });

  testWidgets('每一条群消息都有头像与群内称呼，包含连续消息和自己，点击可进入对应资料', (t) async {
    final container = await start(t, session: _RoomSession());
    await tap(t, '林语设计小组');
    expect(find.text('阿禾'), findsNWidgets(2));
    expect(find.text('林一 · 摄影'), findsNWidgets(2));
    expect(find.text('小乔'), findsOneWidget);
    expect(find.byType(ClipOval), findsNWidgets(6));
    await snap(t, 'room');
    await icon(t, '更多');
    expect(find.text('阿禾'), findsOneWidget);
    expect(container.read(workspaceProvider).peer('he').label, '夏禾');
    await back(t);
    await icon(t, '查看阿禾的资料');
    expect(find.text('好友资料'), findsOneWidget);
    expect(find.text('林语号 xiahe'), findsOneWidget);
  });

  testWidgets('缓存先到时等待成员信息加载头像，聊天中新加入的成员也能看到群昵称', (t) async {
    final session = _RoomSession()..delay = Completer<void>();
    final container = await start(t, session: session);
    await tap(t, '林语设计小组');
    expect(session.guestAvatarRequests, 0);
    session.delay!.complete();
    await settle(t);
    expect(find.text('小乔'), findsOneWidget);
    expect(session.guestAvatarRequests, 1);
    session.newcomer = true;
    session.historyByRoom['group1']!.add(message(6, 'chen', '刚看到消息！'));
    await container.read(workspaceProvider.notifier).refresh(chatOnly: true);
    await settle(t);
    expect(find.text('阿屿'), findsOneWidget);
  });

  testWidgets('两位同名群成员按所选 ID 提醒，只发一人', (t) async {
    final session = _RoomSession()..duplicates = true;
    await start(t, session: session);
    await tap(t, '林语设计小组');
    await t.enterText(find.byType(TextField), '@');
    await settle(t);
    await tap(t, '阿禾（qiao）');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '@阿禾 ');
    await icon(t, '发送');
    expect(session.historyByRoom['group1']!.last['mentions'], [
      {'id': 'qiao', 'mentionType': 'user'},
    ]);
  });

  testWidgets('联系人、网盘和搜索的工具及筛选状态保持一致', (t) async {
    await start(t);
    await tap(t, '网盘');
    checkPair(t, '切换布局', '搜索网盘');
    await tap(t, '联系人');
    checkPair(t, '搜索', '新建');
    await icon(t, '搜索');
    FontWeight? weight(String name) => t.widget<Text>(find.text(name)).style?.fontWeight;
    expect(weight('全部'), FontWeight.w700);
    await snap(t, 'search');
    await tap(t, '文件');
    expect(weight('文件'), FontWeight.w700);
    expect(weight('全部'), FontWeight.w400);
    await snap(t, 'search-files');
  });

  testWidgets('窄屏深色模式和放大字号下的群消息', (t) async {
    await start(t, size: const Size(320, 720), session: _RoomSession(), dark: true, scale: 1.5);
    await tap(t, '林语设计小组');
    await snap(t, 'room-dark');
    expect(t.takeException(), isNull);
  });
}
