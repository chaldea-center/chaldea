import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/widgets/widgets.dart';

class ReportWebCapture {
  static const _api = 'window.chaldeaReportCapture';
  static const _chunkLength = 256 * 1024;
  static const _maxBase64Length = 32 * 1024 * 1024;
  static const _timeout = Duration(seconds: 60);
  static const _jpegSignature = <int>[0xFF, 0xD8, 0xFF];

  static Future<Uint8List> capture(WebViewController controller, {required double pixelRatio}) async {
    final id = DateTime.now().microsecondsSinceEpoch;
    final clock = Stopwatch()..start();
    try {
      final result = await _evaluate(
        controller,
        '$_api?.start($id, $pixelRatio, ${PlatformU.isMacOS}, ${PlatformU.isIOS}) ?? "unavailable"',
        clock,
      );
      if (result != 'started') throw StateError('Report capture could not start: $result');
      String status = await _evaluate(controller, '$_api?.status($id) ?? "unavailable"', clock);
      while (status == 'pending') {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        status = await _evaluate(controller, '$_api?.status($id) ?? "unavailable"', clock);
      }

      final length = status.startsWith('ready:') ? int.tryParse(status.substring(6)) : null;
      if (length == null || length <= 0 || length > _maxBase64Length || length % 4 != 0) {
        throw StateError('Report capture did not provide a valid image');
      }
      final builder = BytesBuilder(copy: false);
      for (int offset = 0; offset < length; offset += _chunkLength) {
        final chunk = await _evaluate(controller, '$_api?.read($id, $offset) ?? ""', clock);
        final remaining = length - offset;
        if (chunk.length != (remaining < _chunkLength ? remaining : _chunkLength)) {
          throw const FormatException('Incomplete report image');
        }
        builder.add(base64Decode(chunk));
      }

      final bytes = builder.takeBytes();
      if (bytes.length < _jpegSignature.length ||
          !listEquals(bytes.sublist(0, _jpegSignature.length), _jpegSignature)) {
        throw const FormatException('Invalid report image');
      }
      return bytes;
    } finally {
      unawaited(controller.runJavaScript('void $_api?.clear($id)').catchError((Object _) {}));
    }
  }

  static Future<String> _evaluate(WebViewController controller, String expression, Stopwatch clock) async {
    final remaining = _timeout - clock.elapsed;
    if (remaining <= Duration.zero) throw TimeoutException('Report capture timed out');
    final value = await controller.runJavaScriptReturningResult(expression).timeout(remaining);
    if (value is! String) throw const FormatException('Unexpected report capture response');
    // Android returns the JSON-quoted JavaScript string. WebKit returns the string itself.
    return value.startsWith('"') ? jsonDecode(value) as String : value;
  }
}

class ReportWebActions extends StatefulWidget {
  const ReportWebActions({super.key, required this.controller, this.viewportWidth});

  static const tabletViewportWidth = 768;

  final WebViewController controller;
  final ValueNotifier<int?>? viewportWidth;

  @override
  State<ReportWebActions> createState() => _ReportWebActionsState();
}

enum _ReportViewportPreset {
  device(null, Icons.devices_outlined),
  phone(390, Icons.phone_iphone),
  tablet(ReportWebActions.tabletViewportWidth, Icons.tablet_mac),
  desktop(1024, Icons.desktop_windows_outlined);

  const _ReportViewportPreset(this.width, this.icon);

  final int? width;
  final IconData icon;
}

class _ReportWebActionsState extends State<ReportWebActions> {
  bool _capturing = false;

  Future<void> _capture() async {
    if (_capturing) return;
    setState(() => _capturing = true);
    try {
      final bytes = await ReportWebCapture.capture(
        widget.controller,
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
      );
      if (mounted) {
        await ImageActions.showSaveShare(context: context, data: bytes, defaultFilename: 'fgo-chaldea-report-web.jpg');
      }
    } catch (e, s) {
      logger.e('Web report screenshot failed', e, s);
      if (mounted) EasyLoading.showError(S.current.error);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewportWidth = widget.viewportWidth;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (viewportWidth != null)
          ValueListenableBuilder<int?>(
            valueListenable: viewportWidth,
            builder: (context, width, _) {
              final selected = _ReportViewportPreset.values.firstWhere(
                (preset) => preset.width == width,
                orElse: () => _ReportViewportPreset.device,
              );
              return PopupMenuButton<_ReportViewportPreset>(
                tooltip: S.current.screen_size,
                icon: Icon(selected.icon),
                enabled: !_capturing,
                initialValue: selected,
                onSelected: (preset) => viewportWidth.value = preset.width,
                itemBuilder: (context) => [
                  for (final preset in _ReportViewportPreset.values)
                    PopupMenuItem(
                      value: preset,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(preset.icon),
                        title: Text(preset.width == null ? S.current.general_default : '${preset.width} px'),
                      ),
                    ),
                ],
              );
            },
          ),
        IconButton(
          tooltip: S.current.screenshots,
          onPressed: _capturing ? null : _capture,
          icon: _capturing
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.screenshot_outlined),
        ),
      ],
    );
  }
}
