import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/inbox.dart';
import 'package:linyu/features/chats/message_content.dart';
import 'package:linyu/features/chats/message_summary.dart';

const workspace = Workspace(
  me: Peer(id: 'me', name: '林一'),
  threads: [Peer(id: 'friend', name: '小乔')],
  posts: [],
  files: [],
  stickers: [],
  moods: {},
  privacy: [],
);
const group = Peer(
  id: 'g',
  name: '小组',
  members: ['friend', 'me'],
  memberAliases: {'friend': '特别长的群昵称'},
);

Widget content(Message m, {bool playing = false}) =>
    MessageContent(workspace: workspace, message: m, foreground: Colors.white, playing: playing);

Widget frame(Widget child) => MaterialApp(
  theme: ThemeData.dark(),
  home: MediaQuery(
    data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
    child: Center(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: child),
    ),
  ),
);

void main() {
  testWidgets('语音摘要显示秒数，未知时长只显示类型，均不展示图标', (t) async {
    for (final seconds in [0, 1, 60]) {
      final peer = workspace
          .peer('friend')
          .copyWith(
            messages: [Message(id: 1, mine: true, text: '', voice: seconds)],
          );
      await t.pumpWidget(frame(Builder(builder: (context) => summary(context, workspace, peer))));
      expect(find.text(seconds == 0 ? '[语音]' : '[语音] $seconds″'), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);
    }
  });

  testWidgets('窄屏群聊的语音摘要保留提醒和群昵称，草稿优先', (t) async {
    final peer = group.copyWith(
      mention: true,
      messages: const [Message(id: 1, author: 'friend', text: '', voice: 12)],
    );
    await t.pumpWidget(frame(Builder(builder: (context) => summary(context, workspace, peer))));
    expect(find.text('@我  '), findsOneWidget);
    expect(find.text('特别长的群昵称'), findsOneWidget);
    expect(find.text('[语音] 12″'), findsOneWidget);
    expect(find.byType(SvgPicture), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(
      frame(
        Builder(builder: (context) => summary(context, workspace, peer.copyWith(draft: '回来啦'))),
      ),
    );
    expect(find.text('回来啦'), findsOneWidget);
    expect(find.textContaining('[语音]'), findsNothing);
  });

  test('特殊消息使用与类型对应的方括号摘要，保留关键信息', () {
    const file = DriveFile(id: 'f', name: '设计稿.pdf', kind: 'pdf', size: '2 MB');
    const tests = <(Message, String)>[
      (Message(id: 1, text: '周末见！'), '周末见！'),
      (Message(id: 2, text: '', image: 'a.jpg'), '[图片]'),
      (Message(id: 3, text: '', file: file, messageType: 'video'), '[视频]'),
      (Message(id: 4, text: '', file: file), '[文件] 设计稿.pdf'),
      (Message(id: 5, text: '', file: file, cloud: true), '[云盘分享] 设计稿.pdf'),
      (Message(id: 6, text: '', cloud: true, sharedFiles: [file, file]), '[云盘分享] 设计稿.pdf 等 2 个文件'),
      (Message(id: 7, text: '[表情] 比心', stickerUrl: 'a.png'), '[表情] 比心'),
      (Message(id: 8, text: '[名片] 夏禾', card: 'new'), '[名片] 夏禾'),
      (Message(id: 9, text: '视频通话 · 未接听', messageType: 'call_record'), '[视频通话] 未接听'),
      (Message(id: 10, text: '语音通话 · 1:20', messageType: 'call_record'), '[语音通话] 1:20'),
    ];
    for (final (message, expected) in tests) {
      expect(messageSummary(message, workspace: workspace), expected);
    }
    final local = workspace.copyWith(
      threads: [workspace.peer('friend').copyWith(remark: '同桌')],
      stickers: ['点赞'],
    );
    const card = Message(id: 11, text: '[名片] 小乔', card: 'friend');
    expect(messageSummary(card, workspace: local), '[名片] 同桌');
    expect(messageSummary(card), '[名片] 小乔');
    expect(
      messageSummary(const Message(id: 12, text: '', sticker: 0), workspace: local),
      '[表情] 点赞',
    );
  });

  testWidgets('语音气泡宽度随时长变化，播放不改变布局', (t) async {
    const short = Message(id: 1, text: '', voice: 1);
    const long = Message(id: 2, text: '', voice: 60);
    final bubble = find.byType(MessageContent);
    await t.pumpWidget(frame(content(short)));
    final size = t.getSize(bubble);
    await t.pumpWidget(frame(content(short, playing: true)));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('停止播放，1 秒'), findsOneWidget);
    expect(t.getSize(bubble), size);
    await t.pumpWidget(frame(content(long)));
    await t.pumpAndSettle();
    expect(t.getSize(bubble).width, greaterThan(size.width));
    expect(find.text('60″'), findsOneWidget);
  });

  testWidgets('云盘多文件卡片显示首项和数量，陌生人名片保留原昵称', (t) async {
    const file = DriveFile(id: 'f', name: '设计稿.pdf', kind: 'pdf', size: '2 MB');
    const cloud = Message(id: 1, text: '', file: file, cloud: true, sharedFiles: [file, file]);
    const card = Message(id: 2, text: '[名片] 夏禾', card: 'unlisted');
    expect(hasCardSurface(cloud), isTrue);
    expect(hasCardSurface(card), isTrue);
    await t.pumpWidget(frame(content(cloud)));
    expect(find.text('设计稿.pdf'), findsOneWidget);
    expect(find.text('云盘分享 · 共 2 项'), findsOneWidget);
    await t.pumpWidget(
      ProviderScope(
        overrides: [cardAvatarProvider('unlisted').overrideWith((ref) async => '')],
        child: frame(content(card)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('夏'), findsOneWidget);
    expect(find.text('夏禾'), findsOneWidget);
    expect(find.text('个人名片'), findsOneWidget);
  });
}
