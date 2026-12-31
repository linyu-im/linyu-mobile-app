// Emulator-only entry point. Exercise the real call UI and Android window
// without placing or receiving any calls.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/application.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../test/support/fixtures.dart';

class _TestCall extends Conversation {
  _TestCall(this.track) : super('he', false, track != null, sid: 'emulator') {
    // Feed both video sinks from one emulated camera. No second camera,
    // network, token, or desktop participant is needed for this regression.
    final cameraTrack = track;
    if (cameraTrack != null) {
      remoteVideo.add(
        lk.RemoteVideoTrack(
          lk.TrackSource.camera,
          cameraTrack.mediaStream,
          cameraTrack.mediaStreamTrack,
        ),
      );
    }
    phase = Phase.talking;
    back = cameraAccess = camera = track != null;
    elapsed.start();
  }

  final lk.LocalVideoTrack? track;

  @override
  lk.LocalVideoTrack? get preview => track;

  @override
  final List<lk.RemoteVideoTrack> remoteVideo = [];

  @override
  Future<void> release() async {
    await super.release();
    for (final remote in remoteVideo) {
      await remote.dispose();
    }
    await track?.dispose();
  }
}

Future<void> main() async {
  if (!kDebugMode) throw StateError('Use a debug emulator build');
  WidgetsFlutterBinding.ensureInitialized();
  final api = LayoutSession();
  final scope = ProviderContainer(
    overrides: [
      sessionProvider.overrideWithValue(api),
      initialProvider.overrideWithValue(await restore(api)),
    ],
  );
  runApp(UncontrolledProviderScope(container: scope, child: const LinyuApp()));
  await WidgetsBinding.instance.endOfFrame;
  final calls = scope.read(callsProvider);
  final track = const bool.fromEnvironment('EMULATED_CAMERA')
      ? await lk.LocalVideoTrack.createCameraTrack(
          const lk.CameraCaptureOptions(cameraPosition: lk.CameraPosition.back),
        )
      : null;
  calls.addListener(() {
    final active = calls.active;
    debugPrint(
      'OverlayQA active=${active != null} small=${active?.minimized} native=${active?.nativeWindow}',
    );
  });
  calls.active = _TestCall(track);
  calls.preferLocal(true);
}
