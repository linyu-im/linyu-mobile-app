import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/search/chat_search.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

Json _row(int id, String day, String time, String text) => {
  'id': '$id',
  'sessionId': 'user1',
  'fromId': 'he',
  'msgType': 'text',
  'content': {'text': text},
  'createdAt': '$day $time:00',
};

class _Archive extends LayoutSession {
  final pages = <int>[];
  int latest = 0;
  int last = 3;
  String bound = '';
  @override
  bool hasMoreHistory(String session) => latest < last;
  @override
  String oldestFetchedDay(String session, int page) => bound;

  @override
  Future<List<Json>> history(Json chat, {int page = 1}) async {
    expect(chat['sessionId'], 'user1');
    pages.add(page);
    latest = page;
    final date = HistoryDates.today.subtract(Duration(days: page - 1));
    bound = HistoryDates.key(date);
    final rows = historyByRoom.putIfAbsent('user1', () => []);
    if (!rows.any((row) => row['id'] == '${20 - page}')) {
      rows.insert(0, _row(20 - page, bound, '09:3$page', '海边拍照 $page'));
    }
    return rows;
  }
}

void main() {
  test('跨年范围包含两个端点，过滤掉无日期、错误日期、无关类型，匹配过程可分页', () async {
    const peer = Peer(
      id: 'a',
      name: '小乔',
      messages: [
        Message(id: 1, text: '笔记', day: '2025-12-30', voice: 1),
        Message(id: 2, text: '语音', day: '2025-12-31', voice: 2),
        Message(id: 3, text: '语音', day: '2026-01-01', voice: 3),
        Message(id: 4, text: '无日期', voice: 4),
        Message(id: 5, text: '语音', day: '2026-01-01'),
        Message(id: 6, text: '语音', day: '2026-01-02', voice: 6),
      ],
    );
    final dates = HistoryDates(DateTime(2025, 12, 31), DateTime(2026));
    Future<SearchResults?> search(int limit) => searchChats(
      [peer],
      (text: '语音', kind: SearchKind.voice),
      dates: dates,
      room: 'a',
      history: true,
      limit: limit,
      cancelled: () => false,
    );
    final limited = (await search(1))!;
    expect(limited.messages.single.message.id, 3);
    expect(limited.hasNext, isTrue);
    final all = (await search(2))!;
    expect(all.messages.map((hit) => hit.message.id), [3, 2]);
    expect(all.hasNext, isFalse);
  });

  testWidgets('单日筛选自动跨页，保留关键词，打开原消息后返回仍在所选日期', (t) async {
    final api = _Archive();
    await start(t, session: api);
    await tap(t, '夏禾');
    await icon(t, '聊天记录');
    await t.enterText(find.byType(TextField), '海边');
    await t.pump(const Duration(milliseconds: 230));
    await tap(t, '日期');
    final today = HistoryDates.today;
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    if (yesterday.month != today.month) await icon(t, '上个月');
    await tap(t, '${yesterday.day}');
    await tap(t, '查看消息');
    expect(api.pages, [1, 2, 3]);
    expect(find.text('09:32'), findsOneWidget);
    expect(find.text('海边拍照 1'), findsNothing);
    await tap(t, '海边拍照 2');
    expect(find.byKey(const ValueKey('bubble-18')).hitTestable(), findsOneWidget);
    await back(t);
    expect(find.text('09:32'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '海边');
    await icon(t, '清除日期');
    expect(find.text('海边拍照 1'), findsOneWidget);
    expect(find.text('海边拍照 3'), findsOneWidget);
  });

  testWidgets('范围可逆序选择，远期记录按批加载，不会后台拉完全部历史', (t) async {
    final api = _Archive()..last = 15;
    await start(t, session: api, dark: true, size: const Size(320, 640), scale: 1.25);
    await tap(t, '夏禾');
    await icon(t, '聊天记录');
    await tap(t, '日期');
    await tap(t, '范围');
    await icon(t, '上个月');
    await tap(t, '9');
    await tap(t, '5');
    await t.ensureVisible(find.text('查看消息'));
    await settle(t);
    await tap(t, '查看消息');
    final today = HistoryDates.today;
    final span = HistoryDates(
      DateTime(today.year, today.month - 1, 5),
      DateTime(today.year, today.month - 1, 9),
    );
    expect(find.text(span.label), findsOneWidget);
    expect(api.pages, [1, 2, 3, 4, 5]);
    await tap(t, '继续查找更早记录');
    expect(api.pages.last, 9);
    await icon(t, '清除日期');
    expect(t.takeException(), isNull);
  });

  testWidgets('可切换到往年并滑动月份，清空日期后回到搜索起始页', (t) async {
    await start(t);
    await icon(t, '搜索');
    await tap(t, '日期');
    final now = HistoryDates.today;
    await tap(t, '${now.year}年${now.month}月');
    final localizations = MaterialLocalizations.of(t.element(find.byType(YearPicker)));
    await tap(t, localizations.formatYear(DateTime(now.year - 1)));
    expect(find.text('${now.year - 1}年${now.month}月'), findsOneWidget);
    await t.fling(find.byType(PageView), const Offset(280, 0), 800);
    await settle(t);
    final target = DateTime(now.year - 1, now.month - 1, 12);
    expect(find.text('${target.year}年${target.month}月'), findsOneWidget);
    await tap(t, '12');
    await tap(t, '查看消息');
    expect(find.text(HistoryDates(target, target).label), findsOneWidget);
    await icon(t, '清除日期');
    expect(find.text(HistoryDates(target, target).label), findsNothing);
    expect(find.text('按会话查找'), findsOneWidget);
  });

  testWidgets('全局日期仅查本机，类型和日期可以叠加，取消不改变筛选', (t) async {
    final api = _Archive();
    await start(t, session: api);
    await tap(t, '夏禾');
    await back(t);
    api.pages.clear();
    await icon(t, '搜索');
    await tap(t, '日期');
    await tap(t, '今天');
    await tap(t, '查看消息');
    expect(find.text('海边拍照 1'), findsOneWidget);
    await tap(t, '语音');
    expect(find.text('海边拍照 1'), findsNothing);
    await tap(t, '日期');
    await icon(t, '上个月');
    await back(t);
    await tap(t, '全部');
    expect(find.text('海边拍照 1'), findsOneWidget);
    expect(api.pages, isEmpty);
  });
}
