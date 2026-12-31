import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/chat.dart';
import 'package:linyu/features/contacts/contacts.dart';
import 'package:linyu/platform/notifications.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

const _channel = MethodChannel('chat.linyu.mobile/background');

class _Session extends LayoutSession {
  final opened = <String>[];
  final groupReads = <String>[];
  int? unread;
  bool unavailable = false;
  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.startsWith('basic/v1/apply/list/group')) {
      groupReads.add(path);
      if (unread != null) {
        return <Json>[
          {'type': 'group', 'id': '901', 'peerId': 'design', 'userId': 'he', 'status': 'wait'},
        ];
      }
    }
    if (path == 'basic/v1/user-badge/list') {
      if (unavailable) throw Exception('badge unavailable');
      return <Json>[
        if (unread != null) {'badgeCode': 'group-notion', 'unreadCount': unread},
      ];
    }
    if (path == 'basic/v1/apply/list/friend') opened.add('requests');
    if (path == 'basic/v1/notice/list/group') opened.add('notices');
    return super.post(path, body);
  }
}

Future<void> _click(WidgetTester t, Object target) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    _channel.name,
    _channel.codec.encodeMethodCall(MethodCall('open', target)),
    null,
  );
  await settle(t);
}

String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

void main() {
  test('好友申请和入群申请分流', () {
    expect(applicationNotification({'type': 'group'}), 'notices');
    expect(applicationNotification({'type': 'friend'}), 'requests');
  });
  testWidgets('预取不消耗入群红点，桌面已看仍可审批，红点接口失败不丢申请', (t) async {
    final api = _Session()..unread = 1;
    final container = await start(t, session: api);
    final ctrl = container.read(workspaceProvider.notifier);
    await ctrl.refreshRequests();
    expect(ctrl.current.groupBadge, isTrue);
    expect(api.groupReads, everyElement('basic/v1/apply/list/group?peek=1'));
    api.unread = 0;
    await ctrl.refreshRequests();
    expect(ctrl.current.groupBadge, isFalse);
    api.unavailable = true;
    await ctrl.refreshRequests();
    expect(ctrl.current.groupBadge, isFalse);
    expect(ctrl.current.applications.singleWhere((r) => r['id'] == '901')['status'], 'wait');
    await ctrl.refreshRequests(opened: 'notices');
    expect(api.groupReads.last, 'basic/v1/apply/list/group?peek=0');
    await settle(t);
  });
  for (final kind in ['requests', 'notices']) {
    testWidgets('申请通知 $kind 点击只读对应列表，重复点击不叠页面', (t) async {
      final api = _Session();
      await start(t, session: api);
      await _click(t, kind);
      expect(find.byType(Requests), findsOneWidget);
      expect(t.widget<Requests>(find.byType(Requests)).mode, kind);
      expect(api.opened, [kind]);
      await _click(t, kind);
      await back(t);
      expect(find.byType(Requests), findsNothing);
    });
  }

  testWidgets('切账号或换服务器后忽略旧通知，仍能打开当前账号通知', (t) async {
    final api = _Session();
    await start(t, session: api);
    await _click(t, {'peer': 'he', 'recipient': _hash('previous')});
    await _click(t, {'peer': 'he', 'recipient': _hash('self'), 'server': _hash('other')});
    expect(find.byType(Chat), findsNothing);
    await _click(t, {'peer': 'he', 'recipient': _hash('self'), 'server': _hash(api.origin)});
    expect(find.byType(Chat), findsOneWidget);
    await _click(t, 'he');
    await back(t);
    expect(find.byType(Chat), findsNothing);
  });

  testWidgets('冷启动时的上一账号通知不能跳转', (t) async {
    final bridge = t.binding.defaultBinaryMessenger;
    bridge.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'ready') return {'peer': 'he', 'recipient': _hash('previous')};
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(_channel, null));
    await start(t);
    expect(find.byType(Chat), findsNothing);
  });

  test('离群后迟到的消息和非当前账号的私聊不提醒，允许新联系人通知', () async {
    final api = _Session();
    addTearDown(api.close);
    final initial = await restore(api);
    final state = initial.copyWith(
      threads: [const Peer(id: 'g', name: '旧群', removed: true)],
    );
    expect(
      notificationPeer({'sceneType': 'group', 'fromId': 'he', 'toId': 'g'}, state, 'self'),
      isNull,
    );
    expect(
      notificationPeer({'sceneType': 'user', 'fromId': 'he', 'toId': 'another'}, state, 'self'),
      isNull,
    );
    expect(
      notificationPeer({'sceneType': 'user', 'fromId': 'he', 'toId': 'self'}, state, 'self'),
      'he',
    );
  });
}
