import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:json_annotation/json_annotation.dart';

import 'package:chaldea/packages/logger.dart';

part '../../generated/models/userdata/ad_config.g.dart';

@JsonSerializable(includeIfNull: false)
class AppBundleConfig {
  static const _assetPath = 'res/config/app.json';

  final BundledAdConfig? ad;

  const AppBundleConfig({this.ad});

  factory AppBundleConfig.fromJson(Map<String, dynamic> json) => _$AppBundleConfigFromJson(json);

  Map<String, dynamic> toJson() => _$AppBundleConfigToJson(this);

  static Future<AppBundleConfig> load({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(assets);
      if (!manifest.listAssets().contains(_assetPath)) return const AppBundleConfig();
      final json = Map<String, dynamic>.from(jsonDecode(await assets.loadString(_assetPath)));
      return AppBundleConfig.fromJson(json);
    } catch (error, stackTrace) {
      // Avoid logging the asset contents embedded in JSON format errors.
      final details = error is FormatException ? FormatException(error.message, null, error.offset) : error;
      logger.e('Failed to load bundled app config $_assetPath', details, stackTrace);
      if (kDebugMode) rethrow;
      return const AppBundleConfig();
    }
  }
}

@JsonSerializable(includeIfNull: false)
class BundledAdConfig {
  final AdPlatformConfig? ios;
  final AdPlatformConfig? android;

  const BundledAdConfig({this.ios, this.android});

  factory BundledAdConfig.fromJson(Map<String, dynamic> json) => _$BundledAdConfigFromJson(json);

  Map<String, dynamic> toJson() => _$BundledAdConfigToJson(this);
}

@JsonSerializable()
class AdConfig {
  static const defaultSplashMinIntervalSeconds = 7200;
  static const defaultSplashMaxShowsPer24h = 2;
  static const splashConfigLifetime = Duration(hours: 24);

  final AdPlatformConfig ios;
  final AdPlatformConfig android;
  final SplashAdConfig splash;
  final BannerAdConfig banner;
  final InterstitialAdConfig interstitial;
  final bool forceNonPersonalized;

  const AdConfig({
    this.ios = const AdPlatformConfig(),
    this.android = const AdPlatformConfig(),
    this.splash = const SplashAdConfig(),
    this.banner = const BannerAdConfig(),
    this.interstitial = const InterstitialAdConfig(),
    this.forceNonPersonalized = false,
  });

  factory AdConfig.fromJson(Map<String, dynamic> json) => _$AdConfigFromJson(json);

  Map<String, dynamic> toJson() => _$AdConfigToJson(this);
}

@JsonSerializable(includeIfNull: false)
class AdPlatformConfig {
  final AdFeatureState? enabled;
  final GroMorePlatformConfig? groMore;

  const AdPlatformConfig({this.enabled, this.groMore});

  factory AdPlatformConfig.fromJson(Map<String, dynamic> json) => _$AdPlatformConfigFromJson(json);

  Map<String, dynamic> toJson() => _$AdPlatformConfigToJson(this);
}

@JsonSerializable()
class SplashAdConfig {
  final AdFeatureState enabled;
  final int maxShowsPer24h;
  final int minIntervalSeconds;

  const SplashAdConfig({
    this.enabled = .off,
    this.maxShowsPer24h = AdConfig.defaultSplashMaxShowsPer24h,
    this.minIntervalSeconds = AdConfig.defaultSplashMinIntervalSeconds,
  });

  factory SplashAdConfig.fromJson(Map<String, dynamic> json) => _$SplashAdConfigFromJson({
    ...json,
    'maxShowsPer24h': switch (json['maxShowsPer24h']) {
      final int value when value >= 0 => value,
      _ => AdConfig.defaultSplashMaxShowsPer24h,
    },
    'minIntervalSeconds': switch (json['minIntervalSeconds']) {
      final int value when value > 0 => value,
      _ => AdConfig.defaultSplashMinIntervalSeconds,
    },
  });

  Map<String, dynamic> toJson() => _$SplashAdConfigToJson(this);
}

@JsonSerializable()
class BannerAdConfig {
  final AdFeatureState enabled;
  final int frequency;

  const BannerAdConfig({this.enabled = .defaults, this.frequency = 0});

  factory BannerAdConfig.fromJson(Map<String, dynamic> json) => _$BannerAdConfigFromJson(json);

  Map<String, dynamic> toJson() => _$BannerAdConfigToJson(this);
}

@JsonSerializable()
class InterstitialAdConfig {
  final AdFeatureState enabled;
  final int minIntervalSeconds;

  const InterstitialAdConfig({this.enabled = .defaults, this.minIntervalSeconds = 0});

  factory InterstitialAdConfig.fromJson(Map<String, dynamic> json) => _$InterstitialAdConfigFromJson(json);

  Map<String, dynamic> toJson() => _$InterstitialAdConfigToJson(this);
}

@JsonSerializable(includeIfNull: false)
class GroMorePlatformConfig {
  static final _idPattern = RegExp(r'^\d+$');

  @JsonKey(fromJson: _readId)
  final String? appId;
  final GroMorePlacements placements;

  const GroMorePlatformConfig({this.appId, this.placements = const GroMorePlacements()});

  factory GroMorePlatformConfig.fromJson(Map<String, dynamic> json) => _$GroMorePlatformConfigFromJson(json);

  Map<String, dynamic> toJson() => _$GroMorePlatformConfigToJson(this);

  GroMorePlatformConfig withOverrides(GroMorePlatformConfig? overrides) {
    if (overrides == null) return this;
    // Each placement belongs to the App ID under which it was configured.
    if (overrides.appId != null && overrides.appId != appId) return overrides;
    final remote = overrides.placements;
    return GroMorePlatformConfig(
      appId: appId,
      placements: GroMorePlacements(
        homeBanner: remote.homeBanner ?? placements.homeBanner,
        splash: remote.splash ?? placements.splash,
        gachaBanner: remote.gachaBanner ?? placements.gachaBanner,
        gachaInterstitial: remote.gachaInterstitial ?? placements.gachaInterstitial,
      ),
    );
  }

  static bool isValidId(String? id) => id != null && _idPattern.hasMatch(id);

  static String? _readId(Object? value) {
    final id = value is String ? value.trim() : null;
    return isValidId(id) ? id : null;
  }
}

@JsonSerializable(includeIfNull: false)
class GroMorePlacements {
  @JsonKey(fromJson: GroMorePlatformConfig._readId)
  final String? splash;
  @JsonKey(fromJson: GroMorePlatformConfig._readId)
  final String? homeBanner;
  @JsonKey(fromJson: GroMorePlatformConfig._readId)
  final String? gachaBanner;
  @JsonKey(fromJson: GroMorePlatformConfig._readId)
  final String? gachaInterstitial;

  const GroMorePlacements({this.splash, this.homeBanner, this.gachaBanner, this.gachaInterstitial});

  factory GroMorePlacements.fromJson(Map<String, dynamic> json) => _$GroMorePlacementsFromJson(json);

  Map<String, dynamic> toJson() => _$GroMorePlacementsToJson(this);
}

enum AdFeatureState {
  defaults,
  on,
  off,
  forcedOn; // Server-only.

  bool get isDisabled => this == off;

  bool get isForced => this == forcedOn;
}
