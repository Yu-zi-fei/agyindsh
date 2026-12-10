import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../runtime/runtime_bridge.dart';
import '../runtime/tablet_runtime_state.dart';

class EnginePage extends ConsumerStatefulWidget {
  const EnginePage({super.key});

  @override
  ConsumerState<EnginePage> createState() => _EnginePageState();
}

class _EnginePageState extends ConsumerState<EnginePage> {
  final _logScroll = ScrollController();

  @override
  void dispose() {
    _logScroll.dispose();
    super.dispose();
  }

  String _phaseLabel(RuntimeStatus s) => switch (s.phase) {
    RuntimePhase.notInstalled => '未安装运行时',
    RuntimePhase.installing => '正在解压运行时…',
    RuntimePhase.installed => '已停止',
    RuntimePhase.starting => s.tidyingFiles ? '正在整理文件链接…' : '正在启动引擎…',
    RuntimePhase.running => s.inSafeMode ? '运行中（安全模式）' : '运行中',
    RuntimePhase.stopping => '正在停止…',
    RuntimePhase.error => '异常停止',
  };

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置本地 Linux 运行时？'),
        content: const Text('将清空并重新解压本地运行时环境（会保留已安装的插件配置与 .env）。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认重置')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await ref.read(tabletRuntimeProvider.notifier).reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final runtime = ref.watch(tabletRuntimeProvider);
    final status = runtime.status;
    final logs = ref.watch(runtimeLogsProvider);
    final ctrl = ref.read(tabletRuntimeProvider.notifier);
    final busy = status.phase.isBusy;

    return Scaffold(
      appBar: AppBar(
        title: const Text('本地引擎与日志'),
        actions: [
          IconButton(
            tooltip: '复制全部日志',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: logs.isEmpty
                ? null
                : () async {
                    final text = logs.map((e) => '[${e.stream}] ${e.line}').join('\n');
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制日志到剪贴板')));
                    }
                  },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        status.isRunning ? Icons.check_circle_rounded : Icons.memory_rounded,
                        color: status.isRunning ? Colors.green : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_phaseLabel(status), style: theme.textTheme.titleMedium),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (status.dshVersion != null) 'DSH ${status.dshVersion}',
                                if (status.nodeVersion != null) 'Node ${status.nodeVersion}',
                                if (status.currentExecutionMode != null) '内核 ${status.currentExecutionMode}',
                                if (status.baseUrl != null && status.isRunning) status.baseUrl!,
                              ].join(' · '),
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (status.error != null && status.error!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      status.error!,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (!status.isRunning)
                        FilledButton.icon(
                          onPressed: busy ? null : () => unawaited(ctrl.start()),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('启动引擎'),
                        )
                      else ...[
                        FilledButton.tonalIcon(
                          onPressed: busy ? null : () => unawaited(ctrl.restart()),
                          icon: const Icon(Icons.restart_alt_rounded),
                          label: const Text('重启'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => unawaited(ctrl.stop()),
                          icon: const Icon(Icons.stop_rounded),
                          label: const Text('停止'),
                        ),
                      ],
                      if (!status.isRunning)
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => unawaited(ctrl.start(mode: EngineMode.safe)),
                          icon: const Icon(Icons.shield_outlined),
                          label: const Text('安全模式启动'),
                        ),
                      TextButton.icon(
                        onPressed: busy ? null : _confirmReset,
                        icon: const Icon(Icons.restore_rounded),
                        label: const Text('重置运行时'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                if (status.tawcEngineAvailable)
                  SwitchListTile(
                    title: const Text('启用 tawcroot 高性能启动（推荐）'),
                    subtitle: const Text('使用 seccomp + SIGSYS 替代传统 ptrace proot，需在停止引擎后切换'),
                    value: status.tawcEngineEnabled,
                    onChanged: status.isRunning || busy ? null : (v) => unawaited(ctrl.setTawcEngine(v)),
                  ),
                if (status.safShareAvailable)
                  SwitchListTile(
                    title: const Text('通过系统文件管理器暴露 /root/workspace'),
                    subtitle: const Text('允许系统「文件」或 WPS 直接读写工作区文件'),
                    value: status.workspaceShareEnabled,
                    onChanged: busy ? null : (v) => unawaited(ctrl.setWorkspaceShare(v)),
                  ),
                if (status.safShareAvailable && status.workspaceShareEnabled)
                  ListTile(
                    leading: const Icon(Icons.folder_open_rounded),
                    title: const Text('在系统文件管理器中打开工作区'),
                    onTap: () => unawaited(ref.read(runtimeBridgeProvider).openDocumentsUi(scope: 'workspace')),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('运行日志（最近 ${logs.length} 行）', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Container(
            height: 360,
            decoration: BoxDecoration(
              color: const Color(0xFF121316),
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.all(12),
            child: logs.isEmpty
                ? const Center(
                    child: Text('暂无日志输出', style: TextStyle(color: Colors.white54)),
                  )
                : ListView.builder(
                    controller: _logScroll,
                    itemCount: logs.length,
                    itemBuilder: (_, idx) {
                      final e = logs[idx];
                      final color = switch (e.stream) {
                        'stderr' => const Color(0xFFFF8A80),
                        'system' => const Color(0xFF80D8FF),
                        _ => const Color(0xFFE0E2E6),
                      };
                      return SelectableText(
                        e.line,
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 12,
                          height: 1.4,
                          color: color,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
