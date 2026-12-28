import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:material_ui/material_ui.dart';

import 'package:chaldea/app/routes/delegate.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/extension.dart';

import 'ad_stub.dart' if (dart.library.io) 'ad_mobile.dart' if (dart.library.js) 'ad_web.dart';
import 'interface.dart';

export 'interface.dart';

class AppAds {
  const AppAds._();

  static final instance = AppAdImpl();
  static final _changes = ValueNotifier(0);
  static final _homeBannerReady = ValueNotifier(false);
  static bool _initiated = false;
  static Future<void>? _initializing;
  static GroMorePlatformConfig? _registrationConfig;
  static bool _coldSplashShown = false;
  static bool _coldSplashSettled = false;
  static VoidCallback? _onColdSplashSettled;
  static bool _homeBannerDelayStarted = false;

  static Listenable get changes => _changes;

  static void notifyChanged() => _changes.value++;

  static GroMorePlatformConfig? get groMoreConfig {
    if (_registrationConfig != null) return _registrationConfig;
    final bundled = db.appBundleConfig.ad;
    if (PlatformU.isIOS) {
      // An iOS entry in the bundle opts the build into remote IDs.
      return bundled?.ios?.groMore?.withOverrides(db.settings.remoteConfig.ad.ios.groMore);
    }
    if (PlatformU.isAndroid) return bundled?.android?.groMore;
    return null;
  }

  static bool get canTestAds => instance.supported && AppInfo.isDebugOn;

  static bool get ignoresRemote => AppInfo.isDebugOn && db.settings.display.ad.ignoreRemote;

  static Future<void> init({AdRequestMode mode = .normal}) async {
    if (_initiated || !canInitialize(mode: mode)) return;

    final pending = _initializing;
    if (pending != null) {
      await pending;
      if (_initiated || !mode.isTest || !canInitialize(mode: mode)) return;
    }

    await (_initializing ??= _initialize(mode: mode).whenComplete(() {
      _initializing = null;
    }));
  }

  static Future<void> _initialize({required AdRequestMode mode}) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final previousConfig = _registrationConfig;
    final wasInitialized = instance.initialized;
    // Keep placement IDs paired with the App ID registered for this process.
    _registrationConfig = groMoreConfig;
    try {
      await instance.init(mode: mode);
      _initiated = instance.initialized;
    } finally {
      if (!_initiated) _registrationConfig = previousConfig;
      if (wasInitialized != instance.initialized) notifyChanged();
    }
  }

  static void resetInitState() => _initiated = false;

  static AdFeatureState get remoteEnabled {
    final config = db.settings.remoteConfig.ad;
    if (PlatformU.isIOS) return config.ios.enabled ?? .defaults;
    if (PlatformU.isAndroid) return config.android.enabled ?? .defaults;
    return .defaults;
  }

  static bool isAdsEnabled({AdRequestMode mode = .normal}) {
    if (mode.isTest) return canTestAds;
    return AdFeatureDecision.shouldEnable(
      remoteEnabled,
      db.settings.display.ad.enabled,
      fallback: false,
      ignoreRemote: ignoresRemote,
    );
  }

  static bool get shouldPersonalizeAds {
    final remoteConfig = db.settings.remoteConfig.ad;
    if (remoteConfig.forceNonPersonalized) return false;
    return db.settings.display.ad.shouldPersonalizeAds;
  }

  static bool canRequestAds({AdRequestMode mode = .normal}) =>
      instance.supported && db.settings.display.privacy.consentSatisfied && isAdsEnabled(mode: mode);

  static bool canShowAds({AdRequestMode mode = .normal}) => instance.initialized && canRequestAds(mode: mode);

  static bool canInitialize({required AdRequestMode mode}) => canRequestAds(mode: mode) || _canRequestSplash(mode);

  static int get splashMaxShowsPer24h =>
      ignoresRemote ? AdConfig.defaultSplashMaxShowsPer24h : db.settings.remoteConfig.ad.splash.maxShowsPer24h;

  static int get splashMinIntervalSeconds =>
      ignoresRemote ? AdConfig.defaultSplashMinIntervalSeconds : db.settings.remoteConfig.ad.splash.minIntervalSeconds;

  static bool _canRequestSplash(AdRequestMode mode) {
    if (!instance.supportSplashAd || !db.settings.display.privacy.consentSatisfied) return false;
    if (mode.isTest) return canTestAds;
    final local = db.settings.display.ad;
    final remote = db.settings.remoteConfig.ad;
    final now = DateTime.now().timestamp;
    final ignoreRemote = ignoresRemote;
    if (db.settings.misc.launchTimes < 10 || (!ignoreRemote && !local.hasFreshSplashConfig(now))) return false;
    if (!AdFeatureDecision.shouldEnable(remoteEnabled, local.enabled, fallback: false, ignoreRemote: ignoreRemote) ||
        !AdFeatureDecision.shouldEnable(remote.splash.enabled, local.splash, ignoreRemote: ignoreRemote)) {
      return false;
    }
    return local.canShowSplash(now, maxShows: splashMaxShowsPer24h, minIntervalSeconds: splashMinIntervalSeconds);
  }

  static bool shouldShowBannerAd(BuildContext? context, {AdRequestMode mode = .normal}) {
    if (!canShowAds(mode: mode) || !instance.supportBannerAd) return false;
    if (mode.isTest) return true;
    if (!AdFeatureDecision.shouldEnable(
      db.settings.remoteConfig.ad.banner.enabled,
      db.settings.display.ad.banner,
      ignoreRemote: ignoresRemote,
    )) {
      return false;
    }
    // Page condition: only show on home page
    return context == null || AppRouter.of(context)?.index == 0;
  }

  static bool shouldShowSplashAd({AdRequestMode mode = .normal}) {
    return instance.initialized && _canRequestSplash(mode);
  }

  static void openSplashStartupWindow() => instance.openSplashStartupWindow();

  static Future<void> finishSplashStartup() => instance.finishSplashStartup();

  static void skipSplashForEntry() => instance.skipSplashForEntry();

  /// Called by the splash bridge when a cold-start splash finishes. Records the
  /// outcome as a plain value and lets the banner delay start once it is known.
  static void onColdSplashFinished({required bool shown}) {
    _coldSplashShown = shown;
    _coldSplashSettled = true;
    final callback = _onColdSplashSettled;
    _onColdSplashSettled = null;
    callback?.call();
  }

  static ValueListenable<bool> get homeBannerReady => _homeBannerReady;

  static Future<void> startHomeBannerDelay() async {
    if (_homeBannerDelayStarted || !instance.supportBannerAd) return;
    _homeBannerDelayStarted = true;

    // Home can finish building while the cold splash is still covering it. Wait
    // until its outcome is known, then delay the banner accordingly.
    if (!_coldSplashSettled) {
      final completer = Completer<void>();
      _onColdSplashSettled = completer.complete;
      await completer.future;
    }
    await Future<void>.delayed(_coldSplashShown ? const Duration(seconds: 30) : const Duration(seconds: 12));
    _homeBannerReady.value = true;
  }

  static bool shouldShowInterstitialAd({AdRequestMode mode = .normal}) {
    if (!canShowAds(mode: mode) || !instance.supportInterstitialAd) return false;
    if (mode.isTest) return true;
    return AdFeatureDecision.shouldEnable(
      db.settings.remoteConfig.ad.interstitial.enabled,
      db.settings.display.ad.interstitial,
      ignoreRemote: ignoresRemote,
    );
  }

  static int get bannerFrequency => ignoresRemote ? 0 : db.settings.remoteConfig.ad.banner.frequency;

  static Future<void> showSplashAd({AdRequestMode mode = .normal}) async {
    if (shouldShowSplashAd(mode: mode)) {
      await instance.showSplashAdIfAvailable(mode: mode);
    }
  }

  static Future<void> showInterstitialAd(String posId, {AdRequestMode mode = .normal}) async {
    if (shouldShowInterstitialAd(mode: mode)) {
      await instance.showInterstitialAd(posId, mode: mode);
    }
  }

  static void setAdEventListener(AdEventCallback? callback) {
    instance.setAdEventListener(callback);
  }

  static Future<bool?> requestAttPermission() async {
    if (!PlatformU.isIOS) return null;
    final setting = db.settings.display.ad;
    if (!setting.canRequestAtt) return setting.attAuthorized;
    final result = await instance.requestAttPermission();
    if (result != null) {
      setting.attAuthorized = result;
      setting.lastAttRequestTime = DateTime.now().timestamp;
    }
    return result;
  }

  static void onPersonalizedAdsChanged() async {
    // Android applies the saved preference when the SDK registers on the next launch.
    if (PlatformU.isAndroid) return;
    await _initializing;
    resetInitState();
    await init();
  }
}

class BannerAdWidget extends StatelessWidget {
  final AdOptions options;
  final WidgetBuilder? placeholder;

  BannerAdWidget({super.key, required this.options, this.placeholder});

  /// Fills bounded constraints; falls back to [options.size] when unbounded.
  static Widget fill(AdOptions options, {WidgetBuilder? placeholder}) {
    return LayoutBuilder(
      builder: (_, constraints) {
        if (!constraints.hasBoundedWidth ||
            !constraints.hasBoundedHeight ||
            constraints.maxWidth < 1 ||
            constraints.maxHeight < 1) {
          return BannerAdWidget(options: options, placeholder: placeholder);
        }
        final size = AppAdSize(constraints.maxWidth.round(), constraints.maxHeight.round());
        return BannerAdWidget(
          options: options.copyWith(size: size),
          placeholder: placeholder,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppAds.instance.buildBanner(context, options, placeholder);
  }
}
