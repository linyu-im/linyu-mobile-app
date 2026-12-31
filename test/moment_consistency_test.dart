import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';

import 'support/fixtures.dart';

Json _entry(int id, String comment) => {
  'moment': {'id': '$id', 'userId': 'self', 'textContent': '照片 $id'},
  'comments': [
    if (comment.isNotEmpty) {'id': '38', 'userId': 'self', 'content': comment},
  ],
};

class _TimelineSession extends LayoutSession {
  List<Json> records = [_entry(16, '早上好')];
  int pages = 1;
  Completer<void>? delay;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path == 'basic/v1/moment/page') {
      final snapshot = records;
      await delay?.future;
      return {'records': snapshot, 'totalPage': pages};
    }
    if (path == 'basic/v1/moment/setting/get') return {'bgUrl': ''};
    return super.post(path, body);
  }
}

void main() {
  late _TimelineSession api;
  late WorkspaceController ctrl;
  setUp(() async {
    api = _TimelineSession();
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWithValue(api),
        initialProvider.overrideWithValue(await restore(api)),
      ],
    );
    ctrl = container.read(workspaceProvider.notifier);
    addTearDown(() async {
      await ctrl.persisted;
      container.dispose();
      api.close();
    });
    await ctrl.loadTimeline('me');
    await ctrl.loadTimeline(null);
  });

  test('重复打开同一份过往不重复替换工作区或写入存储', () async {
    final before = ctrl.current;
    final writes = ctrl.persisted;
    expect(await ctrl.loadTimeline('me'), isTrue);
    expect(ctrl.current, same(before));
    expect(ctrl.persisted, same(writes));
    api.pages = 2;
    expect(await ctrl.loadTimeline('me'), isTrue);
    expect(ctrl.canLoadMore('me'), isTrue);
    expect(ctrl.persisted, same(writes));
  });

  test('删除过往后，迟到的列表不能恢复正文、个人时间线索引及缓存', () async {
    final delay = api.delay = Completer<void>();
    final pending = ctrl.loadTimeline(null);
    expect(await ctrl.deletePost(16), isTrue);
    delay.complete();
    await pending;
    await ctrl.persisted;
    final restored = await restore(api);
    expect(restored.posts, isEmpty);
    expect(restored.feedIds, isEmpty);
    expect(restored.timelines['me'], isEmpty);
  });

  test('删除评论后，迟到的详情和个人过往不能恢复评论', () async {
    final delay = api.delay = Completer<void>();
    final pending = [ctrl.refreshMoment(16), ctrl.loadTimeline('me')];
    final post = ctrl.current.posts.single;
    expect(await ctrl.removeComment(post, post.comments.single), isTrue);
    delay.complete();
    await Future.wait(pending);
    expect(ctrl.current.posts.single.comments, isEmpty);
  });

  test('评论成功后，旧列表不覆盖新评论，下一次主动刷新仍可更新', () async {
    final delay = api.delay = Completer<void>();
    final pending = ctrl.loadTimeline(null);
    api.delay = null;
    api.records = [
      {
        ..._entry(16, ''),
        'comments': [
          {'id': '38', 'userId': 'self', 'content': '早上好'},
          {'id': '39', 'userId': 'self', 'content': '晚安'},
        ],
      },
    ];
    expect(await ctrl.comment(16, '晚安', null), isTrue);
    expect(ctrl.current.posts.single.comments.last.text, '晚安');
    delay.complete();
    await pending;
    expect(ctrl.current.posts.single.comments.map((item) => item.text), ['早上好', '晚安']);
    api.records = [_entry(16, '')];
    await ctrl.loadTimeline(null);
    expect(ctrl.current.posts.single.comments, isEmpty);
  });

  test('发布时两条时间线都在刷新，延迟的旧列表不隐藏新过往', () async {
    final delay = api.delay = Completer<void>();
    final pending = [ctrl.loadTimeline(null), ctrl.loadTimeline('me')];
    api.delay = null;
    api.records = [_entry(17, ''), ...api.records];
    expect(await ctrl.publish(const Moment(id: 0, who: 'me', text: '照片 17')), isTrue);
    delay.complete();
    await Future.wait(pending);
    expect(ctrl.current.feedIds, [17, 16]);
    expect(ctrl.current.timelines['me'], [17, 16]);
  });
}
