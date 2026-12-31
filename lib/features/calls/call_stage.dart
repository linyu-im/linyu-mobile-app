import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/features/calls/controller.dart';

/// Bind the system window to the existing call, never to a route or a new room.
class CallStage extends ConsumerStatefulWidget {
  const CallStage({super.key, required this.child});
  final Widget child;

  static Future<bool> moveToBackground() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _CallStageState.bridge.invokeMethod<bool>('background') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  ConsumerState<CallStage> createState() => _CallStageState();
}

typedef _WindowConfig = ({
  Conversation call,
  bool video,
  bool small,
  bool talking,
  bool localFirst,
  bool back,
  String? remote,
  String? local,
  String name,
  bool dark,
});

class _CallStageState extends ConsumerState<CallStage> {
  static const bridge = MethodChannel('chat.linyu.mobile/callWindow');
  late final calls = ref.read(callsProvider);
  _WindowConfig? last;
  Conversation? notifiedFor;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    bridge.setMethodCallHandler((message) async {
      if (!mounted) return;
      switch (message.method) {
        case 'visible':
          calls.setNativeWindow(message.arguments == true);

        case 'restore':
          calls.restore();
        case 'attached':
          sync(force: true);
      }
    });
    calls.addListener(sync);
    sync();
  }

  void sync({bool force = false}) {
    final call = calls.active;
    if (call != notifiedFor) notifiedFor = null;
    final config = call != null && call.canFloatOutside
        ? (
            call: call,
            video: call.video,
            small: call.minimized,
            talking: call.phase == Phase.talking,
            localFirst: call.localFirst,
            back: call.back,
            remote: call.remoteVideo.firstOrNull?.mediaStreamTrack.id,
            local: call.preview?.mediaStreamTrack.id,
            name: calls.ctrl.current.peer(call.id).label,
            dark: calls.ctrl.current.dark,
          )
        : null;
    if (!force && config == last) return;
    last = config;
    unawaited(configure(config, ++revision));
  }

  Future<void> configure(_WindowConfig? value, int token) async {
    try {
      final result = await bridge.invokeMethod<String>(
        'configure',
        value == null
            ? null
            : {
                'video': value.video,
                'small': value.small,
                'talking': value.talking,
                'remote': value.remote,
                'local': value.local,
                'localFirst': value.localFirst,
                'back': value.back,
                'elapsed': value.call.elapsed.elapsedMilliseconds,
                'name': value.name,
                'dark': value.dark,
              },
      );
      if (!mounted || token != revision || value == null) return;
      calls.setNativeWindow(result == 'visible');
      if (!value.small ||
          result != 'permission' ||
          !calls.ctrl.foreground ||
          notifiedFor == value.call) {
        return;
      }
      // Both back and Home use one notification for the current call.
      notifiedFor = value.call;
      try {
        await bridge.invokeMethod<void>('overlayNotice');
      } on PlatformException {
        if (mounted && calls.active == value.call) {
          calls.ctrl.report('请在系统设置中允许林语显示在其他应用上层');
        }
      }
    } on MissingPluginException {
      // The Flutter card stays available when no system overlay is supported.
    } on PlatformException catch (e) {
      if (mounted && revision == token) calls.setNativeWindow(false);
      debugPrint('Call window: ${e.code}');
    }
  }

  @override
  void dispose() {
    calls.removeListener(sync);
    bridge.setMethodCallHandler(null);
    if (last != null) unawaited(configure(null, ++revision));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
