import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/widgets/app_animations.dart';
import '../auth/auth_provider.dart';

/// Paramètres : langue (FR/AR) et thème (clair/sombre/système),
/// dans le même style de cartes que l'écran Plus.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final locale = ref.watch(localeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;
    Offset? themeTap;

    Widget settingsCard(
        {required IconData icon,
        required Color tileColor,
        required String label,
        required Widget child}) {
      return Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: tileColor,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: AppColors.ink, size: 24),
                ),
                const SizedBox(width: 14),
                Text(
                  label,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'الإعدادات' : 'Paramètres')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          settingsCard(
            icon: Icons.language,
            tileColor: const Color(0xFFD9EAF5),
            label: isAr ? 'اللغة' : 'Langue',
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'fr', label: Text('Français')),
                ButtonSegment(value: 'ar', label: Text('العربية')),
              ],
              selected: {locale.languageCode},
              onSelectionChanged: (values) {
                ref.read(authProvider.notifier).setLanguage(values.first);
              },
            ),
          ),
          const SizedBox(height: 16),
          settingsCard(
            icon: Icons.brightness_6_outlined,
            tileColor: const Color(0xFFFFEFC2),
            label: isAr ? 'المظهر' : 'Thème',
            child: Listener(
              onPointerDown: (e) => themeTap = e.position,
              child: SegmentedButton<ThemeMode>(
                segments: [
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text(isAr ? 'فاتح' : 'Clair'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text(isAr ? 'داكن' : 'Sombre'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text(isAr ? 'النظام' : 'Système'),
                  ),
                ],
                selected: {themeMode},
                onSelectionChanged: (values) {
                  final size = MediaQuery.sizeOf(context);
                  ThemeReveal.switchWithReveal(
                    context,
                    origin: themeTap ?? Offset(size.width / 2, size.height / 2),
                    switchTheme: () =>
                        ref.read(themeModeProvider.notifier).set(values.first),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Mon Campus — FST Sidi Bouzid',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
