import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../runtime/tablet_runtime_state.dart';
import '../state/tablet_prefs.dart';
import 'engine_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final AppLifecycleListener _lifecycle;
  DisplayMetricsSnapshot? _metrics;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshSystemState);
    unawaited(_loadMetrics());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refreshSystemState() {
    ref.invalidate(batteryExemptProvider);
    ref.invalidate(storageAccessProvider);
    ref.invalidate(backgroundProtectionProvider);
    unawaited(_loadMetrics());
  }

  Future<void> _loadMetrics() async {
    final m = await TabletPrefsController.queryDisplayMetrics();
    if (mounted) setState(() => _metrics = m);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final prefs = ref.watch(tabletPrefsProvider);
    final prefsCtrl = ref.read(tabletPrefsProvider.notifier);
    final bridge = ref.read(runtimeBridgeProvider);
    final storage = ref.watch(storageAccessProvider).value;
    final batteryExempt = ref.watch(batteryExemptProvider).value;
    final bgProtection = ref.watch(backgroundProtectionProvider).value;

    final metricsText = _metrics == null
        ? '读取屏幕参数中…'
        : '物理 ${_metrics!.physicalWidth}×${_metrics!.physicalHeight} → '
            '当前逻辑 ${_metrics!.logicalWidth}×${_metrics!.logicalHeight} '
            '(${_metrics!.density.toStringAsFixed(2)}× · ${_metrics!.densityDpi} DPI)';

    return Scaffold(
      appBar: AppBar(title: const Text('平板壳子设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionHeader(title: '显示与点对点缩放（OPPO Pad 4 Pro）'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.monitor_rounded),
                  title: const Text('当前实时视口'),
                  subtitle: Text(metricsText),
                ),
                const Divider(height: 1),
                for (final preset in DisplayDpiPreset.values)
                  ListTile(
                    title: Text(preset.title),
                    subtitle: Text(preset.subtitle),
                    trailing: Icon(
                      prefs.displayDpi == preset.dpi ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: prefs.displayDpi == preset.dpi ? theme.colorScheme.primary : null,
                    ),
                    onTap: () => unawaited(prefsCtrl.setDisplayDpi(preset.dpi)),
                  ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('外观主题'),
                  trailing: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.system, label: Text('系统')),
                      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                    ],
                    selected: {prefs.themeMode},
                    onSelectionChanged: (set) => unawaited(prefsCtrl.setThemeMode(set.first)),
                  ),
                ),
                ListTile(
                  title: const Text('刷新率策略'),
                  trailing: SegmentedButton<RefreshRateOption>(
                    segments: [
                      for (final o in RefreshRateOption.values) ButtonSegment(value: o, label: Text(o.label)),
                    ],
                    selected: {prefs.refreshRate},
                    onSelectionChanged: (set) => unawaited(prefsCtrl.setRefreshRate(set.first)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionHeader(title: '存储与文档挂载'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('挂载平板存储到 /sdcard'),
                  subtitle: Text(
                    storage?.granted == true
                        ? '已授权：重启引擎后可直接读写 /sdcard/Documents 等目录'
                        : '需要先授予「所有文件访问权限」，开启后重启引擎生效',
                  ),
                  value: prefs.phoneStorage,
                  onChanged: (enabled) async {
                    if (enabled && storage?.granted != true) {
                      final res = await bridge.requestStorage();
                      if (!res.granted) {
                        await bridge.openAllFilesAccess();
                        return;
                      }
                      ref.invalidate(storageAccessProvider);
                    }
                    await prefsCtrl.setPhoneStorage(enabled);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.folder_shared_rounded),
                  title: const Text('系统「所有文件访问」权限'),
                  subtitle: Text(storage?.granted == true ? '已允许' : '未允许，点击前往授权'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final res = await bridge.requestStorage();
                    if (!res.granted) await bridge.openAllFilesAccess();
                    ref.invalidate(storageAccessProvider);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionHeader(title: '后台保活（防止切换应用杀进程）'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.battery_saver_rounded),
                  title: const Text('忽略电池优化'),
                  subtitle: Text(
                    batteryExempt == true
                        ? '已加入电池白名单'
                        : batteryExempt == false
                        ? '未配置，建议设为无限制'
                        : '点击检查系统设置',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await bridge.requestBatteryExempt();
                    ref.invalidate(batteryExemptProvider);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.security_update_good_rounded),
                  title: const Text('打开平板厂商后台高耗电设置'),
                  subtitle: const Text('ColorOS / 电池设置中开启「允许完全后台行为 / 自启动」'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => unawaited(bridge.openBackgroundSettings()),
                ),
                if (bgProtection?.supported == true)
                  SwitchListTile(
                    title: const Text('增强型后台保活通道'),
                    subtitle: const Text('防止长时间切到 WPS / 浏览器时本地服务被冻结'),
                    value: bgProtection!.audioEnabled,
                    onChanged: (v) async {
                      await bridge.setBackgroundProtection(audioEnabled: v);
                      ref.invalidate(backgroundProtectionProvider);
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionHeader(title: '本地引擎'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('打开 App 时自动启动本地引擎'),
                  value: prefs.autoStart,
                  onChanged: (v) => unawaited(prefsCtrl.setAutoStart(v)),
                ),
                ListTile(
                  leading: const Icon(Icons.terminal_rounded),
                  title: const Text('引擎管理与实时日志'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EnginePage())),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      title,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
