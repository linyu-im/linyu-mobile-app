import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

class RecycleBin extends ConsumerStatefulWidget {
  const RecycleBin({super.key});
  @override
  ConsumerState<RecycleBin> createState() => _RecycleBinState();
}

class _RecycleBinState extends ConsumerState<RecycleBin> {
  final selected = <String>{};
  bool selecting = false;
  bool busy = false;
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  void exitSelection() => setState(() {
    selecting = false;
    selected.clear();
  });

  void toggleItem(RecycleItem item) => setState(() {
    selecting = true;
    if (!selected.add(item.id)) selected.remove(item.id);
  });

  bool expired(RecycleItem item) => !(item.expiresAt?.isAfter(DateTime.now()) ?? true);

  Future<void> operate(RecycleAction action, List<RecycleItem> items) async {
    if (busy || items.isEmpty) return;
    final restore = action == RecycleAction.restore;
    final clearing = action == RecycleAction.clear;
    final subject = items.length == 1 ? '「${items.single.file.name}」' : '选中的 ${items.length} 项';
    final verb = clearing
        ? '清空'
        : restore
        ? '还原'
        : '彻底删除';
    final confirmed = await confirm(
      context,
      clearing ? '清空回收站？' : '$verb$subject？',
      description: clearing
          ? '回收站中的所有文件和文件夹都将被永久删除，无法恢复。'
          : restore
          ? '将还原到原位置。原文件夹不存在时，将放回云盘根目录。'
          : '删除后将无法恢复。',
      ok: verb,
      danger: !restore,
    );
    if (!confirmed || !mounted || busy) return;
    // The item may have expired while the confirmation dialog was open.
    if (restore && items.any(expired)) {
      setState(() {});
      context.toast('所选内容已过期，无法还原');
      return;
    }
    setState(() => busy = true);
    final ok = await ref
        .read(workspaceProvider.notifier)
        .changeRecycle(action, clearing ? const [] : [for (final item in items) item.id]);
    if (!mounted) return;
    // Reconcile with the server even if another device already handled these items.
    ref.invalidate(recycleProvider);
    setState(() {
      busy = false;
      selecting = false;
      selected.clear();
    });
    if (ok) {
      context.toast(clearing ? '已清空回收站' : '已$verb ${items.length} 项');
    }
  }

  Future<void> options(RecycleItem item) async {
    final result = await choose(context, item.file.name, [
      if (!expired(item)) option('ArrowCounterClockwise', '还原'),
      option('trash', '彻底删除', danger: true),
    ]);
    if (!mounted || result == null) return;
    await operate(result == '还原' ? RecycleAction.restore : RecycleAction.delete, [item]);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(recycleProvider);
    final c = context.c;
    final items = data.asData?.value ?? const <RecycleItem>[];
    final chosen = items.where((item) => selected.contains(item.id)).toList();
    final all = chosen.length == items.length;
    final locked = busy || data.isLoading;
    return PopScope(
      canPop: !selecting && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy && selecting) exitSelection();
      },
      child: screen(
        context,
        '回收站',
        Column(
          children: [
            if (busy) const LinearProgressIndicator(minHeight: 2),
            if (items.isNotEmpty)
              ColoredBox(
                color: c.dark ? c.panel : c.pinned,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: label(
                          selecting ? '已选 ${chosen.length} 项' : '最近删除 · ${items.length} 项',
                          size: 13,
                          color: c.muted,
                        ),
                      ),
                      TextButton(
                        onPressed: locked
                            ? null
                            : () {
                                if (!selecting) {
                                  operate(RecycleAction.clear, items);
                                  return;
                                }
                                setState(() {
                                  selected.clear();
                                  if (!all) selected.addAll(items.map((e) => e.id));
                                });
                              },
                        child: label(
                          selecting ? (all ? '取消全选' : '全选') : '清空回收站',
                          size: 13,
                          color: locked
                              ? c.muted
                              : selecting
                              ? c.link
                              : c.danger,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: data.when(
                skipLoadingOnRefresh: false,
                loading: () => const Center(child: CircularProgressIndicator.adaptive()),
                error: (e, _) => Center(
                  child: SingleChildScrollView(
                    child: empty(
                      context,
                      '回收站加载失败',
                      art: EmptyArt.recycle,
                      description: problem(e),
                      actionLabel: '重新加载',
                      onAction: () => ref.invalidate(recycleProvider),
                    ),
                  ),
                ),
                data: (entries) => RefreshIndicator(
                  onRefresh: () async {
                    if (busy || selecting) return;
                    try {
                      ref.invalidate(recycleProvider);
                      await ref.read(recycleProvider.future);
                    } on Object {
                      // The provider exposes the error and a retry action above.
                    }
                  },
                  child: entries.isEmpty
                      ? contentList(
                          physics: const AlwaysScrollableScrollPhysics(),
                          emptyState: empty(
                            context,
                            '回收站为空',
                            art: EmptyArt.recycle,
                            description: '删除的文件和文件夹会暂时保留在这里',
                          ),
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) => line(context, start: 16, end: 16),
                          itemBuilder: (_, index) => itemRow(entries[index], locked),
                        ),
                ),
              ),
            ),
          ],
        ),
        plain: true,
        footer: selecting && items.isNotEmpty ? selectionBar(chosen, locked) : null,
        trailing: items.isEmpty && !selecting
            ? null
            : inlineAction(
                context,
                selecting ? '取消' : '选择',
                locked
                    ? null
                    : selecting
                    ? exitSelection
                    : () => setState(() => selecting = true),
              ),
      ),
    );
  }

  Widget selectionBar(List<RecycleItem> chosen, bool locked) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        line(context),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: locked || chosen.isEmpty
                      ? null
                      : () => operate(RecycleAction.delete, chosen),
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  child: label('彻底删除', size: 14),
                ),
              ),
              gap(12),
              Expanded(
                child: pill(
                  context,
                  '还原',
                  locked || chosen.isEmpty || chosen.any(expired)
                      ? null
                      : () => operate(RecycleAction.restore, chosen),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget itemRow(RecycleItem item, bool locked) {
    final c = context.c;
    final checked = selected.contains(item.id);
    return Semantics(
      selected: selecting ? checked : null,
      child: hit(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              fileIcon(item.file, 36),
              gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(item.file.name, weight: medium, lines: 2),
                    gap(4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        if (!item.file.directory) label(item.file.size, size: 12, color: c.muted),
                        if (item.deletedAt case final date?)
                          label('${date.month}月${date.day}日删除', size: 12, color: c.muted),
                        if (item.expiresAt case final end?)
                          label(
                            remaining(end),
                            size: 12,
                            color: end.difference(DateTime.now()).inDays < 1
                                ? c.warningText
                                : c.muted,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              gap(10),
              if (selecting)
                glyph(
                  checked ? 'CheckCircle-fill' : 'circle',
                  color: checked ? c.accent : c.muted,
                  size: 21,
                )
              else
                toolGlyph('more', size: 21, color: c.muted),
            ],
          ),
        ),
        locked
            ? null
            : selecting
            ? () => toggleItem(item)
            : () => options(item),
        onLong: locked ? null : () => toggleItem(item),
      ),
    );
  }

  String remaining(DateTime end) {
    final left = end.difference(DateTime.now());
    if (left <= Duration.zero) return '已过期';
    if (left.inDays > 0) return '${left.inDays} 天后过期';
    if (left.inHours > 0) return '${left.inHours} 小时后过期';
    return '${left.inMinutes < 1 ? 1 : left.inMinutes} 分钟后过期';
  }
}
