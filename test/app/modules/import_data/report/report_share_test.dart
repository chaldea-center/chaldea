import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:chaldea/app/api/atlas.dart';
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
        ('1', '∗'),
        ('1234', '1∗∗∗'),
        ('12345', '12∗45'),
        ('123456', '12∗∗56'),
        ('1234567', '123∗567'),
        ('123456789', '123∗∗∗789'),
        ('123456789012', '123∗∗∗∗∗∗012'),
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

    test('reads all five append skills in plan order', () {
      final mstData = MasterDataManager()
        ..updateCache({
          'updated': {
            'userSvtAppendPassiveSkillLv': [
              {
                'userSvtId': 7,
                'appendPassiveSkillNums': [104, 100, 103, 101, 102],
                'appendPassiveSkillLvs': [9, 10, 8, 6, 7],
              },
            ],
          },
        });
      final servant = UserServantEntity(id: 7, svtId: 100100);
      expect(mstData.getSvtAppendSkillLvs(servant), [10, 6, 7, 8, 9]);
    });

    test('projects repeatable crown battles and part 2 Final Chapter pillar raids', () {
      const finalChapterEventId = 80593;
      QuestRelease raidAlive(int day, {int eventId = finalChapterEventId}) =>
          QuestRelease(type: .raidAlive, targetId: eventId, value: day);

      final game = db.gameData;
      final originalWars = game.wars;
      final originalConstants = game.constData;
      final originalQuestPhaseDetails = game.questPhaseDetails;
      addTearDown(() {
        game.wars = originalWars;
        game.constData = originalConstants;
        game.questPhaseDetails = originalQuestPhaseDetails;
      });
      game.constData = ConstGameData(sameQuestRemap: {101: 103, 102: 103});
      game.questPhaseDetails = {
        30201: BasicQuestPhaseDetail(questId: 302, phase: 1, classIds: [7, 2]),
        40101: BasicQuestPhaseDetail(questId: 401, phase: 1, classIds: [1]),
        50101: BasicQuestPhaseDetail(questId: 501, phase: 1, classIds: [2]),
        50102: BasicQuestPhaseDetail(questId: 501, phase: 2, classIds: [28]),
      };
      game.wars = {
        407: NiceWar(
          id: 407,
          eventId: finalChapterEventId,
          spots: [
            NiceSpot(
              id: 40712,
              mapId: 0,
              name: '',
              quests: [
                Quest(
                  id: 301,
                  spotId: 40712,
                  afterClear: .repeatLast,
                  flags: [.raid],
                  releaseConditions: [raidAlive(1)],
                  closedAt: 1,
                ),
                Quest(id: 303, spotId: 40712, flags: [.raid], releaseConditions: [raidAlive(1)]),
                Quest(id: 304, spotId: 40712, afterClear: .repeatLast, releaseConditions: [raidAlive(1)]),
                Quest(id: 305, spotId: 40712, afterClear: .repeatLast, flags: [.raid]),
                Quest(
                  id: 306,
                  spotId: 40712,
                  afterClear: .repeatLast,
                  flags: [.raid],
                  releaseConditions: [
                    raidAlive(1),
                    raidAlive(2, eventId: finalChapterEventId + 1),
                  ],
                ),
              ],
            ),
            NiceSpot(
              id: 40713,
              mapId: 0,
              name: '',
              quests: [
                Quest(
                  id: 302,
                  spotId: 40713,
                  afterClear: .repeatFirst,
                  flags: [.raid, .dropFirstTimeOnly],
                  releaseConditions: [raidAlive(1, eventId: finalChapterEventId + 1)],
                ),
                Quest(
                  id: 401,
                  spotId: 40713,
                  afterClear: .repeatLast,
                  flags: [.raid],
                  releaseConditions: [
                    QuestRelease(type: .date, targetId: 0, value: 2),
                    raidAlive(6),
                  ],
                  closedAt: 1,
                ),
              ],
            ),
            NiceSpot(
              id: 40714,
              mapId: 0,
              name: '',
              quests: [
                Quest(
                  id: 501,
                  spotId: 40714,
                  afterClear: .repeatLast,
                  phases: [2],
                  flags: [.raid],
                  releaseConditions: [raidAlive(8)],
                  closedAt: 1,
                ),
              ],
            ),
          ],
        ),
        8396: NiceWar(
          id: 8396,
          spots: [
            NiceSpot(
              id: 1,
              mapId: 0,
              name: '',
              quests: [
                Quest(id: 101, afterClear: .repeatLast, phases: [1]),
                Quest(id: 102, afterClear: .repeatLast, phases: [1]),
                Quest(id: 103, afterClear: .repeatLast, phases: [1]),
                Quest(id: 104, afterClear: .repeatFirst, phases: [1]),
                Quest(id: 105, phases: [1]),
                Quest(id: 106, afterClear: .repeatLast, phases: [1], phasesNoBattle: [1]),
              ],
            ),
          ],
        ),
        8413: NiceWar(
          id: 8413,
          spots: [
            NiceSpot(
              id: 2,
              mapId: 0,
              name: '',
              quests: [
                Quest(id: 201, afterClear: .repeatLast, phases: [1], flags: [.raid], closedAt: 1),
                Quest(id: 202, afterClear: .repeatLast, phases: [1], flags: [.dropFirstTimeOnly, .notRetrievable]),
              ],
            ),
          ],
        ),
      };
      final mstData = MasterDataManager();
      FgoAnnualReportData snapshot() =>
          FgoAnnualReportData(mstData: mstData, region: .jp, userGame: UserGameEntity(), serverTime: null);
      Map quests(FgoAnnualReportData report) =>
          ChaldeaReportViewData.fromReport(report, language: Language.en).toJson()['quests'] as Map;
      void addClears(Map<int, int> counts) => mstData.updateCache({
        'updated': {
          'userQuest': [
            for (final MapEntry(key: id, value: count) in counts.entries) {'questId': id, 'clearNum': count},
          ],
        },
      });

      expect(quests(snapshot()), isNot(contains('grandBattles')));
      expect(quests(snapshot()), isNot(contains('part2FinalChapterRaids')));
      addClears({301: 12, 302: 7, 303: 500, 304: 500, 305: 500, 306: 500, 401: 6});
      final finalOnly = quests(snapshot());
      expect(finalOnly, isNot(contains('grandBattles')));
      expect(finalOnly['part2FinalChapterRaids'], [
        {'raidDay': 6, 'clearNum': 6, 'classId': 1},
        {'raidDay': 1, 'clearNum': 19, 'classId': 7},
        {'raidDay': 8, 'clearNum': 0, 'classId': 28},
      ]);
      addClears({101: 19, 102: 18, 104: 4, 105: 500, 106: 500});
      final standard = quests(snapshot())['grandBattles'] as List;
      expect(standard.map((row) => row['warId']), [8396, 8406, 8399, 8404, 8407, 8405, 8398, 8402, 8403]);
      expect(standard.first, {'warId': 8396, 'clearNum': 23, 'classId': 1, 'kind': 'grand-duel'});
      expect(standard.skip(1).every((row) => row['clearNum'] == 0), isTrue);
      addClears({201: 8, 202: 10});
      final report = snapshot();
      expect(report.grandBattleClearCounts[8413], 9);
      mstData.userQuest.clear();
      expect(quests(report)['part2FinalChapterRaids'], hasLength(3));
      final withSubstitute = quests(report)['grandBattles'] as List;
      expect(withSubstitute.last, {'warId': 8413, 'clearNum': 9, 'classId': 1002, 'kind': 'grand-substitute'});
    });

    test('projects native totals, warnings, and a single companion for both roles', () {
      const mysticCodeId = 9999;
      const masterFigure = 'https://static.atlasacademy.io/JP/MasterFigure/equip99990.png';
      final mysticCodes = db.gameData.mysticCodes;
      final originalMysticCode = mysticCodes[mysticCodeId];
      addTearDown(() {
        if (originalMysticCode == null) {
          mysticCodes.remove(mysticCodeId);
        } else {
          mysticCodes[mysticCodeId] = originalMysticCode;
        }
      });
      mysticCodes[mysticCodeId] = MysticCode(
        id: mysticCodeId,
        name: '',
        detail: '',
        extraAssets: ExtraMCAssets(
          item: MCAssets(male: '', female: ''),
          masterFace: MCAssets(male: '', female: ''),
          masterFigure: MCAssets(male: masterFigure, female: ''),
        ),
        skills: [],
        expRequired: [],
      );
      final mstData = MasterDataManager()
        ..updateCache({
          'updated': {
            'userGame': [
              {
                'userId': 999,
                'qp': 1_987_654_320,
                'name': '[o]Ritsuka[g]',
                'friendCode': '123456789',
                'createdAt': DateTime.utc(2026, 11, 30, 7).millisecondsSinceEpoch ~/ 1000,
                'userEquipId': 8,
                'pushUserSvtId': 7,
                'favoriteUserSvtId': 7,
              },
            ],
            'userEquip': [
              {'id': 8, 'equipId': mysticCodeId},
            ],
            'userQuest': [
              {'questId': 4000709, 'clearNum': 1},
            ],
            'userSvtGrand': [
              {'grandGraphId': 10001, 'userSvtId': 7, 'svtId': 100100},
            ],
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
      final userGame = mstData.user!;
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
      const materialId = 100;
      final originalMaterial = db.gameData.items[materialId];
      db.gameData.items[materialId] = Item(id: materialId, icon: 'https://static.atlasacademy.io/JP/Items/6501.png');
      addTearDown(() {
        if (originalMaterial == null) {
          db.gameData.items.remove(materialId);
        } else {
          db.gameData.items[materialId] = originalMaterial;
        }
      });
      final quest = Quest(id: 900001, name: '試験クエスト');
      final userQuest = UserQuestEntity(questId: quest.id, clearNum: 3, questPhase: 1, challengeNum: 5);
      final report = FgoAnnualReportData(mstData: mstData, region: Region.na, userGame: userGame, serverTime: null)
        ..curYear = 2026
        ..totalLogin = 2
        ..curSsrTdLv = 5
        ..ownedSvtCollections = {collection.svtId: collection}
        ..regionReleasedPlayableSvtIds = [100100, 100200, 100300, 100400]
        ..regionReleasedPlayableSvtCountByClass = {SvtClass.saber: 2, SvtClass.EXTRA2: 1, SvtClass.unknown: 1}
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
        ..ownedLv100Count = 3
        ..ownedLv120Count = 2
        ..owned310Count = 4
        ..owned810Count = 1
        ..owned999Count = 6
        ..owned999AppendCount = 2
        ..stoneCount = 123
        ..quartzFragmentCount = 45
        ..summonTicketCount = 6
        ..consumedQp = 12_345_670_901
        ..consumedTopItems = {
          ItemBGType.gold: [(materialId, 500)],
        }
        ..mostClearFreeQuests = [(quest: quest, userQuest: userQuest, count: 3)]
        ..totalSummonPullCount = 86
        ..totalSummonSsrCount = 15
        ..friendPullCount = 120
        ..storyPullCount = 10
        ..unknownPullCount = unknownGacha.num
        ..unknownGachaCount = 1
        ..errors = [
          const ErrorDetail(.unknownGacha),
          const ErrorDetail(.shop),
          const ErrorDetail(.appVer, requiredAppVer: '2.7.0'),
          const ErrorDetail(.gameData, dataTimestamp: 1795705200),
        ];
      Map<String, Object?> project() =>
          ChaldeaReportViewData.fromReport(report, language: Language.es, now: DateTime.utc(2026, 12, 1, 7)).toJson();
      final data = project();
      expect(report.grand.slots.single, same(mstData.userSvtGrand[10001]));
      expect(report.masterEquip, same(mstData.userEquip[8]));
      mstData.datalist.clear();
      expect(project(), data);
      final master = data['master'] as Map;
      final svt = (data['svts'] as List).single as Map;
      final grandSupport = (data['grandSupports'] as List).single as Map;
      final gachas = data['gachas'] as Map;
      expect(data['lang'], 'en');
      expect(master, containsPair('name', 'Ritsuka'));
      expect(master, containsPair('ageDays', 1));
      expect(master, containsPair('friendCodeMasked', '123∗∗∗789'));
      expect(master, containsPair('magusGrade', 'pride'));
      expect(master, containsPair('figure', masterFigure));
      expect(master, containsPair('stone', 123));
      expect(master, containsPair('quartzFragment', 45));
      expect(master, containsPair('summonTicket', 6));
      expect(master, isNot(contains('userId')));
      expect(master, isNot(contains('friendCode')));
      expect(master.containsKey('equipId'), isFalse);
      expect(svt, containsPair('userSvtId', master['pushUserSvtId']));
      expect(svt, containsPair('userSvtId', master['favoriteUserSvtId']));
      expect(svt, containsPair('dispLimitCount', 12));
      expect(svt, containsPair('tdLv', 5));
      expect(svt, containsPair('bondLv', 16));
      expect(svt, containsPair('maxBondLv', 18));
      expect(grandSupport['grandGraphId'], 10001);
      expect((grandSupport['svt'] as Map)['userSvtId'], 7);
      expect(data['svtCollections'], containsPair('ssrTdLvSum', 5));
      final collections = data['svtCollections'] as Map;
      final classes = collections['byClass'] as List;
      expect(classes.map((entry) => entry['classId']), [1, 2, 3, 4, 5, 6, 7, 1004, 1005]);
      expect(classes.first, {'classId': 1, 'owned': 1, 'released': 2});
      expect(classes.last, {'classId': 1005, 'owned': 0, 'released': 2});
      expect(classes.fold<int>(0, (total, entry) => total + (entry['released'] as int)), collections['released']);
      expect(collections, containsPair('lv100', 3));
      expect(collections, containsPair('lv120', 2));
      expect(collections, containsPair('skillActive10', 4));
      expect(collections, containsPair('skillAll10', 1));
      expect(collections, containsPair('skillActive9', 6));
      expect(collections, containsPair('skillAll9', 2));
      final bonds = data['bonds'] as Map;
      expect(bonds['releasedCeCount'], 1);
      expect(bonds['lv15Plus'], 1);
      expect(bonds.containsKey('ceThisYear'), isFalse);
      expect(bonds.containsKey('svts'), isFalse);
      expect(bonds['byLv'], {'16': 1});
      expect(bonds['ceByYear'], {'2026': 1});
      final items = data['items'] as Map;
      final stock = items['byId'] as Map;
      expect(stock.keys, ['1', '1000', '1001', '7999']);
      expect(stock['1001'], {'owned': 2, 'used': 3});
      expect(stock['1'], {'owned': 1_987_654_320, 'used': 12_345_670_901});
      expect(items.containsKey('consumedQp'), isFalse);
      final consumedTop = (items['consumedTop'] as Map)['gold'] as List;
      expect(consumedTop.single, {'itemId': materialId, 'count': 500, 'iconId': 6501});
      expect(gachas['ssrRate'], 5.33);
      expect(gachas['luckyGrade'], 'grandLucky');
      expect(gachas['luckyBagCount'], 11);
      expect(gachas.containsKey('luckyBags'), isFalse);
      expect(gachas['pulls'], 86);
      expect(gachas['ssrs'], 15);
      expect(gachas['friendPulls'], 120);
      expect(gachas['limitedPulls'], 31);
      expect(gachas['storyPulls'], 10);
      expect(gachas['unknownPulls'], 45);
      expect(gachas.containsKey('hasUnknownGacha'), isFalse);
      expect((gachas['top'] as List).first, containsPair('gachaId', unknownGacha.gachaId));
      final yearPool = (gachas['topThisYear'] as List).single as Map;
      expect(yearPool, containsPair('pulls', 30));
      expect(yearPool, contains('imageId'));
      expect(yearPool.containsKey('banner'), isFalse);
      expect(data['warnings'], [
        {
          'type': 'unknownGacha',
          'params': {'count': 1},
        },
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
      final withGachaError = ChaldeaReportViewData.fromReport(report).toJson()['gachas'] as Map;
      expect(withGachaError['luckyGrade'], 'unknown');
      expect(ChaldeaReportViewData.fromReport(report).toJson().containsKey('gachas'), isTrue);
      report.userStoneGachas.clear();
      expect(ChaldeaReportViewData.fromReport(report).toJson().containsKey('gachas'), isTrue);
      report.friendPullCount = 0;
      expect(ChaldeaReportViewData.fromReport(report).toJson().containsKey('gachas'), isFalse);
      final questData = ((data['quests'] as Map)['free'] as List).single as Map;
      expect(questData.containsKey('name'), isFalse);
      expect(questData['names'], {'ja': '試験クエスト', 'zh': '测试关卡', 'en': 'Test Quest'});
      expect(questData['successNum'], 3);
      expect(questData['failNum'], 2);
      expect(jsonEncode(data), isNot(contains('123456789')));
    });

    test('counts upgrades per copy, shares append unlocks, and separates summon totals from the rate', () async {
      final appDir = await Directory.systemTemp.createTemp('chaldea-report-test-');
      addTearDown(() => appDir.delete(recursive: true));
      await db.initiateForTest(testAppPath: appDir.path);
      final originalGame = db.gameData;
      final cache = AtlasApi.cacheManager;
      final originalCreateDio = cache.createDio;
      addTearDown(() {
        db.gameData = originalGame;
        cache.createDio = originalCreateDio;
      });
      final openedAt = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch ~/ 1000;
      final closedAt = openedAt + 86400;
      final pools = [
        {'id': 21711, 'name': 'ストーリー召喚', 'type': 1, 'openedAt': openedAt, 'closedAt': closedAt},
        {'id': 555, 'name': '福袋', 'type': 7, 'openedAt': openedAt, 'closedAt': closedAt},
      ];
      cache.createDio = () => Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final data = options.uri.path.endsWith('/mstGacha.json') ? pools : const [];
              handler.resolve(
                Response<List<int>>(requestOptions: options, statusCode: 200, data: utf8.encode(jsonEncode(data))),
              );
            },
          ),
        );
      const servantId = 100100;
      const materialId = 6501;
      const coinId = 6502;
      final coin = Item(id: coinId, icon: '', background: .silver, type: .svtCoin);
      LvlUpMaterial cost(int qp, int amount) => LvlUpMaterial(
        qp: qp,
        items: [ItemAmount(itemId: materialId, amount: amount)],
      );
      db.gameData = GameData(
        items: {
          materialId: Item(id: materialId, icon: '', background: .gold),
          coinId: coin,
        },
        constData: ConstGameData(svtGrailCost: {5: {}}),
        servants: [
          Servant(
            id: servantId,
            collectionNo: 2,
            rarity: 5,
            appendPassive: [],
            coin: ServantCoin(item: coin, summonNum: 0),
            ascensionMaterials: {0: cost(100, 1)},
            skillMaterials: {1: cost(10, 2)},
            appendSkillMaterials: {1: cost(20, 3), 2: cost(30, 4)},
          ),
        ],
      );
      final data = MasterDataManager()
        ..updateCache({
          'updated': {
            'userGame': [
              {'userId': 1},
            ],
            'userLogin': [
              {'userId': 1, 'totalLoginCount': 1},
            ],
            'userSvt': [
              {'id': 1, 'svtId': servantId, 'lv': 10, 'limitCount': 1, 'skillLv1': 2, 'skillLv2': 1, 'skillLv3': 1},
              {'id': 2, 'svtId': servantId, 'lv': 10, 'limitCount': 1, 'skillLv1': 2, 'skillLv2': 1, 'skillLv3': 1},
              {'id': 3, 'svtId': servantId, 'lv': 1, 'skillLv1': 1, 'skillLv2': 1, 'skillLv3': 1},
            ],
            'userSvtCollection': [
              {'svtId': servantId, 'status': 2, 'totalGetNum': 3},
            ],
            'userSvtAppendPassiveSkill': [
              {
                'svtId': servantId,
                'unlockNums': [100],
              },
            ],
            'userSvtAppendPassiveSkillLv': [
              {
                'userSvtId': 1,
                'appendPassiveSkillNums': [100],
                'appendPassiveSkillLvs': [2],
              },
              {
                'userSvtId': 2,
                'appendPassiveSkillNums': [100],
                'appendPassiveSkillLvs': [3],
              },
            ],
            'userGacha': [
              {'gachaId': 1, 'num': 20},
              {'gachaId': 101, 'num': 1},
              {'gachaId': 21711, 'num': 14},
              {'gachaId': 555, 'num': 11},
              {'gachaId': 999, 'num': 7},
            ],
          },
        });

      final report = await FgoAnnualReportData.parse(mstData: data, region: .jp, serverTime: null, year: 2026);
      expect(report.consumedTopItems[ItemBGType.gold], [(materialId, 16)]);
      expect(report.consumedTopItems[ItemBGType.silver], [(coinId, 120)]);
      expect(report.consumedQp, 290);
      expect(report.friendPullCount, 20);
      expect(report.storyPullCount, 14);
      expect(report.unknownPullCount, 7);
      expect(report.unknownGachaCount, 1);
      expect(report.mostPullGachasThisYear.map((record) => record.gachaId), [21711, 555]);
      expect(report.totalSummonPullCount, 33);
      expect(report.totalSummonSsrCount, 3);
      expect(report.summonRatePullCount, 32);
      expect(report.summonRateSsrCount, 2);
      expect(report.summonSsrRate, 6.25);

      // 1.149% and 1.15% both render as 1.15%; grade must follow the rounded value.
      final boundary =
          FgoAnnualReportData(mstData: MasterDataManager(), region: .jp, userGame: UserGameEntity(), serverTime: null)
            ..luckyBagGachas = [UserGachaEntity(gachaId: 1, num: 1)]
            ..totalSummonPullCount = 100001
            ..totalSummonSsrCount = 1150;
      expect(boundary.summonSsrRate, 1.15);
      expect(boundary.luckyGrade, GachaLuckyGrade.lucky);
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
