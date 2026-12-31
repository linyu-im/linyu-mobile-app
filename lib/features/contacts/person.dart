import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/contact_card.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/calls/screen.dart';
import 'package:linyu/features/chats/inbox.dart';
import 'package:linyu/features/contacts/contacts.dart' show applied;
import 'package:linyu/features/moments/avatar_cover.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/page_motion.dart';
import 'package:linyu/ui/people.dart';

class Person extends ConsumerStatefulWidget {
  const Person(this.id, {super.key});
  final String id;
  @override
  ConsumerState<Person> createState() => _PersonState();
}

class _PersonState extends ConsumerState<Person> {
  bool applying = false;
  String get id => widget.id;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctrl = ref.read(workspaceProvider.notifier);
      ctrl.loadPerson(id);
      if (!ctrl.current.peer(id).group) ctrl.loadTimeline(id);
    });
    // Reuse the visible portrait before the user opens its timeline.
    afterPageEntrance(context, () async {
      final peer = ref.read(workspaceProvider).peer(id);
      if (!peer.group && peer.cover.isEmpty && ModalRoute.isCurrentOf(context) == true) {
        await AvatarCover.prepare(peer.avatarUrl);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final p = w.peer(id);
    final ctrl = ref.read(workspaceProvider.notifier);
    final c = context.c;
    final media = w.posts.where((post) => post.who == id && post.image != null).firstOrNull?.image;
    if (p.group && (p.removed || p.guest)) {
      return screen(
        context,
        '群聊信息',
        Center(child: empty(context, p.removed ? '你已不在该群聊中' : '暂时无法查看该群聊', art: EmptyArt.message)),
        plain: true,
      );
    }
    if (p.removed || p.guest) {
      final sent = applied(w, id);
      Future<void> apply() async {
        if (applying || sent || ModalRoute.isCurrentOf(context) != true) return;
        if (!await confirm(context, '添加${p.name}为好友？', ok: '发送申请') || !mounted || applying) return;
        final current = ctrl.current;
        final latest = current.peer(id);
        if ((!latest.removed && !latest.guest) || applied(current, id)) return;
        setState(() => applying = true);
        try {
          await ctrl.apply(latest);
        } finally {
          if (mounted) setState(() => applying = false);
        }
      }

      return screen(
        context,
        '用户资料',
        ListView(
          padding: const EdgeInsets.all(22),
          children: [
            Center(child: avatar(w, p, UiSize.profileAvatar)),
            gap(14),
            label(p.name, weight: bold, size: UiSize.profileName, align: TextAlign.center),
            Center(child: AccountHandle(p.handle)),
            gap(24),
            Center(
              child: pill(
                context,
                sent ? '已发送申请' : '添加好友',
                sent || applying ? null : apply,
                busy: applying,
              ),
            ),
          ],
        ),
        plain: true,
      );
    }
    Future<void> change(String title, String initial, Peer Function(Peer, String) modify) =>
        editText(
          context,
          title,
          initial,
          allowEmpty: !p.group,
          onSave: (value) async {
            if (!context.mounted) return false;
            final latest = ctrl.current.peer(id);
            if (latest.removed || latest.guest) {
              ctrl.report('联系人或群聊已不可用');
              return false;
            }
            if (latest.group && !latest.admin) {
              ctrl.report('仅群主和管理员可修改群聊名称');
              return false;
            }
            return ctrl.savePeer(modify(latest, value));
          },
        );

    Future<void> menu() async {
      final remove = p.group ? (p.ownerId == 'me' ? '解散群聊' : '退出群聊') : '删除好友';
      final result = await choose(context, p.label, [
        if (p.group) option('MegaphoneSimple', '群公告') else option('share', '分享名片'),
        option('record', '查看聊天记录'),
        if (p.messages.isNotEmpty) option('trash', '删除本地聊天记录'),
        option(p.group ? 'SignOut' : 'UserMinus', remove, danger: true),
      ]);
      if (result == null || !context.mounted) return;
      if (result == remove) {
        if (await confirm(
              context,
              '$remove？',
              description: '将移除「${p.label}」和本地聊天记录。',
              ok: remove,
              danger: true,
            ) &&
            context.mounted) {
          if (!await ctrl.remove(id) || !context.mounted) return;
          context.go('/');
        }
      } else if (result == '删除本地聊天记录') {
        if (await confirm(
              context,
              '删除本地聊天记录？',
              description: '仅清除这台设备上的记录，保留会话和联系人。',
              ok: '删除',
              danger: true,
            ) &&
            context.mounted) {
          await ctrl.deleteMessage(id);
        }
      } else if (result == '群公告') {
        await context.push<void>('/announcements/$id');
      } else if (result == '分享名片') {
        await context.push<void>('/forward', extra: contactCard(p));
      } else if (result == '查看聊天记录') {
        await context.push<void>('/history/$id');
      }
    }

    return screen(
      context,
      p.group ? '群聊信息' : '好友资料',
      ListView(
        children: [
          Material(
            color: c.bg,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      hit(
                        avatar(w, p, UiSize.profileAvatar),
                        () => preview(context, avatar(w, p, 260)),
                      ),
                      gap(14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: label(
                                    p.label,
                                    size: UiSize.profileName,
                                    weight: bold,
                                    lines: 2,
                                  ),
                                ),
                                if (p.group && p.admin)
                                  tool(
                                    context,
                                    'edit',
                                    '修改群聊名称',
                                    () =>
                                        change('群聊名称', p.name, (peer, v) => peer.copyWith(name: v)),
                                    size: 17,
                                    color: c.muted,
                                  )
                                else if (p.mood != 'nothing') ...[
                                  gap(8),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 96),
                                    child: mood(context, w, p.mood, chip: true),
                                  ),
                                ],
                              ],
                            ),
                            if (p.group)
                              label('${p.members!.length} 位成员', size: 13, color: c.muted)
                            else
                              AccountHandle(p.handle),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!p.group && p.signature.isNotEmpty) ...[
                    gap(14),
                    label(p.signature, size: 14, color: c.sub, lines: null),
                  ],
                  gap(12),
                  Row(
                    children: [
                      Expanded(child: pill(context, '发消息', () => openChat(context, ref, id))),
                      gap(10),
                      Expanded(
                        child: pill(
                          context,
                          '通话',
                          () => chooseCall(context, ref, id),
                          tone: PillTone.secondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          gap(10),
          if (p.group) ...[
            _GroupMembers(group: p, workspace: w),
            gap(10),
          ] else ...[
            section(context, [
              tile(
                context,
                '备注',
                () => change('备注', p.remark, (peer, v) => peer.copyWith(remark: v)),
                icon: 'NotePencil',
                value: p.remark.isEmpty ? '设置备注' : p.remark,
                arrow: false,
              ),
              tile(
                context,
                '好友标签',
                () => change('好友标签', p.tag, (peer, v) => peer.copyWith(tag: v)),
                icon: 'tag',
                value: p.tag.isEmpty ? '添加标签' : p.tag,
                arrow: false,
              ),
              tile(
                context,
                '个人过往',
                () => context.push('/timeline/$id'),
                icon: 'nav-moment',
                end: media == null ? null : art(media, width: 34, height: 34, radius: 7),
              ),
            ]),
            gap(10),
          ],
          section(context, [
            if (p.group)
              tile(
                context,
                '群公告',
                () => context.push('/announcements/$id'),
                icon: 'MegaphoneSimple',
                subtitle: p.notices.firstOrNull?.text ?? '暂无群公告',
                end: label('${p.notices.length} 条', size: 13, color: c.muted),
              ),
            tile(context, '查看聊天记录', () => context.push('/history/$id'), icon: 'record'),
            if (!p.group)
              tile(
                context,
                '分享名片',
                () => context.push('/forward', extra: contactCard(p)),
                icon: 'user',
              ),
          ]),
          gap(10),
          section(context, [
            switchTile(
              context,
              '置顶聊天',
              p.pinned,
              () => ctrl.savePeer(p.copyWith(pinned: !p.pinned)),
              icon: 'pin',
            ),
            switchTile(
              context,
              '消息免打扰',
              p.muted,
              () => ctrl.savePeer(p.copyWith(muted: !p.muted)),
              icon: 'bell-mute',
            ),
          ]),
          gap(20),
        ],
      ),
      trailing: tool(context, 'more', '更多', menu),
    );
  }
}

class _GroupMembers extends StatelessWidget {
  const _GroupMembers({required this.group, required this.workspace});

  final Peer group;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final members = group.members!;
    Widget action(String icon) => CircleAvatar(
      radius: 20,
      backgroundColor: c.control,
      child: glyph(icon, size: 20, color: c.muted),
    );

    return panel(
      context,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                label('群成员', weight: bold),
                gap(6),
                label('${members.length}', size: 14, color: c.muted),
              ],
            ),
            gap(12),
            LayoutBuilder(
              builder: (context, bounds) {
                final width = (bounds.maxWidth / 5).clamp(44.0, 84.0);
                Widget cell(Widget icon, String title, String route) => SizedBox(
                  width: width,
                  child: hit(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        icon,
                        gap(6),
                        label(title, size: 12, color: c.muted),
                      ],
                    ),
                    () => context.push(route),
                  ),
                );
                return Wrap(
                  runSpacing: 12,
                  children: [
                    for (final member in members.map(workspace.peer))
                      cell(
                        avatar(workspace, member, 40),
                        group.memberLabel(member),
                        member.id == 'me' ? '/profile' : '/person/${member.id}',
                      ),
                    // Wrap the two actions together when only one slot is left.
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        cell(action('plus'), '添加', '/invite/${group.id}'),
                        if (group.admin) cell(action('subtract'), '移除', '/remove/${group.id}'),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
