import 'package:chaldea/models/gamedata/individuality.dart' show Individuality;
import 'package:chaldea/models/models.dart';

import '../bond_rules.dart';

/// Target scope of a bond effect extracted from a `servantFriendshipUp` function.
enum BondEffectScope { self, team }

/// One bond effect, including conditions on its wearer and recipient.
class CeBondEffect {
  final BondEffectScope scope;
  final int rate;
  final int value;

  /// `skill.actIndividuality`, checked against the wearer.
  final List<int> wearerActIndiv;

  /// `vals.Individuality`, checked against the wearer; zero means none.
  final int wearerRequiredIndiv;

  /// `overWriteTvalsList`: any group may match, with every trait in that group.
  final List<List<int>> targetOrAll;

  /// `functvals`, checked against the recipient when [targetOrAll] is empty.
  final List<int> targetPartial;

  const CeBondEffect({
    required this.scope,
    required this.rate,
    required this.value,
    this.wearerActIndiv = const [],
    this.wearerRequiredIndiv = 0,
    this.targetOrAll = const [],
    this.targetPartial = const [],
  });

  bool get isFlat => wearerActIndiv.isEmpty && wearerRequiredIndiv == 0 && targetOrAll.isEmpty && targetPartial.isEmpty;

  bool get hasCondition => !isFlat;

  bool get hasTargetCondition => targetOrAll.isNotEmpty || targetPartial.isNotEmpty;

  bool wearerMatches(List<int> traits) {
    if (wearerActIndiv.isNotEmpty &&
        !Individuality.checkSignedIndivPartialMatch(self: traits, signedTarget: wearerActIndiv)) {
      return false;
    }
    if (wearerRequiredIndiv != 0 &&
        !Individuality.checkSignedIndivPartialMatch(self: traits, signedTarget: [wearerRequiredIndiv])) {
      return false;
    }
    return true;
  }

  bool targetMatches(List<int> traits) {
    if (targetOrAll.isNotEmpty) {
      return targetOrAll.any((and) => Individuality.checkSignedIndivAllMatch(self: traits, signedTarget: and));
    }
    if (targetPartial.isNotEmpty) {
      return Individuality.checkSignedIndivPartialMatch(self: traits, signedTarget: targetPartial);
    }
    return true;
  }

  /// A virtual support servant has no traits, so only unconditional effects apply.
  bool get matchesNoTraitPlaceholder => isFlat;

  /// Extracts the same bond effects used by the solver for one CE variant.
  /// [logicEventId] may reuse the resolved value for an immutable search request.
  static List<CeBondEffect> extractAll(
    CraftEssence ce,
    bool limitBreak,
    QuestPhase quest, {
    required bool support,
    int? logicEventId,
  }) {
    return extractSkills(
      ce.getActivatedSkills(limitBreak).values.expand((entries) => entries),
      quest,
      support: support,
      logicEventId: logicEventId ?? quest.logicEventId ?? 0,
      ceId: ce.id,
    );
  }

  static List<CeBondEffect> extractSkills(
    Iterable<NiceSkill> skills,
    QuestPhase? quest, {
    required bool support,
    required int logicEventId,
    int? ceId,
  }) {
    final effects = <CeBondEffect>[];
    for (final skill in skills) {
      for (final func in skill.functions) {
        if (func.funcType != FuncType.servantFriendshipUp) continue;
        if (quest != null &&
            func.funcquestTvals.isNotEmpty &&
            !Individuality.checkSignedIndivPartialMatch(
              self: quest.questIndividuality,
              signedTarget: func.funcquestTvals,
            )) {
          continue;
        }
        final vals = support ? (func.followerVals?.firstOrNull ?? func.svals.firstOrNull) : func.svals.firstOrNull;
        if (vals == null || !vals.isSatisfySupportSvt(support)) continue;
        if (vals.EventId != null && vals.EventId != 0 && vals.EventId != logicEventId) continue;
        final rate = vals.RateCount ?? 0;
        final value = vals.AddCount ?? 0;
        if (rate == 0 && value == 0) continue;
        final scope = switch (func.funcTargetType) {
          FuncTargetType.self when ceId == kHeroicSpiritPortraitDariusCeId => BondEffectScope.team,
          FuncTargetType.self => BondEffectScope.self,
          FuncTargetType.ptFull => BondEffectScope.team,
          _ => null,
        };
        if (scope == null) continue;
        final targetOrAll = func.getOverwriteTvalsList();
        effects.add(
          CeBondEffect(
            scope: scope,
            rate: rate,
            value: value,
            wearerActIndiv: skill.actIndividuality,
            wearerRequiredIndiv: vals.Individuality ?? 0,
            targetOrAll: targetOrAll,
            targetPartial: targetOrAll.isEmpty ? func.functvals : const [],
          ),
        );
      }
    }
    return effects;
  }
}
