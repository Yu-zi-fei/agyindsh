import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../runtime/runtime_bridge.dart';
import '../runtime/tablet_runtime_state.dart';
import 'engine_page.dart';
import 'settings_page.dart';
import 'tablet_web_page.dart';

Uri _localWebUri(String baseUrl, String token) =>
    Uri.parse(baseUrl).replace(path: '/', queryParameters: {'token': token});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(tabletRuntimeProvider);
    final status = runtime.status;
    if (status.isRunning) {
      return TabletWebPage(
        key: ValueKey(status.token),
        url: _localWebUri(status.baseUrl!, status.token!),
      );
    }
    return _EngineStandbyScreen(status: status);
  }
}

class _EngineStandbyScreen extends ConsumerWidget {
  const _EngineStandbyScreen({required this.status});

  final RuntimeStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final busy = status.phase == RuntimePhase.starting || status.phase == RuntimePhase.installing;
    final failed = status.phase == RuntimePhase.error;
    final ctrl = ref.read(tabletRuntimeProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('DSH Tablet'),
        actions: [
          IconButton(
            tooltip: '引擎日志',
            icon: const Icon(Icons.terminal_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EnginePage())),
          ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  const SizedBox(width: 48, height: 48, child: CircularProgressIndicator(strokeWidth: 3))
                else
                  Icon(
                    failed ? Icons.error_outline_rounded : Icons.power_settings_new_rounded,
                    size: 56,
                    color: failed ? theme.colorScheme.error : theme.colorScheme.primary,
                  ),
                const SizedBox(height: 20),
                Text(
                  busy
                      ? (status.tidyingFiles ? '正在整理运行时文件链接…' : '正在启动本地 DSH 引擎…')
                      : failed
                      ? '本地引擎启动失败'
                      : '本地引擎未运行',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  failed
                      ? (status.error ?? '请查看引擎日志排查原因。')
                      : busy
                      ? '就绪后将自动进入纯净桌面版 DSH Web。'
                      : '点击下方按钮启动本地服务。',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (!busy)
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: () => unawaited(ctrl.start()),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(failed ? '重新启动' : '启动引擎'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EnginePage())),
                        icon: const Icon(Icons.terminal_rounded),
                        label: const Text('查看日志'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
