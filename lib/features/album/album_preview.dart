import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:linyu/platform/album.dart';
import 'package:linyu/ui/components.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

class SelectionMark extends StatelessWidget {
  const SelectionMark({required this.number, required this.onTap, required this.hint, super.key});
  final int number;
  final VoidCallback onTap;
  final String hint;
  @override
  Widget build(BuildContext context) => Semantics(
    label: hint,
    selected: number > 0,
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 44,
        child: Align(
          alignment: const Alignment(.35, -.35),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: number > 0 ? action : Colors.black26,
              border: Border.all(color: Colors.white, width: 1.4),
            ),
            child: number > 0
                ? FittedBox(
                    child: label('$number', color: Colors.white, size: 13, weight: bold),
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}

class AlbumPreview extends StatefulWidget {
  const AlbumPreview({
    super.key,
    required this.entries,
    required this.initial,
    required this.chosen,
    required this.toggle,
    required this.source,
    required this.confirm,
    required this.limit,
  });
  final List<AssetEntity> entries, chosen;
  final int initial, limit;
  final bool Function(AssetEntity) toggle;
  final String confirm;
  final AlbumSource source;
  @override
  State<AlbumPreview> createState() => _AlbumPreviewState();
}

class _AlbumPreviewState extends State<AlbumPreview> {
  late int index = widget.initial;
  late final pages = PageController(initialPage: index);
  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.entries[index];
    final number = widget.chosen.indexWhere((a) => a.id == asset.id) + 1;
    final count = widget.chosen.length;
    return mediaOverlay(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: glyph('close', size: 20, color: Colors.white),
                    tooltip: '返回相册',
                  ),
                  Expanded(
                    child: Center(
                      child: label('${index + 1} / ${widget.entries.length}', color: Colors.white),
                    ),
                  ),
                  SelectionMark(
                    number: number,
                    hint: '选择当前项目',
                    onTap: () {
                      if (!widget.toggle(asset)) {
                        context.toast('最多选择 ${widget.limit} 项');
                        return;
                      }
                      setState(() {});
                    },
                  ),
                ],
              ),
              Expanded(
                child: PageView.builder(
                  controller: pages,
                  itemCount: widget.entries.length,
                  onPageChanged: (v) => setState(() => index = v),
                  itemBuilder: (_, i) {
                    final item = widget.entries[i];
                    if (item.type == AssetType.video) {
                      return i == index
                          ? _Movie(item, key: ValueKey(item.id))
                          : const SizedBox.shrink();
                    }
                    return _Photo(item, widget.source, key: ValueKey(item.id));
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: label(
                        count == 0 ? '将使用当前项目' : '已选择 $count 项',
                        color: Colors.white70,
                        size: 14,
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: action,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () {
                        if (widget.limit == 1 && number == 0 || count == 0) widget.toggle(asset);
                        Navigator.pop(context, true);
                      },
                      child: Text(
                        '${widget.confirm}${count > 0 && widget.limit > 1 ? ' ($count)' : ''}',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Photo extends StatefulWidget {
  const _Photo(this.item, this.source, {super.key});
  final AssetEntity item;
  final AlbumSource source;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  late final Future<Uint8List?> preview = widget.source.thumb(widget.item, 2048);
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: preview,
    builder: (ctx, s) {
      if (s.data case final data?) {
        return InteractiveViewer(maxScale: 4, child: Image.memory(data, fit: BoxFit.contain));
      }
      if (s.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator.adaptive());
      }
      return Center(child: label('无法预览这张图片', color: Colors.white70));
    },
  );
}

class _Movie extends StatefulWidget {
  const _Movie(this.item, {super.key});
  final AssetEntity item;
  @override
  State<_Movie> createState() => _MovieState();
}

class _MovieState extends State<_Movie> {
  VideoPlayerController? player;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final File? file = await widget.item.file;
      if (!mounted) return;
      if (file == null) throw const FileSystemException();
      final controller = player = VideoPlayerController.file(file);
      await controller.initialize();
      if (mounted) setState(() {});
    } on Object {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(player?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = player;
    if (failed) return Center(child: label('无法播放这段视频', color: Colors.white70));
    if (p == null || !p.value.isInitialized) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    return Center(
      child: AspectRatio(
        aspectRatio: p.value.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VideoPlayer(p),
            ValueListenableBuilder(
              valueListenable: p,
              builder: (_, value, _) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => value.isPlaying ? p.pause() : p.play(),
                child: value.isPlaying
                    ? null
                    : const Icon(Icons.play_circle_fill_rounded, size: 46, color: Colors.white),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: VideoProgressIndicator(
                p,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
