import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:linyu/core/contact_card.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/mapper.dart';
import 'package:linyu/im/session.dart';

const drivePath = 'cloud-drive/v1/space/user';

List<DriveFile> cloudAttachments(Message message) {
  final files = message.sharedFiles.isEmpty ? [?message.file] : message.sharedFiles;
  if (files.any((file) => file.id.trim().isEmpty)) return const [];
  return files;
}

class MediaApi {
  MediaApi(this.client);
  final LiveSession client;
  Future<String> upload(String path, {String endpoint = 'storage/upload'}) async {
    final data = FormData.fromMap({'file': await MultipartFile.fromFile(path)});
    return await client.post('basic/v1/$endpoint', data) as String;
  }

  Future<String> uploadFile(
    File file,
    String name, {
    String? folder,
    void Function(double progress)? progress,
  }) async {
    final drive = folder != null;
    final path = drive ? '$drivePath/upload' : 'basic/v1/message/file';
    final bytes = await file.length();
    if (bytes == 0) throw const ServiceError('不能上传空文件');
    final hash = (await sha256.bind(file.openRead()).first).toString();
    // Keep the byte ranges in sync with the desktop DEFAULT_FILE_CHUNK_SIZE.
    const chunk = 5 * 1024 * 1024;
    final count = (bytes + chunk - 1) ~/ chunk;
    final info = {
      'fileName': name,
      'fileHash': hash,
      'fileSize': bytes,
      'totalChunk': count,
      if (drive) 'chunkSize': chunk,
      if (drive) 'parentId': folder,
    };
    final done = <String>{};
    if (drive) {
      final check = await client.post('$path/check', info) as Json;
      if (check['uploaded'] == true) {
        progress?.call(1);
        return '';
      }
      // Old servers report bare indices, potentially from 4 MiB mobile uploads.
      if (check['chunkSize'] == chunk) {
        done.addAll((check['uploadedChunks'] as List<Object?>? ?? []).map((e) => e.toString()));
      }
    }
    for (var i = 0; i < count; i++) {
      final begin = chunk * i, end = min(begin + chunk, bytes);
      if (!done.contains('$i')) {
        final data = FormData.fromMap({
          'fileHash': hash,
          'chunkIndex': '$i',
          'fileName': name,
          'file': MultipartFile.fromStream(
            () => file.openRead(begin, end),
            end - begin,
            filename: name,
          ),
        });
        await client.post('$path/${drive ? 'chunk' : 'upload'}', data);
      }
      progress?.call(end / bytes);
    }
    return await client.post('$path/merge', info) as String;
  }

  // The display model doesn't retain original filenames, thumbnail URLs or
  // external sticker IDs. Recover just those fields from the selected room,
  // never the old envelope, mentions or reply chain.
  Future<Json?> _sourceMedia(Message m, String? session) async {
    if (session == null || session.isEmpty || m.remoteId == null || m.remoteId!.isEmpty) {
      return null;
    }
    final source = switch (m.messageType) {
      'image' => ('imgUrl', m.image),
      'video' => ('videoUrl', m.file?.url),
      'sticker' => ('stickerUrl', m.stickerUrl),
      'voice' => ('voiceUrl', m.voicePath),
      'file' => ('fileUrl', m.file?.url),
      _ => null,
    };
    if (source == null || source.$2 == null) return null;
    final messages = await client.cached(session);
    for (final row in messages.reversed) {
      if (row['sessionId'] != session ||
          field(row, 'id') != m.remoteId ||
          row['msgType'] != m.messageType ||
          row['status'] == 'failed') {
        continue;
      }
      final body = row['content'];
      if (body is Json && Mapper(client).url(field(body, source.$1)) == source.$2) return body;
    }
    return null;
  }

  Future<Json> payload(Message m, Workspace state, {String? sourceSession}) async {
    var type = 'text';
    Json content = {'text': m.text};
    final f = m.file;
    final original = await _sourceMedia(m, sourceSession);
    if (m.card != null) {
      type = 'ecard';
      content = {
        'userId': m.card == 'me' ? client.userId : m.card,
        'userName': publicCardName(m, state.peer(m.card!)),
      };
    } else if (m.cloud) {
      final files = cloudAttachments(m);
      if (files.isEmpty) throw const ServiceError('云盘分享内容不完整');
      type = 'cloud_share';
      content = {
        'files': [
          for (final f in files)
            {
              'shareName': f.name,
              'spaceFileId': f.id,
              'fileSize': f.bytes,
              'fileType': f.directory
                  ? 'folder'
                  : (f.fileType?.trim().toLowerCase() ?? fileExtension(f.name)),
              'isDir': f.directory,
            },
        ],
      };
    } else if (m.messageType == 'video') {
      if (f == null || ((f.url ?? '').isEmpty && (f.localPath ?? '').isEmpty)) {
        throw const ServiceError('视频已不可用');
      }
      final local = (f.url ?? '').isEmpty;
      final url = local ? await uploadFile(File(f.localPath!), f.name) : f.url;
      final thumbnail = local && f.image != null ? await upload(f.image!) : f.image;
      type = 'video';
      content = {
        'videoUrl': original?['videoUrl'] ?? url,
        // Go serializes the initial V in uppercase, the desktop app uses lowercase.
        'videoThumbUrl':
            original?['videoThumbUrl'] ?? original?['VideoThumbUrl'] ?? thumbnail ?? '',
        'videoName': f.name,
        'videoSize': f.bytes,
      };
    } else if (f != null) {
      if ((f.url ?? '').isEmpty && (f.localPath ?? '').isEmpty) {
        throw const ServiceError('文件已不可用');
      }
      final link = original?['fileUrl'] ?? f.url ?? await uploadFile(File(f.localPath!), f.name);
      type = 'file';
      content = {
        'fileUrl': link,
        'fileName': f.name,
        'fileSize': f.bytes,
        'fileType': original?['fileType'] ?? f.fileType ?? fileExtension(f.name),
      };
    } else if (m.sticker != null || m.stickerUrl != null) {
      type = 'sticker';
      final i = m.sticker;
      String? link = m.stickerUrl;
      if (link == null && i != null) {
        final image = await rootBundle.load('assets/sticker/$i.png');
        link =
            await client.post(
                  'basic/v1/storage/upload',
                  FormData.fromMap({
                    'file': MultipartFile.fromBytes(
                      image.buffer.asUint8List(),
                      filename: 'bird-$i.png',
                    ),
                  }),
                )
                as String;
      }
      final stickerName = i == null || i >= state.stickers.length
          ? m.text.replaceFirst(RegExp(r'^\[表情\]\s*'), '')
          : state.stickers[i];
      content = {
        'stickerId': original?['stickerId'] ?? (i == null ? '' : 'bird-$i'),
        'stickerUrl': original?['stickerUrl'] ?? link,
        'stickerName': original?['stickerName'] ?? stickerName,
      };
    } else if (m.image != null) {
      final source = m.image!;
      final remote = source.startsWith('http');
      final link = original?['imgUrl'] ?? (remote ? source : await upload(source));
      final path = remote ? Uri.parse(source).path : source;
      type = 'image';
      content = {
        'imgUrl': link,
        'imgThumbUrl': original?['imgThumbUrl'] ?? link,
        'imgSize': original?['imgSize'] ?? (remote ? 0 : await File(source).length()),
        'imgName': original?['imgName'] ?? path.split(RegExp(r'[/\\]')).last,
      };
    } else if (m.voicePath != null) {
      final path = m.voicePath!;
      type = 'voice';
      content = {
        'voiceUrl': original?['voiceUrl'] ?? (path.startsWith('http') ? path : await upload(path)),
        'voiceDuration': '${m.voice ?? 0}',
      };
    } else if (m.voice != null || (m.messageType != null && m.messageType != 'text')) {
      throw const ServiceError('这条消息暂不支持转发');
    }
    return {
      'msgType': type,
      'content': content,
      if (m.quoteId?.trim().isNotEmpty ?? false) 'quoteMsgId': m.quoteId!.trim(),
      if (m.mentions.isNotEmpty)
        'mentions': [
          for (final id in m.mentions) {'id': id, 'mentionType': 'user'},
        ],
    };
  }
}

Future<Response<ResponseBody>> downloadFile(String url) async {
  final uri = Uri.parse(url);
  if (!['https', 'http'].contains(uri.scheme) || uri.userInfo.isNotEmpty) {
    throw const ServiceError('无效的文件地址');
  }
  // Storage URLs may point at a separate host. Never forward account credentials.
  return Dio().get<ResponseBody>(url, options: Options(responseType: ResponseType.stream));
}
