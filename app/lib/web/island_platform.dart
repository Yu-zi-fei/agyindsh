import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
sealed class IslandPlatformEvent {
  const IslandPlatformEvent();
}

final class IslandRendererGone extends IslandPlatformEvent {
  const IslandRendererGone({required this.webViewId, required this.crashed});
  final int webViewId;
  final bool crashed;
}

abstract class IslandPlatform {
  static IslandPlatform instance = MethodChannelIslandPlatform();

  Future<bool> attach(int webViewId, {required bool dark, required int textZoom});
  Future<void> setDark(int webViewId, bool dark);
  Future<void> setTextZoom(int webViewId, int percent);
  Future<void> pause(int webViewId);
  Future<void> resume(int webViewId);
  Future<void> destroy(int webViewId);

  Stream<IslandPlatformEvent> get events;
}

class MethodChannelIslandPlatform extends IslandPlatform {
  MethodChannelIslandPlatform([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('dsh/islands');

  final MethodChannel _channel;
  final _events = StreamController<IslandPlatformEvent>.broadcast();
  bool _listening = false;

  bool get _hasPlatformSide => !kIsWeb && Platform.isAndroid;

  void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler(_onCall);
  }

  Future<dynamic> _onCall(MethodCall call) async {
    final args = call.arguments;
    if (call.method == 'rendererGone' && args is Map && args['id'] is int) {
      _events.add(
        IslandRendererGone(
          webViewId: args['id'] as int,
          crashed: args['crashed'] == true,
        ),
      );
    }
    return null;
  }

  Future<T?> _call<T>(Future<T?> Function() invoke) async {
    if (!_hasPlatformSide) return null;
    _listen();
    try {
      return await invoke();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> attach(int webViewId, {required bool dark, required int textZoom}) async =>
      await _call<bool>(
        () => _channel.invokeMethod<bool>('attach', {
          'id': webViewId,
          'dark': dark,
          'textZoom': textZoom,
        }),
      ) ??
      false;

  @override
  Future<void> setDark(int webViewId, bool dark) =>
      _call<void>(() => _channel.invokeMethod<void>('setDark', {'id': webViewId, 'dark': dark}));

  @override
  Future<void> setTextZoom(int webViewId, int percent) =>
      _call<void>(() => _channel.invokeMethod<void>('setTextZoom', {'id': webViewId, 'zoom': percent}));

  @override
  Future<void> pause(int webViewId) =>
      _call<void>(() => _channel.invokeMethod<void>('pause', {'id': webViewId}));

  @override
  Future<void> resume(int webViewId) =>
      _call<void>(() => _channel.invokeMethod<void>('resume', {'id': webViewId}));

  @override
  Future<void> destroy(int webViewId) =>
      _call<void>(() => _channel.invokeMethod<void>('destroy', {'id': webViewId}));

  @override
  Stream<IslandPlatformEvent> get events {
    if (_hasPlatformSide) _listen();
    return _events.stream;
  }
}
