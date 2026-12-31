import 'package:flutter/material.dart';
import 'package:linyu/ui/components.dart';

void showMomentPhotos(BuildContext context, List<String> paths, int initialIndex) {
  if (paths.isEmpty) return;
  Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _Photos(paths, initialIndex)));
}

class _Photos extends StatefulWidget {
  const _Photos(this.paths, this.initialIndex);
  final List<String> paths;
  final int initialIndex;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  late int index = widget.initialIndex;
  late final pages = PageController(initialPage: index);
  late final zoom = TransformationController()..addListener(_syncZoom);
  bool zoomed = false;

  void _syncZoom() {
    final enlarged = zoom.value.getMaxScaleOnAxis() > 1.001;
    if (enlarged != zoomed) setState(() => zoomed = enlarged);
  }

  @override
  void dispose() {
    pages.dispose();
    zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.paths.length;
    void close() => Navigator.pop(context);
    return mediaOverlay(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: close,
                excludeFromSemantics: true,
                // Give the pager first claim on horizontal drags only at 1x.
                child: InteractiveViewer(
                  transformationController: zoom,
                  maxScale: 5,
                  child: PageView.builder(
                    controller: pages,
                    physics: zoomed || count == 1 ? const NeverScrollableScrollPhysics() : null,
                    itemCount: count,
                    onPageChanged: (page) => setState(() => index = page),
                    itemBuilder: (context, page) => IconTheme(
                      data: const IconThemeData(color: Colors.white70),
                      child: art(widget.paths[page], fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 4,
                top: 4,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black45),
                      child: SizedBox.square(dimension: 32),
                    ),
                    tool(context, 'close', '关闭', close, size: 20, color: Colors.white),
                  ],
                ),
              ),
              if (count > 1)
                Positioned(
                  bottom: 18,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(child: Center(child: _PageDots(index, count))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots(this.index, this.count);
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: '第 ${index + 1} 张，共 $count 张',
    child: DecoratedBox(
      decoration: const ShapeDecoration(color: Colors.black45, shape: StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                width: 13,
                height: 7,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: i == index ? 7 : 5,
                    height: i == index ? 7 : 5,
                    decoration: BoxDecoration(
                      color: i == index ? Colors.white : Colors.white38,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
