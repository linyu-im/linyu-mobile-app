import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

class Announcements extends ConsumerStatefulWidget {
  const Announcements(this.id, {super.key});
  final String id;
  @override
  ConsumerState<Announcements> createState() => _AnnouncementsState();
}

class _AnnouncementsState extends ConsumerState<Announcements> {
  final expanded = <int>{};
  bool deleting = false;

  Future<void> removeNotice(Announcement item) async {
    if (deleting || !await confirm(context, '删除这条群公告？', ok: '删除', danger: true)) return;
    if (!mounted || deleting) return;
    if (!ref.read(workspaceProvider).peer(widget.id).notices.contains(item)) {
      context.toast('公告已变更，请重新确认');
      return;
    }
    setState(() => deleting = true);
    await ref
        .read(workspaceProvider.notifier)
        .saveNotice(widget.id, '', false, editing: item.id, delete: true);
    if (mounted) setState(() => deleting = false);
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final p = w.peer(widget.id);
    final c = context.c;
    final canManage = p.admin && !p.removed;
    void edit([Announcement? old]) =>
        Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _Editor(p.id, old)));
    return screen(
      context,
      '群公告',
      RefreshIndicator(
        onRefresh: () => ref.read(workspaceProvider.notifier).loadGroup(widget.id),
        child: contentList(
          physics: const AlwaysScrollableScrollPhysics(),
          emptyState: p.notices.isEmpty ? empty(context, '还没有群公告', art: EmptyArt.message) : null,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(
                children: [
                  Expanded(child: label(p.label, size: 13, color: c.muted)),
                  label('${p.notices.length} 条公告', size: 13, color: c.muted),
                ],
              ),
            ),
            for (final item in p.notices)
              Builder(
                builder: (context) {
                  final author = w.peer(item.author);
                  final time = DateTime.fromMillisecondsSinceEpoch(item.created);
                  final full = expanded.contains(item.id);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: c.panel,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 15, 6, 17),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                avatar(w, author, 38),
                                gap(11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: label(
                                              p.memberLabel(author),
                                              weight: bold,
                                              size: 15,
                                            ),
                                          ),
                                          if (item.pinned) ...[
                                            gap(8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: c.tint,
                                                borderRadius: BorderRadius.circular(5),
                                              ),
                                              child: Row(
                                                children: [
                                                  glyph('pin-fill', size: 12, color: c.link),
                                                  gap(3),
                                                  label('置顶', color: c.link, size: 11),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      gap(4),
                                      label(
                                        '${two(time.month)}/${two(time.day)} ${clock(time)}',
                                        size: 12,
                                        color: c.muted,
                                      ),
                                    ],
                                  ),
                                ),
                                if (canManage) ...[
                                  tool(
                                    context,
                                    'edit',
                                    '编辑公告',
                                    deleting ? null : () => edit(item),
                                    size: 20,
                                    inset: UiSize.pairInset,
                                    color: c.link,
                                  ),
                                  tool(
                                    context,
                                    'trash',
                                    '删除公告',
                                    deleting ? null : () => removeNotice(item),
                                    size: 20,
                                    inset: -UiSize.pairInset,
                                    color: c.muted,
                                  ),
                                ],
                              ],
                            ),
                            gap(12),
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: _NoticeContent(
                                item.text,
                                expanded: full,
                                onToggle: () => setState(() {
                                  if (!expanded.remove(item.id)) expanded.add(item.id);
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
      trailing: canManage ? headerAction(context, '发布', deleting ? null : () => edit()) : null,
    );
  }
}

class _NoticeContent extends StatelessWidget {
  const _NoticeContent(this.text, {required this.expanded, required this.onToggle});

  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final body = DefaultTextStyle.of(
        context,
      ).style.merge(style(UiSize.body, weight: medium, height: 1.52));
      final measure = TextPainter(
        text: TextSpan(text: text, style: body),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 3,
        ellipsis: '…',
      )..layout(maxWidth: constraints.maxWidth);
      final overflow = measure.didExceedMaxLines;
      measure.dispose();
      if (!overflow) return Text(text, style: body);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: body,
            maxLines: expanded ? null : 3,
            overflow: expanded ? null : TextOverflow.ellipsis,
          ),
          hit(
            Padding(
              padding: const EdgeInsets.only(top: 11),
              child: label(
                expanded ? '收起' : '展开全文',
                size: 14,
                color: expanded ? context.c.muted : context.c.link,
              ),
            ),
            onToggle,
          ),
        ],
      );
    },
  );
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.id, this.old);
  final String id;
  final Announcement? old;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late String text = widget.old?.text ?? '';
  late bool pin = widget.old?.pinned ?? false;
  bool saving = false;

  String? conflict(Peer group) {
    if (group.removed || !group.admin) return '你已没有维护群公告的权限';
    if (widget.old != null && !group.notices.contains(widget.old)) {
      return '公告已变更，请返回列表重新查看';
    }
    return null;
  }

  Future<void> save() async {
    if (saving) return;
    final group = ref.read(workspaceProvider).peer(widget.id);
    if (conflict(group) != null) return;
    final pinned = group.notices.where((n) => n.pinned).firstOrNull;
    if (pin && pinned != null && pinned.id != widget.old?.id) {
      if (!await confirm(context, '替换当前置顶公告？', description: '原公告将保留在公告列表中。', ok: '替换')) return;
      if (!mounted) return;
      final latest = ref.read(workspaceProvider).peer(widget.id);
      if (saving || conflict(latest) != null) return;
      if (!latest.notices.contains(pinned)) {
        context.toast('置顶公告已变更，请重新确认');
        return;
      }
    }
    setState(() => saving = true);
    final ok = await ref
        .read(workspaceProvider.notifier)
        .saveNotice(widget.id, text, pin, editing: widget.old?.id);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(workspaceProvider).peer(widget.id);
    final old = widget.old;
    final warning = saving ? null : conflict(group);
    final editable = !saving && warning == null;
    final content = text.trim();
    final changed = old == null || old.text.trim() != content || old.pinned != pin;
    final canSave = editable && changed && content.isNotEmpty && text.characters.length <= 600;
    return PopScope(
      canPop: !saving,
      child: screen(
        context,
        old == null ? '发布公告' : '编辑公告',
        ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            if (warning != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: label(warning, size: 13, color: context.c.muted, lines: null),
              ),
            Container(
              color: context.c.bg,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: TextFormField(
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                initialValue: text,
                autofocus: true,
                readOnly: !editable,
                maxLength: 600,
                minLines: 5,
                maxLines: 10,
                style: style(UiSize.body, color: context.c.ink, height: 1.55),
                decoration: editorDecoration(context, '输入群公告内容'),
                onChanged: (v) => setState(() => text = v),
              ),
            ),
            gap(10),
            section(context, [
              switchTile(context, '置顶公告', pin, editable ? () => setState(() => pin = !pin) : null),
            ]),
          ],
        ),
        trailing: headerAction(
          context,
          old == null ? '发布' : '保存',
          canSave ? save : null,
          busy: saving,
        ),
      ),
    );
  }
}
