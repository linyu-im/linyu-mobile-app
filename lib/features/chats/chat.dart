import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/album/album_sheet.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/features/calls/screen.dart';
import 'package:linyu/features/chats/forward_preview.dart';
import 'package:linyu/features/chats/hold_to_talk.dart';
import 'package:linyu/features/chats/input_dock.dart';
import 'package:linyu/features/chats/mention_picker.dart';
import 'package:linyu/features/chats/message_content.dart';
import 'package:linyu/features/chats/message_focus.dart';
import 'package:linyu/features/chats/reply_excerpt.dart';
import 'package:linyu/features/chats/voice_playback.dart';
import 'package:linyu/features/drive/drive.dart';
import 'package:linyu/platform/picker.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

enum _Panel { emoji, media, record }

typedef _Mention = ({String id, String token, int start});

class Chat extends ConsumerStatefulWidget {
  const Chat(this.id, {super.key, this.target});
  final String id;
  final int? target;
  @override
  ConsumerState<Chat> createState() => _ChatState();
}

class _ChatState extends ConsumerState<Chat> with VoicePlayback<Chat> {
  final scroll = ScrollController(keepScrollOffset: false);
  static const _historyKey = ValueKey('chat-history');
  int? _readingFrom;
  Animation<double>? _entrance;
  int? _previewId;
  final focus = FocusNode();
  final input = TextEditingController();
  final found = GlobalKey();
  _Panel? panel;
  int stickerTab = 1;
  Message? replyingTo;
  Message? _pendingReply;
  int _locateRequest = 0;
  int? _target;
  int _firstRow = 0;
  int _lastRow = 0;
  Timer? _focusTimeout;
  bool _fetching = false;
  bool _sending = false;
  bool _highlight = false;
  final _pickedMentions = <_Mention>[];
  String _previousText = '';
  String get id => widget.id;
  late final WorkspaceController ctrl = ref.read(workspaceProvider.notifier);
  Workspace get data => ref.read(workspaceProvider);
  bool get _current =>
      mounted && ModalRoute.of(context)?.isCurrent == true && !data.peer(id).removed;
  @override
  void initState() {
    super.initState();
    final peer = data.peer(id);
    final opening = ctrl.enter(id, route: this, onCacheReady: _showPreview);
    // A cold inbox may only have lastMsgContent. Do not paint that one
    // bubble as a short conversation and then move it a screenful down.
    if (widget.target == null && peer.messages.length == 1 && !ctrl.hasHistory(id)) {
      _previewId = peer.messages.single.id;
      unawaited(opening.then((_) => _showPreview()));
    }
    _previousText = input.text = peer.draft;
    input.addListener(_trackMentions);
    focus.addListener(() {
      if (!mounted) return;
      setState(() {
        if (focus.hasFocus) panel = null;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.target case final target?) {
        unawaited(_locateOnEntry(target, opening));
      }
      _entrance = ModalRoute.of(context)?.animation;
      if (_entrance == null || _entrance!.isCompleted) {
        _warmStickers(AnimationStatus.completed);
      } else {
        _entrance!.addStatusListener(_warmStickers);
      }
    });
  }

  void _showPreview() {
    if (mounted && _previewId != null) setState(() => _previewId = null);
  }

  Future<void> _locateOnEntry(int target, Future<bool> opening) async {
    if (!data.peer(id).messages.any((m) => m.id == target)) await opening;
    if (mounted && _locateRequest == 0) await _locate(target, initial: true);
  }

  void _warmStickers(AnimationStatus status) {
    if (!mounted || status != AnimationStatus.completed) return;
    _entrance?.removeStatusListener(_warmStickers);
    _entrance = null;
    // Avoid decoding the entire pack while the conversation is sliding in.
    for (var i = 0; i < data.stickers.length; i++) {
      unawaited(precacheImage(AssetImage('assets/sticker/$i.png'), context));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ctrl.setChatVisible(id, this, ModalRoute.isCurrentOf(context) == true);
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_warmStickers);
    _focusTimeout?.cancel();
    ctrl.leave(id, route: this);
    scroll.dispose();
    focus.dispose();
    input.dispose();
    super.dispose();
  }

  void toEnd() {
    if (_readingFrom != null) setState(() => _readingFrom = null);
    if (scroll.hasClients && scroll.offset != 0) scroll.jumpTo(0);
  }

  Future<void> pickMention(Peer group, Workspace w) async {
    final names = <String, String>{
      for (final k in group.members!)
        if (k != 'me') k: group.memberLabel(w.peer(k)),
    };
    if (names.isEmpty) return;
    final memberId = await showMentionPicker(context, names);
    if (!_current || memberId == null || !input.text.endsWith('@')) return;
    final name = names[memberId]!;
    final start = input.text.length - 1;
    input.selection = TextSelection.collapsed(offset: input.text.length);
    insertText('$name ');
    _pickedMentions.add((id: memberId, token: '@$name', start: start));
    focus.requestFocus();
  }

  // A name can occur several times with different IDs. Track each occurrence,
  // dropping edited spans instead of assigning an ID to every matching name.
  void _trackMentions() {
    final before = _previousText;
    final after = input.text;
    if (before == after) return;
    _previousText = after;
    if (_pickedMentions.isEmpty) return;
    // The caret distinguishes deleting the first of two identical mentions
    // from deleting the second, even though both edits produce the same text.
    final caret = input.selection.isValid ? input.selection.extentOffset : after.length;
    var prefix = 0;
    while (prefix < before.length && prefix < caret && before[prefix] == after[prefix]) {
      prefix++;
    }
    var oldEnd = before.length;
    var newEnd = after.length;
    while (oldEnd > prefix && newEnd > prefix && before[oldEnd - 1] == after[newEnd - 1]) {
      oldEnd--;
      newEnd--;
    }
    for (var i = _pickedMentions.length - 1; i >= 0; i--) {
      final entry = _pickedMentions[i];
      if (entry.start + entry.token.length <= prefix) continue;
      if (entry.start < oldEnd) {
        _pickedMentions.removeAt(i);
      } else {
        _pickedMentions[i] = (
          id: entry.id,
          token: entry.token,
          start: entry.start + newEnd - oldEnd,
        );
      }
    }
  }

  List<String> mentionsFor(String text) {
    final group = data.peer(id);
    if (!group.group || !text.contains('@')) return const [];
    // Offsets refer to the editor, before submit() trims leading whitespace.
    final source = '${input.text} ';
    final members = group.members!.toSet()..remove('me');
    final ids = <String>{};
    final selected = <int>{};
    for (final entry in _pickedMentions) {
      selected.add(entry.start);
      if (members.contains(entry.id) && source.startsWith('${entry.token} ', entry.start)) {
        ids.add(entry.id);
      }
    }
    // Resolve manually typed names only when unambiguous and unbound.
    final unique = <String, String?>{};
    for (final key in members) {
      final name = group.memberLabel(data.peer(key));
      if (name.isEmpty) continue;
      unique[name] = unique.containsKey(name) ? null : key;
    }
    for (final entry in unique.entries) {
      final key = entry.value;
      if (key != null &&
          '@${entry.key} '.allMatches(source).any((match) => !selected.contains(match.start))) {
        ids.add(key);
      }
    }
    return ids.toList();
  }

  bool _blocked({bool retry = false}) {
    if (!_current) return true;
    if (_sending || ctrl.sending(id)) {
      context.toast('上一条消息正在发送');
      return true;
    }
    if (!retry && ctrl.pendingFor(id) != null) {
      context.toast('请先处理待确认消息');
      return true;
    }
    return false;
  }

  Future<void> _discard() async {
    if (_blocked(retry: true)) return;
    setState(() => _sending = true);
    try {
      if (await ctrl.discard(id)) _pendingReply = null;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<bool> send(Message m, {bool clear = false, bool retry = false}) async {
    if (_blocked(retry: retry)) return false;
    final pending = ctrl.pendingFor(id);
    if (retry && pending == null) return false;
    final original = replyingTo;
    final usesReply =
        original != null &&
        (!retry ||
            (original.remoteId != null &&
                original.remoteId == pending?.payload['quoteMsgId']?.toString()));
    setState(() => _sending = true);
    try {
      final ok = await ctrl.send(
        id,
        retry
            ? m
            : m.copyWith(
                quote: original?.text,
                quoteId: original?.remoteId,
                mentions: clear ? mentionsFor(input.text) : const <String>[],
              ),
        retry: retry,
        keepDraft: retry ? pending!.keepDraft : !clear,
      );
      if (!mounted) return false;
      if (!ok) {
        final saved = ctrl.pendingFor(id);
        if (usesReply && saved != null && saved.payload['quoteMsgId'] == original.remoteId) {
          _pendingReply = original;
        }
        return false;
      }
      _pendingReply = null;
      // The draft listener owns input updates, including edits during delivery.
      if (usesReply && identical(replyingTo, original)) replyingTo = null;
      toEnd();
      return true;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void submit() {
    final value = input.text.trim();
    if (value.isNotEmpty) send(Message(id: 0, text: value), clear: true);
  }

  void insertText(String text) {
    final value = input.value;
    final range = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    input.value = TextEditingValue(
      text: range.textBefore(value.text) + text + range.textAfter(value.text),
      selection: TextSelection.collapsed(offset: range.start + text.length),
    );
    ctrl.draft(id, input.text);
  }

  void showPanel(_Panel mode) {
    if (panel == mode && mode != _Panel.media) {
      if (mode == _Panel.record) setState(() => panel = null);
      focus.requestFocus();
      return;
    }
    focus.unfocus();
    setState(() => panel = panel == mode ? null : mode);
  }

  Future<void> menu(Message m) async {
    final favorite = data.favorites.contains(m.sticker);
    final result = await choose(context, '消息操作', [
      if (m.messageType == 'text' || (m.messageType == null && !_interactive(m)))
        option('Copy', '复制'),
      if (m.remoteId?.isNotEmpty == true) option('Quotes', '引用回复'),
      if (canForward(m)) option('share', '转发'),
      if (m.sticker != null) option('Heart', favorite ? '取消收藏' : '收藏表情'),
      option('trash', '删除消息', danger: true),
    ]);
    if (!mounted || !_current) return;
    switch (result) {
      case '复制':
        await Clipboard.setData(ClipboardData(text: m.text));
        if (mounted) context.toast('已复制');
      case '引用回复':
        setState(() {
          _pendingReply = null;
          replyingTo = m;
          if (panel == _Panel.record) panel = null;
        });
        focus.requestFocus();
      case '转发':
        if (playing != null) await stopPlayback();
        if (mounted && _current) {
          await context.push<void>(
            '/forward',
            extra: (message: m, sourceSession: data.peer(id).session),
          );
        }
      case '收藏表情':
      case '取消收藏':
        ctrl.favorite(m.sticker!);
      case '删除消息':
        if (await confirm(context, '删除这条消息？', ok: '删除', danger: true) && _current) {
          final deleted = await ctrl.deleteMessage(id, m.id);
          if (deleted && mounted && replyingTo?.id == m.id) setState(() => replyingTo = null);
        }
    }
  }

  bool _interactive(Message m) =>
      m.image != null ||
      m.stickerUrl != null ||
      m.sticker != null ||
      m.voice != null ||
      m.file != null ||
      m.card != null;

  void openMessage(Message m) {
    if (m.image != null) {
      preview(context, art(m.image!, fit: BoxFit.contain));
    } else if (m.stickerUrl != null) {
      preview(context, art(m.stickerUrl!, fit: BoxFit.contain));
    } else if (m.sticker != null) {
      preview(context, sticker(m.sticker!, 240));
    } else if (m.voice != null) {
      play(m);
    } else if (m.sharedFiles.length > 1) {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final file in m.sharedFiles)
                ListTile(
                  leading: fileIcon(file, 40),
                  title: label(file.name, weight: medium),
                  subtitle: label(file.size, size: 13, color: sheet.c.dark ? sheet.c.muted : null),
                  onTap: () {
                    Navigator.pop(sheet);
                    context.push('/file', extra: file);
                  },
                ),
            ],
          ),
        ),
      );
    } else if (m.file != null) {
      context.push('/file', extra: (message: m, sourceSession: data.peer(id).session));
    } else if (m.card != null) {
      context.push('/person/${m.card}');
    }
  }

  // Seek by the laid-out range, then align the actual row. Rows have variable
  // heights, so a long jump may need to refine its initial estimate. Keep the
  // viewport lazy rather than decoding every picture in the room at once.
  Future<void> _seek(int target, int request) async {
    double low = 0;
    double? high;
    while (mounted &&
        request == _locateRequest &&
        scroll.hasClients &&
        found.currentContext == null) {
      final rows = data.peer(id).messages;
      final source = rows.indexWhere((m) => m.id == target);
      final index = rows.length - 1 - source;
      if (source < 0 || (index >= _firstRow && index <= _lastRow)) break;
      final position = scroll.position;
      if (index < _firstRow) {
        high = position.pixels;
      } else {
        low = position.pixels;
      }
      final end = high ?? position.maxScrollExtent;
      if (end <= low) break;
      final guess =
          index / (rows.length + 1) * (position.maxScrollExtent + position.viewportDimension) -
          position.viewportDimension * .62;
      final offset = guess > low && guess < end ? guess : (low + end) / 2;
      if ((offset - position.pixels).abs() < .5) break;
      scroll.jumpTo(offset);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  // Both a search result and a tapped reply point to a server message in this room.
  Future<void> _locate(int target, {bool initial = false}) async {
    final request = ++_locateRequest;
    _focusTimeout?.cancel();
    setState(() {
      _fetching = false;
      _readingFrom = null;
      _target = null;
      _highlight = false;
    });
    bool current() => mounted && request == _locateRequest;
    bool loaded() => data.peer(id).messages.any((m) => m.id == target);
    if (!loaded() && ctrl.hasEarlier(id)) {
      setState(() => _fetching = true);
      try {
        while (current() && !loaded() && ctrl.hasEarlier(id)) {
          final first = data.peer(id).messages.firstOrNull?.id;
          // History is sorted by server ID. Older pages cannot contain a
          // deleted message that falls inside the already loaded range.
          if (first != null && target > first) break;
          final ok = await ctrl.run('earlier/$id', () => ctrl.loadHistory(id, earlier: true));
          if (!ok || !current()) return;
          if (first == data.peer(id).messages.firstOrNull?.id) break;
        }
      } finally {
        if (current()) setState(() => _fetching = false);
      }
    }
    if (!mounted || request != _locateRequest) return;
    if (!loaded()) {
      context.toast('找不到原消息，可能已删除');
      if (initial) toEnd();
      return;
    }
    setState(() => _target = target);
    await WidgetsBinding.instance.endOfFrame;
    await _seek(target, request);
    if (!mounted || request != _locateRequest) return;
    final anchor = found.currentContext;
    if (anchor == null || !anchor.mounted) {
      setState(() => _target = null);
      context.toast('未能定位原消息');
      return;
    }
    final instant = initial || MediaQuery.disableAnimationsOf(context);
    await Scrollable.ensureVisible(
      anchor,
      alignment: .62,
      curve: Curves.easeOutCubic,
      duration: instant ? Duration.zero : const Duration(milliseconds: 260),
    );
    if (!current()) return;
    setState(() => _highlight = true);
    // A lazy row can scroll out of the tree before the animation ends.
    _focusTimeout = Timer(MessageFocus.duration, () {
      setState(() => _target = null);
    });
  }

  void _showOriginal(String? remoteId) {
    final target = int.tryParse(remoteId ?? '');
    if (target == null) {
      context.toast('原消息不可用');
      return;
    }
    unawaited(_locate(target));
  }

  Widget _message(Peer p, Message m, Message? original) {
    final c = context.c;
    final quoted = m.quoteId != null || m.quote != null;
    final media = m.stickerUrl != null || m.sticker != null || m.image != null;
    final bare = media && !quoted;
    final card = hasCardSurface(m);
    final outgoing = m.mine && !card;
    final corner = Radius.circular(p.group ? 5 : 9);
    final radius = bare
        ? BorderRadius.circular(12)
        : BorderRadius.circular(
            14,
          ).copyWith(topLeft: m.mine ? null : corner, topRight: m.mine ? corner : null);
    final body = MessageContent(
      message: m,
      workspace: data,
      playing: playing == m.id,
      progress: playing == m.id ? playProgress : null,
      foreground: outgoing ? Colors.white : c.ink,
    );
    return GestureDetector(
      key: ValueKey('bubble-${m.id}'),
      behavior: HitTestBehavior.opaque,
      onLongPress: () => menu(m),
      onTap: _interactive(m) ? () => openMessage(m) : null,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * (p.group ? .70 : .76),
        ),
        decoration: bare
            ? null
            : BoxDecoration(
                color: outgoing ? c.outgoing : c.bubble,
                borderRadius: radius,
                boxShadow: c.dark
                    ? null
                    : const [
                        BoxShadow(color: Color(0x09182333), offset: Offset(0, 1), blurRadius: 2),
                      ],
              ),
        padding: bare
            ? null
            : quoted
            ? const EdgeInsets.all(8)
            : m.card != null
            ? const EdgeInsets.fromLTRB(14, 14, 14, 9)
            : card
            ? const EdgeInsets.symmetric(horizontal: 13, vertical: 11)
            : const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
        child: quoted
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ReplyExcerpt(
                    peer: p,
                    workspace: data,
                    outgoing: outgoing,
                    original: original,
                    fallback: m.quote,
                    onLocate: () => _showOriginal(m.quoteId),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(media ? 0 : 6, 6, media ? 0 : 6, media ? 0 : 1),
                    child: body,
                  ),
                ],
              )
            : body,
      ),
    );
  }

  Widget _messageRow(Message m, Widget child) {
    final row = Padding(padding: edge, child: child);
    if (m.id != _target) return row;
    return MessageFocus(key: found, active: _highlight, outgoing: m.mine, child: row);
  }

  Widget bubble(Peer p, Message m, Message? previous, Message? original) {
    final author = p.group ? data.peer(m.mine ? 'me' : m.author ?? '') : null;
    final displayName = author == null ? '' : p.memberLabel(author);
    final c = context.c;
    final newTime =
        m.sentAt.isNotEmpty &&
        (previous == null || previous.day != m.day || previous.sentAt != m.sentAt);
    final sameSide = previous != null && m.mine == previous.mine;
    final spacing = newTime || previous == null
        ? 0.0
        : p.group || !sameSide
        ? 14.0
        : 8.0;
    return Column(
      key: ValueKey(m.id),
      children: [
        if (newTime)
          Padding(
            padding: EdgeInsets.only(top: previous == null ? 2 : 16, bottom: 14),
            child: label(m.sentAt, size: 12, color: c.muted),
          ),
        Padding(
          padding: EdgeInsets.only(top: spacing),
          child: _messageRow(
            m,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              textDirection: m.mine ? TextDirection.rtl : TextDirection.ltr,
              children: [
                if (author != null) ...[
                  Semantics(
                    container: true,
                    child: hit(
                      ExcludeSemantics(child: avatar(data, author, 35)),
                      author.id.isEmpty
                          ? null
                          : () => context.push(
                              author.id == 'me' ? '/profile' : '/person/${author.id}',
                            ),
                      hint: '查看$displayName的资料',
                    ),
                  ),
                  gap(9),
                ],
                Flexible(
                  child: Column(
                    crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                    children: [
                      if (author != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                          child: label(displayName, size: 12, color: c.muted),
                        ),
                      _message(p, m, original),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> attach(int index) async {
    if (_blocked()) return;
    if (index == 0) {
      final selected = await selectMedia(context, limit: 9, chat: true, confirm: '发送');
      for (final (i, item) in selected.indexed) {
        if (!_current) return;
        final sent = await send(item.asMessage());
        if (!sent) {
          if (mounted && i + 1 < selected.length) {
            context.toast('发送中断，另有 ${selected.length - i - 1} 项未发送');
          }
          break;
        }
      }
    } else if (index == 1 || index == 2) {
      try {
        final file = index == 1
            ? await pickFile()
            : await Navigator.of(context).push<DriveFile>(
                MaterialPageRoute(
                  builder: (_) => const Scaffold(body: SafeArea(child: Drive(picker: true))),
                ),
              );
        if (file != null && _current) {
          await send(
            Message(
              id: 0,
              text: '${index == 1 ? '[文件]' : '[云盘分享]'} ${file.name}',
              file: file,
              cloud: index == 2,
            ),
          );
        }
      } on Exception {
        if (mounted) context.toast('无法读取文件');
      }
    }
  }

  Widget tools(Workspace w) {
    final c = context.c;
    if (panel == _Panel.media) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
        child: Row(
          children: [
            for (final (i, key) in ['image', 'folder', 'drive', 'phone'].indexed)
              Expanded(
                child: hit(
                  Column(
                    children: [
                      CircleAvatar(
                        radius: 25,
                        backgroundColor: c.control,
                        child: glyph(key, color: c.sub, size: 25),
                      ),
                      gap(6),
                      label(['图片', '文件', '网盘', '通话'][i], size: 13),
                    ],
                  ),
                  () => i == 3 ? chooseCall(context, ref, id) : attach(i),
                ),
              ),
          ],
        ),
      );
    }
    if (panel != _Panel.emoji) return const SizedBox.shrink();
    final items = stickerTab == 1 ? List<int>.generate(w.stickers.length, (i) => i) : w.favorites;
    const emojis = [
      '😀',
      '😃',
      '😄',
      '😁',
      '😆',
      '😅',
      '😂',
      '🤣',
      '😊',
      '😉',
      '😍',
      '🤔',
      '😘',
      '😎',
      '😌',
      '😢',
      '😭',
      '😡',
      '😮',
      '👍',
      '👏',
      '🙌',
      '🙏',
      '💪',
      '👋',
      '🌹',
      '🎉',
      '☕',
      '🌄',
      '❤️',
      '✨',
      '🔥',
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: Row(
            children: [
              for (final (i, s) in ['表情', '林语小鸟', '收藏'].indexed)
                hit(
                  SizedBox.square(
                    dimension: UiSize.toolTarget,
                    child: Transform.translate(
                      // Selected backgrounds need a little more room than bare toolbar glyphs.
                      offset: Offset((1 - i) * UiSize.pairInset, 0),
                      child: Center(
                        child: Container(
                          key: ValueKey('sticker-tab-$i'),
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: i == stickerTab ? c.tint : null,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: i == 1
                              ? sticker(0, 24)
                              : glyph(
                                  i == 0 ? 'emotion' : 'Heart',
                                  size: 20,
                                  color: stickerTab == i ? c.link : c.muted,
                                ),
                        ),
                      ),
                    ),
                  ),
                  () => setState(() => stickerTab = i),
                  hint: s,
                ),
              const Spacer(),
              tool(
                context,
                'settings',
                '表情管理',
                () => context.push('/stickers'),
                size: 20,
                color: c.muted,
              ),
            ],
          ),
        ),
        line(context),
        Expanded(
          child: stickerTab == 0
              ? GridView.count(
                  crossAxisCount: 8,
                  children: [
                    for (final s in emojis)
                      hit(Center(child: label(s, size: 23)), () => insertText(s)),
                  ],
                )
              : items.isEmpty
              ? Center(
                  child: TextButton(
                    onPressed: () => context.push('/stickers'),
                    child: const Text('添加收藏'),
                  ),
                )
              : GridView.count(
                  key: ValueKey('stickers-$stickerTab'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  crossAxisCount: 5,
                  mainAxisExtent: ((MediaQuery.sizeOf(context).width - 16) / 5)
                      .clamp(62.0, 86.0)
                      .toDouble(),
                  children: [
                    for (final index in items)
                      hit(
                        Center(child: sticker(index, 48)),
                        () =>
                            send(Message(id: 0, text: '[表情] ${w.stickers[index]}', sticker: index)),
                        hint: w.stickers[index],
                        onLong: () {
                          ctrl.favorite(index);
                          context.toast(w.favorites.contains(index) ? '已取消收藏' : '已收藏');
                        },
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _timeline(Peer peer, Map<String, Message> byId, double height) {
    final messages = peer.messages;
    if (messages.length == 1 && messages.single.id == _previewId && !ctrl.hasHistory(id)) {
      return const SizedBox.expand();
    }
    // Offset zero is the latest message. Draw upward from it on the first
    // layout, even if row heights and the total scroll extent are unknown.
    const bottom = 28.0;
    final anchor = _readingFrom == null ? -1 : messages.lastIndexWhere((m) => m.id == _readingFrom);
    final end = anchor < 0 ? messages.length : anchor + 1;
    final newer = messages.length - end;
    Widget row(int i) {
      final m = messages[i];
      return bubble(peer, m, i == 0 ? null : messages[i - 1], byId[m.quoteId]);
    }

    return Align(
      alignment: Alignment.topCenter,
      child: CustomScrollView(
        controller: scroll,
        reverse: true,
        // Short conversations start at the top. While reading older messages,
        // let incoming rows grow below the old origin without moving it.
        shrinkWrap: newer == 0,
        center: newer == 0 ? null : _historyKey,
        // On a split timeline the bottom padding belongs to the newer
        // rows. Keep the previous last bubble at the same physical origin.
        anchor: newer == 0 || height <= bottom ? 0 : bottom / height,
        slivers: [
          if (newer > 0)
            SliverPadding(
              padding: const EdgeInsets.only(bottom: bottom),
              sliver: SliverList.builder(
                itemCount: newer,
                itemBuilder: (_, index) => row(end + index),
              ),
            ),
          SliverPadding(
            key: _historyKey,
            padding: EdgeInsets.only(top: 16, bottom: newer == 0 ? bottom : 0),
            sliver: SliverList(
              delegate: MessageRows(
                (_, index) {
                  if (index < end) return row(end - 1 - index);
                  return TextButton(
                    onPressed: () =>
                        ctrl.run('earlier/$id', () => ctrl.loadHistory(id, earlier: true)),
                    child: const Text('加载更早消息'),
                  );
                },
                childCount: end + (ctrl.hasEarlier(id) ? 1 : 0),
                onLayout: (first, last) {
                  _firstRow = first;
                  _lastRow = last;
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final p = w.peer(id);
    ref.listen(workspaceProvider.select((w) => w.peer(id).removed), (_, removed) {
      if (!removed) return;
      _locateRequest++;
      _focusTimeout?.cancel();
      focus.unfocus();
      panel = null;
      replyingTo = null;
      _pendingReply = null;
      _pickedMentions.clear();
      if (playing != null) unawaited(stopPlayback());
    });
    if (p.removed) {
      return screen(
        context,
        p.group ? '群聊' : '聊天',
        Center(child: empty(context, p.group ? '你已不在该群聊中' : '此会话已不可用', art: EmptyArt.message)),
      );
    }
    // History search can open a second route for the same conversation.
    // Preserve local composing ranges unless another editor changed the text.
    ref.listen(workspaceProvider.select((w) => w.peer(id).draft), (_, draft) {
      if (draft == input.text) return;
      // A late receipt can clear the sent text without a manual retry.
      // Only release the quote belonging to that draft, never a new reply.
      if (draft.isEmpty && _pendingReply != null && ctrl.pendingFor(id) == null) {
        if (identical(replyingTo, _pendingReply)) replyingTo = null;
        _pendingReply = null;
      }
      _pickedMentions.clear();
      input.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    });
    ref.listen(workspaceProvider.select((w) => w.peer(id).messages.lastOrNull?.id), (old, next) {
      if (old == null || next == null || next <= old || !scroll.hasClients) return;
      final distance = scroll.position.extentBefore;
      if (distance <= 1 || (_target == null && !_fetching && distance < 100)) {
        toEnd();
      } else {
        _readingFrom ??= old;
      }
    });
    final byId = {
      for (final m in p.messages)
        if (m.remoteId != null) m.remoteId!: m,
    };
    final calls = ref.watch(callsProvider);
    final c = context.c;
    return PopScope(
      canPop: panel == null,
      onPopInvokedWithResult: (ok, _) {
        if (!ok) setState(() => panel = null);
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    tool(context, 'left-arrow', '返回', () {
                      if (panel != null) {
                        setState(() => panel = null);
                      } else {
                        context.pop();
                      }
                    }),
                    Expanded(
                      child: hit(
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(
                            children: [
                              avatar(w, p, 36),
                              gap(8),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    label(p.label, weight: bold),
                                    if (p.group)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: label(
                                          '${p.members!.length} 位成员',
                                          size: 12,
                                          color: c.muted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        () => context.push('/person/$id'),
                      ),
                    ),
                    // Tighten the visual rhythm without shrinking the hit regions.
                    tool(
                      context,
                      'phone',
                      '通话',
                      () => chooseCall(context, ref, id),
                      inset: UiSize.trioInset,
                    ),
                    tool(context, 'record', '聊天记录', () => context.push('/history/$id')),
                    tool(
                      context,
                      'more',
                      '更多',
                      () => context.push('/person/$id'),
                      inset: -UiSize.trioInset,
                    ),
                  ],
                ),
              ),
              line(context),
              if (ctrl.pendingFor(id) case final pending?)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
                  child: Row(
                    children: [
                      Expanded(child: label('待确认  ${pending.text}', size: 13, color: c.sub)),
                      inlineAction(context, '放弃', _sending ? null : _discard, muted: true),
                      inlineAction(
                        context,
                        '重试',
                        _sending
                            ? null
                            : () => send(Message(id: 0, text: pending.text), retry: true),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    focus.unfocus();
                    setState(() => panel = null);
                  },
                  behavior: HitTestBehavior.opaque,
                  child: ColoredBox(
                    color: c.chat,
                    child: LayoutBuilder(builder: (_, box) => _timeline(p, byId, box.maxHeight)),
                  ),
                ),
              ),
              if (_fetching) const LinearProgressIndicator(minHeight: 1) else line(context),
              if (replyingTo case final message?)
                ReplyExcerpt(
                  key: const ValueKey('reply-draft'),
                  peer: p,
                  workspace: w,
                  original: message,
                  onLocate: () => _showOriginal(message.remoteId),
                  onCancel: () => setState(() => replyingTo = null),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    tool(
                      context,
                      panel == _Panel.record ? 'keyboard' : 'microphone',
                      panel == _Panel.record ? '键盘' : '语音',
                      () => showPanel(_Panel.record),
                      color: c.sub,
                    ),
                    Expanded(
                      child: panel == _Panel.record
                          ? ListenableBuilder(
                              listenable: calls,
                              builder: (_, _) => HoldToTalk(
                                enabled:
                                    calls.active == null &&
                                    !_sending &&
                                    ctrl.pendingFor(id) == null,
                                onStart: stopPlayback,
                                onSend: (path, seconds) => send(
                                  Message(id: 0, text: '[语音]', voice: seconds, voicePath: path),
                                ),
                              ),
                            )
                          : TextField(
                              controller: input,
                              focusNode: focus,
                              minLines: 1,
                              maxLines: 4,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.send,
                              onEditingComplete: input.clearComposing,
                              onSubmitted: (_) => submit(),
                              onChanged: (s) {
                                ctrl.draft(id, s);
                                setState(() {});
                                if (s.endsWith('@') && p.group) unawaited(pickMention(p, w));
                              },
                              style: style(16),
                              decoration: InputDecoration(
                                hintText: '输入消息',
                                hintStyle: c.dark ? TextStyle(color: c.muted) : null,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderSide: BorderSide.none,
                                  borderRadius: BorderRadius.circular(UiSize.composerRadius),
                                ),
                                filled: true,
                                fillColor: c.control,
                              ),
                            ),
                    ),
                    tool(
                      context,
                      panel == _Panel.emoji ? 'keyboard' : 'emotion',
                      panel == _Panel.emoji ? '键盘' : '表情',
                      () => showPanel(_Panel.emoji),
                      inset: UiSize.pairInset,
                      color: c.sub,
                    ),
                    if (input.text.trim().isNotEmpty && panel != _Panel.record)
                      sendButton(
                        context,
                        _sending ? null : submit,
                        hint: _sending ? '发送中' : '发送',
                        inset: -UiSize.pairInset,
                      )
                    else
                      tool(
                        context,
                        'create',
                        '更多功能',
                        () => showPanel(_Panel.media),
                        inset: -UiSize.pairInset,
                        color: c.sub,
                      ),
                  ],
                ),
              ),
              ChatInputDock(
                keyboardRequested: focus.hasFocus,
                panel: panel == _Panel.emoji || panel == _Panel.media ? tools(w) : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
