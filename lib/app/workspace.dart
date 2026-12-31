import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/mapper.dart';
import 'package:linyu/im/media.dart';
import 'package:linyu/im/session.dart';
import 'package:uuid/uuid.dart';

part 'contacts.dart';
part 'messaging.dart';
part 'content.dart';
part 'recycle.dart';

final logoutProvider = Provider<Future<void> Function()>((ref) => throw StateError('未登录'));
final changeServerProvider = Provider<Future<void> Function(String)>(
  (ref) => throw StateError('未登录'),
);
final sessionProvider = Provider<LiveSession>((ref) => throw StateError('请登录'));
final initialProvider = Provider<Workspace>((ref) => throw StateError('未加载账号'));
final workspaceProvider = NotifierProvider<WorkspaceController, Workspace>(WorkspaceController.new);
final statusProvider = NotifierProvider<Status, String?>(Status.new);

class Status extends Notifier<String?> {
  @override
  String? build() => null;
  void report(String? message) {
    state = message;
  }
}

int newId() => DateTime.now().microsecondsSinceEpoch;
String two(int value) => value.toString().padLeft(2, '0');
String clock(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
String problem(Object error) => error is ServiceError ? error.description : '操作未完成，请检查网络后重试';
String scopeOf(LiveSession api) => jsonEncode(['mobile-v2', api.origin, api.userId]);
Future<Workspace> restore(LiveSession api) async {
  final raw = await api.store.read(scopeOf(api));
  if (raw != null) {
    final w = Workspace.fromJson(jsonDecode(raw) as Json);
    if (w.me.accountKey == api.userId) return w;
  }
  return Workspace(
    me: Peer(id: 'me', accountKey: api.userId, name: '', hidden: true),
    threads: [],
    posts: [],
    files: [],
    stickers: const ['打招呼', '比心', '收到', '没问题', '点赞', '偷笑', '辛苦了', '谢谢', '抱歉', '干饭', '奶茶', '晚安'],
    moods: const {},
    privacy: visibility.keys.toList(),
  );
}

extension InboxChanges on Workspace {
  Peer? newUnreadSince(Workspace previous, {String? visibleChatId}) {
    final counts = {for (final p in previous.threads) p.id: p.unread};
    return inbox
        .where((p) => p.id != visibleChatId && !p.muted && p.unread > (counts[p.id] ?? 0))
        .firstOrNull;
  }
}

class WorkspaceController extends Notifier<Workspace> {
  late LiveSession api;
  late Mapper map;
  late MediaApi media;
  final _running = <String>{};
  final _versions = <String, int>{};

  final _hydrating = <String>{};
  final _hints = <String, PendingText>{};
  final _cleared = <String, String>{};
  final _failedReads = <String, _ReadPosition>{};
  final _pendingReads = <_ReadPosition, Future<void>>{};
  final _pages = <String, int>{};
  final _openingHistory =
      <String, ({String session, String chatId, String? latest, int unread, Future<void> done})>{};
  final _historyBounds = <String, String>{};
  final _more = <String, bool>{};
  bool foreground = true;
  bool inCall = false;
  bool get chatVisible => foreground && !inCall;
  final _active = <Object, String>{};
  String? get visibleChatId => chatVisible ? _active.values.lastOrNull : null;
  Timer? _debounce;
  StreamSubscription<void>? _sub;
  StreamSubscription<Json>? _incoming;
  final _mentions = <String, int>{};
  Timer? _poll;
  Workspace get current => state;
  bool get alive => ref.mounted;
  void _notifyTransientChange() => ref.notifyListeners();
  Future<void> _writes = Future.value();
  Future<void> get persisted => _writes;
  @override
  Workspace build() {
    api = ref.watch(sessionProvider);
    map = Mapper(api);
    media = MediaApi(api);
    // Several pushes can arrive during a single chat/list debounce window.
    // The final preview can already be a different message.
    _incoming = api.events.listen((event) {
      if (event case {
        'type': 'notify',
        'content': {'groupId': final String id, 'action': final String action},
      }) {
        final p = current.peer(id);
        if (p.group && !p.removed) {
          if (const {'group_left', 'group_removed', 'group_dissolved'}.contains(action)) {
            install(_retiredPeer(p));
            unawaited(_discardFormerMembership(p));
          } else if (action == 'group_members_changed') {
            unawaited(loadGroup(id));
          }
        }
        return;
      }
      if (event['type'] != 'message' || event['content'] is! Json) return;
      final raw = event['content']! as Json;
      if (raw['sceneType'] != 'group' || raw['msgType'] != 'text' || raw['fromId'] == api.userId) {
        return;
      }
      final message = map.message(raw);
      final session = field(raw, 'sessionId');
      if (message.mentions.contains('me') && message.id > (_mentions[session] ?? 0)) {
        _mentions[session] = message.id;
      }
    });
    _sub = api.updates.listen((_) {
      if (_debounce?.isActive == true) return;
      _debounce = Timer(
        const Duration(milliseconds: 220),
        () => refresh(chatOnly: !api.takeContactChanges()),
      );
    });
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (alive) unawaited(refresh());
    });
    ref.onDispose(() {
      _failedReads.clear();
      _pendingReads.clear();
      _cleared.clear();
      _poll?.cancel();
      _debounce?.cancel();
      unawaited(_sub?.cancel());
      unawaited(_incoming?.cancel());
    });
    return ref.watch(initialProvider);
  }

  void report(String? text) {
    if (alive) ref.read(statusProvider.notifier).report(text);
  }

  bool begin(String key) => _running.add(key);
  Future<bool> run(String key, Future<void> Function() action) async {
    if (!alive || !begin(key)) return false;
    try {
      await action();
      return alive;
    } on Object catch (e) {
      report(problem(e));
      return false;
    } finally {
      _running.remove(key);
    }
  }

  int next(String key) => _versions[key] = (_versions[key] ?? 0) + 1;
  bool valid(String key, int v) => alive && _versions[key] == v;
  void update(Workspace value) {
    if (!alive) return;
    state = value;
    final key = scopeOf(api);
    final store = api.store;
    _writes = _writes.then((_) async {
      try {
        await store.write(key, jsonEncode(value));
      } on Object {
        report('无法保存账号缓存，请检查设备存储');
      }
    });
  }

  void install(Peer p) {
    if (!alive) return;
    if (p.id == 'me') {
      update(state.copyWith(me: p));
      return;
    }
    update(state.copyWith(threads: [...state.threads.where((e) => e.id != p.id), p]));
  }

  Future<Object?> basic(String path, [Json? args]) => api.post('basic/v1/$path', args);
  Future<void> initialize() async {
    await Future.wait([refresh(), loadProfile(), loadTimeline(null), loadDrive()]);
  }

  // Push notifications must not invalidate an in-flight contact or membership refresh.
  Future<void> _syncTail = Future.value();
  Future<void> refresh({bool chatOnly = false}) {
    _syncTail = _syncTail.then((_) => _refresh(chatOnly));
    return _syncTail;
  }

  Future<void> _refresh(bool chatOnly) async {
    if (!alive) return;
    final version = next('sync');
    final before = {for (final p in current.threads) p.id: p};
    try {
      final results = await Future.wait([
        api.list('chat/list'),
        if (!chatOnly) ...[api.list('contacts/friend/list'), api.list('contacts/group/list')],
      ]);
      if (!valid('sync', version)) return;
      if (_failedReads.isNotEmpty && await _retryReads(results.first)) {
        if (!valid('sync', version)) return;
        // A later incoming message or a desktop read may have changed the
        // remaining count. Never subtract the old snapshot locally.
        results[0] = await api.list('chat/list');
      }
      if (!valid('sync', version)) return;
      final dismissed = await Future.wait([
        for (final row in results.first)
          if (row['lastMsgContent'] case final Json last when last['id'] != null)
            api.isHidden(field(row, 'sessionId'), field(last, 'id'))
          else
            Future.value(false),
      ]);
      if (!alive) return;
      final w = current;
      final people = <String, Peer>{
        for (final old in w.threads)
          old.id: old.copyWith(hidden: true, guest: chatOnly ? old.guest : true),
      };
      if (!chatOnly) {
        for (final row in [...results[1], ...results[2]]) {
          final id = field(row, 'peerId');
          people[id] = map.peer(
            row,
            previous: people[id],
            group: row['peerType'] == 'group' || field(row, 'groupName').isNotEmpty,
          );
        }
      }
      for (final (i, row) in results.first.indexed) {
        final id = field(row, 'peerId');
        if (id.isEmpty) continue;
        final old = people[id];
        // Only a fresh contacts response can establish re-entry into a group.
        if (old != null && old.group && old.removed) continue;
        final p = map.peer(
          row,
          previous: old,
          group: row['sceneType'] == 'group' || old?.group == true,
          guest: old?.guest ?? true,
        );
        final last = row['lastMsgContent'];
        final chatId = field(row, 'id');
        if (dismissed[i] && last is Json && chatId.isNotEmpty) {
          _cleared[chatId] = field(last, 'id');
        }
        var items = p.messages;
        if (!dismissed[i] &&
            last is Json &&
            last['id'] != null &&
            _cleared[chatId] != last['id'] &&
            !items.any((m) => m.remoteId == last['id'])) {
          final msg = map.message(last);
          if (items.isEmpty || items.last.id < msg.id) items = [...items, msg];
        }
        final session = field(row, 'sessionId');
        final previous = before[id];
        // The server may have taken the list snapshot before mark-read
        // returned. Only suppress the old count for the same last message.
        final readDuringSync =
            previous != null &&
            previous.unread > 0 &&
            p.unread == 0 &&
            p.chatId == chatId &&
            p.session == session &&
            last is Json &&
            _latestPosition(p) == last['id'];
        final unread = readDuringSync ? 0 : number(row['unreadNum']);
        final latest = items.lastOrNull;
        final mentionedId = _mentions[session];
        final receivedMention = mentionedId != null && (latest?.id ?? 0) >= mentionedId;
        if (receivedMention) _mentions.remove(session);
        // The server tracks mentions independently of the newest preview.
        // Only older servers need a best-effort fallback to live events.
        final mentioned = row.containsKey('unreadMentionId')
            ? field(row, 'unreadMentionId').isNotEmpty
            : receivedMention || (p.session == session && p.unread > 0 && p.mention);
        people[id] = p.copyWith(
          tag: old?.tag ?? '',
          hidden: false,
          chatId: field(row, 'id'),
          session: session,
          messages: items,
          time: items.lastOrNull?.sentAt ?? '',
          sort: results.first.length - i,
          unread: unread,
          mention:
              p.group &&
              unread > 0 &&
              (mentioned ||
                  (last is Json &&
                      latest != null &&
                      latest.remoteId == last['id'] &&
                      !latest.mine &&
                      latest.mentions.contains('me'))),
        );
      }
      // Keep a local open/delete that finished while this request was in
      // flight. The next server snapshot will include the committed change.
      final departed = <Peer>[];
      for (final peer in w.threads) {
        final previous = before[peer.id];
        if (previous == null ||
            peer.removed != previous.removed ||
            peer.hidden != previous.hidden ||
            peer.chatId != previous.chatId) {
          people[peer.id] = peer;
        } else if (!chatOnly &&
            peer.group &&
            !peer.removed &&
            !peer.guest &&
            people[peer.id]!.guest &&
            people[peer.id]!.hidden) {
          // An offline removal has no socket event to invalidate the route.
          people[peer.id] = _retiredPeer(peer);
          departed.add(peer);
        }
      }
      update(current.copyWith(threads: people.values.toList()));
      for (final group in departed) {
        unawaited(_discardFormerMembership(group));
      }
      if (!chatOnly) await refreshRequests();
      final visible = visibleChatId;
      if (visible != null && alive) {
        final p = current.peer(visible);
        if (!p.hidden && p.session.isNotEmpty) {
          await loadHistory(p.id);
          if (!alive || !p.group || visibleChatId != p.id) return;
          // A new member can start speaking while this room is already open.
          final group = current.peer(p.id);
          final sender = group.messages.lastOrNull?.author;
          if (sender != null &&
              sender != w.peer(p.id).messages.lastOrNull?.author &&
              !(group.members?.contains(sender) ?? false)) {
            await loadGroup(p.id);
          }
        }
      }
    } on Object catch (e) {
      if (valid('sync', version)) report(problem(e));
    }
  }

  Future<void> loadProfile() async {
    final version = next('profile');
    await run('profile/$version', () async {
      final profile = await basic('user/current/info') as Json;
      if (!valid('profile', version)) return;
      install(map.peer(profile, previous: current.me));
      final moods = await api.list('emotion/list');
      if (!valid('profile', version)) return;
      update(
        current.copyWith(
          moods: {
            'nothing': '不显示',
            for (final r in moods) field(r, 'emotionName'): field(r, 'emotionName'),
          },
          moodIcons: {
            for (final r in moods)
              field(r, 'emotionName'): field(r, 'url').split('/').last.split('.').first,
          },
          moodNames: {for (final r in moods) field(r, 'emotionName'): field(r, 'id')},
        ),
      );
    });
  }

  Future<void> ensureAvatar(Peer p) async {
    if (!alive || p.avatarUrl.isNotEmpty || !_hydrating.add(p.id)) return;
    final key = p.group ? 'group' : 'user';
    try {
      final value = await basic('$key/avatar/get', {'${key}Id': map.serverId(p.id)});
      if (!alive || value is! String || value.isEmpty) return;
      final peer = current.peer(p.id);
      if (!peer.removed) install(peer.copyWith(avatarUrl: map.url(value)));
    } on Object {
      _hydrating.remove(p.id);
    }
  }

  void recent(String id) => update(
    state.copyWith(recent: [id, ...state.recent.where((k) => k != id)].take(100).toList()),
  );
  void favorite(int i) {
    final items = state.favorites.toList();
    if (!items.remove(i)) items.insert(0, i);
    update(state.copyWith(favorites: items));
  }
}
