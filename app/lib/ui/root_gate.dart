import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../runtime/runtime_bridge.dart';
import '../runtime/tablet_runtime_state.dart';
import '../state/tablet_prefs.dart';
import 'home_screen.dart';

/// App root gate: unpack/upgrade bundled Linux runtime automatically,
/// then start local DSH engine and open pure desktop DSH Web.
class RootGate extends ConsumerStatefulWidget {
  const RootGate({super.key});

  @override
  ConsumerState<RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<RootGate> {
  bool _installTriggered = false;
  bool _autoStartTriggered = false;

  @override
  Widget build(BuildContext context) {
    final runtime = ref.watch(tabletRuntimeProvider);
    final prefs = ref.watch(tabletPrefsProvider);

    if (!runtime.loaded || !prefs.loaded) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 3)),
      );
    }

    if (runtime.needsInstall) {
      if (!_installTriggered && runtime.status.phase == RuntimePhase.notInstalled) {
        _installTriggered = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(ref.read(tabletRuntimeProvider.notifier).install());
        });
      }
      return _RuntimeSetupScreen(runtime: runtime);
    }

    if (!_autoStartTriggered && prefs.autoStart && runtime.status.phase == RuntimePhase.installed) {
      _autoStartTriggered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(ref.read(tabletRuntimeProvider.notifier).start());
      });
    }

    return const HomeScreen();
  }
}

class _RuntimeSetupScreen extends ConsumerWidget {
  const _RuntimeSetupScreen({required this.runtime});

  final TabletRuntimeState runtime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final status = runtime.status;
    final progress = runtime.progress;
    final installing = status.phase == RuntimePhase.installing;
    final failed = status.phase == RuntimePhase.error;
    final upgrading = status.installedVersion != null;
    final pct = progress == null ? null : (progress.fraction * 100).round();

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  failed ? Icons.error_outline_rounded : Icons.downloading_rounded,
                  size: 56,
                  color: failed ? theme.colorScheme.error : theme.colorScheme.primary,
                ),
                const SizedBox(height: 20),
                Text(
                  failed
                      ? '本地运行时准备失败'
                      : upgrading
                      ? '正在升级本地 Linux 运行时…'
                      : '首次启动：正在初始化本地运行时…',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  failed
                      ? (status.error ?? '请检查可用存储空间后重试。')
                      : '正在解压内置 Ubuntu / Node / Python 与 DSH 环境，仅首次或升级时执行。',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (installing) ...[
                  LinearProgressIndicator(value: progress != null && progress.total > 0 ? progress.fraction : null),
                  const SizedBox(height: 8),
                  Text(
                    pct == null ? '准备文件中…' : '已完成 $pct%',
                    style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: () => unawaited(
                      ref.read(tabletRuntimeProvider.notifier).install(dropKept: status.keepFailed),
                    ),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(status.keepFailed ? '放弃旧配置并重试' : (failed ? '重试安装' : '开始初始化')),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
