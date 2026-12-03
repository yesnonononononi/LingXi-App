import 'package:material_ui/material_ui.dart';

/// LingXi 主题颜色令牌扩展，1:1 对齐桌面端 `tokens.css` 的暗色与亮色语义色板。
@immutable
class LxColors extends ThemeExtension<LxColors> {
  const LxColors({
    required this.isDark,
    required this.canvas,
    required this.canvasSubtle,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSunken,
    required this.surfaceHover,
    required this.surfaceSelected,
    required this.fieldBg,
    required this.fieldPlaceholder,
    required this.fieldBorderFocus,
    required this.userBubbleBg,
    required this.userBubbleInk,
    required this.textPrimary,
    required this.textPrimarySoft,
    required this.textSecondary,
    required this.textTertiary,
    required this.textMuted,
    required this.textFaint,
    required this.textOnAccent,
    required this.borderSubtle,
    required this.borderDefault,
    required this.borderStrong,
    required this.accent,
    required this.accentHover,
    required this.accentSoft,
    required this.infoSoft,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.dangerBorder,
    required this.codeBg,
    required this.codeBlockBg,
    required this.codeBlockBorder,
    required this.codeToolbarBg,
    required this.codeToolbarInk,
    required this.codeLangInk,
    required this.codeText,
    required this.inlineCodeBg,
    required this.diffAddBg,
    required this.diffDelBg,
    required this.diffAddInk,
    required this.diffDelInk,
  });

  final bool isDark;
  final Color canvas;
  final Color canvasSubtle;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSunken;
  final Color surfaceHover;
  final Color surfaceSelected;
  final Color fieldBg;
  final Color fieldPlaceholder;
  final Color fieldBorderFocus;
  final Color userBubbleBg;
  final Color userBubbleInk;
  final Color textPrimary;
  final Color textPrimarySoft;
  final Color textSecondary;
  final Color textTertiary;
  final Color textMuted;
  final Color textFaint;
  final Color textOnAccent;
  final Color borderSubtle;
  final Color borderDefault;
  final Color borderStrong;
  final Color accent;
  final Color accentHover;
  final Color accentSoft;
  final Color infoSoft;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color dangerBorder;
  final Color codeBg;
  final Color codeBlockBg;
  final Color codeBlockBorder;
  final Color codeToolbarBg;
  final Color codeToolbarInk;
  final Color codeLangInk;
  final Color codeText;
  final Color inlineCodeBg;
  final Color diffAddBg;
  final Color diffDelBg;
  final Color diffAddInk;
  final Color diffDelInk;

  /// 桌面端暗色默认令牌（`tokens.css :root`）。
  static const dark = LxColors(
    isDark: true,
    canvas: Color(0xFF000000),
    canvasSubtle: Color(0xFF050505),
    surface: Color(0xFF080808),
    surfaceElevated: Color(0xE6000000),
    surfaceSunken: Color(0xFF030304),
    surfaceHover: Color(0x0AFFFFFF),
    surfaceSelected: Color(0x1AFFFFFF),
    fieldBg: Color(0xFF1B1B1D),
    fieldPlaceholder: Color(0xFF71717A),
    fieldBorderFocus: Color(0xA6FFFFFF),
    userBubbleBg: Color(0xFF27272A),
    userBubbleInk: Color(0xFFF4F4F5),
    textPrimary: Color(0xFFFFFFFF),
    textPrimarySoft: Color(0xFFF4F4F5),
    textSecondary: Color(0xFFE4E4E7),
    textTertiary: Color(0xFFD4D4D8),
    textMuted: Color(0xFF9F9FA9),
    textFaint: Color(0xFF71717B),
    textOnAccent: Color(0xFF0A0A0A),
    borderSubtle: Color(0x1AFFFFFF),
    borderDefault: Color(0x26FFFFFF),
    borderStrong: Color(0x33FFFFFF),
    accent: Color(0xFFFFFFFF),
    accentHover: Color(0xFFE4E4E7),
    accentSoft: Color(0x1AFFFFFF),
    infoSoft: Color(0x1AFFFFFF),
    success: Color(0xFF22C55E),
    successSoft: Color(0x1F22C55E),
    warning: Color(0xFFF59E0B),
    warningSoft: Color(0x1AF99C00),
    danger: Color(0xFFFFA2A2),
    dangerSoft: Color(0x1FEF4444),
    dangerBorder: Color(0x9982181A),
    codeBg: Color(0xFF08080A),
    codeBlockBg: Color(0xFF0D0D10),
    codeBlockBorder: Color(0x14FFFFFF),
    codeToolbarBg: Color(0xFF121215),
    codeToolbarInk: Color(0xFFA1A1AA),
    codeLangInk: Color(0xFFA1A1AA),
    codeText: Color(0xFFE4E4E7),
    inlineCodeBg: Color(0x14FFFFFF),
    diffAddBg: Color(0x3322C55E),
    diffDelBg: Color(0x33EF4444),
    diffAddInk: Color(0xFF22C55E),
    diffDelInk: Color(0xFFFFA2A2),
  );

  /// 桌面端亮色令牌（`tokens.css html.light`）。
  static const light = LxColors(
    isDark: false,
    canvas: Color(0xFFFFFFFF),
    canvasSubtle: Color(0xFFFAFAFA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFF4F4F5),
    surfaceHover: Color(0x0D000000),
    surfaceSelected: Color(0xFFF3F4F6),
    fieldBg: Color(0xFFFAFAFA),
    fieldPlaceholder: Color(0xFFA1A1AA),
    fieldBorderFocus: Color(0xFF0A0A0A),
    userBubbleBg: Color(0xFFF4F4F5),
    userBubbleInk: Color(0xFF27272A),
    textPrimary: Color(0xFF0A0A0A),
    textPrimarySoft: Color(0xFF262626),
    textSecondary: Color(0xFF3F3F46),
    textTertiary: Color(0xFF52525B),
    textMuted: Color(0xFF71717A),
    textFaint: Color(0xFFA1A1AA),
    textOnAccent: Color(0xFFFFFFFF),
    borderSubtle: Color(0xFFE5E5E5),
    borderDefault: Color(0xFFE5E5E5),
    borderStrong: Color(0xFFD4D4D8),
    accent: Color(0xFF0A0A0A),
    accentHover: Color(0xFF262626),
    accentSoft: Color(0x0D000000),
    infoSoft: Color(0x0F000000),
    success: Color(0xFF16A34A),
    successSoft: Color(0x1A16A34A),
    warning: Color(0xFFD97706),
    warningSoft: Color(0xFFFFFBEB),
    danger: Color(0xFFE7000B),
    dangerSoft: Color(0x14DC2626),
    dangerBorder: Color(0xFFFFC9C9),
    codeBg: Color(0xFFF4F4F5),
    codeBlockBg: Color(0xFFFAFAFA),
    codeBlockBorder: Color(0xFFE4E4E7),
    codeToolbarBg: Color(0xFFF4F4F5),
    codeToolbarInk: Color(0xFF52525B),
    codeLangInk: Color(0xFF71717A),
    codeText: Color(0xFF27272A),
    inlineCodeBg: Color(0x0F000000),
    diffAddBg: Color(0x3822C55E),
    diffDelBg: Color(0x29EF4444),
    diffAddInk: Color(0xFF088F50),
    diffDelInk: Color(0xFFB42C3F),
  );

  @override
  LxColors copyWith({
    bool? isDark,
    Color? canvas,
    Color? canvasSubtle,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceSunken,
    Color? surfaceHover,
    Color? surfaceSelected,
    Color? fieldBg,
    Color? fieldPlaceholder,
    Color? fieldBorderFocus,
    Color? userBubbleBg,
    Color? userBubbleInk,
    Color? textPrimary,
    Color? textPrimarySoft,
    Color? textSecondary,
    Color? textTertiary,
    Color? textMuted,
    Color? textFaint,
    Color? textOnAccent,
    Color? borderSubtle,
    Color? borderDefault,
    Color? borderStrong,
    Color? accent,
    Color? accentHover,
    Color? accentSoft,
    Color? infoSoft,
    Color? success,
    Color? successSoft,
    Color? warning,
    Color? warningSoft,
    Color? danger,
    Color? dangerSoft,
    Color? dangerBorder,
    Color? codeBg,
    Color? codeBlockBg,
    Color? codeBlockBorder,
    Color? codeToolbarBg,
    Color? codeToolbarInk,
    Color? codeLangInk,
    Color? codeText,
    Color? inlineCodeBg,
    Color? diffAddBg,
    Color? diffDelBg,
    Color? diffAddInk,
    Color? diffDelInk,
  }) {
    return LxColors(
      isDark: isDark ?? this.isDark,
      canvas: canvas ?? this.canvas,
      canvasSubtle: canvasSubtle ?? this.canvasSubtle,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceSelected: surfaceSelected ?? this.surfaceSelected,
      fieldBg: fieldBg ?? this.fieldBg,
      fieldPlaceholder: fieldPlaceholder ?? this.fieldPlaceholder,
      fieldBorderFocus: fieldBorderFocus ?? this.fieldBorderFocus,
      userBubbleBg: userBubbleBg ?? this.userBubbleBg,
      userBubbleInk: userBubbleInk ?? this.userBubbleInk,
      textPrimary: textPrimary ?? this.textPrimary,
      textPrimarySoft: textPrimarySoft ?? this.textPrimarySoft,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      textMuted: textMuted ?? this.textMuted,
      textFaint: textFaint ?? this.textFaint,
      textOnAccent: textOnAccent ?? this.textOnAccent,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderDefault: borderDefault ?? this.borderDefault,
      borderStrong: borderStrong ?? this.borderStrong,
      accent: accent ?? this.accent,
      accentHover: accentHover ?? this.accentHover,
      accentSoft: accentSoft ?? this.accentSoft,
      infoSoft: infoSoft ?? this.infoSoft,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
      warning: warning ?? this.warning,
      warningSoft: warningSoft ?? this.warningSoft,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      dangerBorder: dangerBorder ?? this.dangerBorder,
      codeBg: codeBg ?? this.codeBg,
      codeBlockBg: codeBlockBg ?? this.codeBlockBg,
      codeBlockBorder: codeBlockBorder ?? this.codeBlockBorder,
      codeToolbarBg: codeToolbarBg ?? this.codeToolbarBg,
      codeToolbarInk: codeToolbarInk ?? this.codeToolbarInk,
      codeLangInk: codeLangInk ?? this.codeLangInk,
      codeText: codeText ?? this.codeText,
      inlineCodeBg: inlineCodeBg ?? this.inlineCodeBg,
      diffAddBg: diffAddBg ?? this.diffAddBg,
      diffDelBg: diffDelBg ?? this.diffDelBg,
      diffAddInk: diffAddInk ?? this.diffAddInk,
      diffDelInk: diffDelInk ?? this.diffDelInk,
    );
  }

  @override
  LxColors lerp(ThemeExtension<LxColors>? other, double t) {
    if (other is! LxColors) return this;
    return LxColors(
      isDark: t < 0.5 ? isDark : other.isDark,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      canvasSubtle: Color.lerp(canvasSubtle, other.canvasSubtle, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceSunken: Color.lerp(surfaceSunken, other.surfaceSunken, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceSelected: Color.lerp(surfaceSelected, other.surfaceSelected, t)!,
      fieldBg: Color.lerp(fieldBg, other.fieldBg, t)!,
      fieldPlaceholder: Color.lerp(fieldPlaceholder, other.fieldPlaceholder, t)!,
      fieldBorderFocus: Color.lerp(fieldBorderFocus, other.fieldBorderFocus, t)!,
      userBubbleBg: Color.lerp(userBubbleBg, other.userBubbleBg, t)!,
      userBubbleInk: Color.lerp(userBubbleInk, other.userBubbleInk, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textPrimarySoft: Color.lerp(textPrimarySoft, other.textPrimarySoft, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      textOnAccent: Color.lerp(textOnAccent, other.textOnAccent, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderDefault: Color.lerp(borderDefault, other.borderDefault, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentHover: Color.lerp(accentHover, other.accentHover, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      infoSoft: Color.lerp(infoSoft, other.infoSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      dangerBorder: Color.lerp(dangerBorder, other.dangerBorder, t)!,
      codeBg: Color.lerp(codeBg, other.codeBg, t)!,
      codeBlockBg: Color.lerp(codeBlockBg, other.codeBlockBg, t)!,
      codeBlockBorder: Color.lerp(codeBlockBorder, other.codeBlockBorder, t)!,
      codeToolbarBg: Color.lerp(codeToolbarBg, other.codeToolbarBg, t)!,
      codeToolbarInk: Color.lerp(codeToolbarInk, other.codeToolbarInk, t)!,
      codeLangInk: Color.lerp(codeLangInk, other.codeLangInk, t)!,
      codeText: Color.lerp(codeText, other.codeText, t)!,
      inlineCodeBg: Color.lerp(inlineCodeBg, other.inlineCodeBg, t)!,
      diffAddBg: Color.lerp(diffAddBg, other.diffAddBg, t)!,
      diffDelBg: Color.lerp(diffDelBg, other.diffDelBg, t)!,
      diffAddInk: Color.lerp(diffAddInk, other.diffAddInk, t)!,
      diffDelInk: Color.lerp(diffDelInk, other.diffDelInk, t)!,
    );
  }
}

/// 从 BuildContext 读取当前主题的 LingXi 令牌。
extension LxColorsContext on BuildContext {
  LxColors get lx => Theme.of(this).extension<LxColors>() ?? LxColors.dark;
}

/// 等宽字体回落栈，对应桌面端 `--font-lx-code`。
const String lxMonoFontFamily = 'monospace';

/// 构建与桌面端视觉一致的亮/暗主题。
ThemeData buildLxTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final colors = isDark ? LxColors.dark : LxColors.light;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: colors.canvas,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.textOnAccent,
      secondary: colors.textSecondary,
      onSecondary: colors.canvas,
      error: colors.danger,
      onError: colors.textOnAccent,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      outline: colors.borderDefault,
    ),
    dividerColor: colors.borderSubtle,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.borderSubtle),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.fieldBg,
      contentTextStyle: TextStyle(color: colors.textPrimary, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.borderDefault),
      ),
    ),
    extensions: [colors],
  );
}
