import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/modules/import_data/sniff_details/report/report_grand_support.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';

void main() => ReportGrandSupportTests.register();

class ReportGrandSupportTests {
  static void register() {
    test('omits an empty or unconfigured formation', () {
      final data = MasterDataManager();
      expect(ReportGrandSupport.fromData(ReportGrandData.read(data)), isEmpty);
      data.userSvtGrand.updated([
        {'grandGraphId': 10001, 'userSvtId': 0, 'svtId': 505600},
      ]);
      expect(ReportGrandSupport.fromData(ReportGrandData.read(data)), isEmpty);
    });

    test('uses the saved card-image form and costume without changing the recorded stats', () {
      final original = db.gameData;
      addTearDown(() => db.gameData = original);
      const classId = 5;
      const graphId = 10005;
      const baseId = 505600;
      const transformId = 505700;
      const costumeId = 505730;
      const equipId = 9400340;
      const costumePortrait = 'https://static.atlasacademy.io/JP/NarrowFigure/505730/505730@0.png';
      const basePortrait = 'https://static.atlasacademy.io/JP/NarrowFigure/505600/505600@1.png';
      const transformPortrait = 'https://static.atlasacademy.io/JP/NarrowFigure/505700/505700@2.png';
      const defaultPortrait = 'https://static.atlasacademy.io/JP/NarrowFigure/505700/505700@3.png';
      db.gameData = GameData(
        servants: [
          Servant(
            id: baseId,
            classId: classId,
            cards: [1, 2, 3, 1, 1],
            appendPassive: [
              ServantAppendPassiveSkill(num: 101, priority: 0, skill: NiceSkill(id: 1000), unlockMaterials: []),
            ],
            script: ServantScript(transformInfo: ServantTransformInfo(saveTransform: transformId)),
            extraAssets: ExtraAssets(narrowFigure: const ExtraAssetsUrl(ascension: {2: basePortrait})),
          ),
          Servant(
            id: transformId,
            classId: classId,
            appendPassive: [],
            ascensionImage: [
              ServantLimitImage(
                limitCount: 3,
                defaultLimitCount: 4,
                condType: .questClearPhase,
                condTargetId: 900001,
                condNum: 2,
              ),
              ServantLimitImage(
                limitCount: 3,
                defaultLimitCount: 4,
                condType: .questClear,
                condTargetId: 900002,
                condNum: 1,
              ),
            ],
            profile: NiceLore(costume: {costumeId: NiceCostume(id: 13, battleCharaId: costumeId)}),
            extraAssets: ExtraAssets(
              narrowFigure: const ExtraAssetsUrl(
                ascension: {3: transformPortrait, 4: defaultPortrait},
                costume: {costumeId: costumePortrait},
              ),
            ),
          ),
        ],
        grandGraphs: {
          graphId: GrandGraph(
            id: graphId,
            details: [GrandGraphDetail(baseClassId: classId, grandClassId: 10005, adjustHp: 3000, adjustAtk: 1500)],
          ),
        },
      );
      final data = MasterDataManager();
      data.userSvt.updated([
        {
          'id': 31,
          'svtId': baseId,
          'lv': 120,
          'limitCount': 4,
          'dispLimitCount': 4,
          'imageLimitCount': 2,
          'transformVal': 0,
          'imageLimitCount2': 13,
          'hp': 15000,
          'atk': 12000,
          'treasureDeviceLv1': 3,
          'skillLv1': 10,
          'skillLv2': 10,
          'skillLv3': 10,
        },
        {'id': 41, 'svtId': equipId, 'limitCount': 4, 'lv': 100, 'atk': 2000},
      ]);
      data.userSvtAppendPassiveSkill.updated([
        {
          'svtId': baseId,
          'unlockNums': [100],
        },
      ]);
      data.userSvtAppendPassiveSkillLv.updated([
        {
          'userSvtId': 31,
          'appendPassiveSkillNums': [101],
          'appendPassiveSkillLvs': [8],
        },
      ]);
      data.userSvtCommandCode.updated([
        {
          'svtId': baseId,
          'userCommandCodeIds': [71],
        },
      ]);
      data.userCommandCode.updated([
        {'id': 71, 'commandCodeId': 81},
      ]);
      data.userSvtGrand.updated([
        {
          'grandGraphId': graphId,
          'userSvtId': 31,
          'svtId': baseId,
          'appendPassiveSkill': [
            {'skillId': 1000, 'skillLv': 7},
          ],
          'equipTarget1': {'userSvtId': 41, 'svtId': equipId},
          'equipTarget2': {'userSvtId': 42, 'svtId': 9400440, 'lv': 80, 'limitCount': 4, 'hp': 100},
          'script': {'equipTarget2SkillChange': 1},
        },
      ]);

      final slots = ReportGrandSupport.fromData(ReportGrandData.read(data));
      expect(slots.keys, [graphId]);
      final base = slots[graphId]!;
      expect(base.narrowFigure, basePortrait);
      expect(base.userSvtId, 31);
      expect(base.hp, 18100);
      expect(base.atk, 15500);
      expect(base.appendLvs, [1, 8, 0, 0, 0]);
      expect(base.commandCards.first.codeId, 81);
      expect(base.equips.map((equip) => equip?.lv), [100, 80, null]);
      expect(base.equip2SkillChange, isTrue);

      data.userSvt[31]!.transformVal = 1;
      final costumed = ReportGrandSupport.fromData(ReportGrandData.read(data))[graphId]!;
      expect(costumed.narrowFigure, costumePortrait);
      expect((costumed.hp, costumed.atk), (base.hp, base.atk));

      data.userSvt[31]!.imageLimitCount2 = 3;
      expect(ReportGrandSupport.fromData(ReportGrandData.read(data))[graphId]!.narrowFigure, transformPortrait);
      final rawSlot = data.userSvtGrand[graphId]!;
      final grand = ReportGrandData.read(data);
      expect(grand.slots.single, same(rawSlot));
      data.datalist.clear();
      final resolved = ReportGrandSupport.fromData(grand)[graphId]!;
      expect(resolved.narrowFigure, transformPortrait);
      expect(resolved.appendLvs, [1, 8, 0, 0, 0]);
      expect(resolved.commandCards.first.codeId, 81);

      data.userSvtGrand.lookup[graphId] = rawSlot;
      final snapshot = ReportGrandSupport.fromData(ReportGrandData.read(data))[graphId]!;
      expect(snapshot.appendLvs, [0, 7, 0, 0, 0]);
      rawSlot.appendPassiveSkill = [];
      final noAppendRecord = ReportGrandSupport.fromData(ReportGrandData.read(data))[graphId]!;
      expect(noAppendRecord.appendLvs, [0, 0, 0, 0, 0]);
    });
  }
}
