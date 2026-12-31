import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/message_summary.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

Future<void> openChat(BuildContext context, WidgetRef ref, String id, {int? message}) async {
  await context.push<void>('/chat/$id', extra: message);
}

Future<void> addMenu(BuildContext context) async {
  final color = context.c;
  final selected = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    barrierColor: color.dark ? color.scrim : const Color(0x141a3554),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (ctx, _, _) => Stack(
      children: [
        Positioned(
          top: MediaQuery.viewPaddingOf(ctx).top + 55,
          right: 15,
          width: (150 * MediaQuery.textScalerOf(ctx).scale(1)).clamp(
            148,
            MediaQuery.sizeOf(ctx).width - 30,
          ),
          child: Material(
            elevation: 8,
            shadowColor: color.dark ? color.shadow : const Color(0x30314a6b),
            surfaceTintColor: color.dark ? Colors.transparent : null,
            color: color.raised,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (icon, text, route) in [
                  ('user-plus', '添加联系人', '/find'),
                  ('Users', '发起群聊', '/select'),
                ]) ...[
                  if (route == '/select') line(context, start: 52, end: 16),
                  InkWell(
                    onTap: () => Navigator.pop(ctx, route),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 54),
                        child: Row(
                          children: [
                            glyph(icon, color: color.sub, size: 22),
                            gap(11),
                            Expanded(child: label(text, weight: medium)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
  if (context.mounted && selected != null) await context.push<void>(selected);
}

List<Widget> topTools(BuildContext context) => [
  tool(context, 'search', '搜索', () => context.push('/search'), inset: UiSize.pairInset),
  tool(context, 'create', '新建', () => addMenu(context), inset: -UiSize.pairInset),
];

class Inbox extends ConsumerStatefulWidget {
  const Inbox({super.key});
  @override
  ConsumerState<Inbox> createState() => _InboxState();
}

class _InboxState extends ConsumerState<Inbox> {
  int tab = 0;
  String? revealed;
  double distance = 0;
  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final c = context.c;
    final items = w.inbox.where((p) => tab == 0 || (tab == 1 ? p.unread > 0 : p.group)).toList();
    return Column(
      children: [
        mainHead(
          context,
          ['消息', '未读', '群聊'],
          selected: tab,
          onSelect: (i) => setState(() {
            tab = i;
            revealed = null;
          }),
          actions: topTools(context),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    child: empty(
                      context,
                      ['还没有会话', '消息都已读完', '还没有群聊'][tab],
                      art: EmptyArt.message,
                      actionLabel: tab == 1
                          ? '查看全部消息'
                          : tab == 2
                          ? '发起群聊'
                          : '添加联系人',
                      onAction: () {
                        if (tab == 1) {
                          setState(() => tab = 0);
                        } else {
                          context.push(tab == 2 ? '/select' : '/find');
                        }
                      },
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, bounds) {
                    final height = (bounds.maxHeight / 8.5).clamp(72.0, 80.0);
                    return NotificationListener<ScrollStartNotification>(
                      onNotification: (n) {
                        if (revealed != null) setState(() => revealed = null);
                        return false;
                      },
                      child: ListView.builder(
                        key: ValueKey(tab),
                        itemCount: items.length,
                        itemBuilder: (ctx, i) {
                          final p = items[i];
                          final showing = revealed == p.id;
                          return GestureDetector(
                            key: ValueKey('thread-${p.id}'),
                            onHorizontalDragStart: (_) => distance = 0,
                            onHorizontalDragUpdate: (d) => distance += d.primaryDelta ?? 0,
                            onHorizontalDragEnd: (d) =>
                                setState(() => revealed = distance < -24 ? p.id : null),
                            child: ClipRect(
                              child: Stack(
                                children: [
                                  if (showing)
                                    Positioned.fill(
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          for (final (text, fill, foreground) in [
                                            (
                                              p.pinned ? '取消置顶' : '置顶',
                                              c.dark ? c.control : c.muted,
                                              c.dark ? c.ink : Colors.white,
                                            ),
                                            (
                                              p.unread == 0 ? (p.muted ? '提醒' : '免打扰') : '已读',
                                              c.primaryFill,
                                              Colors.white,
                                            ),
                                            ('删除', c.destructive, Colors.white),
                                          ])
                                            Material(
                                              color: fill,
                                              child: hit(
                                                SizedBox(
                                                  width: 72,
                                                  child: Center(
                                                    child: label(text, size: 14, color: foreground),
                                                  ),
                                                ),
                                                () => apply(p, text),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  AnimatedSlide(
                                    offset: Offset(showing ? -216 / bounds.maxWidth : 0, 0),
                                    duration: const Duration(milliseconds: 180),
                                    child: Material(
                                      color: p.pinned ? c.pinned : c.bg,
                                      child: hit(
                                        Container(
                                          padding: edge,
                                          constraints: BoxConstraints(minHeight: height),
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              if (i + 1 < items.length)
                                                Positioned(
                                                  bottom: 0,
                                                  right: 0,
                                                  left: 0,
                                                  child: line(context),
                                                ),
                                              Row(
                                                children: [
                                                  avatar(w, p, 46),
                                                  gap(12),
                                                  Expanded(
                                                    child: Column(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            Expanded(
                                                              child: Row(
                                                                children: [
                                                                  Flexible(
                                                                    child: label(
                                                                      p.label,
                                                                      size: UiSize.title,
                                                                      weight: bold,
                                                                    ),
                                                                  ),
                                                                  if (p.pinned || p.muted) ...[
                                                                    gap(7),
                                                                    Transform.rotate(
                                                                      angle: p.pinned ? 0.24 : 0,
                                                                      child: glyph(
                                                                        p.pinned
                                                                            ? 'pin-fill'
                                                                            : 'bell-mute',
                                                                        size: 15,
                                                                        color: p.pinned
                                                                            ? c.accent
                                                                            : c.muted,
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ],
                                                              ),
                                                            ),
                                                            gap(4),
                                                            label(p.time, size: 12, color: c.muted),
                                                          ],
                                                        ),
                                                        gap(6),
                                                        Row(
                                                          children: [
                                                            Expanded(child: summary(context, w, p)),
                                                            if (p.unread > 0) ...[
                                                              gap(6),
                                                              mark(p.muted ? null : p.unread),
                                                            ],
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        () {
                                          if (revealed != null) {
                                            setState(() => revealed = null);
                                          } else {
                                            openChat(context, ref, p.id);
                                          }
                                        },
                                        onLong: () => menu(p),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> menu(Peer p) async {
    final key = await choose(context, p.label, [
      option('pin', p.pinned ? '取消置顶' : '置顶'),
      if (p.unread > 0) option('check', '已读'),
      option('bell-mute', p.muted ? '开启提醒' : '消息免打扰'),
    ]);
    if (mounted && key != null) await apply(p, key);
  }

  Future<void> apply(Peer p, String key) async {
    final ctrl = ref.read(workspaceProvider.notifier);
    setState(() => revealed = null);
    switch (key) {
      case '删除':
        if (await confirm(
              context,
              '移除这个会话？',
              description: '仅从消息列表移除，保留联系人和聊天记录。',
              ok: '移除',
              danger: true,
            ) &&
            mounted) {
          await ctrl.hide(p.id);
        }
      case '置顶':
      case '取消置顶':
        await ctrl.savePeer(p.copyWith(pinned: !p.pinned));
      case '已读':
        await ctrl.readChat(p.id);
      default:
        await ctrl.savePeer(p.copyWith(muted: !p.muted));
    }
  }
}

Widget summary(BuildContext context, Workspace w, Peer p) {
  final m = p.messages.lastOrNull;
  final c = context.c;
  Widget copy(String s) => label(s, size: 14, color: c.muted);
  if (p.draft.isNotEmpty) {
    return Row(
      children: [
        label('草稿  ', size: 14, color: c.draft),
        Expanded(child: copy(p.draft)),
      ],
    );
  }
  if (m == null) return copy('');
  final sender = p.group && !m.mine && m.author != null ? p.memberLabel(w.peer(m.author!)) : '';
  var text = messageSummary(m, workspace: w);
  if (p.mention) text = text.replaceFirst('@${p.memberLabel(w.me)} ', '');
  return LayoutBuilder(
    builder: (context, constraints) => Row(
      children: [
        if (p.mention) label('@我  ', color: c.link, size: 14),
        if (sender.isNotEmpty) ...[
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * (p.mention ? .22 : .32)),
            child: copy(sender),
          ),
          copy('：'),
        ],
        Expanded(child: copy(text)),
      ],
    ),
  );
}
