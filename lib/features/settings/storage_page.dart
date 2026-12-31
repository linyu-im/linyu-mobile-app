import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/settings/storage_usage.dart';
import 'package:linyu/platform/picker.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});
  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  UsageReport? report;
  bool loading = false, failed = false;
  String? cleaning;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (loading) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final result = await ref.read(storageReaderProvider).measure();
      if (mounted) setState(() => report = result);
    } on Object {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> clean({required bool others}) async {
    final usage = report;
    if (cleaning != null || loading || usage == null) return;
    final ok = await confirm(
      context,
      others ? '清理其他账号的缓存？' : '清理临时缓存？',
      description: others
          ? '将清理其他账号和服务器的聊天缓存（${bytesText(usage.other)}）。下次登录时需重新加载，登录记录、草稿和待发送消息会保留。'
          : '将清理 ${bytesText(usage.cache)} 的临时图片和录音副本。相册原件、聊天记录和草稿会保留。',
      ok: '清理',
      danger: true,
    );
    if (!ok || !mounted || report != usage || loading) return;
    setState(() => cleaning = others ? '其他账号' : '缓存');
    final reader = ref.read(storageReaderProvider);
    try {
      if (others) {
        await reader.clearOtherCaches(usage);
        if (mounted) context.toast('已清理其他账号的聊天缓存');
      } else {
        final bytes = await reader.clearCache(usage);
        if (mounted) context.toast(bytes > 0 ? '已清理 ${bytesText(bytes)}' : '暂无可清理的缓存');
      }
    } on Object {
      if (mounted) context.toast('未能完成清理，请重试');
    } finally {
      if (mounted) {
        setState(() => cleaning = null);
        await refresh();
      }
    }
  }

  Future<void> manage() async {
    final usage = report;
    if (usage == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _ChatStorage(usage)));
    if (mounted) await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = report, disk = data?.disk;
    final busy = loading || cleaning != null;
    Widget card(
      String name,
      int? size,
      String help, {
      String action = '清理',
      VoidCallback? onTap,
      bool accent = false,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: panel(
        context,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label(name, size: 14, weight: medium),
                        gap(3),
                        if (size != null)
                          label(bytesText(size), size: 21, weight: bold, height: 1.25)
                        else if (loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: SizedBox.square(
                              dimension: 15,
                              child: CircularProgressIndicator(strokeWidth: 1.8),
                            ),
                          )
                        else
                          label('暂不可用', color: c.muted, size: 14),
                      ],
                    ),
                  ),
                  if (onTap != null)
                    compactAction(
                      context,
                      action,
                      busy ? null : onTap,
                      busy: cleaning == name,
                      tone: accent ? PillTone.primary : PillTone.secondary,
                    ),
                ],
              ),
              gap(7),
              label(help, lines: null, size: 13, color: c.muted, height: 1.5),
            ],
          ),
        ),
      ),
    );
    return screen(
      context,
      '存储空间',
      RefreshIndicator(
        onRefresh: () async {
          if (!busy) await refresh();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            if (failed) ...[
              gap(12),
              section(context, [
                tile(context, '未能读取存储空间', refresh, end: label('重试', color: c.link), arrow: false),
              ]),
            ] else ...[
              _Overview(data, loading),
              card(
                '缓存',
                data?.cache,
                '超过 24 小时的闲置图片、封面和录音副本。',
                accent: true,
                onTap: (data?.cache ?? 0) > 0 ? () => clean(others: false) : null,
              ),
              card(
                '聊天记录',
                data?.chat,
                '当前账号的本地消息，可按会话清理。',
                action: '管理',
                onTap: (data?.chat ?? 0) > 0 ? manage : null,
              ),
              card('应用资源', disk?.resources, '林语的安装文件、字体、表情和提示音。'),
              card(
                '必要文件',
                disk == null ? null : math.max(0, disk.data - data!.accounted),
                '账号设置、草稿、数据库及使用中的文件。',
              ),
              if (data != null && data.other > 0)
                card('其他账号', data.other, '本机其他账号或服务器的聊天缓存。', onTap: () => clean(others: true)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview(this.report, this.loading);
  final UsageReport? report;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final disk = report?.disk;
    final other = c.dark ? const Color(0xffd4a56b) : const Color(0xffefb450);
    final free = c.dark ? const Color(0xff39414e) : const Color(0xffdce2eb);
    Widget legend(Color color, String name) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        gap(5),
        label(name, size: 12, color: c.muted),
      ],
    );
    final available = disk != null && disk.total > 0;
    final ratio = available ? disk.used / disk.total : 0.0;
    final pct = ratio * 100;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 21, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label('林语已用空间', size: 14, weight: medium),
          gap(3),
          label(
            report == null
                ? '正在计算…'
                : disk == null
                ? '暂不可用'
                : bytesText(disk.used),
            size: 30,
            height: 1.24,
            weight: bold,
          ),
          gap(5),
          label(
            available
                ? '占手机存储空间 ${pct > 0 && pct < 0.1 ? '< 0.1' : pct.toStringAsFixed(1)}%  ·  可用 ${bytesText(disk.free)}'
                : loading
                ? '正在统计本机文件和聊天记录'
                : '未获取到手机容量，仅显示可统计的项目',
            lines: null,
            color: c.muted,
            size: 13,
          ),
          if (loading || available) ...[
            gap(17),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 11,
                child: loading || disk == null
                    ? LinearProgressIndicator(color: c.accent, backgroundColor: free)
                    : LayoutBuilder(
                        builder: (_, box) {
                          final width = box.maxWidth;
                          final appWidth = (width * ratio)
                              .clamp(disk.used == 0 ? 0.0 : math.min(3.0, width), width)
                              .toDouble();
                          final usedWidth = (width * (1 - disk.free / disk.total))
                              .clamp(appWidth, width)
                              .toDouble();
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: appWidth,
                                child: ColoredBox(color: c.accent),
                              ),
                              SizedBox(
                                width: usedWidth - appWidth,
                                child: ColoredBox(color: other),
                              ),
                              Expanded(child: ColoredBox(color: free)),
                            ],
                          );
                        },
                      ),
              ),
            ),
            gap(11),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [legend(c.accent, '林语已用'), legend(other, '其他已用'), legend(free, '剩余可用')],
            ),
          ],
        ],
      ),
    );
  }
}

class _ChatStorage extends ConsumerStatefulWidget {
  const _ChatStorage(this.initial);
  final UsageReport initial;
  @override
  ConsumerState<_ChatStorage> createState() => _ChatStorageState();
}

class _ChatStorageState extends ConsumerState<_ChatStorage> {
  late UsageReport report = widget.initial;
  String? working;

  Future<void> clear(Peer peer) async {
    if (working != null) return;
    final ctrl = ref.read(workspaceProvider.notifier);
    final ok = await confirm(
      context,
      '清理与「${peer.label}」的聊天记录？',
      description: '本机将不再显示该会话的历史消息，未读消息将标为已读。草稿会保留，不影响对方的记录。此操作无法撤销。',
      ok: '清理记录',
      danger: true,
    );
    if (!ok || !mounted) return;
    final now = ctrl.current.peer(peer.id);
    if (now.session != peer.session ||
        now.removed ||
        now.messages.lastOrNull != peer.messages.lastOrNull ||
        now.unread != peer.unread) {
      context.toast('会话已更新，请重新确认');
      return;
    }
    if (ctrl.sending(peer.id) || ctrl.pendingFor(peer.id) != null) {
      context.toast('请先处理该会话中待发送的消息');
      return;
    }
    setState(() => working = peer.id);
    try {
      if (!await ctrl.deleteMessage(peer.id) || !mounted) return;
      await ctrl.persisted;
      if (!mounted) return;
      final next = await ref.read(storageReaderProvider).measure();
      if (mounted) {
        setState(() => report = next);
        context.toast('已清理本机聊天记录');
      }
    } on Object {
      if (mounted) context.toast('请返回存储空间刷新统计');
    } finally {
      if (mounted) setState(() => working = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(workspaceProvider);
    final c = context.c;
    final peers =
        w.threads.where((p) => !p.removed && report.histories.containsKey(p.session)).toList()
          ..sort((a, b) => report.histories[b.session]!.compareTo(report.histories[a.session]!));
    return screen(
      context,
      '聊天记录',
      ListView.separated(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: peers.length + 1,
        separatorBuilder: (_, _) => gap(9),
        itemBuilder: (_, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: label(
                peers.isEmpty ? '暂无可清理的会话' : '选择需要清理的会话。数据库释放的空间可供新消息使用。',
                color: c.muted,
                size: 13,
                lines: null,
              ),
            );
          }
          final p = peers[i - 1];
          return panel(
            context,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  avatar(w, p, 38),
                  gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label(p.label, weight: medium),
                        gap(3),
                        label(bytesText(report.histories[p.session]!), size: 13, color: c.muted),
                      ],
                    ),
                  ),
                  compactAction(
                    context,
                    '清理',
                    working == null ? () => clear(p) : null,
                    busy: working == p.id,
                    tone: PillTone.secondary,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
