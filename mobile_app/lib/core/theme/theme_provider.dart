import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_theme.dart';

/// Mode clair/noir/système choisi dans Paramètres (persisté).
/// Indépendant de la couleur du thème (Design V3).
final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
        (ref) => ThemeModeNotifier());

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.system) {
    _load();
  }

  static const _key = 'theme_mode';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = switch (prefs.getString(_key)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
    );
  }
}

/// Couleur primaire choisie dans Paramètres > Thèmes (Design V3 :
/// bleu royal par défaut, émeraude, crimson, orange brûlé, violet).
///
/// Persistée par compte ET par appareil : la clé du compte gagne quand
/// un utilisateur est connecté, la clé appareil sert avant connexion
/// et de repli. Deux comptes sur le même téléphone gardent chacun
/// leur couleur.
final primaryThemeProvider =
    StateNotifierProvider<PrimaryThemeNotifier, PrimaryTheme>(
        (ref) => PrimaryThemeNotifier());

class PrimaryThemeNotifier extends StateNotifier<PrimaryTheme> {
  PrimaryThemeNotifier() : super(PrimaryTheme.royal) {
    _loadFor(null);
  }

  static const _deviceKey = 'primary_theme_device';
  String? _uid;
  int _loadGeneration = 0;

  static String _userKey(String uid) => 'primary_theme_$uid';

  /// Appelé par la racine de l'app à chaque changement de compte.
  Future<void> loadForUser(String? uid) async {
    if (uid == _uid) return;
    _uid = uid;
    await _loadFor(uid);
  }

  Future<void> _loadFor(String? uid) async {
    final generation = ++_loadGeneration;
    final prefs = await SharedPreferences.getInstance();
    final saved = (uid != null ? prefs.getString(_userKey(uid)) : null) ??
        prefs.getString(_deviceKey);
    // A newer load or a manual pick wins: never let a slow initial
    // read overwrite the user's choice or another account's theme.
    if (!mounted || generation != _loadGeneration) return;
    state = PrimaryTheme.fromId(saved);
  }

  Future<void> set(PrimaryTheme theme) async {
    _loadGeneration++;
    state = theme;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceKey, theme.id);
    final uid = _uid;
    if (uid != null) {
      await prefs.setString(_userKey(uid), theme.id);
    }
  }
}
