import 'dart:math';

import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/app/battle/functions/battle_point_calc.dart';
import 'package:chaldea/app/battle/functions/function_executor.dart';
import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/battle_exception.dart';
import 'package:chaldea/app/battle/utils/battle_logger.dart';
import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/app/battle/utils/buff_utils.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/individuality.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';

import 'ai.dart';

enum NpChangeSource { function, artsChain, hit, turnEnd, absorbRefund }

typedef NpBounds = ({int lower, int upper, bool gainBlocked});

class BattleServantData {
  static const npPityThreshold = 9900;
  static List<BuffAction> buffEffectivenessTypes = [BuffAction.buffRate, BuffAction.funcHpReduce];

  final bool isPlayer;
  bool get isEnemy => !isPlayer;
  final bool isGrandSvt;
  final bool isUseGrandBoard; // should not be used
  int? eventId;
  QuestEnemy? niceEnemy;
  QuestEnemy? baseEnemy;
  Servant? niceSvt;
  BasicServant? overrideSvt;
  PlayerSvtData? playerSvtData;
  SvtAiManager svtAi = SvtAiManager(null);

  // performance issue,
  String? _battleNameCache;
  String? _battleNameCacheKey;
  String get lBattleName {
    if (isPlayer) {
      String battleNameCacheKey = "${niceSvt?.id}-${playerSvtData!.limitCount}";
      if (_battleNameCache != null && _battleNameCacheKey == battleNameCacheKey) {
        return _battleNameCache!;
      } else {
        _battleNameCacheKey = battleNameCacheKey;
        return _battleNameCache = niceSvt!.lBattleName(playerSvtData!.limitCount).l;
      }
    } else {
      return niceEnemy!.lShownName;
    }
  }

  int get limitCount => isPlayer ? playerSvtData!.limitCount : niceEnemy!.limit.useLimitCount;

  // int exceedCount = 0;
  // int transformSvtId = -1;
  // int transformIndex = -1;
  // int totalDamage = 0;
  // Servant? svtData;
  // int maxLevel = 0;
  // dynamic followerType; // none/friend/non_friend/npc/npc_no_td
  // int maxActNum = 0;
  // int lineMaxNp = 100;
  // int tmpNp = 0;
  // int equipAtk = 0;
  // int equipHp = 0;
  // int maxTpTurn = 0;
  // int nextTpTurn = 0;
  // int downStarRate = 0;
  // int downTdRate = 0;
  // int deathRate = 0;
  // int svtType = 0; //displayType, npcSvtType;
  // int criticalRate = 0;
  // int reducedHp = 0;
  // int restAttackCount = 0;
  // int overkillTargetId = 0;
  // int resultHp = 0;
  // List<int> userCommandCodeIds = [];
  // List<int> svtIndividuality = [];
  // int tdId = 0;
  // int tdLv = 0;

  int fieldIndex = -1; // start from 0
  int deckIndex = -1;
  int uniqueId = 0;
  int svtId = -1;
  int level = 0;
  int baseAtk = 0;
  int hp = 0;
  int _maxHp = 0;
  int get maxHp {
    final addition = getMaxHpBuffValue(percent: false);
    final percentAddition = toModifier(getMaxHpBuffValue(percent: true) * _maxHp).toInt();

    return max(_maxHp + addition + percentAddition, 1);
  }

  int bondLv = 5;
  int startingPosition = 0;
  Map<int, BattlePointData> curBattlePoints = {};

  void refreshBattlePointMax() {
    for (final entry in curBattlePoints.entries) {
      final maxValue = BattlePointCalc.getBattlePointMax(this, entry.key);
      entry.value.maxValue = maxValue;
      if (maxValue != null) {
        entry.value.value = entry.value.value.clamp(0, maxValue);
      }
    }
  }

  int np = 0; // player, np/100
  int npLineCount = 0; // enemy
  bool usedNpThisTurn = false;
  int? selectedTDNpVal;
  int? selectedTDNpTurn;
  int get npPercent => np * 100 ~/ ConstData.constants.fullTdPoint;
  int reducedHp = 0; // used for bug overkill checks
  int get accumulationDamage => _accumulationDamage;
  // used for Angry Mango NP (damageNpCounter)
  // set with procAccumulationDamage(previousHp)
  // reset with resetAccumulationDamage (after use or after reflectionFunction buff is added)
  int _accumulationDamage = 0;

  // BattleServantData.Status status
  // NiceTd? td;
  // int ascensionPhase = 0;
  List<BattleSkillInfoData> skillInfoList = []; // BattleSkillInfoData, only active skills for now
  BattleCEData? equip1;
  BattleCEData? equip2;
  BattleCEData? equip3;
  BattleBuff battleBuff = BattleBuff();
  List<List<BattleSkillInfoData>> commandCodeSkills = [];

  List<int> shiftNpcIds = [];
  int shiftLowLimit = 0; // lowLimitShift in dw terms
  int shiftDeckIndex = -1;
  int get shiftCounts => shiftNpcIds.length - shiftLowLimit;
  List<int> changeNpcIds = [];
  int changeIndex = 0;

  bool attacked = false;
  // @Deprecated('actionHistory')
  BattleServantData? lastHitBy;
  // @Deprecated('actionHistory')
  CommandCardData? lastHitByCard;
  NiceFunction? lastHitByFunc;
  List<NiceFunction> receivedFunctionsList = [];
  List<int> triggeredSkillIds = [];
  List<BattleServantActionHistory> actionHistory = [];

  BattleServantData._({required this.isPlayer, required this.isGrandSvt, required this.isUseGrandBoard});

  @override
  String toString() {
    return 'BattleServantData(${fieldIndex + 1}-$lBattleName)';
  }

  factory BattleServantData.fromEnemy(QuestEnemy enemy, int uniqueId, int? eventId, {Servant? niceSvt}) {
    final svt = BattleServantData._(
      isPlayer: false,
      isGrandSvt: enemy.enemyScript.isGrandSvt == 1 && db.gameData.grandGraphDetails.containsKey(enemy.svt.classId),
      isUseGrandBoard: false,
    );
    svt
      ..eventId = eventId
      ..niceEnemy = enemy
      ..baseEnemy = enemy
      ..svtAi = SvtAiManager(enemy.ai)
      ..niceSvt = niceSvt
      ..uniqueId = uniqueId
      ..startingPosition = enemy.deckId
      ..hp = enemy.hp
      .._maxHp = enemy.hp
      ..baseAtk = enemy.atk
      ..svtId = enemy.svt.id
      ..level = enemy.lv
      ..bondLv = 0
      ..deckIndex = enemy.deckId
      ..shiftNpcIds = enemy.enemyScript.shift ?? []
      ..changeNpcIds = enemy.enemyScript.change ?? [];

    svt.skillInfoList = [
      BattleSkillInfoData(
        enemy.skills.skill1,
        skillNum: 1,
        skillLv: enemy.skills.skillLv1,
        type: SkillInfoType.svtSelf,
      ),
      BattleSkillInfoData(
        enemy.skills.skill2,
        skillNum: 2,
        skillLv: enemy.skills.skillLv2,
        type: SkillInfoType.svtSelf,
      ),
      BattleSkillInfoData(
        enemy.skills.skill3,
        skillNum: 3,
        skillLv: enemy.skills.skillLv3,
        type: SkillInfoType.svtSelf,
      ),
    ];
    return svt;
  }

  // Must handle error
  static Future<BattleServantData> fromPlayerSvtData(
    PlayerSvtData settings,
    int uniqueId, {
    int startingPosition = 0,
    required bool isUseGrandBoard,
  }) async {
    settings = settings.copy();
    Servant? psvt = settings.svt;
    if (psvt == null) {
      throw BattleException('Invalid PlayerSvtData: null svt');
    }
    if (settings.transformVal) {
      if (settings.transformSvt != null) {
        psvt = settings.transformSvt!;
      }
    }

    final growCurve = psvt.growCurveForLimit(settings.limitCount);
    final svt = BattleServantData._(
      isPlayer: true,
      isGrandSvt: settings.grandSvt && db.gameData.grandGraphDetails.containsKey(psvt.classId),
      isUseGrandBoard: isUseGrandBoard,
    );
    svt
      ..playerSvtData = settings
      ..uniqueId = uniqueId
      ..niceSvt = psvt
      ..svtId = psvt.id
      ..level = settings.lv
      ..bondLv = settings.bondLv
      ..startingPosition = startingPosition
      .._maxHp = settings.fixedHp ?? ((growCurve.hp.getOrNull(settings.lv - 1) ?? 0) + settings.hpFou)
      ..baseAtk = settings.fixedAtk ?? ((growCurve.atk.getOrNull(settings.lv - 1) ?? 0) + settings.atkFou);
    if (svt.isGrandSvt) {
      svt._maxHp += 1000;
      svt.baseAtk += 1000;
    }
    if (settings.equip1.ce != null) {
      svt.equip1 = BattleCEData(settings.equip1.ce!, settings.equip1.limitBreak, settings.equip1.lv);
      svt._maxHp += svt.equip1!.hp;
    }
    if (svt.isGrandSvt && isUseGrandBoard) {
      if (settings.equip2.ce != null) {
        svt.equip2 = BattleCEData(settings.equip2.ce!, settings.equip2.limitBreak, settings.equip2.lv);
        svt._maxHp += svt.equip2!.hp;
      }
      if (settings.equip3.ce != null) {
        svt.equip3 = BattleCEData(settings.equip3.ce!, settings.equip3.limitBreak, settings.equip3.lv);
        svt._maxHp += svt.equip3!.hp;
      }
    }
    svt.hp = svt._maxHp;

    final script = psvt.script;
    for (final skillNum in kActiveSkillNums) {
      final List<BaseSkill> provisionedSkills = [];
      provisionedSkills.addAll(psvt.groupedActiveSkills[skillNum] ?? []);
      List<BaseSkill?>? rankUps;
      if (script != null && script.skillRankUp != null) {
        rankUps = [
          for (final id in script.skillRankUp![settings.skills[skillNum - 1]?.id] ?? <int>[])
            db.gameData.baseSkills[id],
        ];
        if (rankUps.isNotEmpty) {
          provisionedSkills.addAll(rankUps.whereType());
        }
      }

      final baseSkill = settings.skills[skillNum - 1], skillLv = settings.skillLvs[skillNum - 1];

      final skillInfo = BattleSkillInfoData(
        baseSkill,
        provisionedSkills: provisionedSkills,
        skillNum: skillNum,
        skillLv: skillLv,
        type: SkillInfoType.svtSelf,
      );

      final startTurn = baseSkill?.script?.battleStartRemainingTurn?.getOrNull(skillLv - 1);
      if (startTurn != null && startTurn > 0) {
        skillInfo.chargeTurn = startTurn;
      }

      if (rankUps != null) {
        skillInfo.rankUps = rankUps;
      }

      svt.skillInfoList.add(skillInfo);
    }

    for (final commandCode in settings.commandCodes) {
      if (commandCode != null) {
        svt.commandCodeSkills.add(
          commandCode.skills
              .map((skill) => BattleSkillInfoData(skill, type: SkillInfoType.commandCode)..skillLv = 1)
              .toList(),
        );
      } else {
        svt.commandCodeSkills.add([]);
      }
    }
    return svt;
  }

  Future<void> loadEnemySvtData(BattleData battleData) async {
    if (niceEnemy == null) return;
    final svtId = niceEnemy!.svt.id;
    if (niceSvt != null && niceSvt!.id == svtId) return;
    niceSvt =
        db.gameData.servantsById[svtId] ??
        await battleData.fetchResource(S.current.servant, svtId, () => AtlasApi.svt(svtId));
    if (niceSvt == null) {
      battleData.battleLogger.error("failed to load servant data for enemy $svtId - ${niceEnemy?.lShownName}");
    }
  }

  bool get selectable => battleBuff.isSelectable;

  int get tdLv => (isPlayer ? playerSvtData!.tdLv : niceEnemy!.noblePhantasm.noblePhantasmLv).clamp(0, 5);

  int get atk {
    int totalAtk = baseAtk;
    if (isPlayer) {
      totalAtk += equip1?.atk ?? 0;
      if (isGrandSvt) {
        totalAtk += equip2?.atk ?? 0;
        totalAtk += equip3?.atk ?? 0;
      }
    }
    return totalAtk;
  }

  int get rarity => isPlayer
      ? niceSvt!.getAscended(limitCount, (attr) => attr.overwriteRarity) ?? niceSvt!.rarity
      : niceEnemy!.svt.rarity;

  int get originalClassId => isPlayer ? niceSvt!.classId : niceEnemy!.svt.classId;

  int get baseClassId {
    if (isGrandSvt) {
      return db.gameData.grandGraphDetails[originalClassId]?.grandClassId ?? originalClassId;
    } else {
      return originalClassId;
    }
  }

  int get logicalClassId {
    final overwriteBattleClassBuff = collectBuffsPerAction(
      battleBuff.validBuffsActiveFirst,
      BuffAction.overwriteBattleclass,
    ).lastWhereOrNull((buff) => buff.param != 0);
    if (overwriteBattleClassBuff != null) {
      return overwriteBattleClassBuff.param;
    }

    return baseClassId;
  }

  ServantSubAttribute get attribute {
    final overwriteSubattributeBuff = collectBuffsPerAction(
      battleBuff.validBuffsActiveFirst,
      BuffAction.overwriteSubattribute,
    ).firstOrNull;
    final overwriteSubattribute = ServantSubAttribute.values.firstWhereOrNull(
      (attr) => attr.value == overwriteSubattributeBuff?.vals.Value,
    );
    if (overwriteSubattribute != null && overwriteSubattribute != ServantSubAttribute.default_) {
      return overwriteSubattribute;
    }
    return isPlayer ? niceSvt!.getAttribute(limitCount) : niceEnemy!.svt.attribute;
  }

  int get starGen => isPlayer ? niceSvt!.starGen : 0;

  int get defenceNpGain => isPlayer ? playerSvtData?.td?.npGain.defence[playerSvtData!.tdLv - 1] ?? 0 : 0;

  int get enemyTdRate => isEnemy ? niceEnemy!.serverMod.tdRate : 0;

  int get enemyTdAttackRate => isEnemy ? niceEnemy!.serverMod.tdAttackRate : 0;

  int get enemyStarRate => isEnemy ? niceEnemy!.serverMod.starRate : 0;

  bool get isBuggedOverkill => reducedHp > hp;

  int get deathRate => isEnemy ? niceEnemy!.deathRate : niceSvt!.instantDeathChance;

  String get npValueText {
    if (isEnemy) {
      if (niceEnemy!.noblePhantasm.noblePhantasm?.functions.isNotEmpty == true && niceEnemy!.chargeTurn > 0) {
        return '$npLineCount/${niceEnemy!.chargeTurn}';
      } else {
        return '-';
      }
    } else {
      if (playerSvtData!.td != null) {
        return (np / 100).toString();
      } else {
        return '-';
      }
    }
  }

  Future<void> loadAi(BattleData battleData) async {
    svtAi = SvtAiManager(niceEnemy?.ai);
    if (battleData.options.simulateAi) {
      await svtAi.fetchAiData(battleData);
    }
  }

  Future<void> initScript(BattleData battleData) async {
    await loadAi(battleData);

    if (niceEnemy != null) {
      int shiftLength = niceEnemy!.enemyScript.shift?.length ?? 0;
      if (shiftLength > 0) {
        int shiftPosition = niceEnemy!.enemyScript.shiftPosition ?? -1;
        if (shiftPosition >= 0) {
          shiftDeckIndex = shiftPosition;
          shiftLowLimit = (shiftPosition + 1).clamp(0, shiftLength - 1);
        }
        int dispBreakShift = niceEnemy!.enemyScript.dispBreakShift ?? 0;
        if (dispBreakShift > 0) {
          shiftDeckIndex += dispBreakShift;
        }

        shiftDeckIndex = shiftDeckIndex.clamp(-1, shiftLength - 1);
        final shouldShift = dispBreakShift > 0 || shiftPosition >= 0;
        if (shouldShift) {
          shiftDeckIndex -= 1; // go to previous shift to shift to desired shift
          await shift(battleData);
        }
      }
    }
  }

  Future<List<BaseSkill>> _playerClassPassives(BattleData battleData, Servant servant) async {
    final ids = servant.getAscended(limitCount, (attr) => attr.overwriteClassPassive);
    // Class passives are an ordered ID list, without per-skill slot metadata.
    if (ids == null) return servant.classPassive;
    final passives = <BaseSkill>[];
    for (final id in ids) {
      final skill = await battleData.loadSkill(id);
      if (skill == null) {
        battleData.battleLogger.debug('${S.current.skill} [$id] ${S.current.not_found}');
        continue;
      }
      passives.add(skill);
    }
    return passives;
  }

  Future<void> activateClassPassive(BattleData battleData) async {
    final passives = isPlayer ? await _playerClassPassives(battleData, niceSvt!) : niceEnemy!.classPassive.classPassive;

    for (final skill in passives) {
      final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtClassPassive);
      await skillInfo.activate(battleData, activator: this);
    }
    if (isEnemy) {
      for (final (index, skill) in niceEnemy!.classPassive.addPassive.indexed) {
        final skillInfo = BattleSkillInfoData(
          skill,
          type: SkillInfoType.svtOtherPassive,
          skillLv: niceEnemy!.classPassive.addPassiveLvs.getOrNull(index) ?? skill.maxLv,
        );
        await skillInfo.activate(battleData, activator: this);
      }
    }

    if (isPlayer) {
      final appendPassives = playerSvtData!.svt?.appendPassive ?? [];
      for (int index = 0; index < appendPassives.length; index += 1) {
        final appendLv = playerSvtData!.appendLvs.length > index ? playerSvtData!.appendLvs[index] : 0;
        if (appendLv > 0) {
          final skillInfo = BattleSkillInfoData(
            appendPassives[index].skill,
            type: SkillInfoType.svtOtherPassive,
            skillLv: appendLv,
          );
          await skillInfo.activate(battleData, activator: this);
        }
      }
    }
  }

  Future<void> activateClassBoard(BattleData battleData) async {
    if (!isPlayer) return;
    final classBoardData = playerSvtData!.classBoardData;
    final baseBoard = ClassBoard.getClassBoard(niceSvt!.classId);
    if (baseBoard != null) {
      final skill = baseBoard.toSkill(classBoardData.classBoardSquares);
      if (skill != null) {
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.classBoardSkill);
        await skillInfo.activate(battleData, activator: this);
      }
    }

    final grandBoard = ClassBoard.getGrandClassBoard(niceSvt!.classId);
    if (battleData.isUseGrandBoard && grandBoard != null && isGrandSvt) {
      final skill = grandBoard.toSkill(classBoardData.grandClassBoardSquares);
      if (skill != null) {
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.classBoardSkill);
        await skillInfo.activate(battleData, activator: this);
      }
    }
  }

  Future<void> activateEquip(BattleData battleData) async {
    await equip1?.activateCE(battleData, this);

    if (battleData.isUseGrandBoard && isPlayer && isGrandSvt) {
      if (playerSvtData!.classBoardData.grandBondEquipSkillChange && equip2 != null) {
        final skillId = ConstData.constants.grandFriendshipEquipSkillId;
        final changeSkill = await battleData.loadSkill(skillId, showLoading: false);
        final skillInfo = BattleSkillInfoData(changeSkill, type: SkillInfoType.svtEquip);
        await skillInfo.activate(battleData, activator: this);
      } else {
        await equip2?.activateCE(battleData, this);
      }

      await equip3?.activateCE(battleData, this);
    }
  }

  Future<void> activateExtraPassive(BattleData battleData) async {
    if (isPlayer) {
      final player = playerSvtData!;
      final used = {for (final skill in player.customPassives) skill.id};
      for (final skill in player.activeExtraPassives(battleData.niceQuest)) {
        if (player.disabledExtraSkills.contains(skill.id) || !used.add(skill.id)) continue;
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtOtherPassive);
        await skillInfo.activate(battleData, activator: this);
      }
      for (final skillId in player.allowedExtraSkills) {
        if (!used.add(skillId)) continue;
        final skill = await battleData.loadSkill(skillId, showLoading: false);
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtOtherPassive);
        await skillInfo.activate(battleData, activator: this);
      }
    }
  }

  Future<void> activateAdditionalPassive(BattleData battleData) async {
    if (isPlayer) {
      for (int index = 0; index < playerSvtData!.customPassives.length; index++) {
        final skill = playerSvtData!.customPassives[index];
        final skillLv = playerSvtData!.customPassiveLvs[index];
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtOtherPassive, skillLv: skillLv);
        await skillInfo.activate(battleData, activator: this);
      }
    }
  }

  void updateActProcessing(List<BuffData> buffs) {
    if (hp > 0) {
      int hpToLose = 0;
      for (final buff in buffs) {
        if (buff.checkAct()) {
          // no example
          continue;
        } else {
          if (ConstData.checkPlusType(BuffAction.baseHpValue, buff.buff.type)) {
            hpToLose += buff.vals.Value ?? 0;
          } else if (ConstData.checkPlusType(BuffAction.baseHpRate, buff.buff.type)) {
            hpToLose += toModifier(_maxHp * (buff.vals.Value ?? 0)).toInt();
          }
        }
      }

      if (hpToLose > 0) {
        lossHp(hpToLose, lethal: false);
      }

      hp = hp.clamp(1, maxHp);
    }
  }

  void postAddStateProcessing(BuffData buff, DataVals dataVals) {
    if (!buff.checkAct()) return;

    if (hp > 0) {
      final hpValueActions = [BuffAction.maxhpValue, BuffAction.baseHpValue];
      final hpRateActions = [BuffAction.maxhpRate, BuffAction.baseHpRate];
      if (ConstData.checkPlusTypes(hpValueActions, buff.buff.type)) {
        gainHp(dataVals.Value!);
      } else if (ConstData.checkMinusTypes(hpValueActions, buff.buff.type)) {
        lossHp(dataVals.Value!, lethal: false);
      } else if (ConstData.checkPlusTypes(hpRateActions, buff.buff.type)) {
        gainHp(toModifier(_maxHp * dataVals.Value!).toInt());
      } else if (ConstData.checkMinusTypes(hpRateActions, buff.buff.type)) {
        lossHp(toModifier(_maxHp * dataVals.Value!).toInt(), lethal: false);
      }
    } else if (ConstData.checkPlusType(BuffAction.functionReflection, buff.buff.type)) {
      resetAccumulationDamage();
    }
  }

  void postSubStateProcessing(List<BuffData> buffs) {
    if (hp > 0) {
      int hpToLose = 0;
      for (final buff in buffs) {
        if (!buff.checkAct()) continue;

        if (ConstData.checkPlusType(BuffAction.baseHpValue, buff.buff.type)) {
          hpToLose += buff.vals.Value ?? 0;
        } else if (ConstData.checkPlusType(BuffAction.baseHpRate, buff.buff.type)) {
          hpToLose += toModifier(_maxHp * (buff.vals.Value ?? 0)).toInt();
        }
      }

      if (hpToLose > 0) {
        lossHp(hpToLose, lethal: false);
      }

      hp = hp.clamp(1, maxHp);
    }
  }

  String getSkillName(int index) {
    if (skillInfoList.length <= index || index < 0) {
      return 'Invalid skill index: $index';
    }

    return skillInfoList[index].lName;
  }

  List<CommandCardData> getCards() {
    if (isEnemy) {
      return [];
    }

    // get regular cards for servants
    final cardDetails = niceSvt!.cardDetails;
    List<int> cards = niceSvt!.cards.where((card) => cardDetails.containsKey(card)).toList();

    // check for changeCardBuff
    final changeCardBuff = collectBuffsPerAction(battleBuff.validBuffs, BuffAction.changeCommandCardType).firstOrNull;
    final changeCardType = changeCardBuff?.param;

    // fill in for enemy units
    if (cards.isEmpty) {
      for (final card in [CardType.weak, CardType.strength]) {
        if (cardDetails.containsKey(card.value)) {
          cards.addAll(List.filled(3, card.value));
        }
      }
    }

    final List<CommandCardData> builtCards = [];
    for (int index = 0; index < cards.length; index += 1) {
      final isCardInDeck = niceSvt!.cards.getOrNull(index) == cards[index];

      final cardType = checkOverwriteSvtCardType(changeCardType ?? cards[index]);
      final detail = niceSvt!.cardDetails[cardType];
      if (detail == null) continue;

      final card = CommandCardData(
        svtId: svtId,
        svtLimit: limitCount,
        uniqueId: uniqueId,
        cardType: cardType,
        cardDetail: detail,
        cardIndex: index,
        isTD: false,
        npGain: getNPGain(cardType),
        traits: ConstData.getCardInfo(cardType, null).individuality.toList(),
        commandCode: isCardInDeck ? playerSvtData!.commandCodes.getOrNull(index) : null,
        cardStrengthen: isCardInDeck ? playerSvtData!.cardStrengthens.getOrNull(index) ?? 0 : 0,
        critical: CardType.isStrength(cardType),
      );

      builtCards.add(card);
    }
    return builtCards;
  }

  CommandCardData? getNPCard() {
    if (isEnemy) {
      final _td = niceEnemy!.noblePhantasm.noblePhantasm;
      if (_td == null) return null;
      return CommandCardData(
        svtId: svtId,
        svtLimit: limitCount,
        uniqueId: uniqueId,
        cardType: _td.card,
        cardDetail: CardDetail(
          attackIndividuality: _td.getIndividuality(),
          hitsDistribution: _td.damage,
          attackType: _td.damageType == TdEffectFlag.attackEnemyAll
              ? CommandCardAttackType.all
              : CommandCardAttackType.one,
        ),
        cardIndex: -1,
        td: _td,
        isTD: true,
        npGain: 0,
        traits: _td.getIndividuality(),
      );
    }

    final currentNP = getCurrentNP();
    final cardDetail = CardDetail(
      attackIndividuality: currentNP?.getIndividuality() ?? [],
      hitsDistribution: currentNP?.svt.damage ?? [100],
      attackType: currentNP?.damageType == TdEffectFlag.attackEnemyAll
          ? CommandCardAttackType.all
          : CommandCardAttackType.one,
    );

    return CommandCardData(
      svtId: svtId,
      svtLimit: limitCount,
      uniqueId: uniqueId,
      cardType: currentNP?.svt.card ?? CardType.none.value,
      cardDetail: cardDetail,
      cardIndex: -1,
      isTD: true,
      td: currentNP,
      npGain: currentNP?.npGain.np[playerSvtData!.tdLv - 1] ?? 0,
      traits: currentNP?.getIndividuality() ?? [],
    );
  }

  Future<CommandCardData?> getCounterCard(BattleData battleData) async {
    // buff.vals.UseTreasureDevice: =0 means skill?
    final buff = battleBuff.validBuffs.lastWhereOrNull((buff) => buff.vals.CounterId != null);
    if (buff == null) return null;
    if (buff.vals.isUseTreasureDevice) {
      final tdId = buff.vals.CounterId ?? 0;
      final tdLv = buff.vals.CounterLv ?? 1;
      NiceTd? td = niceSvt?.noblePhantasms.firstWhereOrNull((e) => e.id == tdId);
      td ??= await battleData.fetchResource(S.current.noble_phantasm, tdId, () => AtlasApi.td(tdId));
      if (td == null) {
        battleData.battleLogger.error('CounterId=$tdId not found');
        return null;
      }

      if (isEnemy) {
        return null;
      }

      final cardDetail = CardDetail(
        attackIndividuality: td.getIndividuality(),
        hitsDistribution: td.svt.damage,
        attackType: td.damageType == TdEffectFlag.attackEnemyAll
            ? CommandCardAttackType.all
            : CommandCardAttackType.one,
      );

      return CommandCardData(
        svtId: svtId,
        svtLimit: limitCount,
        uniqueId: uniqueId,
        cardType: td.svt.card,
        cardDetail: cardDetail,
        cardIndex: -1,
        isTD: true,
        td: td,
        counterBuff: buff,
        npGain: td.npGain.np[tdLv - 1],
        traits: td.getIndividuality(),
      );
    } else if (buff.vals.isUseAttack) {
      final cardId = buff.vals.CounterId ?? 0;
      final cardDetail = niceSvt?.cardDetails[cardId];
      if (cardDetail == null) return null;
      return CommandCardData(
        svtId: svtId,
        svtLimit: limitCount,
        uniqueId: uniqueId,
        cardType: cardId,
        cardDetail: cardDetail,
        cardIndex: -1,
        isTD: false,
        counterBuff: buff,
        npGain: getNPGain(cardId),
        traits: ConstData.getCardInfo(cardId, null).individuality.toList(),
      );
    } else {
      return null;
    }
  }

  CommandCardData? getExtraCard() {
    if (isEnemy) {
      return null;
    }

    final cardType = checkOverwriteSvtCardType(CardType.extra.value);
    final detail = niceSvt!.cardDetails[cardType];
    if (detail == null) return null;

    return CommandCardData(
      svtId: svtId,
      svtLimit: limitCount,
      uniqueId: uniqueId,
      cardType: cardType,
      cardDetail: detail,
      cardIndex: -1,
      isTD: false,
      npGain: getNPGain(cardType),
      traits: ConstData.getCardInfo(cardType, null).individuality.toList(),
    );
  }

  int checkOverwriteSvtCardType(int baseCardType) {
    final overwriteSvtCardTypeBuff = collectBuffsPerAction(
      battleBuff.validBuffs,
      BuffAction.overwriteSvtCardType,
    ).lastOrNull;
    if (overwriteSvtCardTypeBuff == null) {
      return baseCardType;
    }

    final selfTraits = getTraits(addTraits: ConstData.getCardInfo(baseCardType, null).individuality.toList());
    if (overwriteSvtCardTypeBuff.shouldActivateBuffNoProbabilityCheck(selfTraits)) {
      return overwriteSvtCardTypeBuff.param;
    } else {
      return baseCardType;
    }
  }

  int getNPGain(int cardType) {
    if (!isPlayer) {
      return 0;
    }
    final currentNp = getCurrentNP();
    if (currentNp == null) {
      return 0;
    }

    if (CardType.isArts(cardType)) {
      return currentNp.npGain.arts[playerSvtData!.tdLv - 1];
    } else if (CardType.isBuster(cardType)) {
      return currentNp.npGain.buster[playerSvtData!.tdLv - 1];
    } else if (CardType.isQuick(cardType)) {
      return currentNp.npGain.quick[playerSvtData!.tdLv - 1];
    } else if (CardType.isExtra(cardType)) {
      return currentNp.npGain.extra[playerSvtData!.tdLv - 1];
    }

    return 0;
  }

  List<int> getBasicSvtTraits() {
    Set<int> traits = {};

    if (niceEnemy != null) {
      traits.addAll(niceEnemy!.traits);
    } else if (niceSvt != null) {
      final traitsAdd = niceSvt!.ascensionAdd.individuality2.all[limitCount];
      if (traitsAdd != null && traitsAdd.isNotEmpty) {
        traits.addAll(traitsAdd);
      } else {
        traits.addAll(niceSvt!.traits);
      }
      // idx=1,2, or eventId01
      for (final add in niceSvt!.traitAdd) {
        if (add.eventId == 0 || add.eventId == eventId) {
          if (add.limitCount < 0 ||
              add.limitCount == limitCount ||
              add.limitCount == niceSvt?.costume[limitCount]?.id) {
            // check startedAt/endedAt too?
            traits.addAll(add.trait);
          }
        }
      }
    }
    if (niceSvt != null) {
      final attriAdd = niceSvt!.ascensionAdd.attribute.all[limitCount];
      if (attriAdd != null && attriAdd != ServantSubAttribute.default_) {
        traits.removeWhere((e) => e == niceSvt!.attribute.trait?.value);
        if (attriAdd.trait != null) {
          traits.add(attriAdd.trait!.value);
        }
      }
    }
    if (playerSvtData?.supportType.isSupport == true) {
      traits.add(ConstData.constants.individualityIsSupport);
    }
    if (isPlayer) {
      traits.add(ConstData.constants.individualityIsPlayer);
    }
    if (isPlayer && isGrandSvt) {
      traits.addAll(db.gameData.grandGraphDetails[originalClassId]?.adjustIndividuality ?? []);
    }
    return traits.toList();
  }

  static List<int> fetchSelfTraits(
    BuffAction buffAction,
    BuffData buff,
    BattleServantData self, {
    CommandCardData? cardData,
    bool isAttack = true,
    DataVals? dataVals,
    List<int>? addTraits,
  }) {
    switch (buffAction) {
      case BuffAction.avoidanceIndividuality:
      case BuffAction.specialInvincible:
      case BuffAction.invincible:
      case BuffAction.avoidance:
      case BuffAction.avoidanceAttackDeathDamage:
      case BuffAction.avoidInstantdeath:
      case BuffAction.commandDef:
      case BuffAction.defencePierce:
      case BuffAction.defence:
      case BuffAction.damageDef:
      case BuffAction.criticalDamageDef:
      case BuffAction.npdamageDef:
      case BuffAction.specialdefence:
      case BuffAction.receiveDamagePierce:
      case BuffAction.receiveDamage:
      case BuffAction.specialReceiveDamage:
      case BuffAction.commandNpDef:
      case BuffAction.commandStarDef:
      case BuffAction.criticalStarDamageTaken:
      case BuffAction.avoidState:
      case BuffAction.resistanceState:
      case BuffAction.toleranceSubstate:
      case BuffAction.resistInstantdeath:
      case BuffAction.nonresistInstantdeath:
      case BuffAction.resistanceDelayNpturn:
      case BuffAction.chagetd:
      case BuffAction.guts:
      case BuffAction.functionGuts:
      case BuffAction.overwriteDamageDef:
      case BuffAction.buffConvert:
        final activeOnly = buff.buff.script.IndvAddBuffPassive != 1;
        return self.getTraits(addTraits: self.getBuffTraits(activeOnly: activeOnly));
      case BuffAction.functionCommandcodeattackBefore:
      case BuffAction.functionCommandcodeattackBeforeMainOnly:
      case BuffAction.functionCommandattackBefore:
      case BuffAction.functionCommandattackBeforeMainOnly:
      case BuffAction.functionAttackBefore:
      case BuffAction.functionAttackBeforeMainOnly:
      case BuffAction.functionCommandcodeattackAfter:
      case BuffAction.functionCommandcodeattackAfterMainOnly:
      case BuffAction.functionCommandattackAfter:
      case BuffAction.functionCommandattackAfterMainOnly:
      case BuffAction.functionAttackAfter:
      case BuffAction.functionAttackAfterMainOnly:
      case BuffAction.functionDeadattack:
      case BuffAction.functionConfirmCommand:
      case BuffAction.functionComboStart:
      case BuffAction.functionComboEnd:
      case BuffAction.pierceDefence:
      case BuffAction.pierceSubdamage:
      case BuffAction.pierceInvincible:
      case BuffAction.breakAvoidance:
      case BuffAction.commandAtk:
      case BuffAction.atk:
      case BuffAction.criticalDamage:
      case BuffAction.npdamage:
      case BuffAction.damageSpecial:
      case BuffAction.givenDamage:
      case BuffAction.damage:
      case BuffAction.damageIndividuality:
      case BuffAction.damageIndividualityActiveonly:
      case BuffAction.damageEventPoint:
      case BuffAction.commandNpAtk:
      case BuffAction.commandStarAtk:
      case BuffAction.grantInstantdeath:
      case BuffAction.multiattack:
        final activeOnly = buff.buff.script.IndvAddBuffPassive != 1;
        return self.getTraits(
          addTraits: [
            ...cardData?.traits ?? [],
            ...self.getBuffTraits(activeOnly: activeOnly),
          ],
        );
      case BuffAction.donotActCommandtype:
      case BuffAction.donotNobleCondMismatch:
        return self.getTraits(addTraits: cardData?.traits);
      case BuffAction.dropNp:
      case BuffAction.criticalPoint:
        return isAttack ? self.getTraits(addTraits: cardData?.traits) : self.getTraits();
      case BuffAction.grantState:
      case BuffAction.grantSubstate:
      case BuffAction.avoidFunctionExecuteSelf:
      case BuffAction.overwriteBuffUseRate:
      case BuffAction.changeBuffUseRate:
        return self.getTraits(addTraits: addTraits);
      case BuffAction.functionDamage:
      case BuffAction.functionReflection:
      case BuffAction.functionDead:
      case BuffAction.functionEntry:
      case BuffAction.functionWavestart:
      case BuffAction.functionSelfturnstart:
      case BuffAction.functionSelfturnend:
      case BuffAction.functionSelfturnprogress:
      case BuffAction.functionEnemyTurnEnd:
      case BuffAction.bufftype252:
      case BuffAction.donotGainnp:
      case BuffAction.donotAct:
      case BuffAction.donotNoble:
      case BuffAction.donotSkill:
      case BuffAction.donotRecovery:
      case BuffAction.donotReplace:
      case BuffAction.giveGainHp:
      case BuffAction.gainHp:
      case BuffAction.masterSkillValueUp:
      case BuffAction.turnvalNp:
      case BuffAction.turnendHpRegain:
      case BuffAction.turnendStar:
      case BuffAction.turnendNp:
      case BuffAction.gutsHp:
      case BuffAction.functionFieldIndividualityChanged:
      case BuffAction.shortenSkillAfterUseSkill:
      case BuffAction.functionSkillBefore:
      case BuffAction.functionSkillAfter:
      case BuffAction.functionSkillTargetedBefore:
      case BuffAction.functionedFunction:
      case BuffAction.functionTreasureDeviceBefore:
      case BuffAction.functionTreasureDeviceAfter:
      case BuffAction.functionTreasureDeviceAfterMainOnly:
        return self.getTraits(addTraits: self.getCurrentNP()?.getIndividuality() ?? []);
      default:
        return self.getTraits(addTraits: self.getBuffTraits(activeOnly: false));
    }
  }

  static List<int>? fetchOpponentTraits(
    BuffAction buffAction,
    BuffData buff,
    BattleServantData? opponent, {
    BattleServantData? self,
    CommandCardData? cardData,
    bool isAttack = true,
    DataVals? dataVals,
    List<int>? addTraits,
  }) {
    List<int>? results;
    switch (buffAction) {
      case BuffAction.functionCommandcodeattackBefore:
      case BuffAction.functionCommandcodeattackBeforeMainOnly:
      case BuffAction.functionCommandattackBefore:
      case BuffAction.functionCommandattackBeforeMainOnly:
      case BuffAction.functionAttackBefore:
      case BuffAction.functionAttackBeforeMainOnly:
      case BuffAction.functionCommandcodeattackAfter:
      case BuffAction.functionCommandcodeattackAfterMainOnly:
      case BuffAction.functionCommandattackAfter:
      case BuffAction.functionCommandattackAfterMainOnly:
      case BuffAction.functionAttackAfter:
      case BuffAction.functionAttackAfterMainOnly:
      case BuffAction.functionDeadattack:
      case BuffAction.functionComboStart:
      case BuffAction.functionComboEnd:
      case BuffAction.commandAtk:
      case BuffAction.atk:
      case BuffAction.criticalDamage:
      case BuffAction.npdamage:
      case BuffAction.damageSpecial:
      case BuffAction.givenDamage:
      case BuffAction.damage:
      case BuffAction.commandNpAtk:
      case BuffAction.commandStarAtk:
      case BuffAction.pierceDefence:
      case BuffAction.pierceSubdamage:
      case BuffAction.pierceInvincible:
      case BuffAction.breakAvoidance:
      case BuffAction.avoidInstantdeath:
      case BuffAction.giveGainHp:
      case BuffAction.resistInstantdeath:
      case BuffAction.nonresistInstantdeath:
      case BuffAction.resistanceDelayNpturn:
      case BuffAction.grantInstantdeath:
      case BuffAction.grantState:
      case BuffAction.grantSubstate:
      case BuffAction.multiattack:
      case BuffAction.functionGuts:
      case BuffAction.buffConvert:
        final activeOnly = buff.buff.script.IndvAddBuffPassive != 1;
        results = opponent?.getTraits(addTraits: opponent.getBuffTraits(activeOnly: activeOnly));
      case BuffAction.damageIndividuality:
        results = opponent?.getBuffTraits(activeOnly: false);
      case BuffAction.damageIndividualityActiveonly:
        results = opponent?.getBuffTraits(
          activeOnly: true,
          ignoreIndivUnreleaseable: buff.vals.isIgnoreIndivUnreleaseable,
        );
      case BuffAction.damageEventPoint:
        results = opponent?.getBuffTraits(activeOnly: true);
      case BuffAction.avoidState:
      case BuffAction.resistanceState:
      case BuffAction.toleranceSubstate:
      case BuffAction.guts:
        results = opponent?.getTraits(addTraits: addTraits) ?? addTraits;
      case BuffAction.functionDamage:
      case BuffAction.avoidanceIndividuality:
      case BuffAction.specialInvincible:
      case BuffAction.invincible:
      case BuffAction.avoidance:
      case BuffAction.avoidanceAttackDeathDamage:
      case BuffAction.commandDef:
      case BuffAction.defencePierce:
      case BuffAction.defence:
      case BuffAction.damageDef:
      case BuffAction.criticalDamageDef:
      case BuffAction.npdamageDef:
      case BuffAction.specialdefence:
      case BuffAction.receiveDamagePierce:
      case BuffAction.receiveDamage:
      case BuffAction.specialReceiveDamage:
      case BuffAction.commandNpDef:
      case BuffAction.commandStarDef:
      case BuffAction.criticalStarDamageTaken:
      case BuffAction.overwriteDamageDef:
        final activeOnly = buff.buff.script.IndvAddBuffPassive != 1;
        results =
            opponent?.getTraits(
              addTraits: [
                ...cardData?.traits ?? [],
                ...opponent.getBuffTraits(activeOnly: activeOnly),
              ],
            ) ??
            cardData?.traits;
      case BuffAction.dropNp:
      case BuffAction.criticalPoint:
        results = isAttack ? opponent?.getTraits(addTraits: cardData?.traits) : opponent?.getTraits();
      case BuffAction.functionReflection:
      case BuffAction.functionDead:
      case BuffAction.functionEntry:
      case BuffAction.functionWavestart:
      case BuffAction.functionSelfturnstart:
      case BuffAction.functionSelfturnend:
      case BuffAction.functionSelfturnprogress:
      case BuffAction.functionEnemyTurnEnd:
      case BuffAction.bufftype252:
      case BuffAction.avoidFunctionExecuteSelf:
      case BuffAction.donotAct:
      case BuffAction.donotActCommandtype:
      case BuffAction.donotNoble:
      case BuffAction.donotNobleCondMismatch:
      case BuffAction.donotSkill:
      case BuffAction.donotReplace:
      case BuffAction.donotRecovery:
      case BuffAction.gainHp:
      case BuffAction.masterSkillValueUp:
      case BuffAction.chagetd:
      case BuffAction.turnvalNp:
      case BuffAction.turnendHpRegain:
      case BuffAction.turnendStar:
      case BuffAction.turnendNp:
      case BuffAction.gutsHp:
      case BuffAction.functionFieldIndividualityChanged:
      case BuffAction.functionConfirmCommand:
      case BuffAction.shortenSkillAfterUseSkill:
      case BuffAction.functionSkillBefore:
      case BuffAction.functionSkillAfter:
      case BuffAction.functionTreasureDeviceBefore:
      case BuffAction.functionTreasureDeviceAfter:
      case BuffAction.functionTreasureDeviceAfterMainOnly:
      case BuffAction.functionSkillTargetedBefore:
      case BuffAction.functionedFunction:
        results = [];
      default:
        results = opponent?.getTraits(addTraits: opponent.getBuffTraits(activeOnly: false)) ?? [];
    }

    if (self != null && self.lastHitBy != null && opponent != null && self.lastHitBy!.uniqueId == opponent.uniqueId) {
      results = [...?results, ConstData.constants.lastAttackToSelfIndividuality];
    }
    return results;
  }

  List<int> getTraits({List<int>? addTraits, bool isIncludeNpEffectIndiv = true}) {
    final List<int> allTraits = [];
    allTraits.addAll(getBasicSvtTraits());

    if (addTraits != null) {
      allTraits.addAll(addTraits);
    }

    final List<int> removeTraitIds = [];
    for (final buff in battleBuff.validBuffs) {
      // indiv buffs do not require checks
      if (buff.buff.type == BuffType.addIndividuality) {
        allTraits.add(buff.param);
      } else if (buff.buff.type == BuffType.subIndividuality) {
        removeTraitIds.add(buff.param);
      }
    }

    if (logicalClassId != baseClassId) {
      final isServant = allTraits.contains(Trait.servant.value);
      final baseClassInfo = ConstData.classInfo[baseClassId];
      if (baseClassInfo != null) {
        final removeClassTraitIds = [
          baseClassInfo.individuality,
          if (isServant) ...baseClassInfo.relationSvtIndividuality,
        ];
        allTraits.removeWhere((trait) => removeClassTraitIds.contains(trait));
      }

      final logicalClassInfo = ConstData.classInfo[logicalClassId];
      if (logicalClassInfo != null) {
        final addClassTraitIds = [
          logicalClassInfo.individuality,
          if (isServant) ...logicalClassInfo.relationSvtIndividuality,
        ];
        allTraits.addAll(addClassTraitIds);
      }
    }

    if (isIncludeNpEffectIndiv) {
      final npDamageTrait = getCurrentNP()?.getNpEffectIndiv();
      if (npDamageTrait != null) {
        allTraits.addAll(npDamageTrait);
      }
    }

    allTraits.removeWhere((trait) => removeTraitIds.contains(trait));

    return allTraits;
  }

  int countTrait(List<int> traits) {
    return countAnyTraits(getTraits(), traits);
  }

  List<int> getBuffTraits({
    bool activeOnly = false,
    bool ignoreIndivUnreleaseable = false,
    bool includeIgnoreIndiv = false,
  }) {
    final List<BuffData> buffs = getBuffsWithTraits(
      [], // get all
      activeOnly: activeOnly,
      ignoreIndivUnreleaseable: ignoreIndivUnreleaseable,
      includeIgnoreIndiv: includeIgnoreIndiv,
    );
    return [for (final buff in buffs) ...buff.getTraits()];
  }

  int countBuffWithTrait(
    List<int> traits, {
    bool activeOnly = false,
    bool ignoreIndivUnreleaseable = false,
    bool includeIgnoreIndiv = false,
  }) {
    return getBuffsWithTraits(
      traits,
      activeOnly: activeOnly,
      ignoreIndivUnreleaseable: ignoreIndivUnreleaseable,
      includeIgnoreIndiv: includeIgnoreIndiv,
    ).length;
  }

  List<BuffData> getBuffsWithTraits(
    List<int> traits, {
    bool activeOnly = false,
    bool ignoreIndivUnreleaseable = false,
    bool includeIgnoreIndiv = false,
  }) {
    final buffList = activeOnly ? battleBuff.getActiveList() : battleBuff.validBuffs;
    return buffList.where((buff) {
      if (buff.vals.isIgnoreIndividuality && !includeIgnoreIndiv) return false;
      if (ignoreIndivUnreleaseable && buff.irremovable) return false;
      return Individuality.checkSignedIndivPartialMatch(self: buff.getTraits(), signedTarget: traits);
    }).toList();
  }

  bool get hasValidEnemyNp => isEnemy && getCurrentNP()?.hasFunctionsAtLevel(tdLv) == true;

  void changeNPLineCount(int change) {
    if (!isEnemy) {
      return;
    }

    npLineCount += change;
    npLineCount = npLineCount.clamp(0, niceEnemy!.chargeTurn);
  }

  Future<bool> hasNpGainProhibition(BattleData battleData, {bool useBuff = true}) async {
    const action = BuffAction.donotGainnp;
    bool blocked = false;
    for (final buff in collectBuffsPerAction(getAllBuffs(battleData), action)) {
      final selfTraits = fetchSelfTraits(action, buff, this);
      final opponentTraits = fetchOpponentTraits(action, buff, null, self: this);
      if (!await buff.shouldActivateBuff(battleData, selfTraits, opponentTraits: opponentTraits)) continue;
      if (!useBuff) return true;
      // A single gain attempt spends one use of every matching prohibition
      if (buff.count > 0) buff.setUsed(this, battleData);
      blocked = true;
    }
    return blocked;
  }

  Future<NpBounds?> getNpBounds(BattleData battleData, {required NpChangeSource source, bool isGain = true}) async {
    if (!isPlayer || (isGain && getBaseTD() == null && getCurrentNP() == null)) return null;
    final cap = getNPCap(tdLv);
    // Skip collecting and filtering buffs on every hit when no NP restrictions are present
    bool restrictsNp(BuffData buff) {
      final type = buff.buff.type;
      return type == BuffType.limitMaxNp || type == BuffType.limitMinNp || type == BuffType.donotGainnp;
    }

    if (!battleBuff.originalActiveList.any(restrictsNp) &&
        !battleBuff.originalPassiveList.any(restrictsNp) &&
        !battleBuff.commandCodeList.any(restrictsNp) &&
        !battleData.fieldBuffs.any(restrictsNp)) {
      return (lower: 0, upper: cap, gainBlocked: false);
    }

    final buffs = getAllBuffs(battleData);
    Future<int?> limit(BuffAction action) async {
      final isLower = action == BuffAction.limitMinNp;
      int? value;
      for (final buff in collectBuffsPerAction(buffs, action)) {
        if (buff.param < 0 || buff.param > cap) continue;
        if (!await buff.shouldActivateBuff(battleData, getTraits())) continue;
        buff.setUsed(this, battleData);
        value = isLower ? max(value ?? 0, buff.param) : min(value ?? cap, buff.param);
      }
      return value;
    }

    if (!isGain && source == .function) {
      final lower = await limit(BuffAction.limitMinNp);
      if (lower != null && np <= lower) return null;
      return (lower: lower ?? 0, upper: await limit(BuffAction.limitMaxNp) ?? cap, gainBlocked: false);
    }

    final upper = await limit(BuffAction.limitMaxNp);
    // Arts chains add NP directly, while hits check the prohibition without spending its count
    final blocked =
        isGain &&
        source != .artsChain &&
        ((upper != null && np >= upper) || await hasNpGainProhibition(battleData, useBuff: source != .hit));
    if (blocked && source == .function) return null;
    return (lower: await limit(BuffAction.limitMinNp) ?? 0, upper: upper ?? cap, gainBlocked: blocked);
  }

  Future<bool> changeNP(
    BattleData battleData,
    int value, {
    bool absolute = false,
    NpChangeSource source = NpChangeSource.function,
  }) async {
    if (!isPlayer) return false;
    final change = absolute ? value - np : value;
    if (change == 0 && source != .turnEnd) return true;
    // Refunding a fractional drain still applies NP bounds without spending gain prohibition
    final isGain = change > 0 && source != .absorbRefund;
    final bounds = await getNpBounds(battleData, source: source, isGain: isGain);
    if (bounds == null) return false;
    final previous = np;
    applyNpChange(change, bounds, roundUp: !absolute);
    // An ordinary charge at the natural cap still succeeds for dependent functions
    return !absolute || np != previous;
  }

  void applyNpChange(int change, NpBounds bounds, {bool roundUp = true, Ref<bool>? maxLimited}) {
    // Blocked hits and turn-end effects still run ClampNp with a zero gain
    final blocked = bounds.gainBlocked && change > 0;
    if (blocked) change = 0;
    np += change;
    if (roundUp && change > 0 && np >= npPityThreshold) {
      np = max(np, ConstData.constants.fullTdPoint);
    }
    // ClampNp applies the lower bound last, even if the two bounds overlap
    maxLimited?.value = blocked || np > bounds.upper;
    np = max(bounds.lower, min(np, bounds.upper));
  }

  static int getNPCap(int npLevel) {
    final capRate = npLevel == 1
        ? 1
        : npLevel < 5
        ? 2
        : 3;
    return ConstData.constants.fullTdPoint * capRate;
  }

  bool isKilledBy(BattleServantData? activator, CommandCardData? currentCard) {
    return activator != null && currentCard != null && lastHitBy == activator && lastHitByCard == currentCard;
  }

  void heal(int heal) {
    if (hasBuffNoProbabilityCheck(BuffAction.donotRecovery)) {
      return;
    }

    if (heal >= 0) {
      gainHp(heal);
    }
  }

  void setHp(int newHp) {
    hp = maxHp < newHp ? maxHp : newHp;
  }

  void gainHp(int gain) {
    final newHp = hp + gain;
    hp = maxHp < newHp ? maxHp : newHp;
  }

  void lossHp(int loss, {bool lethal = false}) {
    final prevHp = hp;
    hp -= loss;
    if (prevHp > 0 && hp <= 0 && !lethal) {
      hp = 1;
    }
  }

  void receiveDamage(int hitDamage) {
    hp -= hitDamage;
  }

  // since Laplace allows minus HP, need to change it to lower limit for accumulation damage calculation
  int _getHpForAccumulationDamage(int hp) {
    final minHp = shiftDeckIndex < shiftNpcIds.length - 1 ? 1 : 0;
    return max(hp, minHp);
  }

  void resetAccumulationDamage() {
    _accumulationDamage = 0;
  }

  // solely used for DamageReflection calculations
  void procAccumulationDamage(int previousHp) {
    _accumulationDamage += _getHpForAccumulationDamage(previousHp) - _getHpForAccumulationDamage(hp);
    _accumulationDamage = _accumulationDamage.clamp(0, maxHp);
  }

  void resetLastHits() {
    lastHitBy = null;
    lastHitByCard = null;
    lastHitByFunc = null;
  }

  void addReducedHp(int damage) {
    reducedHp += damage;
  }

  void clearReducedHp() {
    reducedHp = 0;
  }

  bool hasNextShift(BattleData battleData) {
    return getEnemyShift(battleData, shiftDeckIndex + 1) != null;
  }

  QuestEnemy? getEnemyShift(BattleData battleData, int shiftTo) {
    if (isEnemy) {
      if (shiftTo == -1) {
        return baseEnemy;
      } else if (shiftNpcIds.isNotEmpty && shiftNpcIds.length > shiftTo && shiftTo >= 0) {
        return battleData.enemyDecks[DeckType.shift]?.firstWhereOrNull(
          (questEnemy) => questEnemy.npcId == shiftNpcIds[shiftTo],
        );
      }
    }
    return null;
  }

  Future<void> shift(BattleData battleData) async {
    shiftDeckIndex += 1;
    final nextShift = getEnemyShift(battleData, shiftDeckIndex);
    if (nextShift == null) {
      return;
    }

    niceEnemy = nextShift;
    await loadAi(battleData);

    baseAtk = nextShift.atk;
    _maxHp = nextShift.hp;
    hp = maxHp;
    level = nextShift.lv;
    battleBuff.clearPassive(uniqueId);
  }

  Future<void> skillShift(BattleData battleData, QuestEnemy shiftSvt) async {
    shiftDeckIndex += 1;
    niceEnemy = shiftSvt;
    await loadAi(battleData);

    baseAtk = shiftSvt.atk;
    _maxHp = shiftSvt.hp;
    hp = maxHp;
    level = shiftSvt.lv;
    battleBuff.clearPassive(uniqueId);
  }

  Future<void> changeServant(BattleData battleData, QuestEnemy changeSvt) async {
    changeIndex = changeIndex;
    niceEnemy = changeSvt;
    baseAtk = changeSvt.atk;
    _maxHp = changeSvt.hp;
    // hp = maxHp;
    level = changeSvt.lv;
    battleBuff.clearPassive(uniqueId);
    await loadAi(battleData);
    await battleData.initActorSkills([this]);
  }

  Future<void> transformAlly(BattleData battleData, Servant targetSvt, DataVals dataVals) async {
    final targetSvtId = dataVals.Value!;
    niceSvt = targetSvt;
    final limitCount = dataVals.SetLimitCount;
    if (limitCount != null) {
      if (dataVals.isUseUserSpecifiedLimitCount) {
        // limitCount unchanged
      } else {
        playerSvtData!.limitCount = limitCount;
      }
    }

    // build new skills
    final List<BattleSkillInfoData> newSkillInfos = [];
    for (final skillNum in kActiveSkillNums) {
      final newSkills = (targetSvt.groupedActiveSkills[skillNum] ?? []).toList();
      final hideActives = ConstData.getSvtLimitHides(
        targetSvtId,
        limitCount,
      ).expand((e) => e.activeSkills[skillNum] ?? []).toList();
      newSkills.removeWhere((niceSkill) => hideActives.contains(niceSkill.id));

      final oldInfoData = skillInfoList.firstWhereOrNull((infoData) => infoData.skillNum == skillNum);
      BaseSkill? baseSkill = newSkills.firstWhereOrNull((skill) => skill.id == oldInfoData?.skill?.id);
      baseSkill ??= newSkills.lastWhereOrNull(
        (skill) => skill.strengthStatus == oldInfoData?.skill?.svt.strengthStatus,
      );
      baseSkill ??= newSkills.fold(
        null,
        (prev, next) => prev == null || prev.svt.priority <= prev.svt.priority ? next : prev,
      );

      final newInfoData = BattleSkillInfoData(
        baseSkill,
        provisionedSkills: newSkills,
        skillNum: skillNum,
        type: SkillInfoType.svtSelf,
        skillLv: playerSvtData!.skillLvs.length >= skillNum ? playerSvtData!.skillLvs[skillNum - 1] : 1,
      );
      if (oldInfoData != null) {
        newInfoData.chargeTurn = oldInfoData.chargeTurn;
      }
      newSkillInfos.add(newInfoData);
    }

    skillInfoList = newSkillInfos;

    // build new Td
    final curTd = playerSvtData!.td;
    final newTds = (targetSvt.groupedNoblePhantasms[curTd?.svt.num ?? 1] ?? []).toList();
    final hideTds = ConstData.getSvtLimitHides(targetSvtId, limitCount).expand((e) => e.tds).toList();
    newTds.removeWhere((niceTd) => hideTds.contains(niceTd.id));
    NiceTd? newTd = newTds.firstWhereOrNull((td) => td.id == curTd?.id);
    newTd ??= newTds.lastWhereOrNull((td) => td.strengthStatus == curTd?.strengthStatus);
    newTd ??= newTds.fold(null, (prev, next) => prev == null || prev.priority <= next.priority ? next : prev);

    playerSvtData!.td = newTd;

    if (svtId == 600700) {
      return;
    }

    baseAtk =
        (targetSvt.atkGrowth.getOrNull(playerSvtData!.lv - 1) ?? 0) + playerSvtData!.atkFou + (isGrandSvt ? 1000 : 0);
    _maxHp =
        (targetSvt.hpGrowth.getOrNull(playerSvtData!.lv - 1) ?? 0) +
        playerSvtData!.hpFou +
        (isGrandSvt ? 1000 : 0) +
        (equip1?.hp ?? 0) +
        (equip2?.hp ?? 0) +
        (equip3?.hp ?? 0);
    hp = hp > maxHp ? maxHp : hp;

    for (final actor in battleData.nonnullAllActors) {
      actor.battleBuff.clearClassPassive(uniqueId);
    }
    final passives = await _playerClassPassives(battleData, targetSvt);

    for (final skill in passives) {
      final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtClassPassive);
      await skillInfo.activate(battleData, activator: this, isTransform: true);
    }
  }

  Future<void> transformEnemy(BattleData battleData, QuestEnemy targetEnemy) async {
    niceEnemy = targetEnemy;
    skillInfoList = [
      BattleSkillInfoData(
        targetEnemy.skills.skill1,
        skillNum: 1,
        skillLv: targetEnemy.skills.skillLv1,
        type: SkillInfoType.svtSelf,
      ),
      BattleSkillInfoData(
        targetEnemy.skills.skill2,
        skillNum: 2,
        skillLv: targetEnemy.skills.skillLv2,
        type: SkillInfoType.svtSelf,
      ),
      BattleSkillInfoData(
        targetEnemy.skills.skill3,
        skillNum: 3,
        skillLv: targetEnemy.skills.skillLv3,
        type: SkillInfoType.svtSelf,
      ),
    ];

    if (svtId == 600700) {
      return;
    }
    baseAtk = targetEnemy.atk;
    _maxHp = targetEnemy.hp;
    hp = hp > maxHp ? maxHp : hp;

    for (final actor in battleData.nonnullAllActors) {
      actor.battleBuff.clearClassPassive(uniqueId);
    }
    final List<NiceSkill> passives = targetEnemy.classPassive.classPassive;

    for (final skill in passives) {
      final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtClassPassive);
      await skillInfo.activate(battleData, activator: this, isTransform: true);
    }
  }

  bool isAlive(BattleData battleData, {NiceFunction? function}) {
    if (hp > 0) {
      return true;
    }

    if (hasNextShift(battleData)) {
      return true;
    }

    // no code on this
    return hasBuffNoProbabilityCheck(BuffAction.guts, addTraits: function?.getFuncIndividuality());
  }

  bool isNPSealed() {
    return hasBuffNoProbabilityCheck(BuffAction.donotNoble) ||
        hasBuffNoProbabilityCheck(BuffAction.donotNobleCondMismatch, card: getNPCard());
  }

  bool isSkillSealed(int skillIndex) {
    if (skillInfoList.length <= skillIndex || skillIndex < 0) {
      return false;
    }

    return hasBuffNoProbabilityCheck(BuffAction.donotSkill);
  }

  bool isDonotSkillSelect(int idx) {
    for (final buff in collectBuffsPerAction(battleBuff.validBuffs, BuffAction.donotSkillSelect)) {
      if (buff.shouldActivateBuffNoProbabilityCheck(getTraits()) && buff.vals.Value == idx) {
        return true;
      }
    }
    return false;
  }

  bool isSkillCondFailed(BattleData battleData, int skillIndex) {
    if (skillInfoList.length <= skillIndex || skillIndex < 0) {
      return false;
    }

    final skillInfo = skillInfoList[skillIndex];
    return !canAttack() ||
        skillInfo.skill == null ||
        battleData.hasInvalidSvtSkillTarget(skillInfo.skill, this) ||
        !BattleSkillInfoData.checkSkillScript(battleData, this, skillInfo.skillScript, skillInfo.skillLv);
  }

  bool canUseSkillIgnoreCoolDown(BattleData battleData, int skillIndex) {
    if (skillInfoList.length <= skillIndex || skillIndex < 0) {
      return false;
    }

    return !isSkillSealed(skillIndex) && !isSkillCondFailed(battleData, skillIndex);
  }

  bool canSkillCoolDown(BattleData battleData, int skillIndex) {
    if (skillInfoList.length <= skillIndex || skillIndex < 0) {
      return false;
    }

    return skillInfoList[skillIndex].skill != null && canAttack() && !isSkillSealed(skillIndex);
  }

  bool canOrderChange() {
    return !hasBuffNoProbabilityCheck(BuffAction.donotReplace);
  }

  bool canAttack() {
    return hp > 0 && !hasBuffNoProbabilityCheck(BuffAction.donotAct);
  }

  bool canCommandCard(CommandCardData card) {
    if (!canAttack()) return false;

    return !hasBuffNoProbabilityCheck(BuffAction.donotActCommandtype, card: card);
  }

  bool canSelectNP(BattleData battleData) {
    if (!canNP()) return false;

    final currentNp = getCurrentNP();
    return currentNp != null && currentNp.functions.isNotEmpty && checkNPScript(battleData);
  }

  bool canNP({bool useSelectedNp = false}) {
    final npCard = getNPCard();
    if (npCard == null || npCard.td == null) return false;
    return hasEnoughNp(useSelectedNp: useSelectedNp) && canCommandCard(npCard) && !isNPSealed();
  }

  bool hasEnoughNp({bool useSelectedNp = false}) {
    if (isNpFull()) return true;
    if (isPlayer) {
      final selected = useSelectedNp ? selectedTDNpVal : null;
      if ((selected ?? npPercent) != 0) return false;
    } else if (npLineCount != 0 || niceEnemy!.chargeTurn == 0 || usedNpThisTurn) {
      return false;
    }
    // Card previews and chain checks must not spend the buff.
    return hasBuffNoProbabilityCheck(BuffAction.bufftype252, useBuff: false);
  }

  bool checkNPScript(BattleData battleData) {
    bool checkNpScript = true;
    if (isPlayer) {
      checkNpScript = BattleSkillInfoData.checkSkillScript(battleData, this, getCurrentNP()?.script, tdLv);
    }
    return checkNpScript;
  }

  bool isNpFull() {
    if (isPlayer && np < ConstData.constants.fullTdPoint) {
      return false;
    }
    if (isEnemy && (npLineCount < niceEnemy!.chargeTurn || niceEnemy!.chargeTurn == 0)) {
      return false;
    }
    return true;
  }

  Future<bool> activateSkill(BattleData battleData, int skillIndex) async {
    BattleSkillInfoData? skillInfo = skillInfoList.getOrNull(skillIndex);
    if (skillInfo == null || skillInfo.chargeTurn > 0) return false;

    // in case transform svt changed self or skill
    final _actor = copy(), _skill = skillInfo.copy();
    final param = BattleSkillParams();
    final activated = await skillInfo.activate(battleData, activator: this, param: param);
    if (activated) {
      battleData.recorder.skill(
        battleData: battleData,
        activator: _actor,
        skill: _skill,
        fromPlayer: true,
        uploadEligible: true,
        param: param,
      );

      final allBuffs = getAllBuffs(battleData);
      skillInfo = skillInfoList.getOrNull(skillIndex);
      if (skillInfo != null) {
        int shortenSkillAfterUseSkill = 0;
        for (final buff in collectBuffsPerAction(allBuffs, BuffAction.shortenSkillAfterUseSkill)) {
          final curSkillUseCount = buff.shortenMaxCountEachSkill?.getOrNull(skillIndex);
          if (curSkillUseCount == null || curSkillUseCount > 0) {
            buff.shortenMaxCountEachSkill?[skillIndex] -= 1;
            shortenSkillAfterUseSkill += buff.param;
            buff.setUsed(this, battleData);
          }
        }
        skillInfo.shortenSkill(shortenSkillAfterUseSkill);
      }
    }
    return activated;
  }

  Future<void> activateCommandCode(BattleData battleData, int cardIndex) async {
    final skillInfos = commandCodeSkills.getOrNull(cardIndex);
    if (skillInfos == null) return;

    for (final skill in skillInfos) {
      if (skill.chargeTurn > 0) continue;
      battleData.battleLogger.action('$lBattleName - ${S.current.command_code}: ${skill.lName}');
      await skill.activate(battleData, activator: this);
    }
  }

  NiceTd? getBaseTD() {
    return isPlayer ? playerSvtData!.td : niceEnemy!.noblePhantasm.noblePhantasm;
  }

  NiceTd? getCurrentNP() {
    final buffs = collectBuffsPerAction(battleBuff.validBuffs, BuffAction.tdTypeChange);
    NiceTd? selected;
    for (final buff in buffs.reversed) {
      if (buff.tdTypeChange != null) {
        selected = buff.tdTypeChange!;
        break;
      }
    }

    if (selected != null) {
      return selected;
    }

    NiceTd? td = getBaseTD();
    final tdChangeByBattlePoint = td?.script?.tdChangeByBattlePoint?.firstOrNull;
    if (tdChangeByBattlePoint != null &&
        tdChangeByBattlePoint.phase <=
            BattlePointCalc.determineBattlePointPhase(this, tdChangeByBattlePoint.battlePointId)) {
      return niceSvt?.noblePhantasms.firstWhereOrNull((niceTd) => niceTd.id == tdChangeByBattlePoint.noblePhantasmId) ??
          td;
    }

    return td;
  }

  Future<void> activateNP(BattleData battleData, CommandCardData card, int extraOverchargeLvl) async {
    battleData.battleLogger.action('$lBattleName ${S.current.battle_np_card}');

    final niceTD = getCurrentNP();
    if (niceTD != null) {
      final baseOverCharge = isPlayer ? max(1, np ~/ ConstData.constants.fullTdPoint) : 1;
      int upOverCharge = await getBuffValue(battleData, BuffAction.chagetd);
      if (isPlayer) {
        upOverCharge += extraOverchargeLvl;
      }
      int? overchargeLvl;
      if (battleData.delegate?.decideOC != null) {
        overchargeLvl = battleData.delegate!.decideOC!(this, baseOverCharge, upOverCharge);
      }
      overchargeLvl ??= baseOverCharge + upOverCharge;
      overchargeLvl = overchargeLvl.clamp(1, 5);
      battleData.recorder.setOverCharge(this, card, overchargeLvl);

      await activateBuff(battleData, BuffAction.functionTreasureDeviceBefore, overchargeState: overchargeLvl - 1);

      if (isEnemy) selectedTDNpTurn = npLineCount;
      final full = isNpFull();
      if (!full) {
        await getBuff(battleData, BuffAction.bufftype252);
      }
      final consumedNp = isEnemy ? npLineCount : (full ? np : 0);
      np = 0;
      npLineCount = 0;
      usedNpThisTurn = true;
      final functions = await updateNpFunctions(battleData, niceTD);
      await FunctionExecutor.executeFunctions(
        battleData,
        functions,
        tdLv,
        script: niceTD.script,
        activator: this,
        skillOrTd: niceTD,
        targetedAlly: battleData.getTargetedAlly(this),
        targetedEnemy: battleData.getTargetedEnemy(this),
        card: card,
        overchargeLvl: overchargeLvl,
      );

      // The selection belongs to this NP action, not subsequent skills in the same turn.
      selectedTDNpVal = null;
      selectedTDNpTurn = null;
      await activateBuff(battleData, BuffAction.functionTreasureDeviceAfter, overchargeState: overchargeLvl - 1);
      await activateBuff(
        battleData,
        BuffAction.functionTreasureDeviceAfterMainOnly,
        overchargeState: overchargeLvl - 1,
      );

      for (final svt in battleData.nonnullActors) {
        await svt.activateBuff(
          battleData,
          BuffAction.functionTreasureDevicePostAfter,
          opponent: this,
          consumedNp: consumedNp,
        );
        await svt.activateBuff(
          battleData,
          BuffAction.functionedFunction,
          receivedFunctionsList: svt.receivedFunctionsList,
        );
      }
    }
  }

  List<BuffData> getAllBuffs(BattleData battleData, {BuffsOrder? buffsOrder = BuffsOrder.activeFirst}) {
    final selfBuffs = switch (buffsOrder) {
      null => battleBuff.validBuffsActiveFirst,
      BuffsOrder.activeFirst => battleBuff.validBuffsActiveFirst,
      BuffsOrder.passiveFirst => battleBuff.validBuffs,
      BuffsOrder.addOrder => battleBuff.validBuffsAddOrder,
    };
    return [...selfBuffs, ...battleData.getFieldBuffs(isPlayer)];
  }

  Future<List<NiceFunction>> updateNpFunctions(BattleData battleData, NiceTd niceTd) async {
    final List<NiceFunction> updatedFunctions = niceTd.functions.toList();

    final allBuffs = getAllBuffs(battleData);
    for (final buff in collectBuffsPerAction(allBuffs, BuffAction.functionNpattack)) {
      if (buff.param < 0 || buff.param >= updatedFunctions.length) {
        // replace index not valid for current function list
        continue;
      }

      final skillId = buff.vals.SkillID;
      final skillLv = buff.vals.SkillLV;
      if (skillId != null &&
          skillLv != null &&
          await buff.shouldActivateBuff(battleData, getTraits(addTraits: niceTd.getIndividuality()))) {
        final skill = await battleData.loadSkill(skillId);
        final replacementFunction = skill?.functions.firstOrNull;
        final selectedDataVal = replacementFunction?.svals.getOrNull(skillLv - 1);
        if (skill == null || replacementFunction == null || selectedDataVal == null) {
          battleData.battleLogger.debug(
            'Buff ID [${buff.buff.id}]: ${S.current.skill} [$skillId] ${S.current.battle_invalid}',
          );
          continue;
        }

        final List<DataVals> updatedSvalsList = List.generate(5, (_) => selectedDataVal);
        final updatedReplacementFunction = NiceFunction.fromJson(replacementFunction.toJson());
        updatedReplacementFunction.svals = updatedSvalsList;
        updatedReplacementFunction.svals2 = updatedSvalsList;
        updatedReplacementFunction.svals3 = updatedSvalsList;
        updatedReplacementFunction.svals4 = updatedSvalsList;
        updatedReplacementFunction.svals5 = updatedSvalsList;

        updatedFunctions[buff.param] = updatedReplacementFunction;
        buff.setUsed(this, battleData);
      }
    }

    return updatedFunctions;
  }

  // difference is this is not async
  // not checking anything for maxHpBuffs for now
  int getMaxHpBuffValue({bool percent = false}) {
    final List<BuffAction> buffActions = percent
        ? [BuffAction.maxhpRate, BuffAction.baseHpRate]
        : [BuffAction.maxhpValue, BuffAction.baseHpValue];
    int result = 0;
    for (final buffAction in buffActions) {
      final actionDetails = ConstData.buffActions[buffAction];
      if (actionDetails == null) {
        continue;
      }

      int totalVal = 0;
      int? maxRate;
      int? minRate;

      for (final buff in collectBuffsPerAction(battleBuff.validBuffs, buffAction)) {
        if (buff.shouldActivateBuffNoProbabilityCheck(getTraits())) {
          buff.setUsed(this);
          final value = buff.getValue(this);
          if (actionDetails.plusTypes.contains(buff.buff.type)) {
            totalVal += value;
          } else {
            totalVal -= value;
          }
          maxRate = maxRate == null ? buff.buff.maxRate : max(maxRate, buff.buff.maxRate);
          final extendLowerLimit = buff.buff.script.extendLowerLimit ?? 0;
          minRate = minRate == null ? -extendLowerLimit : min(minRate, -extendLowerLimit);
        }
      }
      result += capBuffValue(actionDetails, totalVal, maxRate, minRate);
    }

    return result;
  }

  // difference is this immediately returns the first buff value instead of summing over all buffs
  Future<int?> getMultiAttackBuffValue(BattleData battleData, CommandCardData card, BattleServantData opponent) async {
    final actionDetails = ConstData.buffActions[BuffAction.multiattack];
    if (actionDetails == null) {
      return null;
    }

    final allBuffs = getAllBuffs(battleData, buffsOrder: BuffsOrder.activeFirst);
    for (final buff in collectBuffsPerAction(allBuffs, BuffAction.multiattack)) {
      if (await buff.shouldActivateBuff(
        battleData,
        getTraits(addTraits: card.traits),
        opponentTraits: opponent.getTraits(),
      )) {
        buff.setUsed(this, battleData);
        final value = buff.getValue(this, opponent, battleData);
        if (actionDetails.plusTypes.contains(buff.buff.type)) {
          return value;
        } else {
          return -value;
        }
      }
    }
    return null;
  }

  Future<int> getBuffValue(
    BattleData battleData,
    BuffAction buffAction, {
    BattleServantData? opponent,
    List<int>? opponentTraitsOverride,
    CommandCardData? card,
    bool isAttack = true,
    List<int>? addTraits,
    bool skipDamage = false, // special logic for defender in damage calculation
    Map<int, int>? highestValuePerGroup,
  }) async {
    final actionDetails = ConstData.buffActions[buffAction];
    // not actionable if no actionDetails present
    if (actionDetails == null) return 0;

    int totalVal = 0;
    int? maxRate;
    int? minRate;

    final allBuffs = getAllBuffs(battleData);
    for (final buff in collectBuffsPerAction(allBuffs, buffAction)) {
      final List<int> selfTraits = fetchSelfTraits(
        buffAction,
        buff,
        this,
        cardData: card,
        isAttack: isAttack,
        addTraits: addTraits,
      );
      final List<int>? opponentTraits =
          opponentTraitsOverride ??
          fetchOpponentTraits(
            buffAction,
            buff,
            opponent,
            self: this,
            cardData: card,
            isAttack: !isAttack,
            addTraits: addTraits,
          );
      if (await buff.shouldActivateBuff(battleData, selfTraits, opponentTraits: opponentTraits)) {
        if (skipDamage && ConstData.constantStr.notReduceCountWithNoDamageBuff.contains(buff.buff.type.value)) {
          continue;
        }

        buff.setUsed(this, battleData);

        int value = buff.getValue(this, opponent, battleData);
        final plusAction = actionDetails.plusAction;
        if (value > 0 && plusAction != BuffAction.none) {
          final effectiveness = await getBuffValueFixedTraits(
            battleData,
            plusAction,
            selfTraits: buff.getTraits(),
            opponent: opponent,
          );
          value = (value * toModifier(effectiveness)).toInt();
        }

        final buffRate = await getBuffRateValue(battleData, buff.getTraits(), opponent: opponent);
        value = (value * (toModifier(buffRate))).toInt();

        if (actionDetails.plusTypes.contains(buff.buff.type)) {
          final fieldGroup = buff.vals.ApplyHighestValueInFieldGroup;
          if (fieldGroup != null && highestValuePerGroup != null) {
            final currentHighest = highestValuePerGroup[fieldGroup] ?? 0;
            highestValuePerGroup[fieldGroup] = max(currentHighest, value);
            value = max(0, value - currentHighest);
          }

          totalVal += value;
        } else {
          totalVal -= value;
        }
        maxRate = maxRate == null ? buff.buff.maxRate : max(maxRate, buff.buff.maxRate);
        final extendLowerLimit = buff.buff.script.extendLowerLimit ?? 0;
        minRate = minRate == null ? -extendLowerLimit : min(minRate, -extendLowerLimit);
      }
    }
    return capBuffValue(actionDetails, totalVal, maxRate, minRate);
  }

  // for actions that doesn't follow standard procedure & plusActions
  Future<int> getBuffValueFixedTraits(
    BattleData battleData,
    BuffAction buffAction, {
    required List<int> selfTraits,
    List<int>? opponentTraits,
    BattleServantData? opponent,
  }) async {
    final actionDetails = ConstData.buffActions[buffAction];
    // not actionable if no actionDetails present
    if (actionDetails == null) return 0;

    int totalVal = 0;
    int? maxRate;
    int? minRate;

    final allBuffs = getAllBuffs(battleData);
    for (final buff in collectBuffsPerAction(allBuffs, buffAction)) {
      if (await buff.shouldActivateBuff(battleData, selfTraits, opponentTraits: opponentTraits)) {
        buff.setUsed(this, battleData);

        int value = buff.getValue(this, opponent, battleData);
        final plusAction = actionDetails.plusAction;
        if (value > 0 && plusAction != BuffAction.none) {
          final effectiveness = await getBuffValueFixedTraits(
            battleData,
            plusAction,
            selfTraits: buff.getTraits(),
            opponent: opponent,
          );
          value = (value * toModifier(effectiveness)).toInt();
        }

        final buffRate = await getBuffRateValue(battleData, buff.getTraits(), opponent: opponent);
        value = (value * (toModifier(buffRate))).toInt();

        if (actionDetails.plusTypes.contains(buff.buff.type)) {
          totalVal += value;
        } else {
          totalVal -= value;
        }
        maxRate = maxRate == null ? buff.buff.maxRate : max(maxRate, buff.buff.maxRate);
        final extendLowerLimit = buff.buff.script.extendLowerLimit ?? 0;
        minRate = minRate == null ? -extendLowerLimit : min(minRate, -extendLowerLimit);
      }
    }
    return capBuffValue(actionDetails, totalVal, maxRate, minRate);
  }

  // separate method for buffRate to avoid stackOverflow
  Future<int> getBuffRateValue(BattleData battleData, List<int> buffTraits, {BattleServantData? opponent}) async {
    final actionDetails = ConstData.buffActions[BuffAction.buffRate];
    // not actionable if no actionDetails present
    if (actionDetails == null) {
      return 0;
    }

    int totalVal = 0;
    int? maxRate;
    int? minRate;

    final allBuffs = getAllBuffs(battleData);
    for (final buff in collectBuffsPerAction(allBuffs, BuffAction.buffRate)) {
      if (await buff.shouldActivateBuff(battleData, buffTraits)) {
        buff.setUsed(this, battleData);

        int value = buff.getValue(this, opponent, battleData);

        if (actionDetails.plusTypes.contains(buff.buff.type)) {
          totalVal += value;
        } else {
          totalVal -= value;
        }
        maxRate = maxRate == null ? buff.buff.maxRate : max(maxRate, buff.buff.maxRate);
        final extendLowerLimit = buff.buff.script.extendLowerLimit ?? 0;
        minRate = minRate == null ? -extendLowerLimit : min(minRate, -extendLowerLimit);
      }
    }
    return capBuffValue(actionDetails, totalVal, maxRate, minRate);
  }

  // this is too complicated since it also touches preventDeathByDamage & turnendHpReduceToRegain & there are two
  // types of plus actions (kinda) funcHpReduce & funcHpReduceValue
  Future<int> getBuffValueForTurnEndHpReduce(BattleData battleData, {bool isValueForHeal = false}) async {
    final actionDetails = ConstData.buffActions[BuffAction.turnendHpReduce];
    if (actionDetails == null) {
      return 0;
    }

    int nonPreventableValue = 0;
    int preventableValue = 0;
    int? maxRate;
    int? minRate;
    final allBuffs = getAllBuffs(battleData);
    final List<BuffData> preventDeaths = collectBuffsPerAction(allBuffs, BuffAction.preventDeathByDamage);
    final List<BuffData> activatedPreventDeaths = [];

    final List<BuffData> turnEndHpReduceToRegainBuffs = collectBuffsPerAction(
      allBuffs,
      BuffAction.turnendHpReduceToRegain,
    );

    for (final turnEndHpReduce in collectBuffsPerAction(allBuffs, BuffAction.turnendHpReduce)) {
      // making assumption that turnendHpReduce should always apply, not checking indivs

      // check turnendHpReduceToRegain
      bool shouldConvertToHeal = false;
      for (final turnEndHpReduceToRegain in turnEndHpReduceToRegainBuffs) {
        if (await turnEndHpReduceToRegain.shouldActivateBuff(battleData, turnEndHpReduce.getTraits())) {
          shouldConvertToHeal = true;
          turnEndHpReduceToRegain.setUsed(this, battleData);
          break;
        }
      }

      if (isValueForHeal != shouldConvertToHeal) {
        continue;
      }

      turnEndHpReduce.setUsed(this, battleData);
      final funcHpReduce = await getBuffValueFixedTraits(
        battleData,
        BuffAction.funcHpReduce,
        selfTraits: turnEndHpReduce.getTraits(),
      );
      final funcHpReduceValue = await getBuffValueFixedTraits(
        battleData,
        BuffAction.funcHpReduceValue,
        selfTraits: turnEndHpReduce.getTraits(),
      );

      int value = (toModifier(funcHpReduce) * turnEndHpReduce.getValue(this)).toInt();
      value = max(value + funcHpReduceValue, 0);

      final buffRate = await getBuffRateValue(battleData, turnEndHpReduce.getTraits());
      value = (value * (toModifier(buffRate))).toInt();

      final shouldPreventDeath = preventDeaths.any((preventDeath) {
        final shouldActivate = preventDeath.shouldActivateBuffNoProbabilityCheck(
          [],
          opponentTraits: turnEndHpReduce.getTraits(),
        );
        if (shouldActivate) {
          activatedPreventDeaths.add(preventDeath);
        }
        return shouldActivate;
      });

      // turnendHpReduce has no minus type
      if (shouldPreventDeath) {
        preventableValue += value;
      } else {
        nonPreventableValue += value;
      }

      maxRate = maxRate == null ? turnEndHpReduce.buff.maxRate : max(maxRate, turnEndHpReduce.buff.maxRate);
      final extendLowerLimit = turnEndHpReduce.buff.script.extendLowerLimit ?? 0;
      minRate = minRate == null ? -extendLowerLimit : min(minRate, -extendLowerLimit);
    }

    int finalValue = preventableValue + nonPreventableValue;
    if (!isValueForHeal && hp <= finalValue && hp > nonPreventableValue && preventableValue > 0) {
      finalValue = hp - 1;
      for (final buff in activatedPreventDeaths) {
        buff.setUsed(this, battleData);
      }
    }

    return capBuffValue(actionDetails, finalValue, maxRate, minRate);
  }

  // For doNot type buffActions. Since during rendering can't wait for user input,
  // so assuming these buffs do not check for probability.
  // E.g. a stun buff having 60% chance doesn't make sense
  bool hasBuffNoProbabilityCheck(
    BuffAction buffAction, {
    bool useBuff = true,
    BattleServantData? opponent,
    CommandCardData? card,
    List<int>? addTraits,
  }) {
    for (final buff in collectBuffsPerAction(battleBuff.validBuffs, buffAction)) {
      final List<int> selfTraits = fetchSelfTraits(buffAction, buff, this, cardData: card, addTraits: addTraits);
      final List<int>? opponentTraits = fetchOpponentTraits(
        buffAction,
        buff,
        opponent,
        self: this,
        cardData: card,
        addTraits: addTraits,
      );
      if (buff.shouldActivateBuffNoProbabilityCheck(selfTraits, opponentTraits: opponentTraits)) {
        if (useBuff) buff.setUsed(this);
        return true;
      }
    }
    return false;
  }

  Future<bool> hasBuff(
    BattleData battleData,
    BuffAction buffAction, {
    BattleServantData? opponent,
    CommandCardData? card,
    List<int>? addTraits,
  }) async {
    return await getBuff(battleData, buffAction, opponent: opponent, card: card, addTraits: addTraits, useBuff: true) !=
        null;
  }

  Future<BuffData?> getBuff(
    BattleData battleData,
    BuffAction buffAction, {
    BattleServantData? opponent,
    CommandCardData? card,
    List<int>? addTraits,
    bool useBuff = true,
  }) async {
    final allBuffs = getAllBuffs(battleData);
    for (final buff in collectBuffsPerAction(allBuffs, buffAction)) {
      final List<int> selfTraits = fetchSelfTraits(buffAction, buff, this, cardData: card, addTraits: addTraits);
      final List<int>? opponentTraits = fetchOpponentTraits(
        buffAction,
        buff,
        opponent,
        self: this,
        cardData: card,
        addTraits: addTraits,
      );

      if (await buff.shouldActivateBuff(battleData, selfTraits, opponentTraits: opponentTraits)) {
        if (useBuff) {
          buff.setUsed(this, battleData);
        }
        return buff;
      }
    }
    return null;
  }

  Future<BuffData?> getBuffConvert(
    BattleData battleData,
    BuffData buffData,
    Buff buff,
    BattleServantData? activator,
  ) async {
    final allBuffs = getAllBuffs(battleData);
    for (final convertBuff in collectBuffsPerAction(allBuffs, BuffAction.buffConvert)) {
      if (await convertBuff.shouldActivateBuff(
        battleData,
        fetchSelfTraits(BuffAction.buffConvert, convertBuff, this),
        opponentTraits: fetchOpponentTraits(BuffAction.buffConvert, convertBuff, activator),
        buffToCheck: buff,
      )) {
        return convertBuff;
      }
    }
    return null;
  }

  Future<bool> activateBuff(
    BattleData battleData,
    BuffAction buffAction, {
    BattleServantData? opponent,
    CommandCardData? card,
    int? overchargeState,
    BattleSkillInfoData? skillInfo,
    List<NiceFunction>? receivedFunctionsList,
    int? consumedNp,
    BuffsOrder? buffsOrder,
  }) async {
    return await activateBuffs(
      battleData,
      [buffAction],
      opponent: opponent,
      card: card,
      overchargeState: overchargeState,
      skillInfo: skillInfo,
      receivedFunctionsList: receivedFunctionsList,
      consumedNp: consumedNp,
      buffsOrder: buffsOrder,
    );
  }

  Future<int> applyChangeBuffUseRate(BattleData battleData, BuffData buffToApply, List<int>? opponentTraits) async {
    final allBuffs = getAllBuffs(battleData);
    final overwriteBuffRates = collectBuffsPerAction(allBuffs, BuffAction.overwriteBuffUseRate);
    int baseRate = buffToApply.vals.UseRate!;
    for (final overwriteBuffRate in overwriteBuffRates) {
      final shouldApply = await overwriteBuffRate.shouldActivateBuff(
        battleData,
        fetchSelfTraits(BuffAction.overwriteBuffUseRate, overwriteBuffRate, this, addTraits: buffToApply.getTraits()),
        opponentTraits: opponentTraits,
      );
      if (shouldApply) {
        overwriteBuffRate.setUsed(this);
        baseRate = overwriteBuffRate.getValue(this);
        break;
      }
    }

    final changeBuffRate = await getBuffValue(
      battleData,
      BuffAction.changeBuffUseRate,
      opponentTraitsOverride: opponentTraits,
      addTraits: buffToApply.getTraits(),
    );
    return baseRate + changeBuffRate;
  }

  Future<bool> activateBuffs(
    BattleData battleData,
    Iterable<BuffAction> buffActions, {
    BattleServantData? opponent,
    CommandCardData? card,
    int? overchargeState,
    BattleSkillInfoData? skillInfo,
    List<NiceFunction>? receivedFunctionsList,
    int? consumedNp,
    BuffsOrder? buffsOrder,
  }) async {
    bool activated = false;
    final allBuffs = getAllBuffs(battleData, buffsOrder: buffsOrder);
    for (final buffAction in buffActions) {
      for (final buff in collectBuffsPerAction(allBuffs, buffAction)) {
        final List<int> selfTraits = fetchSelfTraits(buffAction, buff, this, cardData: card);
        List<int>? opponentTraits = fetchOpponentTraits(buffAction, buff, opponent, cardData: card);

        int actorTargetFlag = 0;
        if (opponent == this) {
          actorTargetFlag += FuncTriggerActorTargetFlag.self.value;
        } else if (opponent != null) {
          actorTargetFlag += isPlayer != opponent.isPlayer
              ? FuncTriggerActorTargetFlag.opponentsAll.value + FuncTriggerActorTargetFlag.opponents.value
              : FuncTriggerActorTargetFlag.partyOtherAll.value + FuncTriggerActorTargetFlag.partyOther.value;
        }

        final shouldActivate = await buff.shouldActivateBuff(
          battleData,
          selfTraits,
          opponentTraits: opponentTraits,
          skillInfoType: skillInfo?.type,
          receivedFunctionsList: receivedFunctionsList,
          triggeredSkillIds: triggeredSkillIds,
          actorTargetFlag: actorTargetFlag,
        );

        if (!shouldActivate) continue;

        BaseSkill? skill;
        if (buff.buff.type == BuffType.classboardCommandSpellAfterFunction) {
          final spellId = buff.param;
          final targetCommandSpell = db.gameData.classBoards.values
              .expand((e) => e.squares)
              .map((e) => e.targetCommandSpell)
              .firstWhereOrNull((e) => e?.id == spellId);
          if (targetCommandSpell != null) {
            skill = targetCommandSpell.toSkill();
          }
          if (skill == null) {
            battleData.battleLogger.debug(
              'Buff ID [${buff.buff.id}]: ${S.current.command_spell}(classboard) [$spellId] ${S.current.not_found}',
            );
            continue;
          }
          battleData.battleLogger.function(
            '$lBattleName - ${buff.buff.lName.l} ${S.current.command_spell}(classboard) [$spellId]',
          );
        } else {
          final skillId = buff.param;
          skill = await battleData.loadSkill(skillId);
          if (skill == null) {
            battleData.battleLogger.debug(
              'Buff ID [${buff.buff.id}]: ${S.current.skill} [$skillId] ${S.current.not_found}',
            );
            continue;
          }
          battleData.battleLogger.function('$lBattleName - ${buff.buff.lName.l} ${S.current.skill} [$skillId]');
          triggeredSkillIds.add(skillId);
        }
        await FunctionExecutor.executeFunctions(
          battleData,
          skill.functions,
          buff.additionalParam.clamp(1, skill.maxLv),
          script: skill.script,
          activator: this,
          skillOrTd: skill,
          overchargeState: overchargeState,
          ignoreBattlePoints: skillInfo?.skillScript?.IgnoreBattlePointUp,
          targetedAlly: battleData.getTargetedAlly(this),
          targetedEnemy: opponent,
          skillType: skill.type,
          skillInfoType: null,
          consumedNp: consumedNp,
        );
        buff.setUsed(this, battleData);
        activated = true;
      }

      battleData.checkActorStatus();
    }
    return activated;
  }

  // could have removed this method if not for the fact that BuffType.delayFunction
  // does not have a corresponding BuffAction
  Future<bool> activateDelayFunction(BattleData battleData, Iterable<BuffData> buffs) async {
    bool activated = false;
    final List<int> selfTraits = getTraits();
    for (final buff in buffs.toList()) {
      if (await buff.shouldActivateBuff(battleData, selfTraits)) {
        final skillId = buff.param;
        final skill = await battleData.loadSkill(skillId);
        if (skill == null) {
          battleData.battleLogger.debug(
            'Buff ID [${buff.buff.id}]: ${S.current.skill} [$skillId] ${S.current.not_found}',
          );
          continue;
        }
        battleData.battleLogger.function('$lBattleName - ${buff.buff.lName.l} ${S.current.skill} [$skillId]');
        await FunctionExecutor.executeFunctions(
          battleData,
          skill.functions,
          buff.additionalParam.clamp(1, skill.maxLv),
          script: skill.script,
          activator: this,
          skillOrTd: skill,
          targetedAlly: battleData.getTargetedAlly(this),
          targetedEnemy: battleData.getTargetedEnemy(this),
          skillType: skill.type,
        );
        buff.setUsed(this, battleData);
        activated = true;
      }
    }

    battleData.checkActorStatus();
    return activated;
  }

  Future<int> getClassRelation(
    BattleData battleData,
    int curRelation,
    BattleServantData opponent,
    CommandCardData? card,
    bool isDef,
  ) async {
    int relation = curRelation;
    final allBuffs = getAllBuffs(battleData);
    final List<BuffData> buffs = collectBuffsPerAction(allBuffs, BuffAction.overwriteClassRelation);
    for (final buff in buffs.reversed) {
      // did not find corresponding buff
      final shouldActivate = await buff.shouldActivateBuff(
        battleData,
        getTraits(addTraits: card?.traits),
        opponentTraits: opponent.getTraits(),
      );

      if (shouldActivate) {
        buff.setUsed(this, battleData);
        final relationOverwrite = buff.buff.script.relationId!;
        // relation overwrite don't include grand class, but still take effect
        final int oppCurClassId = opponent.logicalClassId;
        final int oppBaseClassId = opponent.isGrandSvt && oppCurClassId == opponent.baseClassId
            ? opponent.originalClassId
            : oppCurClassId;
        final int selfCurClassId = logicalClassId;
        final int selfBaseClassId = isGrandSvt && selfCurClassId == baseClassId ? originalClassId : selfCurClassId;

        RelationOverwriteDetail? overwrite;
        if (isDef) {
          final details = relationOverwrite.defSide[oppCurClassId] ?? relationOverwrite.defSide[oppBaseClassId];
          if (details != null) {
            overwrite = details[selfCurClassId] ?? details[selfBaseClassId];
          }
        } else {
          final details = relationOverwrite.atkSide[selfCurClassId] ?? relationOverwrite.atkSide[selfBaseClassId];
          if (details != null) {
            overwrite = details[oppCurClassId] ?? details[oppBaseClassId];
          }
        }

        if (overwrite != null) {
          final overwriteValue = overwrite.damageRate;
          switch (overwrite.type) {
            case ClassRelationOverwriteType.overwriteForce:
              relation = overwriteValue;
              break;
            case ClassRelationOverwriteType.overwriteMoreThanTarget:
              relation = min(overwriteValue, relation);
              break;
            case ClassRelationOverwriteType.overwriteLessThanTarget:
              relation = max(overwriteValue, relation);
              break;
          }
        }
      }
    }
    return relation;
  }

  bool isBuffStackable(int buffGroup) {
    return battleBuff.validBuffs.every((buff) => buff.canStack(buffGroup));
  }

  void addBuff(BuffData buffData, {bool isPassive = false, bool isCommandCode = false}) {
    if (isCommandCode) {
      battleBuff.commandCodeList.add(buffData);
    } else {
      battleBuff.addBuff(buffData, isPassive: isPassive);
    }
  }

  void clearCommandCodeBuffs() {
    battleBuff.commandCodeList.clear();
  }

  void updateActState(BattleData battleData) {
    final Map<int, bool> curBuffActState = {};
    final List<BuffData> indivBuffs = [];
    final List<BuffData> otherBuffs = [];
    final List<BuffData> changedActBuffs = [];
    int rankUps = 0;

    for (final buff in battleBuff.getAllBuffs()) {
      if (ConstData.checkPlusTypes([BuffAction.individualityAdd, BuffAction.individualitySub], buff.buff.type)) {
        indivBuffs.add(buff);
      } else {
        curBuffActState[buff.addOrder] = buff.checkAct();
        otherBuffs.add(buff);
      }
    }

    for (final buff in indivBuffs) {
      buff.updateActState(battleData, this);
    }

    for (final buff in otherBuffs) {
      buff.updateActState(battleData, this);
      final newAct = buff.checkAct();
      if (newAct != curBuffActState[buff.addOrder]) {
        changedActBuffs.add(buff);
      }

      if (newAct && ConstData.checkPlusType(BuffAction.skillRankChange, buff.buff.type)) {
        rankUps += 1;
      }
    }

    updateActProcessing(changedActBuffs);

    for (final skill in skillInfoList) {
      skill.setRankUp(rankUps);
    }

    refreshBattlePointMax();
  }

  void useBuffOnce(BattleData battleData) {
    battleBuff.getAllBuffs().forEach((buff) {
      if (buff.isUsed) {
        buff.useOnce();
      }
    });
    battleBuff.checkUsedBuff(battleData);
    battleBuff.commandCodeList.removeWhere((buff) => buff.checkBuffClear(battleData));
  }

  Future<void> enterField(BattleData battleData) async {
    await activateBuff(battleData, BuffAction.functionEntry);
  }

  Future<void> death(BattleData battleData) async {
    // DataVals.OpponentOnly? revengeOpp : revenge
    if (await activateBuff(battleData, BuffAction.functionDead)) {
      for (final svt in battleData.nonnullActors) {
        svt.clearReducedHp();
      }
    }

    battleData.fieldBuffs.removeWhere(
      (buff) => buff.vals.isRemoveFieldBuffActorDeath && buff.activatorUniqueId == uniqueId,
    );
    battleData.battleLogger.action('$lBattleName ${S.current.battle_death}');
    if (isPlayer) {
      battleData.refillCardDeck();

      for (final svt in battleData.nonnullPlayers) {
        svt.battleBuff.removeBuffOfType(BuffType.fixCommandcard);
      }
    }
  }

  Future<void> startOfMyTurn(BattleData battleData) async {
    await activateBuff(battleData, BuffAction.functionSelfturnstart);
  }

  Future<void> endOfMyTurn(BattleData battleData) async {
    battleBuff.turnProgress();
    final allBuffs = getAllBuffs(battleData);
    final lastSelfTurnProgressFunctions = collectBuffsPerType(allBuffs, BuffType.lastSelfturnprogressFunction);
    await activateDelayFunction(battleData, lastSelfTurnProgressFunctions.where((buff) => buff.logicTurn == 0));

    // check guts after lastSelfturnprogressFunction
    if (hp <= 0) {
      if (hasNextShift(battleData)) {
        hp = 1;
      } else {
        final gutsActivated = await activateGuts(battleData);
        if (!gutsActivated) {
          resetLastHits();
        }
      }
    }

    String turnEndLog = '';

    if (isEnemy) {
      if (!usedNpThisTurn && !isNPSealed() && niceEnemy!.chargeTurn > 0) {
        final turnEndNP = await getBuffValue(battleData, BuffAction.turnvalNp);
        changeNPLineCount(1 + turnEndNP);

        if (turnEndNP != 0) {
          turnEndLog += ' - NP: $turnEndNP';
        }
      }
    } else {
      for (int skillIdx = 0; skillIdx < skillInfoList.length; skillIdx++) {
        final skill = skillInfoList[skillIdx];
        if (canSkillCoolDown(battleData, skillIdx)) {
          skill.turnEnd();
        }
      }

      for (final skills in commandCodeSkills) {
        for (final skill in skills) {
          skill.turnEnd();
        }
      }
    }
    usedNpThisTurn = false;

    // processing turnEndHeal
    final currentHp = hp;
    final turnEndHeal =
        await getBuffValue(battleData, BuffAction.turnendHpRegain) +
        await getBuffValueForTurnEndHpReduce(battleData, isValueForHeal: true);
    if (turnEndHeal != 0) {
      final healReceiveEff = await getBuffValue(battleData, BuffAction.gainHp);
      final finalHeal = (turnEndHeal * toModifier(healReceiveEff)).toInt();
      heal(finalHeal);
      procAccumulationDamage(currentHp);

      turnEndLog += ' - ${S.current.battle_heal} HP: $finalHeal';
    }

    // processing turnEndDamage
    int turnEndDamage = await getBuffValueForTurnEndHpReduce(battleData);
    if (turnEndDamage != 0) {
      if (turnEndDamage > currentHp && battleData.isWaveCleared) {
        turnEndDamage = currentHp - 1;
      }
      lossHp(turnEndDamage, lethal: true);
      actionHistory.add(
        BattleServantActionHistory(
          actType: BattleServantActionHistoryType.reduceHp,
          targetUniqueId: -1,
          isOpponent: false,
        ),
      );
      turnEndLog += ' - dot ${S.current.battle_damage}: $turnEndDamage';
    }

    // check guts after dot (reduceHp)
    if (hp <= 0) {
      if (hasNextShift(battleData)) {
        hp = 1;
      } else {
        final gutsActivated = await activateGuts(battleData);
        if (!gutsActivated) {
          resetLastHits();
        }
      }
    }

    // processing turnEndStar
    final turnEndStar = await getBuffValue(battleData, BuffAction.turnendStar);
    if (turnEndStar != 0) {
      battleData.changeStar(turnEndStar);

      turnEndLog += ' - ${S.current.critical_star}: $turnEndStar';
    }

    // processing turnEndNp
    if (isPlayer) {
      final turnEndNP = await getBuffValue(battleData, BuffAction.turnendNp);
      final previous = np;
      await changeNP(battleData, turnEndNP, source: .turnEnd);
      if (np != previous) {
        turnEndLog += ' - NP: ${((np - previous) / 100).toStringAsFixed(2)}%';
      }
    }

    if (turnEndLog.isNotEmpty) {
      battleData.battleLogger.debug('$lBattleName - ${S.current.battle_turn_end}$turnEndLog');
    }
  }

  Future<void> triggerSelfTurnEnd(BattleData battleData) async {
    final delayedFunctions = collectBuffsPerType(getAllBuffs(battleData), BuffType.delayFunction);
    await activateBuff(battleData, BuffAction.functionSelfturnend);

    // check guts after selfturnendFunction
    if (hp <= 0) {
      if (hasNextShift(battleData)) {
        hp = 1;
      } else {
        final gutsActivated = await activateGuts(battleData);
        if (!gutsActivated) {
          resetLastHits();
        }
      }
    }

    await activateDelayFunction(battleData, delayedFunctions.where((buff) => buff.logicTurn == 0));

    battleBuff.selfTurnPass();

    battleData.checkActorStatus();
  }

  Future<void> endOfYourTurn(BattleData battleData) async {
    clearReducedHp();
    attacked = false;

    final allBuffs = getAllBuffs(battleData);
    final delayedFunctions = collectBuffsPerType(allBuffs, BuffType.delayFunction);
    await activateDelayFunction(battleData, delayedFunctions.where((buff) => buff.logicTurn == 0));
    await activateBuff(battleData, BuffAction.functionReflection);
    resetAccumulationDamage();

    battleData.checkActorStatus();
  }

  Future<bool> activateGuts(BattleData battleData) async {
    BuffData? gutsToApply;
    final BuffAction gutsActionToCheck = hasNextShift(battleData) ? BuffAction.shiftGuts : BuffAction.guts;
    final allBuffs = getAllBuffs(battleData);
    for (final buff in collectBuffsPerAction(allBuffs, gutsActionToCheck)) {
      if (buff.count == 0) {
        // illegal guts
        continue;
      }

      // no code found on whether ckSelf actually checks anything
      final oppoTraits = fetchOpponentTraits(
        BuffAction.guts,
        buff,
        lastHitBy,
        addTraits: lastHitByFunc?.getFuncIndividuality(),
      );
      if (await buff.shouldActivateBuff(battleData, [], opponentTraits: oppoTraits)) {
        if (gutsToApply == null || (gutsToApply.irremovable && !buff.irremovable)) {
          gutsToApply = buff;
        }
      }
    }

    if (gutsToApply != null) {
      await activateBuff(battleData, BuffAction.functionGutsBefore, opponent: lastHitBy);
      for (final svt in battleData.nonnullActors) {
        await svt.activateBuff(battleData, BuffAction.functionMultiGutsBefore, opponent: this);
      }

      gutsToApply.setUsed(this, battleData);
      final value = gutsToApply.getValue(this);
      final isRatio = gutsToApply.buff.type == BuffType.gutsRatio || gutsToApply.buff.type == BuffType.shiftGutsRatio;
      final baseGutsHp = isRatio ? (toModifier(value) * maxHp).floor() : value;
      final gutsHpModifier = toModifier(await getBuffValue(battleData, BuffAction.gutsHp));
      hp = (baseGutsHp * gutsHpModifier).toInt();
      hp = hp.clamp(1, maxHp);
      clearReducedHp();
      procAccumulationDamage(1); // guts always proc with previousHp = 1

      battleData.battleLogger.action(
        '$lBattleName - ${gutsToApply.buff.lName.l} - '
        '${!isRatio ? value : '${(value / 10).toStringAsFixed(1)}%'}',
      );

      // no corresponding code, but there is one instance that has ckOpsIndiv in an Event quest.
      // Therefore, I think here Ops refer to the svt which kills the current svt
      if (await activateBuff(battleData, BuffAction.functionGuts, opponent: lastHitBy)) {
        for (final svt in battleData.nonnullActors) {
          svt.clearReducedHp();
        }
      }
      return true;
    }

    resetLastHits();

    return false;
  }

  int getRevengeTargetUniqueId() {
    for (final action in actionHistory.reversed) {
      if (action.isDamage && action.targetUniqueId != uniqueId) {
        return action.targetUniqueId;
      }
    }
    return -1;
  }

  int getRevengeTargetUniqueIdFromOpponent() {
    for (final action in actionHistory.reversed) {
      if (action.isDamage && action.isOpponent && action.targetUniqueId != uniqueId) {
        return action.targetUniqueId;
      }
    }
    return -1;
  }

  BattleServantData copy() {
    return BattleServantData._(isPlayer: isPlayer, isGrandSvt: isGrandSvt, isUseGrandBoard: isUseGrandBoard)
      ..eventId = eventId
      ..niceEnemy = niceEnemy
      ..baseEnemy = baseEnemy
      ..niceSvt = niceSvt
      ..svtAi = svtAi
      ..playerSvtData = playerSvtData?.copy()
      ..fieldIndex = fieldIndex
      ..deckIndex = deckIndex
      ..uniqueId = uniqueId
      ..svtId = svtId
      ..level = level
      ..bondLv = bondLv
      ..startingPosition = startingPosition
      ..curBattlePoints = {for (final entry in curBattlePoints.entries) entry.key: entry.value.copy()}
      ..baseAtk = baseAtk
      ..hp = hp
      .._maxHp = _maxHp
      ..np = np
      ..npLineCount = npLineCount
      ..usedNpThisTurn = usedNpThisTurn
      ..selectedTDNpVal = selectedTDNpVal
      ..selectedTDNpTurn = selectedTDNpTurn
      ..reducedHp = reducedHp
      .._accumulationDamage = _accumulationDamage
      ..skillInfoList = skillInfoList
          .map((e) => e.copy())
          .toList() // copy
      ..equip1 = equip1?.copy()
      ..equip2 = equip2?.copy()
      ..equip3 = equip3?.copy()
      ..battleBuff = battleBuff.copy()
      ..commandCodeSkills = commandCodeSkills.map((skills) => skills.map((skill) => skill.copy()).toList()).toList()
      ..shiftNpcIds = shiftNpcIds.toList()
      ..shiftLowLimit = shiftLowLimit
      ..shiftDeckIndex = shiftDeckIndex
      ..changeNpcIds = changeNpcIds.toList()
      ..changeIndex = changeIndex
      ..actionHistory = actionHistory.toList(); //copy
  }
}

class BattlePointData {
  int value;
  int? maxValue;

  BattlePointData({required this.value, required this.maxValue});

  BattlePointData copy() => BattlePointData(value: value, maxValue: maxValue);
}

class BattleServantActionHistory {
  final BattleServantActionHistoryType actType;
  final int targetUniqueId;
  // final int waveCount;
  final bool isOpponent;

  BattleServantActionHistory({
    required this.actType,
    required this.targetUniqueId,
    // required this.waveCount,
    required this.isOpponent,
  });

  bool get isDamage => actType.isDamage;

  void copy() {}
}

enum BattleServantActionHistoryType {
  none,
  damageCommand,
  damageTd,
  hploss,
  instantDeath,
  reduceHp,
  damageReflection,
  damageValue;

  bool get isDamage => this != none;
}

enum BuffsOrder { activeFirst, passiveFirst, addOrder }
