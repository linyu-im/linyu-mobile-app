import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/app_version.dart';
import 'package:linyu/features/moments/feed.dart';
import 'package:linyu/features/moments/photo_viewer.dart';
import 'package:linyu/ui/brand.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';
import 'package:linyu/ui/typography.dart';

Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
  if (await confirm(
        context,
        '退出当前账号？',
        description: '退出后，需要重新登录才能接收新消息。',
        ok: '退出登录',
        danger: true,
      ) &&
      context.mounted) {
    await ref.read(logoutProvider)();
  }
}

class Profile extends ConsumerWidget {
  const Profile({super.key, this.pushed = false});
  final bool pushed;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(workspaceProvider);
    final me = w.me;
    final ctrl = ref.read(workspaceProvider.notifier);
    final c = context.c;
    final gallery = w.posts.where((p) => p.who == 'me' && p.image != null).take(3);
    Future<void> edit(bool name) => editText(
      context,
      name ? '昵称' : '个性签名',
      name ? me.name : me.signature,
      allowEmpty: !name,
      max: name ? 16 : 60,
      onSave: (value) async {
        if (!context.mounted) return false;
        final latest = ctrl.current.me;
        if (value == (name ? latest.name : latest.signature)) return true;
        return ctrl.savePeer(
          name ? latest.copyWith(name: value) : latest.copyWith(signature: value),
        );
      },
    );

    Future<void> pickMood() async {
      final selection = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: c.raised,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              label('设置我的心情', weight: bold),
              gap(12),
              Flexible(
                child: GridView.count(
                  shrinkWrap: true,
                  padding: edge,
                  crossAxisCount: 3,
                  mainAxisExtent:
                      UiSize.moodSlot + 5 + MediaQuery.textScalerOf(ctx).scale(13) * 1.4 + 24,
                  children: [
                    for (final entry in w.moods.entries)
                      hit(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox.square(
                              dimension: UiSize.moodSlot,
                              // The "nothing" asset fills its canvas, unlike the other moods.
                              child: Padding(
                                padding: EdgeInsets.all(entry.key == 'nothing' ? 4 : 0),
                                child: Image.asset(
                                  'assets/mood/${w.moodIcons[entry.key] ?? entry.key}.png',
                                  errorBuilder: (_, _, _) =>
                                      const Icon(Icons.remove_circle_outline, size: 22),
                                  excludeFromSemantics: true,
                                ),
                              ),
                            ),
                            gap(5),
                            label(
                              entry.value,
                              size: 13,
                              color: me.mood == entry.key ? c.link : c.sub,
                            ),
                          ],
                        ),
                        () => Navigator.pop(ctx, entry.key),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      if (selection == null || !context.mounted || selection == ctrl.current.me.mood) return;
      await ctrl.savePeer(ctrl.current.me.copyWith(mood: selection));
    }

    final body = ColoredBox(
      color: c.dark ? c.bg : c.page,
      child: ListView(
        children: [
          Material(
            color: c.bg,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 6, 19),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      hit(avatar(w, me, 62), () async {
                        final result = await choose(context, '头像', [
                          option('image', '查看头像'),
                          option('edit', '更换头像'),
                        ]);
                        if (!context.mounted) return;
                        if (result == '查看头像') preview(context, avatar(w, me, 280));
                        if (result == '更换头像') {
                          final path = await choosePhoto(context);
                          if (path != null && context.mounted) {
                            await ctrl.changePicture(path, cover: false);
                          }
                        }
                      }),
                      gap(14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                hit(label(me.name, size: 20, weight: bold), () => edit(true)),
                                hit(
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    child: me.mood == 'nothing'
                                        ? Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.tint,
                                              borderRadius: BorderRadius.circular(11),
                                            ),
                                            child: label('设置心情', size: 12, color: c.link),
                                          )
                                        : mood(context, w, me.mood, chip: true),
                                  ),
                                  pickMood,
                                  hint: '设置我的心情',
                                ),
                              ],
                            ),
                            AccountHandle(me.handle),
                          ],
                        ),
                      ),
                      tool(context, 'edit', '修改昵称', () => edit(true), size: 21, color: c.sub),
                    ],
                  ),
                  gap(14),
                  hit(
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: label(
                        me.signature.isEmpty ? '设置个性签名' : me.signature,
                        size: 14,
                        weight: me.signature.isEmpty ? null : medium,
                        color: me.signature.isEmpty ? c.muted : c.sub,
                        lines: null,
                      ),
                    ),
                    () => edit(false),
                  ),
                ],
              ),
            ),
          ),
          gap(12),
          panel(
            context,
            Padding(
              padding: edge,
              child: Column(
                children: [
                  hit(
                    Container(
                      constraints: const BoxConstraints(minHeight: UiSize.rowHeight),
                      child: Row(
                        children: [
                          glyph('nav-moment', color: c.icon, size: UiSize.rowIcon),
                          gap(UiSize.rowGap),
                          Expanded(child: label('我的过往', weight: medium)),
                          glyph('right-arrow', size: 16, color: c.muted.withValues(alpha: .76)),
                        ],
                      ),
                    ),
                    () => context.push('/timeline/me'),
                  ),
                  if (gallery.isNotEmpty) ...[
                    Row(
                      children: [
                        for (final (i, p) in gallery.indexed) ...[
                          if (i != 0) gap(7),
                          Expanded(
                            child: hit(
                              AspectRatio(aspectRatio: 1.14, child: art(p.image!, radius: 10)),
                              () => showMomentPhotos(context, p.photos, 0),
                            ),
                          ),
                        ],
                        for (int i = gallery.length; i < 3; i++) const Spacer(),
                      ],
                    ),
                    gap(16),
                  ],
                ],
              ),
            ),
          ),
          gap(10),
          section(context, [
            tile(context, '表情管理', () => context.push('/stickers'), icon: 'emotion'),
            tile(context, '查找聊天记录', () => context.push('/history'), icon: 'record', wrapText: true),
            tile(context, '设置', () => context.push('/settings'), icon: 'settings'),
          ]),
          gap(18),
          panel(
            context,
            hit(
              SizedBox(
                height: 52,
                child: Center(
                  child: label('退出登录', color: c.danger, weight: medium),
                ),
              ),
              () => _confirmLogout(context, ref),
            ),
          ),
          gap(24),
        ],
      ),
    );
    return pushed
        ? screen(context, '我的', body)
        : Column(
            children: [
              mainHead(context, ['我的']),
              Expanded(child: body),
            ],
          );
  }
}

class Settings extends ConsumerWidget {
  const Settings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final c = context.c;
    Widget caption(String s) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: label(s, size: 14, color: c.muted),
    );
    return screen(
      context,
      '设置',
      ListView(
        children: [
          caption('外观'),
          Material(
            color: c.panel,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  for (final night in [false, true]) ...[
                    if (night) gap(14),
                    Expanded(
                      child: hit(
                        Column(
                          children: [
                            Container(
                              height: 99,
                              decoration: BoxDecoration(
                                color: Colorset(night).chat,
                                border: Border.all(
                                  color: w.dark == night ? c.indicator : c.line,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  for (int i = 0; i < 3; i++)
                                    Align(
                                      alignment: i == 1
                                          ? Alignment.centerRight
                                          : Alignment.centerLeft,
                                      child: Container(
                                        width: i == 2 ? 51 : 74,
                                        height: 17,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(5),
                                          color: i == 1
                                              ? (night ? Colorset(night).outgoing : blue)
                                              : Colorset(night).bubble,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            gap(10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                glyph(night ? 'Moon' : 'Sun', size: 18, color: c.sub),
                                gap(6),
                                label(night ? '深色' : '浅色', size: 14, weight: medium),
                                if (w.dark == night) ...[
                                  gap(6),
                                  glyph('CheckCircle-fill', size: 19, color: c.link),
                                ],
                              ],
                            ),
                          ],
                        ),
                        () => ctrl.update(w.copyWith(dark: night)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          caption('通用'),
          section(context, [
            tile(
              context,
              '通知',
              () => context.push('/settings/notifications'),
              icon: w.anyAlerts ? 'bell' : 'bell-mute',
              value: w.anyAlerts ? null : '已关闭',
            ),
            tile(context, '存储空间', () => context.push('/settings/storage'), icon: 'folder'),
            tile(context, '关于林语', () async {
              final licenses = await appDialog(
                context,
                '关于林语',
                ok: '开源许可',
                secondary: '关闭',
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LinyuMark(width: 62),
                    gap(14),
                    label('林语  $appVersion', weight: bold),
                    gap(6),
                    label('© 2026 Linyu Team · Apache-2.0', color: c.muted, size: 13),
                    label(
                      hasCustomFont ? '使用小米 MiSans 字体与 Phosphor 图标' : '使用系统字体与 Phosphor 图标',
                      size: 13,
                      color: c.muted,
                      lines: null,
                      align: TextAlign.center,
                    ),
                  ],
                ),
              );
              if (licenses && context.mounted) {
                showLicensePage(
                  context: context,
                  applicationName: '林语',
                  applicationIcon: const LinyuMark(width: 58),
                  applicationVersion: appVersion,
                  applicationLegalese: '© 2026 Linyu Team · Apache-2.0',
                );
              }
            }, icon: 'info'),
          ]),
          caption('账号与服务'),
          section(context, [
            tile(
              context,
              '服务器设置',
              () => context.push('/settings/server'),
              icon: 'drive',
              subtitle: ctrl.api.origin,
              wrapText: true,
            ),
            tile(
              context,
              '退出登录',
              () => _confirmLogout(context, ref),
              icon: 'SignOut',
              color: c.danger,
              arrow: false,
            ),
          ]),
          gap(24),
        ],
      ),
    );
  }
}

class StickerLibrary extends ConsumerStatefulWidget {
  const StickerLibrary({super.key});
  @override
  ConsumerState<StickerLibrary> createState() => _StickerState();
}

class _StickerState extends ConsumerState<StickerLibrary> {
  bool adding = false;
  final selected = <int>{};
  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final c = context.c;
    void stopAdding() {
      setState(() {
        selected.clear();
        adding = false;
      });
    }

    void add() {
      final current = ctrl.current;
      ctrl.update(current.copyWith(favorites: {...current.favorites, ...selected}.toList()));
      stopAdding();
    }

    final body = screen(
      context,
      adding ? '添加收藏' : '表情管理',
      ListView(
        padding: edge,
        children: [
          if (!adding) ...[
            gap(14),
            Row(
              children: [
                label('我的收藏', weight: bold, size: UiSize.title),
                gap(9),
                label('${w.favorites.length}', size: 14, color: c.muted),
              ],
            ),
            if (w.favorites.length < w.stickers.length) gap(16),
            if (w.favorites.length < w.stickers.length)
              Material(
                color: c.pinned,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(16),
                child: hit(
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          height: 46,
                          width: 46,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: c.tint,
                          ),
                          child: Center(child: glyph('plus', color: c.link, size: 26)),
                        ),
                        gap(14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              label('添加收藏', weight: bold, size: 15),
                              gap(4),
                              label('把常用表情放到聊天的收藏栏', size: 13, color: c.muted, lines: null),
                            ],
                          ),
                        ),
                        glyph('right-arrow', size: 16, color: c.muted),
                      ],
                    ),
                  ),
                  () => setState(() => adding = true),
                ),
              ),
          ],
          gap(14),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            children: [
              for (final index
                  in adding ? List<int>.generate(w.stickers.length, (i) => i) : w.favorites)
                Material(
                  color: c.inset,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.circular(12),
                  child: hit(
                    Stack(
                      children: [
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(child: sticker(index, 68)),
                              label(w.stickers[index], size: 13),
                            ],
                          ),
                        ),
                        if (adding)
                          Positioned(
                            top: 7,
                            right: 7,
                            child: glyph(
                              w.favorites.contains(index) || selected.contains(index)
                                  ? 'CheckCircle-fill'
                                  : 'circle',
                              size: 18,
                              color: w.favorites.contains(index) ? c.muted : c.accent,
                            ),
                          ),
                      ],
                    ),
                    () async {
                      if (adding) {
                        if (!w.favorites.contains(index)) {
                          setState(() {
                            if (!selected.remove(index)) selected.add(index);
                          });
                        }
                      } else {
                        final key = await choose(context, w.stickers[index], [
                          option('image', '查看表情'),
                          option('trash', '取消收藏', danger: true),
                        ]);
                        if (!context.mounted) return;
                        if (key == '取消收藏') ctrl.favorite(index);
                        if (key == '查看表情') preview(context, sticker(index, 240));
                      }
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
      plain: true,
      back: adding ? stopAdding : null,
      trailing: adding ? headerAction(context, '完成', selected.isEmpty ? null : add) : null,
    );
    return PopScope(
      canPop: !adding,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && adding) stopAdding();
      },
      child: body,
    );
  }
}
