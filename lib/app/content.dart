part of 'workspace.dart';

const _timelinePageSize = 20;
String _timelineKey(String? owner) => 'feed/${owner ?? 'all'}';

Moment _setMyLike(Moment post, bool liked) {
  if (post.liked == liked && post.likerIds.contains('me') == liked) return post;
  final ids = [...post.likerIds.where((key) => key != 'me'), if (liked) 'me'];
  // Older caches only have a count. Keep other people's likes until a page
  // refresh fills in their identities.
  final delta = post.liked == liked ? 0 : (liked ? 1 : -1);
  final count = post.count + delta;
  return post.copyWith(likerIds: ids, liked: liked, count: count < ids.length ? ids.length : count);
}

extension ContentApi on WorkspaceController {
  Future<bool> changePicture(String path, {required bool cover}) => run('profilePhoto', () async {
    final value = await media.upload(
      path,
      endpoint: cover ? 'moment/background/upload' : 'user/avatar/upload',
    );
    final image = map.url(value);
    if (image.isEmpty) throw const ServiceError('图片链接无效');
    final link = Uri.parse(image);
    final updated = link
        .replace(queryParameters: {...link.queryParameters, 'v': newId().toString()})
        .toString();
    if (!alive) return;
    install(cover ? current.me.copyWith(cover: updated) : current.me.copyWith(avatarUrl: updated));
  });
  List<Peer> _momentPeople(Iterable<Json> records) {
    final people = {for (final p in current.threads) p.id: p};
    for (final entry in records) {
      for (final r in [
        entry['moment']! as Json,
        ...rows(entry['comments']),
        ...rows(entry['likes']),
      ]) {
        final id = map.user(field(r, 'userId'));
        if (id.trim().isEmpty || id == 'me') continue;
        final old = people[id];
        if (old != null && !old.guest) continue;
        final name = firstValue([field(r, 'username'), old?.name ?? '', '用户']);
        final avatar = map.url(firstValue([field(r, 'userAvatar'), field(r, 'avatar')]));
        final guest = old ?? Peer(id: id, name: name, hidden: true, guest: true);
        people[id] = guest.copyWith(
          name: name,
          avatarUrl: avatar.isEmpty ? guest.avatarUrl : avatar,
        );
      }
    }
    return people.values.toList();
  }

  Future<Json> _momentPage(String? owner, int page) async =>
      await basic('moment/page', {
            'page': page,
            'pageSize': _timelinePageSize,
            if (owner != null) 'viewUserId': map.serverId(owner),
          })
          as Json;

  bool canLoadMore(String? owner) => _more[_timelineKey(owner)] ?? false;
  Future<bool> loadTimeline(String? owner, {bool more = false}) {
    final key = _timelineKey(owner);
    // Only coalesce requests for the same feed revision. Publishing must
    // start a fresh first page even when a pull-to-refresh is still pending.
    final revision = _versions[key];
    return run('timeline/$owner/$revision', () => _loadTimeline(owner, more, key, revision));
  }

  Future<void> _loadTimeline(String? owner, bool more, String key, int? revision) async {
    final page = more ? (_pages[key] ?? 1) + 1 : 1;
    final before = {for (final p in current.posts) p.id: p};
    final data = await _momentPage(owner, page);
    if (!alive || _versions[key] != revision) return;
    _pages[key] = page;
    final hadMore = canLoadMore(owner);
    _more[key] = number(data['totalPage']) > page;
    final records = rows(data['records']);
    final posts = records.map(map.moment).toList();
    final byId = {for (final p in current.posts) p.id: p};
    for (final p in posts) {
      final latest = byId[p.id];
      final previous = before[p.id];
      // A detail view can commit changes while this page is in flight.
      // Preserve those fields only until the next fresh request.
      var merged = p;
      if (latest != null && previous != latest) {
        if (previous?.liked != latest.liked) merged = _setMyLike(merged, latest.liked);
        if (previous?.comments != latest.comments) {
          merged = merged.copyWith(comments: latest.comments);
        }
      }
      byId[p.id] = merged;
    }
    final feed = <int>{
      if (more) ...(owner == null ? current.feedIds : current.timelines[owner] ?? <int>[]),
      for (final p in posts) p.id,
    }.toList();
    final refreshed = current.copyWith(
      threads: _momentPeople(records),
      posts: byId.values.toList()..sort((a, b) => b.id.compareTo(a.id)),
      feedIds: owner == null ? feed : current.feedIds,
      timelines: owner == null ? current.timelines : {...current.timelines, owner: feed},
    );
    // Identical profile previews need neither a rebuild nor another full cache write.
    if (refreshed != current) {
      update(refreshed);
    } else if (hadMore != canLoadMore(owner)) {
      _notifyTransientChange();
    }
    if (owner != null && !more) {
      final previous = current.peer(owner).cover;
      final setting = await basic('moment/setting/get', {'userId': map.serverId(owner)});
      if (setting is Json &&
          alive &&
          _versions[key] == revision &&
          current.peer(owner).cover == previous) {
        // Uploads can overwrite the same file. Use the server revision as the image cache key.
        final url = map.url(field(setting, 'bgUrl'));
        final updatedAt = field(setting, 'updatedAt');
        final uri = Uri.parse(url);
        final cover = url.isEmpty || updatedAt.isEmpty
            ? url
            : uri.replace(queryParameters: {...uri.queryParameters, 'v': updatedAt}).toString();
        if (cover != previous) install(current.peer(owner).copyWith(cover: cover));
      }
    }
  }

  void _invalidateMyTimelines() {
    next(_timelineKey(null));
    next(_timelineKey('me'));
  }

  Future<bool> publish(Moment post) => run('publish', () async {
    final paths = post.photos;
    if (paths.length > Moment.maxPhotos) {
      throw const ServiceError('最多选择 9 张照片');
    }
    if (paths.isEmpty && post.text.trim().isEmpty) {
      throw const ServiceError('请填写文字或添加照片');
    }
    final photos = <Json>[];
    for (final (index, path) in paths.indexed) {
      final url = await media.upload(path);
      if (!alive) return;
      photos.add({'url': url, 'thumbUrl': url, 'mediaType': 'image', 'sort': index});
    }
    await basic('moment/create', {
      'textContent': post.text,
      'visibleType': visibility[post.audience] ?? 'all',
      'visibleUserIds': post.audienceIds,
      if (photos.isNotEmpty) 'mediaContent': photos,
    });
    if (!alive) return;
    _invalidateMyTimelines();
    await Future.wait([loadTimeline(null), loadTimeline('me')]);
  });
  void changePost(Moment post, {List<Peer>? people}) => update(
    current.copyWith(
      threads: people ?? current.threads,
      posts: [
        for (final p in current.posts)
          if (p.id == post.id) post else p,
      ],
    ),
  );
  Future<bool> like(int id) => run('like/$id', () async {
    final post = current.posts.firstWhere((p) => p.id == id);
    await basic('moment/like/${post.liked ? 'cancel' : 'add'}', {'momentId': '$id'});
    if (!alive) return;
    final latest = current.posts.where((p) => p.id == id).firstOrNull;
    if (latest != null) changePost(_setMyLike(latest, !post.liked));
  });
  Future<bool> comment(int id, String value, String? parent) => run('comment/$id', () async {
    await basic('moment/comment/add', {
      'momentId': '$id',
      'content': value.trim(),
      'parentId': ?parent,
    });
    if (alive) await refreshMoment(id);
  });

  // The gateway exposes pages, not individual moments. Read the cached page
  // first. An insertion or deletion can move an item across a page boundary.
  Future<bool> refreshMoment(int id) {
    final key = 'moment/$id';
    final version = next(key);
    return run('$key/$version', () async {
      final post = current.posts.firstWhere((p) => p.id == id);
      final personal = current.timelines[post.who] ?? const <int>[];
      final inFeed = current.feedIds.contains(id) && !personal.contains(id);
      final index = (inFeed ? current.feedIds : personal).indexOf(id);
      final page = index ~/ _timelinePageSize + 1;
      final owner = inFeed ? null : post.who;
      var data = await _momentPage(owner, page);
      if (!valid(key, version)) return;
      final candidates = [
        page,
        if (page < number(data['totalPage'])) page + 1,
        if (page > 1) page - 1,
      ];
      for (final candidate in candidates) {
        if (candidate != page) data = await _momentPage(owner, candidate);
        if (!valid(key, version)) return;
        final row = rows(
          data['records'],
        ).where((r) => number((r['moment']! as Json)['id']) == id).firstOrNull;
        if (row == null) continue;
        final latest = current.posts.where((p) => p.id == id).firstOrNull;
        if (latest == null) return;
        final result = map.moment(row);
        changePost(
          post.liked == latest.liked ? result : _setMyLike(result, latest.liked),
          people: _momentPeople([row]),
        );
        return;
      }
    });
  }

  Future<bool> removeComment(Moment p, Reply r) => run('comment/${p.id}', () async {
    await basic('moment/comment/del', {'commentId': r.id});
    if (!alive) return;
    next('moment/${p.id}');
    final latest = current.posts.where((item) => item.id == p.id).firstOrNull;
    if (latest == null) return;
    changePost(
      latest.copyWith(comments: latest.comments.where((item) => item.id != r.id).toList()),
    );
  });
  Future<bool> deletePost(int id) => run('post/$id', () async {
    await basic('moment/delete', {'momentId': '$id'});
    if (!alive) return;
    _invalidateMyTimelines();
    next('moment/$id');
    update(
      current.copyWith(
        posts: current.posts.where((p) => p.id != id).toList(),
        feedIds: current.feedIds.where((key) => key != id).toList(),
        timelines: {
          for (final entry in current.timelines.entries)
            entry.key: entry.value.where((key) => key != id).toList(),
        },
      ),
    );
  });
  Future<bool> loadDrive() {
    // A refresh after a mutation must supersede any earlier home-page request.
    final version = next('drive');
    return run('drive/$version', () async {
      final data = await Future.wait([
        api.post('$drivePath/info'),
        api.post('$drivePath/file/list/all', {'parentId': 'root'}),
        api.post('$drivePath/dir/tree'),
      ]);
      if (!valid('drive', version)) return;
      final info = data.first! as Json;
      Iterable<DriveFile> folders(Object? items) sync* {
        for (final item in rows(items)) {
          if (item['id'] != 'root') yield map.file({...item, 'isDir': true});
          yield* folders(item['children']);
        }
      }

      final files = [...folders(data[2]), ...rows(data[1]).map(map.file)];
      update(
        current.copyWith(
          files: files,
          quota: number(info['quotaBytes']),
          bytesUsed: number(info['usedBytes']),
          folders: [
            for (final f in files)
              if (f.directory) f.id,
          ],
          recent: current.recent.where((id) => files.any((f) => f.id == id)).toList(),
        ),
      );
    });
  }

  Future<bool> driveAction(String path, Json args) => run('driveWrite', () async {
    await api.post('$drivePath/$path', args);
    await loadDrive();
  });
  Future<bool> uploadFile(DriveFile f, String parent, void Function(double) progress) =>
      run('driveWrite', () async {
        await media.uploadFile(File(f.localPath!), f.name, folder: parent, progress: progress);
        await loadDrive();
      });
}
