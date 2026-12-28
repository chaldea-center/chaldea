import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/logger.dart' show SilentException;
import 'package:chaldea/utils/extension.dart';

import '../utils/battle_utils.dart';

class PlayerSvtData {
  Servant? svt;
  Servant? transformSvt;
  bool transformVal = false;
  Servant? get dispSvt => transformVal ? (transformSvt ?? svt) : svt;
  int limitCount = 4;
  List<int> skillLvs = List.filled(kActiveSkillNums.length, 10);
  List<NiceSkill?> skills = List.filled(kActiveSkillNums.length, null);
  List<int> appendLvs = List.filled(kAppendSkillNums.length, 0);
  List<NiceSkill> extraPassives = [];
  Set<int> disabledExtraSkills = {};
  Set<int> allowedExtraSkills = {};
  List<BaseSkill> customPassives = [];
  List<int> customPassiveLvs = [];
  int tdLv = 5;
  NiceTd? td;

  int lv = 1; // -1=mlb, 90, 100, 120, 0=no ATK/HP
  int bondLv = 5;
  int atkFou = 1000;
  int hpFou = 1000;

  // for support or custom
  int? fixedAtk;
  int? fixedHp;

  SvtEquipData equip1 = SvtEquipData();
  SvtEquipData equip2 = SvtEquipData();
  SvtEquipData equip3 = SvtEquipData();

  SupportSvtType supportType = SupportSvtType.none;

  List<int> cardStrengthens = [0, 0, 0, 0, 0];
  List<CommandCode?> commandCodes = [null, null, null, null, null];

  bool grandSvt = false;
  ClassBoardStatisticsData classBoardData = ClassBoardStatisticsData();

  PlayerSvtData.base();

  @visibleForTesting
  PlayerSvtData.id(int svtId) {
    svt = db.gameData.servantsById[svtId]!;
    skills = kActiveSkillNums.map((e) => svt!.groupedActiveSkills[e]?.first).toList();
    td = svt!.groupedNoblePhantasms[1]?.first;
  }

  PlayerSvtData.svt(Servant this.svt) {
    skills = kActiveSkillNums.map((e) => svt!.groupedActiveSkills[e]?.first).toList();
    td = svt!.groupedNoblePhantasms[1]?.first;
  }

  List<NiceSkill> activeExtraPassives(QuestPhase? quest) {
    final servant = dispSvt;
    if (servant == null || extraPassives.isEmpty) return const [];
    final eventId = quest?.logicEventId ?? 0;
    final traits = servant.getIndividuality(eventId, limitCount);
    if (grandSvt) traits.addAll(db.gameData.grandGraphDetails[servant.classId]?.adjustIndividuality ?? []);
    final context = ExtraPassiveContext(
      quest: quest,
      eventId: eventId,
      level: lv,
      bond: bondLv,
      ascension: limitCount <= 4 ? limitCount : null,
      support: supportType.isSupport,
      traits: traits,
    );
    final hidden = db.gameData.constData.getSvtLimitHides(servant.id, limitCount).expand((e) => e.addPassives).toSet();
    return [for (final match in NiceSkill.selectExtraPassives(extraPassives, context, excluded: hidden)) match.skill];
  }

  SvtEquipData getEquip(SvtEquipTarget equipTarget) => switch (equipTarget) {
    SvtEquipTarget.normal => equip1,
    SvtEquipTarget.bond => equip2,
    SvtEquipTarget.reward => equip3,
  };

  void resetAfterSvtChanged() {
    transformVal = false;
    transformSvt = null;
    grandSvt = false;
    classBoardData = ClassBoardStatisticsData();
  }

  /// Clears servant fields, keeping [supportType] and [equip1].
  void resetSvtInfo() {
    svt = null;
    transformSvt = null;
    transformVal = false;
    limitCount = 4;
    skillLvs = List.filled(kActiveSkillNums.length, 10);
    skills = List.filled(kActiveSkillNums.length, null);
    appendLvs = List.filled(kAppendSkillNums.length, 0);
    extraPassives = [];
    disabledExtraSkills = {};
    allowedExtraSkills = {};
    customPassives = [];
    customPassiveLvs = [];
    tdLv = 5;
    td = null;
    lv = 1;
    bondLv = 5;
    atkFou = 1000;
    hpFou = 1000;
    fixedAtk = null;
    fixedHp = null;
    cardStrengthens = [0, 0, 0, 0, 0];
    commandCodes = [null, null, null, null, null];
    grandSvt = false;
    classBoardData = ClassBoardStatisticsData();
    equip2 = SvtEquipData();
    equip3 = SvtEquipData();
  }

  /// Clears every CE slot, keeping [supportType].
  void resetCeInfo() {
    equip1 = SvtEquipData();
    equip2 = SvtEquipData();
    equip3 = SvtEquipData();
  }

  Future<void> loadTransformSvt({required bool raiseIfNotFound}) async {
    transformSvt = null;
    int transformId = svt?.script?.transformInfo?.saveTransform ?? 0;
    if (transformVal) {
      if (transformId == 0) {
        transformVal = false;
      } else {
        transformSvt = db.gameData.servantsById[transformId] ?? await AtlasApi.svt(transformId);
        if (transformSvt == null) {
          transformVal = false;
          if (raiseIfNotFound) {
            throw SilentException('svt ${svt?.id}\'s transform $transformId not found');
          }
        }
      }
    }
  }

  PreferPlayerSvtDataSource onSelectServant(
    Servant selectedSvt, {
    PreferPlayerSvtDataSource? source,
    Region? region,
    int? jpTime,
    bool? grand,
    User? user,
  }) {
    source ??= db.settings.battleSim.playerDataSource;
    svt = selectedSvt;
    transformSvt = null;
    transformVal = false;
    if (supportType == SupportSvtType.npc) {
      supportType = SupportSvtType.none;
    }
    fixedAtk = fixedHp = null;
    grandSvt = false;
    final status = selectedSvt.statusFor(user);
    final plan = source == PreferPlayerSvtDataSource.target
        ? (user == null ? db.curUser.svtPlanOf(selectedSvt.collectionNo) : selectedSvt.planFor(user))
        : status.cur;

    PreferClassBoardDataSource baseBoardSource, grandBoardSource;
    final usePlayerData = !source.isNone && status.cur.favorite && selectedSvt.collectionNo > 0;
    if (usePlayerData) {
      fromUserSvt(svt: selectedSvt, status: status, plan: plan);
      grandSvt = grand ?? grandSvt;
      baseBoardSource = grandBoardSource = source == PreferPlayerSvtDataSource.target
          ? PreferClassBoardDataSource.target
          : PreferClassBoardDataSource.current;
    } else {
      source = PreferPlayerSvtDataSource.none;
      final defaults = db.settings.battleSim.defaultLvs;
      int defaultLv, defaultTdLv;
      if (defaults.useMaxLv) {
        defaultLv = selectedSvt.lvMax;
      } else {
        defaultLv = defaults.lv.clamp(1, min(120, selectedSvt.atkGrowth.length));
      }
      if (defaults.useDefaultTdLv) {
        if (selectedSvt.rarity <= 3 ||
            selectedSvt.obtains.any((e) => const [SvtObtain.eventReward, SvtObtain.friendPoint].contains(e))) {
          defaultTdLv = 5;
        } else if (selectedSvt.rarity == 4) {
          defaultTdLv = 2;
        } else {
          defaultTdLv = 1;
        }
      } else {
        defaultTdLv = defaults.tdLv;
      }
      this
        ..limitCount = defaults.limitCount
        ..lv = defaultLv
        ..bondLv = 5
        ..tdLv = defaultTdLv
        ..skillLvs = List.generate(kActiveSkillNums.length, (index) => defaults.activeSkillLv)
        ..appendLvs = defaults.appendLvs.toList()
        ..allowedExtraSkills.clear()
        ..atkFou = defaults.atkFou * 10
        ..hpFou = defaults.hpFou * 10
        ..grandSvt = grand ?? defaults.grandSvt
        ..cardStrengthens = defaults.cardStrengthens.map((e) => e * 20).toList()
        ..commandCodes = defaults.commandCodeIds.map((e) => e == null ? null : db.gameData.commandCodes[e]).toList();
      baseBoardSource = defaults.classBoard;
      grandBoardSource = defaults.grandBoard;
      _applyDefaultEquips(defaults, user: user);
    }

    final bondCe = equip2.ce;
    if (bondCe != null && bondCe.bondEquipOwner != selectedSvt.id) {
      equip2 = SvtEquipData();
    }

    classBoardData = ClassBoardStatisticsData();
    _applyClassBoards(baseBoardSource, grandBoardSource, user: user);
    if (grandSvt && source.isNone) {
      final defaults = db.settings.battleSim.defaultLvs;
      classBoardData.grandBondEquipSkillChange =
          defaults.grandBondEquip && defaults.grandBondEquipSkillChange && equip2.ce != null;
    }

    extraPassives = selectedSvt.extraPassive.toList();

    updateRankUps(region: region, jpTime: jpTime);
    return source;
  }

  void _applyDefaultEquips(PlayerSvtDefaultData defaults, {User? user}) {
    final selectedSvt = svt;
    if (selectedSvt == null) return;
    final ce = db.gameData.craftEssencesById[defaults.ceId];
    if (equip1.ce == null && ce != null) {
      onSelectCE(ce, SvtEquipTarget.normal, user: user);
    }
    if (!grandSvt) return;

    // grand svt equips
    equip2 = SvtEquipData();
    if (defaults.grandBondEquip) {
      final bondCe = db.gameData.craftEssencesById[selectedSvt.bondEquips.firstOrNull];
      if (bondCe != null) onSelectCE(bondCe, SvtEquipTarget.bond, user: user);
    }
    final rewardCe = db.gameData.craftEssencesById[defaults.grandRewardCeId];
    if (equip3.ce == null && rewardCe != null) {
      onSelectCE(rewardCe, SvtEquipTarget.reward, user: user);
    }
  }

  void _applyClassBoards(PreferClassBoardDataSource baseSource, PreferClassBoardDataSource grandSource, {User? user}) {
    final classId = svt?.classId;
    if (classId == null) return;
    final baseBoard = ClassBoard.getClassBoard(classId);
    if (baseBoard != null) {
      classBoardData.classBoardSquares = baseSource.getPlan(baseBoard, user: user).enhancedSquares.toList();
    }
    if (!grandSvt || grandSource.isNone) return;
    final grandBoard = ClassBoard.getGrandClassBoard(classId);
    if (grandBoard == null) return;
    classBoardData.grandClassBoardSquares = grandSource.getPlan(grandBoard, user: user).enhancedSquares.toList();
    classBoardData.applyMaxCounts(classId, ClassBoardStatisticsData.getMaxCounts(grandBoard));
  }

  void fromUserSvt({required Servant svt, required SvtStatus status, required SvtPlan plan, int? limitCount}) {
    this
      ..transformSvt = null
      ..transformVal = false
      ..grandSvt = status.grandSvt
      ..limitCount = limitCount ?? plan.ascension
      ..lv = svt.grailedLv(plan.grail)
      ..bondLv = status.bond.clamp(0, kBondLvMax)
      ..tdLv = plan.npLv.clamp(1, 5)
      ..skillLvs = plan.skills.toList()
      ..appendLvs = plan.appendSkills.toList()
      ..allowedExtraSkills.clear()
      ..atkFou = plan.getFouAtk()
      ..hpFou = plan.getFouHp()
      ..cardStrengthens = List.generate(svt.cards.length, (index) {
        return (status.cmdCardStrengthen?.getOrNull(index) ?? 0) * 20;
      })
      ..commandCodes = List.generate(svt.cards.length, (index) {
        return db.gameData.commandCodes[status.getCmdCode(index)];
      });
  }

  void updateRankUps({Region? region, int? jpTime}) {
    final svt = transformVal ? (transformSvt ?? this.svt) : this.svt;
    if (svt == null) return;
    // td
    final tds = BattleUtils.getShownTds(svt, limitCount);
    td = null;
    if (tds.isNotEmpty) {
      if (region == Region.jp) {
        td = tds.last;
      } else if (region != null) {
        final releasedTds = tds
            .where((td) => db.gameData.mappingData.tdPriority[svt.id]?.ofRegion(region)?[td.id] != null)
            .toList();
        td = releasedTds.lastOrNull ?? tds.last;
      } else if (jpTime != null) {
        // null: at jp quest time
        List<NiceTd> releasedTds = [];
        for (NiceTd tmpTd in tds) {
          NiceTd tdBefore = tmpTd;
          final changes = svt.svtChange.toList();
          changes.sort2((e) => e.priority);
          for (final change in changes.reversed) {
            int index = change.afterTreasureDeviceIds.indexOf(tmpTd.id);
            if (index >= 0 && change.beforeTreasureDeviceIds.length > index) {
              final beforeId = change.beforeTreasureDeviceIds[index];
              tdBefore = svt.noblePhantasms.firstWhereOrNull((e) => e.id == beforeId) ?? tdBefore;
            }
          }
          final quest = db.gameData.quests[tdBefore.condQuestId];
          if (quest == null || quest.openedAt <= jpTime) {
            releasedTds.add(tmpTd);
          }
        }
        td = releasedTds.lastOrNull ?? tds.last;
      } else {
        td = tds.last;
      }
    }

    // skill
    skills.fillRange(0, skills.length, null);
    for (final skillNum in kActiveSkillNums) {
      final validSkills = BattleUtils.getShownSkills(svt, limitCount, skillNum);
      if (validSkills.isEmpty) continue;
      if (region == Region.jp) {
        skills[skillNum - 1] = validSkills.last;
      } else if (region != null) {
        final releaseSkills = validSkills
            .where((skill) => db.gameData.mappingData.skillPriority[svt.id]?.ofRegion(region)?[skill.id] != null)
            .toList();
        skills[skillNum - 1] = releaseSkills.lastOrNull ?? validSkills.last;
      } else if (jpTime != null) {
        List<NiceSkill> releasedSkills = [];
        for (final skill in validSkills) {
          final quest = db.gameData.quests[skill.condQuestId];
          if (quest == null || quest.openedAt <= jpTime) {
            releasedSkills.add(skill);
          }
        }
        skills[skillNum - 1] = releasedSkills.lastOrNull ?? validSkills.last;
      } else {
        skills[skillNum - 1] = validSkills.last;
      }
    }
  }

  void onSelectCE(CraftEssence selectedCE, SvtEquipTarget equipTarget, {User? user}) {
    final equip = getEquip(equipTarget);
    switch (equipTarget) {
      case SvtEquipTarget.normal:
        break;
      case SvtEquipTarget.bond:
        if (!selectedCE.flags.contains(SvtFlag.svtEquipFriendShip)) {
          return;
        }
        if (svt == null || selectedCE.bondEquipOwner == null || selectedCE.bondEquipOwner != svt!.id) {
          return;
        }
      case SvtEquipTarget.reward:
        if (!selectedCE.canBeGrandSvtRewardEquip) return;
    }
    equip.ce = selectedCE;
    final status = selectedCE.statusFor(user);
    if (!db.settings.battleSim.playerDataSource.isNone &&
        selectedCE.collectionNo > 0 &&
        status.status == CraftStatus.owned) {
      equip.lv = status.lv;
      equip.limitBreak = status.limitCount == 4;
    } else {
      equip.limitBreak = db.settings.battleSim.defaultLvs.ceMaxLimitBreak;
      int? lvMin = {1: 6, 2: 9, 3: 11, 4: 13, 5: 15}[selectedCE.rarity];
      equip.lv = db.settings.battleSim.defaultLvs.ceMaxLv
          ? selectedCE.lvMax
          : equip.limitBreak && lvMin != null && lvMin <= selectedCE.lvMax
          ? lvMin
          : 1;
    }
  }

  bool get isEmpty => svt == null && equip1.ce == null && !supportType.isSupport;

  @visibleForTesting
  void setSkillStrengthenLvs(List<int> skillStrengthenLvs) {
    skills = kActiveSkillNums
        .map((e) => svt!.groupedActiveSkills[e]?.getOrNull(skillStrengthenLvs[e - 1] - 1))
        .toList();
  }

  void setNpStrengthenLv(int npStrengthenLv) {
    td = svt!.groupedNoblePhantasms[1]?[npStrengthenLv - 1];
  }

  /// Only the event shortcut replaces the previous raid tier.
  void selectHiddenPassive(NiceSkill skill, int eventId) {
    if (skill.maxLv <= 0) return;
    final slots = {
      for (final row in skill.extraPassive)
        if (row.condFriendshipRank > 0 && row.getValidEventIds().contains(eventId)) row.num,
    };
    if (slots.isNotEmpty) {
      final tiers = {
        for (final other in extraPassives)
          if (other.extraPassive.any(
            (row) => slots.contains(row.num) && row.condFriendshipRank > 0 && row.getValidEventIds().contains(eventId),
          ))
            other.id,
      };
      for (int i = customPassives.length - 1; i >= 0; i--) {
        if (!tiers.contains(customPassives[i].id)) continue;
        customPassives.removeAt(i);
        customPassiveLvs.removeAt(i);
      }
      allowedExtraSkills.removeAll(tiers);
    }
    addCustomPassive(skill, skill.maxLv);
  }

  void addCustomPassive(BaseSkill skill, int lv) {
    if (skill.maxLv <= 0) return;
    customPassives.add(skill);
    customPassiveLvs.add(lv);
  }

  PlayerSvtData copy() {
    return PlayerSvtData.base()
      ..svt = svt
      ..transformSvt = transformSvt
      ..transformVal = transformVal
      ..limitCount = limitCount
      ..skillLvs = skillLvs.toList()
      ..skills = skills.toList()
      ..appendLvs = appendLvs.toList()
      ..extraPassives = extraPassives.toList()
      ..disabledExtraSkills = disabledExtraSkills.toSet()
      ..allowedExtraSkills = allowedExtraSkills.toSet()
      ..customPassives = List<BaseSkill>.of(customPassives)
      ..customPassiveLvs = customPassiveLvs.toList()
      ..tdLv = tdLv
      ..td = td
      ..lv = lv
      ..bondLv = bondLv
      ..atkFou = atkFou
      ..hpFou = hpFou
      ..fixedAtk = fixedAtk
      ..fixedHp = fixedHp
      ..equip1 = equip1.copy()
      ..equip2 = equip2.copy()
      ..equip3 = equip3.copy()
      ..supportType = supportType
      ..cardStrengthens = cardStrengthens.toList()
      ..commandCodes = commandCodes.toList()
      ..grandSvt = grandSvt
      ..classBoardData = classBoardData.copy();
  }

  static Future<PlayerSvtData> fromStoredData(SvtSaveData? storedData) async {
    if (storedData == null) return PlayerSvtData.base();
    Servant? svt = db.gameData.servantsById[storedData.svtId];
    if (svt == null && storedData.svtId != null && storedData.svtId != 0) {
      svt = await showEasyLoading(() => AtlasApi.svt(storedData.svtId!));
    }
    final PlayerSvtData playerSvtData = PlayerSvtData.base()
      ..svt = svt
      ..limitCount = storedData.limitCount
      ..transformVal = storedData.transformVal > 0
      ..skillLvs = storedData.skillLvs.toList()
      ..appendLvs = storedData.appendLvs.toList()
      ..disabledExtraSkills = storedData.disabledExtraSkills.toSet()
      ..allowedExtraSkills = storedData.allowedExtraSkills.toSet()
      ..customPassives = List<BaseSkill>.of(storedData.customPassives)
      ..customPassiveLvs = storedData.customPassiveLvs.toList()
      ..tdLv = storedData.tdLv
      ..lv = storedData.lv
      ..atkFou = storedData.atkFou
      ..hpFou = storedData.hpFou
      ..fixedAtk = storedData.fixedAtk
      ..fixedHp = storedData.fixedHp
      ..equip1 = await SvtEquipData.fromStoredData(storedData.equip1)
      ..equip2 = await SvtEquipData.fromStoredData(storedData.equip2)
      ..equip3 = await SvtEquipData.fromStoredData(storedData.equip3)
      ..supportType = storedData.supportType
      ..cardStrengthens = storedData.cardStrengthens.toList()
      ..grandSvt = storedData.grandSvt
      ..classBoardData = storedData.classBoardData?.copy() ?? ClassBoardStatisticsData();

    await playerSvtData.loadTransformSvt(raiseIfNotFound: false);
    final dispSvt = playerSvtData.dispSvt;

    if (dispSvt != null) {
      playerSvtData.skills = List.generate(kActiveSkillNums.length, (index) => null);
      for (int index = 0; index < kActiveSkillNums.length; index++) {
        NiceSkill? targetSkill;
        final skillId = storedData.skillIds.getOrNull(index);
        if (skillId != null && skillId != 0) {
          targetSkill = dispSvt.skills.lastWhereOrNull((skill) => skill.id == skillId);
          targetSkill ??= await showEasyLoading(() => AtlasApi.skill(skillId), mask: true);
        }
        playerSvtData.skills[index] = targetSkill;
      }

      playerSvtData.extraPassives = dispSvt.extraPassive.toList();

      playerSvtData.customPassives.clear();
      playerSvtData.customPassiveLvs.clear();
      for (int index = 0; index < storedData.customPassives.length; index++) {
        final storedSkill = storedData.customPassives[index];
        final targetSkill =
            db.gameData.baseSkills[storedSkill.id] ??
            (storedSkill.id == 0 ? null : await showEasyLoading(() => AtlasApi.skill(storedSkill.id), mask: true)) ??
            storedSkill;

        int lv = storedData.customPassiveLvs.getOrNull(index) ?? targetSkill.maxLv;
        lv = lv.clamp(1, targetSkill.maxLv);
        playerSvtData.customPassives.add(targetSkill);
        playerSvtData.customPassiveLvs.add(lv);
      }

      if (storedData.tdId != null && storedData.tdId != 0) {
        playerSvtData.td = dispSvt.noblePhantasms.lastWhereOrNull((td) => td.id == storedData.tdId);
        playerSvtData.td ??= await showEasyLoading(() => AtlasApi.td(storedData.tdId!), mask: true);
      }

      playerSvtData.commandCodes = [];
      for (final commandCodeId in storedData.commandCodeIds) {
        CommandCode? storedCommandCode = db.gameData.commandCodesById[commandCodeId];
        playerSvtData.commandCodes.add(storedCommandCode);
      }
    }

    return playerSvtData;
  }

  SvtSaveData? toStoredData() {
    if (supportType == SupportSvtType.npc) return null;
    return SvtSaveData(
      svtId: svt?.id,
      limitCount: limitCount,
      transformVal: transformVal ? 1 : 0,
      skillLvs: skillLvs.toList(),
      skillIds: skills.map((skill) => skill?.id).toList(),
      appendLvs: appendLvs.toList(),
      disabledExtraSkills: disabledExtraSkills.toSet(),
      allowedExtraSkills: allowedExtraSkills.toSet(),
      customPassives: customPassives.toList(),
      customPassiveLvs: customPassiveLvs.toList(),
      tdLv: tdLv,
      tdId: td?.id,
      lv: lv,
      atkFou: atkFou,
      hpFou: hpFou,
      fixedAtk: fixedAtk,
      fixedHp: fixedHp,
      grandSvt: grandSvt,
      equip1: equip1.toStoredData(),
      equip2: grandSvt ? equip2.toStoredDataNull() : null,
      equip3: grandSvt ? equip3.toStoredDataNull() : null,
      supportType: supportType,
      cardStrengthens: cardStrengthens.toList(),
      commandCodeIds: commandCodes.map((commandCode) => commandCode?.id).toList(),
      classBoardData: classBoardData.copy(),
    );
  }
}

enum SvtEquipTarget {
  normal(0),
  bond(1),
  reward(2);

  const SvtEquipTarget(this.value);
  final int value;
}

class SvtEquipData {
  CraftEssence? ce;
  bool limitBreak;
  int lv;

  SvtEquipData({this.ce, this.limitBreak = false, this.lv = 0});

  static Future<SvtEquipData> fromStoredData(SvtEquipSaveData? savedData) async {
    if (savedData == null) return SvtEquipData();
    CraftEssence? _ce = db.gameData.craftEssencesById[savedData.id];
    if (_ce == null && (savedData.id ?? 0) != 0) {
      _ce ??= await AtlasApi.ce(savedData.id!);
    }
    return SvtEquipData(ce: _ce, limitBreak: savedData.limitBreak, lv: savedData.lv);
  }

  static Future<SvtEquipData?> fromStoredDataNull(SvtEquipSaveData? savedData) async {
    if (savedData == null || savedData.id == null) return null;
    return fromStoredData(savedData);
  }

  SvtEquipSaveData toStoredData() {
    return SvtEquipSaveData(id: ce?.id, limitBreak: limitBreak, lv: lv);
  }

  SvtEquipSaveData? toStoredDataNull() {
    if (ce?.id == null) return null;
    return SvtEquipSaveData(id: ce?.id, limitBreak: limitBreak, lv: lv);
  }

  SvtEquipData copy() {
    return SvtEquipData(ce: ce, limitBreak: limitBreak, lv: lv);
  }
}

class MysticCodeData {
  MysticCode? mysticCode = db.gameData.mysticCodes[210];
  int level = 10;

  bool get enabled => mysticCode != null && level > 0;

  MysticCodeSaveData toStoredData() {
    return MysticCodeSaveData(mysticCodeId: mysticCode?.id, level: level);
  }

  void loadStoredData(MysticCodeSaveData storedData) {
    mysticCode = db.gameData.mysticCodes[storedData.mysticCodeId];
    level = storedData.level;
  }

  MysticCodeData copy() {
    return MysticCodeData()
      ..mysticCode = mysticCode
      ..level = level;
  }
}

// won't change in entire battle
class BattleOptionsEnv {
  bool disableEvent = false;
  bool simulateAi = false;
  bool simulateEnemy = false;
  // <groupId, pointBuff>
  Map<int, EventPointBuff> pointBuffs = {};
  Set<int> enemyRateUp = {};

  BattleOptionsEnv copy() {
    return BattleOptionsEnv()
      ..disableEvent = disableEvent
      ..simulateAi = simulateAi
      ..simulateEnemy = simulateEnemy
      ..pointBuffs = Map.of(pointBuffs)
      ..enemyRateUp = enemyRateUp.toSet();
  }

  void fromShareData(BattleShareDataOption src) {
    this
      ..disableEvent = src.disableEvent ?? disableEvent
      ..simulateAi = src.simulateAi ?? simulateAi
      ..simulateEnemy = false
      ..enemyRateUp = src.enemyRateUp?.toSet() ?? {};

    pointBuffs.clear();
    for (final (groupId, pointBuffId) in (src.pointBuffs ?? <int, int>{}).items) {
      final pointBuff = db.gameData.others.eventPointBuffs[pointBuffId];
      if (pointBuff != null) {
        pointBuffs[groupId] = pointBuff;
      }
    }
  }

  BattleShareDataOption toShareData() {
    return BattleShareDataOption(
      mightyChain: true,
      disableEvent: disableEvent,
      simulateAi: simulateAi,
      pointBuffs: pointBuffs.isEmpty ? null : pointBuffs.map((key, value) => MapEntry(key, value.id)),
      enemyRateUp: enemyRateUp.isEmpty ? null : enemyRateUp.toSet(),
    );
  }
}

class BattleOptionsRuntime extends BattleOptionsEnv {
  int random = ConstData.constants.attackRateRandomMin;
  int threshold = 1000;
  bool tailoredExecution = false;
  bool manualAllySkillTarget = false;
  bool cardDeckSimulation = false;

  @override
  BattleOptionsRuntime copy() {
    return BattleOptionsRuntime()
      ..disableEvent = disableEvent
      ..simulateAi = simulateAi
      ..simulateEnemy = simulateEnemy
      ..pointBuffs = Map.of(pointBuffs)
      ..enemyRateUp = enemyRateUp.toSet()
      ..random = random
      ..threshold = threshold
      ..tailoredExecution = tailoredExecution
      ..manualAllySkillTarget = manualAllySkillTarget
      ..cardDeckSimulation = cardDeckSimulation;
  }
}

// only used before simulation started and initiation
class BattleTeamSetup {
  final List<PlayerSvtData> svts;

  List<PlayerSvtData> getOnFieldSvtDataList() => svts.sublist(0, 3);
  List<PlayerSvtData> getBackupSvtDataList() => svts.sublist(3, 6);

  final MysticCodeData mysticCodeData;

  BattleTeamSetup({List<PlayerSvtData?>? svts, MysticCodeData? mysticCodeData})
    : svts = List.generate(max(6, svts?.length ?? 0), (index) => svts?.getOrNull(index) ?? PlayerSvtData.base()),
      mysticCodeData = mysticCodeData ?? MysticCodeData();

  int get totalCost {
    int cost = 0;
    for (final svt in svts) {
      if (svt.svt == null || svt.supportType != SupportSvtType.none) continue;
      cost += svt.svt!.getAscended(svt.limitCount, (attr) => attr.overwriteCost) ?? svt.svt!.cost;
      if (svt.equip1.ce != null) cost += svt.equip1.ce!.cost;
    }
    return cost;
  }

  BattleTeamSetup copy() {
    return BattleTeamSetup(svts: svts.map((e) => e.copy()).toList(), mysticCodeData: mysticCodeData.copy());
  }

  void updateSvts(List<PlayerSvtData> _svts) {
    svts.clear();
    svts.addAll(List.generate(max(6, _svts.length), (index) => _svts.getOrNull(index) ?? PlayerSvtData.base()));
  }

  BattleTeamFormation toFormationData() {
    return BattleTeamFormation(
      svts: svts.map((e) => e.isEmpty ? null : e.toStoredData()).toList(),
      mysticCode: mysticCodeData.toStoredData(),
    );
  }
}

class BattleOptions extends BattleOptionsRuntime {
  /// Slot 3 starts as a support servant for a brand-new team, matching the
  /// in-game habit. Set here at creation rather than during conversions, so
  /// saving a team never changes which positions are support ones.
  BattleTeamSetup formation = BattleTeamSetup()..svts[2].supportType = SupportSvtType.friend;

  @override
  BattleOptions copy() {
    return BattleOptions()
      ..disableEvent = disableEvent
      ..simulateAi = simulateAi
      ..simulateEnemy = simulateEnemy
      ..pointBuffs = Map.of(pointBuffs)
      ..enemyRateUp = enemyRateUp.toSet()
      ..random = random
      ..threshold = threshold
      ..tailoredExecution = tailoredExecution
      ..manualAllySkillTarget = manualAllySkillTarget
      ..formation = formation.copy();
  }

  void validate({required bool isUseGrandBoard}) {
    if (!isUseGrandBoard) {
      for (final svt in formation.svts) {
        svt.classBoardData.clearGrandData();
      }
    }
  }
}
