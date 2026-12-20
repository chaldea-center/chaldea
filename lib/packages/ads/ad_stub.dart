import 'package:material_ui/material_ui.dart';

import './interface.dart';

/// Ad stub implementation for platforms that don't support ads
class AppAdImpl implements AppAdInterface {
  @override
  final bool supported = false;

  @override
  final bool supportBannerAd = false;

  @override
  final bool supportSplashAd = false;

  @override
  final bool supportInterstitialAd = false;

  @override
  bool get initialized => false;

  @override
  Future<void> init({AdRequestMode mode = .normal}) => Future.value();

  @override
  Future<void> initSplashAd() => Future.value();

  @override
  void openSplashStartupWindow() {}

  @override
  Future<void> finishSplashStartup() async {}

  @override
  void skipSplashForEntry() {}

  @override
  Future<void> showSplashAdIfAvailable({AdRequestMode mode = .normal}) => Future.value();

  @override
  Future<void> showInterstitialAd(String posId, {AdRequestMode mode = .normal}) => Future.value();

  @override
  Widget buildBanner(
    BuildContext context,
    AdOptions options,
    WidgetBuilder? placeholder, {
    AdRequestMode mode = .normal,
  }) {
    return placeholder?.call(context) ?? const SizedBox.shrink();
  }

  @override
  Widget? buildSplash(BuildContext context, AdOptions options) {
    return null;
  }

  @override
  void setAdEventListener(AdEventCallback? callback) {}

  @override
  Future<bool?> requestAttPermission() => Future.value(null);
}
