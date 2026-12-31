import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/album/album_sheet.dart';
import 'package:linyu/features/moments/photo_viewer.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

class Compose extends ConsumerStatefulWidget {
  const Compose({super.key});
  @override
  ConsumerState<Compose> createState() => _ComposeState();
}

class _ComposeState extends ConsumerState<Compose> {
  static const scopeIcons = {
    '公开': 'visibility-all',
    '仅自己可见': 'visibility-private',
    '部分好友可见': 'visibility-include',
    '部分好友不可见': 'visibility-exclude',
  };
  String text = '', scope = '公开';
  final ids = <String>{};
  final photos = <String>[];
  bool picking = false, sending = false;

  Future<void> addPhotos() async {
    if (picking || sending || photos.length >= Moment.maxPhotos) return;
    FocusScope.of(context).unfocus();
    setState(() => picking = true);
    final remaining = Moment.maxPhotos - photos.length;
    try {
      final selected = await selectMedia(context, limit: remaining);
      if (!mounted) return;
      photos.addAll(selected.take(remaining).map((item) => item.path));
    } on Exception {
      if (mounted) context.toast('无法打开图片，请检查相册权限');
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final limited = scope.startsWith('部分');
    final friends = limited ? w.friends : const <Peer>[];
    final audience = friends.where((p) => ids.contains(p.id)).map((p) => p.id).toList();
    final ready =
        !sending &&
        !picking &&
        (text.trim().isNotEmpty || photos.isNotEmpty) &&
        (!limited || audience.isNotEmpty);
    Future<void> publish() async {
      if (sending || picking) return;
      FocusScope.of(context).unfocus();
      setState(() => sending = true);
      final post = Moment(
        id: newId(),
        who: 'me',
        text: text.trim(),
        images: List.of(photos),
        audience: scope,
        audienceIds: audience,
      );
      final sent = await ref.read(workspaceProvider.notifier).publish(post);
      if (!context.mounted) return;
      setState(() => sending = false);
      if (sent) context.pop();
    }

    return PopScope(
      canPop: !sending,
      child: AbsorbPointer(
        absorbing: sending,
        child: screen(
          context,
          '发布过往',
          ListView(
            padding: edge,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              TextField(
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                minLines: 4,
                maxLines: 10,
                maxLength: 1000,
                autofocus: true,
                style: style(UiSize.body, color: context.c.ink, height: 1.55),
                decoration: editorDecoration(context, '分享此刻的心情…'),
                onChanged: (s) => setState(() => text = s),
              ),
              gap(12),
              _PhotoSelection(
                photos: photos,
                onAdd: addPhotos,
                onRemove: (i) => setState(() => photos.removeAt(i)),
              ),
              gap(22),
              line(context),
              tile(
                context,
                '谁可以看',
                () async {
                  FocusScope.of(context).unfocus();
                  final v = await choose(context, '谁可以看', [
                    for (final s in w.privacy) option(scopeIcons[s] ?? 'visibility-all', s),
                  ]);
                  if (v == null || !mounted || scope == v) return;
                  setState(() {
                    scope = v;
                    ids.clear();
                  });
                },
                value: scope,
                icon: scopeIcons[scope],
              ),
              if (limited && friends.isEmpty)
                label('暂无可选好友，请更换可见范围', size: 13, color: context.c.muted, lines: null),
              for (final p in friends)
                contact(
                  context,
                  w,
                  p,
                  () => setState(() {
                    if (!ids.remove(p.id)) ids.add(p.id);
                  }),
                  trailing: glyph(
                    ids.contains(p.id) ? 'CheckCircle-fill' : 'circle',
                    color: context.c.accent,
                  ),
                ),
            ],
          ),
          plain: true,
          trailing: headerAction(context, '发布', ready ? publish : null, busy: sending),
        ),
      ),
    );
  }
}

class _PhotoSelection extends StatelessWidget {
  const _PhotoSelection({required this.photos, required this.onAdd, required this.onRemove});
  final List<String> photos;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = (constraints.maxWidth - 16) / 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, path) in photos.indexed)
              SizedBox.square(
                dimension: side,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    hit(
                      art(path, radius: 10, decodeLimit: 640),
                      () => showMomentPhotos(context, List.of(photos), index),
                      hint: '预览第 ${index + 1} 张照片',
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: hit(
                        SizedBox.square(
                          dimension: 42,
                          child: Align(
                            alignment: const Alignment(.4, -.4),
                            child: CircleAvatar(
                              radius: 11,
                              backgroundColor: Colors.black54,
                              child: glyph('close', size: 15, color: Colors.white),
                            ),
                          ),
                        ),
                        () => onRemove(index),
                        hint: '移除第 ${index + 1} 张照片',
                      ),
                    ),
                  ],
                ),
              ),
            if (photos.length < Moment.maxPhotos)
              hit(
                Container(
                  width: side,
                  height: side,
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      glyph('plus', color: c.muted, size: 26),
                      gap(4),
                      label('${photos.length} / ${Moment.maxPhotos}', color: c.muted, size: 12),
                    ],
                  ),
                ),
                onAdd,
                hint: '添加照片',
              ),
          ],
        );
      },
    );
  }
}
