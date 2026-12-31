import 'dart:math';

import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';

class GainNp {
  GainNp._();

  static Future<void> gainNp(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) async {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      int change = isNegative ? -dataVals.Value! : dataVals.Value!;
      battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, change));
    }
  }

  static Future<void> gainMultiplyNp(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) async {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    for (final target in targets) {
      int change = isNegative ? -dataVals.Value! : dataVals.Value!;
      final amount = (target.np * toModifier(change)).toInt();
      battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, amount));
    }
  }

  static Future<void> gainNpFromConsumed(
    BattleData battleData,
    DataVals dataVals,
    int consumedNp,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) async {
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
      battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, change));
    }
  }

  static Future<void> gainNpPerIndividual(
    BattleData battleData,
    DataVals dataVals,
    BattleServantData? actor,
    Iterable<BattleServantData> targets,
    List<int>? targetTraits,
  ) async {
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
          battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, change * count));
        }
      }
    }
  }

  static Future<void> gainNpPerBuffIndividual(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets,
    List<int> targetTraits,
  ) async {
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
        battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, change * count));
      }
    }
  }

  static Future<void> gainNpCriticalStarSum(
    BattleData battleData,
    DataVals dataVals,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) async {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    final changePerStar = isNegative ? -dataVals.Value! : dataVals.Value!;
    final maxStar = dataVals.Value2 ?? BattleData.kValidStarMax;
    final change = changePerStar * min<int>(battleData.criticalStars.floor(), maxStar);
    if (change == 0) return;

    for (final target in targets) {
      battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, change));
    }
  }

  static Future<void> setNp(BattleData battleData, DataVals dataVals, Iterable<BattleServantData> targets) async {
    if ((dataVals.Rate ?? 1000) < battleData.options.threshold) return;
    final value = max(0, dataVals.Value ?? 0);
    for (final target in targets) {
      if (!target.isPlayer) continue;
      battleData.setFuncResult(target.uniqueId, await target.changeNP(battleData, value, absolute: true));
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
}
