import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/packages/js_engine/js_engine.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/url.dart';
import 'package:chaldea/widgets/custom_dialogs.dart';

abstract final class GlpkEngineErrorDialog {
  static Future<void> show(BuildContext? context, JsEngineLoadException error) async {
    final title = 'GLPK · ${S.current.error}';
    if (context == null || !context.mounted) {
      await EasyLoading.showToast('$title\n$error');
      return;
    }
    final windowsDllError =
        PlatformU.isWindows &&
        error.script == null &&
        error.cause.toString().contains("Failed to load dynamic library 'quickjs_c_bridge.dll'");
    await SimpleConfirmDialog(
      title: Text(title),
      content: SelectableText(windowsDllError ? '${S.current.invalid_startup_path_info}\n\n$error' : '$error'),
      actions: [
        if (windowsDllError)
          TextButton(
            onPressed: () => launch(ChaldeaUrl.doc('install#releases')),
            child: Text('${S.current.redownload} Chaldea (Windows ZIP)'),
          ),
      ],
      showCancel: false,
      scrollable: true,
    ).showDialog(context);
  }
}
