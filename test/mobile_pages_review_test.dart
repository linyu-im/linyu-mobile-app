import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';

import 'support/harness.dart';

void main() {
  testWidgets('心情选择保留等大网格，不显示图案与相邻心情视觉对齐，重复选择不提交资料', (t) async {
    final container = await start(t);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '我的');
    const moods = {
      'nothing': '不显示',
      'loveyou': '爱你呦',
      'score100': '俺是100分',
      'nightowl': '熬夜冠军',
      'trip': '出差ing',
      'play': '出去浪啦',
      'holiday': '度假ing',
      'cloudy': '多云转晴',
      'tired': '乏了乏了',
      'frog': '呱~',
      'coffee': '咖啡续命',
      'meal': '开饭开饭',
    };
    ctrl.update(ctrl.current.copyWith(moods: moods));
    await settle(t);
    await tap(t, '设置心情');
    final clear = find.image(const AssetImage('assets/mood/nothing.png'));
    final love = find.image(const AssetImage('assets/mood/loveyou.png'));
    expect(t.getSize(clear), const Size.square(22));
    expect(t.getSize(love), const Size.square(30));
    expect(t.getCenter(clear).dy, t.getCenter(love).dy);
    expect(t.getCenter(find.text('不显示')).dy, t.getCenter(find.text('爱你呦')).dy);
    await snap(t, 'moods');
    await t.tap(clear);
    await settle(t);
    expect(find.text('不显示'), findsNothing);
    expect(ctrl.current.moods, moods);
  });

  testWidgets('深色窄屏大字下，心情选择与长昵称不溢出', (t) async {
    final container = await start(t, size: const Size(320, 680), scale: 1.6, dark: true);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '我的');
    ctrl.update(
      ctrl.current.copyWith(moods: const {'nothing': '不显示', 'coffee': '喝咖啡', 'busy': '工作中'}),
    );
    await settle(t);
    await tap(t, '设置心情');
    expect(find.text('喝咖啡'), findsOneWidget);
    expect(t.takeException(), isNull);
    await back(t);
    ctrl.update(
      ctrl.current.copyWith(
        me: ctrl.current.me.copyWith(mood: 'coffee', name: '林语移动端设计师'),
      ),
    );
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('喝咖啡'), findsOneWidget);
  });

  testWidgets('添加收藏时系统返回先取消选择，再返回个人中心', (t) async {
    final container = await start(t);
    await tap(t, '我的');
    await tap(t, '表情管理');
    await tap(t, '添加收藏');
    await tap(t, '点赞');
    await back(t);
    expect(find.text('我的收藏'), findsOneWidget);
    expect(container.read(workspaceProvider).favorites, isEmpty);
    await tap(t, '添加收藏');
    await tap(t, '谢谢');
    await tap(t, '完成');
    expect(container.read(workspaceProvider).favorites, [7]);
    await back(t);
    expect(find.text('我的过往'), findsOneWidget);
  });

  testWidgets('从联系人按文件名查找云盘合并分享中的第二个文件', (t) async {
    final container = await start(t);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '联系人');
    const first = DriveFile(id: '1', name: '说明.pdf', size: '1 KB', kind: 'pdf');
    const second = DriveFile(id: '2', name: 'Design.pdf', size: '2 KB', kind: 'pdf');
    ctrl.install(
      ctrl.current
          .peer('he')
          .copyWith(
            messages: const [
              Message(
                id: 91,
                text: '[云盘分享] 说明.pdf',
                file: first,
                sharedFiles: [first, second],
                cloud: true,
              ),
            ],
          ),
    );
    await settle(t);
    await icon(t, '搜索');
    await tap(t, '文件');
    await t.enterText(find.byType(TextField), 'design');
    await t.pump(const Duration(milliseconds: 210));
    await settle(t);
    expect(find.textContaining('Design.pdf'), findsOneWidget);
    await tap(t, '图片');
    expect(find.text('没有找到相关结果'), findsOneWidget);
  });

  testWidgets('过往评论提交成功时保留用户在等待期间新输入的下一条', (t) async {
    await start(t);
    await tap(t, '过往');
    await tap(t, '把闹钟调早一小时，刚好赶上这片海。');
    final field = find.byType(TextField);
    await t.enterText(field, '第一条评论');
    final editor = t.widget<TextField>(field);
    editor.onSubmitted!('第一条评论');
    editor.controller!.text = '第二条尚未发送';
    await settle(t);
    expect(editor.controller!.text, '第二条尚未发送');
  });

  testWidgets('网盘按名称排列时目录和文件分别排序，切回默认顺序不污染原数据', (t) async {
    final container = await start(t, size: const Size(320, 720), dark: true);
    await tap(t, '网盘');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(
      ctrl.current.copyWith(
        files: const [
          DriveFile(id: 'z', name: 'Z目录', size: '0 KB', kind: 'txt', directory: true),
          DriveFile(id: 'a', name: 'A目录', size: '0 KB', kind: 'txt', directory: true),
          DriveFile(id: 'b', name: 'B.pdf', size: '1 KB', kind: 'pdf'),
          DriveFile(id: 'm', name: 'A.pdf', size: '2 KB', kind: 'pdf'),
        ],
      ),
    );
    await settle(t);
    await tap(t, '全部文件');
    double y(String name) => t.getTopLeft(find.text(name)).dy;
    expect(y('Z目录'), lessThan(y('A目录')));
    await tap(t, '按名称');
    expect(y('A目录'), lessThan(y('Z目录')));
    expect(y('Z目录'), lessThan(y('A.pdf')));
    expect(y('A.pdf'), lessThan(y('B.pdf')));
    await tap(t, '按时间');
    expect(y('Z目录'), lessThan(y('A目录')));
    expect(y('B.pdf'), lessThan(y('A.pdf')));
  });
}
