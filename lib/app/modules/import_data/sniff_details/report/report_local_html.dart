import 'dart:async';
import 'dart:io';

import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/url.dart';
import 'package:chaldea/widgets/widgets.dart';

class ReportLocalHtml {
  ReportLocalHtml._(this._file);

  final File _file;

  static Future<ReportLocalHtml> write({required String tempDir, required int userId, required String html}) async {
    final directory = Directory(p.join(tempDir, 'web_report', userId.toString()));
    await directory.create(recursive: true);
    final path = p.join(directory.path, 'chaldea-report-${const Uuid().v4()}.html');
    final partial = File('$path.part');
    try {
      // Publish only complete HTML and give each report a stable path for browser reloads.
      await partial.writeAsString(html, flush: true);
      return ReportLocalHtml._(await partial.rename(path));
    } catch (_) {
      try {
        await partial.delete();
      } on FileSystemException {
        // The write may have failed before the partial file was created.
      }
      rethrow;
    }
  }

  Future<bool> exists() => _file.exists();

  Future<bool> open() => openFile(_file.path);
}

class ReportLocalHtmlView extends StatefulWidget {
  const ReportLocalHtmlView({super.key, required this.userId, required this.html, required this.openOnReady});

  final int userId;
  final String html;
  final bool openOnReady;

  @override
  State<ReportLocalHtmlView> createState() => _ReportLocalHtmlViewState();
}

class _ReportLocalHtmlViewState extends State<ReportLocalHtmlView> {
  ReportLocalHtml? _snapshot;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare(open: widget.openOnReady));
  }

  Future<void> _prepare({required bool open}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      var snapshot = _snapshot;
      if (snapshot == null || !await snapshot.exists()) {
        snapshot = await ReportLocalHtml.write(tempDir: db.paths.tempDir, userId: widget.userId, html: widget.html);
      }
      if (!mounted) return;
      _snapshot = snapshot;
      if (open && !await snapshot.open() && mounted) EasyLoading.showError(S.current.error);
    } catch (error, stack) {
      // File errors can include the account ID in the snapshot path.
      logger.e('Prepare local report failed', error.runtimeType, stack);
      if (mounted) EasyLoading.showError(S.current.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FilledButton.icon(
        onPressed: _busy ? null : () => _prepare(open: true),
        icon: const Icon(Icons.open_in_browser),
        label: Text(S.current.open_in_browser),
      ),
    );
  }
}
