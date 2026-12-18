import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// ── 设计方向：「冷白 · 钴蓝」现代效率工具风 ─────────────────────────────
/// 以 Material 3 + Apple HIG 为底，按「高级简约、信息密度高」的原则重做：
///   · 冷白背景（#F4F5F7）+ 纯白卡片，只靠细边框和极浅的双层阴影分层；
///   · 全 App 唯一强调色 —— 钴蓝（#2E5BFF），用于主按钮、选中态、关键数值；
///   · 全部使用系统无衬线字体，数字等宽；字号整体偏小 1–2 号，间距收紧，
///     一屏能承载更多内容，"页面分辨率"显得更大；
///   · 圆角统一 12 / 14 / 16，按钮高 44，行高紧凑；
///   · 动效短促克制（220ms 上浮淡入），尊重系统「减少动态效果」。
class AppTheme {
  AppTheme._();

  // ── 色彩令牌 ────────────────────────────────────────────────────────
  static const Color background = Color(0xFFF4F5F7); // 冷白底
  static const Color surface = Color(0xFFFFFFFF); // 白卡片
  static const Color surfaceAlt = Color(0xFFF6F7F9); // 次级填充（输入框/图标底）
  static const Color surfaceSunken = Color(0xFFEEF0F3); // 更深一档的填充
  static const Color hairline = Color(0xFFE7E9EE); // 细边框
  static const Color hairlineStrong = Color(0xFFD5D9E0);

  // ── 文字层级 ────────────────────────────────────────────────────────
  static const Color ink = Color(0xFF111318); // 主文字
  static const Color inkSoft = Color(0xFF3F4654); // 次级正文
  static const Color muted = Color(0xFF6B7280); // 辅助说明（白底 4.8:1）
  static const Color faint = Color(0xFF9AA1AC); // 占位/极弱文字

  // ── 品牌强调色：钴蓝 ────────────────────────────────────────────────
  static const Color primary = Color(0xFF2E5BFF);
  static const Color primaryDeep = Color(0xFF1E45DB);
  static const Color primaryWash = Color(0xFFEDF1FF);

  // ── 状态色 ──────────────────────────────────────────────────────────
  static const Color success = Color(0xFF0E9F6E);
  static const Color successWash = Color(0xFFE7F7F0);
  static const Color warn = Color(0xFFC2740A);
  static const Color warnWash = Color(0xFFFDF1DF);
  static const Color error = Color(0xFFE5484D);
  static const Color errorDeep = Color(0xFFC92A31);
  static const Color errorWash = Color(0xFFFDECEC);

  // ── 字体 ────────────────────────────────────────────────────────────
  static const String mono = 'monospace';

  /// 数字等宽，避免计数/时间/统计数字跳动。
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  /// 密码强度对应的语义色：弱→红，中→琥珀，强→绿。
  static Color strengthColor(int score) {
    if (score <= 1) return error;
    if (score == 2) return warn;
    return success;
  }

  // ── 图表色板（钴蓝 → 紫 → 青 → 琥珀 → 粉 → 灰蓝） ─────────────────
  static const List<Color> chartPalette = [
    Color(0xFF2E5BFF),
    Color(0xFF7C5CFC),
    Color(0xFF12B5A5),
    Color(0xFFF59E0B),
    Color(0xFFEC4899),
    Color(0xFF64748B),
    Color(0xFFA3B3CC),
  ];

  // ── 全局主题 ────────────────────────────────────────────────────────
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: primary,
      onPrimary: Colors.white,
      primaryContainer: primaryWash,
      onPrimaryContainer: primaryDeep,
      secondary: ink,
      onSecondary: Colors.white,
      secondaryContainer: primaryWash,
      onSecondaryContainer: primaryDeep,
      surface: surface,
      onSurface: ink,
      background: background,
      onBackground: ink,
      error: error,
      onError: Colors.white,
      errorContainer: errorWash,
      onErrorContainer: errorDeep,
      surfaceVariant: surfaceAlt,
      onSurfaceVariant: inkSoft,
      outline: hairlineStrong,
    );

    const inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: hairline, width: 1),
    );
    const inputFocused = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: primary, width: 1.5),
    );
    const inputError = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: error, width: 1.2),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      cardColor: surface,
      dividerColor: hairline,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,

      textTheme: const TextTheme(
        bodyLarge: TextStyle(fontSize: 14, height: 1.55, color: ink),
        bodyMedium: TextStyle(fontSize: 13, height: 1.55, color: ink),
        bodySmall: TextStyle(fontSize: 11.5, height: 1.5, color: muted),
        titleLarge: TextStyle(
          fontSize: 20,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: ink,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        labelLarge: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ).apply(bodyColor: ink, displayColor: ink),

      iconTheme: const IconThemeData(color: inkSoft, size: 20),

      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          color: ink,
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          primary: primary,
          onPrimary: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          primary: ink,
          backgroundColor: surface,
          side: const BorderSide(color: hairlineStrong, width: 1),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          primary: primary,
          minimumSize: const Size(40, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 2,
        focusElevation: 3,
        hoverElevation: 3,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),

      // Apple 风格：白底细边，聚焦时蓝色描边，比默认描边输入框更轻。
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        labelStyle: const TextStyle(fontSize: 13, color: muted),
        floatingLabelStyle: const TextStyle(fontSize: 12.5, color: muted),
        hintStyle: const TextStyle(fontSize: 13, color: faint),
        helperStyle: const TextStyle(fontSize: 11.5, color: muted, height: 1.3),
        errorStyle: const TextStyle(fontSize: 11.5, color: error, height: 1.3),
        prefixIconColor: muted,
        suffixIconColor: muted,
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder,
        focusedBorder: inputFocused,
        errorBorder: inputError,
        focusedErrorBorder: inputError.copyWith(
          borderSide: const BorderSide(color: error, width: 1.5),
        ),
      ),

      dialogTheme: DialogTheme(
        backgroundColor: surface,
        elevation: 16,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titleTextStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          color: ink,
        ),
        contentTextStyle: const TextStyle(
          fontSize: 13,
          height: 1.6,
          color: inkSoft,
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF1B1E26),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          height: 1.4,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),

      dividerTheme: const DividerThemeData(
        color: hairline,
        thickness: 1,
        space: 1,
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: surfaceSunken,
        thumbColor: Colors.white,
        overlayColor: primary.withOpacity(0.10),
        valueIndicatorColor: ink,
        valueIndicatorTextStyle: const TextStyle(color: Colors.white, fontSize: 11),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 2,
          pressedElevation: 4,
        ),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected) ? Colors.white : Colors.white,
        ),
        trackColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected)
              ? primary
              : const Color(0xFFDCE0E6),
        ),
      ),

      radioTheme: RadioThemeData(
        fillColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected) ? primary : faint,
        ),
      ),

      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: primary.withOpacity(0.20),
        selectionHandleColor: primary,
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: hairline),
        ),
        textStyle: const TextStyle(fontSize: 13, color: ink),
      ),

      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
      ),
    );
  }
}
