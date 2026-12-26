import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/battle/models/user.dart';
import 'package:chaldea/app/modules/bond/bond_rules.dart';
import 'package:chaldea/app/modules/bond/formation_bond_calc.dart';
import 'package:chaldea/app/modules/bond/solver/solver.dart';
import 'package:chaldea/models/models.dart';

import '../../test/test_init.dart';

void main() {
  setUpAll(initiateForTest);
  // Opt in with freshly fetched Nice JP quest responses named <questId>.json.
  const questDir = String.fromEnvironment('BOND_QUEST_DIR');
  if (questDir.isNotEmpty) {
    test('six-slot passive sources and Grand layouts', () async {
      const repeats = int.fromEnvironment('BOND_BENCH_REPEATS', defaultValue: 5);
      const warmups = int.fromEnvironment('BOND_BENCH_WARMUPS', defaultValue: 2);
      const candidates = int.fromEnvironment('BOND_BENCH_CANDIDATES', defaultValue: 1);
      QuestPhase phase(int id) => QuestPhase.fromJson(jsonDecode(File('$questDir/$id.json').readAsStringSync()));
      final grand = db.gameData.servantsById[100100]!;
      final saved = (grand.status.favorite, grand.status.grandSvt);
      addTearDown(() {
        grand.status
          ..favorite = saved.$1
          ..grandSvt = saved.$2;
      });
      grand.status
        ..favorite = true
        ..grandSvt = true;
      for (final (name, quest) in [
        ('none', phase(3000305)),
        ('fixed', phase(3000800)),
        ('free', phase(3000800)),
        ('event', QuestPhase(warId: 9193, bond: 1000, closedAt: 2147483647)),
        ('grand', phase(4000801)),
        ('grandLast', phase(4000848)),
      ]) {
        final option = FormationBondOption(
          maxServants: 6,
          maxCost: 113,
          maxGrandServants: 1,
          enableEvent: true,
          favoriteSvtOnly: false,
          favoriteSvtEquipOnly: false,
          excludedCes: db.gameData.craftEssencesById.keys.toSet().difference({9401970, 9403520, 9403990, 9400970}),
        );
        final formation = BattleTeamSetup();
        formation.svts[2].supportType = SupportSvtType.friend;
        if (name == 'fixed') formation.svts[0] = PlayerSvtData.svt(db.gameData.servantsById[800100]!);
        void verify(BondSolverResult result) {
          expect(result.isCeFirst, isTrue);
          expect(result.provenOptimal, isTrue);
          for (final team in [result.best!, ...result.ties, ...result.candidates]) {
            final applied = team.applyTo(formation, option);
            final manual = option.calcResults(quest, applied);
            expect(team.slots.map((s) => s.bond), manual.map((r) => r.totalBond));
            expect(team.totalCost, option.effectiveCost(quest, applied));
            expect(team.totalCost, lessThanOrEqualTo(113));
          }
        }

        int? best;
        for (var repeat = -warmups; repeat < repeats; repeat++) {
          final timer = Stopwatch()..start();
          final result = FormationBondSolver.solve(
            option: option,
            quest: quest,
            formation: formation,
            maxTies: 1,
            maxCandidates: candidates,
          );
          timer.stop();
          verify(result);
          expect(result.best!.totalBond, best ??= result.best!.totalBond);
          if (repeat >= 0) {
            print(
              'PASSIVE ${jsonEncode({'case': name, 'repeat': repeat, 'microseconds': timer.elapsedMicroseconds, 'nodes': result.visitedNodes, 'score': best, 'cost': result.best!.totalCost, 'candidates': result.candidates.length, 'mash': result.best!.slots.any((s) => s.servantId == 800100)})}',
            );
          }
        }
        if (name == 'grand') {
          final timer = Stopwatch()..start();
          int? feasible, proof;
          late BondSolverResult last;
          await for (final result in FormationBondSolver.solveProgressively(
            option: option,
            quest: quest,
            formation: formation,
            maxCandidates: candidates,
            useWorkerIsolate: true,
          )) {
            if (result.best != null) feasible ??= timer.elapsedMilliseconds;
            if (result.provenOptimal) {
              proof ??= timer.elapsedMilliseconds;
              expect(result.best!.totalBond, best);
            }
            last = result;
          }
          timer.stop();
          verify(last);
          print(
            'PROGRESS ${jsonEncode({'firstMs': feasible, 'proofMs': proof, 'doneMs': timer.elapsedMilliseconds, 'scores': last.candidates.map((t) => t.totalBond).toSet().toList()})}',
          );
        }
      }
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('server quest phase overrides survive parsing and scoring', () {
      QuestPhase read(int id) {
        final raw = jsonDecode(File('$questDir/$id.json').readAsStringSync());
        final quest = QuestPhase.fromJson(raw);
        expect(quest.id, id);
        final roundTrip = QuestPhase.fromJson(jsonDecode(jsonEncode(quest)));
        expect(roundTrip.overwriteStages(800100), quest.overwriteStages(800100));
        expect(roundTrip.phaseIndividuality, quest.phaseIndividuality);
        return quest;
      }

      final mash = db.gameData.servantsById[800100]!;
      final formation = BattleTeamSetup()
        ..svts[0] = PlayerSvtData.svt(mash)
        ..svts[1] = PlayerSvtData.svt(db.gameData.servantsById[100100]!);
      final option = FormationBondOption(
        maxServants: 2,
        maxCost: 99,
        frontlineBonus: false,
        searchFixedAscensions: false,
        excludedCes: db.gameData.craftEssencesById.keys.toSet(),
      );
      for (var id = 4000801; id <= 4000848; id++) {
        final quest = read(id);
        expect(quest.overwriteStages(mash.id), [17]);
        expect(quest.questIndividuality, contains(94000081));
        expect(BondGrandRules.forQuest(quest)?.maxOwned, 6);
        final expected = (quest.bond * 1.2).floor();
        expect(option.calcResults(quest, formation)[1].totalBond, expected);
        for (final fast in [false, true]) {
          final result = FormationBondSolver.solve(
            quest: quest,
            option: option,
            formation: formation,
            useCeFirst: fast,
          );
          expect(result.best!.slots.first.limitCount, 800190);
          expect(result.best!.totalCost, 32);
          expect(result.best!.slots.map((slot) => slot.bond), [expected, expected]);
        }
      }
      expect(read(94063808).overwriteStages(mash.id), [13, 12]);
      expect(read(4000527).overwriteStages(mash.id), [19]);
      for (final (id, stage, rate) in [(3000800, 0, 200), (3000125, 12, 200), (3000305, 12, 0)]) {
        final quest = read(id);
        expect(quest.overwriteStages(mash.id), [if (stage != 0) stage]);
        expect(option.calcResults(quest, formation)[1].eventAddRate, rate);
      }
      final servant = db.gameData.servantsById[601200]!;
      final player = PlayerSvtData.svt(servant)..extraPassives = servant.extraPassive;
      expect(player.activeExtraPassives(read(94154401)).map((s) => s.id), contains(940445));
    });
  }

  test('current solver whole-request benchmark', () async {
    const repeats = int.fromEnvironment('BOND_BENCH_REPEATS', defaultValue: 5);
    const warmups = int.fromEnvironment('BOND_BENCH_WARMUPS', defaultValue: 2);
    const candidates = int.fromEnvironment('BOND_BENCH_CANDIDATES', defaultValue: 1);
    const budget = int.fromEnvironment('BOND_BENCH_MAX_NODES', defaultValue: -1);
    final fingerprints = <String, String>{};
    for (var repeat = -warmups; repeat < repeats; repeat++) {
      for (final (count, grand) in [(3, false), (5, false), (6, false), (6, true)]) {
        final formation = BattleTeamSetup();
        if (grand) {
          for (var p = 0; p < 3; p++) {
            formation.svts[p] = PlayerSvtData.svt(db.gameData.servantsById[[100100, 200100, 300100][p]]!)
              ..grandSvt = true;
          }
          for (var p = 3; p < 6; p++) {
            formation.svts[p]
              ..supportType = SupportSvtType.friend
              ..grandSvt = true;
          }
        } else {
          formation.svts[2].supportType = SupportSvtType.friend;
        }
        final quest = grand
            ? QuestPhase(bond: 1000, extraDetail: QuestPhaseExtraDetail()..setValue('isUseGrandBoard', 1))
            : db.gameData.getQuestPhase(94137202, 1)!;
        final option = FormationBondOption(enableEvent: false, favoriteSvtOnly: false, favoriteSvtEquipOnly: false)
          ..maxServants = count
          ..maxCost = 113
          ..searchFixedAscensions = !grand;
        final timer = Stopwatch()..start();
        final result = FormationBondSolver.solve(
          option: option,
          quest: quest,
          formation: formation,
          maxNodes: budget < 0 ? null : budget,
          maxTies: 1,
          maxCandidates: candidates,
        );
        final microseconds = timer.elapsedMicroseconds;
        final teams = [if (result.best != null) result.best!, ...result.ties, ...result.candidates];
        for (final team in teams) {
          final applied = team.applyTo(formation, option);
          final manual = option.calcResults(quest, applied).take(count).map((slot) => slot.totalBond).toList();
          expect(team.slots.map((slot) => slot.bond).toList(), manual);
          expect(team.totalCost, applied.totalCost);
          expect(team.totalCost, lessThanOrEqualTo(113));
          final servants = <int>{}, ownedCes = <int>{};
          for (final slot in team.slots) {
            if (!slot.isSupport && slot.servantId != null) expect(servants.add(slot.servantId!), isTrue);
            final identities = slot.isSupport ? <int>{} : ownedCes;
            for (final ce in [slot.equip1, slot.equip3]) {
              if (ce != null && BondCeIdentity.requiresUniqueOwnedIdentity(db.gameData.craftEssencesById[ce.id]!)) {
                expect(identities.add(BondCeIdentity.of(ce.id)), isTrue);
              }
            }
          }
        }
        final witness = [
          for (final team in teams)
            [
              team.totalBond,
              team.totalCost,
              for (final slot in team.slots)
                [
                  slot.position,
                  slot.servantId,
                  slot.limitCount,
                  slot.bond,
                  slot.cost,
                  slot.equip1?.id,
                  slot.equip1?.limitBreak,
                  slot.equip3?.id,
                  slot.equip3?.limitBreak,
                ],
            ],
        ];
        final fingerprint = sha256.convert(utf8.encode(jsonEncode(witness))).toString();
        final key = '$count/$grand';
        expect(fingerprint, fingerprints.putIfAbsent(key, () => fingerprint));
        if (budget < 0) expect(result.provenOptimal, isTrue);
        if (repeat >= 0) {
          print(
            'BENCH ${jsonEncode({'repeat': repeat, 'slots': count, 'grand': grand, 'candidateLimit': candidates, 'budget': budget, 'microseconds': microseconds, 'nodes': result.visitedNodes, 'proven': result.provenOptimal, 'score': result.best?.totalBond, 'cost': result.best?.totalCost, 'candidates': result.candidates.length, 'ceFirst': result.isCeFirst, 'combinations': result.possibleCombinations, 'witnessSha256': fingerprint, 'processRss': ProcessInfo.currentRss, 'processPeakRss': ProcessInfo.maxRss})}',
          );
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
