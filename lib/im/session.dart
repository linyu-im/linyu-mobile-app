import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:linyu/core/app_version.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';

class ServiceError implements Exception {
  const ServiceError(this.description);
  final String description;
}

/// The retry identity is immutable, including after an application restart.
class PendingText {
  const PendingText(this.clientId, this.text, this.payload, {this.keepDraft = false});
  final Json payload;
  final String clientId, text;
  final bool keepDraft;
}

String field(Json? data, String key) => data?[key]?.toString() ?? '';
String titleOf(Json item) {
  for (final key in [
    'peerRemark',
    'remark',
    'peerName',
    'username',
    'groupName',
    'name',
    'peerId',
  ]) {
    if (field(item, key).isNotEmpty) return field(item, key);
  }
  return '会话';
}

String messageBody(Json item) {
  final content = item['content'];
  if (item['msgType'] == 'call_record' && content is Json) {
    final type = content['callType'] == 'video' ? '视频' : '语音';
    final seconds = int.tryParse(field(content, 'duration')) ?? 0;
    final status = switch (content['callStatus']) {
      'ended' => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
      'missed' => '未接听',
      'canceled' => '已取消',
      'rejected' => '已拒绝',
      _ => '已结束',
    };
    return '$type通话 · $status';
  }
  if (content is Json && content['text'] is String) return field(content, 'text');
  return switch (item['msgType']) {
    'image' => '[图片]',
    'file' => '[文件]',
    'voice' => '[语音]',
    'sticker' => '[表情]',
    'video' => '[视频]',
    'cloud_share' => '[云盘分享]',
    'call_record' => '[通话记录]',
    _ => '[暂不支持的消息]',
  };
}

/// Server data is never merged into the offline example workspace.
class LiveSession {
  LiveSession(this.origin, this.store, {required this.platform})
    : _http = Dio(
        BaseOptions(
          baseUrl: origin,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 20),
          followRedirects: false,
          headers: {'device': 'mobile', 'Accept-Language': 'zh'},
        ),
      );
  final String origin, platform;
  final LocalStore store;
  final Dio _http;
  final _updates = StreamController<void>.broadcast();
  Stream<void> get updates => _updates.stream;
  String userId = '';
  String loginAccount = '';
  String _key(String session) => jsonEncode([origin, userId, session]);
  String _outboxKey(String session) => jsonEncode([origin, userId, session, 'outbox']);
  String _syncKey(String session) => jsonEncode([origin, userId, session, 'synced']);
  String _clearedKey(String session) => jsonEncode([origin, userId, session, 'clearedThrough']);

  Future<PendingText?> pending(String session) async {
    final body = await store.read(_outboxKey(session));
    if (body == null || body.isEmpty) return null;
    final entry = jsonDecode(body) as Json;
    return PendingText(
      field(entry, 'clientMsgId'),
      field(entry, 'text'),
      (entry['payload'] as Json?) ??
          {
            'msgType': 'text',
            'content': {'text': entry['text']},
          },
      keepDraft: entry['keepDraft'] == true,
    );
  }

  Future<void> discard(String session, String clientId) => store.transaction(() async {
    if ((await pending(session))?.clientId == clientId) {
      await store.write(_outboxKey(session), '');
    }
  });
  final _events = StreamController<Json>.broadcast();
  Stream<Json> get events => _events.stream;
  final _seen = <String>{};
  bool _closed = false;
  IOWebSocketChannel? _socket;
  HttpClient? _handshake;
  StreamSubscription<Object?>? _frames;
  Timer? _pulse, _reconnect;
  int _attempt = 0;
  final _instance = const Uuid().v4();
  DateTime _lastFrame = DateTime.now();
  bool get connected => _socket != null;
  void Function()? expired;
  String get token => _http.options.headers['Authorization'] as String? ?? '';
  bool _authenticating = false;
  void _beginAuth() {
    if (_closed || _authenticating || userId.isNotEmpty) {
      throw const ServiceError('请使用新的登录会话');
    }
    _authenticating = true;
  }

  Future<void> resume(String id, String credential) async {
    if (id.isEmpty || credential.isEmpty) throw const ServiceError('登录信息不完整');
    _beginAuth();
    try {
      _http.options.headers['Authorization'] = credential;
      final profile = await post('basic/v1/user/current/info') as Json;
      if (_closed) throw const ServiceError('登录已结束');
      if (profile['id'] != id) throw const ServiceError('账号信息不匹配');
      userId = id;
      loginAccount = field(profile, 'account').trim();
      unawaited(_connect());
    } finally {
      if (userId.isEmpty) _http.options.headers.remove('Authorization');
      _authenticating = false;
    }
  }

  Future<Object?> post(String path, [Object? body]) async {
    if (_closed) throw const ServiceError('登录已结束');
    late final Response<Json> response;
    try {
      response = await _http.post<Json>('/api/$path', data: body);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 && userId.isNotEmpty) expired?.call();
      rethrow;
    }
    final result = response.data;
    if (result?['code'] == 401 && userId.isNotEmpty) expired?.call();
    if (result == null || result['code'] != 0) {
      throw ServiceError(field(result, 'msg').isEmpty ? '服务暂不可用' : field(result, 'msg'));
    }
    return result['data'];
  }

  Future<void> login(String account, String password) async {
    _beginAuth();
    try {
      final result =
          await post('auth/v1/login/pwd', {
                'account': account,
                'password': password,
                'platform': platform,
                'versionCode': const int.fromEnvironment(
                  'VERSION_CODE',
                  defaultValue: appBuildNumber,
                ),
              })
              as Json;
      if (_closed) throw const ServiceError('登录已结束');
      final id = field(result, 'userId');
      final token = field(result, 'token');
      if (token.isEmpty || id.isEmpty) throw const ServiceError('登录响应缺少用户标识');
      userId = id;
      final canonical = field(result, 'account').trim();
      loginAccount = canonical.isEmpty ? account.trim() : canonical;
      _http.options.headers['Authorization'] = token;
      unawaited(_connect());
    } finally {
      _authenticating = false;
    }
  }

  Future<List<Json>> list(String path, [Json? body]) async =>
      ((await post('basic/v1/$path', body)) as List<Object?>? ?? []).cast<Json>();
  Future<Json> createChat(Json contact, bool group) async =>
      await post('basic/v1/chat/create', {
            'peerId': contact['peerId'],
            'sceneType': group ? 'group' : 'user',
          })
          as Json;

  bool _contactChanges = false;
  bool takeContactChanges() {
    final dirty = _contactChanges;
    _contactChanges = false;
    return dirty;
  }

  void _changed() {
    if (!_closed) _updates.add(null);
  }

  Future<void> _connect() async {
    if (_closed || _socket != null || _handshake != null) return;
    final uri = Uri.parse(origin).replace(
      scheme: origin.startsWith('https:') ? 'wss' : 'ws',
      path: '/api/ws',
      queryParameters: {'instance': _instance, 'attempt': '${++_attempt}'},
    );
    // Future.timeout alone leaves the upgrade running. A late connection
    // could replace the next mobile session on the server.
    final handshake = _handshake = HttpClient();
    try {
      final socket = IOWebSocketChannel.connect(
        uri,
        customClient: handshake,
        headers: {'device': 'mobile', 'Authorization': _http.options.headers['Authorization']},
        connectTimeout: const Duration(seconds: 8),
      );
      await socket.ready;
      if (_closed) {
        await socket.sink.close();
        return;
      }
      _socket = socket;
      _lastFrame = DateTime.now();
      void heartbeat() => socket.sink.add(
        jsonEncode({'route': 'heartbeat', 'seqId': const Uuid().v4(), 'device': 'mobile'}),
      );
      _frames = socket.stream.listen(
        (Object? raw) => unawaited(_receive(socket, raw)),
        onError: (Object e) => _lost(socket),
        onDone: () => _lost(socket),
        cancelOnError: true,
      );
      heartbeat();
      _pulse = Timer.periodic(const Duration(seconds: 25), (_) {
        if (DateTime.now().difference(_lastFrame).inSeconds > 65) {
          _lost(socket);
        } else {
          heartbeat();
        }
      });
      // Contact requests or group changes may have been missed while offline.
      if (_attempt > 1) _contactChanges = true;
      _changed();
    } on Object {
      _lost();
    } finally {
      handshake.close(force: true);
      _handshake = null;
    }
  }

  void _lost([IOWebSocketChannel? source]) {
    if (_closed || (source != null && source != _socket)) return;
    _pulse?.cancel();
    unawaited(_frames?.cancel());
    unawaited(_socket?.sink.close());
    _socket = null;
    _changed();
    _reconnect?.cancel();
    _reconnect = Timer(const Duration(seconds: 6), _connect);
  }

  Future<void> _receive(IOWebSocketChannel source, Object? raw) async {
    if (_closed || source != _socket) return;
    try {
      final packet = jsonDecode(raw as String) as Json;
      _lastFrame = DateTime.now();
      if (packet['route'] != 'server') return;
      final payload = packet['data']! as Json;
      final seq = field(packet, 'seqId');
      var eventKey = seq;
      var visible = true;
      if (payload['type'] == 'message') {
        final msg = payload['content']! as Json;
        final id = field(msg, 'sessionId');
        if (id.isEmpty || field(msg, 'id').isEmpty) return;
        eventKey = jsonEncode([id, msg['id']]);
        if (!_seen.contains(eventKey)) {
          final rows = await _merge(id, [msg]);
          visible = rows.any((row) => row['id'] == msg['id']);
        }
      }
      if (!_closed && source == _socket) {
        if (visible && (eventKey.isEmpty || _seen.add(eventKey))) {
          if (_seen.length > 512) _seen.remove(_seen.first);
          // A read receipt or chat setting only invalidates the conversation list.
          final content = payload['content'];
          final chatOnly = content is Json && content['action'] == 'chat_changed';
          if (!chatOnly && ['apply', 'notify'].contains(payload['type'])) _contactChanges = true;
          _events.add(payload);
          _changed();
        }
        source.sink.add(
          jsonEncode({'device': packet['device'], 'seqId': packet['seqId'], 'route': 'ack'}),
        );
      }
    } on Object {
      // A malformed or uncommitted frame must remain unacknowledged.
      _lost(source);
    }
  }

  Future<bool> isHidden(String session, String id) async {
    if (id.isEmpty) return false;
    final through = await store.read(_clearedKey(session));
    if (through != null && _compareIds(id, through) <= 0) return true;
    final saved = await store.read(_key('hidden:$session'));
    return saved != null && (jsonDecode(saved) as List<Object?>).contains(id);
  }

  Future<List<Json>> cached(String session) async {
    final body = await store.read(_key(session));
    return body == null ? [] : (jsonDecode(body) as List<Object?>).cast<Json>();
  }

  static int _compareIds(String a, String b) =>
      a.length == b.length ? a.compareTo(b) : a.length.compareTo(b.length);

  Future<List<Json>> _merge(String session, List<Json> batch, {String? syncedThrough}) =>
      store.transaction(() async {
        final rows = await cached(session);
        final through = await store.read(_clearedKey(session)) ?? '';
        final hidden =
            (jsonDecode(await store.read(_key('hidden:$session')) ?? '[]') as List<Object?>)
                .toSet();
        final merged = <String, Json>{for (final m in rows) field(m, 'id'): m};
        for (final m in batch) {
          final id = field(m, 'id');
          if (!hidden.contains(id) && _compareIds(id, through) > 0 && m['sessionId'] == session) {
            merged[id] = m;
          }
        }
        final sorted = merged.values.toList()
          ..sort((a, b) => _compareIds(field(a, 'id'), field(b, 'id')));
        if (!_closed) {
          await store.write(_key(session), jsonEncode(sorted));
          final entry = await pending(session);
          if (entry != null &&
              batch.any(
                (m) =>
                    m['sessionId'] == session &&
                    field(m, 'id').isNotEmpty &&
                    m['fromId'] == userId &&
                    m['clientMsgId'] == entry.clientId &&
                    m['status'] != 'failed',
              )) {
            await store.write(_outboxKey(session), '');
          }
          // A live push or send receipt can jump over missed messages. Only
          // advance with history, atomically with the corresponding rows.
          if (syncedThrough != null) {
            final old = await store.read(_syncKey(session));
            if (old == null || _compareIds(syncedThrough, old) > 0) {
              await store.write(_syncKey(session), syncedThrough);
            }
          }
        }
        return sorted;
      });
  final _remainingPages = <String, bool>{};
  final _pageBounds = <String, ({int page, String oldest})>{};
  String? oldestFetchedDay(String session, int page) {
    final bound = _pageBounds[session];
    return bound?.page == page ? bound?.oldest : null;
  }

  bool hasMoreHistory(String session) => _remainingPages[session] ?? false;
  Future<void> _fillGap(String session, String cursor, String oldest) async {
    while (_compareIds(cursor, oldest) < 0) {
      final rows = await list('message/list', {
        'sessionId': session,
        'sinceMsgId': cursor,
        'limit': 200,
      });
      const invalid = ServiceError('聊天记录同步未完成，请重试');
      if (rows.isEmpty) throw invalid;
      for (final row in rows) {
        final id = field(row, 'id');
        if (row['sessionId'] != session || _compareIds(id, cursor) <= 0) throw invalid;
        cursor = id;
      }
      await _merge(session, rows, syncedThrough: cursor);
    }
  }

  final _historyRequests = <String, Object>{};
  Future<List<Json>> history(Json chat, {int page = 1}) async {
    final session = field(chat, 'sessionId');
    final request = _historyRequests[session] = Object();
    const size = 50;
    Future<Json> fetch(int index, {int pageSize = size}) async =>
        await post('basic/v1/message/page', {
              'toId': chat['peerId'],
              'page': index,
              'pageSize': pageSize,
            })
            as Json;
    Iterable<Json> messages(Json data) => ((data['records'] as List<Object?>?) ?? [])
        .cast<Json>()
        .where((m) => m['sessionId'] == session && field(m, 'id').isNotEmpty);

    final response = await fetch(page);
    final records = messages(response).toList();
    final total = int.tryParse(field(response, 'totalPage')) ?? 1;
    // A cache may already contain isolated older messages. Use the actual
    // server page boundary, even when the oldest message is hidden locally.
    final last = field(records.lastOrNull, 'createdAt');
    final cleared = await store.read(_clearedKey(session)) ?? '';
    final more = page < total && _compareIds(field(records.lastOrNull, 'id'), cleared) > 0;
    if (page == 1 && more) {
      final cursor = await store.read(_syncKey(session));
      if (cursor != null) {
        await _fillGap(session, cursor, field(records.last, 'id'));
      } else {
        final unread = int.tryParse(field(chat, 'unreadNum')) ?? 0;
        if (unread > 0) {
          // Server unreadAfter counts incoming messages only. Offset pages
          // can overlap when a new message arrives between requests.
          final through = field(chat, 'unreadThrough');
          final incoming = <String>{};
          void countIncoming(Iterable<Json> rows) {
            for (final row in rows) {
              final id = field(row, 'id');
              if (row['fromId'] != userId && (through.isEmpty || _compareIds(id, through) <= 0)) {
                incoming.add(id);
              }
            }
          }

          countIncoming(records);
          var offset = size;
          while (incoming.length < unread) {
            // Keep ordinary first opens small. Once aligned, batch long
            // unread runs in larger requests without skipping an offset.
            final step = offset % 200 == 0 && unread - incoming.length > size ? 200 : size;
            final index = offset ~/ step + 1;
            final older = await fetch(index, pageSize: step);
            final rows = messages(older).toList();
            if (rows.isEmpty) break;
            records.addAll(rows);
            countIncoming(rows);
            offset += step;
            if (index >= (int.tryParse(field(older, 'totalPage')) ?? index)) break;
          }
        }
      }
    }
    final result = await _merge(
      session,
      records,
      syncedThrough: page == 1 ? field(records.firstOrNull, 'id') : null,
    );
    if (_historyRequests[session] == request) {
      _remainingPages[session] = more;
      _pageBounds[session] = (page: page, oldest: last.length < 10 ? '' : last.substring(0, 10));
    }
    return result;
  }

  Future<void> markRead(Json chat, String latest) async {
    await post('basic/v1/chat/mark-read', {'chatId': chat['id'], 'lastReadId': latest});
  }

  Future<void> sendText(String session, String text, {required String clientId}) =>
      sendPayload(session, text, {
        'msgType': 'text',
        'content': {'text': text},
      }, clientId: clientId);
  Future<void> sendPayload(
    String session,
    String text,
    Json payload, {
    required String clientId,
    bool keepDraft = false,
  }) async {
    if (_closed || userId.isEmpty || session.isEmpty || clientId.isEmpty || text.trim().isEmpty) {
      throw const ServiceError('当前会话无法发送这条消息');
    }
    final outgoing = await store.transaction(() async {
      final previous = await pending(session);
      if (previous != null && (previous.clientId != clientId || previous.text != text)) {
        throw const ServiceError('请先处理上次发送的消息');
      }
      if (previous != null) return previous.payload;
      await store.write(
        _outboxKey(session),
        jsonEncode({
          'clientMsgId': clientId,
          'text': text,
          'payload': payload,
          'keepDraft': keepDraft,
        }),
      );
      return payload;
    });
    Json? result;
    try {
      result =
          await post('basic/v1/message/send', {
                ...outgoing,
                'sessionId': session,
                'clientMsgId': clientId,
                'isShowTime': true,
              })
              as Json;
    } on ServiceError {
      await discard(session, clientId);
      rethrow;
    } on DioException {
      // A pushed receipt can commit before either HTTP request finishes.
      Future<Json?> committed() async => (await cached(session))
          .where(
            (m) => m['fromId'] == userId && m['clientMsgId'] == clientId && m['status'] != 'failed',
          )
          .firstOrNull;
      result = await committed();
      if (result == null) {
        try {
          final matches = await list('message/list', {
            'clientMsgId': clientId,
            'sessionId': session,
            'limit': 1,
          });
          result =
              matches
                  .where(
                    (m) =>
                        m['clientMsgId'] == clientId &&
                        m['fromId'] == userId &&
                        m['sessionId'] == session,
                  )
                  .firstOrNull ??
              await committed();
        } on Object {
          result = await committed();
          if (result == null) rethrow;
        }
      }
    }
    if (result == null ||
        field(result, 'id').isEmpty ||
        result['sessionId'] != session ||
        result['fromId'] != userId ||
        result['clientMsgId'] != clientId) {
      throw const ServiceError('发送结果待确认，点击重试会保留原消息标识');
    }
    if (result['status'] == 'failed') {
      await discard(session, clientId);
      final reason = field(result, 'failReason');
      throw ServiceError(reason.isEmpty ? '消息未送达' : reason);
    }
    await _merge(session, [result]);
    _changed();
  }

  Future<void> eraseHistory(
    String session, {
    String? only,
    String? through,
    bool discardPending = false,
  }) => store.transaction(() async {
    final rows = await cached(session);
    final key = _key('hidden:$session');
    final hidden = (jsonDecode(await store.read(key) ?? '[]') as List<Object?>)
        .cast<String>()
        .toSet();
    if (only != null) {
      hidden.add(only);
      rows.removeWhere((m) => field(m, 'id') == only);
    } else {
      // A thread may contain only the inbox preview or a single page. Keep
      // a boundary so earlier pages and late pushes cannot restore it. A
      // push newer than the confirmed preview must survive the clear.
      final cutoff = through == null || through.isEmpty ? field(rows.lastOrNull, 'id') : through;
      if (cutoff.isNotEmpty) {
        final old = await store.read(_clearedKey(session)) ?? '';
        if (_compareIds(cutoff, old) > 0) await store.write(_clearedKey(session), cutoff);
        final cursor = await store.read(_syncKey(session)) ?? '';
        if (_compareIds(cutoff, cursor) > 0) await store.write(_syncKey(session), cutoff);
        rows.removeWhere((m) => _compareIds(field(m, 'id'), cutoff) <= 0);
        hidden.removeWhere((id) => _compareIds(id, cutoff) <= 0);
      }
      _historyRequests.remove(session);
      _remainingPages.remove(session);
      _pageBounds.remove(session);
    }
    if (discardPending) await store.write(_outboxKey(session), '');
    await store.write(_key(session), jsonEncode(rows));
    await store.write(key, jsonEncode(hidden.toList()));
  });

  void close() {
    if (_closed) return;
    _closed = true;
    expired = null;
    _handshake?.close(force: true);
    _reconnect?.cancel();
    _pulse?.cancel();
    unawaited(_frames?.cancel());
    unawaited(_socket?.sink.close());
    _socket = null;
    unawaited(_events.close());
    unawaited(_updates.close());
    _http.close(force: true);
  }
}
