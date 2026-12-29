import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/individuality.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';

import '../interactions/_dialog.dart';
import '../interactions/option_select.dart';
import 'battle.dart';

/// - currently only check mainAis
/// - Should allow [NiceAiActType.skillIdCheckbuff] too

const int _grandDualAssassinWarId = 8405;
const int _grandDualAssassinFreeBaseSvtAiId = 94150530;

mixin _AiManagerBase {
  bool _isFinalChapterRaid(QuestPhase? quest) {
    final questId = quest?.id;
    return questId != null && questId >= 4000801 && questId <= 4000848;
  }

  bool hasOnlyOneSkill(List<NiceAi> ais) {
    return ais.where((ai) => ai.aiAct.type == NiceAiActType.skillId && ai.aiAct.skill != null).length == 1;
  }
}

class FieldAiManager with _AiManagerBase {
  final List<FieldAi> aiIds;
  FieldAiManager([this.aiIds = const []]);

  List<NiceAiCollection> fieldAis = [];

  Future<void> fetchAiData(BattleData battleData) async {
    final List<NiceAiCollection> ais = [];
    for (final aiId in aiIds) {
      final ai = await battleData.fetchResource('Field AI', aiId.id, () => AtlasApi.ai(AiType.field, aiId.id));
      if (ai != null) {
        ais.add(ai);
      }
    }
    fieldAis = ais;
  }

  Future<void> simpleAiAct(BattleData battleData, AiTiming timing) async {
    for (final aiCollection in fieldAis) {
      final mainAis = NiceAiCollection.sortedAis(aiCollection.mainAis)..retainWhere((ai) => ai.timing == timing.value);
      if (!hasOnlyOneSkill(mainAis)) continue;
      for (final ai in mainAis) {
        if (ai.cond == NiceAiCond.none ||
            (ai.cond == NiceAiCond.turn && ai.vals.firstOrNull == 1) ||
            (ai.cond == NiceAiCond.commonReleaseId &&
                await AiCondEvaluator.isAllowedCommonRelease(battleData, ai.vals))) {
          if (ai.aiAct.type == NiceAiActType.skillId && ai.aiAct.target == NiceAiActTarget.random) {
            final skill = ai.aiAct.skill;
            if (skill == null) continue;
            final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.fieldAi, skillLv: ai.aiAct.skillLv ?? 1);
            await skillInfo.activate(battleData, defaultToPlayer: true);
            battleData.recorder.skill(
              prefix: 'FieldAI: ',
              battleData: battleData,
              activator: null,
              skill: skillInfo,
              fromPlayer: true,
              uploadEligible: battleData.niceQuest?.isLaplaceAllowAi == true,
            );
            break;
          }
        }
      }
    }
  }

  Future<void> actWaveStart(BattleData battleData) async {
    await simpleAiAct(battleData, AiTiming.waveStart);
  }

  Future<void> actWaveStartAnimation(BattleData battleData) async {
    await simpleAiAct(battleData, AiTiming.beforeWaveStartAnimation);
  }

  Future<void> actFinalChapterRaidOpening(BattleData battleData) async {
    if (!battleData.options.simulateAi || !_isFinalChapterRaid(battleData.niceQuest)) return;

    const maxClearCount = 7;
    final title = S.current.battle_defeated_fantasy_trees;
    final delegate = battleData.delegate;
    int? clearCount = delegate?.finalChapterRaidClearCount;
    delegate?.finalChapterRaidClearCount = null;
    if (clearCount == null && battleData.mounted) {
      clearCount = await showUserConfirm<int>(
        context: battleData.context!,
        builder: (context, _) => OptionSelectDialog<int>(
          title: title,
          items: List.generate(maxClearCount + 1, (index) => index),
          skipValue: 0,
        ),
      );
    }
    if (clearCount == null) return;
    // A replay can contain an invalid count. Only 1–7 map to opening skills.
    if (clearCount < 0 || clearCount > maxClearCount) clearCount = 0;
    battleData.replayDataRecord.finalChapterRaidClearCount = clearCount;
    final message = '$title $clearCount';
    battleData.battleLogger.action(message);
    battleData.recorder.message(message);

    if (clearCount == 0) return;
    final skill = await battleData.loadSkill(94152200 + clearCount);
    if (skill == null) return;
    final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.fieldAi, skillLv: 1);
    await skillInfo.activate(battleData);
  }

  Future<void> actTurnStart(BattleData battleData) async {
    if (battleData.turnCount > 0) {
      // since no real AI logic yet
      return;
    }
    await simpleAiAct(battleData, AiTiming.turnStart);
  }
}

class SvtAiManager with _AiManagerBase {
  final EnemyAi? enemyAi;
  Set<int> usedAiReactionTurnStart = {};
  SvtAiManager(this.enemyAi);
  NiceAiCollection? aiCollection;

  Future<void> fetchAiData(BattleData battleData) async {
    // Orochi recollection quests use AI 404350, which always activates the opening skill
    // The other seven Fantasy Trees already use AI that checks how many trees have been defeated
    // Use conditional AI 404480 so Orochi also respects the selected defeated trees count (0-7)
    // Don't know why Orochi's AI doesn't respect the selected count by default
    final aiId = _isFinalChapterRaid(battleData.niceQuest) && enemyAi?.aiId == 404350 ? 404480 : enemyAi?.aiId ?? 0;
    if (aiId == 0) return;
    aiCollection = await battleData.fetchResource('Servant AI', aiId, () => AtlasApi.ai(AiType.svt, aiId));
  }

  Future<void> reactionWaveStart(BattleData battleData, BattleServantData actor) async {
    if (aiCollection == null || battleData.niceQuest == null) return;
    final mainAis = NiceAiCollection.sortedAis(aiCollection!.mainAis)
      ..retainWhere((ai) => ai.actNum == NiceAiActNum.reactionWavestart);
    final isFinalChapterRaid = _isFinalChapterRaid(battleData.niceQuest);
    if (!hasOnlyOneSkill(mainAis) && !isFinalChapterRaid) return;
    for (final ai in mainAis) {
      if (isFinalChapterRaid) {
        if (!await AiCondEvaluator.evaluate(ai, battleData, actor, null)) continue;
        if (ai.aiAct.type == NiceAiActType.none) break;
      } else if (ai.cond != NiceAiCond.none) {
        continue;
      }
      if (ai.aiAct.type == NiceAiActType.skillId &&
          ai.aiAct.target == NiceAiActTarget.random &&
          ai.aiAct.targetIndividuality.isEmpty) {
        final skill = ai.aiAct.skill;
        if (skill == null) continue;
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtAi, skillLv: ai.aiAct.skillLv ?? 1);
        await skillInfo.activate(battleData, activator: actor, defaultToPlayer: false);
        battleData.recorder.skill(
          prefix: 'SvtAI: ',
          battleData: battleData,
          activator: actor,
          skill: skillInfo,
          fromPlayer: actor.isPlayer,
          uploadEligible: battleData.niceQuest?.isLaplaceAllowAi == true,
        );
        break;
      }
    }
  }

  // after shift servant only
  Future<void> afterTurnPlayerEnd(BattleData battleData, BattleServantData actor) async {
    if (aiCollection == null) return;
    final mainAis = NiceAiCollection.sortedAis(aiCollection!.mainAis)
      ..retainWhere((ai) => ai.actNum == NiceAiActNum.afterTurnPlayerEnd);
    if (!hasOnlyOneSkill(mainAis)) return;
    for (final ai in mainAis) {
      if (ai.cond == NiceAiCond.none &&
          ai.aiAct.type == NiceAiActType.skillId &&
          ai.aiAct.target == NiceAiActTarget.random &&
          ai.aiAct.targetIndividuality.isEmpty) {
        final skill = ai.aiAct.skill;
        if (skill == null) continue;
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtAi, skillLv: ai.aiAct.skillLv ?? 1);
        await skillInfo.activate(battleData, activator: actor, defaultToPlayer: false);
        battleData.recorder.skill(
          prefix: 'SvtAI: ',
          battleData: battleData,
          activator: actor,
          skill: skillInfo,
          fromPlayer: actor.isPlayer,
          uploadEligible: battleData.niceQuest?.isLaplaceAllowAi == true,
        );
        break;
      }
    }
  }

  // after firstEntry only, activate once per svt
  Future<void> reactionTurnStart(BattleData battleData, BattleServantData actor) async {
    if (aiCollection == null) return;
    final mainAis = NiceAiCollection.sortedAis(aiCollection!.mainAis)
      ..retainWhere((ai) => ai.actNum == NiceAiActNum.reactionTurnstart);
    if (!hasOnlyOneSkill(mainAis)) return;
    for (final ai in mainAis) {
      if (usedAiReactionTurnStart.contains(ai.id)) continue;
      if (ai.cond == NiceAiCond.none &&
          ai.aiAct.type == NiceAiActType.skillId &&
          ai.aiAct.target == NiceAiActTarget.random &&
          ai.aiAct.targetIndividuality.isEmpty) {
        final skill = ai.aiAct.skill;
        if (skill == null) continue;
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtAi, skillLv: ai.aiAct.skillLv ?? 1);
        await skillInfo.activate(battleData, activator: actor, defaultToPlayer: false);
        usedAiReactionTurnStart.add(ai.id);
        battleData.recorder.skill(
          prefix: 'SvtAI: ',
          battleData: battleData,
          activator: actor,
          skill: skillInfo,
          fromPlayer: actor.isPlayer,
          uploadEligible: battleData.niceQuest?.isLaplaceAllowAi == true,
        );
        break;
      }
    }
  }

  /// For now this is exclusively for Grand Duel Assassin's AI
  Future<void> reactionPlayerActionStart(BattleData battleData, BattleServantData actor) async {
    final warId = battleData.niceQuest?.warId ?? 0;
    if (aiCollection == null ||
        warId != _grandDualAssassinWarId ||
        enemyAi?.aiId != _grandDualAssassinFreeBaseSvtAiId) {
      return;
    }

    final mainAis = NiceAiCollection.sortedAis(aiCollection!.mainAis);
    // grande dual assassin hardcoded logic for func target
    final targetIndex = (battleData.turnCount - 1) % 3;
    final target = battleData.onFieldAllyServants.getOrNull(targetIndex);

    for (final ai in mainAis) {
      if (ai.actNum == NiceAiActNum.reactionPlayeractionstart &&
          await AiCondEvaluator.evaluate(ai, battleData, actor, target)) {
        if (ai.aiAct.type != NiceAiActType.skillId) {
          // other aiActType treated as no-op
          return;
        }

        final skill = ai.aiAct.skill;
        if (skill == null) return;
        final skillInfo = BattleSkillInfoData(skill, type: SkillInfoType.svtAi, skillLv: ai.aiAct.skillLv ?? 1);
        await skillInfo.activate(battleData, activator: actor, defaultToPlayer: false, preferredEnemy: target);
        battleData.recorder.skill(
          prefix: 'SvtAI: ',
          battleData: battleData,
          activator: actor,
          skill: skillInfo,
          fromPlayer: actor.isPlayer,
          uploadEligible: battleData.niceQuest?.isLaplaceAllowAi == true,
        );
        break;
      }
    }
  }
}

class AiCondEvaluator {
  AiCondEvaluator._();

  static Future<bool> evaluate(
    NiceAi ai,
    BattleData battleData,
    BattleServantData actor,
    BattleServantData? targetOverride,
  ) async {
    bool result = false;
    switch (ai.cond) {
      case NiceAiCond.none:
        result = true;
      case NiceAiCond.turn:
        result = battleData.turnCount == ai.vals.firstOrNull;
      case NiceAiCond.commonReleaseId:
        result = await isAllowedCommonRelease(battleData, ai.vals);
      case NiceAiCond.checkSelfIndividuality:
        result = Individuality.checkSignedIndividualities2(
          self: actor.getTraits(),
          signedTarget: ai.vals,
          matchedFunc: Individuality.isMatchArray,
          mismatchFunc: Individuality.isMatchArray,
        );
      case NiceAiCond.checkSelfBuffIndividuality:
      case NiceAiCond.checkSelfBuffActiveAndPassiveIndividuality:
        result = Individuality.checkSignedIndividualities2(
          self: actor.getBuffTraits(),
          signedTarget: ai.vals,
          matchedFunc: Individuality.isMatchArray,
          mismatchFunc: Individuality.isMatchArray,
        );
      case NiceAiCond.existIndividualityOpponentFront:
        // we don't have proper AI logic yet so allowing overrides for now
        final target = targetOverride ?? battleData.onFieldAllyServants.getOrNull(0);
        result = Individuality.checkSignedIndividualities2(
          self: target?.getTraits(),
          signedTarget: ai.vals,
          matchedFunc: Individuality.isMatchArray,
          mismatchFunc: Individuality.isMatchArray,
        );
      case NiceAiCond.existIndividualityOpponentCenter:
        final target = targetOverride ?? battleData.onFieldAllyServants.getOrNull(1);
        result = Individuality.checkSignedIndividualities2(
          self: target?.getTraits(),
          signedTarget: ai.vals,
          matchedFunc: Individuality.isMatchArray,
          mismatchFunc: Individuality.isMatchArray,
        );
      case NiceAiCond.existIndividualityOpponentBack:
        final target = targetOverride ?? battleData.onFieldAllyServants.getOrNull(2);
        result = Individuality.checkSignedIndividualities2(
          self: target?.getTraits(),
          signedTarget: ai.vals,
          matchedFunc: Individuality.isMatchArray,
          mismatchFunc: Individuality.isMatchArray,
        );
      default:
        result = false;
    }

    if (ai.condNegative) {
      result = !result;
    }
    return result;
  }

  static Future<bool> isAllowedCommonRelease(BattleData battleData, List<int> aiVals) async {
    if (aiVals.isEmpty) return true;
    final commonReleaseId = aiVals.first;
    assert(aiVals.where((e) => e > 10).length == 1, 'Ai contains multiple ids for common release cond: $aiVals');
    final releases = await battleData.fetchResource(
      'Common Release',
      commonReleaseId,
      () => AtlasApi.commonRelease(commonReleaseId),
    );
    if (releases == null) return true;
    if (CommonRelease.check(releases, _checkOneRelease) == false) {
      return false;
    }
    return true;
  }

  static bool? _checkOneRelease(CommonRelease release) {
    if (const <CondType>{.questClearPhase, .questClear}.contains(release.condType)) {
      return true;
    }
    return null;
  }
}
