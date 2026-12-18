import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// ── 色彩方案（内置 4 套）─────────────────────────────────────────────
/// 版式、字号、圆角、间距在所有主题间保持一致，仅替换色彩令牌：
/// 背景/卡片/文字灰阶 + 品牌强调色 + 品牌渐变与光晕。
class RzPalette {
  final String id;
  final String name;
  final String tagline;

  // 品牌强调色
  final Color primary;
  final Color primaryDeep;
  final Color primaryWash;

  /// 品牌渐变的起点/终点（主卡、品牌标、悬浮按钮）。
  final Color brandStart;
  final Color brandEnd;

  /// 背景顶部极淡的品牌光晕（已带透明度）。
  final Color glow;

  /// 深色面板（生成器结果卡）上的高亮小圆点。
  final Color onDarkAccent;

  // 页面与容器
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color surfaceSunken;
  final Color hairline;
  final Color hairlineStrong;

  // 文字层级
  final Color ink;
  final Color inkSoft;
  final Color muted;
  final Color faint;

  // 图表 / 多色点缀
  final List<Color> chartPalette;

  const RzPalette({
    required this.id,
    required this.name,
    required this.tagline,
    required this.primary,
    required this.primaryDeep,
    required this.primaryWash,
    required this.brandStart,
    required this.brandEnd,
    required this.glow,
    required this.onDarkAccent,
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.surfaceSunken,
    required this.hairline,
    required this.hairlineStrong,
    required this.ink,
    required this.inkSoft,
    required this.muted,
    required this.faint,
    required this.chartPalette,
  });
}

/// 内置主题定义。默认第一项「松烟 · 墨绿」。
class RzPalettes {
  RzPalettes._();

  static const RzPalette green = RzPalette(
    id: 'green',
    name: '松烟 · 墨绿',
    tagline: '沉稳安心',
    primary: Color(0xFF0F766E),
    primaryDeep: Color(0xFF0B5A54),
    primaryWash: Color(0xFFE3F1EE),
    brandStart: Color(0xFF16998C),
    brandEnd: Color(0xFF0B5A54),
    glow: Color(0x140F766E),
    onDarkAccent: Color(0xFF5ED1C4),
    background: Color(0xFFF3F6F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF1F5F4),
    surfaceSunken: Color(0xFFE7EEEC),
    hairline: Color(0xFFE1E8E6),
    hairlineStrong: Color(0xFFCBD9D5),
    ink: Color(0xFF101917),
    inkSoft: Color(0xFF33423F),
    muted: Color(0xFF5F6F6B),
    faint: Color(0xFF6F7D79),
    chartPalette: [
      Color(0xFF0F766E),
      Color(0xFF3E8E68),
      Color(0xFFC2740A),
      Color(0xFF6D5BD0),
      Color(0xFFB4532A),
      Color(0xFF64748B),
      Color(0xFFA3BDB7),
    ],
  );

  static const RzPalette terracotta = RzPalette(
    id: 'terracotta',
    name: '暖白 · 赤陶',
    tagline: '温暖手作',
    primary: Color(0xFFB04E28),
    primaryDeep: Color(0xFF8A3B1D),
    primaryWash: Color(0xFFF8E9DF),
    brandStart: Color(0xFFC9663B),
    brandEnd: Color(0xFF8A3B1D),
    glow: Color(0x16B04E28),
    onDarkAccent: Color(0xFFF0A07A),
    background: Color(0xFFF7F4F0),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF3EEE8),
    surfaceSunken: Color(0xFFEAE3DB),
    hairline: Color(0xFFE8DFD5),
    hairlineStrong: Color(0xFFD8CABD),
    ink: Color(0xFF1E1613),
    inkSoft: Color(0xFF3F342E),
    muted: Color(0xFF6E625A),
    faint: Color(0xFF83766C),
    chartPalette: [
      Color(0xFFB04E28),
      Color(0xFF0F766E),
      Color(0xFFC58B1B),
      Color(0xFF5B6C8F),
      Color(0xFF9A5B7C),
      Color(0xFF7B736C),
      Color(0xFFC9B5A5),
    ],
  );

  static const RzPalette mono = RzPalette(
    id: 'mono',
    name: '冷白 · 墨黑',
    tagline: '极简克制',
    primary: Color(0xFF1D2126),
    primaryDeep: Color(0xFF0B0D10),
    primaryWash: Color(0xFFE8EAEC),
    brandStart: Color(0xFF343B44),
    brandEnd: Color(0xFF101214),
    glow: Color(0x121D2126),
    onDarkAccent: Color(0xFFC9CED6),
    background: Color(0xFFF4F4F3),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEFEFF0),
    surfaceSunken: Color(0xFFE6E7E9),
    hairline: Color(0xFFE3E4E6),
    hairlineStrong: Color(0xFFCFD2D6),
    ink: Color(0xFF111418),
    inkSoft: Color(0xFF33373D),
    muted: Color(0xFF5F646B),
    faint: Color(0xFF737880),
    chartPalette: [
      Color(0xFF1D2126),
      Color(0xFF6B7280),
      Color(0xFFA16207),
      Color(0xFF0F766E),
      Color(0xFF6D5BD0),
      Color(0xFFB4532A),
      Color(0xFF9CA3AF),
    ],
  );

  static const RzPalette fig = RzPalette(
    id: 'fig',
    name: '雾白 · 无花果',
    tagline: '优雅个性',
    primary: Color(0xFF6C4A9C),
    primaryDeep: Color(0xFF53387A),
    primaryWash: Color(0xFFEDE6F5),
    brandStart: Color(0xFF825BB5),
    brandEnd: Color(0xFF53387A),
    glow: Color(0x146C4A9C),
    onDarkAccent: Color(0xFFB9A0E0),
    background: Color(0xFFF6F3F8),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF2EEF6),
    surfaceSunken: Color(0xFFE9E3F0),
    hairline: Color(0xFFE6E0ED),
    hairlineStrong: Color(0xFFD3CAE0),
    ink: Color(0xFF17131D),
    inkSoft: Color(0xFF372F43),
    muted: Color(0xFF6D647A),
    faint: Color(0xFF7E748C),
    chartPalette: [
      Color(0xFF6C4A9C),
      Color(0xFF0F766E),
      Color(0xFFC2740A),
      Color(0xFF3E6FA8),
      Color(0xFFB4532A),
      Color(0xFF7A7F87),
      Color(0xFFB8A8CC),
    ],
  );

  static const List<RzPalette> all = [green, terracotta, mono, fig];
}

/// ── 设计方向：现代效率工具风（小字号 / 高信息密度）─────────────────
/// 以 Material 3 + Apple HIG 为底：
///   · 冷/暖浅色背景 + 纯白卡片，只靠细边框和极浅的双层阴影分层；
///   · 全 App 唯一强调色由当前 [RzPalette] 决定（默认松烟墨绿）；
///   · 弱灰 faint 加深到约 4:1 对比度，保证 10–11px 小字也能看清；
///   · 全部使用系统无衬线字体，数字等宽；字号整体偏小 1–2 号，间距收紧；
///   · 圆角统一 12 / 14 / 16，按钮高 44，行高紧凑；
///   · 动效短促克制（220ms 上浮淡入），尊重系统「减少动态效果」。
class AppTheme {
  AppTheme._();

  static const String defaultPaletteId = 'green';

  /// 当前配色。切主题时改这个 ValueNotifier，App 根节点会整体重建。
  static final ValueNotifier<RzPalette> paletteNotifier =
      ValueNotifier<RzPalette>(RzPalettes.green);

  static RzPalette get palette => paletteNotifier.value;

  static RzPalette paletteById(String? id) {
    for (final p in RzPalettes.all) {
      if (p.id == id) return p;
    }
    return RzPalettes.green;
  }

  static void applyPalette(String? id) {
    final next = paletteById(id);
    if (paletteNotifier.value.id == next.id) return;
    paletteNotifier.value = next;
  }

  // ── 色彩令牌（跟随当前主题）──────────────────────────────────────────
  static Color get background => palette.background;
  static Color get surface => palette.surface;
  static Color get surfaceAlt => palette.surfaceAlt;
  static Color get surfaceSunken => palette.surfaceSunken;
  static Color get hairline => palette.hairline;
  static Color get hairlineStrong => palette.hairlineStrong;

  static Color get ink => palette.ink;
  static Color get inkSoft => palette.inkSoft;
  static Color get muted => palette.muted;
  static Color get faint => palette.faint;

  static Color get primary => palette.primary;
  static Color get primaryDeep => palette.primaryDeep;
  static Color get primaryWash => palette.primaryWash;
  static Color get brandStart => palette.brandStart;
  static Color get brandEnd => palette.brandEnd;
  static Color get glow => palette.glow;
  static Color get onDarkAccent => palette.onDarkAccent;

  static List<Color> get chartPalette => palette.chartPalette;

  // ── 语义状态色（各主题保持一致，红色只用于报错/危险）──────────────────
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

  // ── 全局主题 ────────────────────────────────────────────────────────
  static ThemeData get light {
    final p = palette;
    final scheme = ColorScheme.fromSeed(
      seedColor: p.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: p.primary,
      onPrimary: Colors.white,
      primaryContainer: p.primaryWash,
      onPrimaryContainer: p.primaryDeep,
      secondary: p.ink,
      onSecondary: Colors.white,
      secondaryContainer: p.primaryWash,
      onSecondaryContainer: p.primaryDeep,
      surface: p.surface,
      onSurface: p.ink,
      background: p.background,
      onBackground: p.ink,
      error: error,
      onError: Colors.white,
      errorContainer: errorWash,
      onErrorContainer: errorDeep,
      surfaceVariant: p.surfaceAlt,
      onSurfaceVariant: p.inkSoft,
      outline: p.hairlineStrong,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: p.hairline, width: 1),
    );
    final inputFocused = OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: p.primary, width: 1.5),
    );
    const inputError = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: error, width: 1.2),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.surface,
      cardColor: p.surface,
      dividerColor: p.hairline,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      // 用无黑色遮罩的轻量转场替换系统 Zoom 转场（后者切页时四周会暗一下）。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: RzPageTransitionsBuilder(),
          TargetPlatform.iOS: RzPageTransitionsBuilder(),
        },
      ),

      textTheme: TextTheme(
        bodyLarge: TextStyle(fontSize: 14, height: 1.55, color: p.ink),
        bodyMedium: TextStyle(fontSize: 13, height: 1.55, color: p.ink),
        bodySmall: TextStyle(fontSize: 11.5, height: 1.5, color: p.muted),
        titleLarge: TextStyle(
          fontSize: 20,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: p.ink,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: p.ink,
        ),
        labelLarge: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ).apply(bodyColor: p.ink, displayColor: p.ink),

      iconTheme: IconThemeData(color: p.inkSoft, size: 20),

      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          color: p.ink,
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          primary: p.primary,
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
          primary: p.ink,
          backgroundColor: p.surface,
          side: BorderSide(color: p.hairlineStrong, width: 1),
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
          primary: p.primary,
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
        backgroundColor: p.primary,
        foregroundColor: Colors.white,
        elevation: 2,
        focusElevation: 3,
        hoverElevation: 3,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),

      // Apple 风格：白底细边，聚焦时用主题强调色描边。
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        labelStyle: TextStyle(fontSize: 13, color: p.muted),
        floatingLabelStyle: TextStyle(fontSize: 12.5, color: p.muted),
        hintStyle: TextStyle(fontSize: 13, color: p.faint),
        helperStyle: TextStyle(fontSize: 11.5, color: p.muted, height: 1.3),
        errorStyle: const TextStyle(fontSize: 11.5, color: error, height: 1.3),
        prefixIconColor: p.muted,
        suffixIconColor: p.muted,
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
        backgroundColor: p.surface,
        elevation: 16,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          color: p.ink,
        ),
        contentTextStyle: TextStyle(
          fontSize: 13,
          height: 1.6,
          color: p.inkSoft,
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

      dividerTheme: DividerThemeData(
        color: p.hairline,
        thickness: 1,
        space: 1,
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: p.primary,
        inactiveTrackColor: p.surfaceSunken,
        thumbColor: Colors.white,
        overlayColor: p.primary.withOpacity(0.10),
        valueIndicatorColor: p.ink,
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
          (states) => Colors.white,
        ),
        trackColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected)
              ? p.primary
              : const Color(0xFFDCE0E6),
        ),
      ),

      radioTheme: RadioThemeData(
        fillColor: MaterialStateProperty.resolveWith(
          (states) => states.contains(MaterialState.selected) ? p.primary : p.faint,
        ),
      ),

      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.primary,
        selectionColor: p.primary.withOpacity(0.20),
        selectionHandleColor: p.primary,
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: p.hairline),
        ),
        textStyle: TextStyle(fontSize: 13, color: p.ink),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
      ),
    );
  }
}


/// 轻量页面转场：新页面淡入并从右侧轻微滑入（3.5%），旧页面保持静止。
/// 不使用系统 Zoom 转场的 60% 黑色遮罩与页面缩放，避免切页时整屏或四周
/// 发黑一下；返回时新页面淡出滑回，旧页面始终在下方可见。
class RzPageTransitionsBuilder extends PageTransitionsBuilder {
  const RzPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.035, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
