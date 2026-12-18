import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// ── 设计方向：「纸墨朱印」现代东方编辑风 ──────────────────────────────
/// 把「然之」当成一本封面贴了朱砂私印的线装私册来设计：
///   · 底色是宣纸暖白（paper），文字是暖调墨黑（ink），不用纯白纯黑；
///   · 全 App 只有一个强调色 —— 朱砂（cinnabar），只用在关键动作、印章和当前选中态；
///   · 标题与大号数字用宋体（RanzhiSerif，思源宋体子集），正文用系统黑体保证可读；
///   · 方角细线、硬投影、发丝分隔线替代圆润气泡卡片，做出纸面印刷的秩序感；
///   · 青（jade）仅作成功/同步状态的点缀，赭（ochre）仅作中等强度提示。
///
/// 记忆点：朱砂方印「然」/「密」+ 宋体大标题 + 墨色底栏。
class AppTheme {
  AppTheme._();

  // ── 色彩令牌 ────────────────────────────────────────────────────────
  static const Color paper = Color(0xFFF4EFE5); // 宣纸底
  static const Color paperDeep = Color(0xFFEAE2D3); // 更深一层的纸（内嵌区域）
  static const Color surface = Color(0xFFFBF8F2); // 纸面卡片
  static const Color ink = Color(0xFF1C1A17); // 墨（暖调近黑）
  static const Color inkSoft = Color(0xFF4B463D); // 淡墨（正文次级）
  static const Color muted = Color(0xFF6B6355); // 注释灰（在纸上 ≈5.2:1）
  static const Color hairline = Color(0xFFD6CCBA); // 发丝线
  static const Color cinnabar = Color(0xFFB23A2B); // 朱砂（唯一强调色）
  static const Color cinnabarDeep = Color(0xFF8E2519); // 朱砂（按压/危险）
  static const Color cinnabarWash = Color(0xFFF2E2DC); // 朱砂淡染底
  static const Color jade = Color(0xFF2F5D50); // 青（成功/同步）
  static const Color jadeWash = Color(0xFFE2EBE5); // 青淡染底
  static const Color ochre = Color(0xFF94661F); // 赭（中等强度）
  static const Color ochreWash = Color(0xFFF1E6D2); // 赭淡染底

  // ── 兼容旧命名的语义别名 ────────────────────────────────────────────
  static const Color primary = cinnabar;
  static const Color primaryDark = cinnabarDeep;
  static const Color accent = jade;
  static const Color background = paper;
  static const Color error = cinnabarDeep;

  // ── 图表色板（墨 → 朱 → 赭 → 青 → 灰墨） ──────────────────────────
  static const List<Color> chartPalette = [
    Color(0xFF1C1A17),
    Color(0xFFB23A2B),
    Color(0xFF94661F),
    Color(0xFF2F5D50),
    Color(0xFF6B6355),
    Color(0xFF8C7B65),
    Color(0xFFC7B59C),
  ];

  // ── 字体 ────────────────────────────────────────────────────────────
  /// 展示字：思源宋体子集（标题、大数字、印章字）。
  static const String serif = 'RanzhiSerif';
  static const String mono = 'monospace';

  static TextStyle serifText(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color color = ink,
    double letterSpacing = 1.0,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: serif,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
      // 数字等宽，避免大号统计数字跳动
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// 密码强度对应的语义色：弱→朱砂，中→赭，强→青。
  static Color strengthColor(int score) {
    if (score <= 1) return cinnabar;
    if (score == 2) return ochre;
    return jade;
  }

  // ── 全局主题 ────────────────────────────────────────────────────────
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: cinnabar,
      brightness: Brightness.light,
    ).copyWith(
      primary: cinnabar,
      onPrimary: surface,
      primaryContainer: cinnabarWash,
      onPrimaryContainer: cinnabarDeep,
      secondary: jade,
      onSecondary: surface,
      secondaryContainer: jadeWash,
      onSecondaryContainer: ink,
      surface: surface,
      onSurface: ink,
      background: paper,
      onBackground: ink,
      error: error,
      onError: surface,
      errorContainer: cinnabarWash,
      onErrorContainer: cinnabarDeep,
      surfaceVariant: paperDeep,
      onSurfaceVariant: inkSoft,
      outline: muted,
    );

    const inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(6)),
      borderSide: BorderSide(color: hairline, width: 1),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: paper,
      canvasColor: surface,
      cardColor: surface,
      dividerColor: hairline,
      splashFactory: InkRipple.splashFactory,

      textTheme: const TextTheme(
        bodyLarge: TextStyle(fontSize: 15, height: 1.6, color: ink),
        bodyMedium: TextStyle(fontSize: 14, height: 1.6, color: ink),
        bodySmall: TextStyle(fontSize: 12, height: 1.55, color: muted),
        titleLarge: TextStyle(
          fontFamily: serif,
          fontSize: 22,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
          color: ink,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
        ),
      ).apply(bodyColor: ink, displayColor: ink),

      iconTheme: const IconThemeData(color: inkSoft, size: 22),

      appBarTheme: AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: serifText(20, letterSpacing: 1.2),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          primary: cinnabar,
          onPrimary: surface,
          elevation: 0,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.0,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          primary: ink,
          side: const BorderSide(color: ink, width: 1),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          primary: cinnabar,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cinnabar,
        foregroundColor: surface,
        elevation: 2,
        highlightElevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        labelStyle: const TextStyle(fontSize: 14, color: muted, letterSpacing: 0.3),
        floatingLabelStyle: const TextStyle(color: inkSoft, letterSpacing: 0.4),
        hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF9C9384)),
        helperStyle: const TextStyle(fontSize: 12, color: muted),
        errorStyle: const TextStyle(fontSize: 12, color: error, height: 1.3),
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: hairline.withOpacity(0.5), width: 1),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: ink, width: 1.6),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: error, width: 1),
        ),
        focusedErrorBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: error, width: 1.6),
        ),
      ),

      dialogTheme: DialogTheme(
        backgroundColor: surface,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: hairline),
        ),
        titleTextStyle: serifText(19, letterSpacing: 1.2),
        contentTextStyle: const TextStyle(
          fontSize: 14,
          height: 1.65,
          color: inkSoft,
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: const TextStyle(
          color: surface,
          fontSize: 13,
          height: 1.45,
          letterSpacing: 0.3,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),

      dividerTheme: const DividerThemeData(
        color: hairline,
        thickness: 1,
        space: 1,
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: cinnabar,
        inactiveTrackColor: paperDeep,
        thumbColor: ink,
        overlayColor: cinnabar.withOpacity(0.12),
        valueIndicatorColor: ink,
        valueIndicatorTextStyle: const TextStyle(color: surface, fontSize: 12),
        trackHeight: 3,
      ),

      switchTheme: SwitchThemeData(
        thumbColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected) ? surface : muted,
        ),
        trackColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected)
              ? cinnabar
              : const Color(0xFFD9D0BF),
        ),
        overlayColor: MaterialStateProperty.all(cinnabar.withOpacity(0.10)),
      ),

      radioTheme: RadioThemeData(
        fillColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected)
              ? cinnabar
              : muted,
        ),
      ),

      textSelectionTheme: TextSelectionThemeData(
        cursorColor: cinnabar,
        selectionColor: cinnabar.withOpacity(0.22),
        selectionHandleColor: cinnabar,
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: hairline),
        ),
        textStyle: const TextStyle(fontSize: 14, color: ink),
      ),

      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
      ),
    );
  }
}
