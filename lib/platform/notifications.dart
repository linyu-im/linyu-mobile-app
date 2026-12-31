import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/features/chats/message_summary.dart';
import 'package:linyu/im/session.dart';
import 'package:permission_handler/permission_handler.dart';

const _channel = MethodChannel('chat.linyu.mobile/background');

const genericMessage = '你收到了一条新消息';

String notificationText(AlertPreview preview, String name, String? message) {
  if (preview == AlertPreview.hidden) return genericMessage;
  if (preview == AlertPreview.sender || message == null || message.trim().isEmpty) {
    return '$name 有新消息';
  }
  return '$name：${message.replaceAll(RegExp(r'\s+'), ' ').trim()}';
}

String? notificationPeer(Json msg, Workspace w, String self) {
  final sender = field(msg, 'fromId');
  if (!w.alerts || sender.isEmpty || sender == self) return null;
  final group = msg['sceneType'] == 'group';
  final recipient = field(msg, 'toId');
  if (!group && recipient.isNotEmpty && recipient != self) return null;
  final peer = group ? recipient : sender;
  // An unknown contact may have just joined. An explicitly removed one must
  // not reappear because a delayed socket frame was delivered.
  if (peer.isEmpty || w.threads.any((p) => p.id == peer && (p.muted || p.removed))) return null;
  return peer;
}

String applicationNotification(Json application) =>
    application['type'] == 'group' ? 'notices' : 'requests';

String _scope(String value) => sha256.convert(utf8.encode(value)).toString();

class Notifications {
  // APNs has a single server-side registration. Android also needs the
  // foreground connection for incoming calls when ordinary alerts are off.
  static bool shouldRegister(Workspace w) => Platform.isIOS ? w.alerts : w.anyAlerts;
  void updateRingtone() => _callChanged();
  Notifications(this.ctrl, this.calls, this.open);
  final WorkspaceController ctrl;
  final Calls calls;
  final void Function(String peer) open;
  StreamSubscription<Json>? _sub;
  String? mode, ringing, activeControl;
  Conversation? foregroundRing;
  final _recent = <String>{};
  final _cooldown = Stopwatch();
  bool enabled = false, disposed = false;
  int version = 0;
  late final _recipient = _scope(ctrl.api.userId);
  late final _server = _scope(ctrl.api.origin);

  void _open(Object? target) {
    if (disposed || !ctrl.alive) return;
    // Older native bridges send just the peer. New alerts carry an account
    // fingerprint as they may be tapped after switching logins.
    if (target is String) {
      if (target.isNotEmpty) open(target);
    } else if (target is Map &&
        target['recipient'] == _recipient &&
        (!target.containsKey('server') || target['server'] == _server)) {
      final peer = target['peer'];
      if (peer is String && peer.isNotEmpty) open(peer);
    }
  }

  Future<Object?> _invoke(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      if (!disposed) ctrl.report('系统未允许后台通知，请检查通知权限');
      return null;
    }
  }

  Future<void> start() async {
    calls.addListener(_callChanged);
    _sub = ctrl.api.events.listen(_receive);
    _channel.setMethodCallHandler((event) async {
      if (disposed) return;
      switch (event.method) {
        case 'taskRemoved':
        case 'hangup':
          final call = calls.active;
          if (!disposed && call != null && call.controlId == event.arguments) {
            await calls.end();
          }
        case 'open':
          _open(event.arguments);
        case 'failed':
          ctrl.report('后台通知受限，请检查系统权限');
        case 'token':
          await _register(event.arguments as String);
      }
    });
    final pending = await _invoke('ready');
    if (disposed) return;
    _open(pending);
    await configure(shouldRegister(ctrl.current));
  }

  Future<void> _register(String token) async {
    if (!enabled || disposed) return;
    try {
      await ctrl.api.post('im/v1/push/register', {'token': token});
    } on Object {
      if (!disposed) ctrl.report('未能注册设备通知，请检查服务端推送配置');
    }
  }

  Future<void> configure(bool value) async {
    final revision = ++version;
    enabled = value;
    if (!value && foregroundRing == null) unawaited(_invoke('silence'));
    if (Platform.isIOS) {
      _callChanged();
      if (value) {
        await _invoke('register');
      } else {
        await unregister(ctrl.api);
      }
      return;
    }
    if (!Platform.isAndroid) return;
    if (value) {
      try {
        final result = await Permission.notification.request();
        if (disposed || revision != version) return;
        enabled = result.isGranted;
        if (!enabled) ctrl.report('通知权限未开启，请在系统设置中允许林语发送通知');
      } on Object {
        if (disposed || revision != version) return;
        enabled = false;
      }
    }
    _callChanged();
  }

  void _callChanged() {
    if (disposed) return;
    final call = calls.active;
    if (ctrl.inCall != calls.coversApp) {
      ctrl.inCall = calls.coversApp;
      if (ctrl.inCall) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else if (ctrl.foreground && ctrl.alive) {
        unawaited(ctrl.refresh(chatOnly: true));
      }
    }
    final allowed = (enabled || Platform.isIOS) && ctrl.current.notifyCalls;
    final incoming =
        call != null &&
        call.phase == Phase.incoming &&
        allowed &&
        !ctrl.current.peer(call.id).muted;
    // Ringback belongs to the caller's audio session, independently of alerts.
    final waiting =
        call != null &&
        !call.incoming &&
        call.sid.isNotEmpty &&
        (call.phase == Phase.connecting || call.phase == Phase.waiting);
    final audible = ctrl.foreground && ((incoming && ctrl.current.callSound) || waiting)
        ? call
        : null;
    if (foregroundRing != audible) {
      foregroundRing = audible;
      if (audible == null) {
        unawaited(_invoke('silence'));
      } else if (waiting) {
        unawaited(_invoke('ringback'));
      } else {
        unawaited(_invoke('tone', audible.type));
      }
    }
    if (!Platform.isAndroid) return;
    final connected = call != null && (call.phase == Phase.talking || call.phase == Phase.waiting);
    final next = connected
        ? call.mode
        : enabled
        ? 'sync'
        : 'off';
    final control = connected ? call.controlId : null;
    if (mode != next || activeControl != control) {
      mode = next;
      activeControl = control;
      unawaited(
        next == 'off' ? _invoke('stop') : _invoke('mode', {'mode': next, 'control': control}),
      );
    }
    if (!incoming && ringing != null) {
      ringing = null;
      unawaited(_invoke('clearCall'));
    }
    if (incoming && !ctrl.foreground && ringing != call.sid) {
      ringing = call.sid;
      _alert(call.id, call.video ? '邀请你视频通话' : '邀请你语音通话', tone: call.type);
    }
  }

  void _alert(String id, String text, {String tone = 'message'}) {
    final peer = ctrl.current.peer(id);
    unawaited(
      _invoke('alert', {
        'peer': id,
        'recipient': _recipient,
        'server': _server,
        'title': peer.removed || ctrl.current.alertPreview == AlertPreview.hidden
            ? '林语'
            : peer.label,
        'body': text,
        'tone': tone,
      }),
    );
  }

  void _receive(Json payload) {
    final msg = payload['content'];
    if (msg is! Json || disposed) return;
    if (payload['type'] == 'call') {
      calls.receive(msg);
      return;
    }
    if (!enabled || !ctrl.current.alerts) return;
    if (payload['type'] == 'apply') {
      if (ctrl.foreground || !Platform.isAndroid) return;
      final target = applicationNotification(msg);
      _alert(target, target == 'notices' ? '收到新的入群申请' : '收到新的好友申请');
      return;
    }
    if (payload['type'] != 'message') return;
    final id = notificationPeer(msg, ctrl.current, ctrl.api.userId);
    if (id == null) return;
    final messageId = field(msg, 'id');
    if (messageId.isNotEmpty) {
      if (!_recent.add('$id/$messageId')) return;
      if (_recent.length > 128) _recent.remove(_recent.first);
    }
    if (ctrl.foreground) {
      if (!ctrl.current.messageSound || ctrl.visibleChatId == id || calls.active != null) return;
      if (_cooldown.isRunning && _cooldown.elapsedMilliseconds < 1200) return;
      _cooldown
        ..reset()
        ..start();
      unawaited(_invoke('tone', 'message'));
    } else if (Platform.isAndroid) {
      var text = genericMessage;
      if (ctrl.current.alertPreview == AlertPreview.full) {
        try {
          final preview = messageSummary(ctrl.map.message(msg), workspace: ctrl.current).trim();
          if (preview.isNotEmpty) text = preview.characters.take(120).toString();
        } on Object {
          // Unsupported payloads must not expose raw JSON or interrupt delivery.
        }
      }
      _alert(id, text);
    }
  }

  void background() {
    if (calls.active != null) _callChanged();
  }

  void resume() {
    if (Platform.isAndroid) {
      ringing = null;
      unawaited(_invoke('clearCall'));
      if (ctrl.current.anyAlerts) {
        final revision = version;
        unawaited(
          Permission.notification.isGranted.then((v) {
            if (!disposed && revision == version && ctrl.current.anyAlerts && enabled != v) {
              enabled = v;
              _callChanged();
            }
          }),
        );
      }
    }
    if (calls.active != null) _callChanged();
  }

  void clear(String id) {
    if (Platform.isAndroid) unawaited(_invoke('clear', id));
  }

  static Future<void> unregister(LiveSession api, {bool expired = false}) async {
    if (!Platform.isIOS) return;
    try {
      final token = await _channel.invokeMethod<String>('stop');
      if (!expired && token != null) {
        await api
            .post('im/v1/push/unregister', {'token': token})
            .timeout(const Duration(seconds: 3));
      }
    } on Object {
      /* The provider also invalidates unregistered tokens. */
    }
  }

  void dispose() {
    disposed = true;
    unawaited(_invoke('silence'));
    calls.removeListener(_callChanged);
    unawaited(_sub?.cancel());
    _channel.setMethodCallHandler(null);
    if (Platform.isAndroid) unawaited(_invoke('stop'));
  }
}
