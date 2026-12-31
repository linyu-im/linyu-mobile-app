import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/features/album/album_sheet.dart';
import 'package:linyu/platform/album.dart';
import 'package:photo_manager/photo_manager.dart';

import 'support/album.dart';
import 'support/fixtures.dart';
import 'support/harness.dart';

class _PhotoSession extends LayoutSession {
  int uploads = 0;
  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path == 'basic/v1/storage/upload') return '/photo-${++uploads}.png';
    return super.post(path, body);
  }
}

void main() {
  testWidgets('聊天相册按需分页、相册切换、日期搜索、勾选顺序和原图', (t) async {
    final album = TestAlbum(count: 78);
    final session = _PhotoSession();
    await start(t, album: album, session: session);
    await tap(t, '夏禾');
    await icon(t, '更多功能');
    await tap(t, '图片');
    expect(find.text('最近项目'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    expect(album.requests, [0]);
    await icon(t, '选择第 2 项');
    await icon(t, '选择第 1 项');
    await tap(t, '原图');
    await snap(t, 'gallery-chat');
    await tap(t, '预览');
    expect(find.text('1 / 2'), findsOneWidget);
    await t.fling(find.byType(PageView).last, const Offset(-320, 0), 1300);
    await settle(t);
    expect(find.text('2 / 2'), findsOneWidget);
    await back(t);
    await tap(t, '最近项目');
    await tap(t, '相机');
    await t.tap(find.byTooltip('展开相册'));
    await settle(t);
    await t.tap(find.byTooltip('搜索照片'));
    await settle(t);
    await t.enterText(
      find.descendant(of: find.byType(AlbumSheet), matching: find.byType(TextField)),
      'image-64',
    );
    await settle(t);
    await t.pump(const Duration(milliseconds: 300));
    await settle(t);
    expect(album.requests, [0, 0, 1]);
    expect(find.byType(AlbumThumbnail), findsOneWidget);
    await t.tap(find.byTooltip('关闭'));
    await settle(t);
    // Capture the actual result without sending any messages outside the test.
    await tap(t, '发送 (2)');
    for (var i = 0; i < 30 && (session.historyByRoom['user1']?.length ?? 0) < 2; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle(t);
    }
    expect(album.exported, ['1/true', '0/true']);
    expect(session.historyByRoom['user1']?.map((row) => row['msgType']), ['image', 'image']);
    expect(find.byType(AlbumSheet), findsNothing);
  });

  testWidgets('相册拒绝授权时不读取内容，取消后可以重新进来', (t) async {
    final source = TestAlbum(permission: PermissionState.denied);
    await start(t, album: source);
    await tap(t, '过往');
    await icon(t, '发布过往');
    await tap(t, '0 / 9');
    expect(find.text('前往设置'), findsOneWidget);
    expect(source.requests, isEmpty);
    await back(t);
    source.permission = PermissionState.limited;
    await tap(t, '0 / 9');
    expect(find.textContaining('仅显示已授权内容'), findsOneWidget);
    expect(find.text('1:05'), findsNothing);
    expect(find.text('原图'), findsNothing);
    await icon(t, '选择第 2 项');
    await icon(t, '选择第 3 项');
    source.unavailable.add('2');
    await tap(t, '仅显示已授权内容 · 管理权限');
    expect(find.text('完成 (1)'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await back(t);
    expect(source.exported, isEmpty);
  });

  testWidgets('小屏深色模式下可预览、选择后确定，不额外插入未选项', (t) async {
    final source = TestAlbum();
    await start(t, size: const Size(320, 640), dark: true, scale: 1.3, album: source);
    await tap(t, '过往');
    await icon(t, '发布过往');
    await tap(t, '0 / 9');
    await icon(t, '预览第 2 项');
    await tap(t, '完成');
    expect(source.exported, ['1/true']);
    expect(find.text('1 / 9'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('选取视频生成视频消息，保留缩略图、大小和文件名', () {
    final msg = const PickedMedia(
      '/cache/演示.mp4',
      poster: '/cache/poster.jpg',
      size: 49582,
    ).asMessage();
    expect(msg.messageType, 'video');
    expect(msg.file!.image, '/cache/poster.jpg');
    expect(msg.file!.name, '演示.mp4');
    expect(msg.file!.bytes, 49582);
  });
}
