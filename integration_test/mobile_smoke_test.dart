import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:linyu/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('fresh install opens account login', (t) async {
    await app.main();
    await t.pumpAndSettle();
    expect(find.text('欢迎回来'), findsOneWidget);
    await t.tap(find.text('注册账号'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('验证码')), findsOneWidget);
  });
}
