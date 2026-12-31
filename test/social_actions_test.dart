import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _Session extends LayoutSession {
  final approval = Completer<void>();
  final actions = <String>[];
  Json? profileUpdate;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    switch (path) {
      case 'basic/v1/user/profile/update':
        profileUpdate = body! as Json;
        return null;
      case 'basic/v1/apply/agree/friend':
      case 'basic/v1/apply/reject':
        actions.add(path);
        await approval.future;
        return null;
    }
    return super.post(path, body);
  }
}

void main() {
  testWidgets('编辑昵称时资料刷新，保存仍只修改昵称', (t) async {
    final api = _Session();
    final container = await start(t, session: api);
    await tap(t, '我的');
    await icon(t, '修改昵称');
    await t.enterText(find.byType(TextFormField), '竹林');
    final ctrl = container.read(workspaceProvider.notifier);
    ctrl.update(
      ctrl.current.copyWith(
        me: ctrl.current.me.copyWith(mood: '开心', signature: '新签名'),
      ),
    );
    await settle(t);
    await tap(t, '保存');
    expect(api.profileUpdate, {'username': '竹林'});
  });

  testWidgets('小屏好友申请按钮紧凑，提交期间不能执行相反操作', (t) async {
    final api = _Session();
    final container = await start(t, session: api, size: const Size(320, 720), scale: 1.3);
    final ctrl = container.read(workspaceProvider.notifier);
    await tap(t, '联系人');
    await tap(t, '新的好友');
    ctrl.update(
      ctrl.current.copyWith(
        applications: const [
          {
            'id': '12',
            'type': 'friend',
            'userId': 'he',
            'peerId': 'self',
            'status': 'wait',
            'describe': '你好，我是夏禾',
          },
        ],
      ),
    );
    await settle(t);
    final reject = find.text('拒绝');
    final agree = find.text('同意');
    expect(t.getCenter(agree).dx - t.getCenter(reject).dx, lessThan(100));
    await t.tap(agree);
    await t.pump();
    await t.tap(reject);
    api.approval.complete();
    await settle(t);
    expect(api.actions, ['basic/v1/apply/agree/friend']);
    expect(t.takeException(), isNull);
  });

  testWidgets('切换过往可见范围后不可沿用相反范围的选择', (t) async {
    await start(t);
    await tap(t, '过往');
    await icon(t, '发布过往');
    await t.enterText(find.byType(TextField), '日落');
    await settle(t);
    bool enabled() => t.widget<TextButton>(find.widgetWithText(TextButton, '发布')).enabled;
    await tap(t, '谁可以看');
    await tap(t, '部分好友可见');
    expect(enabled(), isFalse);
    await tap(t, '夏禾');
    expect(enabled(), isTrue);
    await tap(t, '谁可以看');
    await tap(t, '部分好友不可见');
    expect(enabled(), isFalse);
  });
}
