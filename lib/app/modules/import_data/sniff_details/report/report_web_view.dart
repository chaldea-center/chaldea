import 'dart:convert';

import 'package:chaldea/app/modules/common/web_page.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/widgets/widgets.dart';

import 'report_web_assets.dart';
import 'report_web_capture.dart';
import 'report_web_preview.dart';

class ReportWebView extends StatelessWidget {
  const ReportWebView({super.key, required this.html, required this.actions, required this.viewportWidth});

  final String html;
  final List<Widget> actions;
  final ValueNotifier<int?> viewportWidth;

  @override
  Widget build(BuildContext context) {
    return WebViewPage.html(
      html: html,
      configureHtmlController: (controller) async {
        await controller.addJavaScriptChannel(
          'ChaldeaReport',
          onMessageReceived: (message) {
            if (context.mounted) _onReportMessage(message.message);
          },
        );
        await ReportWebAssets(controller).attach();
      },
      title: S.current.chaldea_report_title,
      darkMode: false,
      actions: actions,
      viewportWidth: viewportWidth,
      htmlAction: (controller) => ReportWebActions(controller: controller, viewportWidth: viewportWidth),
    );
  }

  void _onReportMessage(String message) {
    final Object? event;
    try {
      event = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (event case {'type': 'layoutChanged', 'layout': final String layout}) {
      if (!ReportWebPreview.layoutIds.contains(layout) || db.settings.display.chaldeaReportLayout == layout) return;
      db.settings.display.chaldeaReportLayout = layout;
      db.notifySettings();
    }
  }
}
