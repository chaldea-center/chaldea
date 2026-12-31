import 'dart:math' show min;

import 'package:chaldea/app/battle/functions/add_field_change_to_field.dart';
import 'package:chaldea/app/battle/functions/add_state.dart';
import 'package:chaldea/app/battle/functions/battle_point_calc.dart';
import 'package:chaldea/app/battle/functions/break_gauge_up.dart';
import 'package:chaldea/app/battle/functions/damage.dart';
import 'package:chaldea/app/battle/functions/damage_np_counter.dart';
import 'package:chaldea/app/battle/functions/gain_hp.dart';
import 'package:chaldea/app/battle/functions/gain_hp_from_targets.dart';
import 'package:chaldea/app/battle/functions/gain_np.dart';
import 'package:chaldea/app/battle/functions/gain_np_from_targets.dart';
import 'package:chaldea/app/battle/functions/gain_np_target_sum.dart';
import 'package:chaldea/app/battle/functions/gain_star.dart';
import 'package:chaldea/app/battle/functions/hasten_npturn.dart';
import 'package:chaldea/app/battle/functions/instant_death.dart';
import 'package:chaldea/app/battle/functions/move_state.dart';
import 'package:chaldea/app/battle/functions/replace_member.dart';
import 'package:chaldea/app/battle/functions/skill_charge_turn.dart';
import 'package:chaldea/app/battle/functions/sub_state.dart';
import 'package:chaldea/app/battle/functions/transform_servant.dart';
import 'package:chaldea/app/battle/functions/update_entry_positions.dart';
import 'package:chaldea/app/battle/interactions/choose_targets.dart';
import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';
import 'package:chaldea/models/gamedata/individuality.dart';
import 'package:chaldea/utils/extension.dart';

import '../../api/atlas.dart';
import '../interactions/act_set_select.dart';
import '../utils/battle_logger.dart';
import 'buff_turn_count.dart';
import 'call_servant.dart';
import 'move_to_last_sub_member.dart';
import 'shift_servant.dart';
import 'sub_field_buff.dart';

class FunctionExecutor {
  FunctionExecutor._();

  static Future<void> executeCustomSkill({
    required BattleData battleData,
    required int skillId,
    BattleServantData? activator,
    BattleServantData? target,
    int? skillLv,
  }) async {
    final skill = await battleData.loadSkill(skillId);
    final actSkillLv = skillLv ?? 1;
    if (skill != null) {
      await FunctionExecutor.executeFunctions(
        battleData,
        skill.functions,
        actSkillLv.clamp(1, skill.maxLv),
        script: skill.script,
        activator: activator,
        targetedAlly: battleData.getTargetedAlly(activator),
        targetedEnemy: target,
        skillType: skill.type,
        skillInfoType: null,
      );
    }
  }

  static Future<void> executeFunctions(
    BattleData battleData,
    List<NiceFunction> functions,
    int skillLevel, {
    SkillScript? script,
    int? targetTdType,
    BattleServantData? activator,
    BattleServantData? targetedAlly,
    BattleServantData? targetedEnemy,
    CommandCardData? card,
    int overchargeLvl = 1,
    int? overchargeState,
    List<int>? ignoreBattlePoints,
    SkillType? skillType,
    SkillInfoType? skillInfoType,
    SkillOrTd? skillOrTd,
    int? selectedActionIndex,
    int? effectiveness,
    bool defaultToPlayer = true,
    BattleSkillParams? param,
    bool isTransform = false,
    int? consumedNp,
  }) async {
    await battleData.withFunctions(() async {
      Map<int, List<NiceFunction>> actSets = {};
      for (final func in functions) {
        if (!validateFunctionTargetTeam(func, activator?.isPlayer ?? defaultToPlayer)) continue;

        final dataVal = FunctionExecutor.getDataVals(func, skillLevel, overchargeLvl);
        if ((dataVal.ActSet ?? 0) != 0 && (dataVal.ActSetWeight ?? 0) > 0) {
          actSets.putIfAbsent(dataVal.ActSet!, () => []).add(func);
        }
      }
      int? selectedActSet;
      if (actSets.isNotEmpty) {
        if (battleData.delegate?.actWeight != null) {
          selectedActSet = await battleData.delegate!.actWeight!(activator);
        } else if (battleData.mounted) {
          selectedActSet = await FuncActSetSelector.show(battleData, actSets);
          battleData.replayDataRecord.actWeightSelections.add(selectedActSet);
          if (selectedActSet != null && selectedActSet > 0) {
            final allowedActSets = ConstData.laplaceUploadActSetAllowedValues[skillOrTd?.id] ?? const [];
            if (!allowedActSets.contains(selectedActSet)) {
              battleData.recorder.reasons.setUpload(
                allowedActSets.isEmpty
                    ? "ActSetWeight: Must skip random effects"
                    : 'ActSetWeight: Only ${Transl.miscScope('SelectAddInfo')('Option').l} ${allowedActSets.join("/")} allowed',
              );
            }
          }
        }
      }
      param?.actSet = selectedActSet;
      for (int index = 0; index < functions.length; index += 1) {
        if (battleData.checkDuplicateFuncData[index] == null) {
          battleData.checkDuplicateFuncData[index] = {};
        }
        NiceFunction func = functions[index];
        final dataVal = FunctionExecutor.getDataVals(func, skillLevel, overchargeLvl);
        if ((dataVal.ActSet ?? 0) != 0 && dataVal.ActSet != selectedActSet) {
          battleData.functionResults.add(null);
          continue;
        }
        final actMasterGenderType = dataVal.ActMasterGenderType ?? 0;
        if (actMasterGenderType != 0) {
          if (!(db.curUser.isGirl ? actMasterGenderType == 2 : actMasterGenderType == 1)) {
            continue;
          }
        }
        if (isTransform && dataVal.isNotExecOnTransform) {
          continue;
        }

        final updatedResult = await FunctionExecutor.executeFunction(
          battleData,
          func,
          index,
          skillLevel,
          script: script,
          targetTdType: targetTdType,
          activator: activator,
          targetedAlly: targetedAlly,
          targetedEnemy: targetedEnemy,
          card: card,
          overchargeLvl: overchargeLvl,
          overchargeState: overchargeState,
          ignoreBattlePoints: ignoreBattlePoints,
          shouldTrigger: !isDmgFuncType(functions.getOrNull(index - 1)?.funcType),
          shouldDamageRelease: !isDmgFuncType(functions.getOrNull(index + 1)?.funcType),
          skillType: skillType,
          skillInfoType: skillInfoType,
          selectedActionIndex: selectedActionIndex,
          effectiveness: effectiveness,
          defaultToPlayer: defaultToPlayer,
          consumedNp: consumedNp,
        );
        if (!updatedResult) {
          battleData.functionResults.add(null);
        }
      }
      if (script != null && script.additionalSkillId != null) {
        final askillId = script.additionalSkillId!.getOrNull(skillLevel - 1);
        final askillLv = script.additionalSkillLv?.getOrNull(skillLevel - 1) ?? 1;
        if (askillId != null && askillId != 0) {
          final askill = await battleData.loadSkill(askillId);
          final aSkillInfo = BattleSkillInfoData(
            askill,
            type: skillInfoType ?? SkillInfoType.skillAdditional,
            skillLv: askillLv,
          );
          await aSkillInfo.activate(battleData, activator: activator, preferredEnemy: targetedEnemy);
        }
      }
    });
  }

  /// Return value is whether the uniqueIdToFuncResultMap is updated or not
  static Future<bool> executeFunction(
    BattleData battleData,
    NiceFunction function,
    int funcIndex,
    int skillLevel, {
    SkillScript? script,
    int? targetTdType,
    BattleServantData? activator,
    BattleServantData? targetedAlly,
    BattleServantData? targetedEnemy,
    CommandCardData? card,
    int overchargeLvl = 1,
    int? overchargeState,
    List<int>? ignoreBattlePoints,
    bool shouldTrigger = true,
    bool shouldDamageRelease = true,
    SkillType? skillType,
    SkillInfoType? skillInfoType,
    int? selectedActionIndex,
    int? effectiveness,
    bool defaultToPlayer = true,
    int? consumedNp,
  }) async {
    if (!validateFunctionTargetTeam(function, activator?.isPlayer ?? defaultToPlayer)) {
      return false;
    }

    switch (function.funcType) {
      case FuncType.servantFriendshipUp:
      case FuncType.eventDropUp:
      case FuncType.eventPointUp:
      case FuncType.none:
        return false;
      default:
        final fieldTraitString = function.funcquestTvals.isNotEmpty
            ? ' - ${S.current.battle_require_field_traits} ${function.funcquestTvals.map(Transl.traitName)}'
            : '';
        final targetTraitString = function.functvals.isNotEmpty
            ? ' - ${S.current.battle_require_opponent_traits} ${function.functvals.map(Transl.traitName)}'
            : '';
        battleData.battleLogger.function(
          '${activator?.lBattleName ?? S.current.battle_no_source} - '
          '${function.lPopupText.l}'
          '$fieldTraitString'
          '$targetTraitString',
        );
        break;
    }

    DataVals dataVals = getDataVals(function, skillLevel, overchargeLvl);
    if (dataVals.ActSelectIndex != null && dataVals.ActSelectIndex != selectedActionIndex) {
      return false;
    }

    final requiredEventId = dataVals.EventId ?? 0;
    if (requiredEventId != 0 && requiredEventId != battleData.eventId) {
      return false;
    }

    if (activator != null) {
      dataVals = updateDataValsForActivatorConds(dataVals, activator);
    }
    if (effectiveness != null && effectiveness != 1000) {
      dataVals = updateDataValsWithEffectiveness(function, script, dataVals, effectiveness);
    }

    final List<BattleServantData> targets = await acquireFunctionTarget(
      battleData,
      function.funcTargetType,
      activator,
      targetedAlly: targetedAlly,
      targetedEnemy: targetedEnemy,
      funcId: function.funcId,
      defaultToPlayer: defaultToPlayer,
      dataVals: dataVals,
    );

    return await battleData.withFunction(() async {
      for (final target in targets) {
        battleData.setFuncResult(target.uniqueId, false);
      }

      final funcQuestTvalsMatch = Individuality.checkSignedIndivPartialMatch(
        self: battleData.getQuestIndividuality(),
        signedTarget: function.funcquestTvals,
      );

      if (!funcQuestTvalsMatch) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        battleData.battleLogger.function('${S.current.battle_require_field_traits} ${S.current.failed}');
        return true;
      }

      if (dataVals.StarHigher != null && battleData.criticalStars < dataVals.StarHigher!) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        battleData.battleLogger.function(
          '${S.current.critical_star} ${battleData.criticalStars.toStringAsFixed(3)} < '
          '${dataVals.StarHigher}',
        );
        return true;
      }

      // not in updateTargets because these end execution immediately
      if (!_matchesRange(dataVals.CheckSelectedNpRange, activator?.selectedTDNpVal) ||
          !_matchesRange(dataVals.CheckSelectedNpTurnRange, activator?.selectedTDNpTurn) ||
          !_matchesRange(dataVals.TriggeredStarRange, battleData.criticalStars.floor()) ||
          !triggeredPositionCheck(battleData, dataVals) ||
          !triggeredPositionAllCheck(battleData, dataVals) ||
          !triggeredFieldCountCheck(battleData, dataVals, activator?.isPlayer ?? defaultToPlayer)) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        return true;
      }

      final specialFuncTargetCheck = await funcCheckTargetIndividualityTargetType(
        battleData,
        function,
        dataVals,
        activator,
        targetedAlly,
        targetedEnemy,
        defaultToPlayer,
      );
      if (!specialFuncTargetCheck) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        return true;
      }

      final hasAvoidFunctionExecuteSelf =
          await activator?.hasBuff(
            battleData,
            BuffAction.avoidFunctionExecuteSelf,
            addTraits: function.getFuncIndividuality(),
          ) ??
          false;
      if (hasAvoidFunctionExecuteSelf) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        return true;
      }

      updateTargets(battleData, function, funcIndex, dataVals, targets);
      if (targets.isEmpty && (dataVals.TriggeredTargetNpRange != null || dataVals.TriggeredTargetNpTurnRange != null)) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        return true;
      }

      battleData.curFunc = function;

      if (!await _checkCommonRelease(battleData, activator: activator, dataVals: dataVals)) {
        battleData.updateLastFuncResults(function.funcId, funcIndex);
        return true;
      }

      switch (function.funcType) {
        case FuncType.absorbNpturn:
        case FuncType.gainNpFromTargets:
          await GainNpFromTargets.gainNpFromTargets(battleData, dataVals, activator!, targetedAlly, targetedEnemy);
          break;
        case FuncType.addState:
        case FuncType.addStateShort:
          await AddState.addState(
            battleData,
            function.buff!,
            function.funcId,
            dataVals,
            activator,
            targets,
            isShortBuff: function.funcType == FuncType.addStateShort,
            targetTdType: targetTdType,
            selectTreasureDeviceInfo: script?.selectTreasureDeviceInfo?.getOrNull(skillLevel - 1),
            skillType: skillType,
            skillInfoType: skillInfoType,
          );
          break;
        case FuncType.subState:
          await SubState.subState(battleData, function.vals, dataVals, activator, targets);
          break;
        case FuncType.moveState:
          await MoveState.moveState(battleData, dataVals, activator!, targetedAlly, targetedEnemy);
          break;
        case FuncType.addFieldChangeToField:
        case FuncType.addStateToField:
        case FuncType.addStateShortToField:
          AddFieldChangeToField.addFieldChangeToField(
            battleData,
            function.buff!,
            dataVals,
            activator,
            targets,
            isShortBuff: function.funcType == FuncType.addStateShortToField,
          );
          break;
        case FuncType.subFieldBuff:
          await SubFieldBuff.subFieldBuff(battleData, function.vals, dataVals, activator, targets);
          break;
        case FuncType.gainNp:
        case FuncType.lossNp:
          await GainNp.gainNp(battleData, dataVals, targets, isNegative: function.funcType == FuncType.lossNp);
          break;
        case FuncType.gainMultiplyNp:
        case FuncType.lossMultiplyNp:
          final isNegative = function.funcType == FuncType.lossMultiplyNp;
          await GainNp.gainMultiplyNp(battleData, dataVals, targets, isNegative: isNegative);
          break;
        case FuncType.gainNpIndividualSum:
          await GainNp.gainNpPerIndividual(battleData, dataVals, activator, targets, function.vals);
          break;
        case FuncType.gainNpBuffIndividualSum:
          await GainNp.gainNpPerBuffIndividual(battleData, dataVals, targets, function.vals);
          break;
        case FuncType.gainNpTargetSum:
          await GainNpTargetSum.gainNpTargetSum(battleData, dataVals, targets, function.vals);
          break;
        case FuncType.gainNpCriticalstarSum:
          await GainNp.gainNpCriticalStarSum(battleData, dataVals, targets);
          break;
        case FuncType.setNp:
          await GainNp.setNp(battleData, dataVals, targets);
          break;
        case FuncType.hastenNpturn:
        case FuncType.delayNpturn:
          final isNegative = function.funcType == FuncType.delayNpturn;
          await HastenNpturn.hastenNpturn(battleData, dataVals, activator, targets, isNegative: isNegative);
          break;
        case FuncType.setNpturn:
          await HastenNpturn.setNpturn(battleData, dataVals, targets);
          break;
        case FuncType.gainStar:
        case FuncType.lossStar:
          final isNegative = function.funcType == FuncType.lossStar;
          GainStar.gainStar(battleData, dataVals, activator, targets: targets, isNegative: isNegative);
          break;
        case FuncType.shortenSkill:
          SkillChargeTurn.shortenSkill(battleData, dataVals, targets);
          break;
        case FuncType.extendSkill:
          SkillChargeTurn.extendSkill(battleData, dataVals, targets);
          break;
        case FuncType.shortenUserEquipSkill:
          SkillChargeTurn.updateUserEquipSkillChargeTurn(battleData, dataVals, true);
          break;
        case FuncType.extendUserEquipSkill:
          SkillChargeTurn.updateUserEquipSkillChargeTurn(battleData, dataVals, false);
          break;
        case FuncType.damage:
        case FuncType.damageNp:
        case FuncType.damageNpIndividual:
        case FuncType.damageNpAndOrCheckIndividuality:
        case FuncType.damageNpPierce:
        case FuncType.damageNpHpratioLow:
        case FuncType.damageNpHpratioHigh: // no real example yet
        case FuncType.damageNpRare:
        case FuncType.damageNpIndividualSum:
        case FuncType.damageNpStateIndividualFix:
        case FuncType.damageNpBattlePointPhase:
        case FuncType.damageNpSafe:
          await Damage.damage(
            battleData,
            function,
            dataVals,
            activator!,
            targets,
            card!,
            shouldTrigger: shouldTrigger,
            shouldDamageRelease: shouldDamageRelease,
          );
          break;
        case FuncType.instantDeath:
        case FuncType.forceInstantDeath:
          await InstantDeath.instantDeath(
            battleData,
            dataVals,
            function,
            activator,
            targets,
            defaultToPlayer: defaultToPlayer,
            card: card,
          );
          break;
        case FuncType.gainHp:
        case FuncType.gainHpPer:
          await GainHP.gainHP(battleData, dataVals, activator, targets, function.funcType);
          break;
        case FuncType.lossHp:
        case FuncType.lossHpSafe:
        case FuncType.lossHpPer:
        case FuncType.lossHpPerSafe:
          await GainHP.lossHP(battleData, dataVals, activator, targets, function.funcType);
          break;
        case FuncType.damageValue:
        case FuncType.damageValueSafe:
          await GainHP.damageValue(battleData, dataVals, activator, targets, function.funcType);
          break;
        case FuncType.gainHpFromTargets:
          await GainHpFromTargets.gainHpFromTargets(battleData, dataVals, activator!, targetedAlly, targetedEnemy);
          break;
        case FuncType.transformServant:
          await TransformServant.transformServant(battleData, dataVals, targets);
          break;
        case FuncType.shiftServant:
          await ShiftServant.skillShift(battleData, dataVals, targets);
          break;
        case FuncType.changeServant:
          await ShiftServant.changeServant(battleData, dataVals, activator);
          break;
        case FuncType.callServant:
          await CallServant.callServant(battleData, dataVals, activator);
          break;
        case FuncType.moveToLastSubmember:
          MoveToLastSubMember.moveToLastSubMember(battleData, dataVals, targets);
          break;
        case FuncType.replaceMember:
          await ReplaceMember.replaceMember(battleData, dataVals);
          break;
        case FuncType.cardReset:
          for (final svt in battleData.nonnullPlayers) {
            svt.battleBuff.removeBuffOfType(BuffType.fixCommandcard);
          }
          battleData.refillCardDeck();
          for (final target in targets) {
            battleData.setFuncResult(target.uniqueId, true);
          }
          break;
        case FuncType.fixCommandcard:
        case FuncType.displayBuffstring:
          // do nothing
          for (final target in targets) {
            battleData.setFuncResult(target.uniqueId, true);
          }
          break;
        case FuncType.shortenBuffturn:
        case FuncType.extendBuffturn:
        case FuncType.shortenBuffcount:
        case FuncType.extendBuffcount:
          BuffTurnCount.changeBuffValue(battleData, function.funcType, dataVals, targets);
          break;
        case FuncType.updateEntryPositions:
          UpdateEntryPositions.updateEntryPositions(battleData, dataVals);
          break;
        case FuncType.breakGaugeUp:
        case FuncType.breakGaugeDown:
          await BreakGaugeUp.breakGaugeUp(battleData, function.funcType, dataVals, targets);
          break;
        case FuncType.damageNpCounter:
          DamageNpCounter.damageNpCounter(battleData, dataVals, activator, targets);
          break;
        case FuncType.addBattlePoint:
          BattlePointCalc.changeBattlePoint(
            battleData,
            dataVals,
            targets,
            overchargeState,
            ignoreBattlePoints,
            isAddition: true,
          );
          break;
        case FuncType.subBattlePoint:
          BattlePointCalc.changeBattlePoint(
            battleData,
            dataVals,
            targets,
            overchargeState,
            ignoreBattlePoints,
            isAddition: false,
          );
          break;
        case FuncType.gainNpFromOtherUsedNpValue:
          await GainNp.gainNpFromConsumed(battleData, dataVals, consumedNp ?? 0, targets);
          break;
        case FuncType.hastenNpturnFromOtherUsedNpturn:
          await HastenNpturn.hastenNpturnFromConsumed(battleData, dataVals, consumedNp ?? 0, activator, targets);
          break;
        case FuncType.updateEnemyEntryMaxCountEachTurn:
        case FuncType.swapFieldPosition:
        case FuncType.damageFuncType164:
        case FuncType.damageFuncType165:
        // ↑↑↑ should be implemented ↑↑↑
        case FuncType.damageValueSafeOnce:
        case FuncType.damageNpStateIndividual:
        case FuncType.releaseState:
        case FuncType.ptShuffle:
        case FuncType.changeBg:
        case FuncType.withdraw:
        case FuncType.resurrection:
        case FuncType.quickChangeBg:
        case FuncType.overwriteDeadType:
        case FuncType.forceAllBuffNoact:
        case FuncType.movePosition:
        case FuncType.revival:
        case FuncType.changeBgmCostume:
        case FuncType.lossCommandSpell:
        case FuncType.gainCommandSpell:
        case FuncType.lastUsePlayerSkillCopy:
        case FuncType.setNpExecutedState:
        case FuncType.hideOverGauge:
        case FuncType.generateBattleSkillDrop:
          battleData.battleLogger.debug(
            '${S.current.not_implemented}: ${function.funcType}, '
            'Function ID: ${function.funcId}, '
            'Activator: ${activator?.lBattleName}',
          );
          break;
        case FuncType.unknown:
        case FuncType.none:
        case FuncType.changeBgm:
        case FuncType.expUp:
        case FuncType.qpUp:
        case FuncType.dropUp:
        case FuncType.friendPointUp:
        case FuncType.eventDropUp:
        case FuncType.eventDropRateUp:
        case FuncType.eventPointUp:
        case FuncType.eventPointRateUp:
        case FuncType.qpDropUp:
        case FuncType.servantFriendshipUp:
        case FuncType.userEquipExpUp:
        case FuncType.classDropUp:
        case FuncType.enemyEncountCopyRateUp:
        case FuncType.enemyEncountRateUp:
        case FuncType.enemyProbDown:
        case FuncType.getRewardGift:
        case FuncType.sendSupportFriendPoint:
        case FuncType.friendPointUpDuplicate:
        case FuncType.buddyPointUp:
        case FuncType.eventFortificationPointUp:
        case FuncType.setQuestRouteFlag:
        case FuncType.setSystemAliveFlag:
        case FuncType.changeEnemyMasterFace:
        case FuncType.addBattleValue:
        case FuncType.setBattleValue:
        case FuncType.enemyCountChange:
        case FuncType.displayBattleMessage:
        case FuncType.setDisplayDirectBattleMessageInFsm:
          battleData.battleLogger.debug(
            '${S.current.skip}: ${function.funcType}, '
            'Function ID: ${function.funcId}, '
            'Activator: ${activator?.lBattleName}',
          );
          break;
        case FuncType.changeMasterFace:
        case FuncType.enableMasterSkill:
        case FuncType.enableMasterCommandSpell:
        case FuncType.battleModelChange:
        case FuncType.addBattleMissionValue:
        case FuncType.setBattleMissionValue:
        case FuncType.changeEnemyStatusUiType:
        case FuncType.setBattleMissionValueAsMax:
          break;
        case FuncType.addStateUserEquipSkillAvailable:
        case FuncType.addStateShortUserEquipSkillAvailable:
          await AddState.addStateByAvailableMasterSkill(
            battleData,
            function.buff,
            function.funcId,
            dataVals,
            activator,
            targets,
            isShortBuff: function.funcType == FuncType.addStateShortUserEquipSkillAvailable,
            skillInfoType: skillInfoType,
            skillType: skillType,
          );
          break;
      }

      for (final target in targets) {
        if (battleData.getCurFuncResult(target.uniqueId) == true) {
          target.receivedFunctionsList.add(function);
        }
      }
      battleData.updateLastFuncResults(function.funcId, funcIndex);
      battleData.checkActorStatus();

      return true;
    });
  }

  static bool validateFunctionTargetTeam(BaseFunction function, bool isPlayer) {
    return function.funcTargetTeam == FuncApplyTarget.all ||
        (function.canBePlayerFunc && isPlayer) ||
        (function.canBeEnemyFunc && !isPlayer);
  }

  static DataVals getDataVals(NiceFunction function, int skillLevel, int overchargeLevel) {
    if (overchargeLevel > function.svalsList.length) {
      overchargeLevel = function.svalsList.length;
    }
    return (function.svalsList.getOrNull(overchargeLevel - 1) ?? function.svals).getOrNull(skillLevel - 1) ??
        DataVals();
  }

  static DataVals updateDataValsWithEffectiveness(
    NiceFunction function,
    SkillScript? script,
    DataVals dataVals,
    int effectiveness,
  ) {
    if (dataVals.Value == null || effectiveness == 1000 || dataVals.isIgnoreValueUp || script?.IgnoreValueUp == true) {
      return dataVals;
    }

    final funcDetail = ConstData.funcTypeDetail[function.funcType.value];
    if (!function.funcType.isAddState && funcDetail != null && funcDetail.ignoreValueUp) {
      return dataVals;
    }

    final buffDetail = ConstData.buffTypeDetail[function.buff?.type.value];
    if (function.funcType.isAddState && buffDetail != null && buffDetail.ignoreValueUp) {
      return dataVals;
    }

    final dataJson = dataVals.toJson();
    dataJson['Value'] = (dataVals.Value! * toModifier(effectiveness)).toInt();
    return DataVals.fromJson(dataJson);
  }

  static DataVals updateDataValsForActivatorConds(DataVals dataVals, BattleServantData activator) {
    if (dataVals.Value == null) {
      return dataVals;
    }

    final dataJson = dataVals.toJson();
    int condParamRangeType = dataVals.CondParamRangeType ?? 0;
    if (condParamRangeType != 0 && activator.isPlayer) {
      final List<int> condParamRangeTargetId = dataVals.CondParamRangeTargetId ?? [];
      final int maxCount = dataVals.CondParamRangeMaxCount ?? 0, maxValue = dataVals.CondParamRangeMaxValue ?? 0;
      if (maxCount > 0) {
        int count =
            activator.playerSvtData?.classBoardData.getClassStatVal(condParamRangeType, condParamRangeTargetId) ?? 0;
        count = min(count, maxCount);
        dataJson['Value'] += (count / maxCount * maxValue).floor();
      }
    }

    int condParamAddType = dataVals.CondParamAddType ?? 0;
    if (condParamAddType != 0 && activator.isPlayer) {
      final List<int> condParamAddTargetId = dataVals.CondParamAddTargetId ?? [];
      final int condParamAddValue = dataVals.CondParamAddValue ?? 0;
      final int? maxValue = dataVals.CondParamAddMaxValue;
      int count = activator.playerSvtData?.classBoardData.getClassStatVal(condParamAddType, condParamAddTargetId) ?? 0;
      int _value = condParamAddValue * count;
      if (maxValue != null) {
        _value = min(_value, maxValue);
      }
      dataJson['Value'] += _value;
    }
    return DataVals.fromJson(dataJson);
  }

  static Future<List<BattleServantData>> acquireFunctionTarget(
    BattleData battleData,
    FuncTargetType funcTargetType,
    BattleServantData? activator, {
    int? funcId,
    BattleServantData? targetedAlly,
    BattleServantData? targetedEnemy,
    DataVals? dataVals,
    bool defaultToPlayer = true,
  }) async {
    final isAlly = activator?.isPlayer ?? defaultToPlayer;
    final List<BattleServantData> aliveAllies = isAlly ? battleData.nonnullPlayers : battleData.nonnullEnemies;
    final List<BattleServantData> targets = acquireSimpleFunctionTarget(
      battleData,
      funcTargetType,
      activator,
      funcId: funcId,
      dataVals: dataVals,
      targetedAlly: targetedAlly,
      targetedEnemy: targetedEnemy,
      defaultToPlayer: defaultToPlayer,
    ).toList();
    if (funcTargetType == FuncTargetType.ptRandom) {
      if (battleData.delegate?.ptRandom != null) {
        final selected = await battleData.delegate!.ptRandom!.call(aliveAllies);
        if (selected != null) {
          targets.add(selected);
        }
      } else if (aliveAllies.isNotEmpty && battleData.mounted) {
        final selectedSvts = await ChooseTargetsDialog.show(
          battleData,
          targetType: funcTargetType,
          targets: aliveAllies,
          maxCount: 1,
          minCount: 0,
        );
        if (selectedSvts != null) {
          final selectedSvt = selectedSvts.firstOrNull;
          if (selectedSvt != null) {
            targets.add(selectedSvt);
            battleData.replayDataRecord.ptRandomIndexes.add(aliveAllies.indexOf(selectedSvt));
          } else {
            battleData.replayDataRecord.ptRandomIndexes.add(null);
          }
        }
        return targets;
      }
    }

    return targets;
  }

  static List<BattleServantData> acquireSimpleFunctionTarget(
    BattleData battleData,
    FuncTargetType funcTargetType,
    BattleServantData? activator, {
    int? funcId,
    BattleServantData? targetedAlly,
    BattleServantData? targetedEnemy,
    DataVals? dataVals,
    bool defaultToPlayer = true,
  }) {
    final List<BattleServantData> targets = [];

    final isAlly = activator?.isPlayer ?? defaultToPlayer;
    final List<BattleServantData> backupAllies = isAlly
        ? battleData.nonnullBackupPlayers
        : battleData.nonnullBackupEnemies;
    final List<BattleServantData> aliveAllies = isAlly ? battleData.nonnullPlayers : battleData.nonnullEnemies;

    final List<BattleServantData> backupEnemies = isAlly
        ? battleData.nonnullBackupEnemies
        : battleData.nonnullBackupPlayers;
    final List<BattleServantData> aliveEnemies = isAlly ? battleData.nonnullEnemies : battleData.nonnullPlayers;

    switch (funcTargetType) {
      case FuncTargetType.self:
      case FuncTargetType.commandTypeSelfTreasureDevice:
        if (activator != null) {
          targets.add(activator);
        } else if (aliveAllies.isNotEmpty) {
          targets.add(aliveAllies.first);
        }
        break;
      case FuncTargetType.ptOne:
        if (targetedAlly != null) {
          targets.add(targetedAlly);
        }
        break;
      case FuncTargetType.playerAttackPreselectTargetPtOne:
        if (targetedAlly != null) {
          targets.add(targetedAlly);
        }
        break;
      case FuncTargetType.enemy:
        if (targetedEnemy != null) {
          targets.add(targetedEnemy);
        }
        break;
      case FuncTargetType.ptAll:
        targets.addAll(aliveAllies);
        break;
      case FuncTargetType.enemyAll:
        targets.addAll(aliveEnemies);
        break;
      case FuncTargetType.ptFull:
        targets.addAll(aliveAllies);
        targets.addAll(backupAllies);
        break;
      case FuncTargetType.enemyFull:
        targets.addAll(aliveEnemies);
        targets.addAll(backupEnemies);
        break;
      case FuncTargetType.ptOther:
        targets.addAll(aliveAllies);
        targets.remove(activator);
        break;
      case FuncTargetType.ptOneOther:
        targets.addAll(aliveAllies);
        targets.remove(targetedAlly);
        break;
      case FuncTargetType.enemyOther:
        targets.addAll(aliveEnemies);
        targets.remove(targetedEnemy);
        break;
      case FuncTargetType.ptOtherFull:
        targets.addAll(aliveAllies);
        targets.addAll(backupAllies);
        targets.remove(activator);
        break;
      case FuncTargetType.enemyOtherFull:
        targets.addAll(aliveEnemies);
        targets.addAll(backupEnemies);
        targets.remove(targetedEnemy);
        break;
      case FuncTargetType.fieldOther:
        targets.addAll(aliveAllies);
        targets.addAll(aliveEnemies);
        targets.remove(activator);
        break;
      case FuncTargetType.ptSelfAnotherFirst:
        final firstOtherSelectable = aliveAllies.firstWhereOrNull((svt) {
          final targetIndiv = dataVals?.TargetIndiv;
          final includeIgnoredIndiv = dataVals?.isIncludeIgnoreIndividuality ?? false;
          final targetIndivCheck =
              targetIndiv == null ||
              Individuality.checkSignedIndivPartialMatch(
                self: svt.getTraits(addTraits: svt.getBuffTraits(includeIgnoreIndiv: includeIgnoredIndiv)),
                signedTarget: targetIndiv,
              );
          return svt != activator && targetIndivCheck;
        });
        if (firstOtherSelectable != null) {
          targets.add(firstOtherSelectable);
        }
        break;
      case FuncTargetType.ptSelfAnotherLast:
        final lastOtherSelectable = aliveAllies.lastWhereOrNull((svt) {
          final targetIndiv = dataVals?.TargetIndiv;
          final includeIgnoredIndiv = dataVals?.isIncludeIgnoreIndividuality ?? false;
          final targetIndivCheck =
              targetIndiv == null ||
              Individuality.checkSignedIndivPartialMatch(
                self: svt.getTraits(addTraits: svt.getBuffTraits(includeIgnoreIndiv: includeIgnoredIndiv)),
                signedTarget: targetIndiv,
              );
          return svt != activator && targetIndivCheck;
        });
        if (lastOtherSelectable != null) {
          targets.add(lastOtherSelectable);
        }
        break;
      case FuncTargetType.ptOneHpLowestValue:
        if (aliveAllies.isEmpty) {
          break;
        }

        BattleServantData hpLowestValue = aliveAllies.first;
        for (final svt in aliveAllies) {
          if (svt.hp < hpLowestValue.hp) {
            hpLowestValue = svt;
          }
        }
        targets.add(hpLowestValue);
        break;
      case FuncTargetType.ptOneHpLowestRate:
        if (aliveAllies.isEmpty) {
          break;
        }

        BattleServantData hpLowestRate = aliveAllies.first;
        for (final svt in aliveAllies) {
          if (svt.hp / svt.maxHp < hpLowestRate.hp / hpLowestRate.maxHp) {
            hpLowestRate = svt;
          }
        }
        targets.add(hpLowestRate);
        break;
      case FuncTargetType.ptselectSub:
        if (activator != null) {
          targets.add(activator);
        } else if (aliveAllies.isNotEmpty) {
          targets.add(aliveAllies.first);
        }
        break;
      case FuncTargetType.ptselectOneSub: //  used by replace member
      case FuncTargetType.ptRandom: // not handled in simple
        break;
      case FuncTargetType.enemyOneNoTargetNoAction:
        if (activator != null) {
          final target = battleData.getServantData(activator.getRevengeTargetUniqueId(), onFieldOnly: true);
          if (target != null) {
            targets.add(target);
          }
        }
        break;
      case FuncTargetType.fieldAll:
        targets.addAll(aliveAllies);
        targets.addAll(aliveEnemies);
        break;
      case FuncTargetType.noTarget:
        break;
      case FuncTargetType.ptAnother:
      case FuncTargetType.enemyAnother:
      case FuncTargetType.ptSelfBefore:
      case FuncTargetType.ptSelfAfter:
      case FuncTargetType.enemyRandom:
      case FuncTargetType.ptOneAnotherRandom:
      case FuncTargetType.ptSelfAnotherRandom:
      case FuncTargetType.enemyOneAnotherRandom:
      case FuncTargetType.enemyRange:
      case FuncTargetType.handCommandcardRandomOne:
      case FuncTargetType.fieldRandom:
        battleData.battleLogger.error(
          '${S.current.not_implemented}: $funcTargetType, '
          'Function ID: $funcId, '
          'Activator: ${activator?.lBattleName}',
        );
        break;
      case .unknown:
        assert(() {
          throw Exception('Unknown FuncTargetType');
        }());
        break;
    }

    return targets;
  }

  static bool triggeredPositionCheck(BattleData battleData, DataVals dataVals) {
    final triggeredFuncPosition = dataVals.TriggeredFuncPosition;
    if (triggeredFuncPosition == null || triggeredFuncPosition == 0) {
      return true;
    }

    final results = battleData.functionResults.getOrNull(triggeredFuncPosition.abs() - 1);
    if (triggeredFuncPosition > 0) {
      // any true
      if (results == null) return false;
      if (results.isEmpty) return false;
      return results.containsValue(true);
    } else if (triggeredFuncPosition < 0) {
      // any false
      if (results == null) return true;
      if (results.isEmpty) return true;
      return results.containsValue(false);
    }

    return false;
  }

  static bool triggeredPositionAllCheck(BattleData battleData, DataVals dataVals) {
    final triggeredFuncPositionAll = dataVals.TriggeredFuncPositionAll;
    if (triggeredFuncPositionAll == null || triggeredFuncPositionAll == 0) {
      return true;
    }

    final results = battleData.functionResults.getOrNull(triggeredFuncPositionAll.abs() - 1);
    if (triggeredFuncPositionAll > 0) {
      // all true
      if (results == null) return false;
      if (results.isEmpty) return false;
      return !results.containsValue(false);
    } else if (triggeredFuncPositionAll < 0) {
      // all false
      if (results == null) return true;
      if (results.isEmpty) return true;
      return !results.containsValue(true);
    }
    return true;
  }

  static bool triggeredPositionTargetCheck(BattleData battleData, DataVals dataVals, BattleServantData target) {
    final triggeredFuncPositionSameTarget = dataVals.TriggeredFuncPositionSameTarget;
    if (triggeredFuncPositionSameTarget == null || triggeredFuncPositionSameTarget == 0) {
      return true;
    }

    final results = battleData.functionResults.getOrNull(triggeredFuncPositionSameTarget.abs() - 1);
    final last = (results?[target.uniqueId] ?? false);
    if (triggeredFuncPositionSameTarget > 0) {
      // last true
      return last;
    } else if (triggeredFuncPositionSameTarget < 0) {
      // last false
      return !last;
    }

    return false;
  }

  static bool triggeredFieldCountCheck(BattleData battleData, DataVals dataVals, bool isPlayer) {
    final triggeredFieldCountTarget = dataVals.TriggeredFieldCountTarget;
    final triggeredFieldCountRange = dataVals.TriggeredFieldCountRange;
    if (triggeredFieldCountRange == null || triggeredFieldCountTarget == null) return true;

    final allies = isPlayer ? battleData.nonnullPlayers : battleData.nonnullEnemies;
    final enemies = isPlayer ? battleData.nonnullEnemies : battleData.nonnullPlayers;
    final List<BattleServantData> targets = [];
    if (triggeredFieldCountTarget == TriggeredFieldCountTarget.ally.value) {
      targets.addAll(allies);
    } else if (triggeredFieldCountTarget == TriggeredFieldCountTarget.enemy.value) {
      targets.addAll(enemies);
    } else if (triggeredFieldCountTarget == TriggeredFieldCountTarget.all.value) {
      targets.addAll(allies);
      targets.addAll(enemies);
    }

    return DataVals.isSatisfyRangeText(targets.length, rangeText: triggeredFieldCountRange, forceEqual: true);
  }

  static Future<bool> funcCheckTargetIndividualityTargetType(
    BattleData battleData,
    NiceFunction function,
    DataVals dataVals,
    BattleServantData? activator,
    BattleServantData? targetedAlly,
    BattleServantData? targetedEnemy,
    bool defaultToPlayer,
  ) async {
    final targetTypeInt = dataVals.FuncCheckTargetIndividualityTargetType;
    if (targetTypeInt == null) return true;
    final traitTargets = await acquireFunctionTarget(
      battleData,
      FuncTargetType.fromId(targetTypeInt)!,
      activator,
      targetedAlly: targetedAlly,
      targetedEnemy: targetedEnemy,
      funcId: function.funcId,
      defaultToPlayer: defaultToPlayer,
      dataVals: dataVals,
    );

    final activeOnly = !dataVals.isIncludePassiveIndividuality;
    final includeIgnoreIndividuality = dataVals.isIncludeIgnoreIndividuality;
    final excludeUnsubstate = dataVals.isExcludeUnSubStateIndiv;
    final List<int> selfTraits = [];
    for (final svt in traitTargets) {
      selfTraits.addAll(
        svt.getTraits(
          addTraits: svt.getBuffTraits(
            activeOnly: activeOnly,
            includeIgnoreIndiv: includeIgnoreIndividuality,
            ignoreIndivUnreleaseable: excludeUnsubstate,
          ),
        ),
      );
    }

    final includeField = dataVals.isFuncCheckFieldIndividuality;
    if (includeField) {
      for (final buff in battleData.fieldBuffs) {
        selfTraits.addAll(buff.getTraits());
      }
    }
    int countAbove = 0, countBelow = 0;
    if (dataVals.FuncCheckTargetIndividualityCountEqual != null) {
      countAbove = countBelow = dataVals.FuncCheckTargetIndividualityCountEqual!;
    } else if (dataVals.FuncCheckTargetIndividualityCountHigher != null) {
      countAbove = dataVals.FuncCheckTargetIndividualityCountHigher!;
    } else if (dataVals.FuncCheckTargetIndividualityCountLower != null) {
      countBelow = dataVals.FuncCheckTargetIndividualityCountLower!;
    } else {
      return Individuality.checkSignedIndividualities2(
        self: selfTraits,
        signedTarget: function.functvals,
        matchedFunc: Individuality.isMatchArray,
        mismatchFunc: Individuality.isMatchArray,
      );
    }

    return Individuality.checkSignedIndividualitiesCount(
      selfs: selfTraits,
      targets: function.functvals,
      matchedFunc: Individuality.isMatchArrayCount,
      mismatchFunc: Individuality.isMatchArrayCount,
      countAbove: countAbove,
      countBelow: countBelow,
    );
  }

  // A missing condition passes, but a required gauge or snapshot must exist even for a zero threshold.
  static bool _matchesRange(String? range, int? value) =>
      range == null || (value != null && DataVals.isSatisfyRangeText(value, rangeText: range));

  static void updateTargets(
    BattleData battleData,
    NiceFunction function,
    int funcIndex,
    DataVals dataVals,
    List<BattleServantData> targets,
  ) {
    final checkDead = dataVals.CheckDead != null && dataVals.CheckDead! > 0;
    targets.retainWhere((svt) => svt.isAlive(battleData, function: function) || checkDead);

    final List<List<int>> overwriteTvals = function.getOverwriteTvalsList();
    final activeOnly = !dataVals.isIncludePassiveIndividuality;
    final includeIgnoreIndividuality = dataVals.isIncludeIgnoreIndividuality;
    final excludeUnsubstate = dataVals.isExcludeUnSubStateIndiv;
    final includeField = dataVals.isFuncCheckFieldIndividuality;

    final List<int> addBuffs = [];
    if (includeField) {
      for (final fieldBuff in battleData.fieldBuffs) {
        addBuffs.addAll(fieldBuff.getTraits());
      }
    }

    // update base on traits
    if (overwriteTvals.isNotEmpty) {
      targets.retainWhere((svt) {
        final List<int> selfTraits = svt.getTraits(
          addTraits: [
            ...addBuffs,
            ...svt.getBuffTraits(
              activeOnly: activeOnly,
              includeIgnoreIndiv: includeIgnoreIndividuality,
              ignoreIndivUnreleaseable: excludeUnsubstate,
            ),
          ],
        );
        for (final List<int> requiredTraits in overwriteTvals) {
          // Currently assuming the first array is OR. Need more samples on this
          final checkTrait = Individuality.checkSignedIndivAllMatch(self: selfTraits, signedTarget: requiredTraits);
          if (checkTrait) {
            return true;
          }
        }
        return false;
      });
    } else if (dataVals.FuncCheckTargetIndividualityTargetType == null) {
      targets.retainWhere(
        (svt) => Individuality.checkSignedIndivPartialMatch(
          self: svt.getTraits(
            addTraits: [
              ...addBuffs,
              ...svt.getBuffTraits(
                activeOnly: activeOnly,
                includeIgnoreIndiv: includeIgnoreIndividuality,
                ignoreIndivUnreleaseable: excludeUnsubstate,
              ),
            ],
          ),
          signedTarget: function.functvals,
        ),
      );
    } // else checked in funcCheckTargetIndividualityTargetType

    if (dataVals.TriggeredTargetHpRange != null || dataVals.TriggeredTargetHpRateRange != null) {
      targets.retainWhere((svt) {
        if (dataVals.TriggeredTargetHpRange != null &&
            !DataVals.isSatisfyRangeText(svt.hp, ranges: dataVals.TriggeredTargetHpRange, forceEqual: true)) {
          return false;
        }
        final svtHpRate = (svt.hp / svt.maxHp * 1000).toInt();
        if (dataVals.TriggeredTargetHpRateRange != null &&
            !DataVals.isSatisfyRangeText(svtHpRate, ranges: dataVals.TriggeredTargetHpRateRange, forceEqual: true)) {
          return false;
        }
        return true;
      });
    }

    if (dataVals.TriggeredTargetNpRange != null) {
      targets.retainWhere((svt) => svt.isPlayer && _matchesRange(dataVals.TriggeredTargetNpRange, svt.npPercent));
    }
    if (dataVals.TriggeredTargetNpTurnRange != null) {
      targets.retainWhere((svt) => svt.isEnemy && _matchesRange(dataVals.TriggeredTargetNpTurnRange, svt.npLineCount));
    }
    targets.retainWhere((target) => triggeredPositionTargetCheck(battleData, dataVals, target));

    targets.retainWhere((target) => battlePointCheck(dataVals, target));
    targets.retainWhere((target) => battlePointRateCheck(dataVals, target));

    if (dataVals.isCheckDuplicate) {
      final Map<int, bool>? previousExecutionResults = battleData.checkDuplicateFuncData[funcIndex]?[function.funcId];
      if (previousExecutionResults != null) {
        for (final svt in targets) {
          final previousResult = previousExecutionResults[svt.uniqueId];
          if (previousResult != null) {
            battleData.setFuncResult(svt.uniqueId, previousResult);
          }
        }
        targets.retainWhere((svt) => previousExecutionResults[svt.uniqueId] == false);
      }
    }
  }

  static bool battlePointCheck(DataVals dataVals, BattleServantData target) {
    final checkBattlePointPhaseRanges = dataVals.CheckBattlePointPhaseRange ?? [];
    for (final phaseRange in checkBattlePointPhaseRanges) {
      final curPhase = BattlePointCalc.determineBattlePointPhase(target, phaseRange.battlePointId);
      if (!DataVals.isSatisfyRangeText(curPhase, ranges: phaseRange.range)) {
        return false;
      }
    }
    return true;
  }

  static bool battlePointRateCheck(DataVals dataVals, BattleServantData target) {
    final checkBattlePointRateRanges = dataVals.TriggeredTargetBattlePointRateRange ?? [];
    for (final rateRange in checkBattlePointRateRanges) {
      final curRate = BattlePointCalc.getBattlePointRate(target, rateRange.battlePointId);
      if (!DataVals.isSatisfyRangeText(curRate, ranges: rateRange.range)) {
        return false;
      }
    }
    return true;
  }

  static bool isDmgFuncType(FuncType? nextFuncType) {
    if (nextFuncType == null) {
      return false;
    }
    if (nextFuncType.isDamageNp) return true;
    if ({
      FuncType.damage,
      FuncType.damageValue,
      FuncType.damageValueSafe,
      FuncType.damageValueSafeOnce,
    }.contains(nextFuncType)) {
      return true;
    }
    return false;
  }

  static Future<bool> _checkCommonRelease(
    BattleData battleData, {
    required BattleServantData? activator,
    required DataVals dataVals,
  }) async {
    final commonReleaseId = dataVals.CommonReleaseId;
    if (commonReleaseId == null || commonReleaseId == 0) return true;

    final releases = await battleData.fetchResource(
      'Common Release',
      commonReleaseId,
      () => AtlasApi.commonRelease(commonReleaseId),
    );

    if (releases == null || releases.isEmpty) return true;

    bool? _checkOneRelease(CommonRelease release) {
      switch (release.condType) {
        case .questClearPhase || .questClear:
          return true;
        case .selfIndividuality:
          if (activator == null) return false;
          final targetIndiv = release.condId;
          final hasIndiv = Individuality.checkIndividualities(
            self: activator.getTraits(addTraits: activator.getBuffTraits()),
            target: [targetIndiv.abs()],
          );
          return targetIndiv < 0 ? !hasIndiv : hasIndiv;
        default:
          // for battle, focus on FALSE, so regard unknown(null) as true
          return true;
      }
    }

    if (CommonRelease.check(releases, _checkOneRelease) == false) {
      return false;
    }

    return true;
  }
}
