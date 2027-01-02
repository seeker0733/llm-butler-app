/// llm-butler 主题体系：三套完整主题（克制专业 / 温暖卡片 / 深色极简）。
///
/// 不依赖默认 Material 外观：显式定义色板、圆角、字体层级与组件样式，
/// 并保留所有业务页已使用的 ColorScheme 字段。
library;

import 'package:material_ui/material_ui.dart';

enum AppThemeId { editorial, warm, dark }

/// 用户可选的主题模式：跟随系统 + 三套固定主题。
enum AppThemeMode { system, editorial, warm, dark }

class AppThemeSpec {
  final AppThemeId id;
  final String label;
  final String subtitle;
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color primary;
  final Color onPrimary;
  final Color onSurface;
  final Color muted;
  final Color outline;
  final Color error;
  final Color errorSurface;
  final double radius;

  const AppThemeSpec({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.onPrimary,
    required this.onSurface,
    required this.muted,
    required this.outline,
    required this.error,
    required this.errorSurface,
    required this.radius,
  });

  static const editorial = AppThemeSpec(
    id: AppThemeId.editorial,
    label: '克制专业',
    subtitle: '米白底 · 深墨绿 · 编辑感排版',
    brightness: Brightness.light,
    background: Color(0xFFF7F8F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEDF3EF),
    primary: Color(0xFF2F6F5E),
    onPrimary: Color(0xFFFFFFFF),
    onSurface: Color(0xFF1B2622),
    muted: Color(0xFF6D7B74),
    outline: Color(0xFFDCE3DD),
    error: Color(0xFFB4433B),
    errorSurface: Color(0xFFF9EAE8),
    radius: 14,
  );

  static const warm = AppThemeSpec(
    id: AppThemeId.warm,
    label: '温暖卡片',
    subtitle: '暖灰底 · 陶土色 · 柔和圆角',
    brightness: Brightness.light,
    background: Color(0xFFF5F1EA),
    surface: Color(0xFFFFFDF9),
    surfaceAlt: Color(0xFFF3E8DC),
    primary: Color(0xFFB46A45),
    onPrimary: Color(0xFFFFFFFF),
    onSurface: Color(0xFF332C26),
    muted: Color(0xFF8A7E72),
    outline: Color(0xFFE4D9CB),
    error: Color(0xFFB4433B),
    errorSurface: Color(0xFFF9EAE8),
    radius: 20,
  );

  static const dark = AppThemeSpec(
    id: AppThemeId.dark,
    label: '深色极简',
    subtitle: '深灰黑 · 低饱和青绿 · 高信息密度',
    brightness: Brightness.dark,
    background: Color(0xFF161A19),
    surface: Color(0xFF1E2422),
    surfaceAlt: Color(0xFF26332D),
    primary: Color(0xFF6BC4A6),
    onPrimary: Color(0xFF10201A),
    onSurface: Color(0xFFE7ECE9),
    muted: Color(0xFF8B9992),
    outline: Color(0xFF2B332F),
    error: Color(0xFFE58A82),
    errorSurface: Color(0xFF3B2523),
    radius: 12,
  );

  static AppThemeSpec of(AppThemeMode mode, Brightness systemBrightness) =>
      switch (mode) {
        AppThemeMode.system =>
          systemBrightness == Brightness.dark ? dark : editorial,
        AppThemeMode.editorial => editorial,
        AppThemeMode.warm => warm,
        AppThemeMode.dark => dark,
      };

  ThemeData build() {
    final cs = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: primary,
      onSecondary: onPrimary,
      tertiary: primary,
      onTertiary: onPrimary,
      error: error,
      onError: onPrimary,
      surface: surface,
      onSurface: onSurface,
      surfaceContainerHighest: surfaceAlt,
      onSurfaceVariant: muted,
      outline: outline,
      outlineVariant: outline,
      inverseSurface: onSurface,
      onInverseSurface: surface,
      inversePrimary: primary,
      surfaceTint: primary,
      primaryContainer: surfaceAlt,
      onPrimaryContainer: primary,
      secondaryContainer: surfaceAlt,
      onSecondaryContainer: primary,
      errorContainer: errorSurface,
      onErrorContainer: error,
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(22),
      borderSide: BorderSide(color: outline, width: 1),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: cs,
      scaffoldBackgroundColor: background,
      dividerColor: outline,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: onSurface,
        ),
        iconTheme: IconThemeData(color: onSurface, size: 22),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: outline, width: 0.8),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(fontSize: 14, color: muted),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
        border: border,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: outline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: muted),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: outline, width: 0.8),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: onSurface,
        contentTextStyle: TextStyle(color: surface, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dividerTheme: DividerThemeData(color: outline, space: 1, thickness: 0.8),
      textTheme: TextTheme(
        titleLarge: TextStyle(
            fontSize: 20, fontWeight: FontWeight.w600, color: onSurface),
        titleMedium: TextStyle(
            fontSize: 16, fontWeight: FontWeight.w600, color: onSurface),
        titleSmall: TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, color: onSurface),
        bodyLarge: TextStyle(fontSize: 15, height: 1.55, color: onSurface),
        bodyMedium: TextStyle(fontSize: 13.5, height: 1.55, color: onSurface),
        bodySmall: TextStyle(fontSize: 12, height: 1.45, color: muted),
        labelLarge: TextStyle(
            fontSize: 14, fontWeight: FontWeight.w500, color: onSurface),
        labelMedium: TextStyle(fontSize: 12, color: muted),
        labelSmall: TextStyle(fontSize: 11, color: muted),
      ),
      visualDensity: VisualDensity.standard,
    );
  }
}
