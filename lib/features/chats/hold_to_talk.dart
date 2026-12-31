import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:linyu/platform/picker.dart';
import 'package:linyu/ui/components.dart';
import 'package:record/record.dart';

/// One recording attempt. The file remains valid until dispose.
abstract interface class VoiceInput {
  Future<bool> hasPermission();
  Future<void> start();
  Stream<double> get levels;
  Stream<void> get interruptions;
  Future<String?> stop();
  Future<void> cancel();
  Future<void> dispose();
}

class _Microphone implements VoiceInput {
  final _mic = AudioRecorder();
  String? _path;

  @override
  Future<bool> hasPermission() => _mic.hasPermission();

  @override
  Future<void> start() async {
    final path = _path = await mediaPath('m4a');
    await _mic.start(const RecordConfig(), path: path);
  }

  @override
  Stream<double> get levels => _mic
      .onAmplitudeChanged(const Duration(milliseconds: 70))
      .map((a) => ((a.current + 55) / 50).clamp(0.0, 1.0).toDouble());

  @override
  Stream<void> get interruptions =>
      _mic.onStateChanged().where((state) => state != RecordState.record).map<void>((_) {});

  @override
  Future<String?> stop() => _mic.stop();

  @override
  Future<void> cancel() => _mic.cancel();

  @override
  Future<void> dispose() async {
    try {
      await _mic.dispose();
    } finally {
      if (_path case final path?) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
    }
  }
}

class HoldToTalk extends StatefulWidget {
  const HoldToTalk({
    super.key,
    required this.onStart,
    required this.onSend,
    this.createInput,
    this.enabled = true,
  });

  final Future<void> Function() onStart;
  final Future<void> Function(String path, int seconds) onSend;
  final VoiceInput Function()? createInput;
  final bool enabled;

  @override
  State<HoldToTalk> createState() => _HoldToTalkState();
}

class _HoldToTalkState extends State<HoldToTalk> with WidgetsBindingObserver {
  final _overlay = OverlayPortalController();
  final _samples = List<double>.filled(16, 0);
  Timer? _delay;
  int? _pointer;
  double _origin = 0;
  bool _cancel = false;
  bool _interrupted = false;
  int _seconds = 0;
  Completer<bool>? _release;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A notification can open another conversation without disposing this
    // route. Cancel immediately, including while native stop() is pending.
    if (ModalRoute.isCurrentOf(context) == false) _abort();
  }

  @override
  void didUpdateWidget(HoldToTalk oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _abort();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _abort();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _abort();
    super.dispose();
  }

  void _abort() {
    _interrupted = true;
    _end(false);
  }

  void _end(bool send) {
    _pointer = null;
    _delay?.cancel();
    final release = _release;
    if (release != null && !release.isCompleted) release.complete(send);
  }

  void _begin(PointerDownEvent event) {
    if (!widget.enabled || _pointer != null || _release != null || event.buttons != 1) return;
    _pointer = event.pointer;
    _origin = event.position.dy;
    _cancel = _interrupted = false;
    _delay = Timer(const Duration(milliseconds: 180), () => unawaited(_record()));
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    // Hysteresis keeps the cancellation target stable under a resting thumb.
    final cancel = _origin - event.position.dy >= (_cancel ? 42 : 60);
    if (cancel != _cancel) setState(() => _cancel = cancel);
  }

  bool get _active => mounted && !_interrupted && ModalRoute.isCurrentOf(context) != false;

  Future<void> _record() async {
    final release = _release = Completer<bool>();
    VoiceInput? input;
    Timer? timer;
    StreamSubscription<double>? levels;
    StreamSubscription<void>? interruptions;
    var recording = false;
    var sending = false;
    try {
      await widget.onStart();
      if (release.isCompleted || !_active) return;
      input = widget.createInput?.call() ?? _Microphone();
      final allowed = await input.hasPermission();
      if (release.isCompleted || !_active) return;
      if (!allowed) {
        if (mounted) context.toast('请允许使用麦克风');
        return;
      }
      await input.start();
      recording = true;
      if (release.isCompleted || !_active) return;
      interruptions = input.interruptions.listen((_) => _abort(), onError: (_) => _abort());
      _samples.fillRange(0, _samples.length, 0);
      _seconds = 0;
      _overlay.show();
      levels = input.levels.listen((level) {
        if (!mounted || release.isCompleted) return;
        setState(() {
          _samples.setRange(1, _samples.length, _samples);
          _samples[0] = level;
        });
      }, onError: (_) => _abort());
      final limit = Completer<bool>();
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (mounted) setState(() => _seconds = math.min(60, t.tick));
        if (t.tick >= 60) limit.complete(true);
      });
      // At the limit, close the microphone but wait for the user's decision.
      final save = await Future.any([release.future, limit.future]);
      timer.cancel();
      if (mounted && release.isCompleted) _overlay.hide();
      if (!save || !_active) return;
      if (_seconds < 1) {
        if (mounted) context.toast('录音时间太短');
        return;
      }
      // stop() emits the same event as an external interruption.
      await interruptions.cancel();
      interruptions = null;
      if (!_active) return;
      final path = await input.stop();
      recording = false;
      if (!_active) return;
      if (path == null || path.isEmpty) {
        if (mounted) context.toast('未能保存录音');
        return;
      }
      if (!await release.future || !_active) return;
      if (_overlay.isShowing) _overlay.hide();
      sending = true;
      await widget.onSend(path, _seconds);
    } on Exception {
      if (mounted && _active) context.toast(sending ? '语音发送失败' : '无法录音，请检查麦克风权限');
    } finally {
      timer?.cancel();
      if (mounted && _overlay.isShowing) _overlay.hide();
      try {
        await levels?.cancel();
        await interruptions?.cancel();
        if (recording) await input?.cancel();
      } on Exception catch (error) {
        debugPrint('Failed to cancel voice input: $error');
      } finally {
        try {
          await input?.dispose();
        } on Exception catch (error) {
          debugPrint('Failed to dispose voice input: $error');
        }
        _release = null;
        _pointer = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _overlay,
    overlayChildBuilder: (_) => Positioned.fill(
      child: _RecordingOverlay(cancel: _cancel, seconds: _seconds, samples: _samples),
    ),
    child: Listener(
      onPointerDown: _begin,
      onPointerMove: _move,
      onPointerCancel: (e) {
        if (e.pointer == _pointer) _abort();
      },
      onPointerUp: (e) {
        if (e.pointer == _pointer) _end(!_cancel);
      },
      child: Container(
        alignment: Alignment.center,
        height: 42,
        decoration: BoxDecoration(
          color: context.c.control,
          borderRadius: BorderRadius.circular(UiSize.composerRadius),
        ),
        child: label('按住说话', color: context.c.ink, weight: medium),
      ),
    ),
  );
}

class _RecordingOverlay extends StatelessWidget {
  const _RecordingOverlay({required this.cancel, required this.seconds, required this.samples});

  final bool cancel;
  final int seconds;
  final List<double> samples;

  @override
  Widget build(BuildContext context) {
    final tint = cancel ? const Color(0xffdf4656) : context.c.primaryFill;
    final remaining = 60 - seconds;
    return AbsorbPointer(
      child: Material(
        color: const Color(0xb0101520),
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
              final h = constraints.maxHeight - safeBottom;
              return Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Positioned(
                    bottom: h * .26 + safeBottom,
                    left: 0,
                    right: 0,
                    height: math.min(h * .68, 142),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              Transform.rotate(
                                angle: math.pi / 4,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tint,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: const SizedBox.square(dimension: 16),
                                ),
                              ),
                              Container(
                                width: 194,
                                height: 86,
                                margin: const EdgeInsets.only(bottom: 5),
                                decoration: BoxDecoration(
                                  color: tint,
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      height: 30,
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: List.generate(31, (i) {
                                          final j = (i - 15).abs();
                                          return Container(
                                            margin: const EdgeInsets.symmetric(horizontal: 1.1),
                                            width: 2.3,
                                            height: 4 + 25 * samples[j] * (1 - j / 22),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(2),
                                            ),
                                          );
                                        }),
                                      ),
                                    ),
                                    gap(4),
                                    label(
                                      remaining == 0
                                          ? '已录满 60 秒'
                                          : remaining <= 10
                                          ? '还剩 $remaining 秒'
                                          : '00:${seconds.toString().padLeft(2, '0')}',
                                      color: Colors.white,
                                      size: 13,
                                      weight: medium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          gap(14),
                          label(
                            cancel ? '松开取消' : '松开发送',
                            color: Colors.white,
                            size: 17,
                            weight: medium,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: math.min(116, h * .21) + safeBottom,
                    width: double.infinity,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 130),
                      padding: EdgeInsets.only(bottom: safeBottom),
                      decoration: BoxDecoration(
                        color: cancel ? const Color(0xff763b49) : const Color(0xff424d60),
                        borderRadius: const BorderRadius.vertical(top: Radius.elliptical(250, 48)),
                      ),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            glyph(cancel ? 'ArrowDown' : 'ArrowUp', color: Colors.white, size: 18),
                            gap(6),
                            label(
                              cancel ? (remaining == 0 ? '下滑恢复发送' : '下滑继续录音') : '上滑取消',
                              color: Colors.white,
                              size: 15,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
