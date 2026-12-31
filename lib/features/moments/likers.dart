import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

/// The action above toggles the current user's like. This row only opens the list.
class MomentLikers extends StatelessWidget {
  const MomentLikers(this.post, this.workspace, {super.key});

  final Moment post;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final peers = post.likerIds.take(3).map(workspace.peer).toList();
    if (peers.isEmpty) return const SizedBox.shrink();
    final names = peers.take(2).map((p) => p.label).join('、');
    final count = post.likerIds.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.inset,
        borderRadius: BorderRadius.circular(12),
        child: hit(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 30 + 20.0 * (peers.length - 1),
                  height: 30,
                  child: Stack(
                    children: [
                      for (final (i, peer) in peers.indexed)
                        Positioned(
                          left: 20.0 * i,
                          child: DecoratedBox(
                            decoration: BoxDecoration(shape: BoxShape.circle, color: c.inset),
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: avatar(workspace, peer, 26),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                gap(8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: style(14, color: c.byline, weight: medium),
                      text: names,
                      children: [
                        TextSpan(
                          text: count > 2 ? ' 等 $count 人赞了' : ' 赞了',
                          style: style(13, color: c.muted),
                        ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                gap(4),
                glyph('right-arrow', size: 16, color: c.muted),
              ],
            ),
          ),
          () => _showLikers(context, post.id),
          hint: '查看全部 $count 位点赞的人',
        ),
      ),
    );
  }
}

Future<void> _showLikers(BuildContext context, int id) async {
  final selected = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final w = ref.watch(workspaceProvider);
        final ids = w.posts.where((p) => p.id == id).firstOrNull?.likerIds ?? const <String>[];
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .65),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                label('点赞的人（${ids.length}）', size: UiSize.title, weight: bold),
                gap(14),
                line(ctx),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: ids.length,
                    separatorBuilder: (_, _) => line(ctx, start: 66, end: 16),
                    itemBuilder: (_, i) {
                      final p = w.peer(ids[i]);
                      final showProfile = p.id == 'me' || (!p.guest && !p.removed);
                      return hit(
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          child: Row(
                            children: [
                              avatar(w, p, 36),
                              gap(12),
                              Expanded(child: label(p.label, weight: medium, lines: null)),
                              if (p.id == 'me') ...[
                                gap(8),
                                label('我', color: ctx.c.muted, size: 13),
                              ],
                              if (showProfile) ...[
                                gap(8),
                                glyph('right-arrow', size: 16, color: ctx.c.muted),
                              ],
                            ],
                          ),
                        ),
                        showProfile ? () => Navigator.pop(ctx, p.id) : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (context.mounted && selected != null) {
    await context.push<void>(selected == 'me' ? '/profile' : '/person/$selected');
  }
}
