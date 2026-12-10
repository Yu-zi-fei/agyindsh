import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/tablet_prefs.dart';
import 'background_protection.dart';
import 'runtime_bridge.dart';

final runtimeBridgeProvider = Provider<RuntimeBridge>((ref) => RuntimeBridge());

@immutable
class TabletRuntimeState {
  const TabletRuntimeState({
    this.status = const RuntimeStatus.unknown(),
    this.progress,
    this.loaded = false,
    this.notice,
  });

  final RuntimeStatus status;
  final RuntimeProgressEvent? progress;
  final bool loaded;
  final String? notice;

  bool get needsInstall {
    final installedCurrent =
        status.installedVersion != null && status.installedVersion == status.bundledVersion;
    return switch (status.phase) {
      RuntimePhase.notInstalled || RuntimePhase.installing => true,
      RuntimePhase.error => !installedCurrent,
      _ => false,
    };
  }

  TabletRuntimeState copyWith({
    RuntimeStatus? status,
    RuntimeProgressEvent? progress,
    bool clearProgress = false,
    bool? loaded,
    String? notice,
    bool clearNotice = false,
  }) => TabletRuntimeState(
    status: status ?? this.status,
    progress: clearProgress ? null : (progress ?? this.progress),
    loaded: loaded ?? this.loaded,
    notice: clearNotice ? null : (notice ?? this.notice),
  );
}

class TabletRuntimeController extends Notifier<TabletRuntimeState> {
  StreamSubscription<RuntimeEvent>? _sub;

  RuntimeBridge get _bridge => ref.read(runtimeBridgeProvider);

  @override
  TabletRuntimeState build() {
    ref.read(runtimeLogsProvider);
    _sub = _bridge.events.listen(_onEvent, onError: (_) {});
    ref.onDispose(() => unawaited(_sub?.cancel()));
    unawaited(refresh());
    return const TabletRuntimeState();
  }

  Future<void> refresh() async {
    try {
      final status = await _bridge.status();
      if (!ref.mounted) return;
      state = state.copyWith(
        status: status,
        loaded: true,
        clearProgress: status.phase != RuntimePhase.installing,
      );
    } catch (_) {
      if (ref.mounted) state = state.copyWith(loaded: true);
    }
  }

  void _onEvent(RuntimeEvent event) {
    if (!ref.mounted) return;
    switch (event) {
      case RuntimeStatusEvent(:final status):
        state = state.copyWith(
          status: status,
          loaded: true,
          clearProgress: status.phase != RuntimePhase.installing,
        );
      case RuntimeProgressEvent():
        state = state.copyWith(progress: event);
      case RuntimeNoticeEvent(:final text):
        state = state.copyWith(notice: text);
      case RuntimeLogsEvent():
        break;
    }
  }

  Future<void> install({bool dropKept = false}) async {
    await _bridge.install(dropKept: dropKept);
  }

  Future<void> start({EngineMode? mode}) async {
    final prefs = ref.read(tabletPrefsProvider);
    final tz = await TabletPrefsController.queryTimeZoneId();
    final env = <String, String>{
      if (tz != null && tz.isNotEmpty) 'TZ': tz,
    };
    await _bridge.start(
      env: env,
      phoneStorage: prefs.phoneStorage,
      mode: mode,
      visualReplies: false,
    );
  }

  Future<void> stop() => _bridge.stop();

  Future<void> restart() async {
    await stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await start();
  }

  Future<void> reset({ResetKeep keep = const ResetKeep(pluginsAndSettings: true)}) =>
      _bridge.reset(keep: keep);

  Future<void> setTawcEngine(bool enabled) async {
    await _bridge.setTawcEngine(enabled);
    await refresh();
  }

  Future<void> setWorkspaceShare(bool enabled) async {
    await _bridge.setWorkspaceShare(enabled);
    await refresh();
  }
}

final tabletRuntimeProvider =
    NotifierProvider<TabletRuntimeController, TabletRuntimeState>(TabletRuntimeController.new);

class RuntimeLogsController extends Notifier<List<RuntimeLogEntry>> {
  static const _maxEntries = 800;
  final _buffer = ListQueue<RuntimeLogEntry>();
  StreamSubscription<RuntimeEvent>? _sub;
  int _lastSeq = 0;

  @override
  List<RuntimeLogEntry> build() {
    final bridge = ref.read(runtimeBridgeProvider);
    _sub = bridge.events.listen((event) {
      if (event is RuntimeLogsEvent && ref.mounted) {
        _append(event.entries);
      }
    }, onError: (_) {});
    ref.onDispose(() => unawaited(_sub?.cancel()));
    unawaited(_loadInitial(bridge));
    return const [];
  }

  Future<void> _loadInitial(RuntimeBridge bridge) async {
    try {
      final snap = await bridge.logSnapshot(lines: 300);
      if (!ref.mounted) return;
      _append(snap.entries);
    } catch (_) {}
  }

  void _append(List<RuntimeLogEntry> incoming) {
    var added = false;
    for (final entry in incoming) {
      if (entry.seq <= _lastSeq) continue;
      _lastSeq = entry.seq;
      _buffer.addLast(entry);
      while (_buffer.length > _maxEntries) {
        _buffer.removeFirst();
      }
      added = true;
    }
    if (added) state = List<RuntimeLogEntry>.unmodifiable(_buffer);
  }
}

final runtimeLogsProvider =
    NotifierProvider<RuntimeLogsController, List<RuntimeLogEntry>>(RuntimeLogsController.new);

final batteryExemptProvider = FutureProvider<bool?>((ref) => ref.watch(runtimeBridgeProvider).batteryExempt());

final storageAccessProvider = FutureProvider<StorageAccess>((ref) => ref.watch(runtimeBridgeProvider).storageStatus());

final backgroundProtectionProvider = FutureProvider<BackgroundProtection?>((ref) {
  ref.watch(tabletRuntimeProvider.select((s) => s.status.phase));
  return ref.watch(runtimeBridgeProvider).backgroundProtection();
});
