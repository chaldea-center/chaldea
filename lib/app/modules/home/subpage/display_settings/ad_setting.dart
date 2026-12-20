import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/ads/ads.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/extension.dart';
import 'package:chaldea/utils/material.dart';
import 'package:chaldea/widgets/modern/modern.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../feedback_page.dart';
import 'ad_test_page.dart';

class AdSettingPage extends StatefulWidget {
  const AdSettingPage({super.key});

  @override
  State<AdSettingPage> createState() => _AdSettingPageState();
}

class _AdSettingPageState extends State<AdSettingPage> {
  bool _resettingAdHistory = false;
  Timer? _splashStatusTimer;

  AdSetting get setting => db.settings.display.ad;
  AdConfig get remoteAd => db.settings.remoteConfig.ad;

  @override
  void initState() {
    super.initState();
    if (AppInfo.isDebugOn) {
      _splashStatusTimer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }

  @override
  void dispose() {
    _splashStatusTimer?.cancel();
    super.dispose();
  }

  bool _locked(AdFeatureState remote) => !AppAds.ignoresRemote && (remote.isForced || remote.isDisabled);

  Widget _switchTile({
    required String title,
    required AdFeatureState remote,
    required AdFeatureState local,
    required ValueChanged<AdFeatureState> onChanged,
    bool fallback = true,
  }) {
    return SwitchListTile.adaptive(
      value: AdFeatureDecision.shouldEnable(remote, local, fallback: fallback, ignoreRemote: AppAds.ignoresRemote),
      title: Text(title),
      onChanged: _locked(remote) ? null : (v) => _updateSettings(() => onChanged(v ? .on : .off)),
    );
  }

  Future<void> _updateSettings(VoidCallback update) async {
    update();
    db.notifySettings();
    AppAds.notifyChanged();
    await AppAds.init();
  }

  Future<void> _resetAdHistory() async {
    if (!AppInfo.isDebugOn || _resettingAdHistory) return;
    setState(() => _resettingAdHistory = true);
    try {
      setting.splashImpressions.clear();
      db.notifySettings();
      await db.saveSettings();
    } finally {
      if (mounted) setState(() => _resettingAdHistory = false);
    }
  }

  Widget _buildAdHistoryTile() {
    final maxShows = AppAds.splashMaxShowsPer24h;
    final status = setting.splashFrequencyStatus(
      DateTime.now().timestamp,
      maxShows: maxShows,
      minIntervalSeconds: AppAds.splashMinIntervalSeconds,
    );
    final lastShown = status.lastShownAt?.sec2date().toCustomString() ?? '—';
    final cooldown = switch (status.cooldownSeconds) {
      null => 'Disabled',
      0 => '0s',
      final seconds => Duration(seconds: seconds).toStringX(),
    };
    return ListTile(
      title: const Text('Reset ad frequency history'),
      subtitle: Text(
        'Splash shows in the last 24h: ${status.showsInLast24h} / $maxShows\n'
        'Last shown: $lastShown\n'
        'Cooldown: $cooldown',
      ),
      isThreeLine: true,
      enabled: !_resettingAdHistory,
      onTap: _resetAdHistory,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: AppAds.changes, builder: (context, child) => _buildSettings());
  }

  Widget _buildSettings() {
    final remoteEnabled = AppAds.remoteEnabled;
    final showDebugOverride = AppInfo.isDebugOn;
    final showBanner = AppAds.instance.supportBannerAd && AppAds.allowsNormalBannerAndInterstitial;
    final showSplash = AppAds.instance.supportSplashAd;
    final showInterstitial = AppAds.instance.supportInterstitialAd && AppAds.allowsNormalBannerAndInterstitial;

    return Scaffold(
      appBar: AppBar(title: Text(S.current.ad)),
      body: ListView(
        children: [
          TileGroup(
            header: S.current.ad,
            children: [
              _switchTile(
                title: S.current.ad,
                remote: remoteEnabled,
                local: setting.enabled,
                fallback: false,
                onChanged: (v) => setting.enabled = v,
              ),
              if (showDebugOverride)
                SwitchListTile.adaptive(
                  title: const Text('Ignore remote'),
                  value: AppAds.ignoresRemote,
                  onChanged: (value) {
                    if (AppInfo.isDebugOn) _updateSettings(() => setting.ignoreRemote = value);
                  },
                ),
              if (showDebugOverride) _buildAdHistoryTile(),
              if (AppAds.canTestAds)
                ActionRow(
                  title: AdTestPage.title,
                  onTap: () => router.push(child: const AdTestPage()),
                ),
            ],
          ),
          if (showBanner || showSplash || showInterstitial)
            TileGroup(
              header: S.current.ad_types,
              children: [
                if (showBanner)
                  _switchTile(
                    title: S.current.ad_type_banner,
                    remote: remoteAd.banner.enabled,
                    local: setting.banner,
                    onChanged: (v) => setting.banner = v,
                  ),
                if (showSplash)
                  _switchTile(
                    title: S.current.ad_type_app_open,
                    remote: remoteAd.splash.enabled,
                    local: setting.splash,
                    onChanged: (v) => setting.splash = v,
                  ),
                if (showInterstitial)
                  _switchTile(
                    title: S.current.ad_type_interstitial,
                    remote: remoteAd.interstitial.enabled,
                    local: setting.interstitial,
                    onChanged: (v) => setting.interstitial = v,
                  ),
              ],
            ),
          TileGroup(
            header: S.current.privacy_and_feedback,
            children: [
              if (PlatformU.isIOS && AppAds.instance.supported) _buildAttTile(),
              ListTile(
                title: Text(S.current.report_inappropriate_ad),
                trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                onTap: () => router.pushPage(FeedbackPage()),
              ),
            ],
          ),
          if (kDebugMode) _buildDebugGroup(),
        ],
      ),
    );
  }

  Widget _buildAttTile() {
    final authorized = setting.attAuthorized;
    return ListTile(
      title: Text(S.current.ios_att_title),
      subtitle: Text(switch (authorized) {
        null => S.current.ios_att_not_requested,
        true => S.current.ios_att_authorized,
        false => S.current.ios_att_denied,
      }),
      trailing: authorized == null
          ? FilledButton(onPressed: _requestAtt, child: Text(S.current.ios_att_request))
          : null,
    );
  }

  Future<void> _requestAtt() async {
    final result = await AppAds.requestAttPermission();
    if (!mounted) return;
    setState(() {});
    final message = switch (result) {
      true => S.current.ios_att_authorized,
      false => S.current.ios_att_denied,
      null => null,
    };
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _buildDebugGroup() {
    final rows = remoteAd.toJson().entries.map((e) => '${e.key}=${e.value}');
    return TileGroup(
      header: 'Debug: remoteConfig.ad',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(rows.join('\n'), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace')),
        ),
      ],
    );
  }
}
