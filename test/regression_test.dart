import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/features/auth/connect.dart';
import 'package:linyu/ui/typography.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

void main() {
  testWidgets('未登录首先显示登录表单，不能进入体验数据', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);
    await t.runAsync(loadTypography);
    await t.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: normalFamily, scaffoldBackgroundColor: Colors.white),
          home: Login(
            origin: defaultService,
            hint: null,
            make: (_) => LayoutSession(),
            onLogin: (_) async {},
          ),
        ),
      ),
    );
    await settle(t);
    await snap(t, 'login');
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('消息'), findsNothing);
    await tap(t, '登录');
    expect(find.text('请输入林语号和密码'), findsOneWidget);
    await tap(t, '注册账号');
    expect(find.byKey(const ValueKey('验证码')), findsOneWidget);
  });
}
