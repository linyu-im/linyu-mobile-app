import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/contact_card_content.dart';
import 'package:linyu/features/chats/message_content.dart';
import 'package:linyu/features/chats/voice_playback.dart';
import 'package:linyu/im/media.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

/// A missing attachment must not turn into a plain-text placeholder.
bool canForward(Message message) {
  if (message.cloud) return cloudAttachments(message).isNotEmpty;
  if (message.voice != null) return message.voicePath?.isNotEmpty == true;
  return switch (message.messageType) {
    'image' => message.image?.isNotEmpty == true,
    'voice' => message.voicePath?.isNotEmpty == true,
    'sticker' => message.sticker != null || message.stickerUrl?.isNotEmpty == true,
    'ecard' => message.card?.isNotEmpty == true,
    'file' || 'video' => message.file?.url?.isNotEmpty == true,
    'text' || null => true,
    _ => false,
  };
}

Future<bool> showForwardPreview(
  BuildContext context, {
  required Peer recipient,
  required Message message,
  String? sourceSession,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierColor: context.c.scrim,
      builder: (_) => _ForwardPreview(
        recipient: recipient,
        sourceSession: sourceSession,
        // Only the new message is shared. Replies and reminders belong to the
        // source conversation and must be absent from both preview and payload.
        message: message.copyWith(quote: null, quoteId: null, mentions: const []),
      ),
    ) ??
    false;

class _ForwardPreview extends ConsumerStatefulWidget {
  const _ForwardPreview({required this.recipient, required this.message, this.sourceSession});
  final Peer recipient;
  final Message message;
  final String? sourceSession;

  @override
  ConsumerState<_ForwardPreview> createState() => _ForwardPreviewState();
}

class _ForwardPreviewState extends ConsumerState<_ForwardPreview>
    with VoicePlayback<_ForwardPreview> {
  bool sending = false;
  bool failed = false;
  bool _sent = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == true && _sent) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeIfCurrent());
    }
  }

  void _closeIfCurrent() {
    // Notification navigation may have pushed another room while sending.
    // Deliver the result only to this preview's own picker.
    if (!mounted || !_sent || ModalRoute.of(context)?.isCurrent != true) return;
    _sent = false;
    Navigator.of(context).pop(true);
  }

  Future<void> _send() async {
    if (sending) return;
    setState(() {
      sending = true;
      failed = false;
    });
    final ctrl = ref.read(workspaceProvider.notifier);
    final ok = await ctrl.send(
      widget.recipient.id,
      widget.message,
      keepDraft: true,
      sourceSession: widget.sourceSession,
    );
    if (!mounted) return;
    if (ok) {
      _sent = true;
      _closeIfCurrent();
    } else {
      setState(() {
        sending = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final to = w.peer(widget.recipient.id);
    final unavailable = to.removed || to.guest;
    final c = context.c;
    return PopScope(
      canPop: !sending,
      child: Dialog(
        backgroundColor: c.raised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        constraints: const BoxConstraints(maxWidth: 336),
        elevation: 0,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Row(
                  children: [
                    label('发送给', size: 14, color: c.muted),
                    gap(11),
                    ExcludeSemantics(child: avatar(w, unavailable ? widget.recipient : to, 34)),
                    gap(9),
                    Expanded(
                      child: label(
                        unavailable ? widget.recipient.label : to.label,
                        weight: bold,
                        size: 16,
                        lines: 2,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
              ),
              gap(16),
              if (widget.message.image case final url?)
                Center(
                  child: hit(
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .30,
                        minHeight: 56,
                      ),
                      child: art(url, fit: BoxFit.contain, radius: 11),
                    ),
                    sending ? null : () => preview(context, art(url, fit: BoxFit.contain)),
                    hint: '查看大图',
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: c.inset,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .38),
                  child: SingleChildScrollView(primary: false, child: _content(w)),
                ),
              if (unavailable || failed) ...[
                gap(10),
                label(
                  unavailable ? '该会话已不可用' : '未能确认发送，请检查聊天记录',
                  color: c.warningText,
                  size: 13,
                  lines: null,
                ),
              ],
              gap(14),
              dialogActions(
                context,
                secondary: '取消',
                primary: '发送',
                onConfirm: unavailable ? null : _send,
                busy: sending,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(Workspace w) {
    final m = widget.message;
    final c = context.c;
    if (m.card != null) return ContactCardContent(workspace: w, message: m, preview: true);
    if (m.sharedFiles.length > 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label('云盘分享 · 共 ${m.sharedFiles.length} 项', size: 13, color: c.muted),
          for (final file in m.sharedFiles) ...[
            gap(10),
            Row(
              children: [
                fileIcon(file, 32),
                gap(10),
                Expanded(
                  child: label(file.name, weight: medium, color: c.ink, lines: 2),
                ),
              ],
            ),
          ],
        ],
      );
    }
    final body = MessageContent(
      workspace: w,
      message: m,
      foreground: m.voice == null ? c.ink : c.link,
      playing: playing == m.id,
      progress: playProgress,
    );
    if (m.voice != null) {
      return hit(
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(child: body),
        ),
        sending ? null : () => play(m),
      );
    }
    if (m.sticker != null || m.stickerUrl != null) return Center(child: body);
    return body;
  }
}
