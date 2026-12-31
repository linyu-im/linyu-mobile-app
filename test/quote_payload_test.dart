import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/mapper.dart';
import 'package:linyu/im/media.dart';

import 'support/fixtures.dart';

void main() {
  const sourceId = '312345678912345678';
  const reply = <String, Object?>{
    'id': '312345678912345679',
    'sessionId': 'group1',
    'fromId': 'self',
    'msgType': 'text',
    'content': {'text': '收到'},
    'quoteMsgId': sourceId,
  };
  late LayoutSession api;
  late Mapper mapper;
  setUp(() {
    api = LayoutSession();
    mapper = Mapper(api);
    addTearDown(api.close);
  });

  test('加载旧页后恢复原消息，删除或跨会话时只保留引用 ID', () {
    final source = <String, Object?>{
      'id': sourceId,
      'sessionId': 'group1',
      'fromId': 'he',
      'msgType': 'text',
      'content': {'text': '周六\n 见'},
    };
    final missing = mapper.message(reply);
    expect(missing.quoteId, sourceId);
    expect(missing.quote, '原消息暂不可用');
    final restored = mapper.message(reply, context: {sourceId: source});
    expect(restored.quote, '周六 见');
    expect(mapper.message(source).author, 'he');
    expect(Message.fromJson(restored.toJson()).quoteId, sourceId);
    source['sessionId'] = 'group2';
    expect(mapper.message(reply, context: {sourceId: source}).quote, missing.quote);
    expect(mapper.message({...reply, 'status': 'failed'}).quoteId, sourceId);
  });

  test('特殊消息保留可读的引用摘要', () {
    String? preview(String type, Json body) => mapper
        .message(
          reply,
          context: {
            sourceId: {'msgType': type, 'content': body, 'sessionId': 'group1'},
          },
        )
        .quote;
    expect(preview('file', {'fileName': '周报.pdf'}), '[文件] 周报.pdf');
    expect(preview('ecard', {'userName': '小乔'}), '[名片] 小乔');
    expect(preview('voice', {'voiceDuration': '3'}), '[语音] 3″');
    expect(preview('image', {}), '[图片]');
    expect(preview('sticker', {'stickerName': '比心'}), '[表情] 比心');
    expect(
      preview('cloud_share', {
        'files': [
          {'shareName': 'a'},
          {'shareName': 'b'},
        ],
      }),
      '[云盘分享] a 等 2 个文件',
    );
  });

  test('文本和媒体使用顶层引用 ID，转发不携带原会话内容', () async {
    final state = await restore(api);
    final media = MediaApi(api);
    final message = mapper.message(reply);
    for (final m in [message, message.copyWith(image: 'https://test.invalid/a.png')]) {
      final payload = await media.payload(m, state);
      expect(payload['quoteMsgId'], sourceId);
      expect(payload.containsKey('quote'), isFalse);
      final forwarded = await media.payload(m.copyWith(quoteId: null), state);
      expect(forwarded.containsKey('quoteMsgId'), isFalse);
    }
  });
}
