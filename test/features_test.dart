import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart' show Reply;
import 'package:linyu/features/moments/avatar_cover.dart';
import 'package:linyu/features/moments/feed.dart';
import 'package:linyu/ui/components.dart' show AppContext, confirm;
import 'support/album.dart';
import 'support/harness.dart';

void main() {
  testWidgets('确认框在小屏大字下滚动可达，返回取消且明确点击才提交', (t) async {
    await start(t, size: const Size(320, 580), scale: 1.5, dark: true);
    final context = t.element(find.text('消息').first);
    final canceled = confirm(context, '转发给夏禾？', description: '长消息内容。' * 120, ok: '发送');
    await settle(t);
    await back(t);
    expect(await canceled, isFalse);
    final accepted = confirm(context, '替换当前置顶公告？', description: '原公告将保留在公告列表中。', ok: '替换');
    await settle(t);
    await tap(t, '替换');
    expect(await accepted, isTrue);
  });

  testWidgets('个人过往空状态支持直接发布，切回动态仍可进入详情', (t) async {
    final container = await start(t, size: const Size(320, 640));
    await tap(t, '过往');
    await tap(t, '我的');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(ctrl.current.copyWith(timelines: const {'me': []}));
    await settle(t);
    expect(find.byType(AvatarCover), findsOneWidget);
    expect(find.text('还没有发布过往'), findsOneWidget);
    await t.ensureVisible(find.text('发布过往'));
    await tap(t, '发布过往');
    expect(find.byType(TextField), findsWidgets);
    await back(t);
    await tap(t, '过往');
    expect(find.byType(PostBody), findsOneWidget);
    await tap(t, '把闹钟调早一小时，刚好赶上这片海。');
    expect(find.text('过往详情'), findsOneWidget);
  });

  testWidgets('过往无分享，个人页只显示名字，背景入口可取消', (t) async {
    final container = await start(t, size: const Size(320, 780), scale: 1.3);
    await tap(t, '过往');
    final ctrl = container.read(workspaceProvider.notifier);
    expect(find.bySemanticsLabel('分享过往'), findsNothing);
    await t.tap(find.bySemanticsLabel('管理过往').first);
    await settle(t);
    expect(find.text('删除过往'), findsOneWidget);
    expect(find.text('分享'), findsNothing);
    await back(t);
    await tap(t, '我的');
    final state = ctrl.current;
    ctrl.update(
      state.copyWith(
        me: state.me.copyWith(signature: '资料签名'),
        posts: [state.posts.first.copyWith(time: '12-26')],
      ),
    );
    await settle(t);
    expect(find.text('12月26日'), findsOneWidget);
    expect(find.text('资料签名'), findsNothing);
    expect(find.textContaining('林语号'), findsNothing);
    expect(find.text('林一'), findsOneWidget);
    await tap(t, '设置背景');
    expect(find.text('从相册选择'), findsOneWidget);
    await back(t);
    expect(ctrl.current.me.cover, isEmpty);
    await tap(t, state.posts.first.text);
    expect(find.text('过往详情'), findsOneWidget);
    expect(find.bySemanticsLabel('分享过往'), findsNothing);
  });

  testWidgets('从相册选图后先预览，取消不会更新过往背景', (t) async {
    final container = await start(t, album: TestAlbum());
    await tap(t, '过往');
    await tap(t, '我的');
    await tap(t, '设置背景');
    await tap(t, '从相册选择');
    await icon(t, '选择第 1 项');
    await tap(t, '完成');
    for (var i = 0; i < 20 && find.text('背景预览').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle(t);
    }
    expect(find.text('设为过往背景'), findsOneWidget);
    await tap(t, '取消');
    expect(find.text('背景预览'), findsNothing);
    expect(container.read(workspaceProvider).me.cover, isEmpty);
  });

  testWidgets('好友的个人过往不能设置背景，不显示账号或修改资料', (t) async {
    await start(t);
    await tap(t, '夏禾');
    await icon(t, '更多');
    await tap(t, '个人过往');
    expect(find.text('夏禾'), findsOneWidget);
    expect(find.textContaining('林语号'), findsNothing);
    expect(find.text('设置背景'), findsNothing);
    expect(find.text('更换背景'), findsNothing);
    expect(find.bySemanticsLabel('编辑资料'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('评论操作区区分主次，取消回复时保留草稿，深色 $dark', (t) async {
      final container = await start(
        t,
        size: dark ? const Size(320, 800) : const Size(393, 852),
        scale: dark ? 1.4 : 1,
        dark: dark,
      );
      await tap(t, '过往');
      final ctrl = container.read(workspaceProvider.notifier);
      final post = ctrl.current.posts.first.copyWith(
        comments: const [
          Reply(who: 'he', text: '好喜欢右边那艘小船！', id: '1', time: '22:09'),
          Reply(who: 'me', replyTo: 'he', text: '等了十分钟才等到它开过来。', id: '2', time: '22:12'),
          Reply(who: 'he', text: '这张照片可以当壁纸了。', id: '3', time: '22:15'),
          Reply(who: 'me', replyTo: 'he', text: '发你啦。', id: '4', time: '22:18'),
        ],
      );
      ctrl.update(ctrl.current.copyWith(posts: [post]));
      await settle(t);
      await tap(t, post.text);
      final remove = find.text('删除').first;
      await t.ensureVisible(remove);
      await settle(t);
      final respond = find.text('回复').at(1);
      expect(t.getTopLeft(respond).dx, t.getTopLeft(find.text('回复').first).dx);
      final colors = t.element(remove).c;
      expect(DefaultTextStyle.of(t.element(remove)).style.color, colors.muted);
      expect(DefaultTextStyle.of(t.element(respond)).style.color, colors.link);
      final space = t.getTopLeft(remove).dx - t.getTopRight(respond).dx;
      expect(space, inInclusiveRange(14, 20));
      final button = find.ancestor(of: remove, matching: find.byType(TextButton));
      expect(t.getSize(button).width, greaterThanOrEqualTo(44));
      expect(t.getSize(button).height, greaterThanOrEqualTo(44));
      await snap(t, dark ? 'comments-dark' : 'comments');
      await t.tap(remove);
      await settle(t);
      expect(find.text('删除评论？'), findsOneWidget);
      await tap(t, '取消');
      expect(ctrl.current.posts.first.comments, hasLength(4));
      await tap(t, '回复');
      await t.enterText(find.byType(TextField), '保留草稿');
      await settle(t);
      await snap(t, dark ? 'reply-dark' : 'reply');
      await icon(t, '取消回复');
      expect(find.text('保留草稿'), findsOneWidget);
      expect(find.bySemanticsLabel('取消回复'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('多条过往分别展示评论预览，超过三条可进入完整讨论', (t) async {
    final container = await start(t, size: const Size(320, 720));
    await tap(t, '过往');
    final ctrl = container.read(workspaceProvider.notifier);
    final first = ctrl.current.posts.first;
    final replies = [
      for (var i = 1; i <= 5; i++)
        Reply(
          who: i.isEven ? 'me' : 'he',
          text: '讨论内容$i',
          replyTo: i.isEven ? 'he' : null,
          id: '$i',
        ),
    ];
    ctrl.update(
      ctrl.current.copyWith(
        posts: [
          first.copyWith(comments: replies),
          first.copyWith(id: 17, who: 'he', text: '第二条动态', comments: const []),
        ],
        feedIds: [first.id, 17],
      ),
    );
    await settle(t);
    expect(find.text('第二条动态'), findsOneWidget);
    expect(find.textContaining('讨论内容2'), findsOneWidget);
    expect(find.textContaining('讨论内容4'), findsNothing);
    await tap(t, '查看全部 5 条评论');
    expect(find.text('过往详情'), findsOneWidget);
    expect(find.text('评论 5'), findsOneWidget);
    await t.scrollUntilVisible(find.text('讨论内容5'), 160, scrollable: find.byType(Scrollable).first);
    expect(find.text('讨论内容5'), findsOneWidget);
    await back(t);
    expect(find.text('第二条动态'), findsOneWidget);
  });

  testWidgets('深色小屏下网盘空状态提供上传入口，分类与搜索分开显示', (t) async {
    final container = await start(t, size: const Size(320, 660), dark: true);
    await tap(t, '网盘');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(ctrl.current.copyWith(files: const [], recent: const []));
    await settle(t);
    expect(find.text('上传文件'), findsOneWidget);
    expect(find.text('暂无最近访问记录'), findsOneWidget);
    await tap(t, '图片');
    expect(find.text('还没有图片'), findsOneWidget);
    expect(find.text('上传文件'), findsNothing);
    await icon(t, '搜索网盘');
    await t.enterText(find.byType(TextField), 'test');
    await settle(t);
    expect(find.text('没有找到相关文件'), findsOneWidget);
  });

  testWidgets('无头像时过往封面采用占位色，换色和深色模式分别更新', (t) async {
    Future<List<Color>> colors(Color fallback, Brightness brightness) async {
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: AvatarCover(url: '', fallback: fallback),
        ),
      );
      await settle(t);
      final box = t.widget<AnimatedContainer>(
        find.descendant(of: find.byType(AvatarCover), matching: find.byType(AnimatedContainer)),
      );
      final gradient = (box.decoration! as BoxDecoration).gradient! as LinearGradient;
      expect(gradient.begin, Alignment.topCenter);
      expect(gradient.end, Alignment.bottomCenter);
      expect(
        gradient.colors.first.computeLuminance(),
        lessThan(gradient.colors.last.computeLuminance()),
      );
      return gradient.colors;
    }

    final warm = await colors(Colors.orange, Brightness.light);
    final cool = await colors(Colors.blue, Brightness.light);
    final dark = await colors(Colors.blue, Brightness.dark);
    expect(warm.first.r, greaterThan(warm.first.b));
    expect(cool.first.b, greaterThan(cool.first.r));
    expect(dark.first.computeLuminance(), lessThan(cool.first.computeLuminance()));
  });

  testWidgets('我的页面可直接退出，取消后保留登录状态', (t) async {
    await start(t);
    await tap(t, '我的');
    await tap(t, '退出登录');
    expect(find.text('退出当前账号？'), findsOneWidget);
    await tap(t, '取消');
    expect(find.text('退出登录'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('键盘弹出、表情切换与收起，底栏不覆盖输入框', (t) async {
    await start(t, size: const Size(360, 720));
    await tap(t, '夏禾');
    await t.tap(find.byType(TextField));
    t.view.viewInsets = const FakeViewPadding(bottom: 288);
    await settle(t);
    await icon(t, '表情');
    t.view.viewInsets = const FakeViewPadding();
    await settle(t);
    await back(t);
    await icon(t, '返回');
    expect(find.text('联系人').hitTestable(), findsOneWidget);
  });
}
