import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/app_version.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/im/session.dart';

const sessionId = 'user_a_b';
const chat = {'id': 'room', 'peerId': 'a', 'sessionId': sessionId};

/// An optional test-only adapter runs the same exchange against the local
/// Go service and desktop SQLite store. Ordinary CI is self-contained.
Future<List<Json>> exchange(Json body) async {
  final bridge = Platform.environment['LINYU_TEST_BRIDGE'];
  if (bridge == null) {
    final sent = {...body, 'id': '100', 'fromId': 'b', 'toId': 'a', 'sceneType': 'user'};
    return [
      sent,
      {
        ...sent,
        'id': '101',
        'fromId': 'a',
        'toId': 'b',
        'clientMsgId': 'other',
        'content': {'text': '桌面收到：${messageBody(sent)}'},
      },
    ];
  }
  final result = await Process.run(
    bridge,
    ['-test.run', r'^TestMobileExchange$', '-test.v'],
    environment: {'MOBILE_REQUEST': jsonEncode(body)},
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  expect(result.exitCode, 0, reason: '${result.stdout} ${result.stderr}');
  final line = (result.stdout as String).split('\n').singleWhere((s) => s.startsWith('DELIVERY='));
  final messages = (jsonDecode(line.substring(9)) as List<Object?>).cast<Json>();
  expect(messages.first['clientMsgId'], body['clientMsgId']);
  expect(messages.last['clientMsgId'], 'desktop-reply');
  return messages;
}

void main() {
  test('无法确认的消息持久化，同账号可恢复重试标识且不会被另一条覆盖', () async {
    final store = LocalStore(NativeDatabase.memory());
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    await server.close(force: true);
    final a = LiveSession(origin, store, platform: 'android')..userId = 'a';
    final b = LiveSession(origin, store, platform: 'android')..userId = 'a';
    try {
      await expectLater(a.sendText(sessionId, '重试', clientId: 'key'), throwsException);
      a.close();
      expect((await b.pending(sessionId))?.clientId, 'key');
      await expectLater(
        b.sendText(sessionId, '新消息', clientId: 'new'),
        throwsA(isA<ServiceError>()),
      );
      await b.discard(sessionId, 'unknown');
      expect((await b.pending(sessionId))?.text, '重试');
      await b.discard(sessionId, 'key');
      expect(await b.pending(sessionId), isNull);
    } finally {
      a.close();
      b.close();
      await store.close();
    }
  });
  test('登录、响应丢失后确认、桌面回传、重复推送、写入后 ACK 和账号隔离', () async {
    final db = LocalStore(NativeDatabase.memory());
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    final client = LiveSession(origin, db, platform: 'android');
    final socket = Completer<WebSocket>();
    final ack = Completer<void>();
    final checks = <String>[];
    late Json sent, response;
    var sends = 0;
    final subscription = server.listen((req) async {
      expect(req.headers.value('device'), 'mobile');
      if (req.uri.path == '/api/ws') {
        expect(req.headers.value('Authorization'), 'test-token');
        final wire = await WebSocketTransformer.upgrade(req);
        wire.listen((Object? raw) async {
          final event = jsonDecode(raw! as String) as Json;
          if (event['route'] == 'heartbeat' && !socket.isCompleted) socket.complete(wire);
          if (event['route'] == 'ack') {
            final data = await client.cached(sessionId);
            expect(messageBody(data.last), '桌面收到：来自手机');
            checks.add(event['seqId']! as String);
            if (checks.length == 2) ack.complete();
          }
        });
        return;
      }
      final raw = await utf8.decoder.bind(req).join();
      final body = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw) as Json;
      if (req.uri.path != '/api/auth/v1/login/pwd') {
        expect(req.headers.value('Authorization'), 'test-token');
      }
      Object? data;
      switch (req.uri.path) {
        case '/api/auth/v1/login/pwd':
          expect(body['platform'], 'android');
          expect(body['versionCode'], appBuildNumber);
          data = {'userId': 'b', 'token': 'test-token'};
        case '/api/basic/v1/chat/list':
          data = [chat];
        case '/api/basic/v1/message/send':
          sends++;
          expect(body['clientMsgId'], 'same-id');
          final rows = await exchange(body);
          sent = rows.first;
          response = rows.last;
          req.response.statusCode = 502;
          await req.response.close();
          return;
        case '/api/basic/v1/message/list':
          expect(body['clientMsgId'], 'same-id');
          data = [
            {...sent, 'fromId': 'c', 'id': '99'},
            sent,
          ];
        case '/api/basic/v1/message/page':
          expect(body['toId'], 'a');
          data = {
            'records': [
              sent,
              {...sent, 'sessionId': 'other', 'id': '102'},
            ],
          };
        case '/api/basic/v1/chat/mark-read':
          expect(body, {'chatId': 'room', 'lastReadId': response['id']});
        default:
          fail('意外请求 ${req.uri.path}');
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'code': 0, 'data': data}));
      await req.response.close();
    });
    try {
      await client.login('test', 'fixture');
      final ws = await socket.future.timeout(const Duration(seconds: 5));
      expect(await client.list('chat/list'), [chat]);
      await client.sendText(sessionId, '来自手机', clientId: 'same-id');
      expect(sends, 1);
      expect(await client.pending(sessionId), isNull);
      expect((await client.cached(sessionId)).single['id'], sent['id']);
      final events = <Json>[];
      final listener = client.events.listen(events.add);
      addTearDown(listener.cancel);
      for (final seq in ['one', 'two']) {
        ws.add(
          jsonEncode({
            'seqId': seq,
            'route': 'server',
            'device': 'mobile',
            'data': {'type': 'message', 'content': response},
          }),
        );
      }
      await ack.future.timeout(const Duration(seconds: 6));
      expect(checks, unorderedEquals(['one', 'two']));
      expect(events.map((e) => e['content']), [response]);
      final rows = await client.history(chat);
      expect(rows.map((e) => e['id']), [sent['id'], response['id']]);
      await client.markRead(chat, rows.last['id']! as String);
      expect(await db.read('demo'), isNull);
      final second = LiveSession(origin, db, platform: 'ios')..userId = 'another';
      expect(await second.cached(sessionId), isEmpty);
      second.close();
      await ws.close();
    } finally {
      client.close();
      await subscription.cancel();
      await server.close(force: true);
      await db.close();
    }
  });
}
