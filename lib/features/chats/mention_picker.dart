import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

/// Keep the roster order, but refresh portraits that arrive after the sheet opens.
Future<String?> showMentionPicker(BuildContext context, Map<String, String> names) {
  final members = names.keys.toList();
  final seen = <String>{};
  final duplicates = {
    for (final name in names.values)
      if (!seen.add(name)) name,
  };
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.c.raised,
    builder: (sheet) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .64),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            label('提醒谁', weight: bold, size: UiSize.title),
            gap(14),
            line(sheet),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 5),
                itemCount: members.length,
                separatorBuilder: (_, _) => line(sheet, start: 64, end: 16),
                itemBuilder: (_, index) => Consumer(
                  builder: (context, ref, _) {
                    final id = members[index], name = names[id]!;
                    final w = ref.watch(workspaceProvider);
                    final peer = w.peer(id);
                    return hit(
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Row(
                          children: [
                            ExcludeSemantics(child: avatar(w, peer, 36)),
                            gap(12),
                            Expanded(
                              child: label(
                                duplicates.contains(name) ? '$name（${peer.handle}）' : name,
                                weight: medium,
                                lines: 2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      () => Navigator.pop(sheet, id),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
