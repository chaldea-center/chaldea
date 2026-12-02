import 'dart:convert';

import 'package:flutter/services.dart';

class ReportWebPreview {
  ReportWebPreview(this._bundle);

  static const assetPath = 'res/web/chaldea-report.html';
  static const _placeholder = '__CHALDEA_PAYLOAD_B64__';
  static const _atlasProxyPlaceholder = '__CHALDEA_ATLAS_PROXY__';
  // The comment keeps the template valid JavaScript before injection.
  static const _prefsPlaceholder = '/*__CHALDEA_PREFS__*/{}';
  static const layoutIds = {'master-portrait', 'chaldea-star-chart', 'companion-album'};
  static final asset = ReportWebPreview(rootBundle);

  final AssetBundle _bundle;
  Future<String>? _template;

  Future<String> render(
    Map<String, Object?> data, {
    Map<String, Object?> prefs = const {},
    ({bool api, bool assets}) atlasProxy = (api: false, assets: false),
  }) async {
    final pending = _template ??= _loadTemplate();
    final String template;
    try {
      template = await pending;
    } catch (_) {
      if (identical(_template, pending)) _template = null;
      rethrow;
    }
    final payload = base64Url.encode(utf8.encode(jsonEncode(data)));
    final proxyFlags = [if (atlasProxy.api) 'api', if (atlasProxy.assets) 'assets'].join(' ');
    return template
        .replaceFirst(_placeholder, payload)
        .replaceFirst(_atlasProxyPlaceholder, proxyFlags)
        .replaceFirst(_prefsPlaceholder, _encodePrefs(prefs));
  }

  /// Keeps only known preferences and escapes characters that could end the inline script.
  static String _encodePrefs(Map<String, Object?> prefs) {
    final layout = prefs['layout'];
    final safe = <String, Object?>{if (layout is String && layoutIds.contains(layout)) 'layout': layout};
    return jsonEncode(
      safe,
    ).replaceAll('<', r'\u003c').replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');
  }

  Future<String> _loadTemplate() async {
    final template = await _bundle.loadString(assetPath, cache: false);
    for (final placeholder in [_placeholder, _atlasProxyPlaceholder, _prefsPlaceholder]) {
      final first = template.indexOf(placeholder);
      if (first < 0 || first != template.lastIndexOf(placeholder)) {
        throw FormatException('Expected one report template placeholder: $placeholder');
      }
    }
    return template;
  }
}
