import 'dart:math';

import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/app/battle/utils/buff_utils.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';

class GainNp {
  GainNp._();

  static void gainNp(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      int change = isNegative ? -dataVals.Value! : dataVals.Value!;
      target.changeNP(change);
      battleData.setFuncResult(target.uniqueId, true);
    }
  }

  static void gainMultiplyNp(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      int change = isNegative ? -dataVals.Value! : dataVals.Value!;
      target.changeNP((target.np * toModifier(change)).toInt());
      battleData.setFuncResult(target.uniqueId, true);
    }
  }

  static void gainNpFromConsumed(
    BattleData battleData,
    DataVals dataVals,
    int consumedNp,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    if (consumedNp <= 0) {
      return;
    }

    for (final target in targets) {
      final changePercent = toModifier(isNegative ? -dataVals.Value! : dataVals.Value!);
      final change = (consumedNp * changePercent).toInt();
      target.changeNP(change);
      battleData.setFuncResult(target.uniqueId, true);
    }
  }

  static void gainNpPerIndividual(
    BattleData battleData,
    DataVals dataVals,
    BattleServantData? actor,
    Iterable<BattleServantData> targets,
    List<int>? targetTraits,
  ) {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      int change = dataVals.Value!;
      if (targetTraits != null) {
        final targetType = dataVals.Value2 ?? 0;
        final List<BattleServantData> countTargets = getCountTargets(battleData, target, targetType);

        int count = 0;

        for (final countTarget in countTargets) {
          count += countTarget.countBuffWithTrait(
            targetTraits,
            activeOnly: !dataVals.isGainNpTargetPassiveIndividuality,
            ignoreIndivUnreleaseable: false,
            includeIgnoreIndiv: false,
          );
          count += countTarget.countTrait(targetTraits);
        }

        if (count > 0) {
          target.changeNP(change * count);
          battleData.setFuncResult(target.uniqueId, true);
        }
      }
    }
  }

  static void gainNpPerBuffIndividual(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets,
    List<int> targetTraits,
  ) {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      int change = dataVals.Value!;
      int count = target.countBuffWithTrait(
        targetTraits,
        activeOnly: !dataVals.isGainNpTargetPassiveIndividuality,
        ignoreIndivUnreleaseable: false,
        includeIgnoreIndiv: false,
      );

      if (count > 0) {
        target.changeNP(change * count);
        battleData.setFuncResult(target.uniqueId, true);
      }
    }
  }

  static void gainNpCriticalStarSum(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      final changePerStar = isNegative ? -dataVals.Value! : dataVals.Value!;
      final maxStar = dataVals.Value2 ?? BattleData.kValidStarMax;
      target.changeNP(changePerStar * min(battleData.criticalStars.floor(), maxStar));
      battleData.setFuncResult(target.uniqueId, true);
    }
  }

  static Future<void> setNp(BattleData battleData, DataVals dataVals, Iterable<BattleServantData> targets) async {
    if ((dataVals.Rate ?? 1000) < battleData.options.threshold) return;
    final value = max(0, dataVals.Value ?? 0);
    for (final target in targets) {
      if (!target.isPlayer) continue;
      final previous = target.np;
      if (value == previous) {
        battleData.setFuncResult(target.uniqueId, true);
        continue;
      }

      final cap = BattleServantData.getNPCap(target.tdLv);
      int? lower, upper;
      if (value > previous) {
        if (target.getCurrentNP() == null) continue;
        upper = await _npLimit(battleData, target, BuffAction.limitMaxNp, cap);
        if (previous >= upper) continue;
        if (await target.hasBuff(battleData, BuffAction.donotGainnp)) continue;
      } else {
        lower = await _npLimit(battleData, target, BuffAction.limitMinNp, cap);
        if (previous <= lower) continue;
      }

      // ClampNp applies the lower bound last, without the 99% rounding applied to gains.
      upper ??= await _npLimit(battleData, target, BuffAction.limitMaxNp, cap);
      lower ??= await _npLimit(battleData, target, BuffAction.limitMinNp, cap);
      target.np = max(lower, min(value, upper));
      battleData.setFuncResult(target.uniqueId, target.np != previous);
    }
  }

  static List<BattleServantData> getCountTargets(
    BattleData battleData,
    BattleServantData currentTarget,
    int countType,
  ) {
    final List<BattleServantData> countTargets = [];

    final List<BattleServantData> aliveAllies = currentTarget.isPlayer
        ? battleData.nonnullPlayers
        : battleData.nonnullEnemies;
    final List<BattleServantData> aliveEnemies = currentTarget.isPlayer
        ? battleData.nonnullEnemies
        : battleData.nonnullPlayers;

    if (countType == GainNpIndividualSumTarget.target.value) {
      countTargets.add(currentTarget);
    } else if (countType == GainNpIndividualSumTarget.player.value) {
      countTargets.addAll(aliveAllies);
    } else if (countType == GainNpIndividualSumTarget.enemy.value) {
      countTargets.addAll(aliveEnemies);
    } else if (countType == GainNpIndividualSumTarget.all.value) {
      countTargets.addAll(aliveAllies);
      countTargets.addAll(aliveEnemies);
    } else if (countType == GainNpIndividualSumTarget.otherAll.value) {
      countTargets.addAll(aliveAllies);
      countTargets.addAll(aliveEnemies);
      countTargets.remove(currentTarget);
    }

    return countTargets;
  }

  static Future<int> _npLimit(BattleData battleData, BattleServantData target, BuffAction action, int cap) async {
    final isLowerLimit = action == BuffAction.limitMinNp;
    int limit = isLowerLimit ? 0 : cap;
    for (final buff in collectBuffsPerAction(target.getAllBuffs(battleData), action)) {
      if (buff.param < 0 || buff.param > cap) continue;
      if (!await buff.shouldActivateBuff(battleData, target.getTraits())) continue;
      buff.setUsed(target, battleData);
      limit = isLowerLimit ? max(limit, buff.param) : min(limit, buff.param);
    }
    return limit;
  }
}
