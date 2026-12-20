import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/models/userdata/ad_config.dart';
import 'package:chaldea/packages/ads/ads.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/widgets/widgets.dart';

class AdTestPage extends StatefulWidget {
  static const title = 'Ad Test';

  const AdTestPage({super.key});

  @override
  State<AdTestPage> createState() => _AdTestPageState();
}

class _AdTestPageState extends State<AdTestPage> {
  static const _logLimit = 50;

  final _events = <String, AdEventData>{};
  final _log = <String>[];
  bool _initializing = false;
  bool _showingFullScreen = false;
  String? _lastRequestId;

  GroMorePlatformConfig? get _config => AppAds.groMoreConfig;

  String? get _blockedReason {
    if (!AppAds.instance.supported) return 'Ads unavailable.';
    if (!AppAds.canTestAds) return 'Ad tests require debug access.';
    if (!db.settings.display.privacy.consentSatisfied) return 'Privacy consent is required.';
    if (!GroMorePlatformConfig.isValidId(_config?.appId)) return 'Missing or invalid GroMore App ID.';
    return null;
  }

  @override
  void initState() {
    super.initState();
    AppAds.setAdEventListener(_onAdEvent);
    if (_blockedReason == null && !AppAds.instance.initialized) _initialize();
  }

  @override
  void dispose() {
    AppAds.setAdEventListener(null);
    super.dispose();
  }

  void _onAdEvent(AdEventData event) {
    if (!mounted) return;
    final timestamp = DateTime.now().toIso8601String();
    setState(() {
      _events[event.adId] = event;
      if (_log.length == _logLimit) _log.removeAt(0);
      _log.add('$timestamp ${event.diagnosticText}');
    });
  }

  String get _diagnosticContext => [
    switch (PlatformU.operatingSystem) {
      'ios' => 'iOS',
      'android' => 'Android',
      final platform => platform,
    },
    'App ID ${_config?.appId ?? '—'}',
  ].join(' · ');

  Future<void> _copyLog() async {
    await Clipboard.setData(ClipboardData(text: [_diagnosticContext, ..._log].join('\n')));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.current.copied)));
  }

  Future<void> _initialize() async {
    setState(() => _initializing = true);
    try {
      await AppAds.init(mode: .test);
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  Future<void> _showFullScreen(String id, Future<void> Function() show) async {
    setState(() {
      _events.remove(id);
      _lastRequestId = id;
      _showingFullScreen = true;
    });
    try {
      await show();
    } finally {
      if (mounted) setState(() => _showingFullScreen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final placements = _config?.placements;
    final blockedReason = _blockedReason;
    final ready = AppAds.canShowAds(mode: .test);
    final canRequest = ready && !_initializing && !_showingFullScreen;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AdTestPage.title),
        actions: [
          IconButton(onPressed: _log.isEmpty ? null : _copyLog, icon: const Icon(Icons.copy), tooltip: S.current.copy),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          ListTile(title: Text(_diagnosticContext)),
          if (blockedReason != null)
            ListTile(title: Text(blockedReason))
          else if (_initializing)
            const ListTile(title: Text('Initializing GroMore…'), trailing: CircularProgressIndicator())
          else if (!ready)
            ListTile(
              title: const Text('GroMore initialization failed.'),
              trailing: TextButton(onPressed: _initialize, child: Text(S.current.refresh)),
            ),
          TileGroup(
            children: [
              _fullScreenTile(
                title: 'Splash-Launch',
                id: placements?.splash,
                enabled: canRequest && AppAds.shouldShowSplashAd(mode: .test),
                show: (_) => AppAds.showSplashAd(mode: .test),
              ),
              _fullScreenTile(
                title: 'Interstitial-Gacha',
                id: placements?.gachaInterstitial,
                enabled: canRequest && AppAds.shouldShowInterstitialAd(mode: .test),
                show: (id) => AppAds.showInterstitialAd(id, mode: .test),
              ),
            ],
          ),
          _banner('Banner-Home', placements?.homeBanner, AdOptions.homeCarousel),
          _banner('Banner-Gacha', placements?.gachaBanner, AdOptions.gachaBanner),
          if (_log.isNotEmpty)
            ExpansionTile(
              title: const Text('Request log'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [SelectableText(_log.join('\n'))],
            ),
        ],
      ),
    );
  }

  Widget _fullScreenTile({
    required String title,
    required String? id,
    required bool enabled,
    required Future<void> Function(String id) show,
  }) {
    return ListTile(
      title: Text(title),
      subtitle: Text(_status(id, enabled: enabled)),
      trailing: FilledButton.tonal(
        onPressed: enabled && id != null && GroMorePlatformConfig.isValidId(id)
            ? () => _showFullScreen(id, () => show(id))
            : null,
        child: Text(S.current.show),
      ),
    );
  }

  Widget _banner(String title, String? id, AdOptions options) {
    final enabled = AppAds.shouldShowBannerAd(context, mode: .test);
    final event = _events[id];
    final size = options.size;
    return TileGroup(
      children: [
        ListTile(
          title: Text(title),
          subtitle: Text(_status(id, enabled: enabled)),
        ),
        if (enabled &&
            GroMorePlatformConfig.isValidId(id) &&
            size != null &&
            event?.type != .closed &&
            event?.type != .error)
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: size.width.toDouble(),
                height: size.height.toDouble(),
                child: AppAds.instance.buildBanner(
                  context,
                  options,
                  (_) => const Center(child: Text('Waiting for ad…')),
                  mode: .test,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _status(String? id, {required bool enabled}) {
    if (!GroMorePlatformConfig.isValidId(id)) return 'Missing or invalid placement ID';
    final event = _events[id];
    if (event != null) return event.diagnosticText;
    if (_lastRequestId == id) return '$id · ${_showingFullScreen ? 'Requesting…' : 'No ad callback'}';
    return enabled || _showingFullScreen ? '$id' : '$id · Unavailable';
  }
}
