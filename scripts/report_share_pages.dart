import 'dart:convert';
import 'dart:io';

class ReportSharePages {
  static const _source = 'res/web/chaldea-report.html';
  static const _defaultLanguage = '<html lang="en"';
  static const _markets = {
    'en': (host: 'chaldea.center', locale: 'en_US', description: 'A look back at a Fate/Grand Order journey.'),
    'zh': (host: 'cn.chaldea.center', locale: 'zh_CN', description: '回顾一段 FGO 旅程。'),
  };

  static void prepare() {
    final template = File(_source).readAsStringSync();
    final metadataSlot = RegExp(r'<!-- report-share-metadata -->\s*<title>[^<]+</title>');
    final slots = metadataSlot.allMatches(template).toList(growable: false);
    if (slots.length != 1 || !template.contains(_defaultLanguage)) {
      throw const FormatException('Expected one report share metadata slot and an English HTML template');
    }

    final slot = slots.single;
    const escape = HtmlEscape();
    for (final MapEntry(key: language, value: market) in _markets.entries) {
      final messages = File('web_views/src/i18n/messages/$language.json').readAsStringSync();
      final title = escape.convert(jsonDecode(messages)['chaldea_report_title'] as String);
      final description = escape.convert(market.description);
      final metadata =
          '''<title>$title</title>
    <meta name="description" content="$description" />
    <meta property="og:type" content="website" />
    <meta property="og:site_name" content="Chaldea" />
    <meta property="og:locale" content="${market.locale}" />
    <meta property="og:title" content="$title" />
    <meta property="og:description" content="$description" />
    <meta property="og:url" content="https://${market.host}/view/chaldea-report/" />
    <meta property="og:image" content="https://${market.host}/assets/res/img/launcher_icon/app_icon_rounded.png" />
    <meta property="og:image:type" content="image/png" />
    <meta property="og:image:width" content="1024" />
    <meta property="og:image:height" content="1024" />
    <meta property="og:image:alt" content="Chaldea Logo" />''';
      final page = template
          .replaceRange(slot.start, slot.end, metadata)
          .replaceFirst(_defaultLanguage, '<html lang="$language"');
      final output = File('build/report-share/$language/chaldea-report.html');
      output.parent.createSync(recursive: true);
      output.writeAsStringSync(page);
    }
  }
}
