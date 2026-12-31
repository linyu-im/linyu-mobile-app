import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/routes.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/calls/call_stage.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/features/calls/screen.dart';
import 'package:linyu/features/chats/message_summary.dart';
import 'package:linyu/platform/notifications.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/theme.dart';

class LinyuApp extends ConsumerStatefulWidget {
  const LinyuApp({super.key});
  @override
  ConsumerState<LinyuApp> createState() => _AppState();
}

class _AppState extends ConsumerState<LinyuApp> with WidgetsBindingObserver {
  @override
  Future<bool> didPopRoute() async {
    if (!mounted) return false;
    final calls = ref.read(callsProvider);
    if (calls.minimize()) return true;
    if (calls.active != null && !router.canPop()) return CallStage.moveToBackground();
    return false;
  }

  final router = buildRouter();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  late final ctrl = ref.read(workspaceProvider.notifier);
  late final notices = Notifications(
    ctrl,
    ref.read(callsProvider),
    (id) => unawaited(openAlert(id)),
  );
  Future<void> openAlert(String id) async {
    if (!mounted || id.isEmpty) return;
    if (id == 'returnToCall') {
      ref.read(callsProvider).restore();
      return;
    }
    if (ref.read(callsProvider).coversApp) return;
    if (id == 'requests' || id == 'notices') {
      notices.clear(id);
      unawaited(ctrl.run('viewRequests/$id', () => ctrl.refreshRequests(opened: id)));
      if (router.state.uri.path != '/$id') unawaited(router.push<void>('/$id'));
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) return;
    final current = ctrl.current.peer(id);
    if (current.removed || current.guest) await ctrl.refresh();
    if (!mounted || ref.read(callsProvider).coversApp) return;
    final peer = ctrl.current.peer(id);
    if (peer.removed || peer.guest) {
      ctrl.report('此会话已不可用');
      return;
    }
    if (router.state.uri.path != '/chat/$id') {
      unawaited(router.push<void>('/chat/$id'));
    }
  }

  late final listener = AppLifecycleListener(
    onStateChange: (state) {
      ctrl.foreground = state == AppLifecycleState.resumed;
      if (ctrl.foreground) {
        notices.resume();
        unawaited(ctrl.refresh());
      } else if (state == AppLifecycleState.paused) {
        notices.background();
      }
    },
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    listener;
    notices;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(notices.start());
        unawaited(ctrl.initialize());
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    notices.dispose();
    listener.dispose();
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      workspaceProvider.select(Notifications.shouldRegister),
      (_, enabled) => unawaited(notices.configure(enabled)),
    );
    ref.listen(
      workspaceProvider.select((w) => (w.notifyCalls, w.callSound)),
      (_, _) => notices.updateRingtone(),
    );
    ref.listen(workspaceProvider, (old, next) {
      if (old == null) return;
      for (final item in old.inbox.where((p) => p.unread > 0)) {
        final now = next.peer(item.id);
        if (now.unread == 0 || now.hidden || now.removed || now.muted) notices.clear(item.id);
      }
      if (!ctrl.foreground || !next.alerts || !next.inAppBanner) return;
      final route = router.routeInformationProvider.value.uri.path;
      if (route == '/') return;
      final item = next.newUnreadSince(old, visibleChatId: ctrl.visibleChatId);
      if (item == null) return;
      final last = item.messages.lastOrNull;
      final body = notificationText(
        next.alertPreview,
        item.label,
        last == null ? null : messageSummary(last, workspace: next),
      );
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
            action: SnackBarAction(label: '查看', onPressed: () => router.push('/chat/${item.id}')),
          ),
        );
    });
    ref.listen(statusProvider, (_, msg) {
      if (msg != null) {
        messenger.currentState
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
        Future.microtask(() {
          if (mounted) ref.read(statusProvider.notifier).report(null);
        });
      }
    });
    final dark = ref.watch(workspaceProvider.select((w) => w.dark));
    final c = Colorset(dark);
    return MaterialApp.router(
      routerConfig: router,
      scaffoldMessengerKey: messenger,
      debugShowCheckedModeBanner: false,
      title: '林语',
      theme: mobileTheme(c, reducedMotion: MediaQuery.disableAnimationsOf(context)),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: c.bg,
          systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        ),
        child: ColoredBox(
          color: c.bg,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CallStage(child: child!),
              const CallLayer(),
            ],
          ),
        ),
      ),
    );
  }
}
