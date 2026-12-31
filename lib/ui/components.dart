import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:linyu/ui/typography.dart';

const blue = Color(0xff4c9bff), action = Color(0xff176ed4), unreadColor = Color(0xffd93349);
const bold = FontWeight.w600;
const medium = FontWeight.w500;
const edge = EdgeInsets.symmetric(horizontal: 16);

// Logical pixels. Only visual sizes live here, never cap the system text scaler.
abstract final class UiSize {
  static const double body = 15;
  static const double title = 16;
  static const double pageTitle = 21;
  static const double profileName = 19;
  static const double profileAvatar = 58;
  static const double rowIcon = 20;
  static const double rowGap = 11;
  static const double rowHeight = 50;
  static const double rowIndent = 16 + rowIcon + rowGap;
  static const double composerRadius = 13;
  static const double sendDiameter = 26;
  static const double moodSlot = 30;
  static const double toolIcon = 23;
  // Adjacent glyphs sit 34 dp apart inside distinct 44 dp touch targets.
  static const double toolTarget = 44;
  static const double toolPitch = 34;
  static const double pairInset = (toolTarget - toolPitch) / 2;
  static const double trioInset = toolTarget - toolPitch;
}

class Colorset {
  const Colorset(this.dark);
  final bool dark;
  // Continuous lists use bg. Grouped pages put panels above a recessed page.
  Color get bg => Color(dark ? 0xff14171c : 0xffffffff);
  Color get page => Color(dark ? 0xff101216 : 0xfff4f6fa);
  Color get panel => dark ? const Color(0xff1d2128) : bg;
  Color get raised => dark ? const Color(0xff222730) : bg;
  Color get control => Color(dark ? 0xff292f39 : 0xfff1f3f6);
  Color get onRaisedControl => dark ? const Color(0xff343c48) : control;
  Color get inset => dark ? panel : page;
  Color get line => Color(dark ? 0xff2e343e : 0xffe9ecf0);
  Color get shadow => Color(dark ? 0x18000000 : 0x0b274472);
  Color get scrim => Color(dark ? 0x9905090e : 0x63111c2d);

  Color get ink => Color(dark ? 0xffe5eaf1 : 0xff171e28);
  Color get sub => Color(dark ? 0xffc4cdd9 : 0xff343e4c);
  Color get icon => Color(dark ? 0xffafbed1 : 0xff465c78);
  Color get muted => Color(dark ? 0xff9ca8b8 : 0xff626e7e);
  Color get byline => Color(dark ? 0xffa1c2ed : 0xff455f84);
  Color get link => Color(dark ? 0xff84bbff : 0xff1769ca);
  Color get accent => Color(dark ? 0xff74b2ff : 0xff2183ed);
  Color get indicator => dark ? accent : blue;
  Color get tint => Color(dark ? 0xff20354e : 0xffe6f0ff);
  Color get danger => Color(dark ? 0xffff8290 : 0xffeb4545);
  Color get liked => danger;
  Color get draft => dark ? const Color(0xffffb481) : danger;
  // Small error messages and white-on-red buttons need stronger contrast.
  Color get warningText => dark ? danger : const Color(0xffd33538);

  // Filled actions carry white text, so they need deeper shades than links.
  Color get primaryFill => dark ? const Color(0xff306bc0) : action;
  Color get destructive => dark ? const Color(0xffba3f52) : warningText;
  Color get switchOn => dark ? primaryFill : blue;
  Color get switchOff => Color(dark ? 0xff4a5361 : 0xffcfd4da);
  Color get chat => Color(dark ? 0xff101318 : 0xffeef2f7);
  Color get pinned => Color(dark ? 0xff1c2531 : 0xfff4f7fb);
  Color get bubble => Color(dark ? 0xff232933 : 0xffffffff);
  Color get outgoing => dark ? const Color(0xff305f9e) : action;
}

extension AppContext on BuildContext {
  Colorset get c => Colorset(Theme.of(this).brightness == Brightness.dark);
  void toast(String text) {
    ScaffoldMessenger.of(this)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(milliseconds: 1600),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

TextStyle style(double size, {Color? color, FontWeight? weight, double height = 1.4}) => TextStyle(
  fontSize: size,
  height: height,
  color: color,
  fontWeight: weight,
  fontFamily: weight == medium ? mediumFamily : normalFamily,
);
Widget label(
  String text, {
  double size = UiSize.body,
  Color? color,
  FontWeight? weight,
  int? lines = 1,
  TextAlign? align,
  double height = 1.4,
}) => Text(
  text,
  style: style(size, color: color, weight: weight, height: height),
  textAlign: align,
  maxLines: lines,
  overflow: lines == null ? null : TextOverflow.ellipsis,
);
Widget gap(double v) => SizedBox(width: v, height: v);
Widget glyph(String name, {double size = 22, Color? color, ColorMapper? colorMapper}) =>
    SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: size,
      excludeFromSemantics: true,
      colorMapper: colorMapper,
      colorFilter: color == null ? null : ColorFilter.mode(color, BlendMode.srcIn),
    );

// Toolbar SVGs have a 256-unit viewBox but different amounts of whitespace.
// Match the 208-unit outline of search and create without resizing hit targets.
Widget toolGlyph(String name, {double size = UiSize.toolIcon, Color? color}) {
  final extent = switch (name) {
    'more' => 168,
    'SquaresFour' => 176,
    'List' => 192,
    'phone' || 'record' => 200,
    'keyboard' => 224,
    'microphone' => 232,
    'user-plus' => 240,
    _ => 208,
  };
  final icon = glyph(name, size: size, color: color);
  return extent == 208 ? icon : Transform.scale(scale: 208 / extent, child: icon);
}

// Keep keyboard focus visible while avoiding mouse halos and touch ripples.
ThemeData mobileInteractions(ThemeData theme) {
  final quiet = ButtonStyle(
    overlayColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused) ? null : Colors.transparent,
    ),
    foregroundBuilder: (_, states, child) => AnimatedOpacity(
      opacity: states.contains(WidgetState.pressed) ? .6 : 1,
      duration: const Duration(milliseconds: 90),
      child: child,
    ),
  );
  return theme.copyWith(
    hoverColor: Colors.transparent,
    highlightColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    iconButtonTheme: IconButtonThemeData(
      style: quiet.copyWith(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    ),
    textButtonTheme: TextButtonThemeData(style: quiet),
    filledButtonTheme: FilledButtonThemeData(style: quiet),
  );
}

Widget hit(Widget child, VoidCallback? onTap, {String? hint, VoidCallback? onLong}) => Semantics(
  label: hint,
  button: onTap != null,
  child: InkWell(onTap: onTap, onLongPress: onLong, child: child),
);
Widget tool(
  BuildContext context,
  String name,
  String hint,
  VoidCallback? onTap, {
  double size = UiSize.toolIcon,
  Color? color,
  double inset = 0,
}) => Semantics(
  container: true,
  label: hint,
  child: IconButton(
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: UiSize.toolTarget, height: UiSize.toolTarget),
    onPressed: onTap,
    icon: Transform.translate(
      offset: Offset(inset, 0),
      child: toolGlyph(
        name,
        size: size,
        color: onTap == null
            ? context.c.muted
            : color ?? (context.c.dark ? context.c.sub : context.c.ink),
      ),
    ),
  ),
);
Widget mark(int? number, {double size = 18}) => Container(
  constraints: BoxConstraints(
    minWidth: number == null ? 8 : size,
    minHeight: number == null ? 8 : size,
    maxHeight: number == null ? 8 : size,
  ),
  padding: EdgeInsets.symmetric(horizontal: number == null ? 0 : 4),
  decoration: BoxDecoration(color: unreadColor, borderRadius: BorderRadius.circular(14)),
  child: number == null
      ? null
      : Center(
          child: label(
            number > 99 ? '99+' : '$number',
            size: 12,
            color: Colors.white,
            weight: bold,
          ),
        ),
);
Widget line(BuildContext context, {double start = 0, double end = 0}) =>
    Divider(height: 1, thickness: 0, indent: start, endIndent: end, color: context.c.line);

enum EmptyArt { drive, recycle, moment, message, search }

// Retint the shared mist, paper and foreground separately. Reducing the
// opacity of the whole illustration also dulls the outlines and highlights.
class _NightIllustration extends ColorMapper {
  const _NightIllustration();

  @override
  Color substitute(String? id, String elementName, String attributeName, Color color) {
    final rgb = switch (color.toARGB32() & 0xffffff) {
      0xe1efff => 0x273952,
      0xf3f9ff => 0x1d2c42,
      0xacd8ff => 0x89b5e9,
      0x589dff => 0x477ec3,
      0x5ba7ff => 0x5086cc,
      0x2969d8 => 0x2c5794,
      0xffffff => 0xd0e1f4,
      0xd7eaff => 0x93b3d8,
      _ => null,
    };
    return rgb == null ? color : Color(0xff000000 | rgb).withValues(alpha: color.a);
  }
}

/// Keep any section headings in place and center the empty state in the
/// remaining viewport. Short screens and the on-screen keyboard can still scroll.
Widget contentList({
  List<Widget> children = const [],
  Widget? emptyState,
  ScrollPhysics? physics,
  ScrollController? controller,
  ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior,
}) => CustomScrollView(
  physics: physics,
  controller: controller,
  keyboardDismissBehavior: keyboardDismissBehavior,
  slivers: [
    if (children.isNotEmpty) SliverList.list(children: children),
    if (emptyState != null)
      SliverFillRemaining(hasScrollBody: false, child: Center(child: emptyState)),
  ],
);

Widget empty(
  BuildContext context,
  String value, {
  EmptyArt? art,
  String? description,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final illustrated = art != null;
  final c = context.c;
  return Padding(
    padding: EdgeInsets.symmetric(horizontal: 24, vertical: illustrated ? 30 : 22),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (illustrated) ...[
          SvgPicture.asset(
            'assets/paper/empty-${art.name}.svg',
            colorMapper: c.dark ? const _NightIllustration() : null,
            width: 132,
            height: 87,
            excludeFromSemantics: true,
          ),
          gap(10),
        ],
        label(
          value,
          size: illustrated ? 15 : 14,
          color: illustrated ? c.sub : c.muted,
          weight: illustrated ? FontWeight.w500 : null,
          lines: null,
          align: TextAlign.center,
        ),
        if (description != null) ...[
          gap(6),
          label(description, size: 13, color: c.muted, lines: null, align: TextAlign.center),
        ],
        if (onAction != null && actionLabel != null) ...[
          gap(12),
          _actionButton(
            context,
            actionLabel,
            onAction,
            tone: PillTone.secondary,
            size: _ActionSize.empty,
          ),
        ],
      ],
    ),
  );
}

Widget art(
  String image, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  double radius = 0,
  int? decodeLimit,
}) {
  if (image.isEmpty) {
    return SizedBox(
      width: width,
      height: height,
      child: Builder(
        builder: (context) =>
            ColoredBox(color: context.c.dark ? context.c.control : const Color(0xffdceaf8)),
      ),
    );
  }
  final ImageProvider provider = image.startsWith('http')
      ? NetworkImage(image)
      : FileImage(File(image));
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image(
      image: decodeLimit == null
          ? provider
          : ResizeImage(
              provider,
              width: decodeLimit,
              height: decodeLimit,
              policy: ResizeImagePolicy.fit,
            ),
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) =>
          SizedBox(width: width, height: height, child: const Icon(Icons.broken_image_outlined)),
    ),
  );
}

Widget sticker(int id, double size) =>
    Image.asset('assets/sticker/$id.png', width: size, height: size);

// Short actions in list rows share a 44 dp target without the default 64 dp width.
Widget inlineAction(
  BuildContext context,
  String text,
  VoidCallback? onPressed, {
  bool muted = false,
}) => TextButton(
  onPressed: onPressed,
  style: TextButton.styleFrom(
    minimumSize: const Size(44, 44),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    foregroundColor: muted ? context.c.muted : context.c.link,
    textStyle: style(13, weight: FontWeight.w500),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  ),
  child: Text(text),
);

Widget sendButton(
  BuildContext context,
  VoidCallback? onSend, {
  required String hint,
  double inset = 0,
}) => TextFieldTapRegion(
  child: hit(
    SizedBox.square(
      dimension: UiSize.toolTarget,
      child: Center(
        child: Transform.translate(
          offset: Offset(inset, 0),
          child: CircleAvatar(
            radius: UiSize.sendDiameter / 2,
            backgroundColor: onSend == null ? context.c.control : context.c.primaryFill,
            child: glyph('send', size: 17, color: onSend == null ? context.c.muted : Colors.white),
          ),
        ),
      ),
    ),
    onSend,
    hint: hint,
  ),
);

enum PillTone { primary, secondary, neutral }

enum _ActionSize {
  header(28, 11),
  row(30, 11),
  empty(32, 14),
  standard(38, 14);

  const _ActionSize(this.height, this.padding);
  final double height, padding;
}

// Preserve the title and tap targets on narrow screens with enlarged text.
// The fallback font can make counts such as “(18)” as wide as Chinese glyphs.
bool _tightHeader(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 360 &&
    MediaQuery.textScalerOf(context).scale(UiSize.title) >= 24;

// The coloured surface is deliberately smaller than the tappable area.
// Material's padded target keeps all three placements at least 48 dp tall.
Widget headerAction(
  BuildContext context,
  String text,
  VoidCallback? onTap, {
  bool busy = false,
  bool danger = false,
}) => Padding(
  padding: const EdgeInsetsDirectional.only(end: 9),
  child: _actionButton(context, text, onTap, size: _ActionSize.header, busy: busy, danger: danger),
);

Widget compactAction(
  BuildContext context,
  String text,
  VoidCallback? onTap, {
  PillTone tone = PillTone.primary,
  bool busy = false,
}) => _actionButton(context, text, onTap, tone: tone, size: _ActionSize.row, busy: busy);

Widget pill(
  BuildContext context,
  String text,
  VoidCallback? onTap, {
  PillTone tone = PillTone.primary,
  bool busy = false,
}) => _actionButton(context, text, onTap, tone: tone, busy: busy);

Widget _actionButton(
  BuildContext context,
  String text,
  VoidCallback? onTap, {
  _ActionSize size = _ActionSize.standard,
  PillTone tone = PillTone.primary,
  bool busy = false,
  bool danger = false,
}) {
  final c = context.c;
  final (color, background) = switch (tone) {
    PillTone.primary => (Colors.white, danger ? c.destructive : c.primaryFill),
    PillTone.secondary => (c.link, c.tint),
    PillTone.neutral => (c.sub, c.onRaisedControl),
  };
  final small = size != _ActionSize.standard;
  final tight = size == _ActionSize.header && _tightHeader(context);
  final caption = label(
    text,
    weight: medium,
    size: small ? 13.5 : 14.5,
    lines: small ? 1 : null,
    height: 1.25,
    align: TextAlign.center,
  );
  return TextButton(
    onPressed: busy ? null : onTap,
    style: TextButton.styleFrom(
      minimumSize: Size(small ? 50 : 0, size.height),
      padding: EdgeInsets.symmetric(horizontal: tight ? 6 : size.padding, vertical: 4),
      backgroundColor: background,
      foregroundColor: color,
      disabledBackgroundColor: busy ? background : c.control,
      disabledForegroundColor: busy ? color : c.muted,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(small ? 8 : 10)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
    ).copyWith(overlayColor: TextButtonTheme.of(context).style?.overlayColor),
    child: busy
        ? Semantics(
            label: '$text中',
            liveRegion: true,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(opacity: 0, child: caption),
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    color: color,
                    strokeWidth: 1.8,
                    value: MediaQuery.disableAnimationsOf(context) ? .75 : null,
                  ),
                ),
              ],
            ),
          )
        : caption,
  );
}

Widget head(BuildContext context, String title, {Widget? trailing, VoidCallback? back}) {
  final scaledTitle = MediaQuery.textScalerOf(context).scale(UiSize.title);
  return Material(
    color: context.c.bg,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7),
      child: SizedBox(
        height: (scaledTitle * 1.4 + 12).clamp(50.0, double.infinity),
        child: NavigationToolbar(
          leading: tool(context, 'left-arrow', '返回', back ?? () => Navigator.maybePop(context)),
          middle: Semantics(
            header: true,
            child: label(title, size: UiSize.title, weight: bold),
          ),
          middleSpacing: _tightHeader(context) ? 2 : 6,
          trailing: trailing,
        ),
      ),
    ),
  );
}

Widget mainHead(
  BuildContext context,
  List<String> titles, {
  bool inverse = false,
  int selected = 0,
  ValueChanged<int>? onSelect,
  List<Widget> actions = const [],
}) {
  return Padding(
    padding: const EdgeInsets.only(left: 16, right: 5),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, title) in titles.indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: 15),
                      child: hit(
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48, minWidth: 44),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              label(
                                title,
                                size: selected == i ? UiSize.pageTitle : UiSize.body,
                                color: inverse
                                    ? (selected == i ? Colors.white : Colors.white70)
                                    : selected == i
                                    ? context.c.ink
                                    : context.c.muted,
                                weight: selected == i ? bold : FontWeight.w400,
                              ),
                              if (titles.length > 1 && i == selected)
                                Positioned(
                                  bottom: 2,
                                  child: Container(
                                    width: 20,
                                    height: 3,
                                    decoration: BoxDecoration(
                                      color: inverse ? Colors.white : context.c.indicator,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        onSelect == null ? null : () => onSelect(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ...actions,
        ],
      ),
    ),
  );
}

Widget panel(BuildContext context, Widget child, {double inset = 10}) => Padding(
  padding: EdgeInsets.symmetric(horizontal: inset),
  child: DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      boxShadow: context.c.dark
          ? null
          : [BoxShadow(color: context.c.shadow, blurRadius: 9, offset: const Offset(0, 2))],
    ),
    child: Material(
      color: context.c.panel,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  ),
);

Widget section(BuildContext context, List<Widget> rows, {double indent = UiSize.rowIndent}) =>
    panel(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, w) in rows.indexed) ...[
            if (i > 0) line(context, start: indent, end: 16),
            w,
          ],
        ],
      ),
    );
Widget tile(
  BuildContext context,
  String title,
  VoidCallback? onTap, {
  String? icon,
  String? value,
  Widget? end,
  bool arrow = true,
  String? subtitle,
  bool wrapText = false,
  Color? color,
}) {
  final c = context.c;
  return hit(
    Container(
      padding: edge,
      constraints: const BoxConstraints(minHeight: UiSize.rowHeight),
      child: Row(
        children: [
          if (icon != null) ...[
            glyph(icon, size: UiSize.rowIcon, color: color ?? c.icon),
            gap(UiSize.rowGap),
          ],
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: subtitle == null ? 8 : 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(title, color: color, weight: medium, lines: wrapText ? null : 1),
                  if (subtitle != null)
                    label(subtitle, size: 13, color: c.muted, lines: wrapText ? null : 1),
                ],
              ),
            ),
          ),
          if (value != null)
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: label(value, size: 14, color: c.muted),
              ),
            ),
          if (end != null) ...[gap(10), end],
          if (arrow) ...[
            gap(8),
            glyph('right-arrow', size: 16, color: c.muted.withValues(alpha: .76)),
          ],
        ],
      ),
    ),
    onTap,
  );
}

Widget switchTile(
  BuildContext context,
  String title,
  bool value,
  VoidCallback? onTap, {
  String? icon,
  String? hint,
}) => Semantics(
  label: title,
  hint: hint,
  toggled: value,
  enabled: onTap != null,
  onTap: onTap,
  excludeSemantics: true,
  child: tile(
    context,
    title,
    onTap,
    icon: icon,
    end: toggle(context, value),
    arrow: false,
    wrapText: true,
  ),
);

Widget toggle(BuildContext context, bool value) => AnimatedContainer(
  duration: const Duration(milliseconds: 180),
  width: 41,
  height: 25,
  padding: const EdgeInsets.all(3),
  alignment: value ? Alignment.centerRight : Alignment.centerLeft,
  decoration: BoxDecoration(
    color: value ? context.c.switchOn : context.c.switchOff,
    borderRadius: BorderRadius.circular(16),
  ),
  child: CircleAvatar(
    radius: 9.5,
    backgroundColor: context.c.dark && !value ? context.c.sub : Colors.white,
  ),
);
Widget screen(
  BuildContext context,
  String title,
  Widget content, {
  Widget? trailing,
  Widget? footer,
  VoidCallback? back,
  bool plain = false,
}) => Scaffold(
  backgroundColor: context.c.bg,
  bottomNavigationBar: footer == null ? null : SafeArea(top: false, child: footer),
  body: SafeArea(
    bottom: false,
    child: Column(
      children: [
        head(context, title, trailing: trailing, back: back),
        Expanded(
          child: Material(
            color: plain ? context.c.bg : context.c.page,
            child: SafeArea(top: false, bottom: footer == null, child: content),
          ),
        ),
      ],
    ),
  ),
);
typedef Choice = ({String icon, String text, bool danger, String value});
Choice option(String icon, String text, {bool danger = false, String? value}) =>
    (icon: icon, text: text, danger: danger, value: value ?? text);
Future<String?> choose(
  BuildContext context,
  String title,
  List<Choice> actions, {
  String? selected,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.c.raised,
  showDragHandle: true,
  builder: (ctx) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title.isNotEmpty) ...[
            Padding(
              padding: edge,
              child: label(title, weight: bold, size: UiSize.title),
            ),
            gap(16),
            line(ctx),
          ],
          for (final (index, a) in actions.indexed) ...[
            if (index > 0) line(ctx, start: UiSize.rowIndent, end: 16),
            Semantics(
              selected: selected == null ? null : selected == a.value,
              child: tile(
                ctx,
                a.text,
                () => Navigator.pop(ctx, a.value),
                icon: a.icon,
                color: a.danger ? ctx.c.danger : null,
                end: selected == a.value ? glyph('check', size: 19, color: ctx.c.link) : null,
                wrapText: selected != null,
                arrow: false,
              ),
            ),
          ],
          gap(10),
        ],
      ),
    ),
  ),
);

/// Both a simple confirmation and a rich send preview use the same action row.
Widget dialogActions(
  BuildContext context, {
  String? secondary,
  required String primary,
  required VoidCallback? onConfirm,
  bool danger = false,
  bool busy = false,
}) {
  void dismiss() {
    if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context, false);
  }

  return Row(
    children: [
      if (secondary != null) ...[
        Expanded(child: pill(context, secondary, busy ? null : dismiss, tone: PillTone.neutral)),
        gap(12),
      ],
      Expanded(
        child: _actionButton(context, primary, onConfirm, danger: danger, busy: busy),
      ),
    ],
  );
}

/// Shared confirmation and information dialog. A dismissed route never confirms.
Future<bool> appDialog(
  BuildContext context,
  String title, {
  Widget? body,
  String ok = '知道了',
  String? secondary,
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierColor: context.c.scrim,
      builder: (ctx) {
        final c = ctx.c;

        return Dialog(
          backgroundColor: c.raised,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
          constraints: const BoxConstraints(maxWidth: 332),
          elevation: 0,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: label(
                    title,
                    size: 17,
                    weight: bold,
                    lines: null,
                    align: TextAlign.center,
                    color: c.ink,
                  ),
                ),
                if (body != null) ...[gap(10), body],
                gap(17),
                dialogActions(
                  ctx,
                  secondary: secondary,
                  primary: ok,
                  danger: danger,
                  onConfirm: () {
                    if (ModalRoute.isCurrentOf(ctx) == true) Navigator.pop(ctx, true);
                  },
                ),
              ],
            ),
          ),
        );
      },
    ) ??
    false;

Future<bool> confirm(
  BuildContext context,
  String title, {
  String? description,
  String ok = '确定',
  bool danger = false,
}) => appDialog(
  context,
  title,
  ok: ok,
  secondary: '取消',
  danger: danger,
  body: description == null || description.isEmpty
      ? null
      : label(
          description,
          size: 14,
          height: 1.55,
          color: context.c.muted,
          lines: null,
          align: TextAlign.center,
        ),
);
InputDecoration editorDecoration(BuildContext context, String hint) => InputDecoration(
  hintText: hint,
  border: InputBorder.none,
  counterStyle: style(12, color: context.c.muted),
  contentPadding: const EdgeInsets.symmetric(vertical: 8),
);

Future<void> editText(
  BuildContext context,
  String title,
  String value, {
  required Future<bool> Function(String value) onSave,
  int max = 36,
  bool allowEmpty = false,
}) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => _Edit(title, value, max, allowEmpty, onSave)));

class _Edit extends StatefulWidget {
  const _Edit(this.title, this.value, this.max, this.allowEmpty, this.onSave);
  final String title, value;
  final int max;
  final bool allowEmpty;
  final Future<bool> Function(String) onSave;
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  late String value = widget.value;
  bool saving = false;

  bool get canSave {
    final trimmed = value.trim();
    return !saving &&
        (trimmed.isNotEmpty || widget.allowEmpty) &&
        trimmed != widget.value.trim() &&
        value.characters.length <= widget.max;
  }

  Future<void> save() async {
    if (!canSave || ModalRoute.isCurrentOf(context) != true) return;
    setState(() => saving = true);
    try {
      final saved = await widget.onSave(value.trim());
      if (saved && mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: screen(
      context,
      widget.title,
      ListView(
        padding: edge,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          TextFormField(
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            initialValue: widget.value,
            autofocus: true,
            readOnly: saving,
            onChanged: (s) => setState(() => value = s),
            maxLength: widget.max,
            maxLines: null,
            style: style(UiSize.body, color: context.c.ink, height: 1.55),
            decoration: editorDecoration(context, '输入${widget.title}'),
          ),
        ],
      ),
      plain: true,
      trailing: headerAction(context, '保存', canSave ? save : null, busy: saving),
    ),
  );
}

Widget mediaOverlay({required Widget child}) => AnnotatedRegion<SystemUiOverlayStyle>(
  value: SystemUiOverlayStyle.light.copyWith(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.black,
    systemNavigationBarIconBrightness: Brightness.light,
  ),
  child: child,
);

void preview(BuildContext context, Widget child) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (ctx) => mediaOverlay(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: SizedBox.expand(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: () => Navigator.pop(ctx),
                    child: InteractiveViewer(maxScale: 5, child: Center(child: child)),
                  ),
                ),
                tool(ctx, 'close', '关闭', () => Navigator.pop(ctx), size: 20, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    ),
  ),
);
