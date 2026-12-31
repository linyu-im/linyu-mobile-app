part of 'workspace.dart';

typedef _ReadPosition = ({String account, String chatId, String session, String through});

extension Messaging on WorkspaceController {
  PendingText? pendingFor(String id) => _hints[id];
  bool _canSend(Peer peer) {
    if (!alive) return false;
    final latest = current.peer(peer.id);
    return !latest.removed &&
        !latest.hidden &&
        latest.session == peer.session &&
        latest.chatId == peer.chatId;
  }

  bool sending(String id) => _running.contains('send/$id');
  bool hasEarlier(String id) => _more['chat/$id'] ?? false;
  bool hasHistory(String id) => _pages.containsKey('chat/$id');
  int historyPage(String id) => _pages['chat/$id'] ?? 0;
  bool mayHaveMoreOn(String id, String firstDay) {
    final day = _historyBounds[id];
    return hasEarlier(id) && (day == null || day.isEmpty || day.compareTo(firstDay) >= 0);
  }

  void draft(String id, String value) => install(current.peer(id).copyWith(draft: value));

  Future<Peer> ensureChat(String id) async {
    final p = current.peer(id);
    if (p.removed) throw const ServiceError('会话不存在');
    if (p.session.isNotEmpty && !p.hidden) return p;
    final chat = await api.createChat({'peerId': id}, p.group);
    if (!alive || current.peer(id).removed) throw const ServiceError('会话已关闭');
    if (field(chat, 'sessionId').isEmpty) throw const ServiceError('创建会话失败');
    final result = current
        .peer(id)
        .copyWith(chatId: field(chat, 'id'), session: field(chat, 'sessionId'), hidden: false);
    install(result);
    return result;
  }

  Future<bool> enter(String id, {Object? route, void Function()? onCacheReady}) {
    _active[route ?? id] = id;
    return run('open/$id', () async {
      final p = await ensureChat(id);
      if (!alive) return;
      final cache = await api.cached(p.session);
      if (!alive || current.peer(id).session != p.session || current.peer(id).hidden) return;
      // The inbox can already include a more recent push than the local
      // history. Never roll that message back while awaiting the network.
      final visible = current.peer(id).messages;
      if (cache.isNotEmpty) {
        final cachedEnd = number(cache.last['id']);
        final visibleEnd = visible.lastOrNull?.id ?? -1;
        if (cachedEnd > visibleEnd || (cachedEnd == visibleEnd && cache.length > visible.length)) {
          _applyHistory(id, cache);
        } else if (cachedEnd < visibleEnd && visible.length == 1) {
          _applyHistory(id, cache, tail: visible);
        }
        onCacheReady?.call();
      }
      await Future.wait([loadHistory(id), if (p.group) loadPerson(id)]);
    });
  }

  void leave(String id, {Object? route}) {
    _active.remove(route ?? id);
  }

  void setChatVisible(String id, Object route, bool visible) {
    if (!visible) return leave(id, route: route);
    if (_active[route] == id) return;
    _active[route] = id;
    // A page may return from a dialog, search or another conversation.
    // The inbox preview alone doesn't include messages received in between.
    unawaited(
      Future.microtask(() async {
        if (!alive || visibleChatId != id || current.peer(id).hidden) return;
        await run('resume/$id', () => loadHistory(id));
      }),
    );
  }

  void _applyHistory(
    String id,
    List<Json> data, {
    Iterable<Message> tail = const [],
    bool notify = false,
  }) {
    final index = {for (final r in data) field(r, 'id'): r};
    final messages = [for (final r in data) map.message(r, context: index), ...tail];
    final peer = current.peer(id);
    final updated = peer.copyWith(messages: messages, time: messages.lastOrNull?.sentAt ?? '');
    // A no-op refresh should neither rebuild the two visible routes during
    // entry nor serialize the entire workspace back to disk.
    if (peer != updated) {
      install(updated);
    } else if (notify) {
      // Pagination and the outbox are not fields of the persisted Peer.
      _notifyTransientChange();
    }
  }

  Future<void> loadHistory(String id, {bool earlier = false, bool markAsRead = true}) async {
    final p = current.peer(id);
    if (p.session.isEmpty) return;
    // Entering a room and refreshing the inbox can fetch the same unread
    // boundary. Both callers must wait for the read receipt before returning.
    if (earlier || !markAsRead) {
      _openingHistory.remove(id);
      return _fetchHistory(p, earlier: earlier, markAsRead: false);
    }
    final latest = p.messages.lastOrNull?.remoteId;
    final active = _openingHistory[id];
    if (active != null &&
        active.session == p.session &&
        active.chatId == p.chatId &&
        active.latest == latest &&
        active.unread == p.unread) {
      return active.done;
    }
    final done = _fetchHistory(p, earlier: false, markAsRead: true);
    _openingHistory[id] = (
      session: p.session,
      chatId: p.chatId,
      latest: latest,
      unread: p.unread,
      done: done,
    );
    try {
      await done;
    } finally {
      if (_openingHistory[id]?.done == done) _openingHistory.remove(id);
    }
  }

  Future<void> _fetchHistory(Peer p, {required bool earlier, required bool markAsRead}) async {
    final id = p.id;
    final key = 'chat/$id';
    final version = next(key);
    final page = earlier ? (_pages[key] ?? 1) + 1 : 1;
    final chat = {
      'id': p.chatId,
      'peerId': id,
      'sessionId': p.session,
      'unreadNum': p.unread,
      'unreadThrough': p.messages.lastOrNull?.remoteId ?? '',
    };
    final history = await api.history(chat, page: page);
    final pending = await api.pending(p.session);
    if (!valid(key, version) || current.peer(id).hidden || current.peer(id).session != p.session) {
      return;
    }
    final oldPending = pendingFor(id);
    final hadEarlier = hasEarlier(id);
    if (!sending(id)) {
      if (pending != null) {
        _hints[id] = pending;
      } else {
        _hints.remove(id);
      }
    }
    if (earlier || page == historyPage(id) || !_pages.containsKey(key)) {
      _pages[key] = page;
      _more[key] = api.hasMoreHistory(p.session);
      _historyBounds[id] = api.oldestFetchedDay(p.session, page) ?? '';
    }
    // An inbox push or a send receipt may already have advanced this room
    // while we were reading the snapshot. Don't replace that newer tail.
    final end = history.isEmpty ? -1 : number(history.last['id']);
    final newer = current.peer(id).messages.where((m) => m.id > end);
    _applyHistory(
      id,
      history,
      tail: newer,
      notify: oldPending != pendingFor(id) || hadEarlier != hasEarlier(id),
    );
    if (oldPending != null &&
        pendingFor(id) == null &&
        !oldPending.keepDraft &&
        current.peer(id).draft.trim() == oldPending.text &&
        _confirmed(oldPending, history)) {
      draft(id, '');
    }
    if (markAsRead &&
        !earlier &&
        history.isNotEmpty &&
        current.peer(id).unread > 0 &&
        visibleChatId == id) {
      await _acknowledge(current.peer(id), field(history.last, 'id'), displayed: true);
    }
  }

  bool _confirmed(PendingText pending, List<Json> history) => history.any(
    (m) =>
        m['fromId'] == api.userId &&
        m['clientMsgId'] == pending.clientId &&
        m['status'] != 'failed',
  );

  String _latestPosition(Peer peer) {
    final visible = peer.messages.lastOrNull?.remoteId ?? '';
    final cleared = _cleared[peer.chatId] ?? '';
    return number(cleared) > number(visible) ? cleared : visible;
  }

  Future<void> _postRead(_ReadPosition read) => _pendingReads.putIfAbsent(
    read,
    () => api.markRead({'id': read.chatId}, read.through).whenComplete(() {
      _pendingReads.remove(read);
    }),
  );

  // Like the desktop client, retry only what was actually displayed. A new
  // conversation can reuse a session ID after deletion, but not its chat ID.
  Future<bool> _retryReads(List<Json> rows) async {
    final byId = {for (final row in rows) field(row, 'id'): row};
    final account = scopeOf(api);
    final results = await Future.wait(
      _failedReads.entries.toList().map((entry) async {
        final id = entry.key;
        final read = entry.value;
        final row = byId[read.chatId];
        final peer = current.peer(id);
        if (read.account != account ||
            peer.hidden ||
            peer.chatId != read.chatId ||
            peer.session != read.session ||
            row == null ||
            row['peerId'] != id ||
            row['sessionId'] != read.session ||
            number(row['unreadNum']) == 0) {
          _failedReads.remove(id);
          return false;
        }
        if (visibleChatId == id) return false; // loadHistory will confirm this page.
        try {
          await _postRead(read);
          if (_failedReads[id] == read) _failedReads.remove(id);
          return true;
        } on Object {
          // Leave the position for the next successful inbox refresh.
          return false;
        }
      }),
    );
    return results.contains(true);
  }

  Future<void> _acknowledge(Peer peer, String lastId, {bool displayed = false}) async {
    if (lastId.isEmpty || peer.chatId.isEmpty) return;
    if (_latestPosition(peer) != lastId) return;
    final read = (
      account: scopeOf(api),
      chatId: peer.chatId,
      session: peer.session,
      through: lastId,
    );
    try {
      await _postRead(read);
    } on Object {
      if (!displayed) rethrow;
      if (!alive || read.account != scopeOf(api)) return;
      final now = current.peer(peer.id);
      final old = _failedReads[peer.id];
      if (!now.hidden &&
          now.chatId == read.chatId &&
          now.session == read.session &&
          now.unread > 0 &&
          (old?.chatId != read.chatId || number(old?.through) < number(lastId))) {
        _failedReads[peer.id] = read;
      }
      return;
    }
    if (!alive || read.account != scopeOf(api)) return;
    final old = _failedReads[peer.id];
    if (old?.chatId == read.chatId && number(old?.through) <= number(lastId)) {
      _failedReads.remove(peer.id);
    }
    final now = current.peer(peer.id);
    if (now.chatId != peer.chatId ||
        now.session != peer.session ||
        now.hidden ||
        _latestPosition(now) != lastId ||
        now.unread > peer.unread) {
      return;
    }
    if (now.unread > 0 || now.mention) install(now.copyWith(unread: 0, mention: false));
  }

  Future<bool> send(
    String id,
    Message message, {
    bool keepDraft = false,
    bool retry = false,
    String? sourceSession,
  }) => run('send/$id', () async {
    final p = await ensureChat(id);
    final hint = pendingFor(id);
    final pending = await api.pending(p.session);
    if (!_canSend(p)) {
      throw const ServiceError('会话已关闭，消息未发送');
    }
    if (pending != null && (!retry || (hint != null && pending.clientId != hint.clientId))) {
      _hints[id] = pending;
      _notifyTransientChange();
      throw const ServiceError('请先处理待确认消息');
    }
    if (retry && pending == null) {
      // A socket receipt may have completed the outbox while the retry
      // tap was queued. Confirm this exact send without replaying it.
      final rows = await api.cached(p.session);
      if (!alive || current.peer(id).session != p.session) return;
      _hints.remove(id);
      _applyHistory(id, rows, notify: true);
      if (hint == null || !_confirmed(hint, rows)) throw const ServiceError('待确认消息已变更，请检查聊天记录');
      if (!hint.keepDraft && current.peer(id).draft.trim() == hint.text) draft(id, '');
      return;
    }
    final payload =
        pending?.payload ?? await media.payload(message, current, sourceSession: sourceSession);
    if (!_canSend(p)) {
      throw const ServiceError('会话已关闭，消息未发送');
    }
    try {
      await api.sendPayload(
        p.session,
        pending?.text ?? message.text,
        payload,
        clientId: pending?.clientId ?? const Uuid().v4(),
        keepDraft: pending?.keepDraft ?? keepDraft,
      );
    } on Object {
      final saved = await api.pending(p.session);
      if (alive && current.peer(id).session == p.session) {
        if (saved != null) {
          _hints[id] = saved;
        } else {
          _hints.remove(id);
        }
        _notifyTransientChange();
      }
      rethrow;
    }
    final rows = await api.cached(p.session);
    if (!_canSend(p)) return;
    _hints.remove(id);
    _applyHistory(id, rows);
    final updated = current.peer(id);
    install(
      updated.copyWith(
        draft:
            (pending?.keepDraft ?? keepDraft) ||
                updated.draft.trim() != (pending?.text ?? message.text)
            ? updated.draft
            : '',
        sort: newId(),
        hidden: false,
      ),
    );
  });
  Future<bool> discard(String id) => run('send/$id', () async {
    final saved = _hints[id];
    if (saved == null) return;
    await api.discard(current.peer(id).session, saved.clientId);
    if (!alive) return;
    _hints.remove(id);
    _notifyTransientChange();
  });
  Future<bool> hide(String id) => run('hide/$id', () async {
    final p = current.peer(id);
    await basic('chat/delete', {'chatId': p.chatId});
    install(current.peer(id).copyWith(hidden: true, unread: 0, mention: false));
    await refresh(chatOnly: true);
  });
  Future<bool> readChat(String id) => run('read/$id', () async {
    final p = current.peer(id);
    final latest = _latestPosition(p);
    if (latest.isEmpty) throw const ServiceError('请刷新消息列表后重试');
    await _acknowledge(p, latest);
  });
  Future<bool> deleteMessage(String id, [int? key]) => run('delete/$id', () async {
    final p = current.peer(id);
    if (p.session.isEmpty) return;
    final through = key == null ? _latestPosition(p) : p.messages.lastOrNull?.remoteId;
    await api.eraseHistory(p.session, only: key?.toString(), through: through);
    if (!alive || current.peer(id).session != p.session) return;
    if (key == null || key == p.messages.lastOrNull?.id) {
      if (p.chatId.isNotEmpty && number(through) > number(_cleared[p.chatId])) {
        _cleared[p.chatId] = through!;
      }
    }
    final version = next('chat/$id');
    _openingHistory.remove(id);
    if (key == null) {
      _more.remove('chat/$id');
      _pages.remove('chat/$id');
      _historyBounds.remove(id);
    }
    final kept = await api.cached(p.session);
    if (valid('chat/$id', version) && current.peer(id).session == p.session) {
      _applyHistory(id, kept);
    }
    if (key == null && p.unread > 0 && through != null && through.isNotEmpty && alive) {
      // Clear only through the confirmed preview. A concurrent incoming
      // message must stay visible and unread even if the receipt is delayed.
      try {
        await api.markRead({'id': p.chatId}, through);
        if (alive && current.peer(id).session == p.session) await refresh(chatOnly: true);
      } on Object {
        report('本地聊天记录已清空，已读状态暂未同步');
      }
    }
  });
  // The server pages one room at a time. Global search never fans out to the
  // entire inbox or marks unrelated conversations read.
  Future<bool> syncSearch(String id, {bool more = false}) => run('search/$id', () async {
    final peer = current.peer(id);
    if (peer.removed || peer.session.isEmpty || (more && !hasEarlier(id))) return;
    await loadHistory(id, earlier: more, markAsRead: false);
  });
}
