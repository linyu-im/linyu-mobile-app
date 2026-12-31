import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:linyu/platform/ime.dart';

/// One reserved area below the composer, shared by the IME and the app panels.
class ChatInputDock extends StatefulWidget {
  const ChatInputDock({super.key, required this.panel, required this.keyboardRequested});

  final Widget? panel;
  final bool keyboardRequested;

  @override
  State<ChatInputDock> createState() => _ChatInputDockState();
}

class _ChatInputDockState extends State<ChatInputDock> with SingleTickerProviderStateMixin {
  late final _space = AnimationController.unbounded(vsync: this, value: 0);
  late final StreamSubscription<int> _heights;
  double _keyboard = 0;
  double _safe = 0;
  double _panelHeight = 0;
  double _lastHeight = 0;
  Size? _size;
  Widget? _closing;
  Timer? _fallback;

  // During a handoff, the IME is the animation clock. The start may be
  // halfway through a previous transition if the user quickly reverses.
  ({double inset, double height})? _start;

  @override
  void initState() {
    super.initState();
    _heights = imeHeights.listen((pixels) {
      if (!mounted || !widget.keyboardRequested || widget.panel != null || _start == null) return;
      final target = pixels / View.of(context).devicePixelRatio - _safe;
      if (target <= 0 || target > _size!.height) return;
      _lastHeight = target;
      // An animation's upper bound does not imply the first inset has arrived.
      if (_keyboard != _start!.inset) _sync();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final next = math.max(0.0, MediaQuery.viewInsetsOf(context).bottom - safe);
    if (size != _size || safe != _safe) {
      _safe = safe;
      _size = size;
      _lastHeight = 0;
      _stopHandoff();
      _closing = null;
      _panelHeight = _preferredHeight(size);
      _space.value = widget.panel == null ? 0 : _panelHeight;
    }
    if (_keyboard == next) return;
    // Remember the peak, not the last few pixels of a closing animation.
    if (_start == null && widget.panel == null && next > _keyboard) _lastHeight = next;
    _keyboard = next;
    if (_start != null) _sync();
  }

  double _preferredHeight(Size size) {
    final available = math.max(92.0, size.height - _safe - MediaQuery.paddingOf(context).top - 205);
    return math.min(available, (size.height * .385).clamp(280.0, 352.0).toDouble());
  }

  @override
  void didUpdateWidget(ChatInputDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.panel != null && oldWidget.panel == null) {
      _closing = null;
      final reversing = _start != null;
      _stopHandoff();
      if (!reversing && _keyboard > 0) _lastHeight = _keyboard;
      _panelHeight = math.max(_preferredHeight(_size!), _lastHeight);
      if (_keyboard > 0) {
        _beginHandoff();
      } else {
        _animate(_panelHeight);
      }
    } else if (widget.panel == null && oldWidget.panel != null) {
      _stopHandoff();
      if (widget.keyboardRequested) {
        // Keep only the space. The keyboard must never cover a strip of stickers.
        _closing = null;
        _beginHandoff();
      } else {
        _closing = oldWidget.panel;
        _close();
      }
    } else if (_start != null && !widget.keyboardRequested && widget.panel == null) {
      _stopHandoff();
      _close();
    }
  }

  void _beginHandoff() {
    _space.value = math.max(_space.value, _keyboard);
    _start = (inset: _keyboard, height: _space.value);
    _armFallback();
  }

  void _sync() {
    final from = _start!;
    final toPanel = widget.panel != null;
    final end = toPanel ? 0.0 : _lastHeight;
    if (!toPanel && end == 0) {
      _armFallback();
      return;
    }
    final distance = end - from.inset;
    // A fast reversal can start and end at the same IME height. The platform
    // may still deliver an entire hide animation before it begins to reopen.
    if (distance == 0 && _keyboard < end) {
      _armFallback();
      return;
    }
    final progress = distance == 0 ? 1.0 : ((_keyboard - from.inset) / distance).clamp(0.0, 1.0);
    final target = toPanel ? _panelHeight : end;
    if (progress >= 1) {
      _stopHandoff();
      _space.value = toPanel ? target : 0;
    } else {
      _space.value = from.height + (target - from.height) * progress;
      _armFallback();
    }
  }

  void _stopHandoff() {
    _fallback?.cancel();
    _start = null;
  }

  void _armFallback() {
    _fallback?.cancel();
    // Hardware keyboards produce no frames. Older platforms may not provide
    // an IME endpoint until the first completed keyboard transition.
    final unknown = widget.panel == null && _keyboard > 0 && _lastHeight == 0;
    _fallback = Timer(Duration(milliseconds: unknown ? 48 : 500), () {
      _stopHandoff();
      if (widget.panel != null) {
        _animate(_panelHeight);
      } else {
        _lastHeight = _keyboard;
        _close();
      }
    });
  }

  void _close() {
    _animate(_keyboard).then<void>((_) {
      if (!mounted || widget.panel != null) return;
      _space.value = 0;
      if (_closing != null) setState(() => _closing = null);
    });
  }

  TickerFuture _animate(double target) => _space.animateTo(
    target,
    duration: const Duration(milliseconds: 165),
    curve: Curves.easeInOutCubic,
  );

  @override
  void dispose() {
    _heights.cancel();
    _fallback?.cancel();
    _space.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.panel ?? _closing;
    return Padding(
      padding: EdgeInsets.only(bottom: _safe),
      child: AnimatedBuilder(
        animation: _space,
        builder: (context, panel) =>
            SizedBox(height: math.max(_keyboard, _space.value), child: panel),
        child: child == null
            ? null
            : ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: _panelHeight,
                  maxHeight: _panelHeight,
                  child: IgnorePointer(
                    ignoring: widget.panel == null,
                    child: RepaintBoundary(child: child),
                  ),
                ),
              ),
      ),
    );
  }
}
