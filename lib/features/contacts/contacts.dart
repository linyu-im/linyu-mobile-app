import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/forward_preview.dart';
import 'package:linyu/features/chats/inbox.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

// The two chat bubbles have a cutout and three dots in the original tile
// color. A single color filter would fill the cutout as well.
class _GroupEntryColors extends ColorMapper {
  const _GroupEntryColors();
  static const background = Color(0xff193633);
  @override
  Color substitute(String? id, String elementName, String attributeName, Color color) =>
      (color.toARGB32() & 0xffffff) == 0x12a78e
      ? background.withValues(alpha: color.a)
      : const Color(0xff6ed3bd).withValues(alpha: color.a);
}

class Contacts extends ConsumerStatefulWidget {
  const Contacts({super.key});
  @override
  ConsumerState<Contacts> createState() => _ContactsState();
}

class _ContactsState extends ConsumerState<Contacts> {
  final open = {2};
  final keys = <String, GlobalKey>{};
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final groups = w.active.where((p) => p.group).toList();
    final letters = w.friends.map((p) => p.letter).toSet().toList();
    final c = context.c;
    Widget row(Peer p) => contact(context, w, p, () => context.push('/person/${p.id}'));
    Widget fold(int i, String name, int count) => hit(
      Container(
        constraints: const BoxConstraints(minHeight: UiSize.rowHeight),
        padding: edge,
        child: Row(
          children: [
            glyph(
              open.contains(i) ? 'CaretDown' : 'right-arrow',
              size: 16,
              color: open.contains(i) ? c.accent : c.muted,
            ),
            gap(8),
            label(name, weight: bold),
            gap(8),
            label('$count', size: 14, color: c.muted),
          ],
        ),
      ),
      () => setState(() {
        if (!open.remove(i)) open.add(i);
      }),
    );
    Widget shortcut(bool friend) => hit(
      Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: edge,
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.dark
                    ? (friend ? c.tint : _GroupEntryColors.background)
                    : Color(friend ? 0xff3288f7 : 0xff12a78e),
                boxShadow: c.dark
                    ? null
                    : [BoxShadow(color: c.shadow, offset: const Offset(0, 2), blurRadius: 6)],
                borderRadius: BorderRadius.circular(10),
              ),
              child: friend
                  ? glyph('friend-entry', size: 27, color: c.dark ? c.link : null)
                  : glyph(
                      'group-entry',
                      size: 26,
                      colorMapper: c.dark ? const _GroupEntryColors() : null,
                    ),
            ),
            gap(12),
            Expanded(child: label(friend ? '新的好友' : '群聊通知', weight: medium)),
            if (friend ? w.waiting > 0 : w.groupBadge)
              Center(child: mark(friend ? w.waiting : null)),
            gap(10),
            glyph('right-arrow', color: c.muted, size: 16),
          ],
        ),
      ),
      () {
        final ctrl = ref.read(workspaceProvider.notifier);
        ctrl.run(
          'viewRequests',
          () => ctrl.refreshRequests(opened: friend ? 'requests' : 'notices'),
        );
        context.push(friend ? '/requests' : '/notices');
      },
    );
    return Column(
      children: [
        mainHead(context, ['联系人'], actions: topTools(context)),
        Expanded(
          child: Stack(
            children: [
              SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    gap(3),
                    shortcut(true),
                    line(context, start: 62, end: 16),
                    shortcut(false),
                    gap(4),
                    if (c.dark)
                      SizedBox(height: 9, child: Center(child: line(context, start: 16, end: 16)))
                    else
                      Container(height: 9, color: c.page),
                    fold(0, '我的企业', w.enterprises.length),
                    if (open.contains(0))
                      for (final org in w.enterprises)
                        ListTile(title: label(titleOf(org), weight: medium)),
                    if (open.contains(0) && w.enterprises.isEmpty) empty(context, '暂未加入企业'),
                    line(context, start: c.dark ? 16 : 0, end: c.dark ? 16 : 0),
                    fold(1, '我的群聊', groups.length),
                    if (open.contains(1)) ...groups.map(row),
                    line(context, start: c.dark ? 16 : 0, end: c.dark ? 16 : 0),
                    fold(2, '我的好友', w.friends.length),
                    if (open.contains(2))
                      for (final letter in letters) ...[
                        Container(
                          key: keys.putIfAbsent(letter, GlobalKey.new),
                          padding: edge,
                          height: 23,
                          alignment: Alignment.centerLeft,
                          color: c.inset,
                          child: label(letter, size: 12, color: c.icon, weight: bold),
                        ),
                        ...w.friends.where((p) => p.letter == letter).map(row),
                      ],
                    gap(36),
                  ],
                ),
              ),
              if (open.contains(2))
                Align(
                  alignment: Alignment.centerRight,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final s in ['↑', ...letters])
                          hit(
                            SizedBox.square(
                              dimension: 32,
                              child: Center(
                                child: label(s, size: 12, color: c.link, weight: bold),
                              ),
                            ),
                            () {
                              final target = keys[s]?.currentContext;
                              if (target != null) {
                                Scrollable.ensureVisible(
                                  target,
                                  duration: const Duration(milliseconds: 175),
                                );
                              } else {
                                scroll.jumpTo(0);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

bool applied(Workspace w, String id) => w.applications.any(
  (item) => item['peerId'] == id && item['userId'] == w.me.accountKey && item['status'] == 'wait',
);

class Requests extends ConsumerStatefulWidget {
  const Requests({super.key, required this.mode});
  final String mode;
  @override
  ConsumerState<Requests> createState() => _RequestsState();
}

class _RequestsState extends ConsumerState<Requests> {
  final pending = <String, String>{};

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final friend = widget.mode == 'requests';
    final requests = w.applications.where((item) => (item['type'] == 'friend') == friend).toList();
    final count = requests.length + (friend ? 0 : w.events.length);
    Widget row(Json item) {
      final outgoing = item['userId'] == ctrl.api.userId;
      final id = field(item, outgoing ? 'peerId' : 'userId');
      final contact = w.peer(id);
      final supplied = field(item, outgoing ? 'peerName' : 'userName');
      final name = !contact.removed && contact.name != id
          ? contact.label
          : supplied.isNotEmpty
          ? supplied
          : friend
          ? '林语用户'
          : '群聊';
      final subtitle = friend
          ? field(item, 'describe')
          : outgoing
          ? '申请加入群聊'
          : '申请加入「${field(item, 'peerName')}」';
      final key = field(item, 'id');
      final status = switch (item['status']) {
        'cancel' => '已撤回',
        'agree' => '已同意',
        'reject' => '已拒绝',
        'wait' when key.isNotEmpty => null,
        _ => '已失效',
      };
      final action = pending[key];
      final accept = friend ? 'agree/friend' : 'agree/group';
      Future<void> decide(String value) async {
        if (pending.containsKey(key)) return;
        setState(() => pending[key] = value);
        try {
          await ctrl.decide(item, value);
        } finally {
          if (mounted) setState(() => pending.remove(key));
        }
      }

      return panel(
        context,
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  if (contact.removed || contact.name == id)
                    CircleAvatar(
                      backgroundColor: context.c.tint,
                      child: Text(name.characters.firstOrNull ?? '林'),
                    )
                  else
                    avatar(w, contact, 40),
                  gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label(name, weight: bold),
                        gap(4),
                        label(subtitle, size: 13, color: context.c.muted, lines: null),
                      ],
                    ),
                  ),
                  if (status != null || outgoing) gap(8),
                  if (status != null)
                    label(status, size: 13, color: context.c.muted)
                  else if (outgoing)
                    compactAction(
                      context,
                      '撤回',
                      action == null ? () => decide('cancel') : null,
                      tone: PillTone.neutral,
                      busy: action == 'cancel',
                    ),
                ],
              ),
              if (status == null && !outgoing) ...[
                gap(4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      compactAction(
                        context,
                        '拒绝',
                        action == null ? () => decide('reject') : null,
                        tone: PillTone.neutral,
                        busy: action == 'reject',
                      ),
                      compactAction(
                        context,
                        '同意',
                        action == null ? () => decide(accept) : null,
                        busy: action == accept,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    Widget event(Json item) {
      final extra = item['extra'] as Json? ?? {};
      final id = field(extra, 'groupId');
      final p = w.peer(id);
      return panel(
        context,
        ListTile(
          title: label(p.removed ? '群聊通知' : p.label, weight: bold),
          subtitle: label(
            const {'remove': '你已被移出群聊', 'dissolve': '群聊已解散', 'leave': '成员退出了群聊'}[extra['status']] ??
                '群成员发生变动',
            size: 13,
            color: context.c.muted,
          ),
          trailing: label(
            field(item, 'createdAt').split(' ').first,
            size: 12,
            color: context.c.muted,
          ),
        ),
      );
    }

    return screen(
      context,
      friend ? '新的好友' : '群聊通知',
      RefreshIndicator(
        onRefresh: () => ctrl.run('viewRequests', () => ctrl.refreshRequests(opened: widget.mode)),
        child: count == 0
            ? contentList(
                physics: const AlwaysScrollableScrollPhysics(),
                emptyState: empty(context, friend ? '还没有好友申请' : '还没有群聊通知', art: EmptyArt.message),
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 10),
                itemCount: count,
                separatorBuilder: (_, _) => gap(10),
                itemBuilder: (_, i) =>
                    i < requests.length ? row(requests[i]) : event(w.events[i - requests.length]),
              ),
      ),
      trailing: friend ? tool(context, 'user-plus', '添加联系人', () => context.push('/find')) : null,
    );
  }
}

class PersonPicker extends ConsumerStatefulWidget {
  const PersonPicker({super.key, this.mode = 'select', this.id, this.message, this.sourceSession});
  final String mode;
  final String? id;
  final Message? message;
  final String? sourceSession;
  @override
  ConsumerState<PersonPicker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<PersonPicker> {
  bool previewOpen = false;
  bool submitting = false;
  String query = '';
  final selected = <String>{};
  List<Peer> results = [];
  bool pending = false;
  String? searchError;
  int generation = 0;
  Timer? delay;
  @override
  void dispose() {
    delay?.cancel();
    super.dispose();
  }

  void search(String v) {
    delay?.cancel();
    final request = ++generation;
    setState(() {
      query = v;
      results = [];
      searchError = null;
      pending = widget.mode == 'find' && v.trim().isNotEmpty;
    });
    if (!pending) return;
    delay = Timer(const Duration(milliseconds: 350), () async {
      final ctrl = ref.read(workspaceProvider.notifier);
      try {
        final found = await ctrl.search(v);
        if (mounted && request == generation) {
          setState(() {
            results = found;
            pending = false;
          });
        }
      } on Object catch (e) {
        if (mounted && request == generation) {
          setState(() {
            searchError = problem(e);
            pending = false;
          });
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final group = w.peer(widget.id ?? '');
    final find = widget.mode == 'find',
        share = widget.message != null,
        remove = widget.mode == 'remove';
    final members = group.members ?? [];
    final removable = remove ? group.removableMemberIds : const <String>{};
    final items = find
        ? results
        : share
        ? w.active
        : remove
        ? removable.map(w.peer).toList()
        : w.friends.where((p) => !members.contains(p.id)).toList();
    final picked = items.map((p) => p.id).where(selected.contains).toList();
    final visible = find
        ? items
        : items
              .where(
                (p) => (p.handle + p.label + (remove ? group.memberLabel(p) : ''))
                    .toLowerCase()
                    .contains(query.trim().toLowerCase()),
              )
              .toList();
    Future<void> submit() async {
      if (submitting || picked.isEmpty || ModalRoute.isCurrentOf(context) != true) return;
      if (remove &&
          (!group.admin ||
              !await confirm(
                context,
                '移除所选成员？',
                description: picked.map((k) => group.memberLabel(w.peer(k))).join('、'),
                ok: '移除',
                danger: true,
              ))) {
        return;
      }
      if (!context.mounted || submitting) return;
      setState(() => submitting = true);
      try {
        if (widget.id == null) {
          final id = await ctrl.createGroup(picked);
          if (id == null || !context.mounted || ModalRoute.isCurrentOf(context) != true) return;
          context.pushReplacement('/chat/$id');
        } else if (await ctrl.members(group.id, picked, remove: remove) &&
            context.mounted &&
            ModalRoute.isCurrentOf(context) == true) {
          context.pop();
        }
      } finally {
        if (mounted) setState(() => submitting = false);
      }
    }

    Future<void> tap(Peer p) async {
      if (submitting) return;
      if (share) {
        if (previewOpen) return;
        previewOpen = true;
        FocusScope.of(context).unfocus();
        try {
          final sent = await showForwardPreview(
            context,
            recipient: p,
            message: widget.message!,
            sourceSession: widget.sourceSession,
          );
          if (sent && context.mounted) {
            context.pop();
            context.toast('已发送给${p.label}');
          }
        } finally {
          previewOpen = false;
        }
      } else if (find) {
        if (w.active.any((t) => t.id == p.id)) {
          await context.push<void>('/person/${p.id}');
          return;
        }
        if (applied(w, p.id)) return;
        if (await confirm(context, p.group ? '申请加入${p.name}？' : '添加${p.name}为好友？', ok: '发送申请') &&
            mounted) {
          if (await ctrl.apply(p) && context.mounted) context.toast('申请已发送');
        }
      } else {
        setState(() {
          if (!selected.remove(p.id)) selected.add(p.id);
        });
      }
    }

    Widget? placeholder;
    if (searchError != null) {
      placeholder = empty(
        context,
        '搜索失败',
        art: EmptyArt.search,
        description: searchError,
        actionLabel: '重新搜索',
        onAction: () => search(query),
      );
    } else if (!pending && visible.isEmpty) {
      final initial = query.trim().isEmpty;
      final title = switch (widget.mode) {
        'remove' when !group.admin => '仅群主和管理员可以移除成员',
        'remove' => initial ? '暂无可移除的成员' : '没有匹配的群成员',
        'find' when initial => '搜索好友或群聊',
        _ => initial ? '暂无可选联系人' : '没有匹配的联系人或群聊',
      };
      placeholder = empty(
        context,
        title,
        art: EmptyArt.search,
        description: find && initial ? '输入昵称、林语号或群号开始搜索' : null,
      );
    }
    return screen(
      context,
      find
          ? '添加联系人'
          : share
          ? '转发给'
          : widget.id == null
          ? '发起群聊'
          : remove
          ? '移除成员'
          : '添加成员',
      Column(
        children: [
          searchField(context, find ? '搜索昵称、林语号或群号' : '搜索', search),
          Expanded(
            child: contentList(
              emptyState: placeholder,
              children: [
                if (pending) const LinearProgressIndicator(minHeight: 2),
                for (final p in visible)
                  contact(
                    context,
                    w,
                    p,
                    () => tap(p),
                    displayName: remove ? group.memberLabel(p) : null,
                    trailing: find
                        ? label(
                            w.active.any((t) => t.id == p.id)
                                ? '已添加'
                                : applied(w, p.id)
                                ? '已申请'
                                : p.group
                                ? '申请加入'
                                : '添加',
                            color: context.c.link,
                            size: 14,
                          )
                        : share
                        ? null
                        : glyph(
                            selected.contains(p.id) ? 'CheckCircle-fill' : 'circle',
                            color: selected.contains(p.id) ? context.c.accent : context.c.muted,
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
      plain: true,
      trailing: find || share
          ? null
          : headerAction(
              context,
              '确定${picked.isEmpty ? '' : '(${picked.length})'}',
              picked.isEmpty || submitting ? null : submit,
              busy: submitting,
              danger: remove,
            ),
    );
  }
}

Widget searchField(
  BuildContext context,
  String hint,
  ValueChanged<String> changed, {
  bool focus = false,
  double bottom = 12,
}) => Padding(
  padding: EdgeInsets.fromLTRB(16, 6, 16, bottom),
  child: TextField(
    onTapOutside: (_) => FocusScope.of(context).unfocus(),
    autofocus: focus,
    onChanged: changed,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: Padding(
        padding: const EdgeInsets.all(11),
        child: glyph('search', color: context.c.muted),
      ),
      filled: true,
      fillColor: context.c.control,
      isDense: true,
      border: OutlineInputBorder(
        borderSide: BorderSide.none,
        borderRadius: BorderRadius.circular(13),
      ),
    ),
  ),
);
