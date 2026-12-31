import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show FormData, MultipartFile;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/contact_card.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/features/search/chat_search.dart';
import 'package:linyu/im/media.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/platform/album.dart';

const origin = 'http://127.0.0.1:29876';
final code = Platform.environment['LINYU_TEST_CODE'];
final suffix = DateTime.now().microsecondsSinceEpoch.toString().substring(7);

Future<WorkspaceController> account(
  String prefix, {
  void Function(String message)? onStatus,
}) async {
  final db = LocalStore(NativeDatabase.memory());
  final api = LiveSession(origin, db, platform: 'android');
  final login = 'qa$prefix$suffix', pwd = 'Linyu!$suffix';
  await api.post('auth/v1/register/email', {
    'email': '$login@example.invalid',
    'account': login,
    'password': pwd,
    'confirmPassword': pwd,
    'code': code,
  });
  await api.login(login, pwd);
  final container = ProviderContainer(
    overrides: [
      sessionProvider.overrideWithValue(api),
      initialProvider.overrideWithValue(await restore(api)),
    ],
  );
  final ctrl = container.read(workspaceProvider.notifier);
  container.listen(statusProvider, (_, msg) {
    if (msg != null) {
      onStatus?.call(msg);
      printOnFailure(msg);
    }
  });
  addTearDown(() async {
    await ctrl.persisted;
    container.dispose();
    api.close();
    await db.close();
  });
  await ctrl.initialize();
  expect(ctrl.current.me.account, login);
  return ctrl;
}

Future<void> connect(WorkspaceController a, WorkspaceController b) async {
  final friend = (await a.search(b.current.me.account)).firstWhere((p) => p.id == b.api.userId);
  expect(await a.apply(friend), isTrue);
  await b.refresh();
  expect(b.current.waiting, 1);
  expect(
    await b.decide(
      b.current.applications.firstWhere((r) => r['userId'] == a.api.userId),
      'agree/friend',
    ),
    isTrue,
  );
  await a.refresh();
  expect(a.current.friends.map((p) => p.id), contains(b.api.userId));
}

Future<void> waitForDelivery(bool Function() ready, String reason) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed > const Duration(seconds: 8)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

typedef DesktopWait = Future<void> Function(String prefix);

Future<void> withDesktop(
  WorkspaceController user,
  Json request,
  Future<void> Function(DesktopWait) action,
) async {
  final process = await Process.start('node', ['--no-warnings', 'tool/desktop-cross/bridge.cjs']);
  final output = StreamIterator(
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  final errors = process.stderr.transform(utf8.decoder).join();
  Future<void> expectStage(String prefix) async {
    if (!await output.moveNext().timeout(const Duration(seconds: 20))) {
      fail('Desktop stopped before $prefix. ${await errors}');
    }
    expect(output.current, startsWith(prefix));
  }

  try {
    process.stdin.writeln(
      jsonEncode({'account': user.current.me.account, 'password': 'Linyu!$suffix', ...request}),
    );
    await process.stdin.close();
    await action(expectStage);
    await expectStage('PASS ');
    expect(await process.exitCode, 0);
  } finally {
    process.kill();
    await output.cancel();
  }
}

Future<void> desktopExchange({required bool group}) async {
  final a = await account(group ? 'ga' : 'ua'), b = await account(group ? 'gb' : 'ub');
  await connect(a, b);
  final id = group ? (await a.createGroup([b.api.userId]))! : b.api.userId;
  final recipient = group ? id : a.api.userId;
  final chat = await a.ensureChat(id);
  expect(await a.enter(id), isTrue);
  if (group) await waitForDelivery(() => b.current.peer(id).group, '建群通知未到达被邀请人');
  expect(await b.enter(recipient), isTrue);
  const offline = '桌面离线补拉';
  expect(await a.send(id, const Message(id: 0, text: offline)), isTrue);
  final reply = group ? '@林语 手机收到了吗 🌿' : '桌面到手机 🌿';
  const incoming = '手机到桌面 🚀';
  await withDesktop(
    b,
    {
      'sessionId': chat.session,
      'peerId': recipient,
      'offline': offline,
      'mentionPeer': group ? a.api.userId : null,
      'reply': reply,
      'type': group ? 'group' : 'user',
    },
    (expectStage) async {
      await expectStage('READY');
      expect(await a.send(id, const Message(id: 0, text: incoming)), isTrue);
    },
  );
  final original = a.current.peer(id).messages.singleWhere((m) => m.text == incoming);
  expect(original.remoteId, isNotEmpty);
  // Do not refresh here. Both phone sessions must update from the socket.
  for (final (ctrl, room, mine) in [(a, id, false), (b, recipient, true)]) {
    List<Message> messages() => ctrl.current.peer(room).messages;
    await waitForDelivery(
      () => messages().any((m) => m.text == reply) && messages().any((m) => m.text == incoming),
      'Missing mobile exchange ${mine ? "sender" : "recipient"}',
    );
    final echoed = messages().singleWhere((m) => m.text == reply);
    expect(echoed.mine, mine);
    expect(echoed.quoteId, original.remoteId);
    if (group) expect(echoed.mentions, [mine ? a.api.userId : 'me']);
    expect(messages().where((m) => m.text == incoming), hasLength(1));
    expect(messages().where((m) => m.text == offline), hasLength(1));
  }
}

void main() {
  // Each simulated device uses its own in-memory SQLite connection.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  group('isolated Go gateway', () {
    test('群聊移除后关闭旧会话，重入可收发，解散后不再出现', () async {
      final owner = await account('ka'), member = await account('kb');
      await connect(owner, member);
      final id = (await owner.createGroup([member.api.userId]))!;
      await waitForDelivery(() => member.current.peer(id).group, '建群未同步');
      expect(await member.enter(id), isTrue);
      expect(await member.send(id, const Message(id: 0, text: '群聊开始')), isTrue);
      final session = member.current.peer(id).session;
      expect(await owner.members(id, [member.api.userId], remove: true), isTrue);
      Peer room() => member.current.peer(id);
      await waitForDelivery(() => room().removed && room().hidden, '被移除后旧会话仍然有效');
      expect(await member.send(id, const Message(id: 0, text: '不应送达')), isFalse);
      // Exercise the server independently of the client-side disabled state.
      await expectLater(member.api.createChat({'peerId': id}, true), throwsA(isA<ServiceError>()));
      final rejected =
          await member.basic('message/send', {
                'sessionId': session,
                'clientMsgId': 'old-window',
                'msgType': 'text',
                'content': {'text': '过期页面的重试'},
              })
              as Json;
      expect(rejected['status'], 'failed');
      expect(
        (await member.api.list('chat/list')).where((row) => row['sessionId'] == session),
        isEmpty,
      );
      expect(room().admin, isFalse);
      expect(await owner.members(id, [member.api.userId], remove: false), isTrue);
      await waitForDelivery(() => !room().removed && !room().guest, '重新入群未同步');
      expect(await member.enter(id), isTrue);
      expect(await owner.send(id, const Message(id: 0, text: '欢迎回来')), isTrue);
      await waitForDelivery(() => room().messages.lastOrNull?.text == '欢迎回来', '重新入群后消息未同步');
      await owner.loadHistory(id);
      expect(owner.current.peer(id).messages.map((m) => m.text), isNot(contains('过期页面的重试')));
      expect(await owner.remove(id), isTrue);
      await waitForDelivery(() => room().removed && room().hidden, '解散后群聊仍可见');
      expect(await member.send(id, const Message(id: 0, text: '旧会话')), isFalse);
      expect(
        (await member.api.list('chat/list')).where((row) => row['sessionId'] == session),
        isEmpty,
      );
    });

    test('离线期间仅有会话摘要时清空聊天，重进后只保留新消息', () async {
      final a = await account('la'), b = await account('lb');
      await connect(a, b);
      final id = a.api.userId;
      final token = b.api.token;
      b.api.close();
      for (var i = 0; i < 3; i++) {
        expect(await a.send(b.api.userId, Message(id: 0, text: '旧消息 $i')), isTrue);
      }
      final db = LocalStore(NativeDatabase.memory());
      final session = LiveSession(origin, db, platform: 'android');
      await session.resume(b.api.userId, token);
      final device = ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(session),
          initialProvider.overrideWithValue(await restore(session)),
        ],
      );
      final ctrl = device.read(workspaceProvider.notifier);
      addTearDown(() async {
        await ctrl.persisted;
        device.dispose();
        session.close();
        await db.close();
      });
      await ctrl.refresh();
      Peer peer() => ctrl.current.peer(id);
      expect(peer().messages.single.text, '旧消息 2');
      expect(await ctrl.deleteMessage(id), isTrue);
      expect(await ctrl.enter(id), isTrue);
      expect(peer().messages, isEmpty, reason: '清空本地记录后重新进入不应重新展示旧消息');
      expect(peer().unread, 0);
      expect(await a.send(b.api.userId, const Message(id: 0, text: '清空后')), isTrue);
      await waitForDelivery(() => peer().messages.lastOrNull?.text == '清空后', '清空后未收到新消息');
      await ctrl.loadHistory(id);
      expect(peer().messages.map((m) => m.text), ['清空后']);
      await a.loadHistory(b.api.userId);
      expect(a.current.peer(b.api.userId).messages, hasLength(4));
    });
    test('群聊按账号提醒，避免同名误报，连发普通消息后仍保留到已读', () async {
      final a = await account('ma'), b = await account('mb'), c = await account('mc');
      await connect(a, b);
      await connect(a, c);
      final joined = <String>{};
      for (final member in [b, c]) {
        final sub = member.api.events.listen((event) {
          if (event case {
            'type': 'notify',
            'content': {'action': 'group_joined', 'groupId': final String groupId},
          }) {
            joined.add('${member.api.userId}/$groupId');
          }
        });
        addTearDown(sub.cancel);
      }
      final id = (await a.createGroup([b.api.userId, c.api.userId]))!;
      await waitForDelivery(
        () => [b, c].every((m) => joined.contains('${m.api.userId}/$id')),
        '没有收到建群通知',
      );
      await waitForDelivery(() => b.current.peer(id).group && c.current.peer(id).group, '群聊邀请未送达');
      Peer target() => b.current.peer(id);
      Peer other() => c.current.peer(id);
      final mention = Message(id: 0, text: '@同名 记得看公告', mentions: [b.api.userId]);
      expect(await a.send(id, mention), isTrue);
      expect(await a.send(id, const Message(id: 0, text: '明天见')), isTrue);
      await waitForDelivery(
        () => [target(), other()].every((p) => p.messages.lastOrNull?.text == '明天见'),
        '连发消息未送达',
      );
      expect(target().mention, isTrue);
      expect(other().mention, isFalse);
      expect(await b.enter(id), isTrue);
      final received = target().messages.singleWhere((m) => m.text == mention.text);
      expect(received.mentions, ['me']);
      expect(target().mention, isFalse);
      expect(target().unread, 0);
      expect(await c.enter(id), isTrue);
      expect(other().messages.singleWhere((m) => m.text == mention.text).mentions, [b.api.userId]);
    });
    test('离线跨页补齐，重连沿用原游标，首次登录按未读追溯', () async {
      final a = await account('xa'), b = await account('xb');
      await connect(a, b);
      final peer = a.api.userId;
      final chat = await a.ensureChat(b.api.userId);
      const first = '断网前';
      expect(await a.send(b.api.userId, const Message(id: 0, text: first)), isTrue);
      await waitForDelivery(() => b.current.peer(peer).unread == 1, '未收到第一条');
      expect(await b.enter(peer), isTrue);
      expect(b.current.peer(peer).messages.last.text, first);
      expect(b.current.peer(peer).unread, 0, reason: '入场加载成功时需要完成当前已读回执');
      b.leave(peer);
      final token = b.api.token;
      b.api.close();
      for (var i = 0; i < 61; i++) {
        await a.basic('message/send', {
          'sessionId': chat.session,
          'clientMsgId': 'offline-$i',
          'msgType': 'text',
          'content': {'text': '断网-$i'},
        });
      }
      final resumed = LiveSession(origin, b.api.store, platform: 'android');
      addTearDown(resumed.close);
      await resumed.resume(b.api.userId, token);
      final row = (await resumed.list('chat/list')).singleWhere((r) => r['peerId'] == peer);
      expect(row['unreadNum'], 61);
      final caught = await resumed.history({...row, 'unreadNum': 0});
      expect(caught.map((m) => (m['content']! as Json)['text']), [
        first,
        for (var i = 0; i < 61; i++) '断网-$i',
      ]);
      final freshDb = LocalStore(NativeDatabase.memory());
      final fresh = LiveSession(origin, freshDb, platform: 'android');
      addTearDown(() async {
        fresh.close();
        await freshDb.close();
      });
      resumed.close();
      await fresh.resume(b.api.userId, token);
      final firstRun = await fresh.history(row);
      expect(firstRun.map((m) => m['id']), caught.map((m) => m['id']));
    });
    test('群聊离线时被提醒，后续有普通消息，换设备登录仍显示提醒直到读过', () async {
      final a = await account('na'), b = await account('nb');
      await connect(a, b);
      final id = (await a.createGroup([b.api.userId]))!;
      await waitForDelivery(() => b.current.peer(id).group, '等待入群');
      final token = b.api.token;
      b.api.close();
      expect(await a.send(id, Message(id: 0, text: '@小林 记得带伞', mentions: [b.api.userId])), isTrue);
      expect(await a.send(id, const Message(id: 0, text: '下午见')), isTrue);
      final db = LocalStore(NativeDatabase.memory());
      final client = LiveSession(origin, db, platform: 'android');
      await client.resume(b.api.userId, token);
      final device = ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(client),
          initialProvider.overrideWithValue(await restore(client)),
        ],
      );
      final ctrl = device.read(workspaceProvider.notifier);
      addTearDown(() async {
        await ctrl.persisted;
        device.dispose();
        client.close();
        await db.close();
      });
      await ctrl.refresh();
      Peer group() => ctrl.current.peer(id);
      expect(group().messages.last.text, '下午见');
      expect(group().unread, 2);
      expect(group().mention, isTrue, reason: '离线期间的群提醒不能被普通消息覆盖');
      expect(await ctrl.enter(id), isTrue);
      ctrl.leave(id);
      await ctrl.refresh();
      expect(group().mention, isFalse);
      expect(group().unread, 0);
      expect(await a.send(id, const Message(id: 0, text: '明天见')), isTrue);
      await waitForDelivery(() => group().unread == 1, '等待后续消息');
      expect(group().mention, isFalse, reason: '已经读过的提醒不能在普通消息到来时复活');
    });
    test('三人群同时发送相同序号并重试，消息不丢不重，未读只计其他人的消息', () async {
      final a = await account('ra'), b = await account('rb'), c = await account('rc');
      final peers = [a, b, c];
      await connect(a, b);
      await connect(a, c);
      final id = (await a.createGroup([b.api.userId, c.api.userId]))!;
      await waitForDelivery(() => peers.every((p) => p.current.peer(id).group), '群聊未同步');
      final chat = await a.ensureChat(id);
      const count = 24;
      Future<void> sendBurst(WorkspaceController ctrl) async {
        for (var n = 0; n < count; n++) {
          // Deliberately reuse each client ID across senders and replay some
          // requests to exercise the actual per-sender deduplication boundary.
          Future<void> send() =>
              ctrl.api.sendText(chat.session, '${ctrl.api.userId}/$n', clientId: 'burst-$n');
          await send();
          if (n % 6 == 0) await send();
        }
      }

      await Future.wait(peers.map(sendBurst));
      final expected = {
        for (final user in peers)
          for (var n = 0; n < count; n++) '${user.api.userId}/$n',
      };
      final orders = <List<int>>[];
      for (final p in peers) {
        await p.refresh();
        expect(p.current.peer(id).unread, 2 * count);
        expect(await p.enter(id), isTrue);
        final group = p.current.peer(id);
        expect(group.unread, 0);
        expect(group.messages.map((m) => m.text), unorderedEquals(expected));
        final ids = group.messages.map((m) => m.id).toList();
        expect(ids.toSet(), hasLength(expected.length));
        expect(ids, orderedEquals(ids.toList()..sort()));
        orders.add(ids);
        p.leave(id);
      }
      for (final order in orders.skip(1)) {
        expect(order, orderedEquals(orders.first));
      }
    });
    test('重复发送幂等、过期已读回执、搜索页收到消息后返回', () async {
      final a = await account('ya'), b = await account('yb');
      await connect(a, b);
      final id = a.api.userId;
      Peer peer() => b.current.peer(id);
      final chat = await a.ensureChat(b.api.userId);
      Future<void> send(String value) =>
          a.api.sendText(chat.session, value, clientId: 'replay-$value');
      await send('第一条');
      await send('第一条');
      await waitForDelivery(() => peer().unread > 0, '没有收到消息');
      expect(peer().unread, 1);
      expect(await b.enter(id), isTrue);
      expect(peer().messages.where((m) => m.text == '第一条'), hasLength(1));
      final stale = peer().messages.last.remoteId!;
      b.setChatVisible(id, id, false);
      await send('第二条');
      await waitForDelivery(() => peer().unread == 1, '页面被遮住时误清未读');
      await b.api.markRead({'id': peer().chatId}, stale);
      expect(await b.syncSearch(id), isTrue);
      Future<Object?> unread() async =>
          (await b.api.list('chat/list')).singleWhere((r) => r['peerId'] == id)['unreadNum'];
      expect(await unread(), 1);
      b.setChatVisible(id, id, true);
      await waitForDelivery(() => peer().unread == 0, '返回聊天页未确认已读');
      expect(await unread(), 0);
      expect(peer().messages.map((m) => m.text), ['第一条', '第二条']);
    });
    final needsDesktop = (Platform.environment['LINYU_CLIENT_PATH'] ?? '').isEmpty
        ? '需指定 DesktopPath'
        : false;
    test(
      '桌面发出申请，手机接受、建群、移出、再邀请、解散、删除好友，桌面自动刷新',
      () async {
        final a = await account('za'), b = await account('zb');
        final bob = b.api.userId;
        await withDesktop(b, {'type': 'lifecycle', 'peerId': a.api.userId}, (step) async {
          await waitForDelivery(() => a.current.waiting == 1, '手机未收到桌面申请');
          expect(await a.decide(a.current.applications.single, 'agree/friend'), isTrue);
          await step('FRIEND');
          await waitForDelivery(
            () => b.current.friends.any((p) => p.id == a.api.userId),
            '申请人手机未同步好友',
          );
          final group = (await a.createGroup([bob]))!;
          await step('JOIN $group');
          expect(await a.members(group, [bob], remove: true), isTrue);
          await step('REMOVED');
          expect(await a.members(group, [bob], remove: false), isTrue);
          await step('REJOIN');
          expect(await a.remove(group), isTrue);
          await step('DISSOLVED');
          expect(await b.remove(a.api.userId), isTrue);
        });
      },
      skip: needsDesktop,
      timeout: const Timeout(Duration(seconds: 60)),
    );
    test(
      '手机与桌面双向同步已读、置顶、免打扰，侧滑删除后新消息恢复会话',
      () async {
        final a = await account('zc'), b = await account('zd');
        await connect(a, b);
        final alice = a.api.userId;
        Peer room() => b.current.peer(alice);
        Future<void> send(String body) async {
          expect(await a.send(b.api.userId, Message(id: 0, text: body)), isTrue);
          await waitForDelivery(() => room().messages.lastOrNull?.text == body, '未收到 $body');
        }

        await send('桌面上线前的未读');
        expect(room().unread, 1);
        await withDesktop(b, {'type': 'chat-state', 'peerId': alice, 'sessionId': room().session}, (
          step,
        ) async {
          await step('READY');
          expect(await b.readChat(alice), isTrue);
          await step('READ');
          expect(await b.savePeer(room().copyWith(pinned: true)), isTrue);
          expect(await b.savePeer(room().copyWith(muted: true)), isTrue);
          await step('PINNED');
          await send('等桌面阅读');
          await step('RESET');
          await waitForDelivery(
            () => room().unread == 0 && !room().muted && !room().pinned,
            '桌面的已读和设置未同步到手机',
          );
          expect(await b.hide(alice), isTrue);
          await step('HIDDEN');
          expect(room().hidden, isTrue);
          await send('再次来信');
          expect(room().hidden, isFalse);
          expect(room().unread, 1);
        });
      },
      skip: needsDesktop,
      timeout: const Timeout(Duration(seconds: 60)),
    );
    test(
      '桌面发送云盘文件夹、无扩展名 PDF，手机经本地序列化转发后桌面收到完整内容',
      () async {
        final a = await account('ze'), b = await account('zf');
        await connect(a, b);
        final id = b.api.userId;
        final chat = await a.ensureChat(id);
        expect(await a.enter(id), isTrue);
        await withDesktop(
          b,
          {'type': 'attachments', 'peerId': a.api.userId, 'sessionId': chat.session},
          (step) async {
            await step('MEDIA');
            List<Message> inbox() => a.current.peer(id).messages.where((m) => !m.mine).toList();
            await waitForDelivery(() => inbox().length == 2, '手机未收到两种附件');
            final received = inbox();
            expect(received.singleWhere((m) => m.cloud).sharedFiles.first.directory, isTrue);
            expect(received.singleWhere((m) => !m.cloud).file?.kind, 'pdf');
            for (final item in received) {
              final copy = Message.fromJson(jsonDecode(jsonEncode(item)) as Json);
              expect(await a.send(id, copy, keepDraft: true), isTrue);
            }
          },
        );
      },
      skip: needsDesktop,
      timeout: const Timeout(Duration(seconds: 60)),
    );
    test(
      '手机申请入群，桌面群主先拒绝、再同意，申请人自动更新并可发群消息',
      () async {
        final owner = await account('zg'),
            member = await account('zh'),
            guest = await account('zi');
        await connect(owner, member);
        final id = (await owner.createGroup([member.api.userId]))!;
        final group = owner.current.peer(id);
        await owner.refreshRequests(opened: 'notices');
        await withDesktop(owner, {'type': 'approvals', 'peerId': guest.api.userId, 'groupId': id}, (
          step,
        ) async {
          await step('READY reject');
          expect(await guest.apply(group), isTrue);
          await step('READY agreeGroup');
          await waitForDelivery(
            () =>
                guest.current.applications.any((r) => r['peerId'] == id && r['status'] == 'reject'),
            '手机未收到拒绝结果',
          );
          expect(guest.current.active.any((p) => p.id == id), isFalse);
          expect(await guest.apply(group), isTrue);
          await waitForDelivery(() => guest.current.active.any((p) => p.id == id), '桌面同意后仍未入群');
        });
        expect(await guest.send(id, const Message(id: 0, text: '申请通过后的消息')), isTrue);
        await waitForDelivery(
          () => member.current.peer(id).messages.lastOrNull?.text == '申请通过后的消息',
          '审批入群后其他群成员没有收到消息',
        );
      },
      skip: needsDesktop,
      timeout: const Timeout(Duration(seconds: 60)),
    );
    for (final group in [false, true]) {
      test(
        '桌面端与移动端双向收发、引用、同账号同步 ${group ? "群聊" : "私聊"}',
        () => desktopExchange(group: group),
        skip: needsDesktop,
        timeout: const Timeout(Duration(seconds: 60)),
      );
    }
    for (final video in [false, true]) {
      test(
        '后台结束${video ? "视频" : "语音"}通话，真实网关转发到桌面端通话窗口事件',
        () async {
          final mobile = await account(video ? 'vma' : 'ama');
          final desktop = await account(video ? 'vdb' : 'adb');
          await connect(mobile, desktop);
          final peer = desktop.api.userId;
          final chat = await mobile.ensureChat(peer);
          final calls = Calls(mobile);
          addTearDown(calls.dispose);
          await withDesktop(
            desktop,
            {'type': 'call-end', 'sessionId': chat.session, 'peerId': mobile.api.userId},
            (step) async {
              await step('READY');
              final invite =
                  await desktop.api.post('voip/v1/av-call/user/invite', {
                        'userId': mobile.api.userId,
                        'callType': video ? 'video' : 'audio',
                      })
                      as Json;
              expect(invite['sessionId'], chat.session);
              final call = Conversation(peer, false, video, sid: chat.session)
                ..phase = Phase.talking;
              call.elapsed.start();
              calls.active = call;
              calls.minimize();
              mobile.foreground = false;
              await calls.end();
              expect(calls.active, isNull);
            },
          );
        },
        skip: needsDesktop,
        timeout: const Timeout(Duration(seconds: 60)),
      );
    }
    test('通话邀请、挂断和应答记录跨账号传递', () async {
      final a = await account('va'), b = await account('vb');
      await connect(a, b);
      final chat = await a.ensureChat(b.api.userId);
      Future<Json> signal(LiveSession session, String action) => session.events
          .firstWhere((e) => e['type'] == 'call' && (e['content'] as Json?)?['action'] == action)
          .timeout(const Duration(seconds: 8));
      final ringing = signal(b.api, 'invite');
      final invite =
          await a.api.post('voip/v1/av-call/user/invite', {
                'userId': b.api.userId,
                'callType': 'audio',
              })
              as Json;
      final payload = (await ringing)['content']! as Json;
      expect(payload['sessionId'], invite['sessionId']);
      expect(payload['fromId'], a.api.userId);
      final end = signal(a.api, 'hangup');
      await b.api.post('voip/v1/av-call/user/hangup', {'userId': a.api.userId});
      expect(((await end)['content'] as Json?)?['sessionId'], invite['sessionId']);
      await a.api.post('basic/v1/message/send', {
        'sessionId': chat.session,
        'clientMsgId': 'test-record',
        'msgType': 'call_record',
        'content': {'callType': 'audio', 'callStatus': 'ended', 'duration': 8},
      });
      await b.refresh();
      await b.ensureChat(a.api.userId);
      await b.loadHistory(a.api.userId);
      expect(b.current.peer(a.api.userId).messages.last.text, '语音通话 · 0:08');
    });
    test('contacts and real-time messages', () async {
      final a = await account('a'), b = await account('b');
      await connect(a, b);
      final id = b.api.userId;
      final chat = await a.ensureChat(id);
      expect(await a.send(id, const Message(id: 0, text: '联调消息')), isTrue);
      for (var i = 0; i < 40 && (await b.api.cached(chat.session)).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(await b.api.cached(chat.session), isNotEmpty, reason: 'websocket');
      await b.refresh();
      await b.loadHistory(a.api.userId);
      expect(b.current.peer(a.api.userId).messages.last.text, '联调消息');
      expect(await b.readChat(a.api.userId), isTrue);
      expect(await a.savePeer(a.current.peer(id).copyWith(pinned: true)), isTrue);
      expect(a.current.peer(id).pinned, isTrue);
      expect(await a.deleteMessage(id, a.current.peer(id).messages.last.id), isTrue);
      await a.refresh();
      await a.loadHistory(id);
      expect(a.current.peer(id).messages, isEmpty);
      expect(await a.hide(id), isTrue);
      expect(a.current.peer(id).hidden, isTrue);
      expect(a.current.friends, isNotEmpty);
      expect(await a.remove(id), isTrue);
      expect(a.current.friends, isEmpty);
    });
    test('同一好友申请并发重试只保留一条，撤销后允许重新申请', () async {
      final alerts = <String>[];
      final a = await account('fa'), b = await account('fb', onStatus: alerts.add);
      Future<void> apply() async {
        await a.basic('apply/add/friend', {
          'peerId': b.api.userId,
          'applySource': 'search',
          'describe': '你好',
        });
      }

      await Future.wait([apply(), apply(), apply()]);
      await b.refresh();
      expect(b.current.waiting, 1, reason: '同一申请被重复保存');
      final old = b.current.applications.single;
      expect(await a.decide(old, 'cancel'), isTrue);
      await waitForDelivery(() => b.current.waiting == 0, '对方撤回后仍显示可同意');
      expect(await b.decide(old, 'agree/friend'), isFalse);
      expect(alerts, contains('这条申请已撤回'));
      await apply();
      await waitForDelivery(() => b.current.waiting == 1, '重新申请未到达');
      final next = b.current.applications.singleWhere((r) => r['status'] == 'wait');
      expect(next['id'], isNot(old['id']));
      expect(await b.decide(next, 'reject'), isTrue);
      await waitForDelivery(
        () => a.current.applications.any((r) => r['id'] == next['id'] && r['status'] == 'reject'),
        '拒绝后申请方没有更新',
      );
    });

    test('双方同时申请，任一方同意后旧申请不能在删除好友后恢复关系', () async {
      final a = await account('fc'), b = await account('fd');
      final alice = a.api.userId, bob = b.api.userId;
      await Future.wait([
        a.apply(b.current.me.copyWith(id: bob)),
        b.apply(a.current.me.copyWith(id: alice)),
      ]);
      await Future.wait([a.refresh(), b.refresh()]);
      final incoming = a.current.applications.singleWhere((r) => r['userId'] == bob);
      final reverse = b.current.applications.singleWhere((r) => r['userId'] == alice);
      expect(await a.decide(incoming, 'agree/friend'), isTrue);
      expect(a.current.friends.single.id, bob);
      expect(await a.remove(bob), isTrue);
      expect(await b.decide(reverse, 'agree/friend'), isFalse, reason: '旧申请恢复了已经删除的好友');
      await a.refresh();
      expect(a.current.friends, isEmpty);
      expect(b.current.waiting, 0);
      expect(await a.apply(b.current.me.copyWith(id: bob)), isTrue);
      await b.refresh();
      final newRequest = b.current.applications.singleWhere((r) => r['status'] == 'wait');
      expect(await b.decide(newRequest, 'agree/friend'), isTrue);
      await waitForDelivery(() => a.current.friends.any((p) => p.id == bob), '重新添加后申请方未同步');
      expect(await a.send(bob, const Message(id: 0, text: '又见面了')), isTrue);
      await waitForDelivery(
        () => b.current.peer(alice).messages.lastOrNull?.text == '又见面了',
        '重新成为好友后无法收发',
      );
    });

    test('同意好友后申请人无需手动刷新即可发消息', () async {
      final a = await account('fe'), b = await account('ff');
      final bob = b.api.userId;
      expect(await a.apply(b.current.me.copyWith(id: bob)), isTrue);
      await waitForDelivery(() => b.current.waiting == 1, '新申请没有及时到达');
      expect(await b.decide(b.current.applications.single, 'agree/friend'), isTrue);
      await waitForDelivery(() => a.current.friends.any((p) => p.id == bob), '已同意但申请人仍未看到好友');
      expect(await a.send(bob, const Message(id: 0, text: '你好')), isTrue);
      await waitForDelivery(
        () => b.current.peer(a.api.userId).messages.lastOrNull?.text == '你好',
        '同意后未收到消息',
      );
    });

    test('passive refresh preserves desktop badges and stale approvals fail', () async {
      final a = await account('n'), b = await account('o');
      expect(await a.apply(b.current.me.copyWith(id: b.api.userId)), isTrue);
      await b.refresh();
      final request = b.current.applications.single;
      Future<int> badge() async =>
          (await b.api.list(
                'user-badge/list',
              )).firstWhere((row) => row['badgeCode'] == 'new-friend')['unreadCount']!
              as int;
      expect(await badge(), 1);
      await b.refreshRequests(opened: 'requests');
      expect(await badge(), 0);
      expect(await a.decide(request, 'cancel'), isTrue);
      expect(await b.decide(request, 'agree/friend'), isFalse);
      await b.refresh();
      expect(b.current.friends, isEmpty);
    });
    test('pages of older chat messages do not duplicate the newest records', () async {
      final a = await account('p'), b = await account('q');
      await connect(a, b);
      final target = b.api.userId;
      final chat = await a.ensureChat(target);
      for (var i = 0; i < 52; i++) {
        await a.api.post('basic/v1/message/send', {
          'sessionId': chat.session,
          'clientMsgId': 'page-$i',
          'msgType': 'text',
          'content': {'text': 'message-$i'},
        });
      }
      await a.loadHistory(target);
      expect(a.hasEarlier(target), isTrue);
      final firstDay = a.current.peer(target).messages.first.day;
      final day = DateTime.parse(firstDay);
      expect(a.mayHaveMoreOn(target, firstDay), isTrue);
      expect(a.mayHaveMoreOn(target, HistoryDates.key(day.add(const Duration(days: 1)))), isFalse);
      await a.loadHistory(target, earlier: true);
      expect(a.current.peer(target).messages.length, 52);
      expect(a.hasEarlier(target), isFalse);
      final messages = a.current.peer(target).messages;
      final filtered = await searchChats(
        [a.current.peer(target)],
        (text: 'message-', kind: SearchKind.all),
        dates: HistoryDates(DateTime.parse(messages.first.day), DateTime.parse(messages.last.day)),
        room: target,
        history: true,
        limit: 60,
        cancelled: () => false,
      );
      expect(filtered!.messages, hasLength(52));
      expect(filtered.messages.last.message.clock, matches(r'^\d\d:\d\d$'));
    });
    test('group membership and notices', () async {
      final a = await account('c'), b = await account('d'), c = await account('e');
      await connect(a, b);
      await connect(a, c);
      final id = (await a.createGroup([b.api.userId]))!;
      Peer group() => a.current.peer(id);
      expect(group().admin, isTrue);
      final friend = a.current.peer(b.api.userId);
      await a.basic('contacts/remark/update', {'peerId': friend.id, 'remark': '个人备注'});
      await a.refresh();
      await b.basic('group/nickname/update', {'groupId': id, 'groupNickName': '群内称呼'});
      expect(await a.loadGroup(id), isTrue);
      expect(group().memberLabel(a.current.peer(friend.id)), '群内称呼');
      expect(a.current.peer(friend.id).label, '个人备注');
      await b.basic('group/nickname/update', {'groupId': id, 'groupNickName': ''});
      expect(await a.loadGroup(id), isTrue);
      expect(group().memberLabel(a.current.peer(friend.id)), '个人备注');
      expect(await a.members(id, [c.api.userId], remove: false), isTrue);
      await waitForDelivery(() => c.current.peer(id).group, '被邀请人没有自动刷新群聊');
      expect(group().members, contains(c.api.userId));
      expect(await a.saveNotice(id, '公告一', false), isTrue);
      expect(await a.saveNotice(id, '公告二', true), isTrue);
      expect(group().notices.length, 2);
      final key = group().notices.first.id;
      expect(await a.saveNotice(id, '修订', true, editing: key), isTrue);
      await b.refresh();
      expect(await b.loadGroup(id), isTrue);
      expect(b.current.peer(id).notices.first.text, '修订');
      expect(await a.saveNotice(id, '', false, editing: key, delete: true), isTrue);
      expect(await a.send(id, const Message(id: 0, text: '群消息')), isTrue);
      await b.ensureChat(id);
      // Test the history API separately. A WS-delivered item in the cache can mask an empty page.
      final page = await b.basic('message/page', {'toId': id, 'page': 1, 'pageSize': 50}) as Json;
      expect(
        (page['records']! as List<Object?>).whereType<Json>().any(
          (m) => m['sceneType'] == 'group' && (m['content'] as Json?)?['text'] == '群消息',
        ),
        isTrue,
      );
      await b.loadHistory(id);
      expect(b.current.peer(id).messages.last.text, '群消息');
      expect(await a.members(id, [c.api.userId], remove: true), isTrue);
      await waitForDelivery(() => c.current.peer(id).removed, '被移除的成员仍然在群里');
      await a.refreshRequests(opened: 'notices');
      expect(await c.apply(group()), isTrue);
      await waitForDelivery(() => a.current.groupBadge, '群主未收到入群红点');
      await a.refreshRequests();
      expect(a.current.groupBadge, isTrue);
      await a.refreshRequests(opened: 'notices');
      await a.refreshRequests();
      expect(a.current.groupBadge, isFalse, reason: '已经查看过的申请不能在刷新后重新标为未读');
      final req = a.current.applications.firstWhere((r) => r['peerId'] == id);
      expect(await b.decide(req, 'agree/group'), isFalse);
      expect(await a.decide(req, 'agree/group'), isTrue);
      expect(await a.decide(req, 'agree/group'), isFalse);
      await waitForDelivery(() => c.current.active.any((p) => p.id == id), '审批后群聊没有自动恢复');
      expect(c.current.active.map((p) => p.id), contains(id));

      expect(await b.loadGroup(id), isTrue);
      expect(b.current.peer(id).removableMemberIds, isEmpty);
      expect(await b.members(id, [c.api.userId], remove: true), isFalse);
      await a.basic('group/set-admin', {
        'groupId': id,
        'addAdminList': [b.api.userId, c.api.userId],
      });
      await waitForDelivery(() => b.current.peer(id).admin, '打开的群资料未收到管理员变更');
      expect(b.current.peer(id).admin, isTrue);
      expect(await b.members(id, [a.api.userId], remove: true), isFalse);
      expect(await b.members(id, [c.api.userId], remove: true), isFalse);
      expect(await a.loadGroup(id), isTrue);
      expect(group().removableMemberIds, containsAll([b.api.userId, c.api.userId]));
      await a.basic('group/set-admin', {
        'groupId': id,
        'removeAdminList': [c.api.userId],
      });
      await waitForDelivery(
        () => b.current.peer(id).removableMemberIds.contains(c.api.userId),
        '取消管理员后可移除名单没有自动变化',
      );
      expect(b.current.peer(id).removableMemberIds, {c.api.userId});
      expect(await b.members(id, [c.api.userId], remove: true), isTrue);
      expect(await a.loadGroup(id), isTrue);
      expect(group().members, isNot(contains(c.api.userId)));
      expect(await b.remove(id), isTrue);
      await waitForDelivery(() => !group().members!.contains(b.api.userId), '成员退群后群主仍显示旧名单');
      expect(await a.remove(id), isTrue);
    });
    test('好友停留在旧详情，作者隐藏过往后不可继续点赞评论，恢复可见后可正常互动', () async {
      final a = await account('pv'), b = await account('pw');
      await connect(a, b);
      expect(await a.publish(const Moment(id: 0, who: 'me', text: '过往可见范围')), isTrue);
      expect(await b.loadTimeline(null), isTrue);
      final id = b.current.posts.single.id;
      Future<void> setDays(int days) async {
        await a.api.post('basic/v1/moment/setting/expire-days', {'expireDays': days});
      }

      await setDays(-1);
      final liked = await b.like(id);
      final commented = await b.comment(id, '旧页面', null);
      expect([liked, commented], [false, false]);
      expect(b.current.posts.single.liked, isFalse);
      expect(await a.loadTimeline('me'), isTrue);
      expect(a.current.posts.single.count, 0);
      expect(a.current.posts.single.comments, isEmpty);
      await setDays(0);
      expect(await b.loadTimeline(null), isTrue);
      expect(await b.like(id), isTrue);
      expect(await b.comment(id, '恢复可见', null), isTrue);
      expect(await a.loadTimeline('me'), isTrue);
      expect(a.current.posts.single.count, 1);
      expect(a.current.posts.single.comments.single.text, '恢复可见');
    });
    test('moments across friends', () async {
      final a = await account('f'), b = await account('g');
      await connect(a, b);
      expect(await a.publish(const Moment(id: 0, who: 'me', text: '测试动态')), isTrue);
      await b.loadTimeline(null);
      final id = b.current.posts.first.id;
      expect(await b.like(id), isTrue);
      expect(b.current.posts.first.likerIds, ['me']);
      expect(await b.comment(id, '你好', null), isTrue);
      await a.loadTimeline('me');
      final post = a.current.posts.first;
      expect(post.count, 1);
      expect(post.likerIds, [b.api.userId]);
      expect(post.comments.first.text, '你好');
      expect(await a.comment(id, '回复', post.comments.first.id), isTrue);
      expect(await b.like(id), isTrue);
      expect(b.current.posts.first.likerIds, isEmpty);
      expect(await a.refreshMoment(id), isTrue);
      expect(a.current.posts.first.likerIds, isEmpty);
      expect(a.current.posts.first.count, 0);
      expect(await a.deletePost(id), isTrue);
      expect(
        await a.publish(const Moment(id: 0, who: 'me', text: '私密', audience: '仅自己可见')),
        isTrue,
      );
      await a.loadTimeline('me');
      expect(a.current.posts.first.audience, '仅自己可见');
      final privateId = a.current.posts.first.id;
      await b.loadTimeline(a.api.userId);
      expect(b.current.timelines[a.api.userId], isNot(contains(privateId)));
      await b.loadTimeline(null);
      expect(b.current.feedIds, isNot(contains(id)));
    });
    test('profile, contact metadata and login restoration', () async {
      final a = await account('i'), b = await account('j');
      await connect(a, b);
      final id = b.api.userId;
      expect(await a.savePeer(a.current.me.copyWith(name: '林语用户', signature: '个人签名')), isTrue);
      expect(a.current.me.signature, '个人签名');
      await a.api.post('basic/v1/user/profile/update', {'signature': ''});
      await a.loadProfile();
      expect(a.current.me.signature, '个人签名');
      expect(await a.savePeer(a.current.me.copyWith(signature: '')), isTrue);
      expect(a.current.me.signature, isEmpty);
      expect(a.current.me.name, '林语用户');
      expect(await a.savePeer(a.current.peer(id).copyWith(remark: '设计师')), isTrue);
      expect(a.current.peer(id).remark, '设计师');
      expect(await a.savePeer(a.current.peer(id).copyWith(tag: '同事')), isTrue);
      expect(a.current.peer(id).tag, '同事');
      expect(await a.savePeer(a.current.peer(id).copyWith(muted: true)), isTrue);
      expect(a.current.peer(id).muted, isTrue);
      await a.persisted;
      expect((await restore(a.api)).me.name, '林语用户');
      final resumed = LiveSession(origin, a.api.store, platform: 'android');
      addTearDown(resumed.close);
      await resumed.resume(a.api.userId, a.api.token);
      expect(resumed.userId, a.api.userId);
    });
    test('分享和转发非好友名片仅携带公开姓名和用户 ID，支持读取头像', () async {
      final a = await account('ca'), b = await account('cb'), c = await account('cc');
      expect(await c.savePeer(c.current.me.copyWith(name: '小乔')), isTrue);
      expect(await c.changePicture('assets/sticker/1.png', cover: false), isTrue);
      await connect(a, b);
      await connect(a, c);
      final owner = c.api.userId;
      final person = a.current.peer(owner);
      expect(await a.savePeer(person.copyWith(remark: '内部备注')), isTrue);
      final card = contactCard(a.current.peer(owner));
      expect(await a.send(b.api.userId, card), isTrue);
      await b.refresh();
      await b.loadHistory(a.api.userId);
      final chat = b.current.peer(a.api.userId);
      final received = chat.messages.last;
      expect(received.card, owner);
      expect(received.text, '[名片] 小乔');
      expect(b.current.friends.any((p) => p.id == owner), isFalse);
      final avatar = await b.basic('user/avatar/get', {'userId': owner}) as String;
      expect(avatar, isNotEmpty);
      final response = await downloadFile(b.map.url(avatar));
      expect(
        await response.data!.stream.expand<int>((chunk) => chunk).toList(),
        await File('assets/sticker/1.png').readAsBytes(),
      );
      expect(await b.send(a.api.userId, received, sourceSession: chat.session), isTrue);
      await a.loadHistory(b.api.userId);
      final forwarded = a.current.peer(b.api.userId).messages.last;
      expect(forwarded.card, owner);
      expect(forwarded.text, received.text);
    });
    test('跨端语音上传、下载、时长与引用', () async {
      final a = await account('vo'), b = await account('vi');
      await connect(a, b);
      // One second of synthetic silence, AAC in an M4A container like the recorder.
      final audio = File('test/fixtures/silence.m4a');
      final recipient = b.api.userId;
      final sender = a.api.userId;
      expect(
        await a.send(recipient, Message(id: 0, text: '[语音]', voice: 1, voicePath: audio.path)),
        isTrue,
      );
      await b.refresh();
      await b.loadHistory(sender);
      final voice = b.current.peer(sender).messages.last;
      expect(voice.voice, 1);
      final download = await downloadFile(voice.voicePath!);
      expect(
        await download.data!.stream.expand<int>((chunk) => chunk).toList(),
        await audio.readAsBytes(),
      );
      expect(await b.send(sender, Message(id: 0, text: '听到了', quoteId: voice.remoteId)), isTrue);
      await a.loadHistory(recipient);
      final response = a.current.peer(recipient).messages.last;
      expect(response.quoteId, voice.remoteId);
      expect(response.quote, '[语音] 1″');
    });

    test('media and message attachments', () async {
      final a = await account('k'), b = await account('l');
      await connect(a, b);
      final id = b.api.userId;
      final file = File('assets/sticker/0.png');
      expect(await a.changePicture(file.path, cover: false), isTrue);
      expect(await a.changePicture(file.path, cover: true), isTrue);
      expect(await a.loadTimeline('me'), isTrue);
      await b.loadTimeline(a.api.userId);
      expect(b.current.peer(a.api.userId).cover, isNotEmpty);
      expect(a.current.me.cover, b.current.peer(a.api.userId).cover);
      final original = a.current.me.cover;
      // The service exposes the background revision at one-second precision.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(await a.changePicture('assets/sticker/1.png', cover: true), isTrue);
      expect(await a.loadTimeline('me'), isTrue);
      expect(await b.loadTimeline(a.api.userId), isTrue);
      expect(a.current.me.cover, b.current.peer(a.api.userId).cover);
      expect(a.current.me.cover, isNot(original));
      await b.ensureAvatar(b.current.peer(a.api.userId));
      expect(b.current.peer(a.api.userId).avatarUrl, isNotEmpty);
      expect(await a.send(id, Message(id: 0, text: '[图片]', image: file.path)), isTrue);
      final first = a.current.peer(id).messages.last;
      expect(first.image, isNotNull);
      expect(await a.send(id, Message(id: 0, text: '引用', quoteId: first.remoteId)), isTrue);
      expect(a.current.peer(id).messages.last.quoteId, first.remoteId);
      expect(
        await a.send(
          id,
          Message(
            id: 0,
            text: '[文件]',
            file: DriveFile(
              id: '',
              name: 'bird.png',
              size: '10 KB',
              kind: 'img',
              localPath: file.path,
              exactBytes: await file.length(),
            ),
          ),
        ),
        isTrue,
      );
      await b.refresh();
      await b.loadHistory(a.api.userId);
      final received = b.current.peer(a.api.userId).messages;
      final reply = received.singleWhere((m) => m.quoteId == first.remoteId);
      expect(reply.quote, '[图片]');
      expect(received.singleWhere((m) => m.remoteId == reply.quoteId).author, a.api.userId);
      final url = b.current.peer(a.api.userId).messages.last.file!.url!;
      final data = await (await downloadFile(
        url,
      )).data!.stream.expand<int>((bytes) => bytes).toList();
      expect(data, await file.readAsBytes());
      final clip = File('test/support/blue.mp4');
      final video = PickedMedia(clip.path, poster: file.path, size: await clip.length());
      expect(await a.send(id, video.asMessage()), isTrue);
      await b.refresh();
      await b.loadHistory(a.api.userId);
      final movie = b.current.peer(a.api.userId).messages.last;
      expect(movie.messageType, 'video');
      expect(movie.file!.name, 'blue.mp4');
      expect(movie.file!.bytes, await clip.length());
      for (final (link, source) in [(movie.file!.url!, clip), (movie.file!.image!, file)]) {
        final response = await downloadFile(link);
        final bytes = await response.data!.stream.expand<int>((chunk) => chunk).toList();
        expect(bytes, await source.readAsBytes());
      }
      expect(await a.publish(Moment(id: 0, who: 'me', text: '有图', image: file.path)), isTrue);
      await b.loadTimeline(null);
      expect(b.current.posts.first.image, isNotNull);
      final paths = [for (var i = 0; i < Moment.maxPhotos; i++) 'assets/sticker/$i.png'];
      expect(await a.publish(Moment(id: 0, who: 'me', text: '九宫格', images: paths)), isTrue);
      await b.loadTimeline(null);
      final grid = b.current.posts.firstWhere((post) => post.text == '九宫格');
      expect(grid.photos, hasLength(9));
      for (final (index, link) in grid.photos.indexed) {
        final response = await downloadFile(link);
        final bytes = await response.data!.stream.expand<int>((chunk) => chunk).toList();
        expect(bytes, await File(paths[index]).readAsBytes());
      }
      expect(
        await a.publish(Moment(id: 0, who: 'me', text: '超限', images: [...paths, paths.first])),
        isFalse,
      );
    });
    test('cloud file lifecycle', () async {
      final a = await account('h');
      expect(a.current.quota, greaterThan(0));
      expect(await a.driveAction('dir/create', {'dirName': '资料', 'parentId': 'root'}), isTrue);
      final dir = a.current.folders.single;
      final folder = await Directory.systemTemp.createTemp('linyu-');
      addTearDown(() => folder.delete(recursive: true));
      final file = await File('${folder.path}/test.txt').writeAsString(suffix);
      expect(
        await a.uploadFile(
          DriveFile(id: '', name: 'test.txt', kind: 'txt', localPath: file.path, size: '10 B'),
          dir,
          (_) {},
        ),
        isTrue,
      );
      final item = a.current.files.firstWhere((f) => !f.directory);
      expect(item.parent, dir);
      final b = await account('m');
      await connect(a, b);
      expect(
        await a.send(b.api.userId, Message(id: 0, text: '分享', cloud: true, file: item)),
        isTrue,
      );
      await b.refresh();
      await b.loadHistory(a.api.userId);
      final shared = b.current.peer(a.api.userId).messages.last.file!;
      expect(shared.id, item.id);
      expect(
        await b.driveAction('file/transfer', {
          'spaceFileIds': [shared.id],
          'targetDirId': 'root',
        }),
        isTrue,
      );
      expect(b.current.files.single.name, item.name);
      expect(
        await a.driveAction('file/rename', {'spaceFileId': item.id, 'newName': 'updated.txt'}),
        isTrue,
      );
      expect(
        await a.driveAction('file/move', {
          'spaceFileIds': [item.id],
          'targetParentId': 'root',
        }),
        isTrue,
      );
      expect(a.current.files.firstWhere((f) => f.id == item.id).parent, 'root');
      expect(
        await a.driveAction('file/delete', {
          'spaceFileIds': [item.id, dir],
        }),
        isTrue,
      );
      expect(a.current.files, isEmpty);
      final bin = await a.loadRecycle();
      expect(bin.map((e) => e.file.name), unorderedEquals(['资料', 'updated.txt']));
      expect(bin.every((e) => e.id != e.file.id && e.expiresAt!.isAfter(DateTime.now())), isTrue);
      expect(await b.loadRecycle(), isEmpty);
      final recycleIds = bin.map((entry) => entry.id).toList();
      expect(await a.changeRecycle(RecycleAction.restore, recycleIds), isTrue);
      expect(await a.loadRecycle(), isEmpty);
      expect(a.current.files.map((f) => f.id), unorderedEquals([item.id, dir]));
      expect(a.current.used, item.bytes);

      // Delete the parent alone. Its contents must come back with it.
      expect(
        await a.driveAction('file/move', {
          'spaceFileIds': [item.id],
          'targetParentId': dir,
        }),
        isTrue,
      );
      expect(
        await a.driveAction('file/delete', {
          'spaceFileIds': [dir],
        }),
        isTrue,
      );
      final folderEntry = (await a.loadRecycle()).single;
      expect(folderEntry.file.directory, isTrue);
      expect(await a.changeRecycle(RecycleAction.restore, [folderEntry.id]), isTrue);
      expect(a.current.files.firstWhere((f) => f.id == item.id).parent, dir);
      expect(
        await a.driveAction('file/delete', {
          'spaceFileIds': [item.id],
        }),
        isTrue,
      );
      final deleted = (await a.loadRecycle()).single;
      expect(await a.changeRecycle(RecycleAction.delete, [deleted.id]), isTrue);
      expect(await a.loadRecycle(), isEmpty);
      expect(a.current.files.single.id, dir);
      expect(
        await a.driveAction('file/delete', {
          'spaceFileIds': [dir],
        }),
        isTrue,
      );
      expect(await a.changeRecycle(RecycleAction.clear, const []), isTrue);
      expect(await a.loadRecycle(), isEmpty);
      expect(a.current.used, 0);
      expect(b.current.files.single.name, item.name);
    });
    test('按桌面端 5 MiB 边界中断网盘上传，手机续传后下载的大小和内容均一致', () async {
      final a = await account('up');
      final dir = await Directory.systemTemp.createTemp('linyu-resume-');
      addTearDown(() => dir.delete(recursive: true));
      const desktopChunk = 5 * 1024 * 1024;
      const name = 'resume.bin';
      final bytes = Uint8List(desktopChunk + 37);
      bytes.setAll(0, utf8.encode(suffix));
      bytes[desktopChunk - 1] = 87;
      bytes[desktopChunk] = 128;
      final original = sha256.convert(bytes);
      final file = await File('${dir.path}/$name').writeAsBytes(bytes);
      // Submit only chunk 0, as in linyu-client/src/utils/file/fileChunk.ts.
      await a.api.post(
        '$drivePath/upload/chunk',
        FormData.fromMap({
          'fileName': name,
          'fileHash': original.toString(),
          'chunkIndex': '0',
          'file': MultipartFile.fromBytes(
            Uint8List.sublistView(bytes, 0, desktopChunk),
            filename: name,
          ),
        }),
      );
      await a.media.uploadFile(file, name, folder: 'root');
      expect(await a.loadDrive(), isTrue);
      final response = await downloadFile(a.current.files.single.url!);
      var received = 0;
      final digest = await sha256
          .bind(
            response.data!.stream.map((block) {
              received += block.length;
              return block;
            }),
          )
          .first;
      expect(received, bytes.length);
      expect(digest, original);
    });
  }, skip: code == null);
}
