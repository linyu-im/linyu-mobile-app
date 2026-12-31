import 'package:flutter/material.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/page_motion.dart';
import 'package:linyu/ui/typography.dart';

/// Keep Material widgets (dialogs, pickers, inputs) on the same surfaces as
/// the custom lists. Material's default elevation tint is too blue at night.
ThemeData mobileTheme(Colorset c, {bool reducedMotion = false}) {
  final brightness = c.dark ? Brightness.dark : Brightness.light;
  final base = ColorScheme.fromSeed(
    seedColor: blue,
    brightness: brightness,
  ).copyWith(primary: c.link, surface: c.bg, onSurface: c.ink, onSurfaceVariant: c.muted);
  final scheme = c.dark
      ? base.copyWith(
          onPrimary: c.page,
          primaryContainer: c.tint,
          onPrimaryContainer: c.link,
          secondary: c.accent,
          secondaryContainer: c.tint,
          onSecondaryContainer: c.link,
          surfaceDim: c.page,
          surfaceBright: c.control,
          surfaceContainerLowest: c.page,
          surfaceContainerLow: c.bg,
          surfaceContainer: c.panel,
          surfaceContainerHigh: c.raised,
          surfaceContainerHighest: c.control,
          surfaceTint: Colors.transparent,
          outline: c.muted,
          outlineVariant: c.line,
          error: c.danger,
          scrim: c.scrim,
        )
      : base;
  final theme = ThemeData(
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        ...const PageTransitionsTheme().builders,
        TargetPlatform.android: reducedMotion
            ? const HorizontalPageTransitions(reducedMotion: true)
            : const HorizontalPageTransitions(),
      },
    ),
    fontFamily: normalFamily,
    brightness: brightness,
    scaffoldBackgroundColor: c.bg,
    colorScheme: scheme,
    dividerColor: c.line,
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.raised,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: c.scrim,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      dragHandleColor: c.muted.withValues(alpha: .32),
      dragHandleSize: const Size(34, 4),
      clipBehavior: Clip.antiAlias,
    ),
  );
  if (!c.dark) return mobileInteractions(theme);
  return mobileInteractions(
    theme.copyWith(
      canvasColor: c.bg,
      cardColor: c.panel,
      hintColor: c.muted,
      textTheme: theme.textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
      iconTheme: theme.iconTheme.copyWith(color: c.icon),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.control,
        contentTextStyle: style(14, color: c.ink),
        actionTextColor: c.link,
        closeIconColor: c.sub,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionHandleColor: c.accent,
        selectionColor: c.accent.withValues(alpha: .24),
      ),
    ),
  );
}
