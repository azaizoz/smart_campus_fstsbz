import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/widgets/v3_widgets.dart';
import '../auth/auth_provider.dart';
import '../widgets/home_widgets.dart';

/// Paramètres Design V3 : Thèmes (5 couleurs primaires, appliquées en
/// direct à toute l'app, persistées par compte et par appareil),
/// Apparence clair/noir indépendante, langue, et accès compte
/// (profil, notifications, support, widget), comme l'onglet Plus.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final locale = ref.watch(localeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final primary = ref.watch(primaryThemeProvider);
    final tokens = McTokens.of(context);
    final role = ref.watch(authProvider).profile?.role;

    Widget card({required Widget child}) {
      return Container(
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: tokens.line),
        ),
        padding: const EdgeInsets.all(16),
        child: child,
      );
    }

    Widget sectionTitle(String title, String subtitle) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: tokens.text,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(subtitle, style: TextStyle(color: tokens.muted, fontSize: 13)),
        ],
      );
    }

    Widget linkRow(
        IconData filled, IconData outlined, String label, VoidCallback onTap) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: Row(
            children: [
              GlassIconTile(
                filled: filled,
                outlined: outlined,
                size: 44,
                iconSize: 22,
                radius: 14,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: tokens.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: tokens.muted, size: 22),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'الإعدادات' : 'Paramètres')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          BlurFade(
            index: 0,
            child: card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: sectionTitle(
                          isAr ? 'لون الـ app' : "Couleur de l'app",
                          isAr
                              ? '5 ثيمات، بدّل وقت ما تحب — يتبدّل حي في البلاصة.'
                              : '5 thèmes, à changer quand vous voulez — appliqué en direct.',
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: tokens.theme.accentTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isAr ? 'الحالي' : 'Actuel',
                          style: TextStyle(
                            color: tokens.theme.accentDeep,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${isAr ? 'الثيم الحالي' : 'Thème actuel'} : '
                    '${primary.label(isAr)} ${primary.hex}',
                    style: TextStyle(color: tokens.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          BlurFade(
            index: 1,
            child: card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionTitle(
                    isAr ? 'المظهر' : 'Apparence',
                    isAr
                        ? 'فاتح ولا noir — مستقل على لون الثيم.'
                        : 'Clair ou noir — indépendant de la couleur du thème.',
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: const Icon(Icons.light_mode_rounded, size: 18),
                        label: Text(isAr ? 'فاتح' : 'Clair'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: const Icon(Icons.dark_mode_rounded, size: 18),
                        label: const Text('Noir'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: const Icon(Icons.phone_android_rounded, size: 18),
                        label: Text(isAr ? 'النظام' : 'Système'),
                      ),
                    ],
                    selected: {themeMode},
                    onSelectionChanged: (values) {
                      ref.read(themeModeProvider.notifier).set(values.first);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < PrimaryTheme.values.length; i++) ...[
            BlurFade(
              index: 2 + i,
              child: _ThemePick(
                theme: PrimaryTheme.values[i],
                selected: PrimaryTheme.values[i] == primary,
                isAr: isAr,
                onTap: () {
                  ref
                      .read(primaryThemeProvider.notifier)
                      .set(PrimaryTheme.values[i]);
                  showMcToast(
                    context,
                    isAr
                        ? 'الثيم تبدّل: ${PrimaryTheme.values[i].labelAr}'
                        : 'Thème appliqué : ${PrimaryTheme.values[i].labelFr}',
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
          BlurFade(
            index: 7,
            child: card(
              child: sectionTitle(
                isAr ? 'محفوظ ليك' : 'Enregistré pour vous',
                isAr
                    ? 'الثيم متاعك يتحفظ لكل حساب ولكل جهاز: يقعد متاعك في الفتحة الجاية، بلا ما يمس الحسابات الأخرى. التبديل فوري — كان tokens الألوان يتبدّلوا.'
                    : 'Votre thème est conservé par compte et par appareil : il reste le vôtre à la prochaine ouverture, sans toucher aux autres comptes. Le changement est instantané — seuls les tokens de couleur sont échangés.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          BlurFade(
            index: 8,
            child: card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionTitle(
                    isAr ? 'اللغة' : 'Langue',
                    isAr
                        ? 'الفرنسية ولا العربية (RTL).'
                        : 'Français ou arabe (RTL).',
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'fr', label: Text('Français')),
                      ButtonSegment(value: 'ar', label: Text('العربية')),
                    ],
                    selected: {locale.languageCode},
                    onSelectionChanged: (values) {
                      ref.read(authProvider.notifier).setLanguage(values.first);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          BlurFade(
            index: 9,
            child: card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionTitle(
                    isAr ? 'حسابي' : 'Mon compte',
                    isAr
                        ? 'نفس عناصر Plus، هنا وفي صورة الحساب في Accueil.'
                        : "Les mêmes entrées que Plus, ici et via l'avatar de l'Accueil.",
                  ),
                  const SizedBox(height: 8),
                  linkRow(
                      Icons.person_rounded,
                      Icons.person_outline,
                      isAr ? 'ملفي الشخصي' : 'Mon profil',
                      () => context.push('/profile')),
                  linkRow(
                      Icons.notifications_rounded,
                      Icons.notifications_outlined,
                      isAr ? 'الإشعارات' : 'Notifications',
                      () => context.push('/notifications')),
                  if (role == 'student')
                    linkRow(
                        Icons.chat_bubble_rounded,
                        Icons.chat_bubble_outline,
                        isAr ? 'الدعم' : 'Support',
                        () => context.push('/support')),
                  linkRow(
                    Icons.widgets_rounded,
                    Icons.widgets_outlined,
                    isAr
                        ? 'زيد widget للشاشة الرئيسية'
                        : "Ajouter un widget à l'écran d'accueil",
                    () async {
                      final ok = await HomeWidgets.requestPin(
                          HomeWidgets.nextCourseProvider);
                      if (!ok && context.mounted) {
                        showMcToast(
                          context,
                          isAr
                              ? 'اضغط مطولاً على الشاشة الرئيسية واختار Widgets ثم Mon Campus'
                              : "Appui long sur l'écran d'accueil, puis Widgets, puis Mon Campus",
                          success: false,
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Mon Campus — FST Sidi Bouzid',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _ThemePick extends StatelessWidget {
  const _ThemePick({
    required this.theme,
    required this.selected,
    required this.isAr,
    required this.onTap,
  });

  final PrimaryTheme theme;
  final bool selected;
  final bool isAr;
  final VoidCallback onTap;

  String _hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    final tokens = McTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: theme.label(isAr),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? theme.primary : tokens.line,
              width: selected ? 2 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: theme.primary.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [theme.noir, theme.primary, theme.deep],
                  ),
                ),
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: Container(
                    width: 17,
                    height: 17,
                    margin: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: theme.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      theme.label(isAr),
                      style: TextStyle(
                        color: tokens.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${theme.hex} · tint ${_hex(theme.tint)} · noir ${_hex(theme.noir)}',
                      style: TextStyle(color: tokens.muted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              AnimatedScale(
                scale: selected ? 1 : 0.6,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: theme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_rounded,
                        color: Colors.white, size: 17),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
