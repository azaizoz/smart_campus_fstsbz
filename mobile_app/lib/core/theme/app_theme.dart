import 'package:flutter/material.dart';

/// Design V3 « Campus OS » tokens (preview mon-campus-design-v3-preview,
/// conception 15-design-v3.md).
///
/// Porcelain + ink neutrals, ONE switchable primary (5 themes in
/// Paramètres > Thèmes), ONE mint accent for presence/success/Focus.
/// Dark mode is deep noir: pure black background. Light/dark is
/// independent from the chosen primary theme.
///
/// Legacy names (teal/pink/lime/…) are kept so every existing screen
/// restyles through the tokens without touching its logic. The four
/// primary-driven fields are mutable and refreshed by [AppColors.apply]
/// whenever the user picks another theme; the whole app rebuilds from
/// the provider change, so every read sees the new colour.
class AppColors {
  static const Color cream = Color(0xFFF7F7F8); // porcelain background
  static const Color ink = Color(0xFF14161A); // primary text (light)
  static const Color darkSurface = Color(0xFF141416); // card on noir
  static const Color muted = Color(0xFF71717A); // secondary text, both modes
  static const Color line = Color(0xFFE4E5E8); // light divider/border
  static const Color lineDark = Color(0xFF26262A); // noir divider/border
  static const Color noir = Color(0xFF000000); // dark background
  static const Color yellow = Color(0xFFFFB020); // warning amber (sparse)
  static const Color warning = Color(0xFFB45309);
  static const Color error = Color(0xFFB42318);
  static const Color qrBlack = Color(0xFF0A0A0A); // QR Présence button

  // Primary-driven legacy aliases — refreshed by [apply].
  static Color teal = PrimaryTheme.royal.primary; // primary
  static Color tealLight = PrimaryTheme.royal.noir; // primary on noir
  static Color pink = PrimaryTheme.royal.primary; // former accent → primary
  static Color lime = PrimaryTheme.royal.accent; // mint accent

  /// Point the legacy aliases at [theme]. Called from the app root on
  /// every build (cheap field writes, no allocation).
  static void apply(PrimaryTheme theme) {
    teal = theme.primary;
    tealLight = theme.noir;
    pink = theme.primary;
    lime = theme.accent;
  }
}

/// The five user-selectable primary themes (Paramètres > Thèmes).
/// Values are exactly the preview palettes: primary, tint, soft, deep,
/// noir variant, and the mint accent (teal for burnt orange so the
/// accent never clashes with the primary).
enum PrimaryTheme {
  royal(
    id: 'royal',
    labelFr: 'Bleu royal',
    labelAr: 'أزرق ملكي',
    primary: Color(0xFF2563EB),
    tint: Color(0xFFDBEAFE),
    soft: Color(0xFFBFDBFE),
    deep: Color(0xFF1E40AF),
    noir: Color(0xFF60A5FA),
    accent: Color(0xFF0E9F7A),
    accentTint: Color(0xFFDFF5EE),
    accentDeep: Color(0xFF06735A),
    accentNoir: Color(0xFF34D399),
  ),
  emerald(
    id: 'emerald',
    labelFr: 'Émeraude',
    labelAr: 'زمردي',
    primary: Color(0xFF0F766E),
    tint: Color(0xFFCCFBF1),
    soft: Color(0xFF99F6E4),
    deep: Color(0xFF115E59),
    noir: Color(0xFF2DD4BF),
    accent: Color(0xFF0E9F7A),
    accentTint: Color(0xFFDFF5EE),
    accentDeep: Color(0xFF06735A),
    accentNoir: Color(0xFF34D399),
  ),
  crimson(
    id: 'crimson',
    labelFr: 'Crimson',
    labelAr: 'قرمزي',
    primary: Color(0xFFBE123C),
    tint: Color(0xFFFFE4E6),
    soft: Color(0xFFFECDD3),
    deep: Color(0xFF881337),
    noir: Color(0xFFFB7185),
    accent: Color(0xFF0E9F7A),
    accentTint: Color(0xFFDFF5EE),
    accentDeep: Color(0xFF06735A),
    accentNoir: Color(0xFF34D399),
  ),
  orange(
    id: 'orange',
    labelFr: 'Orange brûlé',
    labelAr: 'برتقالي محروق',
    primary: Color(0xFFC2410C),
    tint: Color(0xFFFFEDD5),
    soft: Color(0xFFFED7AA),
    deep: Color(0xFF7C2D12),
    noir: Color(0xFFFB923C),
    accent: Color(0xFF0F766E),
    accentTint: Color(0xFFCCFBF1),
    accentDeep: Color(0xFF115E59),
    accentNoir: Color(0xFF2DD4BF),
  ),
  violet(
    id: 'violet',
    labelFr: 'Violet',
    labelAr: 'بنفسجي',
    primary: Color(0xFF7C3AED),
    tint: Color(0xFFEDE9FE),
    soft: Color(0xFFDDD6FE),
    deep: Color(0xFF5B21B6),
    noir: Color(0xFFA78BFA),
    accent: Color(0xFF0E9F7A),
    accentTint: Color(0xFFDFF5EE),
    accentDeep: Color(0xFF06735A),
    accentNoir: Color(0xFF34D399),
  );

  const PrimaryTheme({
    required this.id,
    required this.labelFr,
    required this.labelAr,
    required this.primary,
    required this.tint,
    required this.soft,
    required this.deep,
    required this.noir,
    required this.accent,
    required this.accentTint,
    required this.accentDeep,
    required this.accentNoir,
  });

  final String id;
  final String labelFr;
  final String labelAr;
  final Color primary;
  final Color tint;
  final Color soft;
  final Color deep;

  /// Primary variant readable on the noir background.
  final Color noir;

  /// Mint accent (presence, success, Focus ring, EQ bars).
  final Color accent;
  final Color accentTint;
  final Color accentDeep;
  final Color accentNoir;

  String label(bool isAr) => isAr ? labelAr : labelFr;

  String get hex =>
      '#${primary.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  static PrimaryTheme fromId(String? id) => PrimaryTheme.values.firstWhere(
        (t) => t.id == id,
        orElse: () => PrimaryTheme.royal,
      );
}

/// V3 tokens as a ThemeExtension so new components read the active
/// palette from context instead of globals.
@immutable
class McTokens extends ThemeExtension<McTokens> {
  const McTokens({required this.theme, required this.dark});

  final PrimaryTheme theme;
  final bool dark;

  Color get primary => dark ? theme.noir : theme.primary;
  Color get primaryTint => theme.tint;
  Color get accent => dark ? theme.accentNoir : theme.accent;
  Color get accentTint => theme.accentTint;
  Color get background => dark ? AppColors.noir : AppColors.cream;
  Color get surface => dark ? AppColors.darkSurface : Colors.white;
  Color get text => dark ? const Color(0xFFFAFAFA) : AppColors.ink;
  Color get muted => dark ? const Color(0xFFA1A1AA) : const Color(0xFF5F646D);
  Color get line => dark ? AppColors.lineDark : AppColors.line;

  static McTokens of(BuildContext context) =>
      Theme.of(context).extension<McTokens>() ??
      const McTokens(theme: PrimaryTheme.royal, dark: false);

  @override
  McTokens copyWith({PrimaryTheme? theme, bool? dark}) =>
      McTokens(theme: theme ?? this.theme, dark: dark ?? this.dark);

  @override
  McTokens lerp(ThemeExtension<McTokens>? other, double t) =>
      other is McTokens && t >= 0.5 ? other : this;
}

class AppTheme {
  static ThemeData get light => lightFor(PrimaryTheme.royal);
  static ThemeData get dark => darkFor(PrimaryTheme.royal);

  static ThemeData lightFor(PrimaryTheme t) {
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: t.primary,
      onPrimary: Colors.white,
      primaryContainer: t.tint,
      onPrimaryContainer: t.deep,
      secondary: t.accent,
      onSecondary: Colors.white,
      secondaryContainer: t.accentTint,
      onSecondaryContainer: t.accentDeep,
      tertiary: t.accent,
      onTertiary: Colors.white,
      error: AppColors.error,
      onError: Colors.white,
      surface: AppColors.cream,
      onSurface: AppColors.ink,
      surfaceTint: Colors.transparent,
      outline: AppColors.line,
    );
    return _base(scheme, t, dark: false);
  }

  static ThemeData darkFor(PrimaryTheme t) {
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: t.noir,
      onPrimary: const Color(0xFF050505),
      primaryContainer: t.deep,
      onPrimaryContainer: Colors.white,
      secondary: t.accentNoir,
      onSecondary: const Color(0xFF050505),
      secondaryContainer: t.accentDeep,
      onSecondaryContainer: Colors.white,
      tertiary: t.accentNoir,
      onTertiary: const Color(0xFF050505),
      error: const Color(0xFFF2B8B5),
      onError: AppColors.ink,
      surface: AppColors.noir,
      onSurface: const Color(0xFFFAFAFA),
      surfaceTint: Colors.transparent,
      outline: AppColors.lineDark,
    );
    return _base(scheme, t, dark: true);
  }

  static ThemeData _base(ColorScheme scheme, PrimaryTheme t,
      {required bool dark}) {
    final bg = dark ? AppColors.noir : AppColors.cream;
    final card = dark ? AppColors.darkSurface : Colors.white;
    final line = dark ? AppColors.lineDark : AppColors.line;
    final text = dark ? const Color(0xFFFAFAFA) : AppColors.ink;
    final primary = dark ? t.noir : t.primary;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      extensions: [McTokens(theme: t, dark: dark)],
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: text,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          side: BorderSide(color: line),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: dark ? const Color(0xFFFAFAFA) : t.primary,
          foregroundColor: dark ? const Color(0xFF050505) : Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: card,
          foregroundColor: primary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(14)),
            side: BorderSide(color: line),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: primary, width: 2),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: card,
        selectedColor: dark ? t.deep : t.tint,
        side: BorderSide(color: line),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: dark ? const Color(0xFFFAFAFA) : t.primary,
        foregroundColor: dark ? const Color(0xFF050505) : Colors.white,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
      dividerTheme: DividerThemeData(color: line, thickness: 1),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? const Color(0xFF1C1C1F) : AppColors.ink,
        contentTextStyle: const TextStyle(color: Color(0xFFFAFAFA)),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side:
              BorderSide(color: dark ? AppColors.lineDark : Colors.transparent),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? const Color(0xFF101012) : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF101012) : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
    );
  }
}
