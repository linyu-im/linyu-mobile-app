import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/album/album_sheet.dart';
import 'package:linyu/features/moments/avatar_cover.dart';
import 'package:linyu/features/moments/likers.dart';
import 'package:linyu/features/moments/photo_viewer.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/page_motion.dart';
import 'package:linyu/ui/people.dart';

class Feed extends ConsumerStatefulWidget {
  const Feed({super.key, this.owner});
  final String? owner;
  @override
  ConsumerState<Feed> createState() => _FeedState();
}

class _FeedState extends ConsumerState<Feed> {
  int tab = 0;
  @override
  void initState() {
    super.initState();
    final owner = widget.owner;
    if (owner == null) return;
    void refresh() => ref.read(workspaceProvider.notifier).loadTimeline(owner);
    // Profile pages already fetch this timeline for the thumbnail. Show that
    // snapshot during the slide, but don't delay a cold entry from a deep link.
    if (ref.read(workspaceProvider).timelines.containsKey(owner)) {
      afterPageEntrance(context, refresh);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final owner = widget.owner ?? (tab == 1 ? 'me' : null);
    final p = w.peer(owner ?? 'me');
    final ctrl = ref.read(workspaceProvider.notifier);
    final ids = owner == null ? w.feedIds : w.timelines[owner] ?? <int>[];
    final indexed = {for (final post in w.posts) post.id: post};
    final posts = [for (final key in ids) ?indexed[key]];
    void publish() => context.push('/compose');
    void switchTab(int index) {
      if (tab == index) return;
      setState(() => tab = index);
      ctrl.loadTimeline(index == 1 ? 'me' : null);
    }

    final personal = owner != null;
    final self = owner == 'me';
    final coverHeight =
        MediaQuery.paddingOf(context).top +
        210 +
        (MediaQuery.textScalerOf(context).scale(22) - 22).clamp(0.0, 80.0) * 2.8;
    final compose = tool(context, 'Camera', '发布过往', publish, color: personal ? Colors.white : null);
    final header = widget.owner == null
        ? mainHead(
            context,
            ['过往', '我的'],
            selected: tab,
            onSelect: switchTab,
            actions: [compose],
            inverse: personal,
          )
        : SizedBox(
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: tool(
                    context,
                    'left-arrow',
                    '返回',
                    () => context.pop(),
                    color: Colors.white,
                  ),
                ),
                label(
                  self ? '我的过往' : '个人过往',
                  size: UiSize.title,
                  weight: bold,
                  color: Colors.white,
                ),
                if (self) Align(alignment: Alignment.centerRight, child: compose),
              ],
            ),
          );
    final more = ctrl.canLoadMore(owner);
    final list = RefreshIndicator(
      onRefresh: () async {
        await ctrl.loadTimeline(owner);
      },
      child: CustomScrollView(
        key: PageStorageKey(owner ?? 'feed'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (personal)
            SliverToBoxAdapter(
              child: hit(
                _Identity(peer: p, workspace: w, self: self, coverHeight: coverHeight),
                p.cover.isEmpty ? null : () => preview(context, art(p.cover, fit: BoxFit.contain)),
                hint: p.cover.isEmpty ? null : '查看背景原图',
              ),
            ),
          // Paint the curved edge and body together to avoid fractional-pixel seams.
          DecoratedSliver(
            decoration: BoxDecoration(
              color: context.c.bg,
              borderRadius: personal ? const BorderRadius.vertical(top: Radius.circular(18)) : null,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverList.builder(
                  itemCount: posts.length,
                  itemBuilder: (ctx, i) => Material(
                    type: MaterialType.transparency,
                    child: Column(
                      children: [
                        if (i > 0) line(ctx, start: personal ? 20 : 16, end: personal ? 20 : 16),
                        PostBody(posts[i], personal: personal),
                      ],
                    ),
                  ),
                ),
                if (more)
                  SliverToBoxAdapter(
                    child: Material(
                      color: context.c.bg,
                      child: TextButton(
                        onPressed: () => ctrl.loadTimeline(owner, more: true),
                        child: const Text('加载更多'),
                      ),
                    ),
                  ),
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: posts.isNotEmpty || more
                      ? const SizedBox.shrink()
                      : Center(
                          child: empty(
                            context,
                            self
                                ? '还没有发布过往'
                                : personal
                                ? '还没有可见的过往'
                                : '还没有新过往',
                            art: EmptyArt.moment,
                            description: self
                                ? '记录此刻的心情，或分享一张照片'
                                : personal
                                ? null
                                : '你和好友分享的生活会出现在这里',
                            actionLabel: '发布过往',
                            onAction: personal && !self ? null : publish,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!personal) {
      return SafeArea(
        bottom: false,
        child: Column(
          children: [
            header,
            Expanded(child: list),
          ],
        ),
      );
    }
    final cover = AvatarCover(url: p.avatarUrl, fallback: avatarColor(p));
    final surface = AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Material(
        color: context.c.bg,
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: coverHeight,
              child: p.cover.isEmpty
                  ? cover
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          p.cover,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => cover,
                          frameBuilder: (_, child, frame, _) => frame == null ? cover : child,
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x850c1422), Color(0x990c1422)],
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            SafeArea(
              bottom: widget.owner != null,
              child: Column(
                children: [
                  header,
                  Expanded(child: list),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return widget.owner == null ? surface : Scaffold(body: surface);
  }
}

class _Identity extends ConsumerStatefulWidget {
  const _Identity({
    required this.peer,
    required this.workspace,
    required this.self,
    required this.coverHeight,
  });
  final Peer peer;
  final Workspace workspace;
  final bool self;
  final double coverHeight;

  @override
  ConsumerState<_Identity> createState() => _IdentityState();
}

class _IdentityState extends ConsumerState<_Identity> {
  bool saving = false;

  Future<void> _background() async {
    if (!widget.self || saving) return;
    final original = widget.peer.cover;
    final action = await choose(context, '过往背景', [
      option('image', '从相册选择'),
      if (original.isNotEmpty) option('ArrowsOutSimple', '查看当前背景'),
    ]);
    if (!mounted || action == null) return;
    if (action == '查看当前背景') {
      preview(context, art(original, fit: BoxFit.contain));
      return;
    }
    final path = await choosePhoto(context, background: true);
    if (!mounted || path == null) return;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.c.raised,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            children: [
              label('背景预览', size: 17, weight: bold),
              gap(18),
              AspectRatio(
                aspectRatio: MediaQuery.sizeOf(ctx).width / widget.coverHeight,
                child: art(path, radius: 14),
              ),
              gap(20),
              Row(
                children: [
                  Expanded(
                    child: pill(ctx, '取消', () => Navigator.pop(ctx, false), tone: PillTone.neutral),
                  ),
                  gap(12),
                  Expanded(flex: 2, child: pill(ctx, '设为过往背景', () => Navigator.pop(ctx, true))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || !widget.self || accepted != true) return;
    setState(() => saving = true);
    final saved = await ref.read(workspaceProvider.notifier).changePicture(path, cover: true);
    if (!mounted) return;
    setState(() => saving = false);
    if (saved) context.toast('过往背景已更新');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.peer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 18, 34),
      child: Row(
        children: [
          hit(
            Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white70),
              child: avatar(widget.workspace, p, UiSize.profileAvatar),
            ),
            () => preview(context, avatar(widget.workspace, p, 270)),
            hint: '查看头像',
          ),
          gap(14),
          Expanded(
            child: label(p.label, color: Colors.white, size: 20, weight: bold, lines: 2),
          ),
          if (widget.self) ...[
            gap(10),
            TextButton.icon(
              onPressed: saving ? null : _background,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: .15),
                side: const BorderSide(color: Colors.white24),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 34),
                shape: const StadiumBorder(),
              ),
              icon: saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : glyph('image', size: 17, color: Colors.white),
              label: label(
                saving
                    ? '上传中'
                    : p.cover.isEmpty
                    ? '设置背景'
                    : '更换背景',
                size: 13,
                color: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _JournalDate extends StatelessWidget {
  const _JournalDate(this.value, {required this.vertical});
  final String value;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final date = RegExp(r'^(\d{2})-(\d{2})$').firstMatch(value);
    final today = RegExp(r'^\d{2}:\d{2}$').hasMatch(value);
    final day = date != null
        ? date[2]!
        : today
        ? '今天'
        : value;
    final caption = date != null
        ? '${int.parse(date[1]!)}月'
        : today
        ? value
        : '';
    if (!vertical) {
      return Row(
        children: [
          Flexible(child: label(date == null ? day : '$caption$day日', size: 17, weight: bold)),
          if (today) ...[gap(8), label(caption, size: 13, color: context.c.muted)],
        ],
      );
    }
    return SizedBox(
      width: 48,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label(day, size: date == null ? 18 : 23, height: 1.24, weight: bold),
          if (caption.isNotEmpty) ...[gap(5), label(caption, size: 13, color: context.c.muted)],
        ],
      ),
    );
  }
}

class PostBody extends ConsumerWidget {
  const PostBody(this.post, {super.key, this.personal = false, this.detail = false, this.comment});
  final Moment post;
  final bool personal, detail;
  final VoidCallback? comment;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(workspaceProvider);
    final c = context.c;
    final author = w.peer(post.who);
    final inline = !personal && !detail;
    final mine = author.id == 'me';
    final ctrl = ref.read(workspaceProvider.notifier);
    final portrait = hit(
      avatar(w, author, 39),
      () => context.push(mine ? '/profile' : '/person/${author.id}'),
      hint: '查看${author.label}的资料',
    );
    final time = post.time + (mine && post.audience != '公开' ? '  ·  ${post.audience}' : '');
    void open() {
      if (!detail) context.push('/post/${post.id}');
    }

    final sideDate =
        personal &&
        MediaQuery.sizeOf(context).width >= 360 &&
        MediaQuery.textScalerOf(context).scale(16) <= 18;
    final previewCount = personal ? 2 : 3;
    Future<void> actions() async {
      final op = await choose(context, '我的过往', [option('trash', '删除过往', danger: true)]);
      if (context.mounted &&
          op == '删除过往' &&
          await confirm(context, '删除这条过往？', ok: '删除', danger: true) &&
          context.mounted) {
        if (!await ctrl.deletePost(post.id) || !context.mounted) return;
        if (detail) context.pop();
      }
    }

    final manage = hit(
      SizedBox(
        width: 44,
        height: 44,
        child: Align(
          alignment: Alignment.centerRight,
          child: toolGlyph('more', color: c.ink),
        ),
      ),
      actions,
      hint: '管理过往',
    );
    Widget actionRow(String icon, String text, VoidCallback tap, {bool liked = false}) => hit(
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            glyph(icon, color: liked ? c.liked : c.muted),
            gap(6),
            label(text, color: liked ? c.liked : c.muted, size: 14),
          ],
        ),
      ),
      tap,
    );
    return Column(
      children: [
        hit(
          Padding(
            padding: personal
                ? const EdgeInsets.fromLTRB(20, 24, 20, 16)
                : const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sideDate) ...[_JournalDate(post.time, vertical: true), gap(14)],
                if (inline) ...[portrait, gap(10)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (personal) ...[
                        if (!sideDate) ...[_JournalDate(post.time, vertical: false), gap(12)],
                        if (mine && post.audience != '公开') ...[
                          label(post.audience, size: 12, color: c.muted),
                          gap(6),
                        ],
                      ] else if (detail)
                        Row(
                          children: [
                            portrait,
                            gap(10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  label(author.label, weight: bold, color: c.byline),
                                  gap(3),
                                  label(time, size: 12, color: c.muted),
                                ],
                              ),
                            ),
                            if (mine) manage,
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: label(author.label, weight: bold, color: c.byline),
                            ),
                            if (time.isNotEmpty) ...[
                              gap(8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: MediaQuery.sizeOf(context).width * .32,
                                ),
                                child: label(time, size: 12, color: c.muted),
                              ),
                            ],
                          ],
                        ),
                      if (post.text.isNotEmpty) ...[
                        if (!personal) gap(detail ? 12 : 4),
                        label(post.text, lines: null, weight: medium, height: 1.46),
                      ],
                      if (post.photos.isNotEmpty) ...[
                        if (post.text.isNotEmpty || !personal) gap(personal ? 12 : 10),
                        _MomentPhotos(paths: post.photos, detail: detail),
                      ],
                      Row(
                        children: [
                          actionRow(
                            post.liked ? 'Heart-fill' : 'Heart',
                            post.count == 0 ? '赞' : '${post.count}',
                            () => ctrl.like(post.id),
                            liked: post.liked,
                          ),
                          gap(18),
                          actionRow(
                            'comment',
                            post.comments.isEmpty ? '评论' : '${post.comments.length}',
                            comment ?? () => context.push('/post/${post.id}', extra: true),
                          ),
                          if (!detail && mine) ...[const Spacer(), manage],
                        ],
                      ),
                      if (detail && post.likerIds.isNotEmpty) MomentLikers(post, w),
                      if (!detail && post.comments.isNotEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 7),
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          decoration: BoxDecoration(
                            color: c.inset,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (index, r)
                                  in post.comments.take(previewCount).indexed) ...[
                                if (index > 0) gap(5),
                                Text.rich(
                                  TextSpan(
                                    style: style(14, color: c.sub, weight: medium, height: 1.46),
                                    children: [
                                      TextSpan(
                                        text: w.peer(r.who).label,
                                        style: TextStyle(color: c.byline),
                                      ),
                                      if (r.replyTo case final target?) ...[
                                        TextSpan(
                                          text: ' 回复 ',
                                          style: TextStyle(color: c.muted),
                                        ),
                                        TextSpan(
                                          text: w.peer(target).label,
                                          style: TextStyle(color: c.byline),
                                        ),
                                      ],
                                      TextSpan(text: '：${r.text}'),
                                    ],
                                  ),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                              if (post.comments.length > previewCount) ...[
                                gap(7),
                                label('查看全部 ${post.comments.length} 条评论', size: 13, color: c.link),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          detail ? null : open,
        ),
        if (detail) line(context, start: 16, end: 16),
      ],
    );
  }
}

class PostDetail extends ConsumerStatefulWidget {
  const PostDetail(this.id, {super.key, this.focus = false});
  final int id;
  final bool focus;
  @override
  ConsumerState<PostDetail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<PostDetail> {
  final input = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  Reply? reply;

  @override
  void initState() {
    super.initState();
    final post = ref.read(workspaceProvider).posts.where((p) => p.id == widget.id).firstOrNull;
    // Older caches stored only a count. Fetch the names without blocking entry.
    if (post != null && post.count > post.likerIds.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(workspaceProvider.notifier).refreshMoment(widget.id);
      });
    }
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final m = w.posts.where((p) => p.id == widget.id).firstOrNull;
    if (m == null) {
      return screen(
        context,
        '过往详情',
        Center(
          child: SingleChildScrollView(child: empty(context, '过往已删除', art: EmptyArt.moment)),
        ),
        plain: true,
      );
    }
    final ctrl = ref.read(workspaceProvider.notifier);
    final c = context.c;
    Future<void> send() async {
      final text = input.text;
      final target = reply?.id;
      if (text.trim().isEmpty) return;
      if (!await ctrl.comment(m.id, text, target) || !mounted) return;
      // A slow response belongs to the submitted draft, not the next one.
      if (input.text != text || reply?.id != target) return;
      input.clear();
      focus.unfocus();
      setState(() => reply = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });
    }

    return screen(
      context,
      '过往详情',
      Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await ctrl.refreshMoment(m.id);
              },
              child: contentList(
                physics: const AlwaysScrollableScrollPhysics(),
                controller: scroll,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                emptyState: m.comments.isEmpty ? empty(context, '还没有评论') : null,
                children: [
                  PostBody(m, detail: true, comment: () => focus.requestFocus()),
                  Padding(
                    padding: edge.add(const EdgeInsets.symmetric(vertical: 15)),
                    child: label('评论 ${m.comments.length}', weight: bold),
                  ),
                  for (final r in m.comments)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          avatar(w, w.peer(r.who), 36),
                          gap(12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                label(w.peer(r.who).label, size: 14, weight: bold, color: c.byline),
                                gap(4),
                                Text.rich(
                                  TextSpan(
                                    style: style(15, color: c.ink, weight: medium, height: 1.46),
                                    children: [
                                      if (r.replyTo case final target?) ...[
                                        TextSpan(
                                          text: '回复 ',
                                          style: TextStyle(color: c.muted),
                                        ),
                                        TextSpan(
                                          text: w.peer(target).label,
                                          style: TextStyle(color: c.byline),
                                        ),
                                        const TextSpan(text: '：'),
                                      ],
                                      TextSpan(text: r.text),
                                    ],
                                  ),
                                ),
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minWidth: MediaQuery.textScalerOf(context).scale(42),
                                      ),
                                      child: label(r.time, size: 12, color: c.muted),
                                    ),
                                    TextFieldTapRegion(
                                      child: inlineAction(context, '回复', () {
                                        setState(() => reply = r);
                                        focus.requestFocus();
                                      }),
                                    ),
                                    if (r.who == 'me')
                                      inlineAction(context, '删除', () async {
                                        if (!await confirm(
                                              context,
                                              '删除评论？',
                                              ok: '删除',
                                              danger: true,
                                            ) ||
                                            !mounted) {
                                          return;
                                        }
                                        if (await ctrl.removeComment(m, r) &&
                                            mounted &&
                                            reply?.id == r.id) {
                                          setState(() => reply = null);
                                        }
                                      }, muted: true),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          line(context),
          if (reply case final target?)
            Padding(
              padding: const EdgeInsets.only(left: 18, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: label(
                      '回复 ${w.peer(target.who).label}：${target.text}',
                      size: 13,
                      color: c.muted,
                    ),
                  ),
                  TextFieldTapRegion(
                    child: tool(
                      context,
                      'close',
                      '取消回复',
                      () => setState(() => reply = null),
                      size: 17,
                      color: c.muted,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, reply == null ? 10 : 0, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    focusNode: focus,
                    onTapOutside: (_) => focus.unfocus(),
                    autofocus: widget.focus,
                    controller: input,
                    style: style(UiSize.body),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => send(),
                    decoration: InputDecoration(
                      hintText: reply == null ? '写下你的评论…' : '写下你的回复…',
                      filled: true,
                      fillColor: c.control,
                      border: OutlineInputBorder(
                        borderSide: BorderSide.none,
                        borderRadius: BorderRadius.circular(UiSize.composerRadius),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                gap(4),
                sendButton(context, input.text.trim().isEmpty ? null : send, hint: '发送评论'),
              ],
            ),
          ),
        ],
      ),
      plain: true,
    );
  }
}

Future<String?> choosePhoto(BuildContext context, {bool background = false}) async {
  try {
    final photo = (await selectMedia(context, limit: 1)).firstOrNull;
    if (background && photo != null && await File(photo.path).length() > 10 * 1024 * 1024) {
      if (context.mounted) context.toast('请选择 10 MB 以内的图片');
      return null;
    }
    return photo?.path;
  } on Exception {
    if (context.mounted) context.toast('无法打开图片，请检查相册权限');
    return null;
  }
}

class _MomentPhotos extends StatelessWidget {
  const _MomentPhotos({required this.paths, required this.detail});

  final List<String> paths;
  final bool detail;

  @override
  Widget build(BuildContext context) {
    Widget photo(int index, Widget child) => hit(
      child,
      () => showMomentPhotos(context, paths, index),
      hint: paths.length == 1 ? '查看原图' : '查看第 ${index + 1} 张原图',
    );

    if (paths.length == 1) {
      return photo(
        0,
        AspectRatio(
          aspectRatio: detail ? 1.5 : 1.58,
          child: Stack(
            fit: StackFit.expand,
            children: [
              art(paths.first, radius: 10),
              if (detail)
                Positioned(
                  bottom: 10,
                  right: 10,
                  child: CircleAvatar(
                    radius: 15,
                    backgroundColor: Colors.black26,
                    child: glyph('ArrowsOutSimple', size: 17, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, bounds) {
        const spacing = 6.0;
        // Keep the last row full, with wider crops first for 5, 7 and 8 photos.
        final rows = (paths.length + 2) ~/ 3;
        final pairs = rows * 3 - paths.length;
        final columns = rows == pairs ? 2 : 3;
        final height = (bounds.maxWidth - (columns - 1) * spacing) / columns;
        Widget thumbnail(int i) =>
            Expanded(child: photo(i, art(paths[i], radius: 8, decodeLimit: 768)));
        var index = 0;
        return Column(
          spacing: spacing,
          children: [
            for (var row = 0; row < rows; row++)
              SizedBox(
                height: height,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: spacing,
                  children: [
                    for (var col = 0; col < (row < pairs ? 2 : 3); col++) thumbnail(index++),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
