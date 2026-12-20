import 'package:flutter/services.dart' show PlatformException;

import 'package:material_ui/material_ui.dart';

import 'package:chaldea/models/userdata/remote_config.dart';

class AppAdSize {
  final int width;
  final int height;
  const AppAdSize(this.width, this.height);
}

class AdFeatureDecision {
  AdFeatureDecision._();

  /// A remote lock wins. Otherwise use the local choice, then the remote default.
  static bool shouldEnable(
    AdFeatureState remoteState,
    AdFeatureState localState, {
    bool fallback = true,
    bool ignoreRemote = false,
  }) {
    if (!ignoreRemote) {
      if (remoteState == AdFeatureState.forcedOn) return true;
      if (remoteState == AdFeatureState.off) return false;
    }
    if (localState == AdFeatureState.off) return false;
    if (localState == AdFeatureState.on) return true;
    if (!ignoreRemote && remoteState == AdFeatureState.on) return true;
    return fallback;
  }
}

enum AdEventType { requested, loaded, present, exposure, clicked, closed, skipped, completed, error, reward }

enum AdRequestMode {
  normal,
  test;

  bool get isTest => this == .test;
}

class AdEventData {
  final String adId;

  final AdEventType type;

  /// Only for [AdEventType.error].
  final int? errCode;

  /// Only for [AdEventType.error].
  final String? errMsg;

  /// Only for [AdEventType.reward].
  final bool? rewardVerify;

  /// Only for [AdEventType.reward].
  final int? rewardAmount;

  /// Only for [AdEventType.reward].
  final String? rewardName;

  const AdEventData({
    required this.adId,
    required this.type,
    this.errCode,
    this.errMsg,
    this.rewardVerify,
    this.rewardAmount,
    this.rewardName,
  });

  factory AdEventData.failure(String adId, Object? error) {
    final platformError = error is PlatformException ? error : null;
    final message = (platformError?.message ?? error?.toString())?.trim();
    // Unionad forwards either an Android "code , message" string or an iOS NSError description.
    final match = RegExp(r'^\s*(\d+)\s*,|\bCode=(\d+)\b').firstMatch(message ?? '');
    final code = int.tryParse(platformError?.code ?? '') ?? int.tryParse(match?.group(1) ?? match?.group(2) ?? '');
    return AdEventData(
      adId: adId,
      type: .error,
      errCode: code,
      errMsg: message == null || message.isEmpty ? 'SDK returned no error message' : message,
    );
  }

  String get diagnosticText => [adId, type.name, if (errCode != null) 'code=$errCode', ?errMsg].join(' · ');

  @override
  String toString() {
    return 'AdEventData(adId: $adId, type: $type, errCode: $errCode, errMsg: $errMsg)';
  }
}

typedef AdEventCallback = void Function(AdEventData event);

class AdOptions {
  final String name;

  /// Render size for an embedded ad view, such as a banner.
  final AppAdSize? size;

  /// Universal id; platform-specific ids take precedence.
  final String? posId;

  final String? androidPosId;

  final String? iosPosId;

  /// Google AdSense id for web.
  final String? webId;

  final bool cached;

  const AdOptions({
    required this.name,
    this.size,
    this.posId,
    this.androidPosId,
    this.iosPosId,
    this.webId,
    this.cached = true,
  });

  String? effectivePosId({bool isAndroid = false, bool isIOS = false}) {
    if (isAndroid) return androidPosId ?? posId;
    if (isIOS) return iosPosId ?? posId;
    return posId;
  }

  AdOptions copyWith({
    String? name,
    AppAdSize? size,
    String? posId,
    String? androidPosId,
    String? iosPosId,
    String? webId,
    bool? cached,
  }) {
    return AdOptions(
      name: name ?? this.name,
      size: size ?? this.size,
      posId: posId ?? this.posId,
      androidPosId: androidPosId ?? this.androidPosId,
      iosPosId: iosPosId ?? this.iosPosId,
      webId: webId ?? this.webId,
      cached: cached ?? this.cached,
    );
  }

  /// Home page carousel banner ad slot
  static const homeCarousel = AdOptions(name: 'home-carousel', size: AppAdSize(300, 130), webId: '9573402336');

  static const gachaBanner = AdOptions(name: 'gacha-banner', size: AppAdSize(300, 75));

  /// App open ad slot
  static const splash = AdOptions(name: 'splash-launch');
}

abstract class AppAdInterface {
  bool get supported;

  bool get supportBannerAd;

  bool get supportSplashAd;

  bool get supportInterstitialAd;

  bool get initialized;

  Future<void> init({AdRequestMode mode = .normal});

  Future<void> initSplashAd();

  void openSplashStartupWindow();

  Future<void> finishSplashStartup();

  void skipSplashForEntry();

  Future<void> showSplashAdIfAvailable({AdRequestMode mode = .normal});

  Future<void> showInterstitialAd(String posId, {AdRequestMode mode = .normal});

  Widget buildBanner(
    BuildContext context,
    AdOptions options,
    WidgetBuilder? placeholder, {
    AdRequestMode mode = .normal,
  });

  Widget? buildSplash(BuildContext context, AdOptions options);

  void setAdEventListener(AdEventCallback? callback);

  /// Returns true/false for the ATT decision, null when not applicable.
  Future<bool?> requestAttPermission();
}
