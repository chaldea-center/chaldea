import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pointycastle/export.dart';

class ReportShareSizeException extends FormatException {
  const ReportShareSizeException(super.message);
}

class ReportShareCodec {
  const ReportShareCodec._();

  static const page = 'chaldea-report';
  static const version = 1;
  static const path = '/view/$page/';
  static const _kid = 'k1';
  static const _nonceLength = 12;
  static const _tagLength = 16;
  static const _maxJsonBytes = 32768;
  static const _maxShareUrlLength = 4000;
  static const _maxLegacyUrlLength = 4096;

  // These keys are public. Keep them in sync with the browser decoder and retain old keys for existing URLs.
  static const _keys = {_kid: '5c2d59e68747cd734785aa9737284efcb6c63817fe5e3695e2027e70fa72dba7'};

  static Uri encode(Map<String, Object?> report, Uri base) {
    _checkPage(base);
    _checkEnvelope(report);
    final bytes = utf8.encode(jsonEncode(report));
    if (bytes.length > _maxJsonBytes) throw const ReportShareSizeException('Report JSON is too large');

    final random = Random.secure();
    final nonce = Uint8List.fromList(List.generate(_nonceLength, (_) => random.nextInt(256)));
    final compressed = GZipEncoder().encodeBytes(bytes);
    final encrypted = _cipher(true, _kid, nonce).process(compressed);
    final data = base64Url.encode([...nonce, ...encrypted]).replaceAll('=', '');
    final uri = base.replace(fragment: 'v=$version&kid=$_kid&d=$data');
    if (uri.toString().length > _maxShareUrlLength) throw const ReportShareSizeException('Report link is too long');
    return uri;
  }

  static Map<String, Object?> decode(Uri uri) {
    _checkPage(uri);
    // Legacy links use the canonical route's budget even if shared through an alias.
    final canonicalUri = uri.replace(host: uri.host == 'cn.chaldea.center' ? 'chaldea.center' : null, path: path);
    if (canonicalUri.toString().length > _maxLegacyUrlLength) throw const FormatException('Report link is too long');
    final params = Uri.splitQueryString(uri.fragment);
    if (params.length != 3 || uri.fragment.split('&').length != 3 || params['v'] != '$version') {
      throw const FormatException('Invalid report fragment');
    }
    final kid = params['kid'];
    final data = params['d'];
    if (kid == null || !_keys.containsKey(kid) || data == null || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(data)) {
      throw const FormatException('Invalid report key or data');
    }

    final bytes = base64Url.decode(base64Url.normalize(data));
    if (bytes.length <= _nonceLength + _tagLength || base64Url.encode(bytes).replaceAll('=', '') != data) {
      throw const FormatException('Invalid report data');
    }
    try {
      final nonce = Uint8List.sublistView(bytes, 0, _nonceLength);
      final encrypted = Uint8List.sublistView(bytes, _nonceLength);
      final compressed = _cipher(false, kid, nonce).process(encrypted);
      final json = GZipDecoder().decodeBytes(
        compressed,
        verify: true,
        throwOnError: true,
        maxOutputSize: _maxJsonBytes,
      );
      final report = jsonDecode(utf8.decode(json));
      _checkEnvelope(report);
      return report as Map<String, Object?>;
    } on Exception {
      throw const FormatException('Invalid or modified report link');
    }
  }

  static void _checkPage(Uri uri) {
    if (uri.path != path && uri.path != '/view/$page.html') throw const FormatException('Unknown report page');
  }

  static void _checkEnvelope(Object? report) {
    if (report is! Map<String, Object?> ||
        report['v'] != version ||
        report['page'] != page ||
        !const {'ja', 'zh', 'zh_Hant', 'en', 'ko'}.contains(report['lang']) ||
        !const {'jp', 'cn', 'tw', 'na', 'kr'}.contains(report['region'])) {
      throw const FormatException('Invalid report envelope');
    }
  }

  static GCMBlockCipher _cipher(bool encrypt, String kid, Uint8List nonce) {
    final key = _keys[kid]!;
    final bytes = Uint8List.fromList([
      for (int i = 0; i < key.length; i += 2) int.parse(key.substring(i, i + 2), radix: 16),
    ]);
    final aad = utf8.encode('chaldea|v=$version|kid=$kid|page=$page');
    return GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(bytes), _tagLength * 8, nonce, aad));
  }
}
