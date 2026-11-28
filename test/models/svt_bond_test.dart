import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/app/modules/servant/tabs/plan_tab.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';

void main() {
  Servant servant(int no, {int maxLevel = kBondLvMax, int rarity = 0}) => Servant(
    id: no,
    collectionNo: no,
    rarity: rarity,
    appendPassive: [],
    bondGrowth: [for (int lv = 1; lv <= maxLevel; lv++) lv * 100],
  );
  final svt = servant(1);

  test('a legacy level survives serialization before bond thresholds load', () {
    final old = SvtStatus.fromJson({'bond': 8});
    old.validate();
    final restored = SvtStatus.fromJson(old.toJson());
    expect(restored.bond, 8);
    expect(restored.bondValue, 0);

    restored.validate(svt);
    expect(restored.bondValue, 800);
    expect(SvtStatus.fromJson(restored.toJson()).bondValue, 800);
  });

  test('validation preserves level before limit and points', () {
    final status = SvtStatus(bond: 8, bondValue: 1600, cur: SvtPlan(bondLimit: 12))..validate(svt);
    expect((status.bond, status.cur.bondLimit, status.bondValue), (8, 10, 800));

    status
      ..bond = 12
      ..bondValue = 1250
      ..validate(svt);
    expect((status.bond, status.cur.bondLimit, status.bondValue), (12, 12, 1200));
  });

  test('a servant with a bond curve can validate points without a collection number', () {
    final status = SvtStatus(bond: 2);
    status.validateBond(Servant(id: 2, appendPassive: [], bondGrowth: [100, 200, 300]));
    expect(status.bondValue, 200);
  });

  test('hitting a threshold allows the current and next limits at the same value', () {
    final status = SvtStatus(bond: 10, bondValue: 1000)..validate(svt);
    expect(svt.bondValueRangeForLimit(10), (min: 0, max: 1000));
    expect(svt.bondValueRangeForLimit(11), (min: 1000, max: 1100));
    expect(status.bondValue, 1000);
    expect(status.bondNext(svt), 100);

    status.cur.bondLimit = 11;
    status.validate(svt);
    expect((status.bond, status.cur.bondLimit, status.bondValue), (10, 11, 1000));
    status.bondValue = 1042;
    status.validate(svt);
    expect(status.bondValue, 1042);
    expect(status.bondNext(svt), 58);
    expect(svt.bondLevelForValue(1100), 11);

    status.cur.bondLimit = 10;
    status.validate(svt);
    expect((status.bond, status.cur.bondLimit, status.bondValue), (10, 10, 1000));
  });

  test('only the highest bond level has zero points to the next level', () {
    final status = SvtStatus(bond: kBondLvMax, bondValue: kBondLvMax * 100)..validate(svt);
    expect(status.bondNext(svt), 0);
    final partial = servant(2, maxLevel: 1);
    expect(SvtStatus(bond: 1, bondValue: 110).bondNext(partial), isNull);
  });

  test('the same points can be at the bond cap or at the start of an unlocked level', () {
    final status = SvtStatus(bond: 10, bondValue: 1000)..validate(svt);
    final collection = UserServantCollectionEntity(friendshipRank: 10, friendship: 1000, friendshipExceedCount: 0);

    expect(status.isReachBondLimit, isTrue);
    expect(collection.isReachBondLimit, isTrue);

    status.cur.bondLimit = 11;
    collection.friendshipExceedCount = 1;
    final progress = svt.getCurLvBondData(status.bond, status.bondValue);
    expect(status.isReachBondLimit, isFalse);
    expect(collection.isReachBondLimit, isFalse);
    expect((progress.elapsed, progress.total, progress.next), (0, 100, 100));
  });

  test('next-level sorting treats non-favorites as zero and keeps unknown favorites last', () {
    final maxed = servant(2);
    final unowned = servant(3);
    final nonFavorite = servant(4);
    final unknown = servant(5, maxLevel: 10);
    final user = User(
      servants: {
        1: SvtStatus(bond: 10, bondValue: 1000, cur: SvtPlan(favorite: true)),
        2: SvtStatus(bond: kBondLvMax, bondValue: kBondLvMax * 100, cur: SvtPlan(favorite: true)),
        4: SvtStatus(bond: 10, bondValue: 1000),
        5: SvtStatus(bond: 10, cur: SvtPlan(favorite: true)),
      },
    );
    int compare(Servant a, Servant b, {bool reversed = false}) =>
        SvtFilterData.compare(a, b, user: user, keys: [SvtCompare.bondNext], reversed: [reversed]);

    expect(compare(maxed, svt), lessThan(0));
    expect(compare(maxed, svt, reversed: true), greaterThan(0));
    expect(compare(svt, unowned), greaterThan(0));
    expect(compare(svt, unowned, reversed: true), lessThan(0));
    expect(compare(svt, nonFavorite), greaterThan(0));
    expect(compare(svt, nonFavorite, reversed: true), lessThan(0));
    expect(compare(svt, unknown), lessThan(0));
    expect(compare(svt, unknown, reversed: true), lessThan(0));
  });

  test('bond and NEXT respect their separate positions in a four-key sort', () {
    final closer = servant(2);
    final rarer = servant(3, rarity: 5);
    final prioritized = servant(4);
    final user = User(
      servants: {
        1: SvtStatus(bond: 10, bondValue: 1000, cur: SvtPlan(favorite: true)),
        2: SvtStatus(bond: 10, bondValue: 1050, cur: SvtPlan(favorite: true, bondLimit: 11)),
        3: SvtStatus(bond: 10, bondValue: 1000, cur: SvtPlan(favorite: true)),
        4: SvtStatus(bond: 10, bondValue: 1000, priority: 2, cur: SvtPlan(favorite: true)),
      },
    );
    int compare(Servant a, Servant b, {bool reverseNext = false}) => SvtFilterData.compare(
      a,
      b,
      user: user,
      keys: [SvtCompare.bondLv, SvtCompare.rarity, SvtCompare.priority, SvtCompare.bondNext],
      reversed: [null, null, null, reverseNext],
    );

    expect(compare(rarer, closer), lessThan(0));
    expect(compare(prioritized, closer), lessThan(0));
    expect(compare(closer, svt), lessThan(0));
    expect(compare(closer, svt, reverseNext: true), greaterThan(0));
  });

  test('a single bond level key gains NEXT as a tie-breaker', () {
    final closer = servant(2);
    final user = User(
      servants: {
        1: SvtStatus(bond: 10, bondValue: 1000, cur: SvtPlan(favorite: true)),
        2: SvtStatus(bond: 10, bondValue: 1050, cur: SvtPlan(favorite: true)),
      },
    );

    expect(SvtFilterData.compare(closer, svt, user: user, keys: [SvtCompare.bondLv]), lessThan(0));
    expect(
      SvtFilterData.compare(
        closer,
        svt,
        user: user,
        keys: [SvtCompare.bondLv, SvtCompare.collectionNo],
        reversed: [null, false],
      ),
      greaterThan(0),
    );
  });

  group('bond plan edits', () {
    const BondPlanValues low = (level: 8, currentLimit: 10, targetLimit: 15, value: 840);
    const BondPlanValues high = (level: 12, currentLimit: 13, targetLimit: 15, value: 1240);

    test('only the exact next threshold within the current limit skips confirmation', () {
      final exact = BondPlan.proposeEdit(svt, low, .value, 900);
      expect(exact.needsConfirmation, isFalse);
      expect(exact.values, (level: 9, currentLimit: 10, targetLimit: 15, value: 900));
      expect(BondPlan.proposeEdit(svt, low, .value, 901).needsConfirmation, isTrue);
      expect(BondPlan.proposeEdit(svt, low, .value, 1000).needsConfirmation, isTrue);
      expect(BondPlan.proposeEdit(svt, low, .value, 700).needsConfirmation, isTrue);

      final capped = (level: 10, currentLimit: 10, targetLimit: 10, value: 1000);
      final crossed = BondPlan.proposeEdit(svt, capped, .value, 1100);
      expect(crossed.needsConfirmation, isTrue);
      expect(crossed.values, (level: 11, currentLimit: 11, targetLimit: 11, value: 1100));
      expect(BondPlan.proposeEdit(svt, capped, .value, 1101).values.currentLimit, 12);
    });

    test('editing the level uses the selected level threshold and preserves compatible limits', () {
      final raised = BondPlan.proposeEdit(svt, low, .level, 9);
      expect(raised.needsConfirmation, isTrue);
      expect(raised.values, (level: 9, currentLimit: 10, targetLimit: 15, value: 900));
      final same = BondPlan.proposeEdit(svt, high, .level, 12);
      expect(same.needsConfirmation, isFalse);
      expect(same.values, high);
    });

    test('editing either limit clamps progress to the nearest valid endpoint', () {
      final raised = BondPlan.proposeEdit(svt, low, .currentLimit, 11);
      expect(raised.needsConfirmation, isTrue);
      expect(raised.values, (level: 10, currentLimit: 11, targetLimit: 15, value: 1000));

      final lowered = BondPlan.proposeEdit(svt, high, .currentLimit, 10);
      expect(lowered.needsConfirmation, isTrue);
      expect(lowered.values, (level: 10, currentLimit: 10, targetLimit: 15, value: 1000));

      final targetLowered = BondPlan.proposeEdit(svt, high, .targetLimit, 12);
      expect(targetLowered.needsConfirmation, isTrue);
      expect(targetLowered.values, (level: 12, currentLimit: 12, targetLimit: 12, value: 1200));
      expect(BondPlan.proposeEdit(svt, high, .targetLimit, 14).needsConfirmation, isFalse);
    });

    test('enhancement proposes only the minimum progress for an actual limit upgrade', () {
      expect(BondPlan.proposeEnhancement(svt, high, 13), isNull);
      expect(BondPlan.proposeEnhancement(svt, low, 11), (level: 10, currentLimit: 11, targetLimit: 15, value: 1000));
      expect(BondPlan.proposeEnhancement(svt, high, 16), (level: 15, currentLimit: 16, targetLimit: 16, value: 1500));
    });
  });
}
