import 'package:flutter/material.dart';

/// Colors used by primary filled action buttons only.
abstract final class AttaActionButtonColors {
  static const lightBackground = Color(0xFF242830);
  static const lightForeground = Color(0xFFFFFFFF);
  static const darkBackground = Color(0xFFE8EAF0);
  static const darkForeground = Color(0xFF17191E);

  static Color background(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? darkBackground
          : lightBackground;

  static Color foreground(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? darkForeground
          : lightForeground;

  static FilledButtonThemeData theme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : isDark
                  ? darkBackground
                  : lightBackground,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : isDark
                  ? darkForeground
                  : lightForeground,
        ),
      ),
    );
  }

  /// Keeps secondary/tonal controls on their existing palette.
  static ButtonStyle tonalStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton.styleFrom(
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
    );
  }
}
