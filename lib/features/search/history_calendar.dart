import 'package:flutter/material.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/search/chat_search.dart';
import 'package:linyu/ui/components.dart';

Future<HistoryDates?> pickHistoryDates(
  BuildContext context,
  Iterable<Peer> rooms,
  HistoryDates? selected,
) {
  // Dots represent local history only. Older unmarked days remain selectable.
  final days = <String>{
    for (final p in rooms)
      if (!p.removed && !(p.hidden && p.guest))
        for (final m in p.messages) m.day,
  };
  return showModalBottomSheet<HistoryDates>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _HistoryCalendar(days: days, selected: selected),
  );
}

class _HistoryCalendar extends StatefulWidget {
  const _HistoryCalendar({required this.days, required this.selected});
  final Set<String> days;
  final HistoryDates? selected;

  @override
  State<_HistoryCalendar> createState() => _CalendarState();
}

class _CalendarState extends State<_HistoryCalendar> {
  static final _origin = DateTime(1970);
  final today = HistoryDates.today;
  late DateTime? from = widget.selected?.start;
  late DateTime? to = widget.selected?.end;
  late bool range = widget.selected?.single == false;
  late int index = _index(from ?? today);
  late final pages = PageController(initialPage: index);
  bool years = false;
  int _index(DateTime day) => DateUtils.monthDelta(_origin, day);
  DateTime get month => DateUtils.addMonthsToMonthDate(_origin, index);

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void _move(int target) {
    if (target < 0 || target > _index(today)) return;
    if ((target - index).abs() > 1 || MediaQuery.disableAnimationsOf(context)) {
      pages.jumpToPage(target);
    } else {
      pages.animateToPage(
        target,
        duration: const Duration(milliseconds: 210),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _choose(DateTime day) {
    setState(() {
      if (!range || from == null || to != null) {
        from = day;
        to = range ? null : day;
      } else if (day.isBefore(from!)) {
        to = from;
        from = day;
      } else {
        to = day;
      }
    });
  }

  Widget _day(DateTime day) {
    final c = context.c;
    final marked = widget.days.contains(HistoryDates.key(day));
    final future = day.isAfter(today);
    final selected = day == from || day == to;
    final inside =
        range &&
        from != null &&
        to != null &&
        !day.isBefore(from!) &&
        !day.isAfter(to!) &&
        from != to;
    final color = selected
        ? Colors.white
        : future
        ? c.muted.withValues(alpha: .34)
        : day == today
        ? c.link
        : c.ink;
    final diameter = (MediaQuery.textScalerOf(context).scale(15) + 20).clamp(35.0, 42.0);
    return Semantics(
      selected: selected,
      enabled: !future,
      label: '${day.year}年${day.month}月${day.day}日${marked ? "，有聊天记录" : ""}',
      child: hit(
        Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            if (inside)
              Align(
                alignment: day == from ? Alignment.centerRight : Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: selected ? .5 : 1,
                  child: Container(height: diameter, color: c.tint),
                ),
              ),
            Center(
              child: Container(
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? c.primaryFill : null,
                  border: !selected && day == today ? Border.all(color: c.link) : null,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    ExcludeSemantics(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: label(
                          '${day.day}',
                          size: 15,
                          weight: selected || day == today ? bold : medium,
                          color: color,
                        ),
                      ),
                    ),
                    if (marked && !future)
                      Positioned(bottom: 3, child: _dot(selected ? Colors.white : c.accent)),
                  ],
                ),
              ),
            ),
          ],
        ),
        future ? null : () => _choose(day),
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 4,
    height: 4,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  Widget _grid(int page) {
    final current = DateUtils.addMonthsToMonthDate(_origin, page);
    final count = DateUtils.getDaysInMonth(current.year, current.month);
    final start = current.weekday - 1;
    return Column(
      children: [
        for (var row = 0; row * 7 < start + count; row++)
          Expanded(
            child: Row(
              children: [
                for (var i = row * 7; i < row * 7 + 7; i++)
                  Expanded(
                    child: i < start || i >= start + count
                        ? const SizedBox.shrink()
                        : _day(DateTime(current.year, current.month, i - start + 1)),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ready = from != null && to != null;
    final height = (MediaQuery.sizeOf(context).width / 7 * .8).clamp(42.0, 48.0) * 6;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(17, 0, 17, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: label('按日期查找', weight: bold, size: 18)),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.onRaisedControl,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      for (final multi in [false, true])
                        Semantics(
                          selected: multi == range,
                          child: hit(
                            Container(
                              margin: const EdgeInsets.all(3),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: multi == range ? c.raised : null,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: label(
                                multi ? '范围' : '单日',
                                size: 13,
                                color: multi == range ? c.link : c.muted,
                                weight: medium,
                              ),
                            ),
                            () => setState(() {
                              if (range == multi) return;
                              range = multi;
                              if (range) from = null;
                              to = range ? null : from;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            gap(10),
            Row(
              children: [
                Expanded(
                  child: hit(
                    SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          Flexible(
                            child: label('${month.year}年${month.month}月', size: 16, weight: bold),
                          ),
                          gap(4),
                          RotatedBox(
                            quarterTurns: years ? 3 : 1,
                            child: glyph('right-arrow', size: 14, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    () => setState(() => years = !years),
                    hint: '选择年份',
                  ),
                ),
                if (!years) ...[
                  TextButton(
                    onPressed: () {
                      _move(_index(today));
                      _choose(today);
                    },
                    child: label('今天', size: 14, color: c.link),
                  ),
                  tool(
                    context,
                    'left-arrow',
                    '上个月',
                    index > 0 ? () => _move(index - 1) : null,
                    size: 19,
                  ),
                  tool(
                    context,
                    'right-arrow',
                    '下个月',
                    index < _index(today) ? () => _move(index + 1) : null,
                    size: 19,
                    color: index == _index(today) ? c.muted.withValues(alpha: .3) : c.ink,
                  ),
                ],
              ],
            ),
            if (!years)
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    for (final weekday in '一二三四五六日'.split(''))
                      Expanded(
                        child: Center(child: label(weekday, color: c.muted, size: 12)),
                      ),
                  ],
                ),
              ),
            SizedBox(
              // Keep the controller attached when the weekday row reappears.
              key: const ValueKey('history-month'),
              height: years ? height + 30 : height,
              child: Stack(
                children: [
                  Offstage(
                    offstage: years,
                    child: PageView.builder(
                      controller: pages,
                      itemCount: _index(today) + 1,
                      onPageChanged: (page) => setState(() => index = page),
                      itemBuilder: (_, page) => _grid(page),
                    ),
                  ),
                  if (years)
                    YearPicker(
                      firstDate: _origin,
                      lastDate: today,
                      selectedDate: month,
                      onChanged: (date) {
                        final target = DateTime(date.year, month.month);
                        setState(() => years = false);
                        _move(_index(target.isAfter(today) ? today : target));
                      },
                    ),
                ],
              ),
            ),
            gap(5),
            Row(
              children: [
                gap(5),
                _dot(c.accent),
                gap(6),
                Expanded(child: label('已同步的消息', size: 12, color: c.muted)),
                if (range && !ready)
                  label(from == null ? '请选择开始日期' : '请选择结束日期', size: 12, color: c.link),
              ],
            ),
            gap(16),
            SizedBox(
              width: double.infinity,
              child: pill(
                context,
                '查看消息',
                ready && !years ? () => Navigator.pop(context, HistoryDates(from!, to!)) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
