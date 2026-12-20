// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../../../models/userdata/ad_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AppBundleConfig _$AppBundleConfigFromJson(Map json) => $checkedCreate('AppBundleConfig', json, ($checkedConvert) {
  final val = AppBundleConfig(
    ad: $checkedConvert('ad', (v) => v == null ? null : BundledAdConfig.fromJson(Map<String, dynamic>.from(v as Map))),
  );
  return val;
});

Map<String, dynamic> _$AppBundleConfigToJson(AppBundleConfig instance) => <String, dynamic>{
  'ad': ?instance.ad?.toJson(),
};

BundledAdConfig _$BundledAdConfigFromJson(Map json) => $checkedCreate('BundledAdConfig', json, ($checkedConvert) {
  final val = BundledAdConfig(
    ios: $checkedConvert(
      'ios',
      (v) => v == null ? null : AdPlatformConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
    android: $checkedConvert(
      'android',
      (v) => v == null ? null : AdPlatformConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
  );
  return val;
});

Map<String, dynamic> _$BundledAdConfigToJson(BundledAdConfig instance) => <String, dynamic>{
  'ios': ?instance.ios?.toJson(),
  'android': ?instance.android?.toJson(),
};

AdConfig _$AdConfigFromJson(Map json) => $checkedCreate('AdConfig', json, ($checkedConvert) {
  final val = AdConfig(
    ios: $checkedConvert(
      'ios',
      (v) => v == null ? const AdPlatformConfig() : AdPlatformConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
    android: $checkedConvert(
      'android',
      (v) => v == null ? const AdPlatformConfig() : AdPlatformConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
    splash: $checkedConvert(
      'splash',
      (v) => v == null ? const SplashAdConfig() : SplashAdConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
    banner: $checkedConvert(
      'banner',
      (v) => v == null ? const BannerAdConfig() : BannerAdConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
    interstitial: $checkedConvert(
      'interstitial',
      (v) =>
          v == null ? const InterstitialAdConfig() : InterstitialAdConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
    forceNonPersonalized: $checkedConvert('forceNonPersonalized', (v) => v as bool? ?? false),
  );
  return val;
});

Map<String, dynamic> _$AdConfigToJson(AdConfig instance) => <String, dynamic>{
  'ios': instance.ios.toJson(),
  'android': instance.android.toJson(),
  'splash': instance.splash.toJson(),
  'banner': instance.banner.toJson(),
  'interstitial': instance.interstitial.toJson(),
  'forceNonPersonalized': instance.forceNonPersonalized,
};

AdPlatformConfig _$AdPlatformConfigFromJson(Map json) => $checkedCreate('AdPlatformConfig', json, ($checkedConvert) {
  final val = AdPlatformConfig(
    enabled: $checkedConvert('enabled', (v) => $enumDecodeNullable(_$AdFeatureStateEnumMap, v)),
    groMore: $checkedConvert(
      'groMore',
      (v) => v == null ? null : GroMorePlatformConfig.fromJson(Map<String, dynamic>.from(v as Map)),
    ),
  );
  return val;
});

Map<String, dynamic> _$AdPlatformConfigToJson(AdPlatformConfig instance) => <String, dynamic>{
  'enabled': ?_$AdFeatureStateEnumMap[instance.enabled],
  'groMore': ?instance.groMore?.toJson(),
};

const _$AdFeatureStateEnumMap = {
  AdFeatureState.defaults: 'defaults',
  AdFeatureState.on: 'on',
  AdFeatureState.off: 'off',
  AdFeatureState.forcedOn: 'forcedOn',
};

SplashAdConfig _$SplashAdConfigFromJson(Map json) => $checkedCreate('SplashAdConfig', json, ($checkedConvert) {
  final val = SplashAdConfig(
    enabled: $checkedConvert('enabled', (v) => $enumDecodeNullable(_$AdFeatureStateEnumMap, v) ?? .off),
    maxShowsPer24h: $checkedConvert(
      'maxShowsPer24h',
      (v) => (v as num?)?.toInt() ?? AdConfig.defaultSplashMaxShowsPer24h,
    ),
    minIntervalSeconds: $checkedConvert(
      'minIntervalSeconds',
      (v) => (v as num?)?.toInt() ?? AdConfig.defaultSplashMinIntervalSeconds,
    ),
  );
  return val;
});

Map<String, dynamic> _$SplashAdConfigToJson(SplashAdConfig instance) => <String, dynamic>{
  'enabled': _$AdFeatureStateEnumMap[instance.enabled]!,
  'maxShowsPer24h': instance.maxShowsPer24h,
  'minIntervalSeconds': instance.minIntervalSeconds,
};

BannerAdConfig _$BannerAdConfigFromJson(Map json) => $checkedCreate('BannerAdConfig', json, ($checkedConvert) {
  final val = BannerAdConfig(
    enabled: $checkedConvert('enabled', (v) => $enumDecodeNullable(_$AdFeatureStateEnumMap, v) ?? .defaults),
    frequency: $checkedConvert('frequency', (v) => (v as num?)?.toInt() ?? 0),
  );
  return val;
});

Map<String, dynamic> _$BannerAdConfigToJson(BannerAdConfig instance) => <String, dynamic>{
  'enabled': _$AdFeatureStateEnumMap[instance.enabled]!,
  'frequency': instance.frequency,
};

InterstitialAdConfig _$InterstitialAdConfigFromJson(Map json) =>
    $checkedCreate('InterstitialAdConfig', json, ($checkedConvert) {
      final val = InterstitialAdConfig(
        enabled: $checkedConvert('enabled', (v) => $enumDecodeNullable(_$AdFeatureStateEnumMap, v) ?? .defaults),
        minIntervalSeconds: $checkedConvert('minIntervalSeconds', (v) => (v as num?)?.toInt() ?? 0),
      );
      return val;
    });

Map<String, dynamic> _$InterstitialAdConfigToJson(InterstitialAdConfig instance) => <String, dynamic>{
  'enabled': _$AdFeatureStateEnumMap[instance.enabled]!,
  'minIntervalSeconds': instance.minIntervalSeconds,
};

GroMorePlatformConfig _$GroMorePlatformConfigFromJson(Map json) =>
    $checkedCreate('GroMorePlatformConfig', json, ($checkedConvert) {
      final val = GroMorePlatformConfig(
        appId: $checkedConvert('appId', (v) => GroMorePlatformConfig._readId(v)),
        placements: $checkedConvert(
          'placements',
          (v) =>
              v == null ? const GroMorePlacements() : GroMorePlacements.fromJson(Map<String, dynamic>.from(v as Map)),
        ),
      );
      return val;
    });

Map<String, dynamic> _$GroMorePlatformConfigToJson(GroMorePlatformConfig instance) => <String, dynamic>{
  'appId': ?instance.appId,
  'placements': instance.placements.toJson(),
};

GroMorePlacements _$GroMorePlacementsFromJson(Map json) => $checkedCreate('GroMorePlacements', json, ($checkedConvert) {
  final val = GroMorePlacements(
    splash: $checkedConvert('splash', (v) => GroMorePlatformConfig._readId(v)),
    homeBanner: $checkedConvert('homeBanner', (v) => GroMorePlatformConfig._readId(v)),
    gachaBanner: $checkedConvert('gachaBanner', (v) => GroMorePlatformConfig._readId(v)),
    gachaInterstitial: $checkedConvert('gachaInterstitial', (v) => GroMorePlatformConfig._readId(v)),
  );
  return val;
});

Map<String, dynamic> _$GroMorePlacementsToJson(GroMorePlacements instance) => <String, dynamic>{
  'splash': ?instance.splash,
  'homeBanner': ?instance.homeBanner,
  'gachaBanner': ?instance.gachaBanner,
  'gachaInterstitial': ?instance.gachaInterstitial,
};
