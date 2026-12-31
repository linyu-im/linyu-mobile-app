import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/ui/components.dart';

/// Keep the media renderers mounted when the user exchanges the two views.
/// The layout owns no tracks and never restarts either camera.
class CallView extends StatefulWidget {
  const CallView({
    super.key,
    required this.call,
    required this.name,
    required this.status,
    required this.portrait,
    required this.local,
    required this.remote,
    required this.members,
    required this.onEnd,
    required this.onAnswer,
    required this.onControl,
    this.onMinimize,
    this.onSwap,
  });

  final Conversation call;
  final String name, status;
  final Widget Function(double) portrait;
  final Widget? local;
  final List<Widget> remote, members;
  final VoidCallback onEnd;
  final VoidCallback? onMinimize;
  final ValueChanged<bool>? onSwap;
  final ValueChanged<bool> onAnswer;
  final ValueChanged<String> onControl;

  @override
  State<CallView> createState() => _CallViewState();
}

class _CallViewState extends State<CallView> {
  static const display = MethodChannel('chat.linyu.mobile/display');
  AppLifecycleListener? lifecycle;
  bool localMain = false;
  bool awake = false;

  @override
  void initState() {
    super.initState();
    if (widget.call.video) {
      lifecycle = AppLifecycleListener(
        onStateChange: (s) => updateDisplay(s == AppLifecycleState.resumed),
      );
      updateDisplay(WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
    }
  }

  void updateDisplay(bool value) {
    if (awake == value) return;
    awake = value;
    unawaited(setDisplay(value));
  }

  Future<void> setDisplay(bool keepOn) async {
    try {
      await display.invokeMethod<void>('keepScreenOn', keepOn);
    } on MissingPluginException {
      // A cached Flutter engine can briefly have no attached Activity.
    } on PlatformException catch (e) {
      debugPrint('Call display: ${e.code}');
    }
  }

  @override
  void didUpdateWidget(CallView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.local == null) localMain = false;
  }

  @override
  void dispose() {
    lifecycle?.dispose();
    updateDisplay(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final miniature = widget.call.minimized;
    final hasVideo = localMain || widget.remote.isNotEmpty;
    final lightIcons = hasVideo || c.dark;
    final overlay = (lightIcons ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: hasVideo ? Colors.transparent : c.bg,
      systemNavigationBarIconBrightness: lightIcons ? Brightness.light : Brightness.dark,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: Material(
        color: c.bg,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final safe = miniature ? EdgeInsets.zero : MediaQuery.paddingOf(context);
            final height = bounds.maxHeight - safe.vertical;
            final width = bounds.maxWidth - safe.horizontal;
            final compact = height < 470;
            final full = Offset.zero & bounds.biggest;
            final smallWidth = miniature
                ? width * .26
                : math.min(width * .23, compact ? 72.0 : 88.0);
            final smallHeight = math.min(smallWidth * 1.42, height * .34);
            final small = Rect.fromLTWH(
              bounds.maxWidth - safe.right - smallWidth - (miniature ? 5 : 12),
              safe.top +
                  (miniature
                      ? 5
                      : compact
                      ? 10
                      : 60),
              smallWidth,
              smallHeight,
            );

            Widget slot({required bool local, required bool mini}) {
              final radius = BorderRadius.circular(mini ? (miniature ? 5 : 12) : 0);
              final content = local ? widget.local! : remoteView(mini, compact, miniature);
              return Positioned.fromRect(
                key: ValueKey(local ? 'local-view' : 'remote-view'),
                rect: mini ? small : full,
                child: Semantics(
                  label: mini && !miniature ? '交换大小画面' : null,
                  button: mini && !miniature,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: mini && !miniature
                        ? () {
                            setState(() => localMain = !localMain);
                            widget.onSwap?.call(localMain);
                          }
                        : null,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        boxShadow: mini
                            ? const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 10,
                                  offset: Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: radius,
                        border: mini ? Border.all(color: Colors.white54, width: .8) : null,
                      ),
                      child: ClipRRect(
                        borderRadius: radius,
                        child: IgnorePointer(ignoring: mini, child: content),
                      ),
                    ),
                  ),
                ),
              );
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                slot(local: localMain, mini: false),
                if (hasVideo && !miniature)
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x8807101D),
                            Colors.transparent,
                            Colors.transparent,
                            Color(0xAD07101D),
                          ],
                          stops: [0, .21, .66, 1],
                        ),
                      ),
                    ),
                  ),
                if (!miniature)
                  SafeArea(
                    child: Column(
                      children: [
                        gap(compact ? 6 : 14),
                        header(hasVideo, compact),
                        const Spacer(),
                        controls(hasVideo, compact),
                        gap(compact ? 8 : 28),
                      ],
                    ),
                  ),
                if (!miniature && widget.onMinimize != null)
                  Positioned(
                    top: safe.top + (compact ? 0 : 8),
                    left: safe.left + 8,
                    child: Semantics(
                      label: '缩小通话',
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onMinimize,
                        child: SizedBox.square(
                          dimension: 44,
                          child: Center(
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hasVideo ? Colors.black26 : Colors.transparent,
                              ),
                              alignment: Alignment.center,
                              child: glyph(
                                'collapse',
                                size: 21,
                                color: hasVideo ? Colors.white : c.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (widget.local != null) slot(local: !localMain, mini: true),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget remoteView(bool mini, bool compact, bool miniature) {
    final videos = widget.remote;
    if (videos.isNotEmpty && (videos.length == 1 || miniature || mini)) return videos.first;
    if (videos.length > 1) {
      return ColoredBox(
        color: const Color(0xff101318),
        child: GridView.count(
          primary: false,
          crossAxisCount: 2,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          padding: mini
              ? EdgeInsets.zero
              : EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + 58,
                  bottom: MediaQuery.paddingOf(context).bottom + 112,
                ),
          children: videos,
        ),
      );
    }
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(c.bg, c.tint, c.dark ? .6 : .85)!, c.bg],
          stops: const [0, .86],
        ),
      ),
      child: mini
          ? Center(child: widget.portrait(miniature ? 20 : 40))
          : miniature
          ? Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.portrait(38),
                    gap(7),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        glyph(widget.call.video ? 'video' : 'phone', size: 13, color: c.link),
                        gap(4),
                        label(
                          switch (widget.call.phase) {
                            Phase.incoming => '来电',
                            Phase.waiting => '呼叫中',
                            Phase.connecting => '连接中',
                            Phase.talking => widget.status,
                          },
                          size: 12,
                          color: c.link,
                          weight: medium,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          : SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, compact ? 40 : 68, 24, compact ? 82 : 128),
                child: Center(
                  child: SingleChildScrollView(
                    primary: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.dark ? Colors.white12 : Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: c.shadow,
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: widget.portrait(compact ? 52 : 84),
                        ),
                        gap(compact ? 8 : 18),
                        label(widget.name, size: compact ? 18 : 22, weight: bold, color: c.ink),
                        gap(6),
                        label(widget.status, size: 14, color: c.muted),
                        if (widget.members.isNotEmpty) ...[
                          gap(16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: widget.members,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget header(bool overVideo, bool compact) {
    final c = context.c;
    final color = overVideo ? Colors.white : c.sub;
    final video = widget.call.video;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact && widget.local != null ? 92 : 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: overVideo ? const Color(0x55070D14) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              glyph(video ? 'video' : 'phone', size: 16, color: overVideo ? color : c.icon),
              gap(6),
              Flexible(
                child: label(
                  overVideo
                      ? widget.status
                      : video
                      ? '视频通话'
                      : '语音通话',
                  size: 14,
                  color: color,
                  weight: medium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget controls(bool overVideo, bool compact) {
    final c = context.c;
    final call = widget.call;
    final incoming = call.phase == Phase.incoming;
    final connected = call.phase == Phase.waiting || call.phase == Phase.talking;
    final diameter = compact
        ? 42.0
        : incoming
        ? 50.0
        : 46.0;
    final caption = overVideo ? Colors.white : c.sub;
    Widget button(
      String icon,
      String title,
      VoidCallback tap, {
      Color? fill,
      bool selected = false,
    }) {
      final fg = fill != null
          ? Colors.white
          : overVideo
          ? (selected ? const Color(0xff17202B) : Colors.white)
          : (selected ? c.link : c.ink);
      final bg =
          fill ??
          (overVideo
              ? (selected ? Colors.white : const Color(0x99323A46))
              : (selected ? c.tint : c.control));
      final size = switch (icon) {
        'microphone' || 'microphone-off' || 'video' || 'video-off' || 'hangup' => 21.0,
        'phone' => 23.0,
        _ => 22.0,
      };
      return Expanded(
        child: Semantics(
          label: title,
          button: true,
          toggled: fill == null && icon != 'camera-flip' ? selected : null,
          onTap: tap,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: diameter,
                  width: diameter,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
                  child: glyph(icon, color: fg, size: size),
                ),
                gap(compact ? 4 : 7),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(12, color: caption, weight: medium).copyWith(
                    shadows: overVideo
                        ? const [Shadow(color: Colors.black87, blurRadius: 5)]
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: !connected && !incoming
              ? 100
              : connected && call.video
              ? 420
              : 330,
        ),
        child: Row(
          children: [
            if (connected) ...[
              button(
                call.muted ? 'microphone-off' : 'microphone',
                '静音',
                () => widget.onControl('mic'),
                selected: call.muted,
              ),
              button(
                call.speaker ? 'SpeakerHigh' : 'SpeakerSlash',
                '免提',
                () => widget.onControl('speaker'),
                selected: call.speaker,
              ),
              if (call.video)
                button(
                  call.camera ? 'video' : 'video-off',
                  '摄像头',
                  () => widget.onControl('camera'),
                  selected: call.camera,
                ),
              if (call.camera) button('camera-flip', '翻转', () => widget.onControl('flip')),
            ],
            button(
              'hangup',
              incoming
                  ? '拒绝'
                  : call.phase == Phase.talking
                  ? '挂断'
                  : '取消',
              widget.onEnd,
              fill: const Color(0xffF04F5B),
            ),
            if (incoming) ...[
              button('microphone-off', '仅接收', () => widget.onAnswer(true)),
              button('phone', '接听', () => widget.onAnswer(false), fill: const Color(0xff18B577)),
            ],
          ],
        ),
      ),
    );
  }
}
