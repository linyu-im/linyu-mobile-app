import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:linyu/features/auth/auth_layout.dart';
import 'package:linyu/ui/brand.dart';
import 'package:linyu/ui/components.dart';

class AccountProgress extends StatefulWidget {
  const AccountProgress.restoring({super.key}) : message = '正在连接林语', quietStart = true;
  const AccountProgress.signingIn({super.key}) : message = '正在登录', quietStart = false;
  const AccountProgress.signingOut({super.key}) : message = '正在退出', quietStart = false;

  final String message;
  final bool quietStart;

  @override
  State<AccountProgress> createState() => _AccountProgressState();
}

class _AccountProgressState extends State<AccountProgress> {
  Timer? _reveal;

  @override
  void initState() {
    super.initState();
    // Fast restores usually finish before a status label is useful.
    if (widget.quietStart) {
      _reveal = Timer(const Duration(milliseconds: 800), () => setState(() => _reveal = null));
    }
  }

  @override
  void dispose() {
    _reveal?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final surface = c.dark ? c.bg : const Color(0xfff8fbff);
    final overlay = c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
    final size = MediaQuery.sizeOf(context);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlay.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: surface,
        ),
        child: Scaffold(
          backgroundColor: surface,
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (size.height / 2 - bottom > 260)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: size.height * .42,
                  child: _Signature(bottom: bottom + (size.height * .064).clamp(32.0, 68.0)),
                ),
              // Match the native center exactly, including the system insets.
              Center(
                child: Semantics(label: '林语', image: true, child: const LinyuMark()),
              ),
              Positioned(
                top: size.height / 2 + 60,
                left: 16,
                right: 16,
                child: AnimatedSwitcher(
                  duration: reduce ? Duration.zero : const Duration(milliseconds: 140),
                  child: _reveal != null
                      ? null
                      : Semantics(
                          liveRegion: true,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(child: label(widget.message, size: 14, color: c.muted)),
                              if (!reduce) ...[gap(8), const _Signal()],
                            ],
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Signature extends StatelessWidget {
  const _Signature({required this.bottom});

  final double bottom;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget wash(Alignment center, Color color) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(center: center, radius: .98, colors: [color, color.withAlpha(0)]),
      ),
    );
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        tween: Tween(begin: 0, end: 1),
        curve: Curves.easeOut,
        builder: (_, value, child) => Opacity(opacity: value, child: child),
        child: Stack(
          fit: StackFit.expand,
          children: [
            wash(
              const Alignment(-.95, 1.38),
              c.dark ? const Color(0x2114c8e0) : const Color(0x240ad5ef),
            ),
            wash(
              const Alignment(.96, 1.3),
              c.dark ? const Color(0x2a165cff) : const Color(0x24276aff),
            ),
            Positioned(
              bottom: bottom,
              left: 16,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AuthWordmark(width: 82),
                  gap(10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '简单连接 · 高效沟通',
                      style: style(12, color: c.muted).copyWith(letterSpacing: 1.6),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Signal extends StatefulWidget {
  const _Signal();

  @override
  State<_Signal> createState() => _SignalState();
}

class _SignalState extends State<_Signal> with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 1120))
    ..repeat();

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _wave,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; ++i)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.6),
            child: Transform.translate(
              offset: Offset(
                0,
                -2.4 * math.max(0, math.sin((_wave.value - i * .14) * 2 * math.pi)),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.c.accent.withValues(alpha: .5 + i * .22),
                ),
                child: const SizedBox.square(dimension: 4),
              ),
            ),
          ),
      ],
    ),
  );
}
