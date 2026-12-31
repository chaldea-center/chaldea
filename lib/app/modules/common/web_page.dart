import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show UiKitViewGestureBlockingPolicy;

import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/packages/method_channel/method_channel_chaldea.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

Future<void> openInAppWebView(BuildContext context, String url, {String? title}) {
  if (!PlatformU.isMobile && !PlatformU.isMacOS) return launch(url);
  final page = WebViewPage(url: url, title: title);
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

class WebViewPage extends StatefulWidget {
  const WebViewPage({super.key, required String this.url, this.title, this.darkMode, this.actions})
    : _html = null,
      configureHtmlController = null,
      htmlAction = null,
      viewportWidth = null;
  const WebViewPage.html({
    super.key,
    required String this._html,
    this.configureHtmlController,
    this.title,
    this.darkMode,
    this.actions,
    this.htmlAction,
    this.viewportWidth,
  }) : url = null;

  final String? url;
  final String? title;
  final Future<void> Function(WebViewController controller)? configureHtmlController;
  final bool? darkMode;
  final List<Widget>? actions;
  final Widget Function(WebViewController controller)? htmlAction;

  /// Optional HTML layout width in CSS pixels. A null value restores the available viewport.
  final ValueListenable<int?>? viewportWidth;

  final String? _html;

  @override
  State<WebViewPage> createState() => _WebViewPageState();
}

class _WebViewPageState extends State<WebViewPage> {
  static const double _previewUnitScale = 0.9999;
  static final _htmlBaseUrl = Uri.parse(PlatformU.appReferer).replace(path: '/');

  WebViewController? _controller;
  bool _awaitingHtmlDocument = true;
  String? _htmlTitle;
  int _htmlNavigation = 0;
  int _progress = 0;
  bool _htmlError = false;
  bool _htmlFinished = false;
  bool _wideViewportEnabled = false;
  double? _macOSPreviewScale = 1.0;
  bool _macOSPreviewReady = false;
  bool _macOSPreviewFallback = false;

  @override
  void initState() {
    super.initState();
    final html = widget._html;
    if (html != null) {
      widget.viewportWidth?.addListener(_onViewportWidthChanged);
      _loadHtml(html);
      return;
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(onProgress: _updateProgress))
      ..loadRequest(Uri.parse(widget.url!));
  }

  @override
  void didUpdateWidget(covariant WebViewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewportWidth != widget.viewportWidth) {
      oldWidget.viewportWidth?.removeListener(_onViewportWidthChanged);
      widget.viewportWidth?.addListener(_onViewportWidthChanged);
      _onViewportWidthChanged();
    }
  }

  @override
  void dispose() {
    widget.viewportWidth?.removeListener(_onViewportWidthChanged);
    super.dispose();
  }

  Future<void> _loadHtml(String html) async {
    try {
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await widget.configureHtmlController?.call(controller);
      if (widget.viewportWidth != null) await _enableWideViewport(controller);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onProgress: _updateProgress,
          onPageStarted: (_) {
            _awaitingHtmlDocument = false;
            _htmlFinished = false;
            _htmlNavigation++;
            if (PlatformU.isMacOS && widget.viewportWidth != null) {
              _macOSPreviewScale = null;
              if (_macOSPreviewReady || _macOSPreviewFallback) {
                _macOSPreviewReady = false;
                _macOSPreviewFallback = false;
                if (mounted) setState(() {});
              }
            }
            _setHtmlTitle(null);
          },
          onPageFinished: (_) {
            _htmlFinished = true;
            if (widget.viewportWidth != null) {
              if (PlatformU.isMacOS) {
                _macOSPreviewScale = null;
                _macOSPreviewReady = false;
                _macOSPreviewFallback = false;
                if (mounted) setState(() {});
                unawaited(_enableMacOSMagnification(controller));
              } else {
                _onViewportWidthChanged();
              }
            }
            unawaited(_updateHtmlTitle(controller));
          },
          onNavigationRequest: _navigateHtml,
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _showHtmlError();
          },
        ),
      );
      if (!mounted) return;
      setState(() => _controller = controller);
      await controller.loadHtmlString(html, baseUrl: _htmlBaseUrl.toString());
    } catch (_) {
      _showHtmlError();
    }
  }

  Future<void> _enableMacOSMagnification(WebViewController controller) async {
    final platform = controller.platform;
    if (platform is! WebKitWebViewController) return;
    try {
      await MethodChannelChaldea.setMacOSWebViewMagnification(platform.webViewIdentifier, true, reset: true);
    } catch (error) {
      logger.w('Could not enable macOS WebView magnification: $error');
    }
  }

  Future<void> _enableWideViewport(WebViewController controller) async {
    final platform = controller.platform;
    if (!_wideViewportEnabled && platform is AndroidWebViewController) {
      await platform.setUseWideViewPort(true);
      _wideViewportEnabled = true;
    }
  }

  void _onViewportWidthChanged() {
    if (PlatformU.isMacOS) return;
    final controller = _controller;
    if (mounted && _htmlFinished && controller != null) unawaited(_updateHtmlViewport(controller));
  }

  Future<void> _updateHtmlViewport(WebViewController controller) async {
    final navigation = _htmlNavigation;
    try {
      if (widget.viewportWidth != null) await _enableWideViewport(controller);
      if (!mounted || navigation != _htmlNavigation) return;
      final width = widget.viewportWidth?.value;
      if (width != null) RangeError.checkValueInInterval(width, 1, 10000, 'viewportWidth');
      await controller.runJavaScript('''
        (() => {
          const width = $width;
          let viewport = document.querySelector('meta[name="viewport"]');
          if (width === null) {
            if (viewport?.dataset.chaldeaViewportCreated) {
              viewport.remove();
            } else if (viewport?.dataset.chaldeaOriginalViewport !== undefined) {
              viewport.content = viewport.dataset.chaldeaOriginalViewport;
              delete viewport.dataset.chaldeaOriginalViewport;
            }
            return;
          }
          if (!viewport) {
            viewport = document.createElement('meta');
            viewport.name = 'viewport';
            viewport.dataset.chaldeaViewportCreated = 'true';
            document.head.append(viewport);
          }
          const original = viewport.dataset.chaldeaOriginalViewport ??= viewport.content;
          const otherSettings = original.split(',').map(value => value.trim())
            .filter(value => value && !/^(width|initial-scale)\\s*=/i.test(value));
          viewport.content = ['width=' + width, ...otherSettings].join(', ');
        })();
      ''');
    } catch (error, stack) {
      logger.e('Could not set HTML viewport width', error, stack);
    }
  }

  Future<void> _updateHtmlTitle(WebViewController controller) async {
    if (!mounted || widget.title != null) return;
    final navigation = _htmlNavigation;
    String? title;
    try {
      title = (await controller.getTitle())?.trim();
    } catch (_) {
      // The AppBar retains its fallback title if the document title is unavailable.
    }
    if (navigation == _htmlNavigation) {
      _setHtmlTitle(title?.isNotEmpty == true ? title : null);
    }
  }

  void _setHtmlTitle(String? title) {
    if (mounted && _htmlTitle != title) setState(() => _htmlTitle = title);
  }

  void _updateProgress(int progress) {
    if (mounted && progress != _progress) setState(() => _progress = progress);
  }

  void _showHtmlError() {
    if (mounted && !_htmlError) setState(() => _htmlError = true);
  }

  Future<NavigationDecision> _navigateHtml(NavigationRequest request) async {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    // WKWebView reports the inline document as a navigation to its base URL.
    // Android would turn an approved navigation into a real loadUrl request.
    if (request.isMainFrame && _awaitingHtmlDocument) {
      _awaitingHtmlDocument = false;
      if (uri.isScheme('data') || uri.toString() == 'about:blank' || (PlatformU.isApple && uri == _htmlBaseUrl)) {
        return NavigationDecision.navigate;
      }
    }
    // Relative links resolve to a virtual host that must never open externally.
    if (uri.host == _htmlBaseUrl.host) return NavigationDecision.prevent;
    if (request.isMainFrame && (uri.isScheme('https') || uri.isScheme('http'))) {
      await launchUri(uri, external: true);
    }
    return NavigationDecision.prevent;
  }

  void _updateMacOSPreviewScale(WebViewController controller, double scale) {
    if (_macOSPreviewScale == scale) return;
    final navigation = _htmlNavigation;
    _macOSPreviewScale = scale;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_htmlFinished || navigation != _htmlNavigation || _macOSPreviewScale != scale) return;
      try {
        final result = await controller.runJavaScriptReturningResult(
          'window.chaldeaReportSetPreviewScale?.($scale) === true',
        );
        if (!mounted || !_htmlFinished || navigation != _htmlNavigation || _macOSPreviewScale != scale) return;
        final text = result.toString();
        final applied = result == true || result == 1 || text == 'true' || text == '1';
        if (applied) {
          if (!_macOSPreviewReady) setState(() => _macOSPreviewReady = true);
        } else {
          // Never cache an unavailable preview hook; fall back to the native view
          // width so stale web assets still render a readable narrow layout.
          logger.w('macOS WebView preview scale is unavailable');
          _macOSPreviewScale = null;
          setState(() {
            _macOSPreviewFallback = true;
            _macOSPreviewReady = true;
          });
        }
      } catch (error, stack) {
        if (!mounted || navigation != _htmlNavigation) return;
        if (_macOSPreviewScale == scale) _macOSPreviewScale = null;
        setState(() {
          _macOSPreviewFallback = true;
          _macOSPreviewReady = true;
        });
        logger.e('Could not set macOS WebView preview scale', error, stack);
      }
    });
  }

  Widget _buildWebView(WebViewController controller) {
    final platform = controller.platform;
    if (widget._html != null && platform is AndroidWebViewController) {
      // Forward touches immediately so the native WebView handles panning and pinch zoom together.
      return WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(
          controller: platform,
          displayWithHybridComposition: true,
          gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
        ),
      );
    }
    if (widget._html != null && PlatformU.isIOS && platform is WebKitWebViewController) {
      // Flutter's eager blocking cancels WKWebView gesture recognizers and can
      // leave them stuck, so slow drags and long-press selection stop responding.
      return WebViewWidget.fromPlatformCreationParams(
        params: WebKitWebViewWidgetCreationParams(
          controller: platform,
          uiKitGestureBlockingPolicy: UiKitViewGestureBlockingPolicy.doNotBlockGesture,
        ),
      );
    }
    final webView = WebViewWidget(controller: controller);
    final viewportWidth = widget.viewportWidth;
    if (!PlatformU.isMacOS || viewportWidth == null || platform is! WebKitWebViewController) return webView;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth == 0 || constraints.maxHeight == 0) return const SizedBox.shrink();
        return ValueListenableBuilder<int?>(
          valueListenable: viewportWidth,
          child: webView,
          builder: (context, width, child) {
            final layoutWidth = width == null ? constraints.maxWidth : math.max(1, width).toDouble();
            final viewWidth = math.min(layoutWidth, constraints.maxWidth);
            final scale = viewWidth / layoutWidth;
            if (_htmlFinished && !_macOSPreviewFallback) _updateMacOSPreviewScale(controller, scale);
            // The native view lays out at layoutWidth so the page sees the preset wide
            // viewport; Flutter only crops it to viewWidth and leaves scaling to CSS zoom
            // on #app via window.chaldeaReportSetPreviewScale (ReportCapture.render
            // suspends that zoom while exporting). Scales within 0.01% of 1 count as
            // unscaled to avoid clipping for sub-pixel width differences.
            final Widget preview;
            if (_macOSPreviewFallback || scale >= _previewUnitScale) {
              preview = child!;
            } else if (!_macOSPreviewReady) {
              preview = const SizedBox.expand();
            } else {
              preview = ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: layoutWidth,
                  maxWidth: layoutWidth,
                  minHeight: constraints.maxHeight,
                  maxHeight: constraints.maxHeight,
                  child: child,
                ),
              );
            }
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(width: viewWidth, height: constraints.maxHeight, child: preview),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    final controller = _controller;
    final htmlAction = widget.htmlAction;
    final page = Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? (url == null ? _htmlTitle ?? S.current.preview : Uri.parse(url).host)),
        actions: [
          ...?widget.actions,
          if (url != null)
            IconButton(
              icon: const Icon(Icons.open_in_browser),
              tooltip: S.current.open_in_browser,
              onPressed: () => launch(url, external: true),
            ),
          if (!_htmlError && _progress == 100 && controller != null && htmlAction != null) htmlAction(controller),
        ],
      ),
      body: _htmlError
          ? Center(child: Text(S.current.error_no_data_found))
          : Column(
              children: [
                if (_progress < 100) LinearProgressIndicator(value: controller == null ? null : _progress / 100),
                if (controller != null) Expanded(child: _buildWebView(controller)),
              ],
            ),
    );
    final darkMode = widget.darkMode;
    return darkMode == null ? page : Theme(data: darkMode ? AppTheme.dark() : AppTheme.light(), child: page);
  }
}
