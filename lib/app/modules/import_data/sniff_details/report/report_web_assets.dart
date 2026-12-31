import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:webview_flutter/webview_flutter.dart';

import 'package:chaldea/app/tools/icon_cache_manager.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/utils.dart';

/// Serves Atlas images from the app's icon cache to the report WebView.
/// On a miss, let DioE fetch the image with the app Referer before the WebView tries.
class ReportWebAssets {
  ReportWebAssets(this.controller);

  final WebViewController controller;
  final Map<String, Future<String?>> _pendingDownloads = {};
  static const _chunkLength = 256 * 1024;

  Future<void> attach() {
    return controller.addJavaScriptChannel(
      'ChaldeaAssets',
      onMessageReceived: (message) => unawaited(handle(message.message)),
    );
  }

  Future<void> handle(String message) async {
    final Object? event;
    try {
      event = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (event case {'id': final int id, 'url': final String url}) {
      await _resolve(id, url);
    }
  }

  Future<void> _resolve(int id, String url) async {
    String? data;
    try {
      if (Atlas.isAtlasAsset(url)) {
        data = await _readCached(url) ?? await _pendingDownloads.putIfAbsent(url, () => _downloadAndRead(url));
      }
    } catch (error, stack) {
      logger.e('Failed to load report image', error, stack);
    }
    if (data == null) {
      await _call('window.__chaldeaAssets?.miss($id)');
      return;
    }
    for (int offset = 0; offset < data.length; offset += _chunkLength) {
      final end = min(offset + _chunkLength, data.length);
      await _call('window.__chaldeaAssets?.chunk($id, ${jsonEncode(data.substring(offset, end))})');
    }
    await _call('window.__chaldeaAssets?.finish($id)');
  }

  Future<String?> _readCached(String url) async {
    final path = AtlasIconLoader.i.atlasUrlToFp(url);
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return 'data:${_mimeOf(url)};base64,${base64Encode(bytes)}';
  }

  static String _mimeOf(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.jpg') || path.endsWith('.jpeg')) return 'image/jpeg';
    if (path.endsWith('.webp')) return 'image/webp';
    return 'image/png';
  }

  Future<String?> _downloadAndRead(String url) async {
    try {
      final path = await AtlasIconLoader.i.download(url, singleAttemptTimeout: const Duration(seconds: 6));
      return path == null ? null : await _readCached(url);
    } finally {
      _pendingDownloads.remove(url);
    }
  }

  Future<void> _call(String script) async {
    try {
      await controller.runJavaScript(script);
    } catch (error, stack) {
      logger.e('Report asset bridge failed', error, stack);
    }
  }
}
