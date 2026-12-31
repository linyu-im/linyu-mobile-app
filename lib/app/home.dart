import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/chats/inbox.dart';
import 'package:linyu/features/contacts/contacts.dart';
import 'package:linyu/features/drive/drive.dart';
import 'package:linyu/features/moments/feed.dart';
import 'package:linyu/features/profile/profile.dart';
import 'package:linyu/ui/components.dart';

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> {
  int selected = 0;
  static const names = ['消息', '联系人', '过往', '网盘', '我的'];
  static const icons = ['message', 'user', 'moment', 'drive', 'me'];
  final visited = {0};
  @override
  Widget build(BuildContext context) {
    final unread = ref.watch(workspaceProvider.select((s) => s.unread));
    final notice = ref.watch(workspaceProvider.select((s) => s.contactBadge));
    return Scaffold(
      body: SafeArea(
        top: selected != 2,
        child: Column(
          children: [
            Expanded(
              child: IndexedStack(
                index: selected,
                children: [
                  for (int i = 0; i < 5; i++)
                    visited.contains(i)
                        ? [
                            const Inbox(),
                            const Contacts(),
                            const Feed(),
                            Drive(active: selected == 3),
                            const Profile(),
                          ][i]
                        : const SizedBox.shrink(),
                ],
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.c.bg,
                border: Border(top: BorderSide(width: 0, color: context.c.line)),
                boxShadow: context.c.dark
                    ? null
                    : [
                        BoxShadow(
                          color: context.c.shadow,
                          offset: const Offset(0, -3),
                          blurRadius: 14,
                        ),
                      ],
              ),
              child: Material(
                color: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      for (int i = 0; i < 5; i++)
                        Expanded(
                          child: Semantics(
                            selected: i == selected,
                            child: hit(
                              ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 57),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        glyph(
                                          'nav-${icons[i]}${selected == i ? '-fill' : ''}',
                                          size: 24,
                                          color: selected == i ? context.c.accent : context.c.muted,
                                        ),
                                        if (i == 0 && unread > 0 || i == 1 && notice)
                                          Positioned(
                                            top: -4,
                                            right: i == 0 ? -11 : -5,
                                            child: Container(
                                              padding: const EdgeInsets.all(2),
                                              decoration: BoxDecoration(
                                                color: context.c.bg,
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              child: mark(i == 0 ? unread : null, size: 16),
                                            ),
                                          ),
                                      ],
                                    ),
                                    gap(2),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: label(
                                        names[i],
                                        size: 12,
                                        weight: i == selected ? bold : FontWeight.w400,
                                        color: i == selected
                                            ? (context.c.dark ? context.c.accent : context.c.link)
                                            : context.c.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              () => setState(() {
                                selected = i;
                                final ctrl = ref.read(workspaceProvider.notifier);
                                if (i < 2) ctrl.refresh();
                                if (i == 2) ctrl.loadTimeline(null);
                                if (i == 3) ctrl.loadDrive();
                                if (i == 4) {
                                  ctrl.loadProfile();
                                  ctrl.loadTimeline('me');
                                }
                                visited.add(i);
                              }),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
