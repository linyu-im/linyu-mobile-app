import 'package:flutter/material.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/contacts/contacts.dart' show searchField;
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

/// Keep the matching phrase in view even when it's far into a long message.
Widget _highlight(String text, String query, Color normal, Color accent, {bool title = false}) {
  final base = style(title ? 15 : 14, weight: title ? medium : null, color: normal);
  final match = query.isEmpty
      ? null
      : RegExp(RegExp.escape(query), caseSensitive: false).firstMatch(text);
  String excerpt(String s) => s.length > 80 ? s.characters.take(80).toString() : s;
  if (match == null) {
    return Text(excerpt(text), style: base, maxLines: 1, overflow: TextOverflow.ellipsis);
  }
  var before = text.substring(0, match.start);
  if (!title && before.length > 7) before = '…${before.characters.takeLast(6)}';
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: before),
        TextSpan(
          text: match[0],
          style: TextStyle(color: accent, fontWeight: medium),
        ),
        TextSpan(text: excerpt(text.substring(match.end))),
      ],
    ),
    style: base,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

class SearchRow extends StatelessWidget {
  const SearchRow({
    super.key,
    required this.workspace,
    required this.peer,
    required this.query,
    required this.onTap,
    this.name,
    this.subtitle,
    this.time,
    this.count = 1,
  });

  final Workspace workspace;
  final Peer peer;
  final String query;
  final String? name;
  final VoidCallback onTap;
  final String? subtitle;
  final String? time;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return hit(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            avatar(workspace, peer, 40),
            gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _highlight(name ?? peer.label, query, c.ink, c.link, title: true),
                  if (subtitle case final value?) ...[
                    gap(3),
                    _highlight(value.replaceAll('\n', ' '), query, c.muted, c.link),
                  ],
                ],
              ),
            ),
            if (count > 1) ...[
              gap(10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .38),
                child: label('$count 条相关消息', size: 12, color: c.muted),
              ),
              gap(2),
              glyph('right-arrow', size: 14, color: c.muted),
            ] else if (time != null && time!.isNotEmpty) ...[
              gap(8),
              label(time!, size: 12, color: c.muted, lines: 2, align: TextAlign.end),
            ],
          ],
        ),
      ),
      onTap,
    );
  }
}

bool searchableRoom(Peer peer) => !peer.removed && !peer.hidden && peer.session.isNotEmpty;

Future<Peer?> pickSearchRoom(BuildContext context, Workspace workspace) {
  final chats = workspace.inbox.where(searchableRoom).toList();
  var term = '';
  return showModalBottomSheet<Peer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.c.raised,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: FractionallySizedBox(
        heightFactor: .84,
        child: StatefulBuilder(
          builder: (context, refresh) {
            final matches = term.isEmpty
                ? chats
                : chats
                      .where(
                        (p) =>
                            [p.label, p.name, p.handle].any((v) => v.toLowerCase().contains(term)),
                      )
                      .toList();
            return Column(
              children: [
                label('选择会话', weight: bold, size: UiSize.title),
                gap(8),
                searchField(
                  context,
                  '搜索联系人或群聊',
                  (v) => refresh(() => term = v.trim().toLowerCase()),
                ),
                Expanded(
                  child: matches.isEmpty
                      ? Center(child: label('没有找到相关会话', color: context.c.muted))
                      : ListView.builder(
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: matches.length,
                          itemBuilder: (_, index) => SearchRow(
                            workspace: workspace,
                            peer: matches[index],
                            query: term,
                            onTap: () => Navigator.pop(ctx, matches[index]),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class RecentChats extends StatelessWidget {
  const RecentChats({super.key, required this.workspace, required this.onOpen, this.onChoose});
  final Workspace workspace;
  final ValueChanged<Peer> onOpen;
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final slots = (width / MediaQuery.textScalerOf(context).scale(68)).floor().clamp(3, 5);
    final recent = <Peer>[];
    for (final peer in workspace.threads) {
      if (peer.removed || peer.hidden || peer.messages.isEmpty) continue;
      final at = recent.indexWhere((p) => p.messages.last.id < peer.messages.last.id);
      if (at < 0 && recent.length == slots) continue;
      recent.insert(at < 0 ? recent.length : at, peer);
      if (recent.length > slots) recent.removeLast();
    }
    if (recent.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: edge,
            child: Row(
              children: [
                Expanded(
                  child: label('最近聊天', weight: medium, size: 14, color: context.c.sub),
                ),
                if (onChoose != null)
                  hit(
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: label('按会话查找', size: 13, color: context.c.link),
                    ),
                    onChoose!,
                  ),
              ],
            ),
          ),
          gap(4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                for (final p in recent)
                  Expanded(
                    child: hit(
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                        child: Column(
                          children: [
                            avatar(workspace, p, 44),
                            gap(7),
                            label(p.label, size: 13, color: context.c.sub),
                          ],
                        ),
                      ),
                      () => onOpen(p),
                    ),
                  ),
                if (recent.length < slots) Spacer(flex: slots - recent.length),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
