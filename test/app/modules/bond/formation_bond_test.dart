import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chaldea/app/battle/models/user.dart';
import 'package:chaldea/app/tools/gamedata_loader.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';

void main() {
  setUpAll(() async {
    await S.load(const Locale('en'));
    await db.initiateForTest(testAppPath: const String.fromEnvironment('APP_PATH'));
    db.gameData = (await GameDataLoader.instance.reload(offline: true, silent: true))!;
  });

  test('solver settings belong to the formation option', () {
    final first = User();
    final second = User();
    expect(first.formationBondOption.maxCost, isNull);
    expect(second.formationBondOption.maxCost, isNull);
    expect(first.formationBondOption, isNot(same(second.formationBondOption)));

    first.formationBondOption
      ..maxCost = 120
      ..extraAllowedSvts.add(100200)
      ..excludedSvts.add(100100);
    expect(first.formationBondOption.toJson(), isNot(contains('maxCandidateTeams')));
    final restored = User.fromJson(first.toJson());
    expect(restored.formationBondOption.maxCost, 120);
    expect(FormationBondOption.fromJson({'maxCandidateTeams': 100}).toJson(), isNot(contains('maxCandidateTeams')));
    expect(restored.formationBondOption.extraAllowedSvts, {100200});
    expect(restored.formationBondOption.excludedSvts, {100100});
    expect(second.formationBondOption.maxCost, isNull);
  });

  test('account-scoped slot editing can read plans and CEs without changing the account', () {
    final user = User();
    final servant = db.gameData.servantsById[100100]!;
    final ce = db.gameData.craftEssencesById[9401060]!;
    user.svtStatusOf(servant.collectionNo).favorite = true;
    final accountBefore = jsonEncode(user);

    final slot = PlayerSvtData.base();
    slot.onSelectServant(servant, source: PreferPlayerSvtDataSource.target, user: user);
    slot.onSelectCE(ce, SvtEquipTarget.normal, user: user);

    expect(slot.svt, servant);
    expect(slot.equip1.ce, ce);
    expect(jsonEncode(user), accountBefore);
  });

  test('reading an added trait repeatedly leaves the underlying servant traits intact', () {
    final servant = Servant(
      id: 1,
      appendPassive: [],
      traits: [1234],
      traitAdd: [
        ServantTrait(idx: 1, eventId: 55, limitCount: 4, trait: [2997]),
      ],
    );
    final first = servant.getIndividuality(55, 4);
    expect(first, [1234, 2997]);
    expect(servant.getIndividuality(55, 4), first);
    first.clear();
    expect(servant.getIndividuality(0, 4), [1234]);
    expect(servant.getIndividuality(55, 3), [1234]);
    expect(servant.traits, [1234]);
  });

  test('empty support slot survives formation serialization', () {
    final team = BattleTeamSetup();
    team.svts[2].supportType = SupportSvtType.friend;
    final saved = team.toFormationData();
    expect(saved.svts[2]?.supportType, SupportSvtType.friend);
    final restored = BattleTeamFormation.fromJson(saved.toJson());
    expect(restored.svts[2]?.supportType, SupportSvtType.friend);
    expect(restored.svts[2]?.svtId, isNull);
  });

  test('a support outside slot 3 does not make conversions add another one', () {
    final team = BattleTeamSetup();
    team.svts[0].supportType = SupportSvtType.friend;
    expect(team.svts[2].supportType, SupportSvtType.none);

    final saved = team.toFormationData();
    expect(saved.svts[2], isNull);
    final restored = BattleTeamFormation.fromJson(saved.toJson());
    expect(restored.svts[2], isNull);
    final supportPositions = [
      for (int index = 0; index < restored.svts.length; index++)
        if (restored.svts[index]?.supportType.isSupport ?? false) index,
    ];
    expect(supportPositions, [0]);
  });

  test('a team without any support stays support-free', () {
    final saved = BattleTeamSetup().toFormationData();
    expect(saved.svts.every((svt) => svt == null), isTrue);
    final restored = BattleTeamFormation.fromJson(saved.toJson());
    expect(restored.svts.any((svt) => svt?.supportType.isSupport ?? false), isFalse);
  });

  test('battle options still reserve slot 3 for support at creation', () {
    final options = BattleOptions();
    expect(options.formation.svts[2].supportType, SupportSvtType.friend);
    expect(options.copy().formation.svts[2].supportType, SupportSvtType.friend);
  });

  test('formation draft copies a fixed CE independently', () {
    final source = FormationBondOption(
      maxCost: 120,
      excludedSvts: {100100},
      teamFormation: BattleTeamFormation(
        svts: [
          SvtSaveData(equip1: SvtEquipSaveData(id: 9401060)),
          null,
          null,
          null,
          null,
          null,
        ],
      ),
    );
    final draft = FormationBondOption.fromJson(source.toJson());
    expect(draft.teamFormation.svts[0]?.equip1.id, 9401060);
    draft.teamFormation.svts[0]?.equip1.id = 9401061;
    draft.excludedSvts.add(100200);
    expect(source.teamFormation.svts[0]?.equip1.id, 9401060);
    expect(source.excludedSvts, {100100});
  });
}
