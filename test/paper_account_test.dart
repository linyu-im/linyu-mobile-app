import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/features/auth/connect.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/theme.dart';
import 'package:linyu/ui/typography.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _AccountSession extends LayoutSession {
  _AccountSession(this.paths);

  final List<String> paths;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    paths.add(path);
    if (path.endsWith('/reset') && (body! as Map)['code'] == '000000') {
      throw const ServiceError('验证码不正确');
    }
    return null;
  }

  @override
  Future<void> login(String account, String password) async {
    paths.add('login/$account');
    if (password == 'wrong') {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      throw const ServiceError('账号或密码错误');
    }
  }
}

void main() {
  final paths = <String>[];
  Future<void> start(
    WidgetTester t, {
    double width = 393,
    double height = 852,
    bool dark = false,
    List<String> accounts = const [],
  }) async {
    paths.clear();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, height);
    t.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    t.view.viewPadding = const FakeViewPadding(top: 54, bottom: 34);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? mobileTheme(const Colorset(true)) : ThemeData(fontFamily: normalFamily),
          home: Login(
            origin: defaultService,
            hint: null,
            recentAccounts: accounts,
            onForget: (name) async => paths.add('forget/$name'),
            make: (_) => _AccountSession(paths),
            onLogin: (session) async {
              paths.add('enter');
              session.close();
            },
          ),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> type(WidgetTester t, String name, String value) async {
    final input = find.byKey(ValueKey(name));
    await t.ensureVisible(input);
    await t.enterText(input, value);
    await settle(t);
  }

  Future<void> press(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).first);
    await tap(t, text);
  }

  testWidgets('最近登录可选其他账号，切换清除并重新隐藏密码，不会自动提交', (t) async {
    await t.runAsync(loadTypography);
    await start(t, accounts: ['spring88', 'summer07', 'autumn12']);
    final account = find.byKey(const ValueKey('林语号'));
    final password = find.byKey(const ValueKey('密码'));
    final position = t.getRect(password);
    expect(t.widget<TextField>(account).controller!.text, 'spring88');
    await snap(t, 'recent-login');
    await type(t, '密码', 'abc12345!');
    await icon(t, '显示密码');
    await icon(t, '切换账号');
    await snap(t, 'recent-picker');
    await tap(t, 'summer07');
    expect(t.widget<TextField>(account).controller!.text, 'summer07');
    expect(t.widget<TextField>(password).controller!.text, isEmpty);
    expect(t.widget<TextField>(password).obscureText, isTrue);
    expect(t.widget<TextField>(password).focusNode!.hasFocus, isTrue);
    expect(t.getRect(password), position);
    await icon(t, '切换账号');
    await tap(t, '使用其他账号');
    expect(t.widget<TextField>(account).controller!.text, isEmpty);
    expect(t.widget<TextField>(account).focusNode!.hasFocus, isTrue);
    expect(paths, isEmpty);
  });

  testWidgets('窄屏下移除所选账号自动递补，手动清空不等于移除记录', (t) async {
    await start(t, width: 320, height: 600, dark: true, accounts: ['spring88', 'summer07']);
    final input = find.byKey(const ValueKey('林语号'));
    await t.tap(input);
    await settle(t);
    await icon(t, '清空林语号');
    await icon(t, '切换账号');
    await tap(t, 'spring88');
    await icon(t, '切换账号');
    await icon(t, '移除 spring88');
    await tap(t, '移除');
    expect(find.text('summer07'), findsWidgets);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(t.widget<TextField>(input).controller!.text, 'summer07');
    expect(paths, ['forget/spring88']);
  });

  testWidgets('仅首页使用字标，注册和找回密码输入、倒计时及键盘收起后表单保持稳定', (t) async {
    await t.runAsync(loadTypography);
    await start(t);
    final field = find.byKey(const ValueKey('林语号'));
    final initial = t.getRect(field);
    expect(initial.top, closeTo(401, 2));
    expect(t.getRect(find.byType(FilledButton)).top, closeTo(540, 2));
    expect(find.text('简单连接 · 高效沟通'), findsOneWidget);
    await snap(t, 'auth-home');
    for (final entry in ['注册账号', '找回密码']) {
      await press(t, entry);
      final register = entry == '注册账号';
      final prefix = register ? 'auth-register' : 'auth-recover';
      final email = find.byKey(const ValueKey('电子邮箱'));
      final code = find.byKey(const ValueKey('验证码'));
      expect(find.text('简单连接 · 高效沟通'), findsNothing);
      final rest = t.getRect(email);
      expect(rest.left, closeTo(45, 1));
      expect(rest.top, closeTo(245, 2));
      await snap(t, prefix);
      await t.tap(email);
      t.view.viewInsets = const FakeViewPadding(bottom: 320);
      await settle(t);
      final boxes = [email, code, find.byType(FilledButton)];
      final baseline = boxes.map(t.getRect).toList();
      expect(baseline.first, rest);
      for (final value in ['t', 'test', 'test@example.invalid']) {
        await t.enterText(email, value);
        await t.pump();
        expect(boxes.map(t.getRect), orderedEquals(baseline));
      }
      await t.tap(find.text('获取验证码'));
      await settle(t);
      expect(t.widget<TextField>(code).focusNode!.hasFocus, isTrue);
      for (final bottom in [345.0, 280.0, 320.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: bottom);
        await t.pump(const Duration(milliseconds: 16));
        expect(boxes.map(t.getRect), orderedEquals(baseline));
      }
      await t.enterText(code, '246810');
      await settle(t);
      expect(boxes.map(t.getRect), orderedEquals(baseline));
      t.view.viewInsets = FakeViewPadding.zero;
      await settle(t);
      expect(t.getRect(email), rest);
      if (register) await press(t, '已阅读并同意');
      await press(t, '下一步');
      await snap(t, '$prefix-setup');
      final password = find.byKey(const ValueKey('设置密码'));
      await t.tap(password);
      t.view.viewInsets = const FakeViewPadding(bottom: 306);
      await settle(t);
      final rect = t.getRect(password);
      await t.enterText(password, 'test123!');
      await t.pump();
      await icon(t, '显示设置密码');
      await t.testTextInput.receiveAction(TextInputAction.next);
      t.view.viewInsets = const FakeViewPadding(bottom: 350);
      await settle(t);
      expect(t.getRect(password), rect);
      expect(t.getBottomLeft(find.byKey(const ValueKey('确认密码'))).dy, lessThan(502));
      t.view.viewInsets = FakeViewPadding.zero;
      await back(t);
      await back(t);
      expect(t.getRect(field), initial);
    }
  });

  testWidgets('小屏和深色模式可以直接点击两个账号入口', (t) async {
    await t.runAsync(loadTypography);
    for (final dark in [true, false]) {
      await start(t, width: dark ? 393 : 320, height: dark ? 852 : 600, dark: dark);
      final prefix = dark ? 'dark' : 'small';
      await snap(t, 'auth-$prefix');
      for (final item in ['注册账号', '找回密码']) {
        await tap(t, item);
        expect(find.byKey(const ValueKey('验证码')), findsOneWidget);
        if (dark) await snap(t, item == '注册账号' ? 'register-dark' : 'reset-dark');
        await back(t);
      }
    }
  });

  testWidgets('登录期间独立展示等待页，失败保留账号，重试后只进入一次', (t) async {
    await start(t);
    await type(t, '林语号', 'testuser');
    await type(t, '密码', 'wrong');
    await press(t, '已阅读并同意');
    await t.tap(find.text('登录'));
    await t.pump();
    expect(find.text('正在登录'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await settle(t);
    expect(find.textContaining('密码错误'), findsOneWidget);
    expect(find.text('testuser'), findsOneWidget);
    await type(t, '密码', 'valid');
    await press(t, '登录');
    expect(paths, ['login/testuser', 'login/testuser', 'enter']);
  });

  testWidgets('注册调用邮箱接口，勾选协议后设置账号并自动登录', (t) async {
    await start(t, width: 320, height: 600);
    await press(t, '注册账号');
    await type(t, '电子邮箱', 'test@example.invalid');
    await press(t, '获取验证码');
    expect(find.textContaining('秒后重发'), findsOneWidget);
    await type(t, '验证码', '654321');
    await press(t, '下一步');
    expect(find.textContaining('请先阅读'), findsOneWidget);
    await press(t, '已阅读并同意');
    await press(t, '下一步');
    await type(t, '林语号', 'testuser');
    await type(t, '设置密码', 'Abcd!234');
    await type(t, '确认密码', 'Abcd!235');
    await press(t, '注册并登录');
    expect(find.text('两次输入的密码不一致'), findsOneWidget);
    await type(t, '确认密码', 'Abcd!234');
    await press(t, '注册并登录');
    expect(paths, [
      'auth/v1/register/email/code',
      'auth/v1/register/email',
      'login/testuser',
      'enter',
    ]);
  });

  testWidgets('找回密码验证码拒绝后重试，成功后回登录', (t) async {
    await start(t);
    await press(t, '找回密码');
    await type(t, '电子邮箱', 'test@example.invalid');
    await press(t, '获取验证码');
    for (final code in ['000000', '654321']) {
      await type(t, '验证码', code);
      await press(t, '下一步');
      await type(t, '设置密码', 'Abcd!234');
      await type(t, '确认密码', 'Abcd!234');
      await press(t, '确认重设');
      if (code == '000000') expect(find.text('验证码不正确'), findsOneWidget);
    }
    expect(paths, [
      'auth/v1/password/email/code',
      'auth/v1/password/reset',
      'auth/v1/password/reset',
    ]);
    await press(t, '返回登录');
    expect(find.text('欢迎回来'), findsOneWidget);
  });

  testWidgets('服务器地址校验，切换时清空原密码', (t) async {
    await start(t);
    await type(t, '密码', 'temporary');
    await icon(t, '服务器设置');
    await type(t, '服务地址', 'http://example.invalid');
    await press(t, '保存');
    expect(find.textContaining('HTTPS'), findsOneWidget);
    await type(t, '服务地址', 'https://example.invalid/api/');
    await press(t, '保存');
    expect(find.text('example.invalid'), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const ValueKey('密码'))).controller!.text, isEmpty);
    expect(paths, isEmpty);
  });

  testWidgets('登录输入首字、清空、切换密码明文和候选栏高度均不改变输入位置', (t) async {
    await start(t);
    final account = find.byKey(const ValueKey('林语号'));
    final password = find.byKey(const ValueKey('密码'));
    await t.tap(account);
    await settle(t);
    final original = t.getRect(account);
    t.view.padding = const FakeViewPadding(top: 48);
    var last = original.top;
    for (var i = 1; i <= 16; i++) {
      t.view.viewInsets = FakeViewPadding(bottom: i * 20);
      await t.pump(const Duration(milliseconds: 16));
      final top = t.getRect(account).top;
      expect(top, lessThanOrEqualTo(last + .1));
      last = top;
    }
    await settle(t);
    final target = t.getRect(account);
    final pwd = t.getRect(password);
    expect(t.getBottomLeft(find.byType(FilledButton)).dy, lessThan(852 - 320));
    for (final text in ['l', 'linyu', 'linyu2026']) {
      await t.enterText(account, text);
      await settle(t);
      expect(t.getRect(account), target);
    }
    await icon(t, '清空林语号');
    expect(t.getRect(account), target);
    expect(t.widget<TextField>(account).focusNode!.hasFocus, isTrue);
    await t.enterText(account, 'linyu');
    await t.testTextInput.receiveAction(TextInputAction.next);
    await settle(t);
    expect(t.widget<TextField>(password).focusNode!.hasFocus, isTrue);
    // Some IMEs briefly report zero when replacing the account keyboard with
    // their secure input surface. The sheet must stay in its raised position.
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pump(const Duration(milliseconds: 16));
    expect(t.getRect(password), pwd);
    t.view.viewInsets = const FakeViewPadding(bottom: 353);
    await t.pump(const Duration(milliseconds: 16));
    expect(t.getRect(password), pwd);
    await t.enterText(password, 'a123!234');
    await icon(t, '显示密码');
    expect(t.getRect(password), pwd);
    expect(t.widget<TextField>(password).obscureText, isFalse);
    await icon(t, '隐藏密码');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(find.textContaining('请先阅读'), findsOneWidget);
    expect(t.widget<TextField>(password).focusNode!.hasFocus, isTrue);
    expect(t.getRect(password), pwd);
    expect(paths, isEmpty);
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    await settle(t);
    expect(t.getRect(account), original);
  });

  testWidgets('邮箱与验证码焦点连续，重进注册仍可用已发送的验证码，找回密码单独计时', (t) async {
    await start(t);
    const email = 'test@example.invalid';
    await press(t, '注册账号');
    await type(t, '电子邮箱', email);
    await t.testTextInput.receiveAction(TextInputAction.next);
    await settle(t);
    final code = find.byKey(const ValueKey('验证码'));
    expect(t.widget<TextField>(code).focusNode!.hasFocus, isTrue);
    await press(t, '获取验证码');
    expect(t.widget<TextField>(code).focusNode!.hasFocus, isTrue);
    await back(t);
    await press(t, '找回密码');
    await type(t, '电子邮箱', email);
    expect(find.text('获取验证码'), findsOneWidget);
    await back(t);
    await press(t, '注册账号');
    await type(t, '电子邮箱', email);
    expect(find.textContaining('秒后重发'), findsOneWidget);
    await type(t, '验证码', '123456');
    await press(t, '已阅读并同意');
    await press(t, '下一步');
    await type(t, '林语号', 'testuser');
    for (final caption in ['设置密码', '确认密码']) {
      await t.testTextInput.receiveAction(TextInputAction.next);
      await settle(t);
      expect(t.widget<TextField>(find.byKey(ValueKey(caption))).focusNode!.hasFocus, isTrue);
    }
    expect(paths, ['auth/v1/register/email/code']);
    await back(t);
    await back(t);
  });

  testWidgets('小屏键盘完全展开时，账号、密码和登录按钮不被遮挡', (t) async {
    await start(t, width: 320, height: 600);
    t.view.viewPadding = const FakeViewPadding(top: 34, bottom: 20);
    t.view.padding = const FakeViewPadding(top: 34);
    final field = find.byKey(const ValueKey('林语号'));
    await t.tap(field);
    t.view.viewInsets = const FakeViewPadding(bottom: 234);
    await settle(t);
    final button = find.byType(FilledButton);
    expect(t.getBottomLeft(button).dy, lessThanOrEqualTo(366));
    final position = t.getRect(button);
    await t.enterText(field, 'test');
    await t.testTextInput.receiveAction(TextInputAction.next);
    await settle(t);
    expect(t.getRect(button), position);
    await t.tap(button);
    await settle(t);
    final error = find.byKey(const ValueKey('auth-error'));
    expect(find.descendant(of: error, matching: find.text('请输入密码')), findsOneWidget);
    expect(t.getRect(button), position);
    await t.enterText(find.byKey(const ValueKey('密码')), 'a');
    await settle(t);
    expect(error, findsNothing);
    expect(t.getRect(button), position);
    expect(t.getTopLeft(field).dy, greaterThanOrEqualTo(34));
  });

  testWidgets('窄屏大字体下能查看协议、填写验证码和清空邮箱', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await start(t, width: 320, height: 660);
    await press(t, '注册账号');
    await type(t, '电子邮箱', 'one@example.invalid');
    await icon(t, '清空电子邮箱');
    await type(t, '电子邮箱', 'two@example.invalid');
    await press(t, '获取验证码');
    expect(find.text('验证码已发送，请查收'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await type(t, '验证码', '123456');
    await press(t, '已阅读并同意');
    await press(t, '下一步');
    expect(find.text('设置账号'), findsOneWidget);
    expect(t.takeException(), isNull);
    await back(t);
    await back(t);
  });
}
