import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/search/chat_search.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

Json _message(int id, int year, String text) => {
  'id': '$id',
  'sessionId': 'user1',
  'fromId': 'he',
  'msgType': 'text',
  'createdAt': '$year-01-01 08:09:00',
  'content': {'text': text},
};

class _DelayedHistory extends LayoutSession {
  Completer<void>? gate;
  final pages = <int>[];
  bool failSecond = false;

  @override
  bool hasMoreHistory(String session) => failSecond;

  @override
  Future<List<Json>> history(Json chat, {int page = 1}) async {
    pages.add(page);
    await gate?.future;
    if (page == 2 && failSecond) {
      failSecond = false;
      throw StateError('加载失败');
    }
    return [
      if (page == 2) _message(1, 2022, '更早的约定'),
      _message(2, 2023, '海边散步'),
      _message(3, 2024, '周末看电影'),
    ];
  }
}

Future<void> _open(WidgetTester t, {HistoryDates? dates}) async {
  final router = GoRouter.of(t.element(find.byType(Scaffold).first));
  final HistoryQuery query = (filter: (text: '', kind: SearchKind.all), dates: dates);
  unawaited(router.push<void>('/history/he', extra: query));
  await settle(t);
}

void main() {
  testWidgets('首次历史未返回即退出再进，共用加载结果，不能误报请求失败', (t) async {
    final api = _DelayedHistory()..gate = Completer<void>();
    await start(t, session: api);
    await _open(t);
    await back(t);
    await _open(t);
    api.gate!.complete();
    await settle(t);
    expect(api.pages, [1]);
    expect(find.text('海边散步'), findsOneWidget);
    expect(find.text('重新加载'), findsNothing);
  });

  testWidgets('切换关键词时立即隐藏旧命中，等待防抖完成后只展示最终结果', (t) async {
    await start(t, session: _DelayedHistory());
    await _open(t);
    await t.enterText(find.byType(TextField), '海边');
    await t.pump(const Duration(milliseconds: 240));
    await settle(t);
    expect(find.text('海边散步'), findsOneWidget);
    await t.enterText(find.byType(TextField), '电影');
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('海边散步'), findsNothing);
    await t.pump(const Duration(milliseconds: 200));
    await settle(t);
    expect(find.text('周末看电影'), findsOneWidget);
  });

  testWidgets('跨年范围的同月同日、同一时刻显示完整日期', (t) async {
    await start(t, session: _DelayedHistory(), size: const Size(320, 650), scale: 1.25);
    await _open(t, dates: HistoryDates(DateTime(2023), DateTime(2024)));
    expect(find.textContaining('2023-01-01'), findsOneWidget);
    expect(find.textContaining('2024-01-01'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('翻页失败后重试原页，不清空现有结果或跳过下一页', (t) async {
    final api = _DelayedHistory()..failSecond = true;
    await start(t, session: api);
    await _open(t);
    await tap(t, '加载更早记录');
    expect(find.text('海边散步'), findsOneWidget);
    await tap(t, '重新加载');
    expect(api.pages, [1, 2, 2]);
    expect(find.text('更早的约定'), findsOneWidget);
    expect(find.text('重新加载'), findsNothing);
  });
}
