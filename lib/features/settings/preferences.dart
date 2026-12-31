import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/auth/endpoint.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/im/session.dart';
import 'package:linyu/ui/components.dart';
import 'package:permission_handler/permission_handler.dart';

Widget _caption(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(26, 18, 26, 8),
  child: label(text, color: context.c.muted, size: 13, lines: null),
);

Widget _hint(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(26, 8, 26, 0),
  child: label(text, size: 13, color: context.c.muted, lines: null, height: 1.55),
);

class ServerSettings extends ConsumerStatefulWidget {
  const ServerSettings({super.key});
  @override
  ConsumerState<ServerSettings> createState() => _ServerSettingsState();
}

class _ServerSettingsState extends ConsumerState<ServerSettings> {
  late final current = ref.read(sessionProvider).origin;
  late final address = TextEditingController(text: current);
  bool saving = false;
  String? error;

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    final String next;
    try {
      next = originOf(address.text);
    } on FormatException {
      setState(() => error = '请检查服务器地址和端口');
      return;
    } on ServiceError catch (e) {
      setState(() => error = e.description);
      return;
    }
    if (next == current) {
      setState(() => address.text = current);
      return;
    }
    final ctrl = ref.read(workspaceProvider.notifier);
    bool ready() {
      if (ref.read(callsProvider).active != null) {
        context.toast('请先结束通话');
        return false;
      }
      if (ctrl.current.threads.any((p) => ctrl.sending(p.id))) {
        context.toast('消息正在发送，请稍后再试');
        return false;
      }
      return true;
    }

    if (!ready() ||
        !await confirm(
          context,
          '切换服务器？',
          description: '切换后会退出当前账号。请确认以下地址可信。\n\n$next',
          ok: '切换并退出',
        ) ||
        !mounted) {
      return;
    }
    setState(() => saving = true);
    try {
      await ctrl.persisted;
      if (mounted && ready()) await ref.read(changeServerProvider)(next);
    } on Object catch (e) {
      if (mounted) setState(() => error = e is ServiceError ? e.description : '切换失败，请稍后重试');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final changed = address.text.trim().isNotEmpty && address.text.trim() != current;
    return screen(
      context,
      '服务器设置',
      ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          _caption(context, '服务地址'),
          panel(
            context,
            Padding(
              padding: edge,
              child: TextField(
                controller: address,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                enabled: !saving,
                style: style(15, color: c.ink),
                onChanged: (_) => setState(() => error = null),
                onSubmitted: (_) => unawaited(save()),
                decoration: editorDecoration(context, 'https://').copyWith(
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  suffixIcon: address.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空地址',
                          icon: glyph('close', size: 18, color: c.muted),
                          onPressed: saving
                              ? null
                              : () => setState(() {
                                  address.clear();
                                  error = null;
                                }),
                        ),
                ),
              ),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 8, 26, 0),
              child: label(error!, size: 13, color: c.warningText, lines: null),
            ),
          _hint(context, '切换后需重新登录，本地数据会保留。'),
          gap(14),
          section(context, [
            tile(
              context,
              '恢复默认地址',
              saving
                  ? null
                  : () => setState(() {
                      address.text = defaultService;
                      error = null;
                    }),
              subtitle: defaultService,
              wrapText: true,
              arrow: false,
              color: c.link,
            ),
          ]),
        ],
      ),
      trailing: headerAction(context, '保存', changed && !saving ? save : null, busy: saving),
    );
  }
}

const _previews = {
  AlertPreview.full: '显示发送人和内容',
  AlertPreview.sender: '仅显示发送人',
  AlertPreview.hidden: '隐藏发送人和内容',
};

class NotificationSettings extends ConsumerStatefulWidget {
  const NotificationSettings({super.key});
  @override
  ConsumerState<NotificationSettings> createState() => _NotificationSettingsState();
}

class _NotificationSettingsState extends ConsumerState<NotificationSettings> {
  static const channel = MethodChannel('chat.linyu.mobile/background');
  bool get android => defaultTargetPlatform == TargetPlatform.android;
  late final listener = AppLifecycleListener(onResume: refresh);
  Map<String, String> status = const {};

  @override
  void initState() {
    super.initState();
    listener;
    unawaited(refresh());
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if (!android) return;
    try {
      final value = await channel.invokeMapMethod<String, String>('notificationStatus');
      if (mounted && value != null) setState(() => status = value);
    } on PlatformException {
      // Keep the system settings shortcuts available even without status.
    } on MissingPluginException {
      return;
    }
  }

  Future<void> openSettings([String? type]) async {
    try {
      if (android) {
        await channel.invokeMethod<void>('notificationSettings', type);
        return;
      }
      if (await openAppSettings()) return;
    } on Object {
      // Some systems expose no direct shortcut.
    }
    if (mounted) context.toast('请前往系统设置，找到林语的通知权限');
  }

  Future<void> selectPreview() async {
    final result = await choose(context, '通知预览', [
      option('Eye', _previews[AlertPreview.full]!, value: 'full'),
      option('user', _previews[AlertPreview.sender]!, value: 'sender'),
      option('EyeSlash', _previews[AlertPreview.hidden]!, value: 'hidden'),
    ], selected: ref.read(workspaceProvider).alertPreview.name);
    if (!mounted || result == null) return;
    final ctrl = ref.read(workspaceProvider.notifier);
    ctrl.update(ctrl.current.copyWith(alertPreview: AlertPreview.values.byName(result)));
  }

  Widget previewRow(AlertPreview current) => LayoutBuilder(
    builder: (context, constraints) {
      const title = '通知预览';
      final text = _previews[current]!;
      final scale = MediaQuery.textScalerOf(context);
      // Keep a gap between the two labels and reserve the row insets and chevron.
      final stacked =
          title.length * scale.scale(UiSize.body) + text.length * scale.scale(14) + 76 >
          constraints.maxWidth;
      return tile(
        context,
        title,
        selectPreview,
        end: stacked ? null : label(text, size: 14, color: context.c.muted),
        subtitle: stacked ? text : null,
        wrapText: true,
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final c = context.c;
    Widget setting(
      String title,
      bool value,
      Workspace Function(Workspace) change, {
      String? hint,
    }) => switchTile(context, title, value, () => ctrl.update(change(ctrl.current)), hint: hint);
    Widget sound(String name, String? type) {
      final state = switch (status['app'] == 'off' ? null : status[type]) {
        'off' => '已关闭',
        'silent' => '静音',
        _ => null,
      };
      return Semantics(
        hint: '打开系统通知设置',
        child: tile(
          context,
          name,
          () => openSettings(type),
          wrapText: true,
          end: state == null ? null : label(state, size: 13, color: c.muted),
        ),
      );
    }

    return screen(
      context,
      '通知',
      ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 24),
        children: [
          if (status['app'] == 'off') ...[
            section(context, [
              tile(
                context,
                '系统通知已关闭',
                openSettings,
                subtitle: '前往系统设置，允许林语发送通知',
                color: c.link,
                wrapText: true,
              ),
            ]),
            gap(10),
          ],
          section(context, [
            setting(
              '消息通知',
              w.alerts,
              (v) => v.copyWith(alerts: !v.alerts, callAlerts: v.notifyCalls),
            ),
            setting(
              '通话通知',
              w.notifyCalls,
              (v) => v.copyWith(callAlerts: !v.notifyCalls),
              hint: '控制语音和视频来电提醒',
            ),
            previewRow(w.alertPreview),
          ], indent: 16),
          if (!android) _hint(context, '通话提醒和通知预览仅在应用内生效，后台推送由系统和服务器管理。'),
          if (w.anyAlerts) ...[
            _caption(context, '应用内提醒'),
            section(context, [
              if (w.alerts) ...[
                setting('新消息横幅', w.inAppBanner, (v) => v.copyWith(inAppBanner: !v.inAppBanner)),
                setting('消息提示音', w.messageSound, (v) => v.copyWith(messageSound: !v.messageSound)),
              ],
              if (w.notifyCalls) ...[
                setting('来电铃声', w.callSound, (v) => v.copyWith(callSound: !v.callSound)),
                setting(
                  '来电振动',
                  w.callVibration,
                  (v) => v.copyWith(callVibration: !v.callVibration),
                ),
              ],
            ], indent: 16),
          ] else
            _hint(context, '开启通知后，可设置应用内提醒。'),
          _caption(context, '系统通知设置'),
          section(context, [
            if (android) ...[
              sound('新消息', 'message'),
              sound('语音通话', 'audio'),
              sound('视频通话', 'video'),
            ] else
              sound('林语通知', null),
          ], indent: 16),
        ],
      ),
    );
  }
}
