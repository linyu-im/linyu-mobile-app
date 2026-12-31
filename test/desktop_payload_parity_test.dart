import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/forward_preview.dart';
import 'package:linyu/im/mapper.dart';
import 'package:linyu/im/media.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';

void main() {
  late Mapper mapper;
  late MediaApi media;
  late Workspace state;
  setUp(() async {
    final api = LayoutSession();
    addTearDown(api.close);
    mapper = Mapper(api);
    media = MediaApi(api);
    state = await restore(api);
  });

  Message receive(String type, Json body) => mapper.message({
    'id': '1234',
    'sessionId': 'user1',
    'fromId': 'he',
    'msgType': type,
    'content': body,
  });

  test('桌面云盘分享含文件夹和无扩展名文件，重启后转发保留各自类型和大小', () async {
    const files = [
      {'shareName': '项目.1', 'spaceFileId': '5', 'isDir': true, 'fileType': 'folder', 'fileSize': 0},
      {'shareName': '日报', 'spaceFileId': '6', 'isDir': false, 'fileType': 'pdf', 'fileSize': 12345},
    ];
    final source = receive('cloud_share', {'files': files});
    final cached = Message.fromJson(jsonDecode(jsonEncode(source)) as Json);
    final forwarded = await media.payload(cached, state);
    expect(forwarded['content'], {'files': files});
    expect(cached.sharedFiles.last.kind, 'pdf');
  });

  test('普通文件没有扩展名时保留桌面 MIME，扩展名与类型冲突时图标优先用扩展名', () async {
    const body = {
      'fileName': '报告',
      'fileType': 'application/pdf',
      'fileSize': 987,
      'fileUrl': 'https://test.invalid/r',
    };
    final file = receive('file', body);
    expect(file.file!.kind, 'pdf');
    expect((await media.payload(file, state))['content'], body);
    expect(receive('file', {...body, 'fileName': '照片.PNG'}).file!.kind, 'img');
  });

  test('无类型的旧缓存和本地新文件按桌面规则取扩展名，不把文件名当后缀', () async {
    for (final (name, expected) in [
      ('README', ''),
      ('.config', ''),
      ('方案.', ''),
      ('方案.PDF', 'pdf'),
    ]) {
      final file = DriveFile.fromJson({
        'id': '7',
        'name': name,
        'size': '1 KB',
        'kind': 'txt',
        'url': 'https://test.invalid/u',
      });
      final payload = await media.payload(Message(id: 1, text: '', file: file), state);
      expect((payload['content']! as Json)['fileType'], expected, reason: name);
    }
  });

  test('桌面把视频地址兼作缩略图时不展示假封面，保留视频本身及独立封面', () {
    const video = {'videoName': '旅途.mp4', 'videoUrl': '/clip.mp4', 'videoSize': 512};
    for (final key in ['VideoThumbUrl', 'videoThumbUrl']) {
      final file = receive('video', {...video, key: '/clip.mp4'}).file!;
      expect(file.image, isNull);
      expect(file.url, 'https://test.invalid/clip.mp4');
      expect(
        receive('video', {...video, key: '/cover.jpg'}).file!.image,
        'https://test.invalid/cover.jpg',
      );
    }
  });

  test('历史媒体地址无效、云盘结构不完整时仍能载入会话且不能误转发', () async {
    for (final (type, body) in <(String, Json)>[
      ('image', {'imgUrl': 'http://[broken'}),
      ('voice', {'voiceUrl': '  ', 'voiceDuration': '4'}),
      ('cloud_share', {'files': 'unexpected'}),
      (
        'cloud_share',
        {
          'files': [
            {'spaceFileId': '1', 'shareName': '正常'},
            {'shareName': '缺少标识'},
          ],
        },
      ),
    ]) {
      final message = receive(type, body);
      expect(canForward(message), isFalse, reason: type);
      await expectLater(media.payload(message, state), throwsA(isA<ServiceError>()));
    }
  });

  test('特殊字段混入其他消息时不覆盖正文或意外转发为附件', () async {
    final text = receive('text', {
      'text': '正文',
      'imgUrl': '/a.png',
      'voiceUrl': '/b',
      'stickerUrl': '/c',
      'stickerId': 'bird-3',
    });
    expect(text.image, isNull);
    expect(text.sticker, isNull);
    expect(text.stickerUrl, isNull);
    expect(text.voicePath, isNull);
    expect(await media.payload(text, state), {
      'msgType': 'text',
      'content': {'text': '正文'},
    });
  });
}
