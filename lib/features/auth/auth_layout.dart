import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:linyu/ui/components.dart';

class AuthWordmark extends StatelessWidget {
  const AuthWordmark({super.key, this.width = 142});

  final double width;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/paper/linyu-wordmark.png',
    semanticLabel: 'linyu，林语',
    color: context.c.dark ? const Color(0xff93c5ff) : null,
    width: width,
    height: width * 786 / 2001,
    filterQuality: FilterQuality.medium,
  );
}

/// Only this viewport responds to the IME. Text edits and focus changes do not
/// control its geometry, and switching keyboard types doesn't resize the form.
class LoginLayout extends StatefulWidget {
  const LoginLayout({
    super.key,
    required this.toolbar,
    required this.title,
    required this.form,
    required this.actions,
    required this.consent,
  });

  final Widget toolbar, title, form;
  final Widget actions, consent;

  @override
  State<LoginLayout> createState() => _LoginLayoutState();
}

class _LoginLayoutState extends State<LoginLayout> {
  double _keyboard = 0;
  Timer? _pendingClose;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    // Some secure keyboards briefly report zero while replacing the IME.
    // Only defer abrupt disappearance. Follow normal closing frames directly.
    if (inset == 0 && _keyboard >= 150) {
      _pendingClose ??= Timer(const Duration(milliseconds: 48), () {
        _pendingClose = null;
        setState(() => _keyboard = 0);
      });
      return;
    }
    _pendingClose?.cancel();
    _pendingClose = null;
    _keyboard = inset;
  }

  @override
  void dispose() {
    _pendingClose?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.viewPaddingOf(context);
    final top = math.max(safe.top, MediaQuery.paddingOf(context).top);
    final keyboard = _keyboard;
    final bottom = math.max(safe.bottom, MediaQuery.paddingOf(context).bottom);
    final visible = math.max(0.0, size.height - math.max(keyboard, bottom));
    final width = math.min(size.width - safe.horizontal, 540.0);
    final height = size.height - (bottom >= 40 ? bottom : 0);
    final small = height < 740;
    final gutter = width * (width < 360 ? .065 : .09);

    // Use the system animation directly, reaching a plateau before the varying
    // candidate/secure keyboard rows. Never start another animation per frame.
    final open = (keyboard / (size.height * .26).clamp(110.0, 218.0)).clamp(0.0, 1.0);
    final expanded = math.min(
      (height * .345).clamp(0.0, width * .82),
      math.max(top + 106, height - (small ? 440 : 500)),
    );
    final collapsed = math.min(expanded, math.max(top + 54, size.height * .58 - 371));
    final cover = expanded + (collapsed - expanded) * open;
    final padding = small ? 17.0 - 9 * open : 27.0;
    const footer = 44.0;
    final bodyHeight = math.max(0.0, visible - cover - padding - footer - 10);
    final sky = c.dark ? const Color(0xff162438) : const Color(0xffe3efff);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: c.bg,
      ),
      child: Scaffold(
        backgroundColor: c.bg,
        resizeToAvoidBottomInset: false,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: SafeArea(
            top: false,
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                height: visible,
                child: SingleChildScrollView(
                  primary: false,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  child: ColoredBox(
                    color: sky,
                    child: Column(
                      children: [
                        SizedBox(
                          height: cover,
                          child: _BrandHeader(
                            top: top,
                            expanded: expanded,
                            gutter: gutter,
                            open: open,
                            toolbar: widget.toolbar,
                            roomy: collapsed >= top + 150,
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.bg,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                            boxShadow: [
                              BoxShadow(
                                color: c.shadow,
                                blurRadius: 14,
                                offset: const Offset(0, -3),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(gutter, padding, gutter, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(minHeight: bodyHeight),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _Reveal(factor: small ? 1 - open : 1, child: widget.title),
                                      widget.form,
                                      _Reveal(factor: 1 - open, child: widget.actions),
                                    ],
                                  ),
                                ),
                                Center(child: widget.consent),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({required this.factor, required this.child});
  final double factor;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Align(
      heightFactor: factor,
      alignment: Alignment.topCenter,
      child: ExcludeFocus(
        excluding: factor == 0,
        child: IgnorePointer(
          ignoring: factor == 0,
          child: Opacity(opacity: factor, child: child),
        ),
      ),
    ),
  );
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({
    required this.top,
    required this.expanded,
    required this.gutter,
    required this.open,
    required this.toolbar,
    required this.roomy,
  });

  final double top, expanded, gutter, open;
  final Widget toolbar;
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final dark = context.c.dark;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        final fade = roomy ? 1.0 : 1 - open;
        final artworkHeight = math.min(w * .8, expanded + 66);
        final brandWidth = math.min(w * .365, 142.0);

        // A short header has no room for both the illustration and the settings button.
        final tight = expanded - top < 155;
        final center = tight ? top + (expanded - top) * .36 : expanded * .5 + 2;
        final scale = 1 - (roomy ? .1 : .42) * open;
        final mid = roomy ? center - (expanded - h) * .35 : center + (top + 24 - center) * open;
        final left = tight ? (w - brandWidth * scale) / 2 : gutter - 6;
        final brandHeight = brandWidth * 786 / 2001;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (!tight)
              Positioned(
                left: 0,
                right: 0,
                top: expanded + 44 - artworkHeight - (expanded - h) * .35,
                height: artworkHeight,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: fade,
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.white],
                        stops: [0, .19],
                      ).createShader(rect),
                      child: _loginArt(dark),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: left,
              top: mid - brandHeight / 2,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.centerLeft,
                child: AuthWordmark(width: brandWidth),
              ),
            ),
            Positioned(
              left: tight ? w * .29 : gutter,
              top: mid + brandHeight / 2 + 8 - open * 7,
              width: w * .42,
              child: Opacity(
                opacity: fade,
                child: FittedBox(
                  alignment: tight ? Alignment.center : Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '简单连接 · 高效沟通',
                    style: style(
                      13,
                      height: 22 / 13,
                      color: dark ? const Color(0xffc8dcf8) : const Color(0xff566f8e),
                    ).copyWith(letterSpacing: 1.45),
                  ),
                ),
              ),
            ),
            Positioned(left: 0, right: 0, top: top, child: toolbar),
          ],
        );
      },
    );
  }
}

Widget _loginArt(bool dark) {
  final art = Image.asset(
    'assets/paper/dialogue.png',
    fit: BoxFit.fill,
    excludeFromSemantics: true,
  );
  if (!dark) return art;
  // Extract specular highlights separately from the blue glass. The clamp
  // between passes keeps highlights bright against the night sky.
  // dart format off
  return ColorFiltered(
    colorFilter: const ColorFilter.matrix([
      .62, 0, .29, 0, 14,
      .73, .22, .44, 0, 21,
      .86, .46, .67, 0, 31,
      0, 0, 0, 1, 0,
    ]),
    child: ColorFiltered(
      colorFilter: const ColorFilter.matrix([
        7, 0, 0, 0, -1645,
        0, -1, 1, 0, 0,
        -1, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
      ]),
      child: art,
    ),
  );
  // dart format on
}
