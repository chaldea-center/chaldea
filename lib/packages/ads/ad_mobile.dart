import 'dart:async';
import 'dart:ffi';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show MethodCall, MethodChannel;

import 'package:flutter_unionad/flutter_unionad.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/models/userdata/ad_config.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/utils/extension.dart';

import '../platform/platform.dart';
import 'ads.dart' show AppAds;
import 'interface.dart';

class AppAdImpl with WidgetsBindingObserver implements AppAdInterface {
  static const _splashChannel = MethodChannel('chaldea.narumi.cc/splash');
  static const _splashLoadTimeout = Duration(seconds: 4);
  static const _fullScreenTimeout = Duration(seconds: 30);
  static const _warmSplashMinBackground = Duration(minutes: 1);
  static const _splashPresentationBudget = Duration(milliseconds: 180);

  @override
  final bool supported = PlatformU.isIOS || (PlatformU.isAndroid && Abi.current() == Abi.androidArm64);

  @override
  bool get supportBannerAd => supported;

  @override
  bool get supportSplashAd => supported;

  @override
  bool get supportInterstitialAd => supported;

  @override
  bool initialized = false;

  bool _observingLifecycle = false;
  bool _showingFullScreen = false;
  bool _requestingAtt = false;
  bool _coldWindow = false;
  bool _coldRequested = false;
  bool _bootstrapFinished = false;
  bool _skipEntry = false;
  bool _splashReady = false;
  DateTime? _backgroundAt;
  Timer? _foregroundCheck;
  Future<bool>? _splashPreparation;
  Completer<bool>? _splashClosed;
  AdRequestMode _splashMode = .normal;
  String? _showingSplashId;
  bool _splashExposed = false;
  bool _showingSplashIsCold = false;

  AdEventCallback? _eventCallback;

  String? _placementId(AdOptions options) {
    final placements = AppAds.groMoreConfig?.placements;
    final id =
        options.effectivePosId(isAndroid: PlatformU.isAndroid, isIOS: PlatformU.isIOS) ??
        switch (options.name) {
          final name when name == AdOptions.homeCarousel.name => placements?.homeBanner,
          final name when name == AdOptions.gachaBanner.name => placements?.gachaBanner,
          final name when name == AdOptions.splash.name => placements?.splash,
          _ => null,
        };
    return GroMorePlatformConfig.isValidId(id) ? id : null;
  }

  @override
  Future<void> init({AdRequestMode mode = .normal}) async {
    if (!AppAds.canInitialize(mode: mode)) return;
    try {
      initialized = false;
      final appId = AppAds.groMoreConfig?.appId;
      if (appId == null || !GroMorePlatformConfig.isValidId(appId)) return;
      final settings = db.settings.display.ad;
      final personalize = AppAds.shouldPersonalizeAds;
      if (PlatformU.isIOS && personalize && settings.canRequestAtt && AppAds.canRequestAds(mode: mode)) {
        if (!mode.isTest) skipSplashForEntry();
        await AppAds.requestAttPermission();
      }
      if (!AppAds.canInitialize(mode: mode)) return;

      if (PlatformU.isIOS) {
        // Unionad exposes the sensor privacy config on Android only.
        try {
          await _splashChannel.invokeMethod<void>('disableMotionInteractions').timeout(_fullScreenTimeout);
        } catch (error) {
          debugPrint('[GroMore] disableMotionInteractions failed: $error');
        }
        if (!AppAds.canInitialize(mode: mode)) return;
      }

      final debug = kDebugMode;
      if (debug) debugPrint('[GroMore] initializing App ID $appId');
      initialized = await FlutterUnionad.register(
        appId: appId,
        appName: 'Chaldea',
        useMediation: true,
        debug: debug,
        androidPrivacy: AndroidPrivacy(isLimitPersonalAds: !personalize, userPrivacyConfig: const {'motion_info': '0'}),
        iosPrivacy: IOSPrivacy(limitPersonalAds: !personalize || settings.attAuthorized != true),
      ).timeout(_fullScreenTimeout);
      if (debug) debugPrint('[GroMore] App ID $appId initialized=$initialized');
      if (initialized) await initSplashAd();
    } catch (error) {
      debugPrint('[GroMore] initialization failed: $error');
    }
  }

  @override
  Future<void> initSplashAd() async {
    _observeSplashLifecycle();
    if (_coldWindow) unawaited(_prepareSplash(.normal));
    // While the cold-start window is still open, the splash is driven by its own
    // prepare result. Only fall back to the foreground (warm) path otherwise.
    if (_bootstrapFinished && !_coldWindow) _checkForegroundSplash();
  }

  void _observeSplashLifecycle() {
    if (!supported || _observingLifecycle) return;
    _observingLifecycle = true;
    _splashChannel.setMethodCallHandler(_onSplashEvent);
    WidgetsBinding.instance.addObserver(this);
    _scheduleForegroundCheck();
  }

  void _scheduleForegroundCheck() {
    _foregroundCheck ??= Timer.periodic(const Duration(minutes: 1), (_) => _checkForegroundSplash());
  }

  @override
  void openSplashStartupWindow() {
    _observeSplashLifecycle();
    if (_bootstrapFinished || _skipEntry) return;
    _coldWindow = true;
    if (initialized) unawaited(_prepareSplash(.normal));
  }

  @override
  Future<void> finishSplashStartup() async {
    if (_bootstrapFinished) return;
    _bootstrapFinished = true;
    // Data is ready and the home page is showing: close the cold-start window.
    // An ad that becomes ready from now on must NOT present — a splash popping
    // up after the user has reached home is disruptive. An ad already on screen
    // is left alone and closes on its own schedule.
    _coldWindow = false;
    _settleColdSplashIfIdle();
  }

  @override
  void skipSplashForEntry() {
    if (!supported) return;
    _skipEntry = true;
    _coldWindow = false;
    _settleColdSplashIfIdle();
    unawaited(_splashCall('suppressEntry'));
  }

  /// No cold splash will be shown from here. If one is not already on screen,
  /// resolve the banner delay so it cannot wait forever for a closed ad.
  void _settleColdSplashIfIdle() {
    if (_splashClosed == null || !_showingSplashIsCold) {
      AppAds.onColdSplashFinished(shown: false);
    }
  }

  bool get _homeReady {
    final state = rootRouter.appState;
    final router = state.activeRouter;
    final navigator = router.navigatorKey.currentState;
    return state.dataReady &&
        !state.consentPending &&
        router.currentConfiguration?.path == Routes.home &&
        navigator != null &&
        !navigator.canPop() &&
        rootRouter.navigatorKey.currentState?.canPop() == false;
  }

  void _checkForegroundSplash() {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || !_homeReady || _skipEntry) return;
    unawaited(AppAds.init().then((_) => _prepareSplash(.normal)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _scheduleForegroundCheck();
        final backgroundAt = _backgroundAt;
        _backgroundAt = null;
        if (backgroundAt != null) {
          final mayShow =
              _homeReady && !_skipEntry && DateTime.now().difference(backgroundAt) >= _warmSplashMinBackground;
          _skipEntry = false;
          if (mayShow) {
            unawaited(_presentSplash(.normal, 'warm').whenComplete(() => _splashCall('releaseWarm')));
          } else {
            unawaited(_splashCall('releaseWarm'));
          }
          _checkForegroundSplash();
        } else if (_coldWindow && initialized) {
          unawaited(_prepareSplash(.normal));
        }
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _backgroundAt ??= DateTime.now();
        _coldWindow = false;
        _foregroundCheck?.cancel();
        _foregroundCheck = null;
      case AppLifecycleState.inactive:
        _coldWindow = false;
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<bool> _splashCall(String method, [Map<String, Object>? arguments]) async {
    if (!supported) return false;
    try {
      return await _splashChannel.invokeMethod<bool>(method, arguments) ?? false;
    } catch (error) {
      if (AppInfo.isDebugOn) debugPrint('[GroMore] splash $method failed: $error');
      return false;
    }
  }

  Future<bool> _prepareSplash(AdRequestMode mode) async {
    if (!AppAds.shouldShowSplashAd(mode: mode) || _showingFullScreen || _requestingAtt) return false;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return false;
    final id = _placementId(AdOptions.splash);
    if (id == null) return false;
    if (_splashReady && await _splashCall('isReady')) return true;
    final pending = _splashPreparation;
    if (pending != null) return pending;
    if (_coldWindow && !mode.isTest) {
      if (_coldRequested) return false;
      _coldRequested = true;
    }
    return _splashPreparation = _loadSplash(id, mode).whenComplete(() => _splashPreparation = null);
  }

  Future<bool> _loadSplash(String id, AdRequestMode mode) async {
    _emit(id, .requested);
    _splashReady =
        await _splashCall('prepare', {
          'id': id,
          'automatic': !mode.isTest,
          'preload': !mode.isTest && !_coldWindow,
          'minBackgroundMs': _warmSplashMinBackground.inMilliseconds,
          'presentationBudgetMs': _splashPresentationBudget.inMilliseconds,
        }).timeout(
          _splashLoadTimeout,
          onTimeout: () {
            unawaited(_splashCall('discard'));
            _emit(id, .error, error: 'Splash load timed out');
            return false;
          },
        );
    if (_splashReady) {
      _emit(id, .loaded);
      // Present as soon as prepared, using the data-loading window. Only while
      // the cold-start window is still open: once data is ready and home is
      // showing (_bootstrapFinished), a late-arriving ad must be dropped rather
      // than popping up over the home page.
      if (_coldWindow && !_skipEntry && !_bootstrapFinished && !mode.isTest) {
        unawaited(_presentSplash(.normal, 'cold'));
      }
    } else if (_coldWindow && !mode.isTest) {
      // A cold-start prepare failed; no splash will be shown from this window.
      AppAds.onColdSplashFinished(shown: false);
    }
    return _splashReady;
  }

  Future<void> _presentSplash(AdRequestMode mode, String trigger) async {
    if (!_splashReady || _showingFullScreen || !AppAds.shouldShowSplashAd(mode: mode)) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final id = _placementId(AdOptions.splash);
    if (id == null) return;

    // Reaching here means the ad is genuinely being presented. Consume the
    // cold-start window so a warm return or data-ready cannot re-trigger it.
    _coldWindow = false;
    _splashReady = false;
    _showingFullScreen = true;
    _splashExposed = false;
    _showingSplashId = id;
    _splashMode = mode;
    _showingSplashIsCold = trigger == 'cold';
    final closed = _splashClosed = Completer<bool>();
    final accepted =
        await _splashCall('show', {
          'id': id,
          'trigger': trigger,
          'showBy': DateTime.now().add(_splashPresentationBudget).millisecondsSinceEpoch,
        }).timeout(
          _splashPresentationBudget,
          onTimeout: () {
            unawaited(_splashCall('discard'));
            return false;
          },
        );
    if (!accepted) {
      _completeSplash();
      return;
    }
    unawaited(
      closed.future.timeout(
        _fullScreenTimeout,
        onTimeout: () {
          _completeSplash();
          unawaited(_splashCall('discard'));
          _emit(id, .error, error: 'Splash close callback timed out');
          return _splashExposed;
        },
      ),
    );
    if (mode.isTest) {
      await closed.future.timeout(_fullScreenTimeout, onTimeout: () => _splashExposed);
    }
  }

  Future<void> _onSplashEvent(MethodCall call) async {
    final args = call.arguments as Map?;
    final id = args?['id'] as String?;
    if (id == null) return;
    switch (call.method) {
      case 'exposure':
        if (_showingSplashId != id || _splashExposed) return;
        _splashExposed = true;
        if (!_splashMode.isTest) {
          db.settings.display.ad.recordSplashImpression(DateTime.now().timestamp);
          db.notifySettings();
          unawaited(db.saveSettings());
        }
        _emit(id, .exposure);
      case 'clicked':
        _emit(id, .clicked);
      case 'skipped':
      case 'closed':
        if (_showingSplashId != id) return;
        _completeSplash();
        _emit(id, call.method == 'skipped' ? .skipped : .closed);
      case 'error':
        if (_showingSplashId == id) _completeSplash();
        _emit(id, .error, error: args?['message']);
    }
  }

  void _completeSplash() {
    final closed = _splashClosed;
    if (closed == null) return;
    _splashClosed = null;
    _showingSplashId = null;
    _showingFullScreen = false;
    final shown = _splashExposed;
    final wasCold = _showingSplashIsCold;
    _showingSplashIsCold = false;
    closed.complete(shown);
    if (wasCold) AppAds.onColdSplashFinished(shown: shown);
  }

  @override
  Future<void> showSplashAdIfAvailable({AdRequestMode mode = .normal}) async {
    if (mode.isTest && await _prepareSplash(mode)) await _presentSplash(mode, 'test');
  }

  @override
  Widget buildBanner(
    BuildContext context,
    AdOptions options,
    WidgetBuilder? placeholder, {
    AdRequestMode mode = .normal,
  }) {
    final posId = _placementId(options);
    final size = options.size;
    if (!AppAds.canShowAds(mode: mode) || posId == null || size == null) {
      return placeholder?.call(context) ?? const SizedBox.shrink();
    }

    return _GroMoreBanner(
      key: ValueKey((posId, size.width, size.height)),
      posId: posId,
      size: size,
      placeholder: placeholder,
      onEvent: _emit,
    );
  }

  @override
  Future<void> showInterstitialAd(String posId, {AdRequestMode mode = .normal}) async {
    if (!AppAds.shouldShowInterstitialAd(mode: mode) || _showingFullScreen || !GroMorePlatformConfig.isValidId(posId)) {
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;

    _showingFullScreen = true;
    final ready = Completer<bool>();
    final closed = Completer<void>();
    void finish(AdEventType type, {Object? error}) {
      if (!ready.isCompleted) ready.complete(false);
      if (!closed.isCompleted) closed.complete();
      _emit(posId, type, error: error);
    }

    final events = FlutterUnionadStream.initAdStream(
      flutterUnionadNewInteractionCallBack: FlutterUnionadNewInteractionCallBack(
        onReady: () {
          if (ready.isCompleted) return;
          ready.complete(true);
          _emit(posId, AdEventType.loaded);
        },
        onUnReady: () => finish(AdEventType.error, error: 'Interstitial is not ready'),
        onShow: () => _emit(posId, AdEventType.exposure),
        onClick: () => _emit(posId, AdEventType.clicked),
        onSkip: () => _emit(posId, AdEventType.skipped),
        onClose: () => finish(AdEventType.closed),
        onFail: (error) => finish(AdEventType.error, error: error),
      ),
    );
    try {
      _emit(posId, .requested);
      final accepted = await FlutterUnionad.loadFullScreenVideoAdInteraction(codeId: posId).timeout(_fullScreenTimeout);
      if (!accepted) {
        if (!closed.isCompleted) finish(AdEventType.error, error: 'Interstitial load was rejected');
        return;
      }
      if (!await ready.future.timeout(
        _fullScreenTimeout,
        onTimeout: () => throw TimeoutException('Interstitial load returned no SDK callback', _fullScreenTimeout),
      )) {
        return;
      }
      if (!AppAds.shouldShowInterstitialAd(mode: mode) ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      _emit(posId, .present);
      if (await FlutterUnionad.showFullScreenVideoAdInteraction().timeout(_fullScreenTimeout)) {
        await closed.future.timeout(_fullScreenTimeout);
      } else if (!closed.isCompleted) {
        finish(AdEventType.error, error: 'Interstitial show was rejected');
      }
    } catch (error) {
      _emit(posId, AdEventType.error, error: error);
    } finally {
      await events.cancel();
      _showingFullScreen = false;
    }
  }

  @override
  Widget? buildSplash(BuildContext context, AdOptions options) => null;

  @override
  void setAdEventListener(AdEventCallback? callback) {
    _eventCallback = callback;
  }

  void _emit(String posId, AdEventType type, {Object? error}) {
    final event = type == .error ? AdEventData.failure(posId, error) : AdEventData(adId: posId, type: type);
    if (AppInfo.isDebugOn) debugPrint('[GroMore] ${event.diagnosticText}');
    _eventCallback?.call(event);
  }

  @override
  Future<bool?> requestAttPermission() async {
    if (!PlatformU.isIOS || _requestingAtt || !db.settings.display.privacy.consentSatisfied) return null;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return null;
    _requestingAtt = true;
    try {
      bool? authorized;
      await FlutterUnionad.requestPermissionIfNecessary(
        callBack: FlutterUnionadPermissionCallBack(
          notDetermined: () {},
          restricted: () => authorized = false,
          denied: () => authorized = false,
          authorized: () => authorized = true,
        ),
      );
      return authorized;
    } catch (error) {
      debugPrint('Request ATT permission failed: $error');
      return null;
    } finally {
      _requestingAtt = false;
    }
  }
}

class _GroMoreBanner extends StatefulWidget {
  final String posId;
  final AppAdSize size;
  final WidgetBuilder? placeholder;
  final void Function(String, AdEventType, {Object? error}) onEvent;

  const _GroMoreBanner({super.key, required this.posId, required this.size, this.placeholder, required this.onEvent});

  @override
  State<_GroMoreBanner> createState() => _GroMoreBannerState();
}

class _GroMoreBannerState extends State<_GroMoreBanner> {
  static final _lastFailure = <String, DateTime>{};

  late bool _unavailable =
      _lastFailure[widget.posId]?.isAfter(DateTime.now().subtract(const Duration(minutes: 10))) ?? false;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_unavailable) {
        widget.onEvent(widget.posId, .error, error: 'Banner request skipped during the 10-minute failure cooldown');
      } else {
        widget.onEvent(widget.posId, .requested);
      }
    });
  }

  void _dismiss(AdEventType type, {Object? error}) {
    if (!mounted) return;
    if (type == AdEventType.error) _lastFailure[widget.posId] = DateTime.now();
    setState(() => _unavailable = true);
    widget.onEvent(widget.posId, type, error: error);
  }

  @override
  Widget build(BuildContext context) {
    if (_unavailable) return widget.placeholder?.call(context) ?? const SizedBox.shrink();

    final width = widget.size.width.toDouble();
    final height = widget.size.height.toDouble();
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!_shown && widget.placeholder != null) widget.placeholder!(context),
          FlutterUnionad.bannerAdView(
            codeId: widget.posId,
            expressViewWidth: width,
            expressViewHeight: height,
            callBack: FlutterUnionadBannerCallBack(
              onShow: () {
                if (!mounted) return;
                setState(() => _shown = true);
                widget.onEvent(widget.posId, AdEventType.exposure);
              },
              onClick: () {
                if (mounted) widget.onEvent(widget.posId, AdEventType.clicked);
              },
              onFail: (error) => _dismiss(AdEventType.error, error: error),
              onDislike: (_) => _dismiss(AdEventType.closed),
            ),
          ),
        ],
      ),
    );
  }
}
