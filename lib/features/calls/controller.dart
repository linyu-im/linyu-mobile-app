import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/session.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

final callsProvider = Provider<Calls>((ref) {
  final calls = Calls(ref.watch(workspaceProvider.notifier));
  ref.onDispose(calls.dispose);
  return calls;
});

enum Phase { incoming, connecting, waiting, talking }

class Conversation {
  Conversation(this.id, this.group, this.video, {this.invited = const [], this.sid = ''})
    : incoming = sid.isNotEmpty,
      phase = sid.isEmpty ? Phase.connecting : Phase.incoming,
      speaker = video;
  final String id;
  // Chat session IDs are reused across consecutive calls to the same peer.
  final controlId = const Uuid().v4();
  final bool group, video, incoming;
  final List<String> invited;
  String sid;
  String invitingSession = '';
  Future<void>? pendingInvite;
  bool ended = false;
  bool minimized = false, nativeWindow = false, localFirst = false;
  bool get coversApp => !minimized;
  bool get canFloatOutside => phase == Phase.waiting || phase == Phase.talking;
  lk.LocalVideoTrack? get preview =>
      camera ? room?.localParticipant?.videoTrackPublications.firstOrNull?.track : null;
  List<lk.RemoteVideoTrack> get remoteVideo => [
    for (final person in room?.remoteParticipants.values ?? const <lk.RemoteParticipant>[])
      for (final pub in person.videoTrackPublications)
        if (pub.track != null && !pub.muted) pub.track!,
  ];
  Phase phase;
  bool muted = false, speaker, camera = false, back = false, busy = false;
  String get type => video ? 'video' : 'audio';
  String get scene => group ? 'group' : 'user';
  Json get target => group ? {'groupId': id, 'userIds': invited} : {'userId': id};
  final elapsed = Stopwatch();
  lk.Room? room;
  Timer? timer, ring;
  bool micAccess = false, cameraAccess = false;
  String get mode {
    if (cameraAccess) return micAccess ? 'video' : 'camera';
    return micAccess ? 'audio' : 'sync';
  }

  lk.EventsListener<lk.RoomEvent>? listener;
  Future<void> release() async {
    timer?.cancel();
    ring?.cancel();
    elapsed.stop();
    await listener?.dispose();
    try {
      await room?.disconnect();
    } finally {
      await room?.dispose();
    }
  }
}

/// An async permission prompt or room callback can outlive the call that created it.
class Calls extends ChangeNotifier {
  Calls(this.ctrl);
  final WorkspaceController ctrl;
  LiveSession get api => ctrl.api;
  Conversation? active;
  bool get coversApp => active?.coversApp ?? false;

  bool minimize() {
    final call = active;
    if (call == null || !call.coversApp) return false;
    call.minimized = true;
    notifyListeners();
    return true;
  }

  void restore() {
    final call = active;
    if (call == null || !call.minimized) return;
    call.minimized = false;
    notifyListeners();
  }

  void setNativeWindow(bool shown) {
    final call = active;
    if (call == null || call.nativeWindow == shown) return;
    call.nativeWindow = shown;
    notifyListeners();
  }

  void preferLocal(bool local) {
    final call = active;
    if (call == null || call.localFirst == local) return;
    call.localFirst = local;
    notifyListeners();
  }

  final _ending = <String>{};
  bool _disposed = false;
  bool _valid(Conversation call) => active == call && ctrl.alive;
  void receive(Json raw) {
    if (_disposed || !ctrl.alive) return;
    final id = field(raw, 'fromId'), sid = field(raw, 'sessionId');
    if (sid.isEmpty) return;
    if (raw['action'] == 'invite' &&
        active != null &&
        id.isNotEmpty &&
        id != active!.id &&
        raw['sceneType'] == 'user' &&
        id != api.userId) {
      unawaited(_rejectBusy(id));
      return;
    }
    if (raw['action'] == 'hangup' && (active?.sid == sid || active?.invitingSession == sid)) {
      unawaited(end(remote: true));
    } else if (raw['action'] == 'invite' &&
        id.isNotEmpty &&
        id != api.userId &&
        active == null &&
        !_ending.contains(id)) {
      final call = Conversation(
        id,
        raw['sceneType'] == 'group',
        raw['callType'] == 'video',
        sid: sid,
      );
      active = call;
      void vibrate() {
        if (ctrl.foreground &&
            ctrl.current.notifyCalls &&
            ctrl.current.callVibration &&
            !ctrl.current.peer(id).muted) {
          unawaited(HapticFeedback.heavyImpact());
        }
      }

      vibrate();
      call.ring = Timer.periodic(const Duration(seconds: 2), (_) => vibrate());
      _timeout(call);
      notifyListeners();
    }
  }

  Future<void> _rejectBusy(String id) async {
    try {
      await api.post('voip/v1/av-call/user/hangup', {'userId': id});
    } on Object {
      /* The caller also has a ringing timeout. */
    }
  }

  void _timeout(Conversation call) {
    call.timer?.cancel();
    call.timer = Timer(const Duration(seconds: 45), () {
      if (_valid(call)) unawaited(end(timeout: true));
    });
  }

  Future<void> dial(Peer peer, bool video, List<String> invited) async {
    if (_disposed || !ctrl.alive) return;
    if (active != null || _ending.contains(peer.id)) {
      ctrl.report('通话正在进行中');
      return;
    }
    final call = Conversation(peer.id, peer.group, video, invited: invited);
    active = call;
    notifyListeners();
    await _join(call);
  }

  Future<void> answer({bool listenOnly = false}) async {
    final call = active;
    if (call == null || call.phase != Phase.incoming) return;
    call.ring?.cancel();
    call.muted = listenOnly;
    call.phase = Phase.connecting;
    call.timer?.cancel();
    notifyListeners();
    await _join(call);
  }

  Future<void> _invite(Conversation call) async {
    final invite =
        await api.post('voip/v1/av-call/${call.scene}/invite', {
              ...call.target,
              'callType': call.type,
            })
            as Json;
    call.sid = field(invite, 'sessionId');
    if (call.sid.isEmpty) throw const ServiceError('通话邀请失败');
  }

  Future<void> _join(Conversation call) async {
    try {
      if (!call.muted && Platform.isAndroid) {
        final result = await [Permission.microphone, if (call.video) Permission.camera].request();
        if (result.values.any((s) => !s.isGranted)) {
          throw ServiceError(call.video ? '请允许访问麦克风和相机' : '请允许访问麦克风');
        }
      }
      if (!_valid(call)) return;
      final config = await api.post('voip/v1/livekit/info', {}) as Json;
      final url = callHost(config, api.origin);
      if (!_valid(call)) return;
      if (!call.incoming) {
        final chat = await ctrl.ensureChat(call.id);
        if (!_valid(call)) return;
        // The server uses the chat session ID and publishes the invitation
        // before returning HTTP. An immediate rejection may win that race.
        call.invitingSession = chat.session;
        try {
          final pending = _invite(call);
          call.pendingInvite = pending;
          await pending;
        } finally {
          call.invitingSession = '';
          call.pendingInvite = null;
        }
        if (!_valid(call)) {
          if (!call.ended) await _cancel(call);
          return;
        }
        // The invitation is live. Give the caller feedback during media setup too.
        notifyListeners();
      }
      _timeout(call);
      final token = await api.post('voip/v1/livekit/token/${call.scene}', {'sessionId': call.sid});
      if (!_valid(call)) return;
      final room = lk.Room();
      call.room = room;
      call.listener = room.createListener()
        ..on<lk.RoomDisconnectedEvent>((e) {
          if (_valid(call)) {
            unawaited(end(remote: call.elapsed.isRunning));
            ctrl.report('媒体连接已断开');
          }
        })
        ..on<lk.TrackSubscribedEvent>((_) {
          if (_valid(call)) notifyListeners();
        })
        ..on<lk.TrackUnsubscribedEvent>((_) {
          if (_valid(call)) notifyListeners();
        })
        ..on<lk.ParticipantConnectedEvent>((e) => _joined(call))
        ..on<lk.ParticipantDisconnectedEvent>((e) {
          if (_valid(call) &&
              call.elapsed.isRunning &&
              room.remoteParticipants.values.every((p) => p.identity == e.participant.identity)) {
            unawaited(end(remote: true));
          }
        });
      room.addListener(() {
        if (_valid(call)) notifyListeners();
      });
      // Do not inherit public STUN defaults from the signalling service.
      await room.connect(
        url,
        token as String,
        connectOptions: lk.ConnectOptions(
          rtcConfiguration: lk.RTCConfiguration(iceServers: iceServers(config)),
        ),
      );
      if (!_valid(call)) return;
      final local = room.localParticipant!;
      if (!call.muted) {
        await local.setMicrophoneEnabled(true);
        call.micAccess = true;
      }
      if (!_valid(call)) return;
      if (call.video && !call.muted) {
        try {
          await local.setCameraEnabled(true);
        } on Object {
          if (!_valid(call)) return;
          call.back = true;
          await local.setCameraEnabled(
            true,
            cameraCaptureOptions: const lk.CameraCaptureOptions(
              cameraPosition: lk.CameraPosition.back,
            ),
          );
        }
        call.cameraAccess = call.camera = true;
      }
      if (!_valid(call)) return;
      await lk.AudioManager.instance.setSpeakerOutputPreferred(call.speaker);
      if (!_valid(call)) return;
      if (room.remoteParticipants.isNotEmpty || call.elapsed.isRunning) {
        _joined(call);
      } else {
        call.phase = Phase.waiting;
        notifyListeners();
      }
    } on Object catch (e) {
      if (!_valid(call)) return;
      if (kDebugMode) debugPrint('Call connect failed: ${e.runtimeType}');
      await end();
      ctrl.report(e is ServiceError ? e.description : '通话连接失败，请检查网络和设备权限');
    }
  }

  void _joined(Conversation call) {
    if (!_valid(call) || call.elapsed.isRunning) return;
    call.phase = Phase.talking;
    call.elapsed.start();
    call.timer?.cancel();
    call.timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_valid(call)) notifyListeners();
    });
    notifyListeners();
  }

  Future<void> control(String key) async {
    final call = active;
    final local = call?.room?.localParticipant;
    if (call == null || local == null || call.busy) return;
    call.busy = true;
    try {
      switch (key) {
        case 'mic':
          if (call.muted &&
              Platform.isAndroid &&
              !(await Permission.microphone.request()).isGranted) {
            return;
          }
          if (!_valid(call)) return;
          await local.setMicrophoneEnabled(call.muted);
          call.micAccess = true;
          call.muted = !call.muted;
        case 'speaker':
          await lk.AudioManager.instance.setSpeakerOutputPreferred(!call.speaker);
          call.speaker = !call.speaker;
        case 'camera':
          if (!call.camera &&
              Platform.isAndroid &&
              !(await Permission.camera.request()).isGranted) {
            return;
          }
          if (!_valid(call)) return;
          await local.setCameraEnabled(
            !call.camera,
            cameraCaptureOptions: lk.CameraCaptureOptions(
              cameraPosition: call.back ? lk.CameraPosition.back : lk.CameraPosition.front,
            ),
          );
          call.cameraAccess = true;
          call.camera = !call.camera;
          if (!call.camera) call.localFirst = false;
        case 'flip':
          await local.videoTrackPublications.first.track!.setCameraPosition(
            call.back ? lk.CameraPosition.front : lk.CameraPosition.back,
          );
          call.back = !call.back;
      }
    } on Object {
      ctrl.report('设备切换失败，请检查设备是否可用');
    } finally {
      call.busy = false;
      if (_valid(call)) notifyListeners();
    }
  }

  Future<void> _cancel(Conversation call) async {
    await api.post('voip/v1/av-call/${call.scene}/hangup', call.target);
  }

  Future<void> end({bool remote = false, bool timeout = false}) async {
    final call = active;
    if (call == null) return;
    _ending.add(call.id);
    call.ended = true;
    active = null;
    notifyListeners();
    final connected = call.elapsed.isRunning;
    final release = call.release().catchError((Object _) {});
    try {
      if (remote) return;
      // Cancel only after the server accepted the invitation, and never echo
      // a remote rejection or start a second call to the same pending room.
      if (call.pendingInvite != null) {
        try {
          await call.pendingInvite;
        } on Object {
          return;
        }
      }
      if (call.sid.isEmpty ||
          (call.group && (call.incoming || connected)) ||
          (timeout && call.incoming && !connected)) {
        return;
      }
      await _cancel(call);
      if (call.group || !ctrl.alive) return;
      final chat = await ctrl.ensureChat(call.id);
      await api.post('basic/v1/message/send', {
        'sessionId': chat.session,
        'clientMsgId': const Uuid().v4(),
        'msgType': 'call_record',
        'isShowTime': false,
        'content': {
          'callType': call.type,
          'duration': call.elapsed.elapsed.inSeconds,
          'callStatus': connected
              ? 'ended'
              : call.incoming
              ? 'rejected'
              : timeout
              ? 'missed'
              : 'canceled',
        },
      });
      if (ctrl.alive) await ctrl.refresh(chatOnly: true);
    } on Object {
      ctrl.report('通话已结束，未能同步通话状态');
    } finally {
      await release;
      _ending.remove(call.id);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final call = active;
    active = null;
    if (call != null) unawaited(call.release().catchError((Object _) {}));
    super.dispose();
  }
}

String callHost(Json config, String origin) {
  final url = Uri.tryParse(field(config, 'host').replaceFirst(RegExp('^http'), 'ws'));
  if (config['enabled'] != true ||
      url == null ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      const [
        'google.com',
        'googleapis.com',
        'google.cn',
      ].any((d) => url.host == d || url.host.endsWith('.$d')) ||
      !(url.scheme == 'wss' || (url.scheme == 'ws' && origin.startsWith('http://')))) {
    throw const ServiceError('服务器未配置可用的音视频服务');
  }
  return url.toString();
}

List<lk.RTCIceServer> iceServers(Json config) {
  final sources = config['iceServers'];
  if (sources is! List<Object?>) return [];
  final servers = <lk.RTCIceServer>[];
  for (final item in sources.whereType<Json>()) {
    final addresses = item['urls'];
    if (addresses is! List<Object?>) continue;
    final urls = addresses
        .whereType<String>()
        .where(
          (url) =>
              RegExp(r'^turns?:[^\s]+$', caseSensitive: false).hasMatch(url) &&
              !url.toLowerCase().contains('google'),
        )
        .toList();
    if (urls.isNotEmpty) {
      servers.add(
        lk.RTCIceServer(
          urls: urls,
          username: field(item, 'username'),
          credential: field(item, 'credential'),
        ),
      );
    }
  }
  return servers;
}
