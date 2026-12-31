import 'package:flutter/material.dart';
import 'package:linyu/ui/components.dart';

/// A null result dismisses the sheet. An empty handle starts a fresh sign-in.
Future<String?> pickAccount(
  BuildContext context, {
  required List<String> accounts,
  required String current,
  required Future<void> Function(String) forget,
}) {
  final names = accounts.toList();
  var selected = current;
  var saving = false;
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: context.c.raised,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheet) => StatefulBuilder(
      builder: (ctx, refresh) {
        final c = ctx.c;
        Future<void> remove(String name) async {
          final confirmed = await confirm(
            ctx,
            '移除登录记录？',
            description: '仅从本机移除「$name」的登录记录，账号和聊天记录会保留。',
            ok: '移除',
          );
          if (!confirmed || !ctx.mounted) return;
          refresh(() => saving = true);
          try {
            await forget(name);
            if (!ctx.mounted) return;
            names.remove(name);
            if (names.isEmpty) {
              Navigator.pop(ctx);
              return;
            }
            if (selected == name) selected = names.first;
          } on Object {
            if (ctx.mounted) ctx.toast('移除失败，请检查本机存储后重试');
          } finally {
            if (ctx.mounted) refresh(() => saving = false);
          }
        }

        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: label('最近登录', size: 17, weight: bold, color: c.ink),
              ),
              gap(16),
              line(ctx),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .45),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: names.length,
                  separatorBuilder: (_, _) => line(ctx, start: 68, end: 20),
                  itemBuilder: (_, i) {
                    final name = names[i];
                    final active = selected == name;
                    return ListTile(
                      contentPadding: const EdgeInsets.only(left: 20, right: 9),
                      minTileHeight: 64,
                      horizontalTitleGap: 12,
                      leading: CircleAvatar(
                        radius: 18,
                        backgroundColor: active ? c.tint : c.control,
                        child: glyph('auth-User', size: 20, color: active ? c.link : c.icon),
                      ),
                      title: label(name, size: 16, weight: bold, color: c.ink),
                      selected: active,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (active) glyph('check', size: 19, color: c.link),
                          gap(4),
                          tool(
                            ctx,
                            'close',
                            '移除 $name',
                            saving ? null : () => remove(name),
                            size: 17,
                            color: c.muted,
                          ),
                        ],
                      ),
                      onTap: saving ? null : () => Navigator.pop(ctx, name),
                    );
                  },
                ),
              ),
              line(ctx),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 54),
                  foregroundColor: c.link,
                ),
                onPressed: saving ? null : () => Navigator.pop(ctx, ''),
                child: label('使用其他账号', size: 15, weight: bold, color: c.link),
              ),
            ],
          ),
        );
      },
    ),
  );
}
