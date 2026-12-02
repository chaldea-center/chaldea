import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:chaldea/app/modules/import_data/sniff_details/report/report_data.dart';
import 'package:chaldea/app/modules/import_data/sniff_details/report/report_share_codec.dart';
import 'package:chaldea/app/modules/import_data/sniff_details/report/report_view_data.dart';
import 'package:chaldea/app/modules/import_data/sniff_details/report/report_web_capture.dart';
import 'package:chaldea/app/modules/import_data/sniff_details/report/report_web_preview.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/language.dart';

void main() => ReportShareTests.register();

class ReportShareTests {
  static void register() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final vector = jsonDecode(File('test/app/modules/import_data/report/share_vector.json').readAsStringSync()) as Map;
    final url = Uri.parse(vector['url'] as String);
    final payload = vector['payload'] as Map<String, Object?>;

    test('reads the shared vector and round-trips using fresh nonces', () {
      expect(ReportShareCodec.decode(url), payload);
      final first = ReportShareCodec.encode(payload, url);
      final second = ReportShareCodec.encode(payload, url);
      expect(first.fragment, isNot(second.fragment));
      expect(ReportShareCodec.decode(first), payload);
      expect(ReportShareCodec.decode(second), payload);
      expect(ReportShareCodec.decode(first.replace(path: '/view/chaldea-report.html')), payload);
    });

    test('rejects wrong page, version, unknown key, duplicate parameters and tampered data', () {
      final data = Uri.splitQueryString(url.fragment)['d']!;
      final wire = base64Url.decode(base64Url.normalize(data))..[12] ^= 1;
      final tampered = base64Url.encode(wire).replaceAll('=', '');
      for (final invalid in [
        url.replace(path: '/view/gacha/'),
        url.replace(fragment: url.fragment.replaceFirst('v=1', 'v=2')),
        url.replace(fragment: url.fragment.replaceFirst('kid=k1', 'kid=unknown')),
        url.replace(fragment: '${url.fragment}&v=1'),
        url.replace(fragment: url.fragment.replaceFirst(data, tampered)),
      ]) {
        expect(() => ReportShareCodec.decode(invalid), throwsFormatException);
      }
      expect(() => ReportShareCodec.encode({...payload, 'lang': 'es'}, url), throwsFormatException);
      expect(() => ReportShareCodec.encode({...payload, 'padding': 'a' * 32768}, url), throwsFormatException);
    });

    test('limits new share URLs to 4000 characters and opens legacy links on either route', () {
      final base = url.replace(queryParameters: {'padding': 'a'});
      final length = ReportShareCodec.encode(payload, base).toString().length;
      final atLimit = base.replace(queryParameters: {'padding': 'a' * (4000 - length + 1)});
      final link = ReportShareCodec.encode(payload, atLimit);
      expect(link.toString().length, 4000);
      expect(ReportShareCodec.decode(link), payload);

      final overLimit = atLimit.replace(queryParameters: {'padding': '${atLimit.queryParameters['padding']}a'});
      expect(() => ReportShareCodec.encode(payload, overLimit), throwsA(isA<ReportShareSizeException>()));

      final legacyLink = link.replace(queryParameters: {'padding': 'a' * (4096 - length + 1)});
      expect(legacyLink.toString().length, 4096);
      expect(ReportShareCodec.decode(legacyLink), payload);
      expect(
        ReportShareCodec.decode(legacyLink.replace(host: 'cn.chaldea.center', path: '/view/chaldea-report.html')),
        payload,
      );
      expect(() => ReportShareCodec.decode(legacyLink.replace(query: '${legacyLink.query}a')), throwsFormatException);
      expect(
        () => ReportShareCodec.encode({...payload, 'padding': 'a' * 32768}, url),
        throwsA(isA<ReportShareSizeException>()),
      );
    });

    test('masks friend codes without changing length', () {
      for (final (code, mask) in [
        ('', ''),
        ('1', '*'),
        ('1234', '1***'),
        ('12345', '12*45'),
        ('123456', '12**56'),
        ('1234567', '123*567'),
        ('123456789', '123***789'),
        ('123456789012', '123******012'),
      ]) {
        expect(ChaldeaReportViewData.maskFriendCode(code), mask);
      }
    });

    test('keeps the report layout optional and restores it from local settings', () {
      final settings = LocalSettings.fromJson({});
      expect(settings.display.chaldeaReportLayout, isNull);
      settings.display.chaldeaReportLayout = 'companion-album';
      final saved = jsonDecode(jsonEncode(settings)) as Map<String, dynamic>;
      expect(saved['display']['chaldeaReportLayout'], 'companion-album');
      expect(LocalSettings.fromJson(saved).display.chaldeaReportLayout, 'companion-album');
    });

    test('injects distinct reports into a shared template without exposing markup', () async {
      final bundle = _ReportTemplateBundle();
      final preview = ReportWebPreview(bundle);
      final first = {
        ...payload,
        'master': {'name': '立香 </script> <script>unexpected</script>'},
      };
      final pages = await Future.wait([
        preview.render(first, prefs: {'layout': 'companion-album'}, atlasProxy: (api: true, assets: false)),
        preview.render(
          payload,
          prefs: {'layout': 'unknown-layout', 'extra': '</script>'},
          atlasProxy: (api: false, assets: true),
        ),
      ]);

      expect(bundle.reads, 1);
      expect(pages[0], isNot(contains('unexpected')));
      for (final (index, expected) in [first, payload].indexed) {
        expect(
          pages[index],
          contains('window.__CHALDEA_PREFS__ = ${index == 0 ? '{"layout":"companion-album"}' : '{}'};'),
        );
        expect(pages[index], contains('name="chaldea-atlas-proxy" content="${index == 0 ? 'api' : 'assets'}"'));
        final element = RegExp(r'<script type="application/octet-stream">([^<]+)</script>').firstMatch(pages[index]);
        expect(jsonDecode(utf8.decode(base64Url.decode(element!.group(1)!))), expected);
      }
    });

    test('retries after a missing asset or invalid template', () async {
      final bundle = _ReportTemplateBundle()..template = null;
      final preview = ReportWebPreview(bundle);
      await expectLater(preview.render(payload), throwsFlutterError);
      bundle.template = '<script></script>';
      await expectLater(preview.render(payload), throwsFormatException);
      bundle.template = '${_ReportTemplateBundle.valid}${_ReportTemplateBundle.valid}';
      await expectLater(preview.render(payload), throwsFormatException);
      bundle.template = _ReportTemplateBundle.valid;
      expect(await preview.render(payload), isNot(contains('__CHALDEA_PAYLOAD_B64__')));
      expect(bundle.reads, 4);
    });

    test('reads complete JPEG bytes from Android and WebKit results', () async {
      final bytes = Uint8List(220 * 1024)..setAll(0, [0xFF, 0xD8, 0xFF]);
      for (final quoted in [true, false]) {
        final controller = _ReportCaptureController(base64Encode(bytes), quoted: quoted);
        expect(await ReportWebCapture.capture(controller, pixelRatio: 2), bytes);
        expect(controller.chunksRead, 2);
        expect(controller.cleared, isTrue);
      }
      final incomplete = _ReportCaptureController(base64Encode(bytes), quoted: true, truncated: true);
      await expectLater(ReportWebCapture.capture(incomplete, pixelRatio: 2), throwsFormatException);
      expect(incomplete.cleared, isTrue);
    });

    test('rejects report projection when old data is removed', () async {
      await S.load(const Locale('en'));
      final filters = db.settings.filters;
      final original = filters.removeOldDataRegion;
      addTearDown(() => filters.removeOldDataRegion = original);
      filters.removeOldDataRegion = Region.jp;
      final report = FgoAnnualReportData(
        mstData: MasterDataManager(),
        region: Region.jp,
        userGame: UserGameEntity(),
        serverTime: null,
      );
      expect(FgoAnnualReportData.blockingReasons(null), contains(S.current.chaldea_report_blocked_old_data));
      expect(() => ChaldeaReportViewData.fromReport(report), throwsStateError);
    });

    test('projects native totals, warnings, and a single companion for both roles', () {
      final mstData = MasterDataManager()
        ..updateCache({
          'updated': {
            'userSvt': [
              {
                'id': 7,
                'svtId': 100100,
                'lv': 120,
                'treasureDeviceLv1': 5,
                'transformVal': 1,
                'dispLimitCount': 1,
                'dispLimitCount2': 12,
              },
            ],
            'userSvtCollection': [
              {'svtId': 100100, 'friendshipRank': 16, 'friendshipExceedCount': 8},
            ],
            'userItem': [
              {'itemId': Items.greatLanternId, 'num': 2},
            ],
          },
        });
      final userGame = UserGameEntity(
        userId: 999,
        name: '[o]Ritsuka[g]',
        friendCode: '123456789',
        createdAt: DateTime.utc(2026, 11, 30, 7).millisecondsSinceEpoch ~/ 1000,
        pushUserSvtId: 7,
        favoriteUserSvtId: 7,
      );
      final collection = mstData.userSvtCollection[100100]!;
      final gacha = UserGachaEntity(gachaId: 555, num: 30);
      final unknownGacha = UserGachaEntity(gachaId: 999, num: 45);
      final originalMapping = db.gameData.mappingData;
      addTearDown(() => db.gameData.mappingData = originalMapping);
      db.gameData.mappingData = MappingData(
        questNames: {'試験クエスト': MappingBase(cn: '测试关卡', na: 'Test Quest')},
      );
      final bondEquips = {
        9999911: CraftEssence(id: 9999911, name: 'Contracted', bondEquipOwner: 100100),
        9999912: CraftEssence(id: 9999912, name: 'Uncontracted', bondEquipOwner: 100200),
      };
      db.gameData.craftEssencesById.addAll(bondEquips);
      addTearDown(() => bondEquips.keys.forEach(db.gameData.craftEssencesById.remove));
      final quest = Quest(id: 900001, name: '試験クエスト');
      final userQuest = UserQuestEntity(questId: quest.id, clearNum: 3, questPhase: 1, challengeNum: 5);
      final report = FgoAnnualReportData(mstData: mstData, region: Region.na, userGame: userGame, serverTime: null)
        ..curYear = 2026
        ..totalLogin = 2
        ..curSsrTdLv = 5
        ..ownedSvtCollections = {collection.svtId: collection}
        ..regionReleasedPlayableSvtIds = [100100, 100200]
        ..ownedSvtCollectionByClass = {SvtClass.saber: 1}
        ..bond15SvtCollections = {collection.svtId: collection}
        ..regionReleasedBondEquipIds = bondEquips.keys.toList()
        ..bondEquipHistoryByYear = {
          2025: [UserServantEntity(svtId: 9999912)],
          2026: [UserServantEntity(svtId: 9999911), UserServantEntity(svtId: 9999912)],
        }
        ..usedLanternSvt = [collection]
        ..luckyBagGachas = [gacha, ...List.generate(10, (index) => UserGachaEntity(gachaId: 600 + index, num: 1))]
        ..userStoneGachas = {gacha.gachaId: gacha, unknownGacha.gachaId: unknownGacha}
        ..mostPullGachas = [unknownGacha, gacha]
        ..mostPullGachasThisYear = [gacha]
        ..mostClearFreeQuests = [(quest: quest, userQuest: userQuest, count: 3)]
        ..summonPullCount = 75
        ..summonSsrRate = double.infinity
        ..errors = [
          const ErrorDetail(.unknownGacha),
          const ErrorDetail(.shop),
          const ErrorDetail(.appVer, requiredAppVer: '2.7.0'),
          const ErrorDetail(.gameData, dataTimestamp: 1795705200),
        ];
      final data = ChaldeaReportViewData.fromReport(
        report,
        language: Language.es,
        now: DateTime.utc(2026, 12, 1, 7),
      ).toJson();
      final master = data['master'] as Map;
      final svt = (data['svts'] as List).single as Map;
      final gachas = data['gachas'] as Map;
      expect(data['lang'], 'en');
      expect(master, containsPair('name', 'Ritsuka'));
      expect(master, containsPair('ageDays', 1));
      expect(master, containsPair('friendCodeMasked', '123***789'));
      expect(master, isNot(contains('userId')));
      expect(master, isNot(contains('friendCode')));
      expect(svt, containsPair('userSvtId', master['pushUserSvtId']));
      expect(svt, containsPair('userSvtId', master['favoriteUserSvtId']));
      expect(svt, containsPair('dispLimitCount', 12));
      expect(svt, containsPair('tdLv', 5));
      expect(svt, containsPair('bondLv', 16));
      expect(svt, containsPair('maxBondLv', 18));
      expect(data['svtCollections'], containsPair('ssrTdLvSum', 5));
      final bonds = data['bonds'] as Map;
      expect(bonds['releasedBondEquipCount'], 1);
      expect(bonds['ceThisYear'], 1);
      expect(bonds['ceByYear'], [
        {'year': 2026, 'count': 1},
      ]);
      expect((data['items'] as Map)['greatLantern'], {'used': 3, 'owned': 2});
      expect(gachas['ssrRate'], 0);
      expect(gachas['luckyGrade'], 'veryUnlucky');
      expect(gachas['luckyBagCount'], 11);
      expect(gachas.containsKey('luckyBags'), isFalse);
      expect(gachas['pulls'], 75);
      expect(gachas.containsKey('hasUnknownGacha'), isFalse);
      expect((gachas['top'] as List).first, containsPair('gachaId', unknownGacha.gachaId));
      expect((gachas['topThisYear'] as List).single, containsPair('num', 30));
      expect(data['warnings'], [
        {'type': 'unknownGacha'},
        {'type': 'shop'},
        {
          'type': 'appVer',
          'params': {'requiredAppVer': '2.7.0'},
        },
        {
          'type': 'gameData',
          'params': {'dataTimestamp': 1795705200},
        },
      ]);
      report.errors.add(const ErrorDetail(.gacha));
      expect(ChaldeaReportViewData.fromReport(report).toJson().containsKey('gachas'), isTrue);
      report.userStoneGachas.clear();
      expect(ChaldeaReportViewData.fromReport(report).toJson().containsKey('gachas'), isFalse);
      final questData = ((data['quests'] as Map)['free'] as List).single as Map;
      expect(questData['name'], 'Test Quest');
      expect(questData['names'], {'ja': '試験クエスト', 'zh': '测试关卡', 'en': 'Test Quest'});
      expect(questData['successNum'], 3);
      expect(questData['failNum'], 2);
      expect(jsonEncode(data), isNot(contains('123456789')));
    });
  }
}

class _ReportCaptureController extends Fake implements WebViewController {
  final String encoded;
  final bool quoted;
  final bool truncated;
  int chunksRead = 0;
  bool cleared = false;

  _ReportCaptureController(this.encoded, {required this.quoted, this.truncated = false});

  @override
  Future<Object> runJavaScriptReturningResult(String script) async {
    final String result;
    if (script.contains('.start(')) {
      result = 'started';
    } else if (script.contains('.status(')) {
      result = 'ready:${encoded.length}';
    } else {
      final offset = int.parse(RegExp(r'\.read\(\d+, (\d+)\)').firstMatch(script)!.group(1)!);
      chunksRead++;
      final end = (offset + 256 * 1024).clamp(0, encoded.length);
      result = truncated ? '' : encoded.substring(offset, end);
    }
    return quoted ? jsonEncode(result) : result;
  }

  @override
  Future<void> runJavaScript(String script) async {
    cleared = script.contains('.clear(');
  }
}

class _ReportTemplateBundle extends CachingAssetBundle {
  static const valid =
      '<script>window.__CHALDEA_PREFS__ = /*__CHALDEA_PREFS__*/{};</script>'
      '<meta name="chaldea-atlas-proxy" content="__CHALDEA_ATLAS_PROXY__">'
      '<script type="application/octet-stream">__CHALDEA_PAYLOAD_B64__</script>';

  String? template = valid;
  int reads = 0;

  @override
  Future<ByteData> load(String key) async {
    expect(key, ReportWebPreview.assetPath);
    reads++;
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(template ?? (throw FlutterError('Missing asset')))));
  }
}
