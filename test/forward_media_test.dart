import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/forward_preview.dart';
import 'package:linyu/im/mapper.dart';
import 'package:linyu/im/media.dart';
import 'package:linyu/im/session.dart';

import 'support/fixtures.dart';

void main() {
  late LayoutSession api;
  late Workspace state;

  setUp(() async {
    api = LayoutSession();
    addTearDown(api.close);
    state = await restore(api);
  });

  Json source(String kind, Json body) => {
    'id': '351',
    'sessionId': 'group1',
    'msgType': kind,
    'fromId': 'he',
    'content': body,
  };

  test('转发按原会话和消息 ID 保留媒体元数据，只发送对应类型的内容字段', () async {
    final cases = <String, Json>{
      'image': {'imgUrl': '/a', 'imgThumbUrl': '/a-small', 'imgName': '落日.jpg', 'imgSize': 4321},
      'video': {
        'videoUrl': '/b',
        'videoThumbUrl': '/b-small',
        'videoName': '山.mp4',
        'videoSize': 65432,
      },
      'file': {'fileUrl': '/c', 'fileSize': 123, 'fileName': '报告', 'fileType': 'pdf'},
      'sticker': {'stickerId': 'custom-3', 'stickerName': '起床啦', 'stickerUrl': '/d'},
      'voice': {'voiceUrl': '/e', 'voiceDuration': '5'},
    };
    for (final entry in cases.entries) {
      final input = {...entry.value, 'neverForward': true};
      if (entry.key == 'video') input['VideoThumbUrl'] = input.remove('videoThumbUrl');
      final row = source(entry.key, input);
      api.historyByRoom['group1'] = [row];
      final message = Mapper(api).message(row);
      expect(canForward(message), isTrue);
      if (entry.key == 'video') expect(message.file!.image, '${api.origin}/b-small');
      expect(await MediaApi(api).payload(message, state, sourceSession: 'group1'), {
        'msgType': entry.key,
        'content': entry.value,
      });
    }
  });

  test('原会话未缓存或内容地址不同时不混用图片元数据', () async {
    final row = source('image', {'imgUrl': '/a.jpg?t=1'});
    final message = Mapper(api).message(row);
    api.historyByRoom['group1'] = [
      source('image', {'imgUrl': '/different', 'imgName': '错误文件名'}),
      {
        ...row,
        'sessionId': 'user1',
        'content': {'imgUrl': '/a.jpg?t=1', 'imgSize': 456},
      },
    ];
    for (final room in ['group1', 'empty']) {
      final payload = await MediaApi(api).payload(message, state, sourceSession: room);
      final content = payload['content']! as Json;
      expect(content['imgName'], 'a.jpg');
      expect(content['imgSize'], 0);
      expect(content['imgUrl'], message.image);
    }
  });

  test('未缓存的贴纸保留名称，丢失媒体内容时拒绝发送占位文本', () async {
    final sticker = Mapper(
      api,
    ).message(source('sticker', {'stickerUrl': '/sticker', 'stickerName': '好的'}));
    final media = MediaApi(api);
    final payload = await media.payload(sticker, state);
    expect((payload['content']! as Json)['stickerName'], '好的');
    for (final type in ['image', 'video', 'voice', 'sticker', 'file']) {
      final m = Mapper(api).message(source(type, {}));
      expect(canForward(m), isFalse);
      await expectLater(media.payload(m, state), throwsA(isA<ServiceError>()));
    }
  });
}
