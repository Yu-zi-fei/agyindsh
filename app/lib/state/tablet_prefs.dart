import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _appChannel = MethodChannel('dsh/app');

/// Preset DPI targets for OPPO Pad 4 Pro (3392×2400).
/// 320 dpi = exact 2.0x integer density (1696×1200 CSS px).
/// 400 dpi = 2.5x density (1357×960 CSS px).
/// 0 = system default.
enum DisplayDpiPreset {
  pixel2x(320, '2:1 整数点对点（1696×1200 · 320 DPI）', '1 CSS 像素 = 精确 2×2 物理像素，桌面三栏高清晰度（推荐）'),
  comfort25x(400, '2.5:1 舒适大字（1357×960 · 400 DPI）', '字号更大，适合远距阅读或手写触控'),
  system(0, '跟随系统默认 DPI', '使用平板系统当前缩放比例');

  const DisplayDpiPreset(this.dpi, this.title, this.subtitle);

  final int dpi;
  final String title;
  final String subtitle;

  static DisplayDpiPreset fromDpi(int dpi) =>
      DisplayDpiPreset.values.firstWhere((p) => p.dpi == dpi, orElse: () => DisplayDpiPreset.pixel2x);
}

enum RefreshRateOption {
  auto('auto', '智能高刷'),
  max('max', '全局最高刷'),
  system('system', '跟随系统');

  const RefreshRateOption(this.wire, this.label);

  final String wire;
  final String label;

  static RefreshRateOption parse(String? raw) =>
      RefreshRateOption.values.firstWhere((e) => e.wire == raw, orElse: () => RefreshRateOption.auto);
}

@immutable
class DisplayMetricsSnapshot {
  const DisplayMetricsSnapshot({
    required this.physicalWidth,
    required this.physicalHeight,
    required this.densityDpi,
    required this.density,
    required this.logicalWidth,
    required this.logicalHeight,
  });

  final int physicalWidth;
  final int physicalHeight;
  final int densityDpi;
  final double density;
  final int logicalWidth;
  final int logicalHeight;

  static DisplayMetricsSnapshot? fromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;
    return DisplayMetricsSnapshot(
      physicalWidth: (map['physicalWidth'] as num?)?.toInt() ?? 0,
      physicalHeight: (map['physicalHeight'] as num?)?.toInt() ?? 0,
      densityDpi: (map['densityDpi'] as num?)?.toInt() ?? 0,
      density: (map['density'] as num?)?.toDouble() ?? 0,
      logicalWidth: (map['logicalWidth'] as num?)?.toInt() ?? 0,
      logicalHeight: (map['logicalHeight'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class TabletPrefs {
  const TabletPrefs({
    this.loaded = false,
    this.themeMode = ThemeMode.system,
    this.displayDpi = 320,
    this.refreshRate = RefreshRateOption.auto,
    this.phoneStorage = false,
    this.autoStart = true,
  });

  final bool loaded;
  final ThemeMode themeMode;
  final int displayDpi;
  final RefreshRateOption refreshRate;
  final bool phoneStorage;
  final bool autoStart;

  DisplayDpiPreset get dpiPreset => DisplayDpiPreset.fromDpi(displayDpi);

  TabletPrefs copyWith({
    bool? loaded,
    ThemeMode? themeMode,
    int? displayDpi,
    RefreshRateOption? refreshRate,
    bool? phoneStorage,
    bool? autoStart,
  }) => TabletPrefs(
    loaded: loaded ?? this.loaded,
    themeMode: themeMode ?? this.themeMode,
    displayDpi: displayDpi ?? this.displayDpi,
    refreshRate: refreshRate ?? this.refreshRate,
    phoneStorage: phoneStorage ?? this.phoneStorage,
    autoStart: autoStart ?? this.autoStart,
  );
}

class TabletPrefsController extends Notifier<TabletPrefs> {
  static const _kTheme = 'tablet.theme_mode';
  static const _kRefresh = 'tablet.refresh_rate';
  static const _kPhoneStorage = 'phone_storage'; // shared with LaunchStart.kt
  static const _kAutoStart = 'tablet.auto_start';

  @override
  TabletPrefs build() {
    unawaited(_load());
    return const TabletPrefs();
  }

  Future<void> _load() async {
    var themeMode = ThemeMode.system;
    var refresh = RefreshRateOption.auto;
    var phoneStorage = false;
    var autoStart = true;
    var dpi = 320;
    try {
      final prefs = await SharedPreferences.getInstance();
      themeMode = switch (prefs.getString(_kTheme)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      refresh = RefreshRateOption.parse(prefs.getString(_kRefresh));
      phoneStorage = prefs.getBool(_kPhoneStorage) ?? false;
      autoStart = prefs.getBool(_kAutoStart) ?? true;
    } catch (_) {}
    try {
      dpi = await _appChannel.invokeMethod<int>('getDisplayDpi') ?? 320;
    } catch (_) {}
    if (!ref.mounted) return;
    state = TabletPrefs(
      loaded: true,
      themeMode: themeMode,
      displayDpi: dpi,
      refreshRate: refresh,
      phoneStorage: phoneStorage,
      autoStart: autoStart,
    );
    unawaited(_applyRefreshRate(refresh));
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTheme, mode.name);
    } catch (_) {}
  }

  Future<void> setRefreshRate(RefreshRateOption option) async {
    state = state.copyWith(refreshRate: option);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kRefresh, option.wire);
    } catch (_) {}
    await _applyRefreshRate(option);
  }

  Future<void> _applyRefreshRate(RefreshRateOption option) async {
    try {
      await _appChannel.invokeMethod<void>('setRefreshRateMode', {'mode': option.wire});
    } catch (_) {}
  }

  Future<void> setPhoneStorage(bool enabled) async {
    state = state.copyWith(phoneStorage: enabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kPhoneStorage, enabled);
    } catch (_) {}
  }

  Future<void> setAutoStart(bool enabled) async {
    state = state.copyWith(autoStart: enabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kAutoStart, enabled);
    } catch (_) {}
  }

  Future<void> setDisplayDpi(int dpi) async {
    state = state.copyWith(displayDpi: dpi);
    try {
      await _appChannel.invokeMethod<void>('setDisplayDpi', {'dpi': dpi});
    } catch (_) {}
  }

  static Future<DisplayMetricsSnapshot?> queryDisplayMetrics() async {
    try {
      final map = await _appChannel.invokeMapMethod<Object?, Object?>('getDisplayMetrics');
      return DisplayMetricsSnapshot.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> queryTimeZoneId() async {
    try {
      return await _appChannel.invokeMethod<String>('getTimeZoneId');
    } catch (_) {
      return null;
    }
  }
}

final tabletPrefsProvider = NotifierProvider<TabletPrefsController, TabletPrefs>(TabletPrefsController.new);
