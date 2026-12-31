import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/inbox.dart';
import 'package:linyu/features/search/chat_search.dart';
import 'package:linyu/features/search/history_calendar.dart';
import 'package:linyu/features/search/search_rows.dart';
import 'package:linyu/ui/components.dart';

// Explicit searches only, held in memory for this sign-in.
final _recentProvider = NotifierProvider<_RecentSearches, List<String>>(_RecentSearches.new);

// A history page can be popped and reopened before its request completes.
// Share the in-flight request within this sign-in, never its cached result.
final _roomLoads = Provider((ref) {
  ref.watch(sessionProvider);
  return <String, Future<bool>>{};
});

class _RecentSearches extends Notifier<List<String>> {
  @override
  List<String> build() {
    ref.watch(sessionProvider);
    return const [];
  }

  void remember(String term) {
    if (term.isEmpty || term.length > 64) return;
    state = [term, ...state.where((s) => s != term).take(5)];
  }

  void clear() => state = const [];
}

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.id, this.history = false, this.initial});
  final String? id;
  final bool history;
  final HistoryQuery? initial;
  @override
  ConsumerState<SearchPage> createState() => _SearchState();
}

class _SearchState extends ConsumerState<SearchPage> {
  static const _pageSize = 20;
  static const _previewSize = 3;
  late final _text = TextEditingController(text: widget.initial?.filter.text);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late SearchKind _kind = widget.initial?.filter.kind ?? SearchKind.all;
  late HistoryDates? _dates = widget.initial?.dates;
  final _expanded = <String>{};
  Timer? _debounce;
  int _revision = 0;
  int _limit = _pageSize;
  bool _loading = false;
  bool _failed = false;
  SearchResults? _results;
  String get _term => _text.text.trim();
  bool get _idle => widget.id == null && _term.isEmpty && _kind == SearchKind.all && _dates == null;
  HistoryQuery get _filter => (filter: (text: _term, kind: _kind), dates: _dates);
  bool get _hasMore =>
      widget.id != null &&
      (_dates == null
          ? _ctrl.hasEarlier(widget.id!)
          : _ctrl.mayHaveMoreOn(widget.id!, _dates!.first));
  WorkspaceController get _ctrl => ref.read(workspaceProvider.notifier);

  @override
  void initState() {
    super.initState();
    if (!_idle) unawaited(_search());
    if (widget.id != null && (!_ctrl.hasHistory(widget.id!) || (_dates != null && _hasMore))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadRoom(earlier: _ctrl.hasHistory(widget.id!)));
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadRoom({bool earlier = false}) async {
    if (_loading || widget.id == null) return;
    setState(() => _loading = true);
    final room = widget.id!;
    var ok = true;
    // Only walk this room. Bound each batch so a distant date cannot cause
    // an unbounded history download, and let the user continue from there.
    for (var step = 0; step < 4; step++) {
      final page = _ctrl.historyPage(room);
      final peer = _ctrl.current.peer(room);
      if (!searchableRoom(peer) || (earlier && !_hasMore)) break;
      final loads = ref.read(_roomLoads);
      ok = await loads.putIfAbsent(peer.session, () {
        return _ctrl.syncSearch(room, more: earlier).whenComplete(() {
          loads.remove(peer.session);
        });
      });
      if (!mounted) return;
      if (!ok ||
          _dates == null ||
          !_hasMore ||
          _ctrl.historyPage(room) <= page ||
          _ctrl.current.peer(room).session != peer.session ||
          ModalRoute.of(context)?.isCurrent != true) {
        break;
      }
      earlier = true;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !ok;
    });
  }

  void _change({bool typing = false}) {
    _debounce?.cancel();
    _revision++;
    _expanded.clear();
    _limit = _pageSize;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    // Never leave stale hits under a different keyword during debounce.
    setState(() => _results = null);
    if (_idle) return;
    if (typing && _term.isNotEmpty) {
      _debounce = Timer(const Duration(milliseconds: 200), _search);
    } else {
      unawaited(_search());
    }
  }

  Future<void> _search() async {
    if (_idle) return;
    final revision = ++_revision;
    final query = _filter;
    final w = ref.read(workspaceProvider);
    bool cancelled() => !mounted || revision != _revision;
    final results = await searchChats(
      widget.id == null ? w.threads : [w.peer(widget.id!)],
      query.filter,
      dates: query.dates,
      room: widget.id,
      history: widget.history,
      limit: _limit,
      cancelled: cancelled,
    );
    if (cancelled() || results == null) return;
    setState(() => _results = results);
  }

  void _remember() {
    _focus.unfocus();
    if (widget.id == null) ref.read(_recentProvider.notifier).remember(_term);
  }

  void _openRoom(Peer p) {
    _remember();
    context.push('/history/${p.id}', extra: _filter);
  }

  Future<void> _chooseRoom(Workspace w) async {
    _focus.unfocus();
    final peer = await pickSearchRoom(context, w);
    if (mounted && peer != null) _openRoom(peer);
  }

  void _openMessage(Peer p, Message m) {
    _remember();
    unawaited(openChat(context, ref, p.id, message: m.id));
  }

  Widget _field() {
    final c = context.c;
    final history = widget.history;
    return Padding(
      padding: EdgeInsets.fromLTRB(history ? 16 : 5, 6, 16, 5),
      child: Row(
        children: [
          if (!history) tool(context, 'left-arrow', '返回', () => context.pop()),
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: widget.initial == null && !history,
              textInputAction: TextInputAction.search,
              onTapOutside: (_) => _focus.unfocus(),
              onChanged: (_) => _change(typing: true),
              onSubmitted: (_) {
                _remember();
                _change();
              },
              style: style(15, color: c.ink),
              decoration: InputDecoration(
                hintText: history ? '搜索聊天记录' : '搜索联系人、群聊或聊天记录',
                hintStyle: style(14, color: c.muted),
                hintMaxLines: 1,
                isDense: true,
                filled: true,
                fillColor: c.control,
                contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                prefixIconConstraints: const BoxConstraints.tightFor(width: 40, height: 44),
                prefixIcon: Center(child: glyph('search', size: 20, color: c.muted)),
                suffixIconConstraints: const BoxConstraints.tightFor(width: 44, height: 44),
                suffixIcon: _text.text.isEmpty
                    ? null
                    : tool(
                        context,
                        'close',
                        '清空搜索',
                        () {
                          _text.clear();
                          _change();
                          _focus.requestFocus();
                        },
                        size: 18,
                        color: c.muted,
                      ),
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _setDates(HistoryDates? dates) {
    _focus.unfocus();
    _dates = dates;
    _change();
    if (dates != null && (_hasMore || (widget.id != null && !_ctrl.hasHistory(widget.id!)))) {
      unawaited(_loadRoom(earlier: _ctrl.hasHistory(widget.id!)));
    }
  }

  Future<void> _calendar(Workspace w) async {
    _focus.unfocus();
    final rooms = widget.id == null ? w.threads : [w.peer(widget.id!)];
    final result = await pickHistoryDates(context, rooms, _dates);
    if (mounted && result != null) _setDates(result);
  }

  Widget _dateRow(Workspace w) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
      child: Container(
        padding: const EdgeInsets.only(left: 12, right: 2),
        decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Expanded(
              child: hit(
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      glyph('calendar', size: 17, color: c.link),
                      gap(8),
                      Expanded(
                        child: label(
                          _dates!.label,
                          size: 13,
                          color: c.link,
                          weight: medium,
                          lines: 2,
                        ),
                      ),
                    ],
                  ),
                ),
                () => _calendar(w),
              ),
            ),
            tool(context, 'close', '清除日期', () => _setDates(null), size: 17, color: c.link),
          ],
        ),
      ),
    );
  }

  Widget _filters(Workspace w) {
    final c = context.c;
    return Row(
      children: [
        for (final kind in SearchKind.values)
          Expanded(
            child: Semantics(
              selected: kind == _kind,
              child: hit(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    gap(11),
                    label(
                      kind.label,
                      weight: kind == _kind ? FontWeight.w700 : FontWeight.w400,
                      color: kind == _kind ? c.link : c.muted,
                    ),
                    gap(7),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      height: 2.5,
                      width: 17,
                      decoration: BoxDecoration(
                        color: kind == _kind ? c.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    gap(7),
                  ],
                ),
                () {
                  _focus.unfocus();
                  if (_kind == kind) return;
                  _kind = kind;
                  _change();
                },
              ),
            ),
          ),
        Container(width: 1, height: 14, color: c.line),
        Expanded(
          child: Semantics(
            selected: _dates != null,
            child: hit(
              SizedBox(
                height: 44,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: label(
                        '日期',
                        weight: _dates == null ? FontWeight.w400 : bold,
                        color: _dates == null ? c.muted : c.link,
                      ),
                    ),
                    gap(3),
                    RotatedBox(
                      quarterTurns: 1,
                      child: glyph(
                        'right-arrow',
                        size: 13,
                        color: _dates == null ? c.muted : c.link,
                      ),
                    ),
                  ],
                ),
              ),
              () => _calendar(w),
            ),
          ),
        ),
      ],
    );
  }

  Widget _suggestions(Workspace w) {
    final c = context.c;
    final recent = ref.watch(_recentProvider);
    final choose = w.threads.any(searchableRoom) ? () => _chooseRoom(w) : null;
    final hasChats = w.threads.any((p) => !p.removed && !p.hidden && p.messages.isNotEmpty);
    if (recent.isEmpty && !hasChats) {
      return contentList(
        emptyState: empty(
          context,
          widget.history ? '搜索聊天记录' : '搜索联系人、群聊或消息',
          art: EmptyArt.search,
          description: '输入关键词，或按上方类型查找',
          actionLabel: '按会话查找',
          onAction: choose,
        ),
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (recent.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: label('最近搜索', size: 14, weight: medium, color: c.sub),
                    ),
                    tool(
                      context,
                      'trash',
                      '清空最近搜索',
                      ref.read(_recentProvider.notifier).clear,
                      color: c.muted,
                      size: 18,
                      inset: -10,
                    ),
                  ],
                ),
                Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  children: [
                    for (final term in recent)
                      hit(
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: label(term, size: 14, color: c.sub),
                        ),
                        () {
                          _text.value = TextEditingValue(
                            text: term,
                            selection: TextSelection.collapsed(offset: term.length),
                          );
                          _focus.unfocus();
                          _change();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        RecentChats(
          workspace: w,
          onChoose: choose,
          onOpen: (peer) {
            if (widget.history) {
              _openRoom(peer);
            } else {
              _focus.unfocus();
              unawaited(openChat(context, ref, peer.id));
            }
          },
        ),
      ],
    );
  }

  Widget _more({required bool local}) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 14),
      child: Center(
        child: TextButton(
          onPressed: _loading
              ? null
              : () {
                  if (local) {
                    _limit += _pageSize;
                    unawaited(_search());
                  } else {
                    unawaited(_loadRoom(earlier: _ctrl.hasEarlier(widget.id!)));
                  }
                },
          child: Text(
            _loading
                ? '加载中…'
                : _failed && !local
                ? '重新加载'
                : _dates != null && !local
                ? '继续查找更早记录'
                : '加载更早记录',
          ),
        ),
      ),
    );
  }

  List<Widget> _section(String title, int count, IndexedWidgetBuilder builder) {
    if (count == 0) return const [];
    final c = context.c;
    final expanded = _expanded.contains(title);
    final showMore = count > _previewSize && widget.id == null;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: edge,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: label(title, size: 14, weight: medium, color: c.muted),
                ),
                if (showMore)
                  hit(
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: label(expanded ? '收起' : '查看全部 $count', size: 13, color: c.link),
                    ),
                    () => setState(() => expanded ? _expanded.remove(title) : _expanded.add(title)),
                  ),
              ],
            ),
          ),
        ),
      ),
      SliverList.builder(
        itemCount: showMore && !expanded ? _previewSize : count,
        itemBuilder: builder,
      ),
    ];
  }

  Widget _resultList(Workspace w, SearchResults results) {
    final scope = widget.id;
    final term = _term;
    String timeOf(Message message) {
      final dates = _dates;
      if (dates == null || message.clock.isEmpty) return message.sentAt;
      if (dates.single) return message.clock;
      if (dates.start.year != dates.end.year) return '${message.day}\n${message.clock}';
      return '${message.day.substring(5)} ${message.clock}';
    }

    final choose = scope == null && w.threads.any(searchableRoom) ? () => _chooseRoom(w) : null;
    final local = results.hasNext;
    final more = scope != null && (local || _loading || _failed || _hasMore);
    final c = context.c;
    Widget person(Peer p) {
      final query = term.toLowerCase();
      final details = p.label.toLowerCase().contains(query)
          ? null
          : p.name.toLowerCase().contains(query)
          ? '昵称 ${p.name}'
          : '${p.group ? '群号' : '林语号'} ${p.handle}';
      return SearchRow(
        workspace: w,
        peer: p,
        query: term,
        subtitle: details,
        onTap: () {
          _remember();
          context.push('/person/${p.id}');
        },
      );
    }

    return CustomScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        ..._section('联系人', results.contacts.length, (_, i) => person(results.contacts[i])),
        ..._section('群聊', results.groups.length, (_, i) => person(results.groups[i])),
        ..._section('聊天记录', results.conversations.length, (_, i) {
          final hit = results.conversations[i];
          final message = hit.latest.message;
          return SearchRow(
            workspace: w,
            peer: hit.peer,
            query: term,
            subtitle: hit.latest.preview,
            time: timeOf(message),
            count: hit.count,
            onTap: () => hit.count == 1 ? _openMessage(hit.peer, message) : _openRoom(hit.peer),
          );
        }),
        if (scope != null)
          ..._section(
            _dates != null
                ? '聊天记录'
                : term.isEmpty
                ? '最近消息'
                : '匹配的消息',
            results.messages.length,
            (_, i) {
              final hit = results.messages[i];
              final m = hit.message;
              final room = w.peer(scope);
              final sender = m.mine
                  ? w.me
                  : room.group
                  ? w.peer(m.author ?? '')
                  : room;
              return SearchRow(
                workspace: w,
                peer: sender,
                name: room.group ? room.memberLabel(sender) : sender.label,
                query: term,
                subtitle: hit.preview,
                time: timeOf(m),
                onTap: () => _openMessage(room, m),
              );
            },
          ),
        if (results.empty && !_loading)
          SliverToBoxAdapter(
            child: empty(
              context,
              _failed
                  ? '暂时无法加载记录'
                  : term.isEmpty
                  ? _dates == null
                        ? '暂无相关记录'
                        : more
                        ? '已加载的记录中暂无匹配'
                        : '所选日期暂无相关记录'
                  : '没有找到相关结果',
              art: EmptyArt.search,
              actionLabel: '按会话查找',
              onAction: choose,
              description: scope == null
                  ? '仅搜索本机已同步的消息'
                  : more
                  ? null
                  : '换个关键词或类型试试',
            ),
          ),
        if (scope == null && !results.empty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  label('仅搜索本机已同步的消息', size: 12, color: c.muted),
                  if (choose != null) TextButton(onPressed: choose, child: const Text('按会话查找')),
                ],
              ),
            ),
          ),
        if (more) SliverToBoxAdapter(child: _more(local: local)),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    ref.listen(workspaceProvider, (_, next) {
      if (!_idle && _debounce?.isActive != true) unawaited(_search());
    });
    final results = _results;
    final body = Column(
      children: [
        _field(),
        _filters(w),
        if (_dates != null) _dateRow(w),
        line(context, start: 16, end: 16),
        Expanded(
          child: _idle
              ? _suggestions(w)
              : results == null
              ? const SizedBox.expand()
              : _resultList(w, results),
        ),
      ],
    );
    if (widget.history) {
      return screen(
        context,
        widget.id == null ? '查找聊天记录' : w.peer(widget.id!).label,
        body,
        plain: true,
      );
    }
    return Scaffold(
      backgroundColor: context.c.bg,
      body: SafeArea(child: body),
    );
  }
}
