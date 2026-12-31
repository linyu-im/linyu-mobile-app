import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:linyu/app/application.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/features/auth/account_page.dart';
import 'package:linyu/features/auth/endpoint.dart';
import 'package:linyu/features/auth/recent_accounts.dart';
import 'package:linyu/features/auth/startup.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/platform/notifications.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/theme.dart';
import 'package:linyu/ui/typography.dart';

export 'package:linyu/features/auth/account_page.dart' show Login;
export 'package:linyu/features/auth/endpoint.dart';

class AccountGate extends StatefulWidget {
  const AccountGate(
    this.store, {
    super.key,
    this.vault = const FlutterSecureStorage(),
    this.sessionFactory,
  });
  final LocalStore store;
  final FlutterSecureStorage vault;
  final LiveSession Function(String origin)? sessionFactory;
  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  static const accountKey = 'linyu.mobile.account.v2';
  static const originKey = 'linyu.mobile.origin.v1';
  LiveSession? live;
  Workspace? initial;
  bool restoring = true;
  bool signingOut = false;
  String? hint;
  String origin = defaultService;
  RecentAccounts get history => RecentAccounts(widget.vault);
  List<String> recent = const [];
  Future<void>? pendingRemoval;

  Future<void> forgetAccount(String name) async {
    // A dismissed sheet can leave removal in progress. Serialize it with
    // changing servers and saving credentials for a subsequent login.
    final task = _removeLogin(origin, name, pendingRemoval);
    pendingRemoval = task;
    try {
      await task;
    } finally {
      if (pendingRemoval == task) pendingRemoval = null;
    }
  }

  Future<void> _removeLogin(String endpoint, String name, Future<void>? previous) async {
    await previous;
    // A network error can return to Login with a valid credential on disk.
    final raw = await widget.vault.read(key: accountKey);
    if (raw != null) {
      Object? saved;
      try {
        saved = jsonDecode(raw);
      } on FormatException {
        // A damaged credential cannot be resumed and has no known owner.
      }
      if (saved is Json && field(saved, 'origin') == endpoint) {
        final handle = field(saved, 'account');
        // Older credentials predate the handle. Successful sign-in moves
        // the associated suggestion to the front of this server's list.
        if ((handle.isEmpty ? recent.firstOrNull : handle) == name) {
          await widget.vault.delete(key: accountKey);
        }
      }
    }
    await history.forget(endpoint, name);
  }

  Future<List<String>> loadAccounts() async {
    try {
      return await history.read(origin);
    } on Object {
      // Optional suggestions must never prevent signing in.
      return const [];
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(restoreLogin());
  }

  LiveSession make(String url) {
    final endpoint = originOf(url);
    return widget.sessionFactory?.call(endpoint) ??
        LiveSession(endpoint, widget.store, platform: Platform.isIOS ? 'ios' : 'android');
  }

  Future<List<String>> saveOrigin(String url) async {
    final endpoint = originOf(url);
    try {
      await pendingRemoval;
      // A failed restore may have left credentials for the previous server.
      if (endpoint != origin) await widget.vault.delete(key: accountKey);
      await widget.vault.write(key: originKey, value: endpoint);
      origin = endpoint;
      recent = await loadAccounts();
      return recent;
    } on Object {
      throw const ServiceError('无法保存服务器地址，请检查本机存储后重试');
    }
  }

  Future<void> restoreLogin() async {
    LiveSession? pending;
    try {
      final selected = await widget.vault.read(key: originKey);
      if (selected != null) origin = originOf(selected);
      final raw = await widget.vault.read(key: accountKey);
      if (raw == null) return;
      final saved = jsonDecode(raw) as Json;
      final endpoint = originOf(field(saved, 'origin'));
      if (selected == null) {
        // Legacy installations stored their server only inside the session.
        // Migrate before resume so even an expired login keeps its destination.
        origin = endpoint;
        await saveOrigin(endpoint);
      }
      if (endpoint != origin) return;
      final id = field(saved, 'id');
      final token = field(saved, 'token');
      if (id.isEmpty || token.isEmpty) throw const ServiceError('登录信息不完整');
      if (!mounted) return;
      pending = make(endpoint);
      await pending.resume(id, token);
      if (!mounted) return pending.close();
      await enter(pending);
    } on Object catch (error) {
      pending?.close();
      hint = switch (error) {
        ServiceError() when pending == null => error.description,
        ServiceError() => '登录已失效，请重新登录',
        _ when pending == null => '无法读取本机登录信息，请重新登录',
        _ => '未能恢复连接，请检查网络后登录',
      };
    } finally {
      if (live == null) recent = await loadAccounts();
      if (mounted) setState(() => restoring = false);
    }
  }

  Future<void> enter(LiveSession client) async {
    final data = await restore(client);
    await pendingRemoval;
    final account = (client.loginAccount.isEmpty ? data.me.account : client.loginAccount).trim();
    await widget.vault.write(
      key: accountKey,
      value: jsonEncode({
        'origin': client.origin,
        'id': client.userId,
        'account': account,
        'token': client.token,
      }),
    );
    try {
      await history.remember(client.origin, account);
    } on Object {
      // The session has already been saved. A history storage failure is non-fatal.
    }
    if (!mounted) {
      client.close();
      return;
    }
    origin = client.origin;
    client.expired = () {
      if (live == client) unawaited(logout(expired: true));
    };
    setState(() {
      live = client;
      initial = data;
      hint = null;
    });
  }

  Future<void> logout({bool expired = false, String? destination}) async {
    final previous = live;
    if (previous == null || signingOut) return;
    signingOut = true;
    if (destination != null) {
      try {
        // Persist the destination first. A failed write must leave the live
        // account intact. Restore never forwards credentials between origins.
        await widget.vault.write(key: originKey, value: destination);
        origin = destination;
      } on Object {
        signingOut = false;
        throw const ServiceError('无法保存服务器地址，请检查本机存储后重试');
      }
    }
    await Notifications.unregister(previous, expired: expired);
    if (!mounted || previous != live) return;
    previous.close();
    setState(() {
      live = null;
      initial = null;
      restoring = true;
      hint = expired ? '登录已失效，请重新登录' : null;
    });
    try {
      await widget.vault.delete(key: accountKey);
    } on Object {
      hint = '本机登录信息清理失败，请清除应用数据';
    }
    recent = await loadAccounts();
    if (mounted) {
      setState(() {
        signingOut = false;
        restoring = false;
      });
    }
  }

  @override
  void dispose() {
    live?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (live case final client?) {
      return ProviderScope(
        key: ObjectKey(client),
        overrides: [
          sessionProvider.overrideWithValue(client),
          initialProvider.overrideWithValue(initial!),
          logoutProvider.overrideWithValue(logout),
          changeServerProvider.overrideWithValue((value) async {
            final endpoint = originOf(value);
            if (live == client && endpoint != client.origin) {
              await logout(destination: endpoint);
            }
          }),
        ],
        child: const LinyuApp(),
      );
    }
    return MaterialApp(
      title: '林语',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: mobileInteractions(
        ThemeData(
          fontFamily: normalFamily,
          scaffoldBackgroundColor: Colors.white,
          colorScheme: ColorScheme.fromSeed(seedColor: blue).copyWith(primary: action),
        ),
      ),
      darkTheme: mobileTheme(const Colorset(true)),
      home: restoring
          ? signingOut
                ? const AccountProgress.signingOut()
                : const AccountProgress.restoring()
          : Login(
              origin: origin,
              hint: hint,
              make: make,
              onLogin: enter,
              onSaveOrigin: saveOrigin,
              recentAccounts: recent,
              onForget: forgetAccount,
            ),
    );
  }
}
