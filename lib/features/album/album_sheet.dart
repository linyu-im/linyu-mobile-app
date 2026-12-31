import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/features/album/album_preview.dart';
import 'package:linyu/platform/album.dart';
import 'package:linyu/ui/components.dart';
import 'package:photo_manager/photo_manager.dart';

Future<List<PickedMedia>> selectMedia(
  BuildContext context, {
  required int limit,
  bool chat = false,
  String confirm = '完成',
}) async {
  if (limit < 1) return const [];
  FocusScope.of(context).unfocus();
  return await showModalBottomSheet<List<PickedMedia>>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: context.c.scrim,
        builder: (_) => AlbumSheet(limit: limit, chat: chat, confirm: confirm),
      ) ??
      const [];
}

class AlbumSheet extends ConsumerStatefulWidget {
  const AlbumSheet({super.key, required this.limit, required this.chat, required this.confirm});
  final int limit;
  final bool chat;
  final String confirm;
  @override
  ConsumerState<AlbumSheet> createState() => _AlbumSheetState();
}

class _AlbumSheetState extends ConsumerState<AlbumSheet> {
  static const pageSize = 60;
  late final source = ref.read(albumProvider);
  late final type = widget.chat ? RequestType.common : RequestType.image;
  final scroll = ScrollController();
  final items = <AssetEntity>[];
  final ids = <String>{};
  final matches = <AssetEntity>[];
  final chosen = <AssetEntity>[];
  List<AssetPathEntity> albums = [];
  AssetPathEntity? album;
  PermissionState? access;
  late final AppLifecycleListener lifecycle;
  bool loading = false, more = false, busy = false, full = false, original = false;
  bool watchingSettings = false, folders = false, searching = false;
  String query = '', error = '', warning = '';
  int page = 0, revision = 0;
  Timer? timer, searchTimer;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (watchingSettings) {
          watchingSettings = false;
          unawaited(open(request: false));
        }
      },
    );
    scroll.addListener(() {
      if (scroll.position.extentAfter < 420 && more && !loading && error.isEmpty) {
        unawaited(fetch());
      }
    });
    unawaited(open(request: true));
  }

  @override
  void dispose() {
    timer?.cancel();
    searchTimer?.cancel();
    lifecycle.dispose();
    scroll.dispose();
    super.dispose();
  }

  void warn(String value) {
    timer?.cancel();
    setState(() => warning = value);
    timer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => warning = '');
    });
  }

  Future<void> open({required bool request}) async {
    final version = ++revision;
    final previous = chosen.toList();
    final lastAlbum = album?.id;
    setState(() {
      loading = true;
      error = '';
      items.clear();
      ids.clear();
      matches.clear();
      albums = [];
      album = null;
      more = false;
      chosen.clear();
    });
    try {
      final permission = await source.access(type, request: request);
      if (!mounted || revision != version) return;
      access = permission;
      if (!permission.hasAccess) {
        setState(() => loading = false);
        return;
      }
      final paths = await source.albums(type);
      final retained = <AssetEntity>[];
      for (final item in previous) {
        if (await source.available(item)) retained.add(item);
      }
      if (!mounted || revision != version) return;
      chosen.addAll(retained);
      albums = paths;
      await changeAlbum(
        paths.where((p) => p.id == lastAlbum).firstOrNull ??
            paths.where((p) => p.isAll).firstOrNull ??
            paths.firstOrNull,
      );
    } on Object {
      if (mounted && revision == version) {
        setState(() {
          loading = false;
          error = '无法读取相册';
        });
      }
    }
  }

  Future<void> changeAlbum(AssetPathEntity? next) async {
    revision++;
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      folders = false;
      album = next;
      items.clear();
      ids.clear();
      matches.clear();
      page = 0;
      error = '';
      loading = false;
      more = next != null;
    });
    if (next != null) await fetch();
  }

  bool matchesQuery(AssetEntity a) =>
      (a.title ?? '').toLowerCase().contains(query) ||
      a.createDateTime.toIso8601String().substring(0, 10).contains(query);

  void filter(String value) {
    searchTimer?.cancel();
    setState(() {
      query = value.trim().toLowerCase();
      matches.clear();
      if (query.isNotEmpty) matches.addAll(items.where(matchesQuery));
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    if (query.isNotEmpty) {
      searchTimer = Timer(const Duration(milliseconds: 250), searchMore);
    }
  }

  // Scan metadata one page at a time until the first screen is filled.
  // Further matches are fetched as the user scrolls.
  void searchMore() {
    if (query.isNotEmpty && matches.length < 28 && more && !loading && error.isEmpty) {
      unawaited(fetch());
    }
  }

  Future<void> fetch() async {
    if (loading || !more || album == null) return;
    final version = revision;
    setState(() => loading = true);
    try {
      final batch = await source.page(album!, page, pageSize);
      if (!mounted || revision != version) return;
      final added = batch.where((a) => ids.add(a.id)).toList();
      items.addAll(added);
      if (query.isNotEmpty) matches.addAll(added.where(matchesQuery));
      more = batch.length == pageSize && added.isNotEmpty;
      page++;
      error = '';
    } on Object {
      if (mounted && revision == version) error = '相册加载失败';
    } finally {
      if (mounted && revision == version) {
        setState(() => loading = false);
        if (searchTimer?.isActive != true) searchMore();
      }
    }
  }

  bool toggle(AssetEntity asset) {
    final index = chosen.indexWhere((item) => item.id == asset.id);
    if (index < 0 && chosen.length >= widget.limit && widget.limit > 1) {
      warn('最多选择 ${widget.limit} 项');
      return false;
    }
    setState(() {
      if (index >= 0) {
        chosen.removeAt(index);
      } else {
        if (widget.limit == 1) chosen.clear();
        chosen.add(asset);
      }
    });
    return true;
  }

  Future<void> submit() async {
    if (busy || chosen.isEmpty) return;
    setState(() {
      busy = true;
      warning = '';
    });
    try {
      final result = <PickedMedia>[];
      for (final item in chosen) {
        result.add(await source.export(item, original || !widget.chat));
        if (!mounted) return;
      }
      setState(() => busy = false);
      Navigator.pop(context, result);
    } on Object {
      if (!mounted) return;
      setState(() => busy = false);
      warn('部分内容无法读取，请检查权限或重新选择');
    }
  }

  Future<void> preview(List<AssetEntity> entries, int index) async {
    final send = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AlbumPreview(
          source: source,
          entries: List.of(entries),
          initial: index,
          chosen: chosen,
          toggle: toggle,
          confirm: widget.confirm,
          limit: widget.limit,
        ),
      ),
    );
    if (!mounted) return;
    if (send == true) await submit();
  }

  Widget header() {
    final title = album == null || album!.isAll ? '最近项目' : album!.name;
    final c = context.c;
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 4),
          SizedBox.square(
            dimension: UiSize.toolTarget,
            child: IconButton(
              onPressed: () {
                if (folders || searching) {
                  if (searching) filter('');
                  setState(() {
                    folders = false;
                    searching = false;
                  });
                } else {
                  Navigator.pop(context);
                }
              },
              icon: glyph(folders || searching ? 'left-arrow' : 'close', size: 20, color: c.ink),
              tooltip: '关闭',
            ),
          ),
          if (searching)
            Expanded(
              child: TextField(
                autofocus: true,
                onChanged: filter,
                decoration: const InputDecoration(hintText: '搜索文件名或日期', border: InputBorder.none),
              ),
            )
          else ...[
            const SizedBox(width: UiSize.toolTarget),
            Expanded(
              child: hit(
                SizedBox(
                  height: 46,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(child: label(folders ? '选择相册' : title, weight: bold, size: 16)),
                      gap(3),
                      RotatedBox(
                        quarterTurns: folders ? 2 : 0,
                        child: glyph('CaretDown', size: 14, color: c.muted),
                      ),
                    ],
                  ),
                ),
                () => setState(() => folders = !folders),
                hint: '切换相册',
              ),
            ),
            SizedBox(
              width: UiSize.toolTarget,
              child: folders
                  ? null
                  : IconButton(
                      onPressed: () => setState(() => searching = true),
                      icon: glyph('search', size: 18, color: c.ink),
                      tooltip: '搜索照片',
                    ),
            ),
          ],
          SizedBox(
            width: UiSize.toolTarget,
            child: IconButton(
              onPressed: () => setState(() => full = !full),
              icon: glyph(full ? 'collapse' : 'ArrowsOutSimple', size: 21, color: c.ink),
              tooltip: full ? '收起相册' : '展开相册',
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget grid() {
    final c = context.c;
    if (loading && items.isEmpty) return const Center(child: CircularProgressIndicator.adaptive());
    if (access != null && !access!.hasAccess) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            glyph('image', size: 36, color: c.icon),
            gap(12),
            label('允许访问相册后即可选择', color: c.muted),
            TextButton(
              onPressed: () async {
                watchingSettings = true;
                await PhotoManager.openSetting();
              },
              child: const Text('前往设置'),
            ),
          ],
        ),
      );
    }
    if (folders) {
      return ListView.builder(
        itemCount: albums.length,
        itemBuilder: (_, i) {
          final path = albums[i];
          return ListTile(
            title: label(path.isAll ? '最近项目' : path.name),
            leading: glyph('image', color: c.icon),
            trailing: album?.id == path.id ? glyph('check', color: c.accent) : null,
            onTap: () => changeAlbum(path),
          );
        },
      );
    }
    final visible = query.isEmpty ? items : matches;
    if (visible.isEmpty && !more && error.isEmpty) {
      return Center(child: label(query.isEmpty ? '相册里还没有可选内容' : '没有找到相关内容', color: c.muted));
    }
    return CustomScrollView(
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: visible.length,
          itemBuilder: (_, i) {
            final asset = visible[i];
            final n = chosen.indexWhere((a) => a.id == asset.id) + 1;
            final seconds = asset.duration;
            return Stack(
              fit: StackFit.expand,
              children: [
                hit(
                  AlbumThumbnail(key: ValueKey(asset.id), source: source, asset: asset, size: 280),
                  () => preview(visible, i),
                  hint: '预览第 ${i + 1} 项',
                ),
                if (n > 0) const IgnorePointer(child: ColoredBox(color: Color(0x44000000))),
                if (asset.type == AssetType.video)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(6, 10, 4, 4),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black54],
                          ),
                        ),
                        child: label(
                          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                          color: Colors.white,
                          size: 12,
                          weight: medium,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: 0,
                  top: 0,
                  child: ClipOval(
                    child: SelectionMark(
                      number: n,
                      onTap: () => toggle(asset),
                      hint: '选择第 ${i + 1} 项',
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        if (more || error.isNotEmpty)
          SliverToBoxAdapter(
            child: Center(
              child: loading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator.adaptive(),
                    )
                  : TextButton(
                      onPressed: () => album == null ? open(request: true) : fetch(),
                      child: Text(error.isEmpty ? '加载更多' : '$error，点击重试'),
                    ),
            ),
          ),
      ],
    );
  }

  Widget footer() {
    final c = context.c;
    return Container(
      height: 60,
      padding: edge,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line, width: 0.5)),
      ),
      child: Row(
        children: [
          hit(
            SizedBox(
              height: 44,
              child: Center(
                child: label('预览', color: chosen.isEmpty ? c.muted : c.link, weight: medium),
              ),
            ),
            chosen.isEmpty ? null : () => preview(chosen, 0),
          ),
          const Spacer(),
          if (widget.chat)
            hit(
              Row(
                children: [
                  glyph(
                    original ? 'CheckCircle-fill' : 'circle',
                    size: 19,
                    color: original ? c.accent : c.muted,
                  ),
                  gap(5),
                  label('原图', size: 14),
                ],
              ),
              () => setState(() => original = !original),
            ),
          const Spacer(),
          FilledButton(
            onPressed: chosen.isEmpty || busy ? null : submit,
            style: FilledButton.styleFrom(
              backgroundColor: c.primaryFill,
              minimumSize: const Size(64, 36),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 15),
            ),
            child: Text(
              '${widget.confirm}${chosen.isEmpty || widget.limit == 1 ? '' : ' (${chosen.length})'}',
              style: style(14, weight: bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: !busy,
      child: AnimatedFractionallySizedBox(
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOut,
        heightFactor: full || keyboard > 0 || MediaQuery.sizeOf(context).height < 540 ? 1 : .74,
        child: Material(
          color: context.c.raised,
          clipBehavior: Clip.antiAlias,
          borderRadius: full
              ? BorderRadius.zero
              : const BorderRadius.vertical(top: Radius.circular(20)),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: keyboard),
              child: Stack(
                children: [
                  Column(
                    children: [
                      header(),
                      if (access == PermissionState.limited &&
                          !folders &&
                          !(loading && items.isEmpty))
                        TextButton(
                          onPressed: () async {
                            try {
                              await source.manage(type);
                              if (mounted) await open(request: false);
                            } on Object {
                              if (mounted) warn('无法管理照片权限，请在系统设置中修改');
                            }
                          },
                          child: const Text('仅显示已授权内容 · 管理权限'),
                        ),
                      Expanded(child: grid()),
                      if (!folders && keyboard == 0) footer(),
                    ],
                  ),
                  if (warning.isNotEmpty)
                    Positioned(
                      bottom: 74,
                      left: 12,
                      right: 12,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: label(warning, color: Colors.white, size: 13, lines: 2),
                        ),
                      ),
                    ),
                  if (busy)
                    const Positioned.fill(
                      child: AbsorbPointer(
                        child: ColoredBox(
                          color: Colors.black26,
                          child: Center(child: CircularProgressIndicator.adaptive()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AlbumThumbnail extends StatefulWidget {
  const AlbumThumbnail({super.key, required this.source, required this.asset, required this.size});
  final AlbumSource source;
  final AssetEntity asset;
  final int size;
  @override
  State<AlbumThumbnail> createState() => _AlbumThumbnailState();
}

class _AlbumThumbnailState extends State<AlbumThumbnail> {
  late final Future<Uint8List?> bytes = widget.source.thumb(widget.asset, widget.size);
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: bytes,
    builder: (ctx, s) {
      if (s.data case final data?) {
        return Image.memory(
          data,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
        );
      }
      return ColoredBox(
        color: context.c.control,
        child: s.connectionState == ConnectionState.done
            ? const Icon(Icons.broken_image_outlined)
            : null,
      );
    },
  );
}
