import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/buff_utils.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';
import 'package:chaldea/models/gamedata/individuality.dart';

BattleServantData _addEnemy(BattleData battle, List<int> traits) {
  final enemy = QuestEnemy.blankEnemy()..traits = [5000, ...traits];
  final actor = BattleServantData.fromEnemy(enemy, battle.getNextUniqueId(), null);
  battle.onFieldEnemies.add(actor);
  return actor;
}

BuffData _conditionBuff(Map<String, dynamic> script) => BuffData(
  buff: Buff(id: -1, name: '', detail: '', originalScript: script),
  vals: DataVals(),
  addOrder: 1,
);

void main() {
  group('Test capBuffValue', () {
    const maxRate = 5000;
    final actionDetail = BuffActionInfo(
      limit: BuffLimit.normal,
      plusTypes: [],
      minusTypes: [],
      baseParam: 1500,
      baseValue: 25,
      isRec: false,
      plusAction: BuffAction.none,
      maxRate: [maxRate],
    );

    test('value default to base param - base value', () {
      expect(capBuffValue(actionDetail, 0, maxRate), actionDetail.baseParam - actionDetail.baseValue);
    });

    test('value bound on normal', () {
      actionDetail.limit = BuffLimit.normal;
      expect(capBuffValue(actionDetail, -100000, maxRate), -actionDetail.baseValue);
      expect(capBuffValue(actionDetail, 100000, maxRate), maxRate);
    });

    test('value bound on lower', () {
      actionDetail.limit = BuffLimit.lower;
      expect(capBuffValue(actionDetail, -100000, maxRate), -actionDetail.baseValue);
      expect(capBuffValue(actionDetail, 100000, maxRate), 100000 + actionDetail.baseParam - actionDetail.baseValue);
    });

    test('value bound on upper', () {
      actionDetail.limit = BuffLimit.upper;
      expect(capBuffValue(actionDetail, -100000, maxRate), -100000 + actionDetail.baseParam - actionDetail.baseValue);
      expect(capBuffValue(actionDetail, 100000, maxRate), maxRate);
      expect(capBuffValue(actionDetail, 100000, null), 100000 + actionDetail.baseParam - actionDetail.baseValue);
    });

    test('value bound on none', () {
      actionDetail.limit = BuffLimit.none;
      expect(capBuffValue(actionDetail, -100000, maxRate), -100000 + actionDetail.baseParam - actionDetail.baseValue);
      expect(capBuffValue(actionDetail, 100000, maxRate), 100000 + actionDetail.baseParam - actionDetail.baseValue);
    });

    test('custom minRate applies to lower limits before subtracting baseValue', () {
      for (final limit in [BuffLimit.normal, BuffLimit.lower]) {
        actionDetail.limit = limit;
        expect(capBuffValue(actionDetail, -1401, maxRate, 100), 75);
        expect(capBuffValue(actionDetail, -1400, maxRate, 100), 75);
        expect(capBuffValue(actionDetail, -1399, maxRate, 100), 76);
      }
      for (final limit in [BuffLimit.upper, BuffLimit.none]) {
        actionDetail.limit = limit;
        expect(capBuffValue(actionDetail, -1401, maxRate, 100), 74);
      }
    });

    test('normal upper limit handles exact boundaries and null maxRate', () {
      actionDetail.limit = BuffLimit.normal;
      expect(capBuffValue(actionDetail, 3524, maxRate), 4999);
      expect(capBuffValue(actionDetail, 3525, maxRate), 5000);
      expect(capBuffValue(actionDetail, 3526, maxRate), 5000);
      expect(capBuffValue(actionDetail, 100000, null), 101475);
    });
  });

  // Required traits, present traits, partialMatch, allMatch, AND, OR
  const conditionCases = <(List<int>, List<int>, bool, bool, bool, bool)>[
    ([], [], true, true, true, true),
    ([], [500], true, true, true, true),
    ([300], [300], true, true, true, true),
    ([300], [500], false, false, false, false),
    ([-200], [200], false, false, false, false),
    ([-200], [500], true, true, true, true),
    ([300, 100], [300, 100, 200], true, true, true, true),
    ([300, 100], [100, 200], true, false, false, true),
    ([300, 100], [300, 200], true, false, false, true),
    ([300, 100], [400, 200], false, false, false, false),
    ([-200, -400], [500], true, true, true, true),
    ([-200, -400], [200], false, true, false, true),
    ([-200, -400], [400], false, true, false, true),
    ([-200, -400], [200, 400], false, false, false, false),
    ([300, -200], [500], false, false, false, true),
    ([300, -200], [300], true, true, true, true),
    ([300, -200], [200], false, false, false, false),
    ([300, -200], [300, 200], false, false, false, true),
    ([300, 100, -200, -400], [500, 600], false, false, false, true),
    ([300, 100, -200, -400], [300], true, false, false, true),
    ([300, 100, -200, -400], [100], true, false, false, true),
    ([300, 100, -200, -400], [300, 100], true, true, true, true),
    ([300, 100, -200, -400], [200], false, false, false, true),
    ([300, 100, -200, -400], [300, 200], false, false, false, true),
    ([300, 100, -200, -400], [100, 200], false, false, false, true),
    ([300, 100, -200, -400], [300, 100, 200], false, true, false, true),
    ([300, 100, -200, -400], [400], false, false, false, true),
    ([300, 100, -200, -400], [300, 400], false, false, false, true),
    ([300, 100, -200, -400], [100, 400], false, false, false, true),
    ([300, 100, -200, -400], [300, 100, 400], false, true, false, true),
    ([300, 100, -200, -400], [200, 400], false, false, false, false),
    ([300, 100, -200, -400], [300, 200, 400], false, false, false, true),
    ([300, 100, -200, -400], [100, 200, 400], false, false, false, true),
    ([300, 100, -200, -400], [300, 100, 200, 400], false, false, false, true),
    ([300, 100, -200, -400], [300, 100, 600], true, true, true, true),
  ];

  void testBuffCondition(String condition) {
    for (final (overrideTarget, nested) in [(false, false), (true, false), (false, true), (true, true)]) {
      test('${nested ? 'MULTI_OR ' : ''}$condition on ${overrideTarget ? 'another actor' : 'self'}', () {
        for (final (required, traits, _, _, andExpected, orExpected) in conditionCases) {
          final expected = condition == 'INDIVIDUALITIE_AND' ? andExpected : orExpected;
          final helperResult = condition == 'INDIVIDUALITIE_AND'
              ? Individuality.checkSignedIndividualities2(
                  self: traits,
                  signedTarget: required,
                  matchedFunc: Individuality.isMatchArray,
                  mismatchFunc: Individuality.isPartialMatchArray,
                )
              : Individuality.checkSignedIndividualitiesPartialMatch(
                  selfs: traits,
                  signedTargets: required,
                  matchedFunc: Individuality.isPartialMatchArray,
                  mismatchFunc: Individuality.isMatchArray,
                );
          final reason = 'Required: $required, present: $traits';
          expect(helperResult, expected, reason: reason);

          final battle = BattleData()..niceQuest = QuestPhase();
          final owner = _addEnemy(battle, overrideTarget ? [] : traits);
          if (overrideTarget) _addEnemy(battle, traits);
          final script = <String, dynamic>{
            condition: required,
            if (overrideTarget) 'individualityCondTargetType': BuffConditionTargetType.ptOtherAll.value,
          };
          final buff = _conditionBuff(
            nested
                ? {
                    'INDIVIDUALITIE_MULTI_OR': [script],
                  }
                : script,
          );
          buff.updateActState(battle, owner);
          expect(buff.checkAct(), expected, reason: reason);
        }
      });
    }
  }

  group('checkSignedIndividualities2', () {
    for (final allMatch in [false, true]) {
      final name = allMatch ? 'allMatch' : 'partialMatch';
      final match = allMatch ? Individuality.checkSignedIndivAllMatch : Individuality.checkSignedIndivPartialMatch;
      test('$name null or empty self and target', () {
        const required = [300, 100, -200, -400];
        expect(match(self: null, signedTarget: required), true);
        expect(match(self: [], signedTarget: required), false);
        for (final traits in <List<int>?>[
          null,
          [],
          [100],
        ]) {
          expect(match(self: traits, signedTarget: null), true);
          expect(match(self: traits, signedTarget: []), true);
        }
      });
      test('$name positive, negative and mixed conditions', () {
        for (final (required, traits, partialExpected, allExpected, _, _) in conditionCases) {
          expect(
            match(self: traits, signedTarget: required),
            allMatch ? allExpected : partialExpected,
            reason: 'Required: $required, present: $traits',
          );
        }
      });
    }
    testBuffCondition('INDIVIDUALITIE_AND');
  });

  group('checkSignedIndividualitiesPartialMatch', () {
    test('OR null or empty self and target', () {
      bool matches(List<int>? traits, List<int>? required) => Individuality.checkSignedIndividualitiesPartialMatch(
        selfs: traits,
        signedTargets: required,
        matchedFunc: Individuality.isPartialMatchArray,
        mismatchFunc: Individuality.isMatchArray,
      );
      const required = [300, 100, -200, -400];
      expect(matches(null, required), true);
      expect(matches([], required), false);
      for (final traits in <List<int>?>[
        null,
        [],
        [100],
      ]) {
        expect(matches(traits, null), true);
        expect(matches(traits, []), true);
      }
    });
    testBuffCondition('INDIVIDUALITIE_OR');
  });

  test('signed trait counts require positive matches and exclude negative matches within the range', () {
    bool matches(List<int> traits, List<int> required) => Individuality.checkSignedIndividualitiesCount(
      selfs: traits,
      targets: required,
      matchedFunc: Individuality.isPartialMatchArrayCount,
      mismatchFunc: Individuality.isPartialMatchArrayCount,
      countAbove: 2,
      countBelow: 3,
    );

    expect(matches([200], [-200]), isTrue);
    expect(matches([200, 200], [-200]), isFalse);
    expect(matches([200, 200, 200], [-200]), isFalse);
    expect(matches([200, 200, 200, 200], [-200]), isTrue);
    expect(matches([100, 100, 200], [100, -200]), isTrue);
    expect(matches([100, 100, 200, 200], [100, -200]), isFalse);
    expect(matches([100, 200], [100, -200]), isFalse);
  });

  group('Buff condition state', () {
    test('Buff value conditions use a single operator and threshold', () {
      expect(BuffScript.matchesValueCondition(0, '<=0'), isTrue);
      expect(BuffScript.matchesValueCondition(2, '<2'), isFalse);
      expect(BuffScript.matchesValueCondition(2, '=2'), isTrue);
      expect(BuffScript.matchesValueCondition(2, '<>3'), isTrue);
      expect(BuffScript.matchesValueCondition(2, '!=2'), isFalse);
      expect(BuffScript.matchesValueCondition(5, '>=2/<=5'), isFalse);
      expect(BuffScript.matchesValueCondition(25, '>=2/<=5'), isTrue);
    });

    test('OR checks negative traits separately for each target', () {
      final battle = BattleData()..niceQuest = QuestPhase();
      final owner = _addEnemy(battle, []);
      _addEnemy(battle, [100]);
      _addEnemy(battle, [200]);
      final buff = _conditionBuff({
        'INDIVIDUALITIE_OR': [-100, -200],
        'individualityCondTargetType': BuffConditionTargetType.ptOtherAll.value,
      });

      buff.updateActState(battle, owner);
      expect(buff.checkAct(), isTrue);

      // Both forbidden traits are now present on each target.
      battle.niceQuest = QuestPhase(individuality: [100, 200]);
      buff.updateActState(battle, owner);
      expect(buff.checkAct(), isFalse);
    });

    test('field traits participate in each target check', () {
      final battle = BattleData()..niceQuest = QuestPhase(individuality: [300]);
      final owner = _addEnemy(battle, []);
      _addEnemy(battle, [100]);
      _addEnemy(battle, [200]);

      for (final condition in [
        {
          'INDIVIDUALITIE_OR': [300],
        },
        {
          'INDIVIDUALITIE_AND': [300],
        },
        {'INDIVIDUALITIE': 300},
      ]) {
        final buff = _conditionBuff({
          ...condition,
          'individualityCondTargetType': BuffConditionTargetType.ptOtherAll.value,
          'individualityTargetCount': '=2',
        });

        buff.updateActState(battle, owner);
        expect(buff.checkAct(), isTrue, reason: '$condition');
      }
    });

    test('compares the number of actors that match the condition', () {
      final battle = BattleData()..niceQuest = QuestPhase();
      final owner = _addEnemy(battle, [100]);

      bool matches(String? targetCount) {
        final buff = _conditionBuff({
          'INDIVIDUALITIE': 100,
          'individualityCondTargetType': BuffConditionTargetType.ptOtherAll.value,
          'individualityTargetCount': ?targetCount,
        });
        buff.updateActState(battle, owner);
        return buff.checkAct();
      }

      expect(matches(null), isFalse);
      expect(matches('<=0'), isTrue);
      _addEnemy(battle, [200]);
      expect(matches('<=0'), isTrue);
      _addEnemy(battle, [100]);
      expect(matches(null), isTrue);
      expect(matches('<=0'), isFalse);
      expect(matches('=1'), isTrue);
      expect(matches('>=2'), isFalse);
      _addEnemy(battle, [100]);
      expect(matches('=1'), isFalse);
      expect(matches('>=2'), isTrue);
      expect(matches('!=2'), isFalse);
    });

    for (final overrideTarget in [false, true]) {
      test('MULTI_OR accepts any matching child (overrideTarget=$overrideTarget)', () {
        for (final (_, traits, _, _, _, _) in conditionCases) {
          final battle = BattleData()..niceQuest = QuestPhase();
          final owner = _addEnemy(battle, overrideTarget ? [] : traits);
          if (overrideTarget) _addEnemy(battle, traits);
          final buff = _conditionBuff({
            'INDIVIDUALITIE_MULTI_OR': [
              {
                'INDIVIDUALITIE_AND': [300, -100],
                if (overrideTarget) 'individualityCondTargetType': BuffConditionTargetType.ptOtherAll.value,
              },
              {
                'INDIVIDUALITIE_OR': [200, -400],
                if (overrideTarget) 'individualityCondTargetType': BuffConditionTargetType.ptOtherAll.value,
              },
            ],
          });
          final expected =
              (traits.contains(300) && !traits.contains(100)) || traits.contains(200) || !traits.contains(400);
          buff.updateActState(battle, owner);
          expect(buff.checkAct(), expected, reason: 'Present: $traits');
        }
      });
    }

    test('ExcludeUnSubStateIndiv ignores only irremovable buff traits on self', () {
      final battle = BattleData()..niceQuest = QuestPhase();
      final owner = _addEnemy(battle, []);
      final debuff = BuffData(
        buff: Buff(id: -2, name: '', detail: '', vals: [3005]),
        vals: DataVals({'UnSubState': 1}),
        addOrder: 2,
      );
      owner.addBuff(debuff);
      final normal = _conditionBuff({'INDIVIDUALITIE': 3005});
      final filtered = _conditionBuff({'INDIVIDUALITIE': 3005, 'ExcludeUnSubStateIndiv': 1});
      normal.updateActState(battle, owner);
      filtered.updateActState(battle, owner);
      expect(normal.checkAct(), isTrue);
      expect(filtered.checkAct(), isFalse);

      owner.addBuff(BuffData(buff: debuff.buff, vals: DataVals(), addOrder: 3));
      filtered.updateActState(battle, owner);
      expect(filtered.checkAct(), isTrue);
    });

    test('signed conditions update when buff traits are added or removed', () {
      for (final (condition, expectedStates) in [
        ('INDIVIDUALITIE_AND', [true, false, false, false, true]),
        ('INDIVIDUALITIE_OR', [true, true, true, false, true]),
      ]) {
        final battle = BattleData()..niceQuest = QuestPhase();
        final owner = _addEnemy(battle, []);
        final buff = _conditionBuff({
          condition: [-200, -400],
        });
        const traitChanges = [
          <int>[],
          [200],
          [400],
          [200, 400],
          <int>[],
        ];
        for (final (index, traits) in traitChanges.indexed) {
          owner.battleBuff.originalActiveList.clear();
          if (traits.isNotEmpty) {
            owner.battleBuff.originalActiveList.add(
              BuffData(
                buff: Buff(id: -2, name: '', detail: ''),
                vals: DataVals({'AddIndividualtyList': traits}),
                addOrder: 2,
              ),
            );
          }
          buff.updateActState(battle, owner);
          expect(buff.checkAct(), expectedStates[index], reason: '$condition, buff traits: $traits');
        }
      }
    });
  });
}
