import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:linyu/ui/components.dart';

class AuthActions extends StatelessWidget {
  const AuthActions({required this.recover, required this.register, super.key});
  final VoidCallback recover, register;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final height = MediaQuery.sizeOf(context).height;
    final small = height < 740;
    Widget shortcut(String icon, String title, Color color, VoidCallback tap) => InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: tap,
      child: SizedBox(
        width: 88,
        child: Column(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: c.dark ? c.tint : color,
              child: glyph(icon, size: 24, color: c.dark ? c.link : Colors.white),
            ),
            gap(small ? 4 : 7),
            label(title, size: 13, color: c.muted, lines: null, align: TextAlign.center),
          ],
        ),
      ),
    );
    return Column(
      children: [
        gap(small ? 0 : (8 + (height - 852) * .28).clamp(0.0, 24.0)),
        Row(
          children: [
            Expanded(child: Divider(color: c.line)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: label('账号服务', size: 13, color: c.muted, height: 20 / 13),
            ),
            Expanded(child: Divider(color: c.line)),
          ],
        ),
        gap(small ? 9 : 19),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            shortcut('auth-Key', '找回密码', const Color(0xff40b3e9), recover),
            shortcut('auth-UserPlus', '注册账号', const Color(0xff388cf6), register),
          ],
        ),
      ],
    );
  }
}

class AuthSubmit extends StatelessWidget {
  const AuthSubmit(this.title, {required this.onPressed, super.key});
  final String title;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: context.c.dark
        ? BoxDecoration(color: context.c.primaryFill, borderRadius: BorderRadius.circular(28))
        : const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(28)),
            gradient: LinearGradient(
              begin: Alignment(-1, -.25),
              end: Alignment(1, .25),
              colors: [Color(0xff459fff), Color(0xff197afa)],
              stops: [0, .8],
            ),
            boxShadow: [
              BoxShadow(
                color: Color(0x491472ee),
                blurRadius: 16,
                offset: Offset(0, 6),
                spreadRadius: -6,
              ),
            ],
          ),
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white70,
        disabledBackgroundColor: Colors.transparent,
        backgroundColor: Colors.transparent,
        minimumSize: const Size(0, 52),
        shape: const StadiumBorder(),
      ),
      child: Text(
        title,
        style: style(16, weight: bold).copyWith(letterSpacing: title.length == 2 ? 2 : .5),
      ),
    ),
  );
}

class PaperField extends StatefulWidget {
  const PaperField(
    this.controller,
    this.caption,
    this.hint, {
    required this.enabled,
    this.type = TextInputType.text,
    this.secret = false,
    this.send,
    this.showAccounts,
    this.icon,
    this.focus,
    this.nextFocus,
    this.onSubmit,
    this.onChanged,
    super.key,
  });
  final TextEditingController controller;
  final String caption;
  final String hint;
  final bool enabled;
  final TextInputType type;
  final bool secret;
  final Widget? send;
  final VoidCallback? showAccounts;
  final String? icon;
  final FocusNode? focus;
  final FocusNode? nextFocus;
  final VoidCallback? onSubmit;
  final VoidCallback? onChanged;

  @override
  State<PaperField> createState() => _PaperFieldState();
}

class _PaperFieldState extends State<PaperField> {
  final _ownFocus = FocusNode();
  FocusNode get focus => widget.focus ?? _ownFocus;
  bool obscure = true;

  @override
  void dispose() {
    _ownFocus.dispose();
    super.dispose();
  }

  Widget trailing(Colorset c) {
    if (widget.secret) {
      final button = tool(
        context,
        obscure ? 'EyeSlash' : 'Eye',
        '${obscure ? '显示' : '隐藏'}${widget.caption}',
        widget.enabled ? () => setState(() => obscure = !obscure) : null,
        size: 21,
        color: c.muted,
      );
      if (widget.icon != null) return button;
      return ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        child: button,
        builder: (_, value, child) => value.text.isEmpty ? const SizedBox.shrink() : child!,
      );
    }
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        if (value.text.isEmpty || !focus.hasFocus) return const SizedBox.shrink();
        return Semantics(
          label: '清空${widget.caption}',
          child: IconButton(
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            icon: CircleAvatar(
              radius: 9,
              backgroundColor: c.muted.withValues(alpha: .65),
              child: glyph('close', size: 13, color: c.bg),
            ),
            onPressed: !widget.enabled
                ? null
                : () {
                    widget.controller.clear();
                    widget.onChanged?.call();
                    focus.requestFocus();
                  },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final inputStyle = style(16, color: c.ink, height: 1.5);
    return ListenableBuilder(
      listenable: focus,
      child: Semantics(
        label: widget.caption,
        child: TextField(
          key: ValueKey(widget.caption),
          focusNode: focus,
          controller: widget.controller,
          enabled: widget.enabled,
          obscureText: widget.secret && obscure,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: widget.type,
          cursorColor: c.accent,
          style: inputStyle,
          strutStyle: StrutStyle.fromTextStyle(inputStyle, forceStrutHeight: true),
          inputFormatters: widget.type == TextInputType.number
              ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)]
              : null,
          textInputAction: widget.nextFocus != null ? TextInputAction.next : TextInputAction.done,
          // Keep the platform connection open across fields, even with inline actions.
          onEditingComplete: () {
            if (widget.nextFocus != null) {
              widget.nextFocus!.requestFocus();
            } else {
              widget.onSubmit?.call();
            }
          },
          onChanged: (_) => widget.onChanged?.call(),
          scrollPadding: const EdgeInsets.symmetric(vertical: 10),
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: inputStyle.copyWith(
              fontSize: widget.icon == null ? 16 : 15,
              color: c.dark ? c.muted : const Color(0xff808da0),
            ),
            isDense: true,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
      ),
      builder: (context, input) {
        final active = focus.hasFocus;
        return TextFieldTapRegion(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            constraints: const BoxConstraints(minHeight: 52),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.icon == null ? 14 : 12),
              color: c.dark ? c.control : c.bg,
              border: Border.all(
                color: active
                    ? c.indicator
                    : c.dark
                    ? c.line
                    : const Color(0xffd9e1eb),
              ),
              boxShadow: active
                  ? [BoxShadow(color: c.accent.withValues(alpha: .07), spreadRadius: 3)]
                  : const [],
            ),
            child: Row(
              children: [
                if (widget.icon == null)
                  gap(16)
                else
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.enabled ? focus.requestFocus : null,
                    child: SizedBox.square(
                      dimension: 45,
                      child: Center(
                        child: glyph(widget.icon!, size: 21, color: active ? c.accent : c.icon),
                      ),
                    ),
                  ),
                Expanded(child: input!),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  // Reserve the full hit target even before the first character.
                  child:
                      widget.send ??
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (active || widget.showAccounts == null)
                            SizedBox.square(dimension: 44, child: trailing(c)),
                          if (widget.showAccounts != null)
                            tool(
                              context,
                              'CaretDown',
                              '切换账号',
                              widget.enabled ? widget.showAccounts : null,
                              size: 19,
                              color: c.muted,
                            ),
                        ],
                      ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PolicyConsent extends StatelessWidget {
  const PolicyConsent({required this.agreed, required this.toggle, super.key});
  final bool agreed;
  final VoidCallback? toggle;
  static const _channel = MethodChannel('chat.linyu.mobile/policies');

  Future<void> _open(BuildContext context, String policy) async {
    try {
      if (await _channel.invokeMethod<bool>(policy) == true) return;
    } on PlatformException {
      // Offer a copyable address on devices without a browser.
    } on MissingPluginException {
      // Widget tests and unsupported platforms have no native handler.
    }
    if (context.mounted) {
      await appDialog(
        context,
        '请在浏览器中打开',
        ok: '关闭',
        body: SelectableText(
          'https://linyu.chat/$policy',
          style: style(14, color: context.c.link),
          textAlign: TextAlign.center,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final size = MediaQuery.sizeOf(context).width < 350 ? 12.0 : 13.0;
    Widget link(String text, String page) => InkWell(
      onTap: () => _open(context, page),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          widthFactor: 1,
          child: label(text, size: size, color: c.link),
        ),
      ),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          checked: agreed,
          child: InkWell(
            onTap: toggle,
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  glyph(
                    agreed ? 'CheckCircle-fill' : 'circle',
                    size: 18,
                    color: agreed ? c.accent : c.muted.withValues(alpha: .65),
                  ),
                  gap(7),
                  label('已阅读并同意', size: size, color: c.muted),
                ],
              ),
            ),
          ),
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            link('《用户协议》', 'terms'),
            label('和', size: size, color: c.muted),
            link('《隐私政策》', 'privacy'),
          ],
        ),
      ],
    );
  }
}
