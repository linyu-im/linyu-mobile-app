import 'package:linyu/core/models.dart';

/// Plain text for compact previews. A workspace resolves local display names
/// only. Never persist or send these locally annotated strings as a payload.
String messageSummary(Message message, {Workspace? workspace}) {
  final type = message.messageType;
  final text = message.text;
  if (message.voice != null || type == 'voice') {
    final seconds = message.voice ?? 0;
    return seconds > 0 ? '[语音] $seconds″' : '[语音]';
  }
  if (type == 'call_record') {
    // The mapper already resolves call status and duration for both call types.
    final parts = text.split(' · ');
    if (parts.length == 2) return '[${parts.first}] ${parts.last}';
    return text.isEmpty ? '[通话记录]' : text;
  }
  // The mobile mapper also supplies a file for a video or cloud share.
  if (type == 'video') return '[视频]';
  if (message.image != null || type == 'image') return '[图片]';
  if (message.cloud || message.sharedFiles.isNotEmpty || type == 'cloud_share') {
    final files = message.sharedFiles;
    final name = files.firstOrNull?.name ?? message.file?.name;
    if (name == null) return text.isEmpty ? '[云盘分享]' : text;
    return '[云盘分享] $name${files.length > 1 ? ' 等 ${files.length} 个文件' : ''}';
  }
  if (message.file case final file?) return '[文件] ${file.name}'.trimRight();
  if (message.card case final id?) {
    final contact = workspace?.peer(id);
    final name = contact != null && !contact.removed
        ? contact.label
        : text.replaceFirst('[名片]', '').trim();
    return '[名片] $name'.trimRight();
  }
  final index = message.sticker;
  if (index != null || message.stickerUrl != null || type == 'sticker') {
    final stickers = workspace?.stickers;
    final name = stickers != null && index != null && index >= 0 && index < stickers.length
        ? stickers[index]
        : text.replaceFirst('[表情]', '').trim();
    return '[表情] $name'.trimRight();
  }
  return text;
}
