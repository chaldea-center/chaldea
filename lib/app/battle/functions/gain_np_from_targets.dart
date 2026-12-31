import 'package:chaldea/app/battle/functions/function_executor.dart';
import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';

import '../utils/battle_utils.dart';

class GainNpFromTargets {
  GainNpFromTargets._();

  static Future<void> gainNpFromTargets(
    BattleData battleData,
    DataVals dataVals,
    BattleServantData receiver,
    BattleServantData? targetedAlly,
    BattleServantData? targetedEnemy,
  ) async {
    final functionRate = dataVals.Rate ?? 1000;
    if (functionRate < battleData.options.threshold) {
      return;
    }

    final dependFunction = await getDependFunc(battleData, dataVals);
    final dependVal = dataVals.DependFuncVals!;
    int gauge(BattleServantData svt) => svt.isPlayer ? svt.np : svt.npLineCount;
    // Let the dependent function select and resolve its targets exactly once
    final before = {for (final svt in battleData.nonnullAllActors) svt: gauge(svt)};

    final NiceFunction niceFunction = NiceFunction(
      funcId: dependFunction.funcId,
      funcType: dependFunction.funcType,
      funcTargetType: dependFunction.funcTargetType,
      funcTargetTeam: dependFunction.funcTargetTeam,
      funcPopupText: dependFunction.funcPopupText,
      funcPopupIcon: dependFunction.funcPopupIcon,
      functvals: dependFunction.functvals,
      funcquestTvals: dependFunction.funcquestTvals,
      funcGroup: dependFunction.funcGroup,
      vals: dependFunction.vals,
      buffs: dependFunction.buffs,
      svals: [dependVal],
    );

    // we provisioned only one dataVal
    await FunctionExecutor.executeFunctions(
      battleData,
      [niceFunction],
      1,
      activator: receiver,
      targetedAlly: targetedAlly,
      targetedEnemy: targetedEnemy,
    );

    int gain = 0;
    int chargePercent = 0;
    final conversion = dependVal.Value2 ?? 0;
    for (final entry in before.entries) {
      final target = entry.key;
      final loss = entry.value - gauge(target);
      if (loss <= 0) continue;

      // Only whole percentages of each player's NP can be absorbed
      final remainder = target.isPlayer ? loss % 100 : 0;
      if (remainder > 0) await target.changeNP(battleData, remainder, source: .absorbRefund);
      final drained = loss - remainder;
      if (drained == 0) continue;
      if (target.isPlayer == receiver.isPlayer) {
        gain += drained;
      } else if (receiver.isPlayer) {
        gain += drained * conversion;
      } else {
        // NP converted to enemy charge is awarded once per successful drain
        chargePercent += conversion;
      }
    }
    gain += chargePercent ~/ 100;
    if (gain <= 0) return;

    if (receiver.isEnemy) {
      if (!receiver.hasValidEnemyNp || await receiver.hasNpGainProhibition(battleData)) return;
      receiver.changeNPLineCount(gain);
      battleData.setFuncResult(receiver.uniqueId, true);
    } else {
      battleData.setFuncResult(receiver.uniqueId, await receiver.changeNP(battleData, gain));
    }
  }
}
