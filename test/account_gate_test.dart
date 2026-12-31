import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/application.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/auth/connect.dart';
import 'package:linyu/features/auth/recent_accounts.dart';
import 'package:linyu/features/auth/startup.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/ui/brand.dart';

import 'support/fixtures.dart';

const _server = 'https://test.invalid';
const _originKey = 'linyu.mobile.origin.v1';
const _accountKey = 'linyu.mobile.account.v2';
const _vault = FlutterSecureStorage();
final _legacy = jsonEncode({'origin': _server, 'id': 'self', 'token': 'session-only'});

class _Session extends LayoutSession {
  _Session({this.reject = false, String handle = '', this.waitFor}) {
    loginAccount = handle;
  }
  final bool reject;
  final Future<void>? waitFor;
  bool resumed = false;

  @override
  String get token => 'session-only';

  @override
  Future<void> resume(String id, String credential) async {
    expect(id, 'self');
    expect(credential, token);
    resumed = true;
    await waitFor;
    if (reject) throw const ServiceError('登录失效');
  }
}

Future<void> _launch(WidgetTester t, {_Session? session}) async {
  final connections = <String>[];
  await t.pumpWidget(
    AccountGate(
      MemoryStore(),
      key: UniqueKey(),
      sessionFactory: (origin) {
        connections.add(origin);
        return session!;
      },
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
  expect(connections, session == null ? isEmpty : [_server], reason: '只能连接与凭据匹配的服务器');
}

Login _login(WidgetTester t) => t.widget<Login>(find.byType(Login));

String _input(WidgetTester t, String name) =>
    t.widget<TextField>(find.byKey(ValueKey(name))).controller!.text;

void main() {
  testWidgets('冷启动图标相对整屏居中，恢复慢时提示且图标不跳动，恢复成功直接进会话', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    t.view.padding = const FakeViewPadding(top: 46, bottom: 16);
    t.view.viewPadding = const FakeViewPadding(top: 46, bottom: 16);
    addTearDown(t.view.reset);
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy});
    final resume = Completer<void>();
    final client = _Session(waitFor: resume.future);
    await t.pumpWidget(AccountGate(MemoryStore(), sessionFactory: (_) => client));
    await t.pump(const Duration(milliseconds: 350));
    final mark = find.byType(LinyuMark);
    expect(t.getCenter(mark), const Offset(195, 422));
    expect(t.getSize(mark).width, 112);
    expect(find.text('正在连接林语'), findsNothing);
    expect(find.byType(Login), findsNothing);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('正在连接林语'), findsOneWidget);
    expect(t.getCenter(mark), const Offset(195, 422));
    resume.complete();
    await t.pumpAndSettle();
    expect(find.byType(LinyuApp), findsOneWidget);
    expect(find.byType(AccountProgress), findsNothing);
    expect(find.byType(Login), findsNothing);
  });

  testWidgets('深色横屏大字及减少动效时仍能看到状态，恢复结束无额外等待', (t) async {
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(640, 320);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy});
    final resume = Completer<void>();
    final client = _Session(waitFor: resume.future, reject: true);
    await t.pumpWidget(AccountGate(MemoryStore(), sessionFactory: (_) => client));
    expect(t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, const Color(0xff14171c));
    await t.pump(const Duration(milliseconds: 900));
    await t.pumpAndSettle();
    expect(t.getCenter(find.byType(LinyuMark)), const Offset(320, 160));
    expect(find.text('正在连接林语').hitTestable(), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    resume.complete();
    await t.pump();
    await t.pump();
    expect(find.byType(Login), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('只保留最近十个成功登录的林语号，重复登录前移，按服务器隔离', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const history = RecentAccounts(_vault);
    for (var i = 0; i < 12; i++) {
      await history.remember(_server, ' test$i ');
    }
    await history.remember(_server, 'test5');
    await history.remember(defaultService, 'other');
    final items = await history.read(_server);
    expect(items, [
      'test5',
      'test11',
      'test10',
      'test9',
      'test8',
      'test7',
      'test6',
      'test4',
      'test3',
      'test2',
    ]);
    await history.forget(defaultService, 'other');
    expect(await history.read(defaultService), isEmpty);
    expect(await history.read(_server), items);
    expect((await _vault.readAll()).values.single, jsonEncode(items));
  });

  testWidgets('成功登录后退出、重启都预填最近账号，退出不保留令牌或密码', (t) async {
    FlutterSecureStorage.setMockInitialValues({_originKey: _server});
    await _launch(t);
    final session = _Session(handle: 'spring88');
    await _login(t).onLogin(session);
    await t.pumpAndSettle();
    final scope = ProviderScope.containerOf(t.element(find.byType(LinyuApp)), listen: false);
    await scope.read(logoutProvider)();
    await t.pumpAndSettle();
    expect(_input(t, '林语号'), 'spring88');
    expect(_input(t, '密码'), isEmpty);
    expect((await _vault.readAll()).values, unorderedEquals([_server, '["spring88"]']));
    await _launch(t);
    expect(_input(t, '林语号'), 'spring88');
    expect(_input(t, '密码'), isEmpty);
  });

  testWidgets('登录失效仍预填上次账号，切换服务器后只显示对应记录', (t) async {
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy});
    const history = RecentAccounts(_vault);
    await history.remember(_server, 'spring88');
    await history.remember(defaultService, 'winter22');
    await _launch(t, session: _Session(reject: true));
    expect(_input(t, '林语号'), 'spring88');
    await t.tap(find.bySemanticsLabel('服务器设置'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('服务地址')), defaultService);
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(_input(t, '林语号'), 'winter22');
    expect(_input(t, '密码'), isEmpty);
    expect(await history.read(_server), ['spring88']);
  });

  testWidgets('移除本机记录需确认，移除最后一个后重启仍为空', (t) async {
    FlutterSecureStorage.setMockInitialValues({_originKey: _server});
    await const RecentAccounts(_vault).remember(_server, 'spring88');
    await _launch(t);
    await t.tap(find.bySemanticsLabel('切换账号'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('移除 spring88'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('移除 spring88'));
    await t.pumpAndSettle();
    await t.tap(find.text('移除'));
    await t.pumpAndSettle();
    expect(_input(t, '林语号'), isEmpty);
    expect(find.bySemanticsLabel('切换账号'), findsNothing);
    await _launch(t);
    expect(_input(t, '林语号'), isEmpty);
    expect(await _vault.readAll(), {_originKey: _server});
  });

  testWidgets('未登录就能保存服务器，重启只保留规范化地址', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    await _launch(t);
    expect(_login(t).origin, defaultService);
    await t.tap(find.bySemanticsLabel('服务器设置'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('服务地址')), '$_server/api/');
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(await _vault.readAll(), {_originKey: _server});
    await _launch(t);
    expect(_login(t).origin, _server);
    await expectLater(
      _login(t).onSaveOrigin!('https://user:secret@test.invalid?token=123'),
      throwsA(isA<ServiceError>()),
    );
    expect(await _vault.readAll(), {_originKey: _server});
  });

  testWidgets('旧登录已失效也保留服务器，换服后不再恢复旧凭据', (t) async {
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy});
    final session = _Session(reject: true);
    await _launch(t, session: session);
    expect(session.resumed, isTrue);
    expect(_login(t).origin, _server);
    expect(_login(t).hint, contains('失效'));
    expect(await _vault.read(key: _originKey), _server);
    await _login(t).onSaveOrigin!(defaultService);
    expect(await _vault.readAll(), {_originKey: defaultService});
    await _launch(t);
    expect(_login(t).origin, defaultService);
    expect(_login(t).hint, isNull);
  });

  testWidgets('旧版登录迁移后可正常进入，退出并重启不丢失服务器', (t) async {
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy});
    final session = _Session();
    await _launch(t, session: session);
    expect(session.resumed, isTrue);
    expect(await _vault.read(key: _originKey), _server);
    final scope = ProviderScope.containerOf(t.element(find.byType(LinyuApp)), listen: false);
    await scope.read(logoutProvider)();
    await t.pumpAndSettle();
    expect(_login(t).origin, _server);
    expect(await _vault.readAll(), {_originKey: _server});
    await _launch(t);
    expect(_login(t).origin, _server);
  });

  testWidgets('已登录时切换服务要求确认，归一化地址并移除旧凭据', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy});
    await _launch(t, session: _Session());
    final before = await _vault.read(key: _accountKey);
    expect(before, isNotNull);
    Future<void> tapText(String text) async {
      await t.tap(find.text(text).hitTestable().first);
      await t.pumpAndSettle();
    }

    await tapText('我的');
    await tapText('设置');
    await tapText('服务器设置');
    await t.enterText(find.byType(TextField), 'https://u:pass@wrong.invalid/path');
    await t.pumpAndSettle();
    await tapText('保存');
    expect(find.textContaining('请输入 HTTPS'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'https://next.invalid:65536');
    await t.pumpAndSettle();
    await tapText('保存');
    expect(find.text('切换并退出'), findsNothing);
    expect(find.textContaining('端口'), findsOneWidget);
    expect(await _vault.read(key: _accountKey), before);
    await t.enterText(find.byType(TextField), 'https://next.invalid/api/');
    await t.pumpAndSettle();
    await tapText('保存');
    await tapText('取消');
    expect(await _vault.read(key: _accountKey), before);
    expect(await _vault.read(key: _originKey), _server);
    await tapText('保存');
    await tapText('切换并退出');
    expect(_login(t).origin, 'https://next.invalid');
    expect(await _vault.readAll(), {_originKey: 'https://next.invalid'});
    await _launch(t);
    expect(_login(t).origin, 'https://next.invalid');
  });

  testWidgets('不同服务的凭据不能跟随服务器设置迁移', (t) async {
    const selected = 'https://another.invalid';
    FlutterSecureStorage.setMockInitialValues({_accountKey: _legacy, _originKey: selected});
    await _launch(t);
    expect(_login(t).origin, selected);
    expect(_login(t).hint, isNull);
  });

  testWidgets('登录记录损坏时仍展示已选的服务器地址', (t) async {
    FlutterSecureStorage.setMockInitialValues({_originKey: _server, _accountKey: 'broken'});
    await _launch(t);
    expect(_login(t).origin, _server);
    expect(_login(t).hint, isNotEmpty);
  });

  testWidgets('旧记录中的非法服务地址不会迁移或发起恢复请求', (t) async {
    FlutterSecureStorage.setMockInitialValues({
      _accountKey: _legacy.replaceFirst(_server, 'https://test.invalid/?token=unsafe'),
    });
    await _launch(t);
    expect(_login(t).origin, defaultService);
    expect(_login(t).hint, isNotEmpty);
    expect(await _vault.read(key: _originKey), isNull);
  });
}
