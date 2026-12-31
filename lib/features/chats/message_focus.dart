import 'package:flutter/material.dart';
import 'package:linyu/ui/components.dart';

/// The extra row before the messages contains the history paging action.
class MessageRows extends SliverChildBuilderDelegate {
  const MessageRows(super.builder, {required super.childCount, required this.onLayout});

  final void Function(int first, int last) onLayout;

  @override
  void didFinishLayout(int firstIndex, int lastIndex) => onLayout(firstIndex, lastIndex);
}

/// The row is the scroll anchor. Keep the time label outside the highlight and
/// paint behind the sender, avatar and bubble without changing their geometry.
class MessageFocus extends StatelessWidget {
  const MessageFocus({
    super.key,
    required this.active,
    required this.outgoing,
    required this.child,
  });

  static const duration = Duration(milliseconds: 1650);
  final bool active;
  final bool outgoing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (active)
          Positioned.fill(top: -4, bottom: -4, child: IgnorePointer(child: _pulse(context))),
        child,
      ],
    );
  }

  Widget _pulse(BuildContext context) {
    final c = context.c;
    final side = outgoing ? Alignment.centerRight : Alignment.centerLeft;
    Widget band(double strength) {
      final peak = (c.dark ? .25 : .31) * strength;
      return DecoratedBox(
        key: const ValueKey('message-focus-row'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: side,
            end: -side,
            colors: [
              c.indicator.withValues(alpha: peak),
              c.indicator.withValues(alpha: peak * .54),
            ],
          ),
        ),
      );
    }

    if (MediaQuery.disableAnimationsOf(context)) return band(1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      builder: (_, t, _) {
        // A single short rise followed by a readable hold and a gradual fade.
        final rise = const Interval(0, .12, curve: Curves.easeOutCubic).transform(t);
        final fade = const Interval(.46, 1, curve: Curves.easeInOut).transform(t);
        return band((.35 + .65 * rise) * (1 - fade));
      },
    );
  }
}
