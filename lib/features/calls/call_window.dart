import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A single call surface above the router. Only the card intercepts touches
/// while minimized, so the underlying chat and its keyboard stay usable.
class CallWindow extends StatefulWidget {
  const CallWindow({
    super.key,
    required this.floating,
    required this.video,
    required this.onRestore,
    required this.child,
  });

  final bool floating, video;
  final VoidCallback onRestore;
  final Widget child;

  @override
  State<CallWindow> createState() => _CallWindowState();
}

class _CallWindowState extends State<CallWindow> {
  bool right = true;
  double? top;
  Offset? drag;

  @override
  void didUpdateWidget(CallWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.floating) drag = null;
  }

  @override
  Widget build(BuildContext context) {
    final floating = widget.floating;
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final safe = media.viewPadding;
        final bottom = math.max(safe.bottom, media.viewInsets.bottom);
        final available = math.max(1.0, box.maxHeight - safe.top - bottom - 24);
        final height = math.min(widget.video ? 148.0 : 96.0, available);
        final width = math.min(
          math.max(1.0, box.maxWidth - safe.horizontal - 24),
          widget.video ? (height * 2 / 3).clamp(80.0, 100.0) : 84.0,
        );
        final left = safe.left + 12;
        final edge = math.max(left, box.maxWidth - safe.right - width - 12);
        final start = safe.top + 12;
        final end = start + available - height;
        Offset clamp(Offset point) =>
            Offset(point.dx.clamp(left, edge), point.dy.clamp(start, end));
        final position = clamp(drag ?? Offset(right ? edge : left, top ?? safe.top + 68));
        void dock() {
          setState(() {
            final target = clamp(drag ?? position);
            right = target.dx >= (edge + left) / 2;
            top = target.dy;
            drag = null;
          });
        }

        return Stack(
          children: [
            AnimatedPositioned(
              duration: floating && drag == null && !media.disableAnimations
                  ? const Duration(milliseconds: 160)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              left: floating ? position.dx : 0,
              top: floating ? position.dy : 0,
              width: floating ? width : box.maxWidth,
              height: floating ? height : box.maxHeight,
              child: Semantics(
                container: floating,
                key: const ValueKey('call-surface'),
                label: floating ? '返回通话' : null,
                excludeSemantics: floating,
                onTap: floating ? widget.onRestore : null,
                button: floating,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: floating ? widget.onRestore : null,
                  onPanStart: floating ? (_) => setState(() => drag = position) : null,
                  onPanUpdate: floating
                      ? (event) => setState(() {
                          drag = clamp((drag ?? position) + event.delta);
                        })
                      : null,
                  onPanEnd: floating ? (_) => dock() : null,
                  onPanCancel: floating ? dock : null,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: floating
                          ? const [
                              BoxShadow(
                                color: Color(0x330C1726),
                                blurRadius: 16,
                                offset: Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(floating ? 14 : 0),
                      child: IgnorePointer(ignoring: floating, child: widget.child),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
