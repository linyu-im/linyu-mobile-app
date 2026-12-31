import 'package:flutter/material.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';

/// The composer and sent reply use the same attribution and content summary.
class ReplyExcerpt extends StatelessWidget {
  const ReplyExcerpt({
    super.key,
    required this.peer,
    required this.workspace,
    required this.original,
    required this.onLocate,
    this.fallback,
    this.outgoing = false,
    this.onCancel,
  });

  final Peer peer;
  final Workspace workspace;
  final Message? original;
  final VoidCallback onLocate;
  final String? fallback;
  final bool outgoing;
  final VoidCallback? onCancel;

  String get _name {
    final source = original;
    if (source == null) return '原消息';
    if (source.mine) return '我';
    if (!peer.group) return peer.label;
    return peer.memberLabel(workspace.peer(source.author ?? ''));
  }

  String get _summary {
    final source = original;
    if (source == null) return fallback ?? '原消息不可用';
    if (source.image != null) return '图片';
    if (source.voice case final seconds?) return seconds > 0 ? '语音 $seconds″' : '语音';
    if (source.file case final file?) {
      final count = source.sharedFiles.length;
      return count > 1 ? '${file.name} 等 $count 个文件' : file.name;
    }
    if (source.sticker != null || source.stickerUrl != null) {
      final name = source.text.replaceFirst('[表情]', '').trim();
      return name.isEmpty ? '表情' : name;
    }
    return source.text;
  }

  Widget? _thumbnail(double side) {
    final source = original;
    if (source?.image case final url?) {
      // Share the decoded image with the original bubble.
      return art(url, width: side, height: side, radius: 5);
    }
    if (source?.stickerUrl case final url?) {
      return art(url, width: side, height: side, fit: BoxFit.contain);
    }
    if (source?.sticker case final index?) return sticker(index, side);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final composer = onCancel != null;
    final rail = outgoing ? const Color(0xffa6daff) : c.indicator;
    final text = outgoing ? Colors.white : c.sub;
    final name = outgoing ? const Color(0xffd6ecff) : c.link;
    final content = Semantics(
      button: true,
      hint: '定位原消息',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onLocate,
        child: Container(
          constraints: const BoxConstraints(minWidth: 112, minHeight: 44),
          decoration: BoxDecoration(
            color: composer
                ? null
                : outgoing
                ? const Color(0x30001f4d)
                : c.control,
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: composer ? 4 : 0,
                bottom: composer ? 4 : 0,
                width: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: rail, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 5, 9, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_thumbnail(composer ? 36 : 32) case final thumb?) ...[thumb, gap(8)],
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label(
                            _name,
                            color: name,
                            weight: medium,
                            size: composer ? 13 : 12,
                            height: 1.32,
                          ),
                          gap(1),
                          label(
                            _summary.replaceAll(RegExp(r'\s+'), ' ').trim(),
                            color: composer ? c.muted : text,
                            size: 13,
                            height: 1.35,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!composer) return content;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 7, 4, 0),
      child: Row(
        children: [
          Expanded(child: content),
          tool(context, 'close', '取消引用', onCancel, color: c.muted, size: 18),
        ],
      ),
    );
  }
}
