import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/calls/call_view.dart';
import 'package:linyu/features/calls/call_window.dart';
import 'package:linyu/features/calls/controller.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

Future<void> chooseCall(BuildContext context, WidgetRef ref, String id) async {
  final choice = await choose(context, '通话', [option('phone', '语音通话'), option('video', '视频通话')]);
  if (choice == null || !context.mounted) return;
  final ctrl = ref.read(workspaceProvider.notifier);
  final calls = ref.read(callsProvider);
  final selected = <String>{};
  if (ctrl.current.peer(id).group) {
    if (!await ctrl.loadGroup(id) || !context.mounted) return;
    final w = ctrl.current;
    final members = w.peer(id).members!.where((e) => e != 'me' && e != ctrl.api.userId).toList();
    if (members.isEmpty) {
      ctrl.report('群内暂无其他成员');
      return;
    }
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: Column(
            children: [
              label('邀请成员', weight: bold),
              Expanded(
                child: ListView(
                  children: [
                    for (final m in members)
                      CheckboxListTile(
                        secondary: avatar(w, w.peer(m), 40),
                        title: label(w.peer(id).memberLabel(w.peer(m))),
                        value: selected.contains(m),
                        onChanged: (v) => update(() {
                          if (v == true) {
                            selected.add(m);
                          } else {
                            selected.remove(m);
                          }
                        }),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: pill(
                  ctx,
                  '发起$choice（${selected.length}）',
                  selected.isEmpty ? null : () => Navigator.pop(ctx, true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  await calls.dial(ctrl.current.peer(id), choice == '视频通话', selected.toList());
}

class CallLayer extends ConsumerWidget {
  const CallLayer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.watch(callsProvider);
    final w = ref.watch(workspaceProvider);
    return ListenableBuilder(
      listenable: calls,
      builder: (context, _) {
        final call = calls.active;
        if (call == null) return const SizedBox.shrink();
        final p = w.peer(call.id);
        final room = call.room;
        final remotes = room?.remoteParticipants.values.toList() ?? [];
        final tracks = call.remoteVideo;
        final preview = call.preview;
        final time = call.elapsed.elapsed;
        final status = switch (call.phase) {
          Phase.incoming => '邀请你加入通话',
          Phase.connecting => '正在连接…',
          Phase.waiting => '等待对方接听…',
          Phase.talking =>
            room?.connectionState == lk.ConnectionState.reconnecting
                ? '正在重新连接…'
                : '${two(time.inMinutes)}:${two(time.inSeconds % 60)}',
        };
        return Offstage(
          offstage: call.nativeWindow && call.minimized,
          child: CallWindow(
            key: ObjectKey(call),
            floating: !call.coversApp,
            video: call.video,
            onRestore: calls.restore,
            child: CallView(
              call: call,
              onMinimize: calls.minimize,
              onSwap: calls.preferLocal,
              name: p.label,
              status: status,
              portrait: (size) => avatar(w, p, size),
              members: [
                if (call.group)
                  for (final person in remotes) avatar(w, w.peer(person.identity), 34),
              ],
              remote: [
                for (final track in tracks)
                  lk.VideoTrackRenderer(track, key: ObjectKey(track), fit: lk.VideoViewFit.cover),
              ],
              local: preview == null
                  ? null
                  : lk.VideoTrackRenderer(
                      preview,
                      key: ObjectKey(preview),
                      fit: lk.VideoViewFit.cover,
                    ),
              onEnd: () => unawaited(calls.end()),
              onAnswer: (only) => unawaited(calls.answer(listenOnly: only)),
              onControl: (key) => unawaited(calls.control(key)),
            ),
          ),
        );
      },
    );
  }
}
