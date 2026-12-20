import 'dart:js_interop';
import 'dart:ui_web' as ui;

import 'package:flutter/foundation.dart';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import './interface.dart';

class AppAdImpl implements AppAdInterface {
  @override
  final bool supported = kIsWeb && false;

  @override
  late final bool supportBannerAd = supported;

  @override
  final bool supportSplashAd = false;

  @override
  final bool supportInterstitialAd = false;

  bool _initialized = false;

  @override
  bool get initialized => _initialized;

  @override
  Future<void> init({AdRequestMode mode = .normal}) async {
    if (initialized) return;
    if (supported) {
      _initialized = true;
    }
    return;
  }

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
    if (!_initialized) {
      return placeholder?.call(context) ?? const SizedBox.shrink();
    }
    final viewID = options.name;
    ui.platformViewRegistry.registerViewFactory(
      viewID,
      (int id) => web.HTMLIFrameElement()
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.border = 'none'
        ..srcdoc =
            '''
<amp-ad width="100vw" height="320"
     type="adsense"
     data-ad-client="ca-pub-1170355046794925"
     data-ad-slot="${options.webId}"
     data-auto-format="rspv"
     data-full-width="">
  <div overflow=""></div>
</amp-ad>         
 '''
                .toJS,
    );

    return SizedBox(
      // width: adBlockSize.width.toDouble(),
      // height: adBlockSize.height.toDouble(),
      child: HtmlElementView(viewType: viewID),
    );
  }

  @override
  Widget? buildSplash(BuildContext context, AdOptions options) {
    return null;
  }

  @override
  void setAdEventListener(AdEventCallback? callback) {
    // Ad events not supported on web platform
  }

  @override
  Future<bool?> requestAttPermission() => Future.value(null);
}
