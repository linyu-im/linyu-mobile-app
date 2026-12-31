import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/brand.dart';
import 'package:linyu/ui/components.dart';

Color avatarColor(Peer p) {
  if (p.group) return blue;
  const palette = [0xff397ad7, 0xff397f85, 0xff8966b1, 0xffb65c51, 0xff4e7397, 0xff477d66];
  final index = p.handle.runes.fold(0, (value, unit) => (value * 31 + unit) % palette.length);
  return Color(palette[index]);
}

Widget avatar(Workspace w, Peer p, double size) {
  return _Avatar(p, size);
}

class _Avatar extends ConsumerStatefulWidget {
  const _Avatar(this.peer, this.size);
  final Peer peer;
  final double size;
  @override
  ConsumerState<_Avatar> createState() => _AvatarState();
}

class _AvatarState extends ConsumerState<_Avatar> {
  void load() {
    // Cached messages may be painted before the group roster has arrived.
    if (!widget.peer.removed && widget.peer.avatarUrl.isEmpty) {
      ref.read(workspaceProvider.notifier).ensureAvatar(widget.peer);
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_Avatar old) {
    super.didUpdateWidget(old);
    if (old.peer.id != widget.peer.id ||
        old.peer.avatarUrl != widget.peer.avatarUrl ||
        old.peer.removed != widget.peer.removed) {
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.peer, size = widget.size;
    final fallback = Center(
      child: p.group
          ? LinyuMark(width: size * .67, tint: Colors.white)
          : Text(
              p.label.characters.firstOrNull ?? '林',
              style: TextStyle(fontSize: size * .4, color: Colors.white, fontWeight: bold),
            ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          if (size >= 40)
            BoxShadow(color: context.c.shadow, blurRadius: 7, offset: const Offset(0, 2)),
        ],
      ),
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: ColoredBox(
            color: avatarColor(p),
            child: p.avatarUrl.isEmpty
                ? fallback
                : Image.network(
                    p.avatarUrl,
                    fit: BoxFit.cover,
                    frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
                    errorBuilder: (_, _, _) => fallback,
                  ),
          ),
        ),
      ),
    );
  }
}

class AccountHandle extends StatelessWidget {
  const AccountHandle(this.handle, {super.key});
  final String handle;

  Future<void> _showCopy(BuildContext context) async {
    final anchor = context.findRenderObject()! as RenderBox;
    final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final origin = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final bounds = origin & anchor.size;
    final copy = await showGeneralDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: '取消复制',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (_, _, _) => _CopyPopover(bounds),
    );
    if (copy != true) return;
    await Clipboard.setData(ClipboardData(text: handle));
    if (context.mounted) context.toast('林语号已复制');
  }

  @override
  Widget build(BuildContext context) => Semantics(
    onLongPressHint: '复制林语号',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _showCopy(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: label('林语号 $handle', size: 13, color: context.c.muted, lines: null),
      ),
    ),
  );
}

class _CopyPopover extends StatelessWidget {
  const _CopyPopover(this.anchor);
  final Rect anchor;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final font = MediaQuery.textScalerOf(context).scale(14);
    final height = math.max(34.0, (font * 1.4 + 12).ceilToDouble());
    final background = context.c.dark ? const Color(0xff394352) : const Color(0xff252d39);
    final foreground = context.c.dark ? context.c.ink : Colors.white;
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.min(font * 2 + 48, box.maxWidth - safe.horizontal - 24);
        final rightLimit = box.maxWidth - safe.right - width - 12;
        // Prefer free space beside the number, keeping the name above it readable.
        final beside = anchor.right + 14 <= rightLimit;
        final above = anchor.bottom + height + 16 > box.maxHeight - safe.bottom;
        final left = beside
            ? anchor.right + 14
            : (anchor.right - width).clamp(safe.left + 12, rightLimit);
        final tip = (anchor.center.dx - left).clamp(14.0, width - 14);
        final centerY = beside
            ? anchor.center.dy
            : above
            ? anchor.top - height / 2 - 8
            : anchor.bottom + height / 2 + 8;
        return Stack(
          children: [
            Positioned(
              left: left - 6,
              width: width + 12,
              top: centerY - height / 2 - 5,
              child: Material(
                type: MaterialType.transparency,
                child: hit(
                  SizedBox(
                    key: const ValueKey('account-copy-menu'),
                    height: height + 10,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: beside ? 1 : tip + 1,
                          top: beside
                              ? height / 2
                              : above
                              ? height
                              : 0,
                          child: Transform.rotate(
                            angle: math.pi / 4,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: background,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: gap(10),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 6,
                          right: 6,
                          top: 5,
                          height: height,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: background,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x210e1b30),
                                  blurRadius: 10,
                                  offset: Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                glyph('Copy', size: 16, color: foreground),
                                gap(6),
                                label('复制', size: 14, weight: FontWeight.w500, color: foreground),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  () => Navigator.pop(context, true),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

Widget mood(BuildContext context, Workspace w, String id, {bool chip = false}) => Container(
  padding: chip ? const EdgeInsets.symmetric(vertical: 3, horizontal: 8) : EdgeInsets.zero,
  decoration: chip
      ? BoxDecoration(color: context.c.control, borderRadius: BorderRadius.circular(18))
      : null,
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset(
        'assets/mood/${w.moodIcons[id] ?? id}.png',
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
        width: chip ? 14 : 16,
        height: chip ? 14 : 16,
      ),
      gap(4),
      Flexible(
        child: label(
          w.moods[id] ?? id,
          size: chip ? 11 : 12,
          color: chip ? context.c.sub : context.c.muted,
        ),
      ),
    ],
  ),
);
Widget contact(
  BuildContext context,
  Workspace w,
  Peer p,
  VoidCallback tap, {
  Widget? trailing,
  String? displayName,
}) => hit(
  Container(
    padding: edge,
    constraints: const BoxConstraints(minHeight: 62),
    child: Row(
      children: [
        avatar(w, p, 41),
        gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              label(displayName ?? p.label, weight: medium),
              if (p.mood != 'nothing') ...[gap(4), mood(context, w, p.mood)],
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  ),
  tap,
);
Widget fileIcon(DriveFile f, double size) => f.directory
    ? glyph('folder', size: size, color: blue)
    : f.image != null
    ? art(f.image!, width: size, height: size, radius: 8)
    : Image.asset('assets/file/${f.kind}.png', width: size, height: size);
