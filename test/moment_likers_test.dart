import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/mapper.dart';

import 'support/fixtures.dart';

class _MomentSession extends LayoutSession {
  final queries = <Json>[];
  final records = <int, List<Json>>{};
  Completer<void>? delay;
  bool reject = false;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path == 'basic/v1/moment/page') {
      final params = body! as Json;
      queries.add(params);
      final page = records[params['page']];
      await delay?.future;
      return {'records': page, 'totalPage': records.length};
    }
    if (reject && path.contains('moment/like')) throw StateError('rejected');
    return super.post(path, body);
  }
}

Json _entry(List<Json> likes) => {
  'moment': {'id': '16', 'userId': 'self', 'textContent': '照片'},
  'likes': likes,
};

void main() {
  late _MomentSession api;
  late WorkspaceController ctrl;
  setUp(() async {
    api = _MomentSession();
    final seed = (await restore(api)).copyWith(
      threads: const [
        Peer(id: 'he', name: '夏禾', remark: '摄影师', avatarUrl: 'https://test.invalid/a'),
      ],
    );
    final container = ProviderContainer(
      overrides: [sessionProvider.overrideWithValue(api), initialProvider.overrideWithValue(seed)],
    );
    ctrl = container.read(workspaceProvider.notifier);
    addTearDown(() async {
      await ctrl.persisted;
      container.dispose();
      api.close();
    });
  });

  test('保留点赞顺序、好友备注和头像，非好友只作为隐藏的访客，不写入联系人', () async {
    api.records[1] = [
      _entry([
        {'userId': 'he', 'username': '旧名字'},
        {'userId': 'self', 'username': '林一'},
        {'userId': 'outsider', 'username': '小乔'},
        {'userId': 'he'},
        {'userId': ''},
      ]),
    ];
    expect(await ctrl.loadTimeline(null), isTrue);
    await ctrl.persisted;
    final w = await restore(api);
    final p = w.posts.single;
    expect(p.likerIds, ['he', 'me', 'outsider']);
    expect(p.liked, isTrue);
    expect(p.count, 3);
    expect(w.peer('he').label, '摄影师');
    expect(w.peer('he').avatarUrl, 'https://test.invalid/a');
    expect(w.peer('outsider').label, '小乔');
    expect(w.friends.map((p) => p.id), ['he']);
    expect(w.inbox.map((p) => p.id), ['he']);
  });

  test('旧缓存从原页刷新，新增动态跨页后仍能获取点赞人，不重置时间线', () async {
    final legacy = Moment.fromJson({'id': 16, 'who': 'me', 'text': '照片', 'count': 1});
    expect(legacy.likerIds, isEmpty);
    final ids = [for (var i = 55; i >= 16; i--) i];
    ctrl.update(ctrl.current.copyWith(posts: [legacy], timelines: {'me': ids}));
    api.records.addAll({
      1: [],
      2: [],
      3: [
        _entry([
          {'userId': 'he'},
        ]),
      ],
    });
    expect(await ctrl.refreshMoment(16), isTrue);
    expect(api.queries.map((p) => p['page']), [2, 3]);
    expect(api.queries.last['viewUserId'], 'self');
    expect(ctrl.current.posts.single.likerIds, ['he']);
    expect(ctrl.current.timelines['me'], ids);
  });

  test('点赞和取消与刷新交错不会回滚，接口失败时保留原名单', () async {
    api.records[1] = [
      _entry([
        {'userId': 'he'},
      ]),
    ];
    await ctrl.loadTimeline(null);
    api.delay = Completer<void>();
    final refresh = ctrl.refreshMoment(16);
    expect(await ctrl.like(16), isTrue);
    api.delay!.complete();
    await refresh;
    expect(ctrl.current.posts.single.likerIds, ['he', 'me']);
    expect(ctrl.current.posts.single.count, 2);
    api.reject = true;
    expect(await ctrl.like(16), isFalse);
    expect(ctrl.current.posts.single.liked, isTrue);
    expect(ctrl.current.posts.single.likerIds, ['he', 'me']);
    api.reject = false;
    expect(await ctrl.like(16), isTrue);
    expect(ctrl.current.posts.single.likerIds, ['he']);
    expect(ctrl.current.posts.single.count, 1);
  });

  test('多图按 sort 顺序展示，同序与未排序图片保持原始次序', () {
    final mapper = Mapper(api);
    final p = mapper.moment({
      'moment': {
        'id': '16',
        'userId': 'self',
        'mediaType': [
          {'url': '/b', 'sort': 1},
          {'url': '/c', 'sort': 1},
          {'url': '/a', 'sort': 0},
          {'url': '/d'},
          {'url': '/e'},
        ],
      },
    });
    expect(p.images, [for (final letter in 'abcde'.split('')) 'https://test.invalid/$letter']);
    expect(p.image, p.images.first);
  });
}
