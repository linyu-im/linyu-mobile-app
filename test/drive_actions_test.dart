import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/models.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _DriveSession extends LayoutSession {
  final moves = <Json>[];
  final restores = <Json>[];

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('/space/user/dir/tree')) {
      return <Json>[
        {
          'id': 'a',
          'fileName': '相册',
          'children': <Json>[
            {'id': 'b', 'parentId': 'a', 'fileName': '春游'},
          ],
        },
        {'id': 'c', 'fileName': '归档'},
      ];
    }
    if (path.endsWith('/space/user/file/move')) {
      moves.add(body! as Json);
      return null;
    }
    if (path.endsWith('/space-recycle/user/list')) {
      return <Json>[
        {'id': 'old', 'spaceFileId': '1', 'fileName': '旧版.txt', 'expireAt': '2000-01-01 00:00:00'},
        {'id': 'new', 'spaceFileId': '2', 'fileName': '新版.txt', 'expireAt': '2099-01-01 00:00:00'},
      ];
    }
    if (path.endsWith('/space-recycle/user/restore')) {
      restores.add(body! as Json);
      return null;
    }
    return super.post(path, body);
  }
}

void main() {
  testWidgets('移动目录时排除当前位置、自身和缺少路径字段的子目录，按目录 ID 提交', (t) async {
    final api = _DriveSession();
    await start(t, session: api);
    await tap(t, '网盘');
    await tap(t, '全部文件');
    await icon(t, '文件夹操作');
    expect(find.text('相册'), findsOneWidget);
    await tap(t, '移动到');
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('我的云盘')), findsNothing);
    expect(find.text('我的云盘/相册'), findsNothing);
    expect(find.text('我的云盘/相册/春游'), findsNothing);
    await tap(t, '我的云盘/归档');
    expect(api.moves.single['targetParentId'], 'c');
    expect(api.moves.single['spaceFileIds'], ['a']);
  });

  testWidgets('回收站过期项无还原入口，取消选中过期项后才允许批量还原', (t) async {
    final api = _DriveSession();
    await start(t, session: api, size: const Size(320, 720), scale: 1.5);
    await tap(t, '网盘');
    await tap(t, '回收站');
    await tap(t, '旧版.txt');
    expect(find.text('还原'), findsNothing);
    await back(t);
    await tap(t, '选择');
    await tap(t, '全选');
    await tap(t, '还原');
    expect(find.byType(Dialog), findsNothing);
    expect(api.restores, isEmpty);
    await tap(t, '旧版.txt');
    await tap(t, '还原');
    await tap(t, '还原');
    expect(api.restores.single['spaceRecycleIds'], ['new']);
  });
}
