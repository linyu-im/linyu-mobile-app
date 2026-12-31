import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/search/chat_search.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _SearchSession extends LayoutSession {
  final calls = <(String, int)>[];
  bool more = false;

  @override
  bool hasMoreHistory(String session) => more;

  @override
  Future<List<Json>> history(Json chat, {int page = 1}) async {
    calls.add((chat['sessionId']! as String, page));
    if (page == 2) {
      more = false;
      historyByRoom['user1']!.insert(0, _message(1, '上月的照片'));
    }
    return super.history(chat, page: page);
  }
}

Json _message(int i, String text) => {
  'id': '$i',
  'sessionId': 'user1',
  'fromId': 'he',
  'msgType': 'text',
  'content': {'text': text},
};

Future<void> _type(WidgetTester t, String s) async {
  await t.enterText(find.byType(TextField), s);
  await t.pump(const Duration(milliseconds: 250));
  await settle(t);
}

Future<_SearchSession> _inbox(WidgetTester t, {bool compact = false, bool more = false}) async {
  final api = _SearchSession()
    ..more = more
    ..historyByRoom['user1'] = [for (var i = 2; i <= 75; i++) _message(i, '周末计划 $i')];
  final container = await start(
    t,
    session: api,
    dark: compact,
    scale: compact ? 1.35 : 1,
    size: compact ? const Size(320, 710) : const Size(390, 820),
  );
  final ctrl = container.read(workspaceProvider.notifier);
  await ctrl.loadHistory('he');
  ctrl.install(
    ctrl.current
        .peer('design')
        .copyWith(
          messages: const [
            Message(id: 80, text: '周末照片', image: 'a.png', sentAt: '16:40'),
            Message(id: 81, text: '[语音]', voice: 3, sentAt: '16:41'),
          ],
        ),
  );
  for (var i = 1; i <= 9; i++) {
    ctrl.install(Peer(id: 'p$i', name: '摄影好友$i', sort: i));
  }
  await settle(t);
  api.calls.clear();
  return api;
}

void main() {
  test('五万条记录只保留每个会话的最新匹配，分页和取消均生效', () async {
    final chats = [
      for (var i = 0; i < 50; i++)
        Peer(
          id: '$i',
          name: '第$i组',
          messages: [for (var j = 0; j < 1000; j++) Message(id: 1000 * i + j, text: '周末$j')],
        ),
    ];
    Future<SearchResults?> search({String? room, bool stop = false}) => searchChats(
      chats,
      (text: '周末', kind: SearchKind.all),
      room: room,
      history: true,
      limit: 20,
      cancelled: () => stop,
    );
    final overview = (await search())!;
    expect(overview.messages, isEmpty);
    expect(overview.conversations, hasLength(50));
    expect(overview.conversations.first.latest.message.id, 49999);
    expect(overview.conversations.last.count, 1000);
    final page = (await search(room: '0'))!;
    expect(page.messages, hasLength(20));
    expect(page.messages.last.message.id, 980);
    expect(page.hasNext, isTrue);
    expect(await search(stop: true), isNull);
  });

  testWidgets('空白搜索仅显示少量最近会话，清空立即丢弃旧结果', (t) async {
    final api = await _inbox(t);
    await icon(t, '搜索');
    expect(find.text('最近聊天'), findsOneWidget);
    expect(find.textContaining('周末计划'), findsNothing);
    expect(find.textContaining('摄影好友').evaluate().length, lessThanOrEqualTo(5));
    await _type(t, '摄影好友');
    expect(find.textContaining(RegExp('摄影好友[0-9]')), findsNWidgets(3));
    await tap(t, '查看全部 9');
    expect(find.text('摄影好友4'), findsOneWidget);
    await tap(t, '收起');
    expect(find.textContaining(RegExp('摄影好友[0-9]')), findsNWidgets(3));
    await icon(t, '清空搜索');
    expect(find.text('最近聊天'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('快速切换关键词不显示旧结果，提交过的搜索可清空', (t) async {
    await _inbox(t);
    await icon(t, '搜索');
    await t.enterText(find.byType(TextField), '摄影好友');
    await t.pump(const Duration(milliseconds: 100));
    await _type(t, '周末计划');
    expect(find.text('摄影好友1'), findsNothing);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t);
    await icon(t, '清空搜索');
    expect(find.text('周末计划'), findsOneWidget);
    expect(find.text('摄影好友'), findsNothing);
    await icon(t, '清空最近搜索');
    expect(find.text('最近搜索'), findsNothing);
  });

  testWidgets('全局未命中可指定会话，保留关键词并只向这个会话请求更早的记录', (t) async {
    final api = await _inbox(t, more: true);
    await icon(t, '搜索');
    await _type(t, '上月');
    expect(find.text('没有找到相关结果'), findsOneWidget);
    await tap(t, '按会话查找');
    expect(api.calls, isEmpty);
    await t.enterText(find.byType(TextField).last, '夏');
    await settle(t);
    expect(find.text('林语设计小组'), findsNothing);
    await tap(t, '夏禾');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '上月');
    await tap(t, '加载更早记录');
    expect(find.text('上月的照片'), findsOneWidget);
    expect(api.calls, [('user1', 2)]);
  });

  testWidgets('全局按会话归并，进入匹配列表再定位，返回保留原关键词', (t) async {
    final api = await _inbox(t);
    await icon(t, '搜索');
    await _type(t, '周末计划');
    expect(find.text('74 条相关消息'), findsOneWidget);
    expect(find.text('夏禾'), findsOneWidget);
    expect(api.calls, isEmpty);
    await tap(t, '74 条相关消息');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '周末计划');
    expect(find.text('周末计划 75'), findsOneWidget);
    expect(find.text('周末计划 2'), findsNothing);
    await tap(t, '周末计划 74');
    expect(find.byKey(const ValueKey('bubble-74')).hitTestable(), findsOneWidget);
    await back(t);
    await back(t);
    expect(find.text('74 条相关消息'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '周末计划');
  });

  testWidgets('全局聊天记录页不再依次拉取所有会话，类型过滤可空词浏览', (t) async {
    final api = await _inbox(t, compact: true);
    await tap(t, '我的');
    await tap(t, '查找聊天记录');
    expect(api.calls, isEmpty);
    expect(find.textContaining('周末计划'), findsNothing);
    await tap(t, '语音');
    expect(find.text('[语音] 3″'), findsOneWidget);
    expect(find.text('周末照片'), findsNothing);
    await tap(t, '图片');
    expect(find.text('周末照片'), findsOneWidget);
    expect(find.text('[语音] 3″'), findsNothing);
    expect(api.calls, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('单会话未命中时可单独加载上一页并定位，其他会话不发请求', (t) async {
    final api = await _inbox(t, more: true);
    await tap(t, '夏禾');
    await icon(t, '聊天记录');
    await _type(t, '上月');
    await tap(t, '加载更早记录');
    expect(find.text('上月的照片'), findsOneWidget);
    expect(api.calls.last, ('user1', 2));
    expect(api.calls.every((call) => call.$1 == 'user1'), isTrue);
    await tap(t, '上月的照片');
    expect(find.byKey(const ValueKey('bubble-1')).hitTestable(), findsOneWidget);
  });
}
