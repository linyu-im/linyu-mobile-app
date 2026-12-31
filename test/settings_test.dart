import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/features/settings/storage_usage.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/platform/notifications.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

const _disk = DiskUsage(total: 128 << 30, free: 53 << 30, resources: 87 << 20, data: 214 << 20);
const _url = 'https://test.invalid';

class _Reader extends StorageReader {
  _Reader(LocalStore db, this.root) : super(db, _url, 'self');
  final Directory root;
  @override
  Future<Directory> temporaryDirectory() async => root;
  @override
  Future<DiskUsage?> diskUsage() async => _disk;
}

class _Preview extends StorageReader {
  _Preview() : super(MemoryStore(), _url, 'self');
  int cleared = 0;
  bool fail = false;
  @override
  Future<UsageReport> measure() async {
    if (fail) throw const FileSystemException();
    return UsageReport(
      _disk,
      [if (cleared == 0) (file: File('example.jpg'), modified: DateTime(2020), size: 41 << 20)],
      const {'user1': 29 << 20, 'group1': 83 << 20},
      const [(key: 'other', syncKey: 'sync', bytes: 8 << 20)],
    );
  }

  @override
  Future<int> clearCache(UsageReport report) async {
    cleared++;
    return report.cache;
  }
}

Future<void> _settings(WidgetTester t) async {
  await tap(t, '我的');
  await tap(t, '设置');
}

void main() {
  test('旧版提醒关闭时不自动开启通话，预览可隐藏内容和姓名', () async {
    final session = LayoutSession();
    addTearDown(session.close);
    final w = await restore(session);
    final data = jsonDecode(jsonEncode(w.copyWith(alerts: false))) as Json;
    data.remove('callAlerts');
    data.remove('alertPreview');
    final old = Workspace.fromJson(data);
    expect(old.anyAlerts, isFalse);
    expect(old.alertPreview, AlertPreview.sender);
    expect(notificationText(AlertPreview.hidden, '夏禾', '行程'), genericMessage);
    expect(notificationText(AlertPreview.sender, '夏禾', '行程'), '夏禾 有新消息');
    expect(notificationText(AlertPreview.full, '夏禾', '行程\n已确定'), '夏禾：行程 已确定');
  });

  testWidgets('消息和通话独立保存，系统设置按通知类型跳转', (t) async {
    const channel = MethodChannel('chat.linyu.mobile/background');
    final bridge = t.binding.defaultBinaryMessenger;
    final destinations = <Object?>[];
    bridge.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'notificationStatus') return {'app': 'enabled', 'video': 'silent'};
      if (call.method == 'notificationSettings') destinations.add(call.arguments);
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    final session = LayoutSession();
    final scope = await start(t, session: session);
    await _settings(t);
    await snap(t, 'settings');
    await tap(t, '通知');
    await snap(t, 'notifications');
    expect(find.text('静音'), findsOneWidget);
    expect(find.text('系统设置'), findsNothing);
    expect(find.text('消息通知'), findsOneWidget);
    expect(find.text('通话通知'), findsOneWidget);
    expect(
      t.getSemantics(find.bySemanticsLabel('通话通知')),
      isSemantics(hasToggledState: true, isToggled: true, hasTapAction: true),
    );
    expect(t.getCenter(find.text('通知预览')).dy, closeTo(t.getCenter(find.text('仅显示发送人')).dy, 1));
    await tap(t, '新消息');
    await tap(t, '视频通话');
    await tap(t, '语音通话');
    expect(destinations, ['message', 'video', 'audio']);
    final ctrl = scope.read(workspaceProvider.notifier);
    await tap(t, '通知预览');
    await snap(t, 'preview-options');
    await tap(t, '隐藏发送人和内容');
    await tap(t, '消息提示音');
    await tap(t, '来电铃声');
    await tap(t, '来电振动');
    await tap(t, '新消息横幅');
    await tap(t, '消息通知');
    expect(ctrl.current.notifyCalls, isTrue);
    expect(ctrl.current.alerts, isFalse);
    expect(find.text('消息提示音'), findsNothing);
    await tap(t, '通话通知');
    expect(ctrl.current.anyAlerts, isFalse);
    expect(
      t.getSemantics(find.bySemanticsLabel('通话通知')),
      isSemantics(hasToggledState: true, isToggled: false, hasTapAction: true),
    );
    expect(find.text('应用内提醒'), findsNothing);
    expect(find.text('系统通知设置'), findsOneWidget);
    await tap(t, '消息通知');
    await ctrl.persisted;
    final saved = await restore(session);
    expect(saved.alerts, isTrue);
    expect(saved.notifyCalls, isFalse);
    expect(saved.messageSound, isFalse);
    expect(saved.callSound, isFalse);
    expect(saved.callVibration, isFalse);
    expect(saved.inAppBanner, isFalse);
    expect(saved.alertPreview, AlertPreview.hidden);
  });

  testWidgets('系统权限关闭时只提示一次，仍可直接打开林语的通知设置', (t) async {
    const channel = MethodChannel('chat.linyu.mobile/background');
    final bridge = t.binding.defaultBinaryMessenger;
    final targets = <Object?>[];
    bridge.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'notificationStatus') {
        return {'app': 'off', 'message': 'off', 'audio': 'off', 'video': 'off'};
      }
      if (call.method == 'notificationSettings') targets.add(call.arguments);
      return null;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(channel, null));
    await start(t);
    await _settings(t);
    await tap(t, '通知');
    expect(find.textContaining('已关闭'), findsOneWidget);
    await tap(t, '系统通知已关闭');
    expect(targets, [null]);
  });

  testWidgets('窄屏大字号时通知预览上下排列，保留语音和视频通话入口', (t) async {
    await start(t, size: const Size(320, 740), scale: 1.55);
    await tap(t, '我的');
    await t.ensureVisible(find.text('设置'));
    await settle(t);
    await tap(t, '设置');
    await t.ensureVisible(find.text('通知'));
    await settle(t);
    await tap(t, '通知');
    await tap(t, '通知预览');
    await tap(t, '显示发送人和内容');
    expect(
      t.getTopLeft(find.text('显示发送人和内容')).dy,
      greaterThanOrEqualTo(t.getBottomLeft(find.text('通知预览')).dy),
    );
    await snap(t, 'notifications-large');
    await t.ensureVisible(find.text('视频通话'));
    await settle(t);
    expect(find.text('语音通话').hitTestable(), findsOneWidget);
    expect(find.text('视频通话').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('设置和存储空间布局，预览、取消与确认清理 dark=$dark', (t) async {
      final reader = _Preview();
      await start(
        t,
        dark: dark,
        storageReader: reader,
        size: dark ? const Size(335, 750) : const Size(393, 852),
      );
      await _settings(t);
      await t.ensureVisible(find.text('服务器设置'));
      await settle(t);
      await tap(t, '服务器设置');
      await snap(t, 'server-$dark');
      await back(t);
      await tap(t, '存储空间');
      await snap(t, 'storage-$dark');
      expect(find.text('301.0 MB'), findsOneWidget);
      expect(find.text('112.0 MB'), findsOneWidget);
      await tap(t, '管理');
      expect(find.text('夏禾'), findsOneWidget);
      await tap(t, '清理');
      await tap(t, '取消');
      await back(t);
      await tap(t, '清理');
      await tap(t, '取消');
      expect(reader.cleared, 0);
      await tap(t, '清理');
      await tap(t, '清理');
      expect(reader.cleared, 1);
      expect(find.text('0 KB'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await settle(t);
      await back(t);
      await tap(t, '通知');
      await snap(t, 'notifications-$dark');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('存储统计失败可重试', (t) async {
    final reader = _Preview()..fail = true;
    await start(t, storageReader: reader);
    await _settings(t);
    await tap(t, '存储空间');
    reader.fail = false;
    await tap(t, '重试');
    expect(find.text('301.0 MB'), findsOneWidget);
  });

  test('只删除确认过的旧副本，保留新文件、同名变更、其他目录、草稿和发件箱引用', () async {
    final dir = await Directory.systemTemp.createTemp('linyu-storage-test-');
    addTearDown(() => dir.delete(recursive: true));
    final db = LocalStore(NativeDatabase.memory());
    addTearDown(db.close);
    final reader = _Reader(db, dir);
    Future<File> create(String name, {bool old = true}) async {
      final file = await File('${dir.path}/$name').create(recursive: true);
      await file.writeAsString('123456');
      if (old) await file.setLastModified(DateTime(2021));
      return file;
    }

    const uuid = 'aab44fab-4487-4ee1-b612-98765432100';
    final stale = await create('${uuid}1.jpg');
    final changed = await create('${uuid}2.m4a');
    final pending = await create('${uuid}3.m4a');
    final draft = await create('${uuid}4.jpg');
    final other = await create('my-photo.jpg');
    final nested = await create('other/${uuid}5.jpg');
    final fresh = await create('${uuid}6.jpg', old: false);
    await db.write(
      jsonEncode([_url, 'self', 's', 'outbox']),
      jsonEncode({'pending': pending.path}),
    );
    await db.write(jsonEncode(['mobile-v2', _url, 'another']), jsonEncode({'draft': draft.path}));
    final report = await reader.measure();
    expect(report.cache, 12);
    await changed.writeAsString('new');
    expect(await reader.clearCache(report), 6);
    expect(await stale.exists(), isFalse);
    for (final file in [changed, pending, draft, other, nested, fresh]) {
      expect(await file.exists(), isTrue, reason: file.path);
    }
    expect((await reader.measure()).cache, 0);
  });

  test('SQLite 统计按账号和服务器隔离，保留草稿、删除边界、发件箱和新的来信', () async {
    final dir = await Directory.systemTemp.createTemp('linyu-db-test-');
    addTearDown(() => dir.delete(recursive: true));
    final db = LocalStore(NativeDatabase.memory());
    addTearDown(db.close);
    final reader = _Reader(db, dir);
    final api = LiveSession(_url, db, platform: 'android')..userId = 'self';
    addTearDown(api.close);
    final current = jsonEncode([_url, 'self', 'user1']);
    final other = jsonEncode([_url, 'two', 'user1']);
    final different = jsonEncode(['https://else.invalid', 'self', 'user1']);
    final cursor = jsonEncode([_url, 'two', 'user1', 'synced']);
    const body = '[{"id":"5","text":"你好"}]';
    for (final key in [current, other, different]) {
      await db.write(key, body);
    }
    await db.write(cursor, '5');
    final keep = {
      jsonEncode([_url, 'self', 'hidden:user1']): '["7"]',
      jsonEncode([_url, 'two', 'hidden:user1']): '["2"]',
      jsonEncode([_url, 'two', 'user1', 'clearedThrough']): '2',
      jsonEncode([_url, 'two', 'user1', 'outbox']): '{"text":"待发送"}',
      jsonEncode(['mobile-v2', _url, 'two']): '{"draft":"草稿"}',
      jsonEncode([_url, 'self', 'user1', 'outbox']): '{"text":"待发送"}',
      'unrelated': '[1]',
    };
    for (final e in keep.entries) {
      await db.write(e.key, e.value);
    }
    final report = await reader.measure();
    expect(report.chat, utf8.encode(body).length);
    expect(report.other, report.chat * 2);
    await reader.clearOtherCaches(report);
    for (final key in [other, different, cursor]) {
      expect(await db.read(key), isNull);
    }
    expect(await db.read(current), body);
    await db.write(current, '[{"id":"5"},{"id":"6"}]');
    await api.eraseHistory('user1', through: '5');
    expect(await api.cached('user1'), [
      {'id': '6'},
    ]);
    for (final e in keep.entries) {
      expect(await db.read(e.key), e.value);
    }
  });
}
