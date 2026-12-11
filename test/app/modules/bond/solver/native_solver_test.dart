import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/battle/models/user.dart';
import 'package:chaldea/app/modules/bond/bond_rules.dart';
import 'package:chaldea/app/modules/bond/formation_bond_calc.dart';
import 'package:chaldea/app/modules/bond/solver/native/native_bridge.dart';
import 'package:chaldea/app/modules/bond/solver/solver.dart';
import 'package:chaldea/models/models.dart';

import '../../../../test_init.dart';

void main() {
  setUpAll(initiateForTest);

  test('native C++ bond solver library loads on host platform', () {
    expect(isNativeBondSolverAvailable, isTrue);
  });

  test('C++ native solver matches Dart reference on CE-first and General paths', () {
    final quest = db.gameData.getQuestPhase(94137202, 1) ?? QuestPhase(id: 9901001, bond: 1500);
    final availableSvts = db.gameData.servantsById.values
        .where((s) => s.collectionNo > 0 && s.isUserSvt)
        .take(30)
        .map((s) => s.id)
        .toSet();
    final availableCes = <int>{9401970, 9403520, 9403990, ...BondCeIdentity.portraits, ...BondCeIdentity.fsn};
    final formation = BattleTeamSetup();
    formation.svts[0] = PlayerSvtData.svt(db.gameData.servantsById[100100]!);
    formation.svts[2].supportType = SupportSvtType.friend;

    final option =
        FormationBondOption(
            enableEvent: false,
            favoriteSvtOnly: false,
            favoriteSvtEquipOnly: false,
            searchFixedAscensions: false,
          )
          ..maxServants = 4
          ..maxCost = 70
          ..maxCandidateTeams = 10
          ..excludedSvts = db.gameData.servantsById.keys.toSet().difference(availableSvts)
          ..excludedCes = db.gameData.craftEssencesById.keys.toSet().difference(availableCes);

    for (final ceFirst in [true, false]) {
      final dartResult = FormationBondSolver.solve(
        option: option,
        quest: quest,
        formation: formation,
        useCeFirst: ceFirst,
        useNative: false,
      );
      final nativeResult = FormationBondSolver.solve(
        option: option,
        quest: quest,
        formation: formation,
        useCeFirst: ceFirst,
        useNative: true,
      );

      expect(nativeResult.usedNative, isTrue);
      expect(dartResult.usedNative, isFalse);
      expect(nativeResult.provenOptimal, isTrue);
      expect(dartResult.provenOptimal, isTrue);
      expect(nativeResult.best?.totalBond, dartResult.best?.totalBond);

      // Verify exact manual formula agreement on native result.
      final applied = nativeResult.best!.applyTo(formation, option.copy());
      final manual = option.calcResults(quest, applied);
      final manualSum = manual.fold<int>(0, (sum, r) => sum + r.totalBond);
      expect(nativeResult.best!.totalBond, manualSum);
    }
  });

  test('C++ native solver matches Dart reference on Grand Board multi-layout and progressive stream', () async {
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
      ..maxCandidateTeams = 10
      ..searchFixedAscensions = false
      ..excludedSvts = (db.gameData.servantsById.keys.toSet()..removeAll([100100, 200100, 300100]))
      ..excludedCes = db.gameData.craftEssencesById.keys.toSet().difference(availableCes);

    final dartResult = FormationBondSolver.solve(option: option, quest: quest, formation: formation, useNative: false);
    final nativeAsync = await FormationBondSolver.solveAsync(
      option: option,
      quest: quest,
      formation: formation,
      useNative: true,
    );
    expect(nativeAsync.usedNative, isTrue);
    expect(nativeAsync.provenOptimal, isTrue);
    expect(nativeAsync.best?.totalBond, dartResult.best?.totalBond);

    final updates = await FormationBondSolver.solveProgressively(
      option: option,
      quest: quest,
      formation: formation,
      useNative: true,
    ).toList();
    expect(updates, isNotEmpty);
    expect(updates.last.usedNative, isTrue);
    expect(updates.last.provenOptimal, isTrue);
    expect(updates.last.best?.totalBond, dartResult.best?.totalBond);
  });

  test('benchmark: C++ native multi-threaded solver vs Dart on full servant pool', () {
    final quest = db.gameData.getQuestPhase(94137202, 1) ?? QuestPhase(id: 9901002, bond: 3164);
    final formation = BattleTeamSetup();
    formation.svts[2].supportType = SupportSvtType.friend;
    final option =
        FormationBondOption(
            enableEvent: false,
            favoriteSvtOnly: false,
            favoriteSvtEquipOnly: false,
            searchFixedAscensions: false,
          )
          ..maxServants = 6
          ..maxCost = 113
          ..maxCandidateTeams = 1;

    final dartSw = Stopwatch()..start();
    final dartResult = FormationBondSolver.solve(
      option: option,
      quest: quest,
      formation: formation,
      useStreamingCeFirst: true,
      useNative: false,
    );
    dartSw.stop();

    final nativeSw = Stopwatch()..start();
    final nativeResult = FormationBondSolver.solve(option: option, quest: quest, formation: formation, useNative: true);
    nativeSw.stop();

    expect(nativeResult.usedNative, isTrue);
    expect(nativeResult.provenOptimal, isTrue);
    expect(nativeResult.best?.totalBond, dartResult.best?.totalBond);
    final applied = nativeResult.best!.applyTo(formation, option.copy());
    final manualSum = option.calcResults(quest, applied).fold<int>(0, (sum, r) => sum + r.totalBond);
    expect(nativeResult.best!.totalBond, manualSum);
    // ignore: avoid_print
    print(
      '[Benchmark] Full 6-slot pool (quest ${quest.id}, maxCost=113): '
      'dart=${dartSw.elapsedMilliseconds}ms (evals=${dartResult.visitedNodes}) vs '
      'native=${nativeSw.elapsedMilliseconds}ms (evals=${nativeResult.visitedNodes}) '
      'best=${nativeResult.best!.totalBond}',
    );
  });
}
