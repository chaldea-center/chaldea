import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/models/gamedata/const_data.dart';
import 'package:chaldea/models/gamedata/vals.dart';

class HastenNpturn {
  HastenNpturn._();

  static Future<void> hastenNpturn(
    BattleData battleData,
    DataVals dataVals,
    BattleServantData? activator,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) async {
    final functionRate = dataVals.Rate ?? 1000;

    for (final target in targets) {
      if (!target.hasValidEnemyNp) continue;

      if (isNegative) {
        final resistRate = await target.getBuffValue(battleData, BuffAction.resistanceDelayNpturn, opponent: activator);
        if (!await battleData.canActivateFunction(functionRate - resistRate)) continue;
        target.changeNPLineCount(-dataVals.Value!);
      } else if (!await target.hasNpGainProhibition(battleData)) {
        target.changeNPLineCount(dataVals.Value!);
      }
      // Direct charge still reports success when gain is prohibited
      battleData.setFuncResult(target.uniqueId, true);
    }
  }

  static Future<void> hastenNpturnFromConsumed(
    BattleData battleData,
    DataVals dataVals,
    int consumed,
    BattleServantData? activator,
    Iterable<BattleServantData> targets, {
    bool isNegative = false,
  }) async {
    final functionRate = dataVals.Rate ?? 1000;

    for (final target in targets) {
      if (!target.hasValidEnemyNp) continue;

      bool shouldChange = true;
      if (isNegative) {
        final resistRate = await target.getBuffValue(battleData, BuffAction.resistanceDelayNpturn, opponent: activator);
        shouldChange = await battleData.canActivateFunction(functionRate - resistRate);
      }

      if (shouldChange && consumed > 0) {
        final changePercent = toModifier(isNegative ? -dataVals.Value! : dataVals.Value!);
        final lineChange = (consumed * changePercent).toInt();
        if (lineChange > 0 && await target.hasNpGainProhibition(battleData)) continue;
        target.changeNPLineCount(lineChange);
        battleData.setFuncResult(target.uniqueId, true);
      }
    }
  }

  static Future<void> setNpturn(BattleData battleData, DataVals dataVals, Iterable<BattleServantData> targets) async {
    if ((dataVals.Rate ?? 1000) < battleData.options.threshold) return;
    for (final target in targets) {
      if (!target.hasValidEnemyNp) continue;
      final charge = (dataVals.Value ?? 0).clamp(0, target.niceEnemy!.chargeTurn);
      if (charge > target.npLineCount && await target.hasNpGainProhibition(battleData)) continue;
      target.changeNPLineCount(charge - target.npLineCount);
      battleData.setFuncResult(target.uniqueId, target.npLineCount == charge);
    }
  }
}
