import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/im/session.dart';

const _room = 'user_a_b';
const _chat = {'sessionId': _room, 'peerId': 'a'};

class _Transport extends LiveSession {
  _Transport(LocalStore db) : super('http://localhost', db, platform: 'android') {
    userId = 'b';
  }
  var count = 1;
  final cursors = <String>[];
  final sent = <Json>[];
  String? stopAfter;
  bool confirmDuringLookup = false;
  int? ownId;
  bool pushBetweenPages = false;
  final sizes = <int>[];
  Json row(int id) => {'id': '$id', 'sessionId': _room, 'fromId': id == ownId ? 'b' : 'a'};

  @override
  Future<Object?> post(String path, [Object? body]) async {
    final args = body! as Json;
    switch (path) {
      case 'basic/v1/message/page':
        final size = args['pageSize']! as int;
        sizes.add(size);
        if (pushBetweenPages && sizes.length == 2) count++;
        final start = count - ((args['page']! as int) - 1) * size;
        return {
          'totalPage': (count + size - 1) ~/ size,
          'records': [
            for (var i = start; i > 0 && i > start - size; i--)
              if (confirmDuringLookup && i == count)
                {...sent.single, 'fromId': 'b', 'id': '$i'}
              else
                row(i),
          ],
        };
      case 'basic/v1/message/list':
        if (confirmDuringLookup) {
          await history(_chat);
          throw DioException(requestOptions: RequestOptions(path: path));
        }
        final cursor = field(args, 'sinceMsgId');
        cursors.add(cursor);
        if (cursor == stopAfter) throw const ServiceError('断线');
        final after = int.tryParse(cursor) ?? 0;
        final end = after + (args['limit']! as int);
        return [for (var i = after + 1; i <= count && i <= end; i++) row(i)];
      case 'basic/v1/message/send':
        sent.add(args);
        if (confirmDuringLookup) throw DioException(requestOptions: RequestOptions(path: path));
        if (sent.length == 1) return <String, Object?>{};
        return {...args, 'fromId': 'b', 'id': '$count'};
      default:
        fail('意外请求 $path');
    }
  }
}

void main() {
  late LocalStore db;
  late _Transport client;
  setUp(() {
    db = LocalStore(NativeDatabase.memory());
    client = _Transport(db);
  });
  tearDown(() async {
    client.close();
    await db.close();
  });

  test('跨重启补齐多页消息，途中断线后从已提交批次继续，保留本地删除', () async {
    await client.history(_chat);
    client.close();
    client = _Transport(db)
      ..count = 460
      ..stopAfter = '201';
    await client.eraseHistory(_room, only: '2');
    await expectLater(client.history(_chat), throwsA(isA<ServiceError>()));
    expect(client.cursors, ['1', '201']);
    client.stopAfter = null;
    final rows = await client.history(_chat);
    expect(client.cursors, ['1', '201', '201', '401']);
    expect(rows.map((row) => row['id']), [
      for (var i = 1; i <= 460; i++)
        if (i != 2) '$i',
    ]);
    await client.history(_chat);
    expect(client.cursors.length, 4);
  });
  test('首次打开补齐超出首页的未读消息，不加载整段历史', () async {
    client.count = 350;
    final rows = await client.history({..._chat, 'unreadNum': 102});
    expect(rows.length, 150);
    expect(rows.first['id'], '201');
    expect(client.hasMoreHistory(_room), isTrue);
  });
  test('首次同步不计入本人消息、预览后的新消息及翻页重叠', () async {
    client
      ..count = 302
      ..ownId = 300
      ..pushBetweenPages = true;
    // First page includes 302 and 301 after the snapshot plus own 300.
    // Page two overlaps by one. Exactly 96 distinct incoming rows so far.
    final rows = await client.history({..._chat, 'unreadThrough': '300', 'unreadNum': 97});
    expect(client.sizes, [50, 50, 50]);
    expect(rows.map((row) => row['id']), [for (var i = 154; i <= 302; i++) '$i']);
  });
  test('首次大量未读按连续偏移量扩大批次', () async {
    client.count = 2500;
    final rows = await client.history({..._chat, 'unreadNum': 550});
    expect(client.sizes, [50, 50, 50, 50, 200, 200]);
    expect(rows.map((row) => row['id']), [for (var i = 1901; i <= 2500; i++) '$i']);
  });
  test('重试只发原始内容，保留草稿标记不上送', () async {
    const original = {
      'msgType': 'text',
      'content': {'text': '原内容'},
    };
    await expectLater(
      client.sendPayload(_room, '原内容', original, clientId: 'key', keepDraft: true),
      throwsA(isA<ServiceError>()),
    );
    client.close();
    client = _Transport(db)..sent.add({});
    expect((await client.pending(_room))?.keepDraft, isTrue);
    await client.sendPayload(_room, '原内容', {'msgType': 'file'}, clientId: 'key');
    expect(client.sent.last['content'], original['content']);
    expect(client.sent.last.containsKey('keepDraft'), isFalse);
    expect(await client.pending(_room), isNull);
  });
  test('发送和查证请求均超时，但同期已同步的本人回执仍算成功', () async {
    client.confirmDuringLookup = true;
    await client.sendText(_room, '收到', clientId: 'key');
    expect(client.sent.length, 1);
    expect((await client.cached(_room)).single['clientMsgId'], 'key');
    expect(await client.pending(_room), isNull);
  });

  test('仅有会话预览时清除记录，重启后旧分页不重现，新消息仍补齐', () async {
    await client.eraseHistory(_room, through: '130');
    client.close();
    client = _Transport(db)..count = 193;
    final rows = await client.history(_chat);
    expect(rows.map((row) => row['id']), [for (var i = 131; i <= 193; i++) '$i']);
    expect(client.cursors, ['130']);
    expect(await client.isHidden(_room, '41'), isTrue);
    expect(await client.isHidden(_room, '131'), isFalse);
    expect(await client.isHidden('other', '41'), isFalse);
    final oldPage = await client.history(_chat, page: 2);
    expect(oldPage, rows);
    expect(client.hasMoreHistory(_room), isFalse);
    final other = _Transport(db)..userId = 'other';
    addTearDown(other.close);
    expect(await other.isHidden(_room, '41'), isFalse);
    expect(await other.cached(_room), isEmpty);
    expect(await other.history(_chat), hasLength(1));
  });
  test('清除前已经到达但未展示的新消息不被误删，退出时才丢弃待确认发送', () async {
    client.count = 55;
    await client.history(_chat);
    await expectLater(client.sendText(_room, '待确认', clientId: 'key'), throwsA(isA<ServiceError>()));
    await client.eraseHistory(_room, through: '54');
    expect((await client.cached(_room)).single['id'], '55');
    expect((await client.pending(_room))?.clientId, 'key');
    await client.eraseHistory(_room, through: '55', discardPending: true);
    expect(await client.pending(_room), isNull);
    expect(await client.history(_chat), isEmpty);
    expect(client.hasMoreHistory(_room), isFalse);
  });
  test('恢复账号失败不会绑定错误用户，已登录连接不可切换身份，旧消息重放只 ACK', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final session = LiveSession('http://127.0.0.1:${server.port}', db, platform: 'android');
    final socket = Completer<WebSocket>();
    final ack = Completer<void>();
    final events = <Json>[];
    final listener = session.events.listen(events.add);
    final requests = server.listen((request) async {
      if (request.uri.path == '/api/ws') {
        final wire = await WebSocketTransformer.upgrade(request);
        wire.listen((Object? packet) {
          final event = jsonDecode(packet! as String) as Json;
          if (event['route'] == 'heartbeat' && !socket.isCompleted) socket.complete(wire);
          if (event['route'] == 'ack' && event['seqId'] == 'replayed') ack.complete();
        });
      } else {
        await request.drain<void>();
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': 0,
            'data': {'id': 'b'},
          }),
        );
        await request.response.close();
      }
    });
    try {
      await expectLater(session.resume('a', 'wrong'), throwsA(isA<ServiceError>()));
      expect(session.userId, isEmpty);
      expect(session.token, isEmpty);
      final restoring = session.resume('b', 'right');
      await expectLater(session.login('other', 'secret'), throwsA(isA<ServiceError>()));
      await restoring;
      final wire = await socket.future.timeout(const Duration(seconds: 5));
      expect(session.connected, isTrue);
      await expectLater(session.resume('a', 'wrong'), throwsA(isA<ServiceError>()));
      expect(session.userId, 'b');
      expect(session.token, 'right');
      await session.eraseHistory(_room, through: '55');
      wire.add(
        jsonEncode({
          'route': 'server',
          'seqId': 'replayed',
          'device': 'mobile',
          'data': {'type': 'message', 'content': client.row(50)},
        }),
      );
      await ack.future.timeout(const Duration(seconds: 5));
      expect(events, isEmpty);
      expect(await session.cached(_room), isEmpty);
      session.close();
      expect(session.connected, isFalse);
      await wire.close();
    } finally {
      session.close();
      await listener.cancel();
      await requests.cancel();
      await server.close(force: true);
    }
  });
}
