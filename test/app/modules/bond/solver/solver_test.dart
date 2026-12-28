import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/battle/models/user.dart';
import 'package:chaldea/app/modules/bond/bond_rules.dart';
import 'package:chaldea/app/modules/bond/formation_bond_calc.dart';
import 'package:chaldea/app/modules/bond/solver/bond_effect.dart';
import 'package:chaldea/app/modules/bond/solver/solver.dart';
import 'package:chaldea/models/models.dart';

import '../../../../test_init.dart';

FormationBondOption _withFilters(
  FormationBondOption option, {
  int? maxCost,
  bool? favoriteSvtOnly,
  bool? favoriteSvtEquipOnly,
  BondReleaseReference? releaseReference,
  int? maxBond,
  Set<int>? excludedSvts,
  Set<int>? excludedCes,
}) {
  if (maxCost != null) option.maxCost = maxCost;
  if (favoriteSvtOnly != null) option.favoriteSvtOnly = favoriteSvtOnly;
  if (favoriteSvtEquipOnly != null) option.favoriteSvtEquipOnly = favoriteSvtEquipOnly;
  if (releaseReference != null) option.releaseReference = releaseReference;
  if (maxBond != null) option.maxBond = maxBond;
  if (excludedSvts != null) option.excludedSvts = excludedSvts;
  if (excludedCes != null) option.excludedCes = excludedCes;
  return option;
}

void main() {
  setUpAll(initiateForTest);

  Set<int> excludeOtherCes(Set<int> allowed) => db.gameData.craftEssencesById.keys.toSet().difference(allowed);

  // Keep the CE catalog stable for cases that assert a search budget or publication schedule.
  const lastBenchmarkCeCollectionNo = 2709;
  Set<int> excludeCesAfterBenchmark() => {
    for (final ce in db.gameData.craftEssencesById.values)
      if (ce.collectionNo > lastBenchmarkCeCollectionNo) ce.id,
  };

  test('progressive search uses the selected account for servants and owned CE families', () async {
    final first = User();
    final second = User();
    final firstSvt = db.gameData.servantsById[100100]!;
    final secondSvt = db.gameData.servantsById[100200]!;
    final firstCe = db.gameData.craftEssencesById[BondCeIdentity.portraits.first]!;
    final secondCe = db.gameData.craftEssencesById[BondCeIdentity.portraits.last]!;
    first.svtStatusOf(firstSvt.collectionNo).favorite = true;
    second.svtStatusOf(secondSvt.collectionNo).favorite = true;
    first.ceStatusOf(firstCe.collectionNo).status = CraftStatus.owned;
    second.ceStatusOf(secondCe.collectionNo).status = CraftStatus.owned;

    for (final (user, svt, ce) in [(first, firstSvt, firstCe), (second, secondSvt, secondCe)]) {
      final accountBefore = jsonEncode(user);
      final result = await FormationBondSolver.solveProgressively(
        option: FormationBondOption(
          maxServants: 1,
          maxCost: 100,
          excludedCes: excludeOtherCes(BondCeIdentity.portraits.toSet()),
        ),
        quest: QuestPhase(bond: 1000),
        formation: BattleTeamSetup(),
        user: user,
        useWorkerIsolate: false,
      ).last;
      expect(result.candidateSvtIds, [svt.id]);
      expect(result.candidateCes?.limited, [ce.id]);
      expect(jsonEncode(user), accountBefore);
    }
  });

  test('Mash grants one team bonus independently of a forced form', () {
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.svt(db.gameData.servantsById[800100]!);
    formation.svts[1] = PlayerSvtData.svt(db.gameData.servantsById[100100]!);
    final option = FormationBondOption(
      maxServants: 2,
      maxCost: 99,
      frontlineBonus: false,
      searchFixedAscensions: false,
      excludedCes: excludeOtherCes({}),
    );
    final quest = QuestPhase(
      id: 3000800,
      phase: 1,
      openedAt: 1623411000,
      closedAt: 1893423600,
      bond: 1000,
      phaseIndividuality: [94000081],
    );
    BondSolvedTeam solve(bool fast) =>
        FormationBondSolver.solve(quest: quest, option: option, formation: formation, useCeFirst: fast).best!;
    for (final enabled in [true, false]) {
      option.enableEvent = enabled;
      final expected = enabled ? 1200 : 1000;
      expect(option.availableBondSkillIds(quest, null).where({962095, 962096, 962097, 970871}.contains), [970871]);
      expect(option.calcResults(quest, formation).take(2).map((r) => r.totalBond), [expected, expected]);
      for (final fast in [false, true]) {
        final team = solve(fast);
        expect(team.slots.map((s) => s.bond), [expected, expected]);
        final details = FormationBondSolver.recipientDetails(
          team: team,
          target: team.slots.last,
          option: option,
          quest: quest,
          formation: formation,
        )!;
        expect(details.eventSkills.map((e) => e.skill.id), [if (enabled) 970871]);
      }
    }
    option.enableEvent = true;
    quest.extraDetail = QuestPhaseExtraDetail.fromJson({
      'overwriteSvtLimitCounts': [
        {'svtId': 800100, 'limitCount': 17, 'iconId': 101},
      ],
    });
    quest.phaseIndividuality = [94000180];
    expect(option.availableBondSkillIds(quest, null), isNot(contains(970871)));
    expect(solve(true).totalCost, formation.totalCost + 16);
    expect(solve(true).totalBond, 2000);
    quest.phaseIndividuality = [94000081, 94000180];
    option.svtBonus.first
      ..isBond15 = true
      ..isBondReachLimit = true;
    expect(solve(true).slots.map((s) => s.bond), [0, 1450]);
    formation.svts.first.supportType = SupportSvtType.friend;
    expect(option.calcResults(quest, formation)[1].totalBond, 1000);
    expect(solve(true).totalBond, 1000);
  });

  test('quest stage order, current costume and temporary forms stay local to the quest', () {
    final mash = db.gameData.servantsById[800100]!;
    final quest = QuestPhase(id: 94063808, phase: 1, bond: 1000);
    void stages(List<int> values) {
      quest.extraDetail = QuestPhaseExtraDetail.fromJson({
        'overwriteSvtLimitCounts': [
          {'svtId': 100100, 'limitCount': 2},
          for (final stage in values) {'svtId': mash.id, 'limitCount': stage},
        ],
      });
    }

    stages([13, 12, 13]);
    expect(quest.overwriteStages(mash.id), [13, 12]);
    expect(BondReleaseRules.effectiveLimit(quest, mash, 4), 800150);
    expect(BondReleaseRules.effectiveLimit(quest, mash, 800140), 800140);
    stages([2, 3]);
    expect(BondReleaseRules.questLimits(quest, mash), [2, 4]);
    expect(BondReleaseRules.effectiveLimit(quest, mash, 1), 2);
    expect(BondReleaseRules.effectiveLimit(quest, mash, 3), 4);
    final boudica = db.gameData.servantsById[205300]!;
    void forceStage(int svtId, int stage) => quest.extraDetail = QuestPhaseExtraDetail.fromJson({
      'overwriteSvtLimitCounts': [
        {'svtId': svtId, 'limitCount': stage},
      ],
    });
    for (final (forced, limit) in [(2, 2), (3, 4)]) {
      forceStage(boudica.id, forced);
      for (final stored in [0, 1, 2, 3, 4]) {
        expect(BondReleaseRules.effectiveLimit(quest, boudica, stored), limit);
      }
      forceStage(mash.id, forced);
      expect(BondReleaseRules.effectiveLimit(quest, mash, 4), limit);
    }
    final formation = BattleTeamSetup()..svts[0] = PlayerSvtData.svt(mash);
    final option = FormationBondOption(maxServants: 1, maxCost: 99, excludedCes: excludeOtherCes({}));
    for (final (stage, id) in [(17, 800190), (18, 800151), (19, 800200)]) {
      stages([stage]);
      for (final search in [false, true]) {
        option.searchFixedAscensions = search;
        for (final fast in [false, true]) {
          final result = FormationBondSolver.solve(
            option: option,
            quest: quest,
            formation: formation,
            useCeFirst: fast,
          );
          expect(result.best!.slots.single.limitCount, id);
          expect(result.best!.totalCost, option.effectiveCost(quest, formation));
          expect(formation.svts.first.limitCount, 4);
        }
      }
    }
  });

  test('a quest-forced story form stays in previews and exports restore the daily form', () {
    final mash = db.gameData.servantsById[800100]!;
    expect(BondReleaseRules.playableLimit(mash, 800200), isNull);
    expect(BondReleaseRules.playableLimit(mash, 800190), 800190);
    expect(BondReleaseRules.exportLimit(mash, 800200, 800151), 4);
    expect(BondReleaseRules.exportLimit(mash, 800151, 800190), 800190);
    expect(BondReleaseRules.exportLimit(mash, 800190, 2), 800190);
    final quest = QuestPhase(
      id: 4000527,
      phase: 1,
      bond: 1000,
      extraDetail: QuestPhaseExtraDetail.fromJson({
        'overwriteSvtLimitCounts': [
          {'svtId': 800100, 'limitCount': 19},
        ],
      }),
    );
    final formation = BattleTeamSetup()..svts[0] = (PlayerSvtData.svt(mash)..limitCount = 2);
    final option = FormationBondOption(maxServants: 1, maxCost: 99, excludedCes: excludeOtherCes({}));
    BondSolvedSlot storySlot() => BondSolvedSlot(
      position: 0,
      servantId: 800100,
      limitCount: 800200,
      equip1: null,
      equip3: null,
      isSupport: false,
      fixedServant: false,
      bond: 1000,
      cost: 0,
      servantCandidates: const [800200],
      equip1Candidates: const [],
      equip3Candidates: const [],
      servantVariants: const {800100: 800200},
    );
    for (final fast in [false, true]) {
      final result = FormationBondSolver.solve(option: option, quest: quest, formation: formation, useCeFirst: fast);
      final team = result.best!;
      expect(team.slots.single.limitCount, 800200);
      int exported(BondSolvedSlot slot, BattleTeamSetup source) => BondSolvedTeam(team.totalBond, team.totalCost, [
        slot,
      ]).applyTo(source, option, forExport: true).svts[0].limitCount;
      expect(exported(team.slots.single, formation), 2);
      expect(exported(storySlot(), formation), 2);
      expect(exported(storySlot(), BattleTeamSetup()), 4);
    }
    expect(formation.toFormationData().svts[0]!.limitCount, 2);
    expect(BondReleaseRules.effectiveLimit(QuestPhase(bond: 1000), mash, 2), 2);
  });

  test('optional team source is exact across COST, streaming, candidates and workers', () async {
    final formation = BattleTeamSetup();
    final quest = QuestPhase(
      id: 4000801,
      phase: 1,
      openedAt: 1623411000,
      closedAt: 1893423600,
      bond: 1000,
      phaseIndividuality: [94000081],
      extraDetail: QuestPhaseExtraDetail.fromJson({
        'overwriteSvtLimitCounts': [
          {'svtId': 800100, 'limitCount': 17, 'iconId': 101},
        ],
      }),
    );
    final option = FormationBondOption(
      maxServants: 2,
      favoriteSvtOnly: false,
      frontlineBonus: false,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({800100, 100100, 200100}),
      excludedCes: excludeOtherCes({}),
    );
    BondSolverResult solve(bool fast, bool stream, [int? budget]) => FormationBondSolver.solve(
      option: option,
      quest: quest,
      formation: formation,
      useCeFirst: fast,
      useStreamingCeFirst: stream,
      maxNodes: budget,
      maxCandidates: 10,
    );
    for (final cost in [15, 16, 27, 28, 31, 32]) {
      option.maxCost = cost;
      final reference = solve(false, false);
      for (final stream in [false, true]) {
        final result = solve(true, stream);
        expect(result.isCeFirst, isTrue);
        expect(result.provenOptimal, isTrue);
        expect(result.best!.totalBond, reference.best!.totalBond);
        expect(
          result.best!.totalBond,
          cost < 16
              ? 1000
              : cost < 28
              ? 1200
              : 2400,
        );
        for (final team in [result.best!, ...result.candidates, ...result.ties]) {
          final applied = team.applyTo(formation, option);
          expect(team.totalCost, lessThanOrEqualTo(cost));
          expect(team.slots.map((s) => s.bond), option.calcResults(quest, applied).take(2).map((r) => r.totalBond));
          for (final slot in team.slots) {
            expect(slot.servantVariants.containsKey(800100), slot.servantId == 800100);
          }
        }
      }
    }
    final asyncResult = await FormationBondSolver.solveAsync(option: option, quest: quest, formation: formation);
    expect(asyncResult.best!.totalBond, 2400);
    for (final stream in [true, false]) {
      final limited = solve(true, stream, 1);
      expect(limited.visitedNodes, lessThanOrEqualTo(1));
      expect(limited.provenOptimal, isFalse);
    }
    for (final worker in [false, true]) {
      final updates = await FormationBondSolver.solveProgressively(
        option: option,
        quest: quest,
        formation: formation,
        useWorkerIsolate: worker,
        useStreamingCeFirst: true,
      ).toList();
      expect(updates.last.provenOptimal, isTrue);
      expect(updates.last.best!.totalBond, 2400);
      expect(updates.where((e) => e.provenOptimal).every((e) => e.best?.totalBond == 2400), isTrue);
    }
  });

  test('frontline order maximizes each concrete party including replacement candidates', () async {
    final quest = _CountingLogicalEventQuest(80604); // +50%, +30%, three +20% and two ordinary servants.
    final formation = BattleTeamSetup()..svts[5].supportType = SupportSvtType.friend;
    final option = FormationBondOption(
      frontlineBonus: true,
      favoriteSvtOnly: false,
      maxCost: 99,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({
        106600,
        2501000,
        100800,
        101300,
        102200,
        100100,
        100200,
      }),
      excludedCes: excludeOtherCes({}),
    );
    void check(BondSolverResult result, {int maximum = 7200}) {
      expect(result.best!.totalBond, maximum);
      expect(result.candidates.first.totalBond, maximum);
      var checked = 0;
      for (final team in result.candidates) {
        final party = team.previewTeam.applyTo(formation, option);
        int score() => option.calcResults(quest, party).fold<int>(0, (sum, r) => sum + r.totalBond);
        expect(score(), team.totalBond);
        expect(team.slots.map((s) => s.bond), option.calcResults(quest, party).map((r) => r.totalBond));
        expect(team.slots.last.isSupport, isTrue);
        expect(team.totalCost, party.totalCost);
        final fixed = formation.svts.first.equip1.ce;
        if (fixed != null) {
          expect(team.slots.first.fixedEquip1, isTrue);
          expect(party.svts.first.equip1.ce?.id, fixed.id);
        }
        for (int front = 0; front < 3; front++) {
          for (int back = 3; back < 5; back++) {
            final slots = party.svts;
            final a = slots[front], b = slots[back];
            if (b.svt == null && team.slots[front].fixedEquip1) continue;
            slots[front] = b.copy()..equip1 = a.equip1;
            slots[back] = a.copy()..equip1 = b.equip1;
            final swapped = score();
            slots[front] = a;
            slots[back] = b;
            expect(
              swapped,
              lessThanOrEqualTo(team.totalBond),
              reason: 'candidate $checked ${team.slots.map((s) => (s.servantId, s.bond))}',
            );
          }
        }
        checked++;
      }
      expect(checked, greaterThan(1));
    }

    for (final (fast, stream) in [(true, false), (true, true), (false, false)]) {
      check(
        FormationBondSolver.solve(
          option: option,
          quest: quest,
          formation: formation,
          useCeFirst: fast,
          useStreamingCeFirst: stream,
        ),
      );
    }
    check(await FormationBondSolver.solveProgressively(option: option, quest: quest, formation: formation).last);

    // Five portrait bonuses plus a flat 500 tied to the first slot.
    formation.svts.first.equip1 = SvtEquipData(ce: db.gameData.craftEssencesById[kHeroicSpiritPortraitDariusCeId]!);
    option.svtBonus.first.addValue = 500;
    check(FormationBondSolver.solve(option: option, quest: quest, formation: formation), maximum: 7950);
  });

  test('a free team source stays exact under any node budget and after cancellation', () async {
    final quest = QuestPhase(
      id: 4000801,
      phase: 1,
      openedAt: 1623411000,
      closedAt: 1893423600,
      bond: 1000,
      phaseIndividuality: [94000081],
      extraDetail: QuestPhaseExtraDetail.fromJson({
        'overwriteSvtLimitCounts': [
          {'svtId': 800100, 'limitCount': 17, 'iconId': 101},
        ],
      }),
    );
    final formation = BattleTeamSetup();
    final option = FormationBondOption(
      maxServants: 2,
      favoriteSvtOnly: false,
      frontlineBonus: false,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({800100, 100100, 200100}),
      excludedCes: excludeOtherCes({}),
    );
    // The later branch without Mash wins 3000 to 2900.
    for (final id in [100100, 200100]) {
      final servant = db.gameData.servantsById[id]!;
      final original = servant.extraPassive;
      addTearDown(() => servant.extraPassive = original);
      servant.extraPassive = [
        NiceSkill(
          id: 9900000 + id,
          extraPassive: [ExtraPassive(num: 16, priority: 1, startedAt: 0, endedAt: 1893423600)],
          functions: [
            NiceFunction(
              funcId: 9900000 + id,
              funcType: FuncType.servantFriendshipUp,
              funcTargetType: FuncTargetType.self,
              svals: [
                DataVals({'RateCount': 500}),
              ],
            ),
          ],
        ),
      ];
    }
    void check(BondSolverResult result) {
      final team = result.best!;
      expect(team.totalCost, lessThanOrEqualTo(option.maxCost ?? 99));
      expect(
        team.slots.map((s) => s.bond),
        option.calcResults(quest, team.applyTo(formation, option)).take(2).map((r) => r.totalBond),
      );
      if (result.provenOptimal) expect(team.totalBond, 3000);
    }

    final reference = FormationBondSolver.solve(option: option, quest: quest, formation: formation, useCeFirst: false);
    expect(reference.best!.totalBond, 3000);
    for (final streaming in [false, true]) {
      for (final budget in [1, 2, 8]) {
        final result = FormationBondSolver.solve(
          option: option,
          quest: quest,
          formation: formation,
          useStreamingCeFirst: streaming,
          maxNodes: budget,
          maxCandidates: 5,
        );
        expect(result.visitedNodes, lessThanOrEqualTo(budget));
        expect(result.isCeFirst, isTrue);
        expect(result.provenOptimal, budget >= 2);
        expect(result.best!.totalBond, budget == 1 ? 2900 : 3000);
        check(result);
      }
    }
    for (final worker in [false, true]) {
      final updates = <BondSolverResult>[];
      final cancelled = Completer<void>();
      late StreamSubscription<BondSolverResult> subscription;
      subscription =
          FormationBondSolver.solveProgressively(
            option: option,
            quest: quest,
            formation: formation,
            useWorkerIsolate: worker,
            useStreamingCeFirst: true,
          ).listen((result) {
            if (result.best == null) return;
            updates.add(result);
            if (updates.length == 1) unawaited(subscription.cancel().then((_) => cancelled.complete()));
          });
      await cancelled.future.timeout(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(updates.single.provenOptimal, isFalse);
      expect(updates.single.best!.totalBond, 2900);
      check(updates.single);
    }
  });

  test('switching quests re-resolves forced forms, traits and the team source', () {
    final mash = db.gameData.servantsById[800100]!;
    QuestPhase quest({List<int>? traits, int? stage, int id = 3000800}) => QuestPhase(
      id: id,
      phase: 1,
      openedAt: 1623411000,
      closedAt: 1893423600,
      bond: 1000,
      phaseIndividuality: traits,
      extraDetail: stage == null
          ? null
          : QuestPhaseExtraDetail.fromJson({
              'overwriteSvtLimitCounts': [
                {'svtId': 800100, 'limitCount': stage},
              ],
            }),
    );
    final forced = quest(traits: [94000081], stage: 17, id: 4000801);
    final noForm = quest(traits: [94000081]);
    final noBonus = quest(stage: 12, id: 3000305);
    final formation = BattleTeamSetup();
    final option = FormationBondOption(
      maxServants: 2,
      maxCost: 99,
      favoriteSvtOnly: false,
      frontlineBonus: false,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({800100, 100100, 200100}),
      excludedCes: excludeOtherCes({}),
    );
    final initialCostByCeFirst = <bool, int>{};
    for (final (index, phase) in [forced, noBonus, noForm, forced].indexed) {
      for (final fast in [false, true]) {
        final team = FormationBondSolver.solve(
          option: option,
          quest: phase,
          formation: formation,
          useCeFirst: fast,
        ).best!;
        expect(team.totalBond, phase == noBonus ? 2000 : 2400);
        for (final slot in team.slots.where((s) => s.servantId == 800100)) {
          if (phase == noForm) {
            expect(BondReleaseRules.playableLimit(mash, slot.limitCount!), isNotNull);
          } else {
            expect(slot.limitCount, BondReleaseRules.effectiveLimit(phase, mash, 4));
          }
        }
        expect(
          team.slots.map((s) => s.bond),
          option.calcResults(phase, team.applyTo(formation, option)).take(2).map((r) => r.totalBond),
        );
        if (index == 0) initialCostByCeFirst[fast] = team.totalCost;
        if (index == 3) expect(team.totalCost, initialCostByCeFirst[fast]);
      }
    }
    expect(BondReleaseRules.effectiveLimit(forced, mash, 4), 800190);
    expect(BondReleaseRules.effectiveLimit(noForm, mash, 4), 4);
  });

  test('forms of one servant with different team contributions stay exact on every path', () {
    final mash = db.gameData.servantsById[800100]!;
    final costume = BondReleaseRules.traits(mash, 800190, 0, BondReleaseReference.jp);
    final story = BondReleaseRules.traits(mash, 800151, 0, BondReleaseReference.jp);
    final costumeOnly = costume.toSet().difference(story.toSet()).toList()..sort();
    expect(costumeOnly, isNotEmpty);
    NiceSkill bonus(int rate) => NiceSkill(
      id: 9999100 + rate,
      extraPassive: [ExtraPassive(num: 98, priority: rate, startedAt: 0, endedAt: 1893423600)],
      functions: [
        NiceFunction(
          funcId: 9999100 + rate,
          funcType: FuncType.servantFriendshipUp,
          funcTargetType: FuncTargetType.ptFull,
          svals: [
            DataVals({'RateCount': rate}),
          ],
        ),
      ],
    );
    final original = mash.extraPassive;
    addTearDown(() => mash.extraPassive = original);
    NiceSkill conditional() => NiceSkill(
      id: 9999101,
      extraPassive: [
        ExtraPassive(
          num: 98,
          priority: 300,
          startedAt: 0,
          endedAt: 1893423600,
          script: SvtPassiveSkillScript.fromJson({'condIndividuality': costumeOnly}),
        ),
      ],
      functions: [
        NiceFunction(
          funcId: 9999130,
          funcType: FuncType.servantFriendshipUp,
          funcTargetType: FuncTargetType.ptFull,
          svals: [
            DataVals({'RateCount': 300}),
          ],
        ),
      ],
    );
    mash.extraPassive = [...original, bonus(100), conditional()];
    final quest = QuestPhase(
      id: 4000801,
      phase: 1,
      openedAt: 1623411000,
      closedAt: 1893423600,
      bond: 1000,
      phaseIndividuality: [94000081],
      extraDetail: QuestPhaseExtraDetail.fromJson({
        'overwriteSvtLimitCounts': [
          {'svtId': 800100, 'limitCount': 17},
          {'svtId': 800100, 'limitCount': 18},
        ],
      }),
    );
    expect(BondReleaseRules.questLimits(quest, mash), [800190, 800151]);
    final option = FormationBondOption(
      maxServants: 2,
      maxCost: 99,
      favoriteSvtOnly: false,
      frontlineBonus: false,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({800100, 100100, 200100}),
      excludedCes: excludeOtherCes({}),
    );
    for (final search in [false, true]) {
      option.searchFixedAscensions = search;
      for (final fixed in [false, true]) {
        final formation = BattleTeamSetup();
        if (fixed) formation.svts[0] = PlayerSvtData.svt(mash)..limitCount = 800151;
        for (final (fast, stream) in [(false, false), (true, false), (true, true)]) {
          final team = FormationBondSolver.solve(
            option: option,
            quest: quest,
            formation: formation,
            useCeFirst: fast,
            useStreamingCeFirst: stream,
          ).best!;
          final slots = team.slots.where((s) => s.servantId == 800100).toList();
          // Mash grants 20% plus 30% in costume 17 or 10% in costume 18.
          final expected = search || !fixed ? 1500 : 1300;
          expect(team.slots.map((s) => s.bond), everyElement(expected));
          if (expected == 1500) expect(slots.single.limitCount, 800190);
          expect(
            team.slots.map((s) => s.bond),
            option.calcResults(quest, team.applyTo(formation, option)).take(2).map((r) => r.totalBond),
          );
        }
      }
    }
  });

  test('a mandatory team source survives top-F even with a lower personal score', () {
    final quest = QuestPhase(
      bond: 1000,
      phaseIndividuality: [94000081],
      closedAt: 1893423600,
      extraDetail: QuestPhaseExtraDetail.fromJson({
        'overwriteSvtLimitCounts': [
          {'svtId': 800100, 'limitCount': 17},
        ],
      }),
    );
    final formation = BattleTeamSetup();
    final option = FormationBondOption(
      maxServants: 2,
      maxCost: 32,
      frontlineBonus: false,
      favoriteSvtOnly: false,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({800100, 100100, 100600, 100900}),
      excludedCes: excludeOtherCes({}),
    );
    final mash = db.gameData.servantsById[800100]!;
    final original = mash.extraPassive;
    addTearDown(() => mash.extraPassive = original);
    for (final penalty in [100, 400, 500]) {
      mash.extraPassive = [
        ...original,
        NiceSkill(
          id: 9999999,
          extraPassive: [ExtraPassive(num: 99, priority: 1, startedAt: 0, endedAt: 1893423600)],
          functions: [
            NiceFunction(
              funcId: 9999999,
              funcType: FuncType.servantFriendshipUp,
              funcTargetType: FuncTargetType.self,
              svals: [
                DataVals({'RateCount': -penalty}),
              ],
            ),
          ],
        ),
      ];
      for (final (fast, stream) in [(false, false), (true, false), (true, true)]) {
        final result = FormationBondSolver.solve(
          option: option,
          quest: quest,
          formation: formation,
          useCeFirst: fast,
          useStreamingCeFirst: stream,
        );
        expect(result.isCeFirst, fast);
        expect(result.best!.totalBond, penalty == 100 ? 2300 : 2000);
        for (final team in [result.best!, ...result.ties, ...result.candidates]) {
          final manual = option.calcResults(quest, team.applyTo(formation, option));
          expect(team.slots.map((s) => s.bond), manual.take(2).map((r) => r.totalBond));
        }
      }
    }
  });

  test('event 80558 grants 5 percent to the party and two free sources use general search', () {
    final quest = _CountingLogicalEventQuest(80558);
    final formation = BattleTeamSetup();
    final option = FormationBondOption(
      maxServants: 2,
      maxCost: 60,
      frontlineBonus: false,
      favoriteSvtOnly: false,
      excludedSvts: db.gameData.servantsById.keys.toSet().difference({800100, 100100}),
      excludedCes: excludeOtherCes({}),
    );
    BondSolverResult solve() => FormationBondSolver.solve(option: option, quest: quest, formation: formation);
    final result = solve();
    expect(result.isCeFirst, isTrue);
    expect(result.best!.totalBond, 2100);
    final other = db.gameData.servantsById[100100]!;
    final previous = other.extraPassive;
    addTearDown(() => other.extraPassive = previous);
    other.extraPassive = db.gameData.servantsById[800100]!.extraPassive;
    final multiple = solve();
    expect(multiple.isCeFirst, isFalse);
    expect(multiple.best!.totalBond, 2200);
    option.enableEvent = false;
    expect(solve().best!.totalBond, 2000);
  });

  const dominanceCes = {9403990, 9406010, 9401970, 9403520};

  test('CE extraction reuses the logical event ID including zero without substituting war binding', () {
    final ce = db.gameData.craftEssencesById[9407110]!;
    for (final binding in [null, 0, 80432, 80433]) {
      final quest = _CountingLogicalEventQuest(binding);
      for (final support in [false, true]) {
        for (final lb in [false, true]) {
          final expected = CeBondEffect.extractAll(ce, lb, quest, support: support);
          quest.reads = 0;
          final cached = CeBondEffect.extractAll(ce, lb, quest, support: support, logicEventId: binding ?? 0);
          expect(quest.reads, 0);
          Object describe(CeBondEffect e) => [
            e.scope,
            e.rate,
            e.value,
            e.wearerActIndiv,
            e.wearerRequiredIndiv,
            e.targetOrAll,
            e.targetPartial,
          ];
          expect(cached.map(describe).toList(), expected.map(describe).toList());
          if (binding != 80432) expect(cached, isEmpty);
        }
      }
    }
  });

  test('each solve resolves the logical event ID once and a new solve resolves it again', () {
    final quest = _CountingLogicalEventQuest(0);
    final formation = BattleTeamSetup()..svts[0] = PlayerSvtData.svt(db.gameData.servantsById[100100]!);
    final option =
        FormationBondOption(
            enableEvent: false,
            frontlineBonus: false,
            favoriteSvtOnly: false,
            favoriteSvtEquipOnly: false,
            searchFixedAscensions: false,
          )
          ..maxServants = 1
          ..maxCost = 999
          ..excludedCes = excludeOtherCes({9407110, 9403990});
    for (final fast in [false, true]) {
      for (final event in [false, true]) {
        option.enableEvent = event;
        for (final binding in [0, 80432]) {
          quest.binding = binding;
          quest.reads = 0;
          final result = FormationBondSolver.solve(
            option: option,
            quest: quest,
            formation: formation,
            useCeFirst: fast,
            maxCandidates: 1,
          );
          expect(quest.reads, 1);
          expect(result.provenOptimal, isTrue);
          final manual = option.calcResults(quest, result.best!.applyTo(formation, option));
          expect(result.best!.totalBond, manual.first.totalBond);
        }
      }
    }
  });

  test('quest-wide and servant campaigns agree with the score and recipient details', () {
    final first = db.gameData.servantsById[100100]!;
    final second = db.gameData.servantsById[200100]!;
    final quest = _CountingLogicalEventQuest(9900002)
      ..id = 9900001
      ..openedAt = 100
      ..closedAt = 200;
    final event = Event(
      id: 9900002,
      name: 'Test campaign',
      startedAt: 50,
      endedAt: 250,
      campaignQuests: [EventQuest(questId: quest.id)],
      campaigns: [
        EventCampaign(
          idx: 1,
          target: CombineAdjustTarget.questFriendship,
          calcType: EventCombineCalc.multiplication,
          value: 1200,
        ),
        EventCampaign(
          idx: 2,
          target: CombineAdjustTarget.questFriendship,
          targetIds: [first.id],
          calcType: EventCombineCalc.addition,
          value: 300,
        ),
      ],
    );
    db.gameData.events[event.id] = event;
    final originalPassives = first.extraPassive;
    addTearDown(() {
      db.gameData.events.remove(event.id);
      first.extraPassive = originalPassives;
    });
    final skill = NiceSkill(
      id: 9900003,
      name: 'Test bond passive',
      extraPassive: [ExtraPassive(num: 1, priority: 1, eventId: event.id, startedAt: 50, endedAt: 250)],
      functions: [
        NiceFunction(
          funcId: 9900004,
          funcType: FuncType.servantFriendshipUp,
          funcTargetType: FuncTargetType.self,
          svals: [
            DataVals({'RateCount': 100, 'AddCount': 17}),
          ],
        ),
      ],
    );
    first.extraPassive = [skill];
    final ce = db.gameData.craftEssencesById[kHeroicSpiritPortraitDariusCeId]!;
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.svt(first)..equip1 = SvtEquipData(ce: ce);
    formation.svts[1] = PlayerSvtData.svt(second);
    final option = FormationBondOption(
      maxServants: 2,
      maxCost: 999,
      searchFixedAscensions: false,
      excludedCes: db.gameData.craftEssencesById.keys.toSet(),
    )..validate(quest);
    option.svtBonus[0]
      ..addRate = 50
      ..addValue = 3;
    option.svtBonus[1].isBond15 = true;

    for (final (eventSkillEnabled, targetedCampaignEnabled, expectedFirst) in [
      (true, true, 2350),
      (false, true, 2213),
      (false, false, 1853),
    ]) {
      option.enableEvent = eventSkillEnabled;
      option.campaigns[event.id]![2] = targetedCampaignEnabled;
      final expected = [expectedFirst, 1790];
      expect(option.calcResults(quest, formation).take(2).map((bonus) => bonus.totalBond), expected);
      for (final fast in [false, true]) {
        final result = FormationBondSolver.solve(option: option, quest: quest, formation: formation, useCeFirst: fast);
        expect(result.isCeFirst, fast);
        final team = result.best!;
        expect(team.slots.map((slot) => slot.bond), expected);
        final details = FormationBondSolver.recipientDetails(
          team: team,
          target: team.slots[0],
          option: option,
          quest: quest,
          formation: formation,
        )!;
        expect(details.campaigns.map((bonus) => bonus.rate), [200, if (targetedCampaignEnabled) 300]);
        expect(details.eventSkills.map((bonus) => (bonus.skill.id, bonus.rate, bonus.value)), [
          if (eventSkillEnabled) (skill.id, 100, 17),
        ]);
        expect(details.craftEssences.single.value, 50);
        expect(details.frontlineRate, 200);
        expect(details.bond15Sources.single.servantId, second.id);
        expect(details.uncappedRate, 500 + (targetedCampaignEnabled ? 300 : 0) + (eventSkillEnabled ? 100 : 0));
      }
    }
  });

  test('streaming handles Grand identity, budgets and both progressive execution paths', () async {
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.svt(db.gameData.servantsById[100100]!)..grandSvt = true;
    formation.svts[2]
      ..supportType = SupportSvtType.friend
      ..grandSvt = true;
    final quest = QuestPhase(bond: 1000, extraDetail: QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1));
    final availableCes = <int>{9401970, 9403520, 9403990, ...BondCeIdentity.portraits, ...BondCeIdentity.fsn};
    final option = FormationBondOption(enableEvent: false, favoriteSvtOnly: false, favoriteSvtEquipOnly: false)
      ..maxServants = 3
      ..maxCost = 45
      ..searchFixedAscensions = false
      ..excludedSvts = (db.gameData.servantsById.keys.toSet()..removeAll([100100, 200100, 300100]))
      ..excludedCes = db.gameData.craftEssencesById.keys.toSet().difference(availableCes);
    final expected = FormationBondSolver.solve(option: option, quest: quest, formation: formation, maxCandidates: 1);
    expect(expected.provenOptimal, isTrue);
    for (final budget in [0, 1]) {
      final limited = FormationBondSolver.solve(
        option: option,
        quest: quest,
        formation: formation,
        useStreamingCeFirst: true,
        maxNodes: budget,
        maxTies: 1,
        maxCandidates: 1,
      );
      expect(limited.isCeFirst, isTrue);
      expect(limited.visitedNodes, lessThanOrEqualTo(budget));
      if (budget == 0) {
        expect(limited.best, isNull);
        expect(limited.provenOptimal, isFalse);
      }
    }
    final asyncResult = await FormationBondSolver.solveAsync(
      option: option,
      quest: quest,
      formation: formation,
      useStreamingCeFirst: true,
      maxNodes: 10000,
      maxTies: 1,
      maxCandidates: 1,
    );
    expect(asyncResult.provenOptimal, isTrue);
    expect(asyncResult.best?.totalBond, expected.best?.totalBond);
    for (final worker in [false, true]) {
      final updates = await FormationBondSolver.solveProgressively(
        option: option,
        quest: quest,
        formation: formation,
        useStreamingCeFirst: true,
        useWorkerIsolate: worker,
        maxCandidates: 1,
      ).toList();
      expect(updates.last.provenOptimal, isTrue);
      expect(updates.last.best?.totalBond, expected.best?.totalBond);
      expect(updates.any((x) => x.best != null && !x.provenOptimal), isTrue);
      for (final result in updates.where((x) => x.best != null)) {
        final team = result.best!;
        final manual = option.calcResults(quest, team.applyTo(formation, option));
        expect(team.slots.map((x) => x.bond).toList(), manual.take(3).map((x) => x.totalBond).toList());
        expect(team.totalCost, lessThanOrEqualTo(45));
      }
      final cancelled = Completer<void>();
      var received = 0;
      late StreamSubscription<BondSolverResult> subscription;
      subscription =
          FormationBondSolver.solveProgressively(
            option: option,
            quest: quest,
            formation: formation,
            useStreamingCeFirst: true,
            useWorkerIsolate: worker,
          ).listen((value) {
            received++;
            if (value.best != null && !cancelled.isCompleted) {
              unawaited(subscription.cancel().then((_) => cancelled.complete()));
            }
          });
      await cancelled.future.timeout(const Duration(seconds: 10));
      final stopped = received;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(received, stopped);
    }
  });

  test('bounded CE probe preserves sparse materialization and budgets before streaming', () async {
    final quest = db.gameData.getQuestPhase(94137202, 1)!;
    final formation = BattleTeamSetup();
    formation.svts[1].supportType = SupportSvtType.friend;
    formation.svts[2].supportType = SupportSvtType.friend;
    final option = FormationBondOption(enableEvent: false, favoriteSvtOnly: false, favoriteSvtEquipOnly: false)
      ..maxCost = 0
      ..excludedCes = excludeCesAfterBenchmark();
    for (final budget in [0, 1, 400]) {
      final result = await FormationBondSolver.solveAsync(
        option: option,
        quest: quest,
        formation: formation,
        maxNodes: budget,
        maxTies: 1,
        maxCandidates: 1,
      );
      expect(result.isCeFirst, isTrue);
      expect(result.possibleCombinations, isNotNull);
      expect(result.possibleCombinations, lessThanOrEqualTo(20000));
      expect(result.visitedNodes, lessThanOrEqualTo(budget));
      expect(result.provenOptimal, budget == 400);
      if (budget == 0) expect(result.best, isNull);
      if (result.best != null) {
        expect(result.best!.totalCost, 0);
        final manual = option.calcResults(quest, result.best!.applyTo(formation, option));
        expect(result.best!.slots.map((s) => s.bond).toList(), manual.map((s) => s.totalBond).toList());
      }
    }
    option.maxCost = 113;
    final capped = FormationBondSolver.solve(
      option: option,
      quest: quest,
      formation: formation,
      maxNodes: 0,
      maxTies: 1,
      maxCandidates: 1,
    );
    expect(capped.isCeFirst, isTrue);
    expect(capped.possibleCombinations, isNull);
    expect(capped.provenOptimal, isFalse);
    expect(capped.visitedNodes, 0);
  });

  test('large support CE products stream and prove the six-slot team within 400 evaluations', () async {
    final quest = db.gameData.getQuestPhase(94137202, 1)!;
    final formation = BattleTeamSetup();
    formation.svts[2].supportType = SupportSvtType.friend;
    final option = FormationBondOption(enableEvent: false, favoriteSvtOnly: false, favoriteSvtEquipOnly: false)
      ..maxCost = 113
      ..excludedCes = excludeCesAfterBenchmark();
    final result = FormationBondSolver.solve(
      option: option,
      quest: quest,
      formation: formation,
      maxNodes: 400,
      maxTies: 1,
      maxCandidates: 1,
    );
    expect(result.isCeFirst, isTrue);
    expect(result.provenOptimal, isTrue);
    expect(result.possibleCombinations, isNull);
    expect(result.best, isNotNull);
    expect(result.best!.totalCost, lessThanOrEqualTo(113));
    final manual = option.calcResults(quest, result.best!.applyTo(formation, option));
    expect(result.best!.slots.map((slot) => slot.bond).toList(), manual.map((slot) => slot.totalBond).toList());
  });

  test('grand quest reports an invalid fixed class and solves a legal dual-grand formation', () async {
    // Scoring fields from /nice/JP/quest/94149037/1; the offline dataset may
    // contain only the Quest metadata for this Grand training variant.
    final quest =
        db.gameData.getQuestPhase(94149037, 1) ??
        QuestPhase(
          id: 94149037,
          warId: 8403,
          bond: 4748,
          openedAt: 1755057600,
          closedAt: 1893423600,
          individuality: [2038, 2878],
          extraDetail: QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1),
          restrictions: [
            QuestPhaseRestriction(
              restriction: Restriction(
                id: 94148903,
                type: RestrictionType.individuality,
                rangeType: RestrictionRangeType.equal,
                targetVals: [109, 117, 120, 124, 129, 132],
              ),
            ),
          ],
        );
    expect(quest.isUseGrandBoard, isTrue);
    final servant = db.gameData.servantsById[604000]!;
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.svt(servant)..grandSvt = true;
    formation.svts[2] = PlayerSvtData.svt(db.gameData.servantsById[604200]!)
      ..supportType = SupportSvtType.friend
      ..grandSvt = true;
    final option = FormationBondOption(enableEvent: false, favoriteSvtOnly: false, favoriteSvtEquipOnly: false);
    final invalid = isA<BondServantRestrictionError>()
        .having((error) => error.position, 'position', 0)
        .having((error) => error.servantId, 'servantId', 604000);
    expect(
      () => FormationBondSolver.validateFormation(option: option, formation: formation, quest: quest),
      throwsA(invalid),
    );
    var started = false;
    await expectLater(
      FormationBondSolver.solveProgressively(
        option: option,
        quest: quest,
        formation: formation,
        onSearchStarted: () => started = true,
      ),
      emitsError(invalid),
    );
    expect(started, isFalse);

    final legal = db.gameData.servantsById.values
        .where(
          (svt) =>
              svt.collectionNo > 0 &&
              svt.isUserSvt &&
              quest.restrictions
                  .where((entry) => entry.restriction.type == RestrictionType.individuality)
                  .every(
                    (entry) => Restriction.checkSvtIndiv(
                      entry.restriction.rangeType,
                      entry.restriction.targetVals,
                      BondReleaseRules.traits(svt, 4, quest.logicEventId ?? 0, BondReleaseReference.jp),
                    ),
                  ),
        )
        .take(2)
        .toList();
    expect(legal, hasLength(2));
    formation.svts[0] = PlayerSvtData.svt(legal.first)..grandSvt = true;
    option.excludedSvts = db.gameData.servantsById.keys.toSet()..removeAll(legal.map((svt) => svt.id));
    option.excludedCes = db.gameData.craftEssencesById.keys.toSet()..removeAll([9401970, 9403520, 9403990]);
    FormationBondSolver.validateFormation(option: option, formation: formation, quest: quest);
    for (final worker in [false, true]) {
      for (final fast in [false, true]) {
        final results = await FormationBondSolver.solveProgressively(
          option: option,
          quest: quest,
          formation: formation,
          useWorkerIsolate: worker,
          useCeFirst: fast,
        ).toList();
        final result = results.last;
        expect(result.provenOptimal, isTrue);
        expect(result.best, isNotNull);
        expect(result.best!.slots[0].equip3, isNotNull);
        expect(result.best!.slots[2].equip3, isNotNull);
        for (final team in result.candidates) {
          final applied = team.applyTo(formation, option);
          final manual = option.calcResults(quest, applied);
          expect(team.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
          expect(team.totalCost, lessThanOrEqualTo(result.maxCost));
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('event quest with repeated fixed event CEs has a feasible team', () {
    final quest = QuestPhase.fromJson({...db.gameData.quests[94150109]!.toJson(), 'phase': 1, 'bond': 1318});
    final ce = db.gameData.craftEssencesById[9408940]!;
    final formation = BattleTeamSetup();
    for (final p in [0, 1, 3]) {
      formation.svts[p].equip1 = SvtEquipData(ce: ce, limitBreak: true);
    }
    formation.svts[3]
      ..svt = db.gameData.servantsById[2800100]
      ..supportType = SupportSvtType.friend;
    final option = FormationBondOption(
      maxCost: 118,
      maxServants: 6,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      maxBond: 15,
      releaseReference: BondReleaseReference.cn,
      excludedCes: excludeOtherCes({9401970, 9403520, 9403990}),
    );
    final result = FormationBondSolver.solve(option: option, quest: quest, formation: formation);
    expect(result.best, isNotNull, reason: 'Fixed event CEs may occupy both owned positions and support');
    expect(result.provenOptimal, isTrue);
    expect(result.isCeFirst, isTrue);
    for (final team in [result.best!, ...result.candidates]) {
      for (final p in [0, 1, 3]) {
        expect(team.slots[p].equip1!.id, ce.id);
      }
      expect(team.slots[3].isSupport, isTrue);
      expect(team.slots[3].cost, 0);
      expect(team.totalCost, inInclusiveRange(18, 118));
      final applied = team.applyTo(formation, option);
      final manual = option.calcResults(quest, applied);
      expect(team.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
    }
  });

  test('tight COST allows empty free CE slots without removing fixed servants', () {
    final servants = db.gameData.servantsById.values
        .where((svt) => svt.collectionNo > 0 && svt.isUserSvt && svt.cost > 0)
        .take(2)
        .toList();
    final ce = db.gameData.craftEssencesById[9403990]!;
    expect(ce.cost, greaterThan(0));
    final formation = BattleTeamSetup();
    for (var p = 0; p < 2; p++) {
      formation.svts[p] = PlayerSvtData.svt(servants[p])..limitCount = 4;
    }
    final servantCost = formation.totalCost;
    final quest = QuestPhase(bond: 1000);
    for (var copies = 0; copies <= 2; copies++) {
      final option = FormationBondOption(
        maxServants: 2,
        maxCost: servantCost + copies * ce.cost,
        enableEvent: false,
        frontlineBonus: false,
        searchFixedAscensions: false,
        favoriteSvtEquipOnly: false,
        excludedCes: db.gameData.craftEssencesById.keys.toSet()..remove(ce.id),
      );
      final expected = formation.copy();
      for (var p = 0; p < copies; p++) {
        expected.svts[p].equip1 = SvtEquipData(ce: ce, limitBreak: true);
      }
      final score = option.calcResults(quest, expected).take(2).fold<int>(0, (sum, s) => sum + s.totalBond);
      for (final (fast, streaming) in [(false, false), (true, false), (true, true)]) {
        final result = FormationBondSolver.solve(
          option: option,
          quest: quest,
          formation: formation,
          useCeFirst: fast,
          useStreamingCeFirst: streaming,
        );
        expect(result.provenOptimal, isTrue);
        expect(result.best!.slots.map((s) => s.servantId), servants.map((s) => s.id));
        expect(result.best!.slots.where((s) => s.equip1 != null), hasLength(copies));
        expect(result.best!.slots.where((s) => s.equip1 == null), hasLength(2 - copies));
        expect(result.best!.totalCost, option.maxCost);
        expect(result.best!.totalBond, score);
      }
    }
  });

  test('ordinary fixed CE copies are allowed while bond CE identities stay unique on both paths', () {
    final servants = db.gameData.servantsById.values
        .where((svt) => svt.collectionNo > 0 && svt.isUserSvt && svt.cost == 16)
        .take(2)
        .toList();
    for (final ceId in [9408940, 9401970]) {
      final formation = BattleTeamSetup();
      for (final p in [0, 1]) {
        formation.svts[p].equip1 = SvtEquipData(ce: db.gameData.craftEssencesById[ceId]!, limitBreak: true);
      }
      final option = FormationBondOption(
        maxServants: 2,
        maxCost: 118,
        enableEvent: false,
        favoriteSvtOnly: false,
        excludedSvts: db.gameData.servantsById.keys.toSet()..removeAll(servants.map((svt) => svt.id)),
      );
      for (final useCeFirst in [true, false]) {
        BondSolverResult run() => FormationBondSolver.solve(
          option: option,
          quest: QuestPhase(bond: 1000),
          formation: formation,
          useCeFirst: useCeFirst,
        );
        if (ceId == 9401970) {
          expect(run, throwsA(isA<BondFormationException>()));
        } else {
          final result = run();
          expect(result.provenOptimal, isTrue);
          expect(result.best, isNotNull);
          expect(result.best!.totalCost, 50);
          expect(result.best!.slots.map((slot) => slot.equip1!.id), [ceId, ceId]);
        }
      }
    }
  });

  test('ordinary fixed CEs do not shift equip1 and Grand equip3 identity assignments', () {
    final servants = db.gameData.servantsById.values
        .where((svt) => svt.collectionNo > 0 && svt.isUserSvt)
        .take(2)
        .toList();
    final normal = db.gameData.craftEssencesById[9408940]!;
    final bond = db.gameData.craftEssencesById[9401970]!;
    final quest = QuestPhase(bond: 1000, extraDetail: QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1));
    for (final swap in [false, true]) {
      final formation = BattleTeamSetup();
      formation.svts[0] = PlayerSvtData.svt(servants[0])
        ..grandSvt = true
        ..equip1 = SvtEquipData(ce: swap ? bond : normal, limitBreak: true)
        ..equip3 = SvtEquipData(ce: swap ? normal : bond, limitBreak: true);
      formation.svts[1] = PlayerSvtData.svt(servants[1])..equip1 = SvtEquipData(ce: normal, limitBreak: true);
      final option = FormationBondOption(maxServants: 2, maxCost: 118, enableEvent: false);
      final expected = option.calcResults(quest, formation).fold<int>(0, (sum, slot) => sum + slot.totalBond);
      for (final useCeFirst in [true, false]) {
        final result = FormationBondSolver.solve(
          option: option,
          quest: quest,
          formation: formation,
          useCeFirst: useCeFirst,
        );
        expect(result.provenOptimal, isTrue);
        expect(result.best!.totalBond, expected);
        expect(result.best!.slots[0].equip1!.id, swap ? bond.id : normal.id);
        expect(result.best!.slots[0].equip3!.id, swap ? normal.id : bond.id);
        expect(result.best!.slots[1].equip1!.id, normal.id);
      }
    }
  });

  test('position limits include support and ignore all out-of-range sources', () {
    final servants = db.gameData.servantsById.values
        .where((svt) => svt.collectionNo > 0 && svt.isUserSvt)
        .take(6)
        .toList();
    final quest = QuestPhase(bond: 1000);
    final ces = db.gameData.craftEssencesById.values.where((ce) => ce.collectionNo > 0).take(6).toList();
    final source = BattleTeamSetup();
    for (var p = 0; p < 6; p++) {
      source.svts[p] = PlayerSvtData.svt(servants[p])..equip1 = SvtEquipData(ce: ces[p]);
    }
    source.svts[2].supportType = SupportSvtType.friend;
    for (var limit = 1; limit <= 6; limit++) {
      final option = FormationBondOption(
        maxServants: limit,
        enableEvent: false,
        searchFixedAscensions: false,
        maxCost: 999,
      );
      option.svtBonus[5].isBond15 = true;
      final fast = FormationBondSolver.solve(option: option, quest: quest, formation: source, maxCandidates: 5);
      final general = FormationBondSolver.solve(
        option: option,
        quest: quest,
        formation: source,
        useCeFirst: false,
        maxCandidates: 5,
      );
      expect(fast.provenOptimal, isTrue);
      expect(fast.best!.totalBond, general.best!.totalBond);
      expect(fast.best!.totalCost, general.best!.totalCost);
      expect(fast.best!.slots.map((slot) => slot.position), orderedEquals(List.generate(limit, (p) => p)));
      final applied = fast.best!.applyTo(source, option);
      for (final slot in applied.svts.skip(limit)) {
        expect(slot.svt, isNull);
        expect(slot.supportType.isSupport, isFalse);
        expect(slot.equip1.ce, isNull);
        expect(slot.equip3.ce, isNull);
      }
      expect(
        fast.best!.totalBond,
        option.calcResults(quest, applied).fold<int>(0, (sum, slot) => sum + slot.totalBond),
      );
    }
    expect(source.svts[5].svt, isNotNull);
  });

  test('main-isolate progressive search matches sync result and prepares ascension details', () async {
    final servants = [db.gameData.servantsById[100100]!, db.gameData.servantsById[100200]!];
    final quest = QuestPhase(bond: 1000);
    final source = BattleTeamSetup()..svts[0] = (PlayerSvtData.svt(servants.first)..limitCount = 1);
    final option = FormationBondOption(
      maxServants: 2,
      enableEvent: false,
      maxCost: 999,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      maxBond: 0,
      excludedSvts: db.gameData.servantsById.keys.toSet()..removeAll(servants.map((svt) => svt.id)),
      excludedCes: db.gameData.craftEssencesById.keys.toSet(),
    );
    final expected = FormationBondSolver.solve(option: option, quest: quest, formation: source, maxCandidates: 5);
    for (final useCeFirst in [true, false]) {
      var started = false;
      final results = await FormationBondSolver.solveProgressively(
        option: option,
        quest: quest,
        formation: source,
        onSearchStarted: () => started = true,
        useWorkerIsolate: false,
        useCeFirst: useCeFirst,
        maxCandidates: 5,
      ).toList();
      expect(started, isTrue);
      expect(results.last.best!.totalBond, expected.best!.totalBond);
      expect(results.last.provenOptimal, isTrue);
      final team = results.last.best!.previewTeam;
      expect(team.slots.map((slot) => slot.limitCount), [1, 4]);
      expect(team.slots.map((slot) => slot.bond), results.last.best!.slots.map((slot) => slot.bond));
      expect(team.totalCost, results.last.best!.totalCost);
      for (final slot in team.slots.where((slot) => slot.servantId != null)) {
        final cached = team.cachedAscensionRequirement(slot.position)!;
        final direct = FormationBondSolver.ascensionRequirement(
          team: team,
          target: slot,
          option: option,
          quest: quest,
          formation: source,
        );
        expect(cached.allowed, direct.allowed);
      }
    }
  });

  test('cancelling progressive preparation emits no later results', () async {
    var received = 0;
    var started = false;
    final search = FormationBondSolver.solveProgressively(
      option: FormationBondOption(
        enableEvent: false,
        favoriteSvtOnly: false,
        maxBond: 0,
        excludedCes: excludeOtherCes({}),
      ),
      quest: QuestPhase(bond: 1000),
      formation: BattleTeamSetup(),
      onSearchStarted: () => started = true,
      useWorkerIsolate: false,
    ).listen((_) => received++);
    await search.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(received, 0);
    expect(started, isFalse);
  });

  test('candidate previews retain teams and publish complete details under a controlled clock', () {
    final servant = db.gameData.servantsById.values.firstWhere((svt) => svt.collectionNo > 0 && svt.isUserSvt);
    final source = BattleTeamSetup()..svts[0] = PlayerSvtData.svt(servant);
    final option = FormationBondOption(
      enableEvent: false,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      maxBond: 0,
      excludedCes: excludeCesAfterBenchmark(),
    );
    final quest = QuestPhase(bond: 1000);
    for (final fast in [false, true]) {
      fakeAsync((clock) {
        var firstCount = 0, previousCount = 0;
        var done = false;
        Object? error;
        BondSolverResult? preview;
        // The publisher is shared with the worker path, covered by the
        // first-witness/proof test. Advance its periodic timer explicitly here.
        final subscription =
            FormationBondSolver.solveProgressively(
              option: option,
              quest: quest,
              formation: source,
              useWorkerIsolate: false,
              useCeFirst: fast,
              maxCandidates: 25,
              candidatePreviewInterval: const Duration(milliseconds: 1),
            ).listen(
              (result) {
                if (firstCount == 0 && result.best != null) firstCount = result.candidates.length;
                expect(result.candidates.length, greaterThanOrEqualTo(previousCount));
                previousCount = result.candidates.length;
                if (!result.provenOptimal && result.candidates.length > 11) preview ??= result;
              },
              onError: (Object e) => error = e,
              onDone: () => done = true,
            );
        for (var step = 0; step < 10000 && preview == null && error == null && !done; step++) {
          clock.elapse(const Duration(milliseconds: 1));
        }
        subscription.cancel();
        clock.flushMicrotasks();
        expect(error, isNull);
        expect(preview, isNotNull);
        expect(firstCount, 1);
        final result = preview!;
        expect(result.candidates.length, lessThanOrEqualTo(21));
        expect(result.candidates.first.totalBond, result.best!.totalBond);
        for (final team in result.candidates) {
          final previewTeam = team.previewTeam;
          final manual = option.calcResults(quest, previewTeam.applyTo(source, option));
          expect(team.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
          for (final slot in previewTeam.slots) {
            expect(previewTeam.cachedAscensionRequirement(slot.position), isNotNull);
          }
        }
      });
    }
  });

  test('first witness and proof publish without waiting for candidate expansion', () async {
    final servants = db.gameData.servantsById.values
        .where((svt) => svt.collectionNo > 0 && svt.isUserSvt && svt.cost == 16)
        .take(3)
        .toList();
    expect(servants, hasLength(3));
    final option = FormationBondOption(
      maxServants: 1,
      enableEvent: false,
      maxCost: 999,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      maxBond: 0,
      excludedSvts: db.gameData.servantsById.keys.toSet()..removeAll(servants.map((svt) => svt.id)),
      excludedCes: db.gameData.craftEssencesById.keys.toSet(),
    );
    for (final useWorkerIsolate in [false, true]) {
      for (final useCeFirst in [true, false]) {
        final results = await FormationBondSolver.solveProgressively(
          option: option,
          quest: QuestPhase(bond: 1000),
          formation: BattleTeamSetup(),
          useWorkerIsolate: useWorkerIsolate,
          useCeFirst: useCeFirst,
          maxCandidates: 5,
        ).toList();
        final unproven = results.where((result) => !result.provenOptimal && result.best != null).toList();
        expect(unproven, isNotEmpty);
        if (useCeFirst) {
          expect(unproven.first.isCeFirst, isTrue);
          expect(unproven.first.possibleCombinations, isNull);
          expect(results.last.visitedNodes, lessThanOrEqualTo(results.last.possibleCombinations!));
        }
        expect(unproven.first.candidates, hasLength(1));
        for (final result in unproven) {
          expect(result.best!.previewTeam.cachedAscensionRequirement(0), isNotNull);
        }
        expect(results.last.provenOptimal, isTrue);
        expect(results.firstWhere((result) => result.provenOptimal).candidates, hasLength(1));
        expect(results.last.candidates.length, greaterThan(1));
      }
    }
  });

  test('quest individuality restrictions filter free servants and reject invalid fixed servants', () {
    final servants = db.gameData.servantsById.values.where((svt) => svt.collectionNo > 0 && svt.isUserSvt).toList();
    final saberTrait = Trait.classSaber.value;
    final sabers = servants.where((svt) => svt.traits.contains(saberTrait)).take(6).toList();
    final others = servants
        .where(
          (svt) =>
              !svt.traits.contains(saberTrait) &&
              svt.ascensionAdd.individuality2.all.values.every((traits) => !traits.contains(saberTrait)) &&
              svt.traitAdd.every((add) => !add.trait.contains(saberTrait)),
        )
        .take(6)
        .toList();
    expect(sabers, hasLength(6));
    expect(others, hasLength(6));
    final ces = db.gameData.craftEssencesById.values
        .where((ce) => ce.collectionNo > 0 && !ce.isRegionSpecific)
        .take(6)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 5; i++) {
      formation.svts[i] = PlayerSvtData.svt(sabers[i])..equip1 = SvtEquipData(ce: ces[i]);
    }
    formation.svts[5].equip1 = SvtEquipData(ce: ces[5]);
    final option = _withFilters(
      FormationBondOption(enableEvent: false),
      maxCost: 999,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      releaseReference: BondReleaseReference.jp,
      maxBond: 0,
      excludedSvts: servants.map((svt) => svt.id).toSet()..removeAll([sabers[5].id, others[5].id]),
    );

    QuestPhase restricted(RestrictionRangeType rangeType) => QuestPhase(
      bond: 1000,
      restrictions: [
        QuestPhaseRestriction(
          restriction: Restriction(
            id: 1,
            type: RestrictionType.individuality,
            rangeType: rangeType,
            targetVals: [saberTrait],
          ),
        ),
      ],
    );

    BondSolverResult solve(QuestPhase quest, BattleTeamSetup team) =>
        FormationBondSolver.solve(option: option, quest: quest, formation: team);

    final saberOnly = solve(restricted(RestrictionRangeType.equal), formation);
    expect(saberOnly.provenOptimal, isTrue);
    expect(saberOnly.best!.slots[5].servantId, sabers[5].id);
    expect(saberOnly.ties.every((team) => team.slots[5].servantId == sabers[5].id), isTrue);

    final noSaber = restricted(RestrictionRangeType.notEqual);
    expect(() => solve(noSaber, formation), throwsStateError);
    final validFormation = formation.copy();
    for (var i = 0; i < 5; i++) {
      validFormation.svts[i] = PlayerSvtData.svt(others[i])..equip1 = SvtEquipData(ce: ces[i]);
    }
    final inverted = solve(noSaber, validFormation);
    expect(inverted.provenOptimal, isTrue);
    expect(inverted.best!.slots[5].servantId, others[5].id);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('fully pinned own formation matches the manual calculation', () async {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final ces = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific)
        .take(6)
        .toList();
    expect(servants.length, 6);
    expect(ces.length, 6);
    final formation = BattleTeamSetup();
    for (var i = 0; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])
        ..limitCount = i % 5
        ..equip1 = SvtEquipData(ce: ces[i], limitBreak: i.isEven);
    }
    final option = FormationBondOption(enableEvent: false, teapotTimes: 1);
    final quest = QuestPhase(bond: 1000);
    final expected = option.calcResults(quest, formation);
    final result = FormationBondSolver.solve(
      option: _withFilters(
        option,
        maxCost: 999,
        favoriteSvtOnly: false,
        favoriteSvtEquipOnly: false,
        releaseReference: BondReleaseReference.jp,
        maxBond: 0,
      ),
      quest: quest,
      formation: formation,
    );
    expect(result.provenOptimal, isTrue);
    expect(result.best, isNotNull);
    expect(result.best!.totalBond, expected.fold<int>(0, (v, slot) => v + slot.totalBond));
    expect([for (final slot in result.best!.slots) slot.bond], [for (final slot in expected) slot.totalBond]);
    expect([for (final slot in result.best!.slots) slot.servantId], [for (final s in servants) s.id]);
    final background = await FormationBondSolver.solveAsync(
      option: _withFilters(
        option,
        maxCost: 999,
        favoriteSvtOnly: false,
        favoriteSvtEquipOnly: false,
        releaseReference: BondReleaseReference.jp,
        maxBond: 0,
      ),
      quest: quest,
      formation: formation,
    );
    expect(background.provenOptimal, isTrue);
    expect(background.best!.totalBond, result.best!.totalBond);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('frontline support placeholder applies a flat follower CE', () {
    final ce = db.gameData.craftEssencesById[9403520];
    expect(ce, isNotNull);
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final fillerCes = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific && c.id != ce!.id)
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.base()
      ..supportType = SupportSvtType.friend
      ..equip1 = SvtEquipData(ce: ce, limitBreak: true);
    for (var i = 1; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i - 1])..equip1 = SvtEquipData(ce: fillerCes[i - 1]);
    }
    final option = FormationBondOption(enableEvent: false);
    final quest = QuestPhase(bond: 1000);
    final result = FormationBondSolver.solve(
      option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
      quest: quest,
      formation: formation,
    );
    expect(result.provenOptimal, isTrue);
    expect(result.best!.slots[0].isSupport, isTrue);
    expect(result.best!.slots[0].servantId, isNull);
    expect(result.best!.slots[0].equip1!.id, ce!.id);

    final virtualManual = option.calcResults(quest, formation);
    expect(result.best!.totalBond, virtualManual.fold<int>(0, (v, slot) => v + slot.totalBond));
    final applied = result.best!.applyTo(formation, option);
    expect(applied.svts[0].svt, isNull);
    final reappliedScore = option.calcResults(quest, applied);
    expect(result.best!.totalBond, reappliedScore.fold<int>(0, (v, slot) => v + slot.totalBond));

    // This follower CE has no wearer trait condition, so a real support in the
    // manual page gives the same effect as the solver's no-trait placeholder.
    final manualFormation = formation.copy();
    manualFormation.svts[0] = PlayerSvtData.svt(servants.last)
      ..supportType = SupportSvtType.friend
      ..equip1 = SvtEquipData(ce: ce, limitBreak: true);
    final manual = option.calcResults(quest, manualFormation);
    expect(result.best!.totalBond, manual.fold<int>(0, (v, slot) => v + slot.totalBond));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('Heroic Spirit Portrait data correction gives every owned servant +50', () {
    final portrait = db.gameData.craftEssencesById[9401060];
    expect(portrait, isNotNull);
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final fillers = db.gameData.craftEssencesById.values
        .where(
          (ce) =>
              ce.collectionNo > 0 &&
              ce.id != portrait!.id &&
              !ce
                  .getActivatedSkills(true)
                  .values
                  .expand((skills) => skills)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])..equip1 = SvtEquipData(ce: i == 0 ? portrait : fillers[i - 1]);
    }
    final option = FormationBondOption(enableEvent: false, frontlineBonus: false);
    final quest = QuestPhase(bond: 1000);
    final manual = option.calcResults(quest, formation);
    expect([for (final slot in manual) slot.totalBond], List<int>.filled(6, 1050));
    final solved = FormationBondSolver.solve(
      option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
      quest: quest,
      formation: formation,
    );
    expect(solved.provenOptimal, isTrue);
    expect([for (final slot in solved.best!.slots) slot.bond], List<int>.filled(6, 1050));

    final supportFormation = formation.copy();
    supportFormation.svts[0] = PlayerSvtData.base()
      ..supportType = SupportSvtType.friend
      ..equip1 = SvtEquipData(ce: portrait);
    final supportManual = option.calcResults(quest, supportFormation);
    expect([for (final slot in supportManual) slot.totalBond], [0, 1050, 1050, 1050, 1050, 1050]);
    final supportSolved = FormationBondSolver.solve(
      option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
      quest: quest,
      formation: supportFormation,
    );
    expect(supportSolved.provenOptimal, isTrue);
    expect([for (final slot in supportSolved.best!.slots) slot.bond], [0, 1050, 1050, 1050, 1050, 1050]);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('pinned Grand Board equip3 matches the manual calculation', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final ce3 = db.gameData.craftEssencesById[9401970];
    expect(ce3, isNotNull);
    final fillerCes = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific && c.id != ce3!.id)
        .take(6)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])..equip1 = SvtEquipData(ce: fillerCes[i]);
    }
    formation.svts[0]
      ..grandSvt = true
      ..equip3 = SvtEquipData(ce: ce3, limitBreak: true);
    final option = FormationBondOption(enableEvent: false);
    final extra = QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1);
    final quest = QuestPhase(bond: 1000, extraDetail: extra);
    final result = FormationBondSolver.solve(
      option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
      quest: quest,
      formation: formation,
    );
    expect(result.provenOptimal, isTrue);
    expect(result.best!.slots[0].equip3!.id, ce3!.id);
    final manual = option.calcResults(quest, formation);
    expect(result.best!.totalBond, manual.fold<int>(0, (v, slot) => v + slot.totalBond));
    expect([for (final slot in result.best!.slots) slot.bond], [for (final slot in manual) slot.totalBond]);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('pinned support Grand Board equip3 uses the virtual support wearer', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(5).toList();
    final supportCe1 = db.gameData.craftEssencesById[9403520]!;
    final supportCe3 = db.gameData.craftEssencesById[9401970]!;
    final fillers = db.gameData.craftEssencesById.values
        .where(
          (ce) =>
              ce.collectionNo > 0 &&
              ce.id != supportCe1.id &&
              ce.id != supportCe3.id &&
              !ce
                  .getActivatedSkills(true)
                  .values
                  .expand((v) => v)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.base()
      ..supportType = SupportSvtType.friend
      ..grandSvt = true
      ..equip1 = SvtEquipData(ce: supportCe1, limitBreak: true)
      ..equip3 = SvtEquipData(ce: supportCe3, limitBreak: true);
    for (var i = 1; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i - 1])..equip1 = SvtEquipData(ce: fillers[i - 1]);
    }
    final extra = QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1);
    final quest = QuestPhase(bond: 1000, extraDetail: extra);
    final option = FormationBondOption(enableEvent: false);
    final manual = option.calcResults(quest, formation);
    final solved = FormationBondSolver.solve(
      option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
      quest: quest,
      formation: formation,
    );
    expect(solved.provenOptimal, isTrue);
    expect(solved.best!.slots.first.servantId, isNull);
    expect(solved.best!.slots.first.equip3!.id, supportCe3.id);
    expect([for (final slot in solved.best!.slots) slot.bond], [for (final slot in manual) slot.totalBond]);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a pinned CE remains fixed while its servant is searched', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(5).toList();
    final pinnedCe = db.gameData.craftEssencesById[9401970];
    expect(pinnedCe, isNotNull);
    final fillerCes = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific && c.id != pinnedCe!.id)
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 5; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])..equip1 = SvtEquipData(ce: fillerCes[i]);
    }
    formation.svts[5].equip1 = SvtEquipData(ce: pinnedCe, limitBreak: true);
    final option = FormationBondOption(enableEvent: false);
    const maxCandidates = 30;
    final quest = QuestPhase(bond: 1000);
    final result = FormationBondSolver.solve(
      option: _withFilters(
        option,
        maxCost: 999,
        favoriteSvtOnly: false,
        favoriteSvtEquipOnly: false,
        releaseReference: BondReleaseReference.jp,
        maxBond: 0,
      ),
      quest: quest,
      formation: formation,
      maxNodes: 100000,
      maxCandidates: maxCandidates,
    );
    expect(result.best, isNotNull);
    expect(result.provenOptimal, isTrue);
    expect(result.candidates.length, greaterThan(20));
    expect(result.candidates.length, lessThanOrEqualTo(maxCandidates));
    for (final candidate in [result.candidates.first, result.candidates[15], result.candidates.last]) {
      final candidateOption = FormationBondOption.fromJson(option.toJson());
      final candidateFormation = candidate.applyTo(formation, candidateOption);
      final checked = candidateOption.calcResults(quest, candidateFormation);
      expect(candidate.totalBond, checked.fold<int>(0, (sum, slot) => sum + slot.totalBond));
    }
    final chosen = result.best!.slots[5];
    expect(chosen.equip1!.id, pinnedCe!.id);
    expect(chosen.servantId, isNotNull);
    formation.svts[5] = PlayerSvtData.svt(db.gameData.servantsById[chosen.servantId]!)
      ..limitCount = chosen.limitCount!
      ..equip1 = SvtEquipData(ce: pinnedCe, limitBreak: true);
    final manual = option.calcResults(quest, formation);
    expect(result.best!.totalBond, manual.fold<int>(0, (v, slot) => v + slot.totalBond));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('bond flags on a free servant position do not affect the solve', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(5).toList();
    final ces = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific)
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 5; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])..equip1 = SvtEquipData(ce: ces[i]);
    }
    final option = FormationBondOption(enableEvent: false, excludedCes: excludeOtherCes({9401970, 9403990}));
    final extra = QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1);
    final quest = QuestPhase(bond: 1000, extraDetail: extra);
    _withFilters(
      option,
      maxCost: 999,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      releaseReference: BondReleaseReference.jp,
      maxBond: 0,
    );
    final baseline = FormationBondSolver.solve(option: option, quest: quest, formation: formation, maxNodes: 100000);
    option.svtBonus[5]
      ..isBond15 = true
      ..isBondReachLimit = true;
    formation.svts[5]
      ..grandSvt = true
      ..equip3 = SvtEquipData(ce: db.gameData.craftEssencesById[9401970], limitBreak: true);
    final flagged = FormationBondSolver.solve(option: option, quest: quest, formation: formation, maxNodes: 100000);
    expect(baseline.provenOptimal, isTrue);
    expect(flagged.provenOptimal, isTrue);
    expect(flagged.best!.totalBond, baseline.best!.totalBond);
    expect(flagged.best!.slots[5].bond, baseline.best!.slots[5].bond);
    expect(flagged.best!.slots[5].equip3, isNull);
    final applied = flagged.best!.applyTo(formation, option);
    expect(option.svtBonus[5].isBond15, isFalse);
    expect(option.svtBonus[5].isBondReachLimit, isFalse);
    final manual = option.calcResults(quest, applied);
    expect(flagged.best!.totalBond, manual.fold<int>(0, (v, slot) => v + slot.totalBond));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('fixed teams agree with manual scoring across real quest phases', () {
    final quests = [
      ...db.gameData.questPhases.values.where((q) => q.bond > 0 && q.logicEventId != null).take(5),
      ...db.gameData.questPhases.values.where((q) => q.bond > 0 && q.logicEventId == null).take(5),
    ];
    expect(quests, isNotEmpty);
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 1 && s.isUserSvt).take(6).toList();
    final identities = <int>{};
    final ces = db.gameData.craftEssencesById.values
        .where(
          (c) =>
              c.collectionNo > 0 &&
              c
                  .getActivatedSkills(true)
                  .values
                  .expand((v) => v)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .where((ce) => !BondCeIdentity.requiresUniqueOwnedIdentity(ce) || identities.add(BondCeIdentity.of(ce.id)))
        .take(6)
        .toList();
    expect(ces.length, 6);
    for (final quest in quests) {
      final formation = BattleTeamSetup();
      for (var i = 0; i < 6; i++) {
        formation.svts[i] = PlayerSvtData.svt(servants[i])
          ..limitCount = i % 5
          ..equip1 = SvtEquipData(ce: ces[i], limitBreak: true);
      }
      final option = FormationBondOption(enableEvent: true);
      option.svtBonus[0].isBond15 = true;
      option.svtBonus[1].isBondReachLimit = true;
      option.svtBonus[2]
        ..addRate = 123
        ..addValue = 17;
      final manual = option.calcResults(quest, formation);
      final result = FormationBondSolver.solve(
        option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
        quest: quest,
        formation: formation,
      );
      expect(result.provenOptimal, isTrue, reason: 'quest ${quest.id}/${quest.phase}');
      expect(
        [for (final slot in result.best!.slots) slot.bond],
        [for (final slot in manual) slot.totalBond],
        reason: 'quest ${quest.id}/${quest.phase}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('conditioned CE effects agree with manual scoring', () {
    final quest = db.gameData.questPhases.values.firstWhere((q) => q.bond > 0);
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final fillerCes = db.gameData.craftEssencesById.values
        .where(
          (ce) =>
              ce.collectionNo > 0 &&
              !ce
                  .getActivatedSkills(true)
                  .values
                  .expand((v) => v)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .take(5)
        .toList();
    final ces = db.gameData.craftEssencesById.values
        .where((ce) {
          if (ce.collectionNo <= 0) return false;
          return ce.getActivatedSkills(true).values.expand((v) => v).any((skill) {
            return skill.functions.any((func) {
              return func.funcType == FuncType.servantFriendshipUp &&
                  (skill.actIndividuality.isNotEmpty ||
                      func.getOverwriteTvalsList().isNotEmpty ||
                      func.functvals.isNotEmpty ||
                      (func.svals.firstOrNull?.Individuality ?? 0) != 0);
            });
          });
        })
        .take(30)
        .toList();
    expect(ces.length, greaterThanOrEqualTo(10));
    final option = FormationBondOption(enableEvent: false);
    for (final ce in ces) {
      final formation = BattleTeamSetup();
      for (var i = 0; i < 6; i++) {
        formation.svts[i] = PlayerSvtData.svt(servants[i])
          ..limitCount = i % 5
          ..equip1 = i == 0 ? SvtEquipData() : SvtEquipData(ce: fillerCes[i - 1]);
      }
      formation.svts[0].equip1 = SvtEquipData(ce: ce, limitBreak: true);
      final manual = option.calcResults(quest, formation);
      final solved = FormationBondSolver.solve(
        option: _withFilters(option, maxCost: 999, releaseReference: BondReleaseReference.jp),
        quest: quest,
        formation: formation,
      );
      expect(solved.provenOptimal, isTrue, reason: 'CE ${ce.id}');
      expect(
        [for (final slot in solved.best!.slots) slot.bond],
        [for (final slot in manual) slot.totalBond],
        reason: 'CE ${ce.id}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('CE dominance pruning preserves an exact one-free optimum', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(5).toList();
    final ces = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific)
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 5; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])..equip1 = SvtEquipData(ce: ces[i]);
    }
    final option = FormationBondOption(enableEvent: false, excludedCes: excludeOtherCes(dominanceCes));
    final quest = QuestPhase(bond: 1000);
    _withFilters(
      option,
      maxCost: 999,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      releaseReference: BondReleaseReference.jp,
      maxBond: 0,
    );
    final baseline = FormationBondSolver.solve(
      option: option,
      quest: quest,
      formation: formation,
      pruneDominatedCes: false,
    );
    final pruned = FormationBondSolver.solve(option: option, quest: quest, formation: formation);
    expect(baseline.provenOptimal, isTrue);
    expect(pruned.provenOptimal, isTrue);
    expect(pruned.best!.totalBond, baseline.best!.totalBond);
    expect(pruned.ownedCeClassCount, lessThan(baseline.ownedCeClassCount));
    expect(pruned.itemCount, lessThan(baseline.itemCount));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('CE dominance pruning preserves two slots on one fixed Grand servant', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final ces = db.gameData.craftEssencesById.values
        .where((c) => c.collectionNo > 0 && !c.isRegionSpecific)
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i]);
      if (i > 0) formation.svts[i].equip1 = SvtEquipData(ce: ces[i - 1]);
    }
    formation.svts[0].grandSvt = true;
    final extra = QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1);
    final quest = QuestPhase(bond: 1000, extraDetail: extra);
    final option = FormationBondOption(enableEvent: false, excludedCes: excludeOtherCes(dominanceCes));
    _withFilters(
      option,
      maxCost: 999,
      favoriteSvtOnly: false,
      favoriteSvtEquipOnly: false,
      releaseReference: BondReleaseReference.jp,
      maxBond: 0,
    );
    final baseline = FormationBondSolver.solve(
      option: option,
      quest: quest,
      formation: formation,
      pruneDominatedCes: false,
    );
    final pruned = FormationBondSolver.solve(option: option, quest: quest, formation: formation);
    expect(baseline.provenOptimal, isTrue);
    expect(pruned.provenOptimal, isTrue);
    expect(pruned.best!.totalBond, baseline.best!.totalBond);
    expect(pruned.ownedCeClassCount, lessThan(baseline.ownedCeClassCount));
    final applied = pruned.best!.applyTo(formation, option);
    final manual = option.calcResults(quest, applied);
    expect(pruned.best!.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('five free positions have a proven maximum and manual-valid team', () {
    final first = db.gameData.servantsById.values.firstWhere((s) => s.collectionNo > 0 && s.isUserSvt);
    final formation = BattleTeamSetup()..svts[0] = PlayerSvtData.svt(first);
    final option = FormationBondOption(enableEvent: false);
    final quest = QuestPhase(bond: 1000);
    final result = FormationBondSolver.solve(
      option: _withFilters(
        option,
        favoriteSvtOnly: false,
        favoriteSvtEquipOnly: false,
        releaseReference: BondReleaseReference.jp,
        maxBond: 0,
      ),
      quest: quest,
      formation: formation,
    );
    print(
      'five-free solver: ${result.elapsedMilliseconds}ms, ${result.visitedNodes} search steps, '
      'best=${result.best?.totalBond}, proven=${result.provenOptimal}, items=${result.itemCount}, '
      'CE classes=${result.ownedCeClassCount}, placement invariant=${result.placementInvariantCeClassCount}, '
      'candidates=${result.candidates.length}',
    );
    expect(result.best, isNotNull);
    expect(result.provenOptimal, isTrue);
    expect(result.ownedCeClassCount, result.placementInvariantCeClassCount);
    final applied = result.best!.applyTo(formation, option);
    final manual = option.calcResults(quest, applied);
    expect(result.best!.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
    expect(result.best!.totalCost, lessThanOrEqualTo(result.maxCost));
    expect(result.ties, isNotEmpty);
    expect(result.ties.length, lessThanOrEqualTo(20));
    expect(result.candidates, isNotEmpty);
    expect(result.candidates.length, lessThanOrEqualTo(FormationBondSolver.defaultMaxCandidates));
    for (var i = 1; i < result.candidates.length; i++) {
      expect(result.candidates[i].totalBond, lessThanOrEqualTo(result.candidates[i - 1].totalBond));
      if (result.candidates[i].totalBond == result.candidates[i - 1].totalBond) {
        expect(result.candidates[i].totalCost, lessThanOrEqualTo(result.candidates[i - 1].totalCost));
      }
    }
    for (final candidate in result.candidates) {
      expect(candidate.totalCost, lessThanOrEqualTo(result.maxCost));
      final ownedServants = <int>[
        for (final s in candidate.slots)
          if (!s.isSupport) ?s.servantId,
      ];
      expect(ownedServants.toSet().length, ownedServants.length);
      final ownedCes = <int>[
        for (final s in candidate.slots)
          if (!s.isSupport) ...[?s.equip1?.id, ?s.equip3?.id],
      ];
      final restricted = ownedCes
          .where((id) => BondCeIdentity.requiresUniqueOwnedIdentity(db.gameData.craftEssencesById[id]!))
          .map(BondCeIdentity.of)
          .toList();
      expect(restricted.toSet().length, restricted.length);
    }
    final signatures = <String>{};
    for (final team in result.ties) {
      expect(team.totalBond, result.best!.totalBond);
      expect(team.totalCost, lessThanOrEqualTo(result.maxCost));
      final ids = <int>[
        for (final slot in team.slots)
          if (!slot.isSupport) ?slot.servantId,
      ];
      expect(ids.toSet().length, ids.length);
      final ceIds = <int>[
        for (final slot in team.slots)
          if (!slot.isSupport) ...[?slot.equip1?.id, ?slot.equip3?.id],
      ];
      final restricted = ceIds
          .where((id) => BondCeIdentity.requiresUniqueOwnedIdentity(db.gameData.craftEssencesById[id]!))
          .map(BondCeIdentity.of)
          .toList();
      expect(restricted.toSet().length, restricted.length);
      expect(
        signatures.add(
          team.slots
              .map((slot) => '${slot.servantId}:${slot.limitCount}:${slot.equip1?.id}:${slot.equip3?.id}')
              .join('|'),
        ),
        isTrue,
      );
      final candidateOption = FormationBondOption.fromJson(option.toJson());
      final candidate = team.applyTo(formation, candidateOption);
      final checked = candidateOption.calcResults(quest, candidate);
      expect(checked.fold<int>(0, (sum, slot) => sum + slot.totalBond), team.totalBond);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('CE-first search agrees with the exhaustive general search on small real-data pools', () {
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(14).toList();
    final allCes = db.gameData.craftEssencesById.values.toList();
    final identities = <int>{};
    final bondCes = allCes
        .where(
          (ce) =>
              ce.collectionNo > 0 &&
              ce
                  .getActivatedSkills(true)
                  .values
                  .expand((skills) => skills)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .where((ce) => identities.add(BondCeIdentity.of(ce.id)))
        .take(7)
        .toList();
    final fillers = allCes
        .where(
          (ce) =>
              ce.collectionNo > 0 &&
              !ce
                  .getActivatedSkills(true)
                  .values
                  .expand((skills) => skills)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .take(4)
        .toList();
    expect(servants.length, 14);
    expect(bondCes.length, 7);
    expect(fillers.length, 4);
    final availableSvts = servants.skip(4).map((s) => s.id).toSet();
    final availableCes = {
      ...bondCes.map((ce) => ce.id),
      for (final family in BondCeIdentity.families)
        if (family.any((id) => bondCes.any((ce) => ce.id == id))) ...family,
    };
    final excludedSvts = db.gameData.servantsById.keys.toSet().difference(availableSvts);
    final excludedCes = db.gameData.craftEssencesById.keys.toSet().difference(availableCes);
    for (var trial = 0; trial < 12; trial++) {
      final formation = BattleTeamSetup();
      for (var i = 0; i < 4; i++) {
        formation.svts[i] = PlayerSvtData.svt(servants[i])..equip1 = SvtEquipData(ce: fillers[i]);
      }
      final option = FormationBondOption(
        enableEvent: false,
        frontlineBonus: trial.isEven,
        maxCost: trial == 0
            ? 100000
            : trial < 4
            ? 999
            : trial < 8
            ? 65
            : 45,
        favoriteSvtOnly: false,
        favoriteSvtEquipOnly: false,
        releaseReference: BondReleaseReference.jp,
        maxBond: 0,
        excludedSvts: Set.of(excludedSvts),
        excludedCes: Set.of(excludedCes),
      );
      QuestPhase quest = QuestPhase(bond: 1000);
      if (trial % 4 == 1) {
        formation.svts[4].equip1 = SvtEquipData(ce: bondCes.first, limitBreak: true);
      } else if (trial % 4 == 2) {
        formation.svts[0]
          ..grandSvt = true
          ..equip3 = SvtEquipData();
        final extra = QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1);
        quest = QuestPhase(bond: 1000, extraDetail: extra);
      } else if (trial % 4 == 3) {
        formation.svts[0] = PlayerSvtData.base()..supportType = SupportSvtType.friend;
      }
      if (trial == 2 || trial == 3) option.svtBonus[4].addRate = ConstData.constants.maxFriendShipUpRatio - 1;
      if (trial == 5 || trial == 6) option.svtBonus[5].addValue = -2000;
      final fast = FormationBondSolver.solve(option: option, quest: quest, formation: formation);
      final exhaustive = FormationBondSolver.solve(
        option: option,
        quest: quest,
        formation: formation,
        useCeFirst: false,
      );
      expect(fast.provenOptimal, isTrue, reason: 'trial $trial fast');
      expect(exhaustive.provenOptimal, isTrue, reason: 'trial $trial exhaustive');
      expect(fast.best?.totalBond, exhaustive.best?.totalBond, reason: 'trial $trial');
      final streamed = FormationBondSolver.solve(
        option: option,
        quest: quest,
        formation: formation,
        useStreamingCeFirst: true,
      );
      expect(streamed.provenOptimal, isTrue, reason: 'trial $trial streamed');
      expect(streamed.best?.totalBond, exhaustive.best?.totalBond, reason: 'trial $trial streamed');
      if (streamed.best != null) {
        final manual = option.calcResults(quest, streamed.best!.applyTo(formation, option));
        expect(streamed.best!.totalBond, manual.fold<int>(0, (sum, s) => sum + s.totalBond));
      }
      for (final team in exhaustive.ties.take(5)) {
        expect(team.totalBond, exhaustive.best!.totalBond, reason: 'trial $trial alternative');
        final candidateOption = FormationBondOption.fromJson(option.toJson());
        final candidate = team.applyTo(formation, candidateOption);
        final checked = candidateOption.calcResults(quest, candidate);
        expect(checked.fold<int>(0, (sum, slot) => sum + slot.totalBond), team.totalBond);
      }
      if (fast.best != null) {
        final applied = fast.best!.applyTo(formation, option);
        final manual = option.calcResults(quest, applied);
        expect(fast.best!.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
        expect(
          fast.best!.slots.where((slot) => slot.servantId != null).map((slot) => slot.servantId).toSet().length,
          fast.best!.slots.where((slot) => slot.servantId != null).length,
        );
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('progressive search emits a feasible candidate and a proven result', () async {
    final first = db.gameData.servantsById.values.firstWhere((s) => s.collectionNo > 0 && s.isUserSvt);
    final formation = BattleTeamSetup()..svts[0] = PlayerSvtData.svt(first);
    final option = FormationBondOption(enableEvent: false);
    final quest = QuestPhase(bond: 1000);
    var started = false;
    final updates =
        await FormationBondSolver.solveProgressively(
          option: _withFilters(
            option,
            favoriteSvtOnly: false,
            favoriteSvtEquipOnly: false,
            releaseReference: BondReleaseReference.jp,
            maxBond: 0,
          ),
          quest: quest,
          formation: formation,
          onSearchStarted: () => started = true,
        ).map((result) {
          expect(started, isTrue);
          return result;
        }).toList();
    expect(updates, isNotEmpty);
    final candidate = updates.firstWhere((update) => update.best != null);
    expect(candidate.provenOptimal, isFalse);
    expect(updates.last.provenOptimal, isTrue);
    expect(updates.last.best!.totalBond, greaterThanOrEqualTo(candidate.best!.totalBond));
    final applied = updates.last.best!.applyTo(formation, option);
    final manual = option.calcResults(quest, applied);
    expect(updates.last.best!.totalBond, manual.fold<int>(0, (sum, slot) => sum + slot.totalBond));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a fixed event CE keeps its wearer-only bond effect', () {
    final quest = QuestPhase(warId: 8385, bond: 1000);
    expect(quest.logicEventId, 80432);
    final eventCe = db.gameData.craftEssencesById[9407110]!;
    final servants = db.gameData.servantsById.values.where((s) => s.collectionNo > 0 && s.isUserSvt).take(6).toList();
    final fillers = db.gameData.craftEssencesById.values
        .where(
          (ce) =>
              ce.collectionNo > 0 &&
              ce.id != eventCe.id &&
              !ce
                  .getActivatedSkills(true)
                  .values
                  .expand((v) => v)
                  .any((skill) => skill.functions.any((func) => func.funcType == FuncType.servantFriendshipUp)),
        )
        .take(5)
        .toList();
    final formation = BattleTeamSetup();
    for (var i = 0; i < 6; i++) {
      formation.svts[i] = PlayerSvtData.svt(servants[i])
        ..equip1 = SvtEquipData(ce: i == 0 ? eventCe : fillers[i - 1], limitBreak: true);
    }
    final option = FormationBondOption(enableEvent: false, frontlineBonus: false);
    final manual = option.calcResults(quest, formation);
    expect(manual.first.totalBond, greaterThan(manual[1].totalBond));
    final solved = FormationBondSolver.solve(
      option: _withFilters(
        option,
        maxCost: 999,
        favoriteSvtOnly: false,
        favoriteSvtEquipOnly: false,
        releaseReference: BondReleaseReference.jp,
        maxBond: 0,
      ),
      quest: quest,
      formation: formation,
    );
    expect(solved.provenOptimal, isTrue);
    expect([for (final slot in solved.best!.slots) slot.bond], [for (final slot in manual) slot.totalBond]);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

class _CountingLogicalEventQuest extends QuestPhase {
  int? binding;
  int reads = 0;

  // The overridden logical binding deliberately differs from war 8385's event.
  _CountingLogicalEventQuest(this.binding) : super(warId: 8385, bond: 1000, closedAt: 2147483647);

  @override
  int? get logicEventId {
    reads++;
    return binding;
  }
}
