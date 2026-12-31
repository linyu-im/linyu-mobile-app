import 'package:linyu/core/models.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/platform/picker.dart';
import 'package:lpinyin/lpinyin.dart';

List<Json> rows(Object? data) => (data as List<Object?>? ?? []).whereType<Json>().toList();
int number(Object? n) => int.tryParse(n?.toString() ?? '') ?? 0;
String timestamp(Json m) {
  final date = field(m, 'createdAt');
  if (date.length < 16) return date;
  final now = DateTime.now().toIso8601String().substring(0, 10);
  return date.startsWith(now) ? date.substring(11, 16) : date.substring(5, 10);
}

String firstValue(List<String> choices) =>
    choices.firstWhere((v) => v.trim().isNotEmpty, orElse: () => '');
const visibility = {'公开': 'all', '仅自己可见': 'private', '部分好友可见': 'include', '部分好友不可见': 'exclude'};
String fileExtension(String name) {
  final base = name.trim().split(RegExp(r'[/\\]')).last;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return '';
  return base.substring(dot + 1).toLowerCase();
}

String? _extensionKind(String extension) => switch (extension) {
  'jpg' || 'jpeg' || 'png' || 'webp' || 'gif' || 'heic' || 'bmp' || 'avif' => 'img',
  'doc' || 'docx' => 'docx',
  'xlsx' || 'xls' => 'xlsx',
  'pdf' => 'pdf',
  'mov' || 'mp4' => 'video',
  'txt' => 'txt',
  _ => null,
};

String fileKind(String name, {String fileType = ''}) {
  final type = fileType.split(';').first.trim().toLowerCase();
  return _extensionKind(fileExtension(name)) ??
      _extensionKind(type) ??
      switch (type) {
        'application/pdf' => 'pdf',
        'application/msword' ||
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document' => 'docx',
        'application/vnd.ms-excel' ||
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' => 'xlsx',
        _ when type.startsWith('image/') => 'img',
        _ when type.startsWith('video/') => 'video',
        _ => 'txt',
      };
}

List<Json> _cloudFiles(Json body) {
  final files = body['files'];
  if (files is! List<Object?> || !files.every((item) => item is Json)) return const [];
  return files.cast<Json>();
}

class Mapper {
  Mapper(this.client);
  final LiveSession client;
  String user(String id) => id == client.userId ? 'me' : id;
  String serverId(String id) => id == 'me' ? client.userId : id;
  String url(String value) {
    if (value.trim().isEmpty) return '';
    final path = Uri.tryParse(value.trim());
    if (path == null) return '';
    final uri = Uri.tryParse(client.origin)?.resolveUri(path);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return '';
    }
    return uri.toString();
  }

  Peer peer(Json data, {Peer? previous, bool group = false, bool guest = false}) {
    final id = user(
      firstValue([field(data, 'peerId'), field(data, 'userIdOverride'), field(data, 'id')]),
    );
    final name = firstValue([
      field(data, 'groupName'),
      field(data, 'username'),
      field(data, 'name'),
      field(data, 'peerName'),
      previous?.name ?? '',
      field(data, 'account'),
      id,
    ]);
    final tag = firstValue([field(data, 'remark'), field(data, 'peerRemark')]);
    final initial = PinyinHelper.getShortPinyin((tag.isEmpty ? name : tag)).toUpperCase();
    final p = previous ?? Peer(id: id, name: name, hidden: true);
    final image = firstValue([field(data, 'avatar'), field(data, 'peerAvatar')]);
    return p.copyWith(
      id: id,
      accountKey: serverId(id),
      name: name,
      account: firstValue([field(data, 'account'), field(data, 'groupNumber'), p.account]),
      letter: RegExp('^[A-Z]').hasMatch(initial) ? initial[0] : '#',
      guest: guest,
      removed: false,
      avatarUrl: image.isEmpty ? p.avatarUrl : url(image),
      remark: data.containsKey('remark') || data.containsKey('peerRemark') ? tag : p.remark,
      tag: field(data, 'tag'),
      signature: data.containsKey('signature') ? field(data, 'signature') : p.signature,
      mood: data.containsKey('emotionName')
          ? firstValue([field(data, 'emotionName'), 'nothing'])
          : p.mood,
      description: data.containsKey('describe') ? field(data, 'describe') : p.description,
      memberCount: number(data['groupMemberNum'] ?? data['memberNum'] ?? p.memberCount),
      pinned: (data['isTop'] ?? data['peerIsTop'] ?? p.pinned) as bool,
      muted: (data['isMute'] ?? data['peerIsMute'] ?? p.muted) as bool,
      members: group ? p.members ?? [] : null,
    );
  }

  DriveFile file(Json f, {bool shared = false, bool video = false}) {
    final name = firstValue([field(f, 'fileName'), field(f, 'shareName'), '文件']);
    final link = url(firstValue([field(f, 'physicalStoragePath'), field(f, 'fileUrl')]));
    final bytes = number(f['fileSize']);
    final type = field(f, 'fileType').trim();
    final kind = video ? 'video' : fileKind(name, fileType: type);
    final cover = video
        ? url(firstValue([field(f, 'videoThumbUrl'), field(f, 'VideoThumbUrl')]))
        : '';
    // The desktop editor uses the video URL itself if no poster was uploaded.
    final hasCover =
        cover.isNotEmpty &&
        (cover != link || _extensionKind(fileExtension(Uri.parse(cover).path)) == 'img');
    return DriveFile(
      id: field(f, shared ? 'spaceFileId' : 'id'),
      name: name,
      size: bytesText(bytes),
      kind: kind,
      fileType: type.isEmpty ? null : type,
      exactBytes: bytes,
      url: link.isEmpty ? null : link,
      image: hasCover
          ? cover
          : kind == 'img' && link.isNotEmpty
          ? link
          : null,
      directory: f['isDir'] == true,
      parent: firstValue([field(f, 'parentId'), 'root']),
      folder: field(f, 'path'),
    );
  }

  // Replies carry only the original server ID. Derive a fresh, non-recursive
  // preview from the current history so loading or deleting a page updates it.
  String _quotePreview(Json reply, Json? source) {
    const missing = '原消息暂不可用';
    if (source == null ||
        source['sessionId'] != reply['sessionId'] ||
        source['status'] == 'failed') {
      return missing;
    }
    final body = source['content'] is Json ? source['content']! as Json : <String, Object?>{};
    final files = source['msgType'] == 'cloud_share' ? _cloudFiles(body) : const <Json>[];
    final summary = switch (source['msgType']) {
      'file' => '[文件] ${field(body, 'fileName')}',
      'ecard' => '[名片] ${field(body, 'userName')}',
      'cloud_share' =>
        '[云盘分享] ${field(files.firstOrNull, 'shareName')}'
            '${files.length > 1 ? ' 等 ${files.length} 个文件' : ''}',
      'sticker' => '[表情] ${field(body, 'stickerName')}',
      'voice' when number(body['voiceDuration']) > 0 => '[语音] ${number(body['voiceDuration'])}″',
      _ => messageBody(source),
    };
    final text = summary.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? missing : text;
  }

  Message message(Json m, {Map<String, Json> context = const {}}) {
    final body = m['content'] is Json ? m['content']! as Json : <String, Object?>{};
    final type = field(m, 'msgType');
    final original = field(m, 'quoteMsgId').trim();
    final quoteId = original.isEmpty || original == field(m, 'id') ? null : original;
    final quote = quoteId == null ? null : _quotePreview(m, context[quoteId]);
    if (m['status'] == 'failed') {
      return Message(
        id: number(m['id']),
        remoteId: field(m, 'id'),
        text: '[发送失败] ${messageBody(m)}',
        quoteId: quoteId,
        quote: quote,
        mine: true,
        sentAt: timestamp(m),
      );
    }
    final author = user(field(m, 'fromId'));
    final created = field(m, 'createdAt');
    final cloud = type == 'cloud_share';
    final bundle = cloud ? _cloudFiles(body) : <Json>[];
    final shared = bundle.firstOrNull;
    final fileData =
        shared ??
        (type == 'video'
            ? <String, Object?>{
                'videoThumbUrl': body['videoThumbUrl'],
                'VideoThumbUrl': body['VideoThumbUrl'],
                'fileName': body['videoName'] ?? '视频.mp4',
                'fileSize': body['videoSize'],
                'fileUrl': body['videoUrl'],
              }
            : type == 'file'
            ? body
            : null);
    final link = type == 'image' ? url(field(body, 'imgUrl')) : '';
    final voice = type == 'voice' ? url(field(body, 'voiceUrl')) : '';
    final sticker = type == 'sticker' ? url(field(body, 'stickerUrl')) : '';
    final card = field(body, 'userId');
    final targets = body['mentions'] ?? m['mentions'];
    final title = switch (type) {
      'ecard' => '[名片] ${field(body, 'userName')}',
      'file' => '[文件] ${field(body, 'fileName')}',
      'cloud_share' => '[云盘分享] ${field(shared, 'shareName')}',
      'sticker' => '[表情] ${field(body, 'stickerName')}',
      _ => messageBody(m),
    };
    return Message(
      id: number(m['id']),
      remoteId: field(m, 'id'),
      text: title,
      mentions: [
        if (type == 'text' && targets is List<Object?>)
          for (final target in targets.whereType<Json>())
            if (target['mentionType'] == 'user' && field(target, 'id').isNotEmpty)
              user(field(target, 'id')),
      ],
      mine: author == 'me',
      messageType: type,
      author: author == 'me' ? null : author,
      sentAt: timestamp(m),
      day: created.length >= 10 ? created.substring(0, 10) : '',
      clock: created.length >= 16 ? created.substring(11, 16) : '',
      image: link.isEmpty ? null : link,
      voicePath: voice.isEmpty ? null : voice,
      voice: type == 'voice' ? number(body['voiceDuration']) : null,
      sticker:
          type == 'sticker' && RegExp(r'^bird-([0-9]|1[01])$').hasMatch(field(body, 'stickerId'))
          ? int.tryParse(field(body, 'stickerId').substring(5))
          : null,
      stickerUrl: sticker.isEmpty ? null : sticker,
      card: type == 'ecard' && card.isNotEmpty ? user(card) : null,
      file: fileData == null
          ? null
          : file({...fileData, if (!cloud) 'id': m['id']}, shared: cloud, video: type == 'video'),
      cloud: cloud,
      sharedFiles: [for (final item in bundle) file(item, shared: true)],
      quoteId: quoteId,
      quote: quote,
    );
  }

  Moment moment(Json item) {
    final m = item['moment']! as Json;
    final likerIds = <String>{
      for (final like in rows(item['likes']))
        if (field(like, 'userId').trim().isNotEmpty) user(field(like, 'userId')),
    }.toList();
    final media = rows(m['mediaType']).indexed.toList();
    // Older media may not have a sort key. Keep their original positions,
    // and use the source order as a stable tie-breaker.
    media.sort((a, b) {
      final x = int.tryParse(field(a.$2, 'sort')) ?? a.$1;
      final y = int.tryParse(field(b.$2, 'sort')) ?? b.$1;
      return x == y ? a.$1.compareTo(b.$1) : x.compareTo(y);
    });
    final urls = media.map((o) => url(field(o.$2, 'url'))).where((e) => e.isNotEmpty).toList();
    return Moment(
      id: number(m['id']),
      who: user(field(m, 'userId')),
      text: field(m, 'textContent'),
      audience:
          visibility.entries
              .where((entry) => entry.value == (m['VisibleType'] ?? m['visibleType']))
              .firstOrNull
              ?.key ??
          '公开',
      images: urls,
      image: urls.firstOrNull,
      time: timestamp(m),
      likerIds: likerIds,
      count: likerIds.length,
      liked: likerIds.contains('me'),
      comments: [
        for (final c in rows(item['comments']))
          Reply(
            id: field(c, 'id'),
            who: user(field(c, 'userId')),
            text: field(c, 'content'),
            time: timestamp(c),
            replyTo: field(c, 'replyUserId').isEmpty ? null : user(field(c, 'replyUserId')),
          ),
      ],
    );
  }
}
