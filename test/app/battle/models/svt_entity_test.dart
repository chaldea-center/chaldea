import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';

import '../../../test_init.dart';

void main() async {
  await initiateForTest();

  test('extra passive slots use only qualifying rows and retain distinct slots', () {
    final skills = db.gameData.servantsById[601200]!.extraPassive;
    for (final order in [skills, skills.reversed]) {
      final selected = NiceSkill.selectExtraPassives(order, const ExtraPassiveContext(eventId: 80604));
      expect(selected.map((e) => e.skill.id), containsAll([940436, 940445]));
    }
    final mash = db.gameData.servantsById[800100]!;
    int skill(ExtraPassiveContext ctx, int num) =>
        NiceSkill.selectExtraPassives(mash.extraPassive, ctx).singleWhere((e) => e.row.num == num).skill.id;
    expect(skill(const ExtraPassiveContext(eventId: 80301), 16), 940169);
    expect(skill(ExtraPassiveContext(eventId: 80301, cleared: (id, phase) => id != 1000624), 16), 940168);
    expect(skill(ExtraPassiveContext(eventId: 0, cleared: (id, phase) => id == 3000124 && phase == 3), 8), 962095);
    final row = ExtraPassive(num: 2, priority: 0, startedAt: 20, endedAt: 30, eventId: 1, condLimitCount: 2, condLv: 5);
    final multi = NiceSkill(
      id: 1,
      extraPassive: [ExtraPassive(num: 1, priority: 10, eventId: 2, startedAt: 10, endedAt: 40), row],
    );
    for (final at in [19, 20, 30, 31]) {
      final selected = NiceSkill.selectExtraPassives([multi], ExtraPassiveContext(eventId: 1, timestamp: at));
      expect(selected.map((e) => e.row), [if (at == 20 || at == 30) row]);
    }
    expect(row.matches(const ExtraPassiveContext(eventId: 1, ascension: 1)), isFalse);
    expect(row.matches(const ExtraPassiveContext(eventId: 1, level: 4)), isFalse);
    expect(row.matches(const ExtraPassiveContext(eventId: 1, level: 5, ascension: 2)), isTrue);
  });

  test('personal choices and manually added raid attacks stay out of automatic skills', () {
    List<int> selected(int id, int event, {List<int> traits = const []}) => NiceSkill.selectExtraPassives(
      db.gameData.servantsById[id]!.extraPassive,
      ExtraPassiveContext(eventId: event, traits: traits),
    ).map((e) => e.skill.id).toList();
    expect(selected(1100100, 80313), contains(940193));
    expect(selected(1100100, 80313), isNot(contains(940194)));
    expect(selected(100100, 80414), isNot(contains(940274)));
    for (final event in [80586, 80587]) {
      expect(selected(500100, event), contains(940415));
      expect(selected(500100, event, traits: [184]), contains(940414));
      expect(selected(500100, event, traits: [184]), isNot(contains(940415)));
    }
    final player = PlayerSvtData.id(100100)..bondLv = 10;
    player.extraPassives = player.svt!.extraPassive.toList();
    for (final war in [108, 407]) {
      final quest = QuestPhase(warId: war);
      expect(player.activeExtraPassives(quest).where((s) => s.extraPassive.any((r) => r.num == 10)), isEmpty);
    }
    final timed = ExtraPassive(num: 9, priority: 1, startedAt: 100, endedAt: 200);
    expect(timed.matches(const ExtraPassiveContext(eventId: 0)), isFalse);
    expect(timed.matches(const ExtraPassiveContext(eventId: 0, timestamp: 101)), isTrue);
    timed.releaseConditions = [CommonRelease(id: 1, condType: CondType.exchangeSvt)];
    expect(timed.matches(const ExtraPassiveContext(eventId: 0, timestamp: 101)), isFalse);
  });

  test('disabling event effects drops the quest event binding and event field traits', () async {
    final groups = db.gameData.others.eventQuestGroups;
    final original = groups[80439];
    groups[80439] = [...?original, 94087109];
    addTearDown(() => original == null ? groups.remove(80439) : groups[80439] = original);

    QuestPhase quest({List<int>? phase}) => QuestPhase(
      id: 94087109,
      phase: 1,
      openedAt: 1698231600,
      closedAt: 1893423600,
      individuality: phase == null ? [3002, 94000146] : const [],
      phaseIndividuality: phase,
    );
    for (final phase in [
      null,
      [3002, 94000146],
    ]) {
      final active = quest(phase: phase);
      expect(active.logicEventId, 80439);
      expect(active.questIndividuality, containsAll([3002, 94000146]));
      final battle = BattleData();
      await battle.init(db.gameData.questPhases[9300040603]!, [PlayerSvtData.id(201200)], null);
      final actor = battle.onFieldAllyServants.first!;
      final player = actor.playerSvtData!;
      player.extraPassives = player.svt!.extraPassive.toList();
      battle.niceQuest = active;
      final before = actor.battleBuff.getAllBuffs().length;
      expect(player.activeExtraPassives(active).map((s) => s.id), contains(940307));
      await actor.activateExtraPassive(battle);
      final withEvent = actor.battleBuff.getAllBuffs().length;
      expect(withEvent, greaterThan(before));

      active.disableEvent();
      expect(active.logicEventId, isNull);
      expect(active.questIndividuality, [3002]);
      expect(player.activeExtraPassives(active).map((s) => s.id), isNot(contains(940307)));
      await actor.activateExtraPassive(battle);
      expect(actor.battleBuff.getAllBuffs().length, withEvent);
    }
  });

  test('event disabling resolves background and phase traits without changing shared lists', () {
    final quest = QuestPhase(
      individuality: const [3001, 94000146],
      battleBg: BattleBg(id: 1, individuality: const [2038, 2039, 94000146]),
      phaseIndividuality: const [-2039, 3002, 94000159],
    );
    quest.disableEvent();
    expect(quest.questIndividuality, [2038, 3002]);
    expect(quest.battleBg!.individuality, [2038, 2039, 94000146]);
  });

  test('date conditions select the matching row in either data order', () {
    for (final id in [300500, 602100]) {
      final skills = db.gameData.servantsById[id]!.extraPassive;
      for (final (at, priority) in [(1735657199, 214), (1735657200, 215), (1735916399, null)]) {
        final winners = NiceSkill.selectExtraPassives(skills, ExtraPassiveContext(eventId: 80507, timestamp: at));
        expect(winners.where((m) => m.skill.id == 940358).map((m) => m.row.priority), [?priority]);
      }
    }
    final slots = NiceSkill.selectExtraPassives(
      db.gameData.servantsById[100100]!.extraPassive,
      const ExtraPassiveContext(eventId: 80511),
    );
    expect(slots.map((m) => (m.row.num, m.skill.id)), containsAll([(15, 940366), (16, 940367)]));
  });

  test('manual raid attacks activate once while the automatic slot stays hidden', () async {
    for (final (war, trait, id) in [(108, 94000052, 960507), (407, 94000180, 940425)]) {
      final battle = BattleData();
      await battle.init(db.gameData.questPhases[9300040603]!, [PlayerSvtData.id(100100)], null);
      final actor = battle.onFieldAllyServants.first!;
      final player = actor.playerSvtData!;
      player.extraPassives = player.svt!.extraPassive.toList();
      player.bondLv = 10;
      battle.niceQuest = QuestPhase(warId: war, phaseIndividuality: [trait]);
      final before = actor.battleBuff.getAllBuffs().length;
      await actor.activateExtraPassive(battle);
      expect(actor.battleBuff.getAllBuffs().length, before);
      player.addCustomPassive(player.extraPassives.firstWhere((s) => s.id == id), 1);
      player.allowedExtraSkills.add(id);
      await actor.activateExtraPassive(battle);
      await actor.activateAdditionalPassive(battle);
      expect(actor.battleBuff.getAllBuffs().length, before + 1);
    }
  });

  test('the raid shortcut replaces a previous tier and keeps unrelated custom skills and levels', () async {
    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, [PlayerSvtData.id(100100)], null);
    final actor = battle.onFieldAllyServants.first!;
    final player = actor.playerSvtData!;
    player.extraPassives = player.svt!.extraPassive.toList();
    NiceSkill tier(int id) => player.extraPassives.firstWhere((s) => s.id == id);
    battle.niceQuest = QuestPhase(warId: 407, phaseIndividuality: [94000180]);
    player.selectHiddenPassive(tier(940420), 80593);
    player.addCustomPassive(tier(960507), 1);
    player.selectHiddenPassive(tier(940425), 80593);
    expect(player.customPassives.map((s) => s.id), [960507, 940425]);
    expect(player.customPassiveLvs, [1, 1]);
    final before = actor.battleBuff.getAllBuffs().length;
    await actor.activateAdditionalPassive(battle);
    expect(actor.battleBuff.getAllBuffs().length, before + 1);
    player.addCustomPassive(tier(940420), 1);
    expect(player.customPassives.length, 3);
  });

  final List<PlayerSvtData> okuniWithDoubleCba = [
    PlayerSvtData.id(504900)
      ..tdLv = 3
      ..lv = 90,
    PlayerSvtData.id(503900)..lv = 90,
    PlayerSvtData.id(503900)..lv = 90,
  ];

  test('Test changeNP', () async {
    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, okuniWithDoubleCba, null);
    final okuni = battle.onFieldAllyServants[0]!;

    expect(okuni.np, 0);

    await okuni.changeNP(battle, 9899);
    expect(okuni.np, 9899);

    await okuni.changeNP(battle, 1);
    expect(okuni.np, 10000);

    await okuni.changeNP(battle, 30000);
    expect(okuni.np, 20000);

    await okuni.changeNP(battle, -10005);
    expect(okuni.np, 9995);
  });

  test('Test get buff value', () async {
    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, okuniWithDoubleCba, null);
    final okuni = battle.onFieldAllyServants[0]!;

    expect(await okuni.getBuffValue(battle, BuffAction.commandAtk), 1000);

    expect(await okuni.getBuffValue(battle, BuffAction.commandAtk, card: okuni.getNPCard()), 1000);

    // arts
    expect(await okuni.getBuffValue(battle, BuffAction.commandAtk, card: okuni.getCards()[2]), 1040);
    expect(await okuni.hasBuff(battle, BuffAction.avoidance), isFalse);

    await okuni.activateSkill(battle, 0);
    expect(await okuni.getBuffValue(battle, BuffAction.commandAtk, card: okuni.getNPCard()), 1300);
    expect(await okuni.hasBuff(battle, BuffAction.avoidance), isTrue);
  });

  test('Test commandCode CD', () async {
    final List<PlayerSvtData> svts = [
      PlayerSvtData.id(100100)
        ..tdLv = 3
        ..lv = 90
        ..commandCodes = [
          // QAABB
          null,
          db.gameData.commandCodesById[8400840]!, // 鞍馬の申し子, critical dmg 20%
          null,
          db.gameData.commandCodesById[8400460]!, // Mage of Flowers on buster card
          db.gameData.commandCodesById[8400460]!, // Mage of Flowers on buster card
        ],
    ];

    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, svts, null);

    final altria = battle.onFieldAllyServants[0]!;
    expect(altria.np, 0);

    await battle.playerTurn([CombatAction(altria, altria.getCards()[4])]);
    expect(altria.np, 1000);

    await battle.playerTurn([CombatAction(altria, altria.getCards()[4])]);
    expect(altria.np, 1000);

    await battle.playerTurn([CombatAction(altria, altria.getCards()[4]), CombatAction(altria, altria.getCards()[3])]);
    expect(altria.np, 2000);

    await battle.playerTurn([CombatAction(altria, altria.getCards()[4])]);
    expect(altria.np, 3000);

    await battle.playerTurn([CombatAction(altria, altria.getCards()[1]), CombatAction(altria, altria.getCards()[2])]);
  });

  test('Test commandCode Clear', () async {
    final List<PlayerSvtData> svts = [
      PlayerSvtData.id(100100)
        ..tdLv = 3
        ..lv = 90
        ..commandCodes = [
          // QAABB
          null,
          db.gameData.commandCodesById[8400840]!, // 鞍馬の申し子, critical dmg 20%
          null, null, null,
        ],
    ];

    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, svts, null);

    final altria = battle.onFieldAllyServants[0]!;
    final enemy = battle.onFieldEnemies[0]!;
    expect(enemy.hp, 20094);

    await battle.playerTurn([
      CombatAction(altria, altria.getCards()[1]..critical = true),
      CombatAction(altria, altria.getCards()[2]..critical = true),
    ]);
    expect(enemy.hp, 9166);
  });

  test('Test traits', () async {
    final List<PlayerSvtData> melusineAndFeihu = [
      PlayerSvtData.id(304800)
        ..limitCount = 0
        ..lv = 90,
      PlayerSvtData.id(304800)
        ..limitCount = 3
        ..lv = 90,
      PlayerSvtData.id(404900)..lv = 80,
    ];

    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, melusineAndFeihu, null);

    final melusine = battle.onFieldAllyServants[0]!;
    final melusine2 = battle.onFieldAllyServants[1]!;
    final feihu = battle.onFieldAllyServants[2]!;
    expect(melusine.getTraits().contains(Trait.fae.value), true);
    expect(melusine2.getTraits().contains(Trait.fae.value), true);
    expect(melusine.getTraits().contains(Trait.havingAnimalsCharacteristics.value), true);
    expect(melusine2.getTraits().contains(Trait.havingAnimalsCharacteristics.value), true);
    expect(melusine.getTraits().contains(Trait.knightsOfTheRound.value), true);
    expect(melusine2.getTraits().contains(Trait.knightsOfTheRound.value), false);
    expect(feihu.getTraits().contains(301), true);
    expect(feihu.getTraits().contains(300), false);

    await battle.activateSvtSkill(2, 0);
    expect(feihu.getTraits().contains(301), false);
    expect(feihu.getTraits().contains(300), true);
  });

  test('Test skill scripts', () async {
    final List<PlayerSvtData> playerSettings = [
      PlayerSvtData.id(101000)..lv = 80,
      PlayerSvtData.id(504600)
        ..lv = 90
        ..equip1 = getNP100Equip(),
    ];

    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, playerSettings, null);

    expect(battle.canUseSvtSkillIgnoreCoolDown(0, 2), false);
    expect(battle.isSkillSealed(0, 2), false);
    expect(battle.isSkillCondFailed(0, 2), true);

    final eli = battle.onFieldAllyServants[0]!;
    expect(battle.canUseSvtSkillIgnoreCoolDown(0, 2), false);
    expect(battle.isSkillSealed(0, 2), false);
    expect(battle.isSkillCondFailed(0, 2), true);

    eli.np = 100;
    expect(battle.canUseSvtSkillIgnoreCoolDown(0, 2), false);
    expect(battle.isSkillSealed(0, 2), false);
    expect(battle.isSkillCondFailed(0, 2), true);

    eli.np = 10000;
    expect(battle.canUseSvtSkillIgnoreCoolDown(0, 2), true);
    expect(battle.isSkillSealed(0, 2), false);
    expect(battle.isSkillCondFailed(0, 2), false);

    expect(battle.canUseNp(1), true);
    expect(battle.canSelectNp(1), false);

    battle.criticalStars = 20;
    expect(battle.canUseNp(1), true);
    expect(battle.canSelectNp(1), true);
  });

  test('Test act rarity skill script', () async {
    final List<PlayerSvtData> playerSettings = [
      PlayerSvtData.id(201300)..equip1 = SvtEquipData(ce: db.gameData.craftEssencesById[9407100]),
      PlayerSvtData.id(102600)..equip1 = SvtEquipData(ce: db.gameData.craftEssencesById[9407100]),
    ];

    final quest = db.gameData.questPhases[9300040603]!;
    quest.individuality = [...quest.questIndividuality, 94000144];
    quest.phaseIndividuality = null;
    final battle = BattleData();
    await battle.init(quest, playerSettings, null);

    final arash = battle.onFieldAllyServants[0]!;
    final deon = battle.onFieldAllyServants[1]!;

    expect(arash.battleBuff.getAllBuffs().length, 4);
    expect(deon.battleBuff.getAllBuffs().length, 3);
  });

  test('Chen Gong NP', () async {
    final List<PlayerSvtData> playerSettings = [
      PlayerSvtData.id(504400)
        ..lv = 80
        ..equip1 = getNP100Equip(),
      PlayerSvtData.id(2800100)..lv = 90,
    ];

    final battle = BattleData();
    await battle.init(db.gameData.questPhases[9300040603]!, playerSettings, null);

    expect(battle.canUseNp(0), true);

    battle.playerTargetIndex = 1;
    await battle.activateSvtSkill(1, 2);

    await battle.skipWave();

    expect(battle.canUseNp(0), false);
  });
}
