import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_provider.dart';
import '../notifications/notifications_provider.dart';

/// Professor identity (preview `mon-campus-professeur-interface-preview`):
/// pétrole / brass / cool greys, radius 18 cards, 13 buttons, pill chips,
/// thin borders, dense professional layout. No crème / rose / lime here.
class ProfPalette {
  final Color bg;
  final Color panel;
  final Color panel2;
  final Color ink;
  final Color muted;
  final Color line;
  final Color petrol;
  final Color petrol2;
  final Color petrolSoft;
  final Color brass;
  final Color brassSoft;
  final Color green;
  final Color greenSoft;
  final Color red;
  final Color redSoft;
  final Color nav;
  final bool isDark;

  const ProfPalette._({
    required this.bg,
    required this.panel,
    required this.panel2,
    required this.ink,
    required this.muted,
    required this.line,
    required this.petrol,
    required this.petrol2,
    required this.petrolSoft,
    required this.brass,
    required this.brassSoft,
    required this.green,
    required this.greenSoft,
    required this.red,
    required this.redSoft,
    required this.nav,
    required this.isDark,
  });

  static const light = ProfPalette._(
    bg: Color(0xFFF4F7F8),
    panel: Color(0xFFFFFFFF),
    panel2: Color(0xFFEEF3F5),
    ink: Color(0xFF16232B),
    muted: Color(0xFF5B6D77),
    line: Color(0xFFDDE6EB),
    petrol: Color(0xFF0F4A63),
    petrol2: Color(0xFF146B8A),
    petrolSoft: Color(0xFFE2EEF3),
    brass: Color(0xFFA8741A),
    brassSoft: Color(0xFFF7ECD4),
    green: Color(0xFF177A4C),
    greenSoft: Color(0xFFE0F2E7),
    red: Color(0xFFB3372F),
    redSoft: Color(0xFFF9E6E4),
    nav: Color(0xFFFFFFFF),
    isDark: false,
  );

  static const dark = ProfPalette._(
    bg: Color(0xFF10181F),
    panel: Color(0xFF1A2630),
    panel2: Color(0xFF212F3A),
    ink: Color(0xFFEEF4F7),
    muted: Color(0xFFA7B8C2),
    line: Color(0xFF2A3C49),
    petrol: Color(0xFF8EC9E2),
    petrol2: Color(0xFF8EC9E2),
    petrolSoft: Color(0xFF1D3542),
    brass: Color(0xFFE3B45E),
    brassSoft: Color(0xFF3A2F18),
    green: Color(0xFF5CC98D),
    greenSoft: Color(0xFF173327),
    red: Color(0xFFF08A82),
    redSoft: Color(0xFF3A201E),
    nav: Color(0xFF16212A),
    isDark: true,
  );

  static ProfPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  BoxDecoration card({Color? color, Color? border}) => BoxDecoration(
        color: color ?? panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border ?? line),
      );
}

enum ProfTab { accueil, emploi, cours, classes, plus }

/// Professor bottom navigation: Accueil · Emploi · Mes cours · Classes ·
/// Plus (unread badge on Plus). Flat, thin top border — deliberately
/// unlike the student raised pink button.
class ProfBottomNav extends ConsumerWidget {
  const ProfBottomNav({super.key, required this.current, this.onTab});

  final ProfTab current;

  /// Tab switch handler from the persistent shell (accueil/emploi/
  /// plus branches); null = plain route navigation.
  final ValueChanged<ProfTab>? onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (MediaQuery.sizeOf(context).width >= 820) {
      return const SizedBox.shrink();
    }
    final p = ProfPalette.of(context);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    // Badge only: select keeps rebuilds to unread changes.
    final unread =
        ref.watch(notificationsProvider.select((s) => s.unreadCount));

    Widget item(ProfTab tab, IconData icon, String label, String route,
        {int badge = 0}) {
      final active = current == tab;
      final color = active ? p.petrol : p.muted;
      return Expanded(
        child: InkWell(
          onTap: () {
            if (onTab != null) {
              onTab!(tab);
            } else {
              context.go(route);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(icon, color: color, size: 23),
                    if (badge > 0)
                      Positioned(
                        top: -5,
                        right: -9,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: p.red,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge > 99 ? '99+' : '$badge',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 10.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: p.nav,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            item(ProfTab.accueil, Icons.home_outlined,
                isAr ? 'الرئيسية' : 'Accueil', '/accueil'),
            item(ProfTab.emploi, Icons.calendar_month_outlined,
                isAr ? 'الجدول' : 'Emploi', '/timetable'),
            item(ProfTab.cours, Icons.menu_book_outlined,
                isAr ? 'دروسي' : 'Mes cours', '/mes-cours'),
            item(ProfTab.classes, Icons.groups_outlined,
                isAr ? 'الأقسام' : 'Classes', '/classes'),
            item(ProfTab.plus, Icons.grid_view_rounded,
                isAr ? 'المزيد' : 'Plus', '/plus',
                badge: unread),
          ],
        ),
      ),
    );
  }
}

/// Small pill tag (session type, Publié/Brouillon, presence %…).
class ProfTag extends StatelessWidget {
  const ProfTag({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
    this.icon,
  });

  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: TextStyle(
                  color: fg, fontSize: 11, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Section title row with optional action.
class ProfSectionTitle extends StatelessWidget {
  const ProfSectionTitle({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(title,
                style: TextStyle(
                    color: p.ink, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          if (actionLabel != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(actionLabel!,
                    style: TextStyle(
                        color: p.petrol,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Primary / secondary professor buttons (radius 13).
class ProfButton extends StatelessWidget {
  const ProfButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = true,
    this.danger = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool danger;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = ProfPalette.of(context);
    final bg = danger
        ? p.redSoft
        : primary
            ? (p.isDark ? p.petrol : p.petrol)
            : p.panel2;
    final fg = danger
        ? p.red
        : primary
            ? (p.isDark ? const Color(0xFF0E2230) : Colors.white)
            : p.ink;
    final button = FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: p.panel2,
        disabledForegroundColor: p.muted,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 17), const SizedBox(width: 7)],
          Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

void profSnack(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String profInitials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.characters.first.toUpperCase();
  return (parts.first.characters.first + parts.last.characters.first)
      .toUpperCase();
}
