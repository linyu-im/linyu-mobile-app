import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/moments/cover_tones.dart';

import 'support/fixtures.dart';
import 'support/harness.dart';

class _TimelineSession extends LayoutSession {
  int requests = 0;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path == 'basic/v1/moment/page' && body is Json && body['viewUserId'] == 'he') {
      requests++;
      return {
        'records': [
          {
            'moment': {'id': '23', 'userId': 'he', 'textContent': '好友动态第 $requests 版'},
          },
        ],
      };
    }
    return super.post(path, body);
  }
}

void main() {
  testWidgets('浅色底的头像取主体暖色，首次取色后首帧可以直接使用', (t) async {
    final hue = await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
      canvas.drawCircle(const Offset(32, 32), 18, Paint()..color = Colors.orange);
      final picture = recorder.endRecording();
      final image = await picture.toImage(64, 64);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final avatar = MemoryImage(bytes!.buffer.asUint8List());
      final colors = CoverTones();
      final result = await colors.resolve(avatar);
      expect(colors.lookup(avatar), result);
      return HSLColor.fromColor(result!).hue;
    });
    expect(hue, closeTo(HSLColor.fromColor(Colors.orange).hue, 2));
  });

  test('头像取色合并并发任务，按版本缓存并淘汰最近最少使用的颜色', () async {
    const first = NetworkImage('https://example.test/avatar?v=1');
    const second = NetworkImage('https://example.test/avatar?v=2');
    const third = NetworkImage('https://example.test/avatar?v=3');
    final result = Completer<Color?>();
    var calls = 0;
    final colors = CoverTones(
      capacity: 2,
      sample: (image) {
        calls++;
        return result.future;
      },
    );
    final pending = colors.resolve(first);
    final other = colors.resolve(NetworkImage(first.url));
    expect(calls, 1);
    result.complete(Colors.orange);
    expect(await pending, Colors.orange);
    expect(await other, Colors.orange);
    expect(colors.lookup(second), isNull);
    await colors.resolve(second);
    expect(colors.lookup(first), Colors.orange);
    await colors.resolve(third);
    expect(colors.lookup(second), isNull);
    expect(await colors.resolve(first), Colors.orange);
    expect(calls, 3);
  });

  test('临时加载失败不缓存，下次进入可重新取色', () async {
    const image = NetworkImage('https://example.test/avatar');
    var calls = 0;
    final colors = CoverTones(
      sample: (_) {
        if (++calls == 1) throw StateError('offline');
        return Future.value(Colors.teal);
      },
    );
    expect(await colors.resolve(image), isNull);
    expect(await colors.resolve(image), Colors.teal);
  });

  testWidgets('个人过往未预载时立即请求，不等转场结束', (t) async {
    final session = _TimelineSession();
    await start(t, session: session);
    unawaited(GoRouter.of(t.element(find.text('夏禾').first)).push<void>('/timeline/he'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(session.requests, 1);
    await settle(t);
    expect(find.text('好友动态第 1 版'), findsOneWidget);
    expect(session.requests, 1);
  });

  testWidgets('个人过往在进场中复用好友资料的内容，进场结束刷新，快速退出不再刷新', (t) async {
    final session = _TimelineSession();
    await start(t, session: session);
    await tap(t, '夏禾');
    await icon(t, '更多');
    expect(session.requests, 1);

    Future<void> startSlide() async {
      await t.tap(find.text('个人过往'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
    }

    await startSlide();
    expect(session.requests, 1);
    expect(find.text('好友动态第 1 版'), findsOneWidget);
    await settle(t);
    expect(session.requests, 2);
    expect(find.text('好友动态第 2 版'), findsOneWidget);
    await back(t);
    await startSlide();
    await back(t);
    expect(session.requests, 2);
  });
}
