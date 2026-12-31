import 'package:flutter/material.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/contact_card_content.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

bool hasCardSurface(Message m) => m.file != null || m.card != null;

class MessageContent extends StatelessWidget {
  const MessageContent({
    this.progress,
    required this.message,
    required this.workspace,
    required this.playing,
    required this.foreground,
    super.key,
  });

  final Stream<double>? progress;
  final Message message;
  final Workspace workspace;
  final bool playing;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m.image != null) return art(m.image!, width: 212, height: 154, radius: 12);
    if (m.stickerUrl != null) {
      return art(m.stickerUrl!, width: 102, height: 102, fit: BoxFit.contain);
    }
    if (m.sticker != null) return sticker(m.sticker!, 102);
    if (m.file case final file?) {
      final count = m.sharedFiles.length;
      return _card(context, fileIcon(file, 38), file.name, switch (m.messageType) {
        'video' => '视频 · ${file.size}',
        _ when count > 1 => '云盘分享 · 共 $count 项',
        _ when m.cloud && file.directory => '云盘分享 · 文件夹',
        _ when m.cloud => '云盘分享 · ${file.size}',
        _ => file.size,
      });
    }
    if (m.card != null) return ContactCardContent(workspace: workspace, message: m);
    if (m.voice case final seconds?) {
      return _VoiceContent(
        seconds: seconds,
        playing: playing,
        foreground: foreground,
        progress: progress,
      );
    }
    if (m.messageType == 'call_record') {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          glyph(m.text.startsWith('视频') ? 'video' : 'phone', size: 18, color: foreground),
          gap(7),
          Flexible(
            child: label(m.text, color: foreground, lines: 2, size: 14, weight: medium),
          ),
        ],
      );
    }
    return label(m.text, lines: null, color: foreground, weight: medium, height: 1.5);
  }

  Widget _card(BuildContext context, Widget leading, String title, String subtitle) => SizedBox(
    width: 213,
    child: Row(
      children: [
        leading,
        gap(11),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label(title, color: foreground, weight: bold, lines: 2),
              gap(3),
              label(subtitle, size: 12, color: context.c.muted, lines: 2),
            ],
          ),
        ),
      ],
    ),
  );
}

class _VoiceContent extends StatelessWidget {
  const _VoiceContent({
    required this.seconds,
    required this.playing,
    required this.foreground,
    required this.progress,
  });

  final Stream<double>? progress;
  final int seconds;
  final bool playing;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final duration = seconds > 0 ? '$seconds″' : '语音';
    const heights = [5, 10, 16, 9, 13, 7, 4, 8, 14, 10, 6, 9, 5];
    return Semantics(
      label: '${playing ? "停止播放" : "播放语音"}${seconds > 0 ? "，$seconds 秒" : ""}',
      excludeSemantics: true,
      child: SizedBox(
        width: 68 + MediaQuery.textScalerOf(context).scale(14) * 2 + seconds.clamp(0, 60) * 1.35,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: KeyedSubtree(
                key: ValueKey(playing),
                child: glyph(playing ? 'Pause-fill' : 'Play-fill', size: 16, color: foreground),
              ),
            ),
            gap(7),
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final count = bounds.maxWidth ~/ 4.5;
                  return StreamBuilder<double>(
                    stream: progress,
                    builder: (context, state) {
                      final completed = ((state.data ?? 0) * count).round();
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < count; i++)
                            Container(
                              width: 2.2,
                              height: heights[i % heights.length] * (playing ? 1.15 : 1.0),
                              decoration: BoxDecoration(
                                color: foreground.withValues(
                                  alpha: !playing
                                      ? .74
                                      : i < completed
                                      ? 1
                                      : .4,
                                ),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            gap(7),
            label(duration, size: 14, weight: medium, color: foreground),
          ],
        ),
      ),
    );
  }
}
