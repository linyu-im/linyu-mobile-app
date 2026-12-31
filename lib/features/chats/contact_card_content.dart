import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/contact_card.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/people.dart';

/// The whole chat bubble opens the profile. The confirmation preview is inert.
class ContactCardContent extends ConsumerWidget {
  const ContactCardContent({
    super.key,
    required this.workspace,
    required this.message,
    this.preview = false,
  });

  final Workspace workspace;
  final Message message;
  final bool preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final person = workspace.peer(message.card!);
    final name = publicCardName(message, person);
    final account = person.removed ? '' : person.account.trim();
    final portrait = person.removed
        ? ref.watch(cardAvatarProvider(person.id)).asData?.value ?? ''
        : person.avatarUrl;
    final identity = person.copyWith(name: name, remark: '', avatarUrl: portrait);
    return SizedBox(
      width: preview ? double.infinity : 204,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(child: avatar(workspace, identity, 44)),
              gap(11),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(name, size: 16, color: c.ink, weight: bold, lines: 2),
                    if (account.isNotEmpty) ...[
                      gap(3),
                      label('林语号 $account', size: 12.5, color: c.muted),
                    ],
                  ],
                ),
              ),
            ],
          ),
          gap(12),
          line(context),
          gap(8),
          Row(
            children: [
              glyph('contact', size: 16, color: c.muted),
              gap(5),
              Expanded(child: label('个人名片', size: 12, color: c.muted)),
              if (!preview) glyph('right-arrow', size: 14, color: c.muted),
            ],
          ),
        ],
      ),
    );
  }
}
