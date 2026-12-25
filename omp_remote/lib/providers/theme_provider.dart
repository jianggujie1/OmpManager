import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/storage/host_storage.dart';

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  final HostStorage _storage;

  ThemeModeNotifier(this._storage) : super(ThemeMode.light) {
    _load();
  }

  Future<void> _load() async {
    final raw = await _storage.loadThemeMode();
    if (!mounted) return;
    if (raw == 'dark') {
      state = ThemeMode.dark;
    } else if (raw == 'light') {
      state = ThemeMode.light;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    await _storage.saveThemeMode(mode == ThemeMode.dark ? 'dark' : 'light');
  }

  Future<void> toggle() => setThemeMode(
        state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
      );
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
  (ref) => ThemeModeNotifier(HostStorage()),
);
