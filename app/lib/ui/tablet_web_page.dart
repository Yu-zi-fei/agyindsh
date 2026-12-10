import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../web/web_back.dart';
import '../web/web_file_chooser.dart';
import '../web/web_navigation.dart';
import '../web/web_view_guard.dart';
import 'engine_page.dart';
import 'settings_page.dart';

/// Full-bleed pure desktop DSH Web container for tablets.
/// No mobile drawer CSS overrides and no 52px top chrome bar.
class TabletWebPage extends StatefulWidget {
  const TabletWebPage({super.key, required this.url});

  final Uri url;

  @override
  State<TabletWebPage> createState() => _TabletWebPageState();
}

class _TabletWebPageState extends State<TabletWebPage> {
  static String? _cachedFontScript;
  static String? _cachedBackScript;

  late WebViewController _controller;
  late final WebViewGuard _guard = WebViewGuard(onGone: _onRendererGone);
  late final WebFileChooser _files = WebFileChooser(canChoose: () => mounted && !_gone && _error == null);
  late final AppLifecycleListener _lifecycle;
  late final WebBackDispatcher _backs = WebBackDispatcher(
    askPage: () => !_gone && !_loading && _error == null
        ? _controller.runJavaScriptReturningResult(WebBack.script)
        : null,
    canGoBack: () => _gone ? Future.value(false) : _controller.canGoBack(),
    goBack: () => _controller.goBack(),
    leave: () async {
      if (mounted) await SystemNavigator.pop();
    },
    isActive: () => mounted,
  );

  bool _loading = true;
  int _progress = 0;
  String? _error;
  bool _gone = false;
  int _generation = 0;
  bool _dark = false;
  bool _routeVisible = true;
  bool _appHidden = false;
  DateTime? _hiddenAt;

  /// Draggable floating menu handle offset from bottom-right corner.
  Offset _handleOffset = const Offset(16, 84);

  @override
  void initState() {
    super.initState();
    _appHidden = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused => true,
      _ => false,
    };
    _open();
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    _syncPause();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible = TickerMode.valuesOf(context).enabled;
    _syncPause();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark != _dark) {
      _dark = dark;
      unawaited(_guard.setDark(dark));
    }
  }

  @override
  void didUpdateWidget(TabletWebPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _reopen();
    }
  }

  @override
  void dispose() {
    _files.dispose();
    _guard.dispose();
    if (!_gone) WebViewGuard.release(_controller);
    _lifecycle.dispose();
    super.dispose();
  }

  void _open() {
    _files.invalidate();
    final controller = _controller = WebViewController();
    _loading = true;
    _progress = 0;
    _error = null;
    unawaited(_setUp(controller));
  }

  Future<void> _setUp(WebViewController controller) async {
    await Future.wait(
      [
        controller.setJavaScriptMode(JavaScriptMode.unrestricted),
        _files.attach(controller),
        controller.setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: _onNavigation,
            onPageStarted: (_) {
              if (!mounted || _gone || controller != _controller) return;
              _files.invalidate();
              setState(() {
                _loading = true;
                _error = null;
              });
            },
            onProgress: (p) {
              if (!mounted || _gone || controller != _controller) return;
              setState(() => _progress = p);
            },
            onPageFinished: (_) {
              if (!mounted || _gone || controller != _controller) return;
              setState(() => _loading = false);
              unawaited(_injectDesktopHelpers(controller));
            },
            onWebResourceError: (error) {
              if (!mounted || _gone || controller != _controller) return;
              if (error.isForMainFrame ?? true) {
                setState(() {
                  _loading = false;
                  _error = error.description;
                });
              }
            },
          ),
        ),
      ].map((f) => f.catchError((_) {})),
    );
    if (!mounted || controller != _controller) return;
    await _guard.attach(controller, dark: _dark, textZoom: 100);
    if (!mounted || controller != _controller) return;
    await controller.loadRequest(widget.url).catchError((_) {});
  }

  NavigationDecision _onNavigation(NavigationRequest request) {
    final decision = dshWebNavigation(widget.url, request.url, request.isMainFrame);
    if (decision == DshWebNavigation.external) {
      unawaited(launchUrl(Uri.parse(request.url), mode: LaunchMode.externalApplication).catchError((_) => false));
    }
    return decision == DshWebNavigation.stay ? NavigationDecision.navigate : NavigationDecision.prevent;
  }

  Future<void> _injectDesktopHelpers(WebViewController controller) async {
    try {
      final fontScript = _cachedFontScript ??= await _buildFontScript();
      if (!mounted || controller != _controller) return;
      await controller.runJavaScript(fontScript);
      final backScript = _cachedBackScript ??= await rootBundle.loadString('assets/web/dsh_web_back.js', cache: false);
      if (!mounted || controller != _controller) return;
      await controller.runJavaScript(backScript);
    } catch (_) {}
  }

  static Future<String> _buildFontScript() async {
    final font = await rootBundle.load('assets/fonts/JetBrainsMono-Regular.ttf');
    final b64 = base64Encode(font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes));
    final css =
        '@font-face{font-family:"JetBrains Mono";font-weight:400;font-style:normal;font-display:swap;'
        'src:url(data:font/ttf;base64,$b64) format("truetype")}';
    return "(function(){if(document.getElementById('dsh-tablet-font'))return;"
        "var s=document.createElement('style');s.id='dsh-tablet-font';"
        's.textContent=${jsonEncode(css)};document.head.appendChild(s);})();';
  }

  void _onRendererGone(bool crashed) {
    if (_gone || !mounted) return;
    _files.invalidate();
    setState(() {
      _gone = true;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_guard.destroy()));
  }

  void _reopen() {
    setState(() {
      _gone = false;
      _generation++;
      _hiddenAt = null;
      _open();
    });
  }

  void _syncPause() {
    final pause = !_routeVisible || _appHidden;
    unawaited(pause ? _guard.pause() : _guard.resume());
  }

  void _onHide() {
    _hiddenAt = DateTime.now();
    _appHidden = true;
    _syncPause();
  }

  Future<void> _onShow() async {
    _appHidden = false;
    _syncPause();
    final hidden = _hiddenAt;
    _hiddenAt = null;
    if (hidden != null && !_gone && DateTime.now().difference(hidden) > const Duration(minutes: 2)) {
      unawaited(_controller.reload().catchError((_) {}));
    }
  }

  void _showShellMenu() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('刷新当前页面'),
              onTap: () {
                Navigator.pop(sheetCtx);
                if (_gone) {
                  _reopen();
                } else {
                  unawaited(_controller.reload().catchError((_) {}));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.terminal_rounded),
              title: const Text('引擎状态与实时日志'),
              onTap: () {
                Navigator.pop(sheetCtx);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EnginePage()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune_rounded),
              title: const Text('平板显示与壳子设置'),
              subtitle: const Text('点对点分辨率缩放 · 存储权限 · 后台保活'),
              onTap: () {
                Navigator.pop(sheetCtx);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF151517) : const Color(0xFFFFFFFF);
    final screen = MediaQuery.sizeOf(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_backs.press());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: bg,
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!_gone) WebViewWidget(key: ValueKey(_generation), controller: _controller),
                if (_gone)
                  _StatusOverlay(
                    icon: Icons.web_asset_off_rounded,
                    title: '网页渲染进程已被系统回收',
                    detail: '点击下方按钮重新加载本地 DSH 界面。',
                    actionLabel: '重新打开',
                    onAction: _reopen,
                  )
                else if (_error case final err?)
                  _StatusOverlay(
                    icon: Icons.error_outline_rounded,
                    title: '页面加载失败',
                    detail: err,
                    actionLabel: '重试',
                    onAction: () => unawaited(_controller.loadRequest(widget.url).catchError((_) {})),
                  ),
                if (_loading)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      value: _progress <= 0 ? null : _progress / 100,
                      minHeight: 2,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                Positioned(
                  right: _handleOffset.dx.clamp(8.0, (screen.width - 48).clamp(8.0, double.infinity)),
                  bottom: _handleOffset.dy.clamp(8.0, (screen.height - 96).clamp(8.0, double.infinity)),
                  child: GestureDetector(
                    onPanUpdate: (details) {
                      setState(() {
                        _handleOffset = Offset(
                          (_handleOffset.dx - details.delta.dx).clamp(8.0, (screen.width - 48).clamp(8.0, double.infinity)),
                          (_handleOffset.dy - details.delta.dy).clamp(8.0, (screen.height - 96).clamp(8.0, double.infinity)),
                        );
                      });
                    },
                    child: Material(
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.72),
                      elevation: 2,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _showShellMenu,
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Icon(
                            Icons.tune_rounded,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusOverlay extends StatelessWidget {
  const _StatusOverlay({
    required this.icon,
    required this.title,
    required this.detail,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(height: 16),
                Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  detail,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(onPressed: onAction, child: Text(actionLabel)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
