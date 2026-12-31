import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/application.dart';
import 'package:linyu/features/auth/connect.dart';
import 'package:linyu/features/auth/recent_accounts.dart';

import 'support/fixtures.dart';

const _origin = 'https://test.invalid';
const _accountKey = 'linyu.mobile.account.v2';
const _originKey = 'linyu.mobile.origin.v1';
const _vault = FlutterSecureStorage();
const _history = RecentAccounts(_vault);

class _OfflineSession extends LayoutSession {
  _OfflineSession({this.offline = false}) {
    loginAccount = 'spring88';
  }

  final bool offline;
  bool resumed = false;

  @override
  String get token => 'fixture-auth';

  @override
  Future<void> resume(String id, String credential) async {
    resumed = true;
    if (offline) throw const SocketException('offline');
  }
}

Future<void> _launch(WidgetTester t, _OfflineSession client) async {
  await t.pumpWidget(AccountGate(MemoryStore(), key: UniqueKey(), sessionFactory: (_) => client));
  await t.pumpAndSettle();
}

void main() {
  for (final name in ['spring88', 'winter22']) {
    testWidgets('断网恢复失败后移除 $name，只关闭该账号的自动登录', (t) async {
      FlutterSecureStorage.setMockInitialValues({_originKey: _origin});
      await _history.remember(_origin, 'winter22');
      final original = _OfflineSession();
      await _launch(t, original);
      await t.widget<Login>(find.byType(Login)).onLogin(original);
      await t.pumpAndSettle();
      expect(find.byType(LinyuApp), findsOneWidget);
      // A previous history write may have failed after the token was saved.
      // The most recent suggestion is not authoritative for new credentials.
      await _history.remember(_origin, 'winter22');

      final disconnected = _OfflineSession(offline: true);
      await _launch(t, disconnected);
      expect(disconnected.resumed, isTrue);
      await t.tap(find.bySemanticsLabel('切换账号'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('移除 $name'));
      await t.pumpAndSettle();
      await t.tap(find.text('移除'));
      await t.pumpAndSettle();
      expect(await _history.read(_origin), isNot(contains(name)));

      final next = _OfflineSession();
      await _launch(t, next);
      expect(next.resumed, name != 'spring88');
      expect(await _history.read(_origin), isNot(contains(name)));
      if (name == 'spring88') {
        expect(find.byType(Login), findsOneWidget);
        expect(await _vault.read(key: _accountKey), isNull);
      } else {
        expect(find.byType(LinyuApp), findsOneWidget);
      }
    });
  }

  testWidgets('旧版凭据没有账号名时，删除最近登录账号仍能阻止再次自动恢复', (t) async {
    FlutterSecureStorage.setMockInitialValues({
      _accountKey: jsonEncode({'origin': _origin, 'id': 'self', 'token': 'fixture-auth'}),
    });
    await _history.remember(_origin, 'spring88');
    await _launch(t, _OfflineSession(offline: true));
    await t.widget<Login>(find.byType(Login)).onForget!('spring88');
    expect(await _vault.read(key: _accountKey), isNull);
    expect(await _vault.read(key: _originKey), _origin);
  });
}
