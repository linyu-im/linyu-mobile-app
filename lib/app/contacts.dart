part of 'workspace.dart';

// A forwarded card may identify someone outside the roster. Loading their
// avatar must not create a contact or an inbox entry.
final cardAvatarProvider = FutureProvider.autoDispose.family<String, String>((ref, id) async {
  final api = ref.watch(sessionProvider);
  final value = await api.post('basic/v1/user/avatar/get', {'userId': id});
  return value is String ? Mapper(api).url(value) : '';
});

extension ContactsApi on WorkspaceController {
  // Invalidate in-flight requests before publishing the loss of access. A
  // late member list or inbox preview must not revive an old membership.
  Peer _retiredPeer(Peer p) {
    final id = p.id;
    next('details/$id');
    next('chat/$id');
    _openingHistory.remove(id);
    _pages.remove('chat/$id');
    _more.remove('chat/$id');
    _historyBounds.remove(id);
    _mentions.remove(p.session);
    _hints.remove(id);
    return p.copyWith(
      guest: true,
      hidden: true,
      removed: true,
      unread: 0,
      mention: false,
      draft: '',
      messages: [],
      chatId: '',
      session: '',
      members: p.group ? [] : null,
      memberCount: 0,
      memberAliases: {},
      ownerId: null,
      adminIds: [],
      notices: [],
    );
  }

  Future<void> _discardFormerMembership(Peer group) async {
    if (group.session.isEmpty) return;
    try {
      final pending = await api.pending(group.session);
      if (pending != null && alive && current.peer(group.id).removed) {
        await api.discard(group.session, pending.clientId);
      }
    } on Object catch (error) {
      if (alive) report(problem(error));
    }
  }

  Future<void> refreshRequests({String? opened}) async {
    final v = next('requests');
    final lists = await Future.wait([
      for (final path in [
        opened == 'requests' ? 'apply/list/friend' : 'apply/list/friend?peek=1',
        opened == 'notices' ? 'apply/list/group?peek=0' : 'apply/list/group?peek=1',
        opened == 'notices' ? 'notice/list/group' : 'notice/list/group?peek=1',
        'contacts/enterprise/list',
      ])
        api.list(path),
    ]);
    if (!valid('requests', v)) return;
    final read = await _groupNoticesRead(lists[1], lists[2], opened == 'notices');
    if (!valid('requests', v)) return;
    final requests = [...lists[0], ...lists[1]];
    final peers = {for (final p in current.threads) p.id: p};
    for (final r in requests) {
      final sender = field(r, 'userId');
      if (sender == api.userId || peers.containsKey(sender)) continue;
      peers[sender] = Peer(
        id: sender,
        name: firstValue([field(r, 'userName'), sender]),
        guest: true,
        hidden: true,
      );
    }
    update(
      current.copyWith(
        threads: peers.values.toList(),
        applications: requests,
        events: lists[2],
        enterprises: lists[3],
        noticesRead: read,
      ),
    );
  }

  Future<bool> _groupNoticesRead(List<Json> applications, List<Json> events, bool opened) async {
    // A request stays pending after reading it. The server tracks unread items
    // separately, including reads made on the desktop under the same account.
    bool pending(Json item) => item['userId'] != api.userId && item['status'] == 'wait';
    final incoming = applications.where(pending);
    if (opened || (events.isEmpty && incoming.isEmpty)) return true;
    try {
      final badges = await api.list('user-badge/list');
      final group = badges.where((b) => b['badgeCode'] == 'group-notion').firstOrNull;
      if (group?['unreadCount'] != null) return number(group!['unreadCount']) == 0;
    } on Exception {
      // Unavailable badge counts must not prevent loading the actual inbox.
    }
    if (!alive || !current.noticesRead) return false;
    final seen = current.events.map((r) => r['id']).toSet();
    final known = current.applications.where(pending).map((r) => r['id']).toSet();
    return events.every((r) => seen.contains(r['id'])) &&
        incoming.every((r) => known.contains(r['id']));
  }

  Future<List<Peer>> search(String input) async {
    final query = {'keyword': input.trim(), 'page': 1, 'pageSize': 50};
    final results = await Future.wait([basic('user/search', query), basic('group/search', query)]);
    return [
      for (final (i, result) in results.indexed)
        for (final row in rows((result as Json)['records']))
          if (row['id'] != api.userId) map.peer(row, group: i == 1),
    ];
  }

  Future<bool> apply(Peer p) => run('apply/${p.id}', () async {
    await basic(p.group ? 'apply/add/group' : 'apply/add/friend', {
      if (p.group) 'groupId': p.id else 'peerId': p.id,
      'applySource': 'search',
      'describe': '你好，我是${current.me.name}',
    });
    await refreshRequests();
  });
  Future<bool> decide(Json item, String action) => run('apply/${item['id']}', () async {
    try {
      await basic('apply/$action', {'applyId': item['id']});
    } on ServiceError {
      // Another device or a reciprocal request may have settled this application.
      if (alive) await refresh();
      if (alive) {
        final latest = current.applications.where((r) => r['id'] == item['id']).firstOrNull;
        final message = switch (latest?['status']) {
          'cancel' => '这条申请已撤回',
          'agree' => '这条申请已同意',
          'reject' => '这条申请已拒绝',
          _ => null,
        };
        if (message != null) throw ServiceError(message);
      }
      rethrow;
    }
    await refresh();
  });
  Future<void> loadPerson(String id) async {
    final p = current.peer(id);
    if (id == 'me') return loadProfile();
    if (p.group) {
      await loadGroup(id);
      return;
    }
    await run('profile/$id', () async {
      final row = await basic('user/info', {'userId': id}) as Json;
      if (!alive) return;
      final old = current.peer(id);
      install(
        map
            .peer(row, previous: old, guest: old.guest || old.removed)
            .copyWith(hidden: old.hidden || old.removed),
      );
    });
  }

  Future<bool> loadGroup(String id) {
    if (!alive || current.peer(id).removed) return Future.value(false);
    // A refresh started before a write must not hide its result.
    final key = 'details/$id';
    final version = next(key);
    return run('$key/$version', () async {
      final args = {'groupId': id};
      final data = await Future.wait([
        basic('group/info', args),
        basic('group/member/list', args),
        basic('group/notice/list', args),
      ]);
      if (!valid(key, version)) return;
      final info = (data[0] as Json)['info']! as Json;
      final members = rows(data[1]);
      final people = {for (final p in current.threads) p.id: p};
      final aliases = <String, String>{};
      for (final m in members) {
        final key = map.user(field(m, 'userId'));
        final nickname = field(m, 'groupNickName').trim();
        if (nickname.isNotEmpty) aliases[key] = nickname;
        if (key == 'me') continue;
        if (people[key]?.guest != false) {
          people[key] = map.peer({...m, 'id': key}, previous: people[key], guest: true);
        }
      }
      final notices = [
        for (final n in rows(data[2]))
          Announcement(
            id: number(n['id']),
            author: map.user(field(n, 'publisherUserId')),
            text: field(n, 'content'),
            created: DateTime.tryParse(field(n, 'createdAt'))?.millisecondsSinceEpoch ?? 0,
            pinned: n['isTop'] == true,
          ),
      ];
      notices.sort(
        (a, b) => a.pinned == b.pinned
            ? b.id.compareTo(a.id)
            : a.pinned
            ? -1
            : 1,
      );
      people[id] = map
          .peer(info, previous: current.peer(id), group: true)
          .copyWith(
            members: [for (final m in members) map.user(field(m, 'userId'))],
            memberAliases: aliases,
            adminIds: [
              for (final m in members)
                if (m['memberRole'] == 'admin') map.user(field(m, 'userId')),
            ],
            ownerId: map.user(field(info, 'ownerUserId')),
            notices: notices,
          );
      update(current.copyWith(threads: people.values.toList()));
    });
  }

  Future<String?> createGroup(List<String> selected) async {
    String? created;
    final ok = await run('createGroup', () async {
      if (selected.isEmpty) throw const ServiceError('请选择群成员');
      final group = await basic('group/create', {'groupMemberList': selected}) as Json;
      final p = map.peer(group, group: true);
      created = p.id;
      install(p);
      await refresh();
      await loadGroup(p.id);
    });
    return ok ? created : null;
  }

  Future<bool> members(String id, List<String> ids, {required bool remove}) =>
      run('members/$id', () async {
        final group = current.peer(id);
        if (group.removed || !group.group) throw const ServiceError('群聊已不可用');
        if (remove && (ids.isEmpty || !group.removableMemberIds.containsAll(ids))) {
          throw const ServiceError('无权移除此成员');
        }
        await basic('group/${remove ? 'remove' : 'invite'}-member', {
          'groupId': id,
          'groupMemberList': ids,
        });
        final refreshed = await loadGroup(id);
        // The service skips members promoted to admin while the picker was open.
        if (remove && refreshed && current.peer(id).members?.any(ids.contains) == true) {
          throw const ServiceError('部分成员未移除，请核对最新群成员名单');
        }
      });
  Future<bool> saveNotice(String id, String value, bool pin, {int? editing, bool delete = false}) =>
      run('notice/$id', () async {
        final group = current.peer(id);
        if (group.removed || !group.admin) throw const ServiceError('仅群主和管理员可维护公告');
        if ((delete || editing != null) && !group.notices.any((n) => n.id == editing)) {
          throw const ServiceError('公告已不存在，请刷新后重试');
        }
        if (!delete && value.trim().isEmpty) throw const ServiceError('公告不能为空');
        await basic(
          'group/notice/${delete
              ? 'delete'
              : editing == null
              ? 'add'
              : 'update'}',
          {
            if (editing == null) 'groupId': id else 'noticeId': '$editing',
            if (!delete) ...{'content': value.trim(), 'isTop': pin},
          },
        );
        // The write succeeded. Retrying an add after a failed refresh would duplicate it.
        if (!await loadGroup(id)) report('公告已更新，请下拉刷新列表');
      });
  Future<bool> remove(String id) => run('remove/$id', () async {
    final p = current.peer(id);
    if (p.removed) throw const ServiceError('联系人或群聊已不可用');
    if (p.group) {
      await basic(p.ownerId == 'me' ? 'group/dissolve' : 'group/leave', {'groupId': id});
    } else {
      await basic('contacts/friend/delete', {'userId': id});
    }
    if (!alive) return;
    install(_retiredPeer(p));
    if (p.session.isNotEmpty) {
      await api.eraseHistory(
        p.session,
        through: p.messages.lastOrNull?.remoteId,
        discardPending: true,
      );
    }
    await refresh();
  });
  Future<bool> savePeer(Peer p) => run('edit/${p.id}', () async {
    final id = p.id;
    final old = current.peer(id);
    if (id == 'me') {
      final clearSignature = old.mood == p.mood && old.signature.isNotEmpty && p.signature.isEmpty;
      if (old.mood != p.mood) {
        await basic('user/emotion/set', {'emotionId': current.moodNames[p.mood] ?? ''});
      } else if (old.name != p.name || old.signature != p.signature) {
        await basic('user/profile/update', {
          if (old.name != p.name) 'username': p.name,
          if (old.signature != p.signature) 'signature': p.signature,
          if (clearSignature) 'clearSignature': true,
        });
      }
      await loadProfile();
      if (clearSignature && alive && current.me.signature.isNotEmpty) {
        throw const ServiceError('签名未清空，请刷新资料后重试');
      }
      return;
    }
    if (p.pinned != old.pinned || p.muted != old.muted) {
      final peer = await ensureChat(id);
      final pin = p.pinned != old.pinned;
      await basic(pin ? 'chat/top' : 'chat/mute', {
        'chatId': peer.chatId,
        if (pin) 'isTop': p.pinned else 'isMute': p.muted,
      });
      final latest = current.peer(id);
      install(pin ? latest.copyWith(pinned: p.pinned) : latest.copyWith(muted: p.muted));
    } else if (p.group && old.name != p.name) {
      await basic('group/info/update', {
        'groupId': id,
        'name': p.name,
        'describe': p.description,
        'tag': p.tag,
      });
      await loadGroup(id);
    } else if (p.remark != old.remark || p.tag != old.tag) {
      final key = p.remark != old.remark ? 'remark' : 'tag';
      await basic('contacts/$key/update', {'peerId': id, key: key == 'tag' ? p.tag : p.remark});
      final latest = current.peer(id);
      install(key == 'tag' ? latest.copyWith(tag: p.tag) : latest.copyWith(remark: p.remark));
    }
    await refresh();
  });
}
