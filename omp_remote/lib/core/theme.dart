import 'dart:ui';
import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color bg;
  final Color bgAlt;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceStrong;
  final Color glass;
  final Color glassStrong;
  final Color glassBorder;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color needsYou;
  final Color running;
  final Color danger;
  final Color bubbleUser;
  final Color bubbleAssistant;
  final Color codeBg;
  final Color shadow;
  final Color blobA;
  final Color blobB;
  final Color inverseSurface;
  final Color onInverseSurface;

  const AppColors({
    required this.bg,
    required this.bgAlt,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceStrong,
    required this.glass,
    required this.glassStrong,
    required this.glassBorder,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.needsYou,
    required this.running,
    required this.danger,
    required this.bubbleUser,
    required this.bubbleAssistant,
    required this.codeBg,
    required this.shadow,
    required this.blobA,
    required this.blobB,
    required this.inverseSurface,
    required this.onInverseSurface,
  });

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(covariant ThemeExtension<AppColors>? other, double t) {
    if (other is AppColors && t > 0.5) return other;
    return this;
  }

  static const light = AppColors(
    bg: Color(0xFFF2F2F4),
    bgAlt: Color(0xFFE6E6E9),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF4F4F5),
    surfaceStrong: Color(0xFFFFFFFF),
    glass: Color(0xCCFFFFFF),
    glassStrong: Color(0xF2FFFFFF),
    glassBorder: Color(0xFFE4E4E7),
    border: Color(0xFFDCDCE0),
    textPrimary: Color(0xFF0A0A0B),
    textSecondary: Color(0xFF52525B),
    textTertiary: Color(0xFF8E8E98),
    accent: Color(0xFF111113),
    accentSoft: Color(0xFFECECEE),
    onAccent: Color(0xFFFFFFFF),
    needsYou: Color(0xFFB45309),
    running: Color(0xFF15803D),
    danger: Color(0xFFDC2626),
    bubbleUser: Color(0xFF111113),
    bubbleAssistant: Color(0xF2FFFFFF),
    codeBg: Color(0xFFF4F4F5),
    shadow: Color(0x1A000000),
    blobA: Color(0xCCFFFFFF),
    blobB: Color(0x80FFFFFF),
    inverseSurface: Color(0xFF111113),
    onInverseSurface: Color(0xFFFAFAFA),
  );

  static const dark = AppColors(
    bg: Color(0xFF0A0A0B),
    bgAlt: Color(0xFF141416),
    surface: Color(0xFF111113),
    surfaceRaised: Color(0xFF1B1B1E),
    surfaceStrong: Color(0xFF232327),
    glass: Color(0xB3161619),
    glassStrong: Color(0xE61A1A1D),
    glassBorder: Color(0x24FFFFFF),
    border: Color(0xFF2E2E33),
    textPrimary: Color(0xFFF7F7F8),
    textSecondary: Color(0xFFA1A1AA),
    textTertiary: Color(0xFF71717A),
    accent: Color(0xFFFAFAFA),
    accentSoft: Color(0xFF27272A),
    onAccent: Color(0xFF0A0A0B),
    needsYou: Color(0xFFF2B341),
    running: Color(0xFF4ADE80),
    danger: Color(0xFFF87171),
    bubbleUser: Color(0xFFF4F4F5),
    bubbleAssistant: Color(0xCC1A1A1D),
    codeBg: Color(0xFF0D0D0F),
    shadow: Color(0x80000000),
    blobA: Color(0x14FFFFFF),
    blobB: Color(0x0AFFFFFF),
    inverseSurface: Color(0xFFF4F4F5),
    onInverseSurface: Color(0xFF0A0A0B),
  );
}

extension AppColorsContext on BuildContext {
  AppColors get appColors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

class AppTheme {
  static ThemeData light() => _build(AppColors.light, Brightness.light);
  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors c, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: brightness,
    ).copyWith(
      primary: c.accent,
      onPrimary: c.onAccent,
      secondary: c.running,
      onSecondary: c.onAccent,
      surface: c.surface,
      onSurface: c.textPrimary,
      error: c.danger,
      onError: c.onAccent,
      outline: c.border,
      inverseSurface: c.inverseSurface,
      onInverseSurface: c.onInverseSurface,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    final textTheme = base.textTheme
        .apply(bodyColor: c.textPrimary, displayColor: c.textPrimary)
        .copyWith(
          headlineMedium: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: c.textPrimary,
          ),
          titleLarge: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: c.textPrimary,
          ),
          titleMedium: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
          ),
          titleSmall: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
          ),
          bodyLarge: TextStyle(
            fontSize: 15,
            height: 1.45,
            color: c.textPrimary,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: c.textPrimary,
          ),
          bodySmall: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: c.textSecondary,
          ),
          labelLarge: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
          ),
          labelMedium: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: c.textSecondary,
          ),
        );

    OutlineInputBorder inputBorder(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      extensions: [c],
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: c.textPrimary),
        actionsIconTheme: IconThemeData(color: c.textPrimary),
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.glassStrong,
        elevation: 0,
        shadowColor: c.shadow,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: c.glassBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.light
            ? Colors.white.withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.06),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: TextStyle(color: c.textTertiary, fontSize: 13.5),
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 13.5),
        floatingLabelStyle: TextStyle(color: c.accent, fontSize: 13),
        prefixIconColor: c.textTertiary,
        suffixIconColor: c.textSecondary,
        border: inputBorder(c.border),
        enabledBorder: inputBorder(c.border),
        focusedBorder: inputBorder(c.accent, width: 1.6),
        errorBorder: inputBorder(c.danger),
        focusedErrorBorder: inputBorder(c.danger, width: 1.6),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceRaised.withValues(alpha: 0.85),
        selectedColor: c.accentSoft,
        disabledColor: c.surfaceRaised.withValues(alpha: 0.5),
        checkmarkColor: c.accent,
        labelStyle: TextStyle(
          color: c.textPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: c.accent,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        shape: const StadiumBorder(),
        side: BorderSide(color: c.border),
        pressElevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          disabledBackgroundColor: c.border,
          disabledForegroundColor: c.textTertiary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          elevation: 0,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: c.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accent,
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.textPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        elevation: 3,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.sheetColor(brightness),
        modalBackgroundColor: c.sheetColor(brightness),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.sheetColor(brightness),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.inverseSurface,
        contentTextStyle: TextStyle(color: c.onInverseSurface, fontSize: 13.5),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1),
      listTileTheme: ListTileThemeData(
        iconColor: c.textSecondary,
        textColor: c.textPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return c.accent;
            }
            return c.surface.withValues(alpha: 0.7);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return c.onAccent;
            return c.textSecondary;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: c.border)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    );
  }
}

extension on AppColors {
  Color sheetColor(Brightness brightness) =>
      brightness == Brightness.light
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF1A1A1D);
}

/// Soft gradient + blurred color blobs behind frosted-glass surfaces.
class AppBackdrop extends StatelessWidget {
  final Widget child;

  const AppBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final brightness = Theme.of(context).brightness;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: brightness == Brightness.light
                  ? [const Color(0xFFFFFFFF), c.bg, c.bgAlt]
                  : [c.bg, c.bgAlt, const Color(0xFF0A0A0B)],
              stops: const [0, 0.5, 1],
            ),
          ),
        ),
        Positioned(
          top: -140,
          right: -90,
          child: IgnorePointer(
            child: _Blob(size: 320, color: c.blobA),
          ),
        ),
        Positioned(
          top: 240,
          left: -110,
          child: IgnorePointer(
            child: _Blob(size: 280, color: c.blobB),
          ),
        ),
        Positioned(
          bottom: -120,
          right: -40,
          child: IgnorePointer(
            child: _Blob(size: 260, color: c.blobB),
          ),
        ),
        child,
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  final double size;
  final Color color;

  const _Blob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

/// Frosted glass rounded container with subtle border and shadow.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final double blur;
  final bool shadow;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.radius = 22,
    this.color,
    this.borderColor,
    this.blur = 20,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final borderRadius = BorderRadius.circular(radius);
    final panel = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: color ?? c.glass,
            borderRadius: borderRadius,
            border: Border.all(color: borderColor ?? c.glassBorder),
            boxShadow: shadow
                ? [
                    BoxShadow(
                      color: c.shadow,
                      blurRadius: 26,
                      offset: const Offset(0, 12),
                    ),
                  ]
                : null,
          ),
          child: child,
        ),
      ),
    );
    if (margin == null) return panel;
    return Padding(padding: margin!, child: panel);
  }
}

/// Small frosted pill used for filters/status labels.
class GlassPill extends StatelessWidget {
  final String label;
  final Widget? leading;
  final bool selected;
  final Color? highlight;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  const GlassPill({
    super.key,
    required this.label,
    this.leading,
    this.selected = false,
    this.highlight,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final tint = highlight ?? c.accent;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.onAccent : c.textSecondary,
          ),
        ),
      ],
    );

    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: padding,
      decoration: BoxDecoration(
        color: selected
            ? tint
            : (Theme.of(context).brightness == Brightness.light
                ? Colors.white.withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.07)),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected ? tint : c.glassBorder,
        ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: tint.withValues(alpha: 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: content,
    );

    if (onTap == null) return pill;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: pill,
    );
  }
}
