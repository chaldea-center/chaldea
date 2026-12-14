import 'dart:math';

import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/gamedata/mst_tables.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/utils.dart';

import '_base.dart';

class SvtEquipLimitBreakGroup {
  final UserServantEntity target;
  final List<UserServantEntity> copies;
  final List<UserServantEntity> materials;

  SvtEquipLimitBreakGroup({required this.target, required List<UserServantEntity> copies})
    : copies = List.unmodifiable(copies),
      materials = List.unmodifiable(copies.where(_canUseAsMaterial));

  static bool _canUseAsMaterial(UserServantEntity card) => card.limitCount == 0 && card.lv == 1 && !card.isWithdraw();

  int get totalCount => copies.length + 1;
  int get maxMaterialCount => 4 - target.limitCount;

  bool isMaterial(UserServantEntity card) => materials.contains(card);

  List<UserServantEntity> selectedFrom(Set<int> selectedIds) {
    return materials.where((card) => selectedIds.contains(card.id)).take(maxMaterialCount).toList();
  }
}

class FakerRuntimeCombine extends FakerRuntimeBase {
  FakerRuntimeCombine(super.runtime);

  bool isInStorage(UserServantEntity card) => mstData.userSvtStorage.containsKey(card.id);

  int get svtEquipMainRemaining {
    final capacity = mstData.user?.svtEquipKeep ?? runtime.gameData.timerData.constants.maxUserSvtEquip;
    return capacity - mstData.countSvtKeep().svtEquipCount;
  }

  List<int> storageTakeoutIds(Iterable<UserServantEntity> cards) => [
    for (final card in cards)
      if (isInStorage(card)) card.id,
  ];

  Future<void> svtEquipCombine({
    required int targetUserSvtId,
    required List<int> combineMaterials,
    bool limitBreakOnly = false,
  }) async {
    final target = mstData.userSvt[targetUserSvtId];
    final targetCE = target?.dbCE;
    if (target == null) {
      throw SilentException('Unknown target CE userSvtId: $targetUserSvtId');
    }
    final maxLv = target.maxLv;
    if (!limitBreakOnly && maxLv != null && target.lv >= maxLv) {
      throw SilentException('Already max lv $maxLv');
    }
    if (targetCE == null) {
      throw SilentException('Unknown target CE: $targetUserSvtId');
    }
    if (limitBreakOnly &&
        (target.limitCount < 0 ||
            target.limitCount >= 4 ||
            target.isWithdraw() ||
            !target.isLocked() ||
            combineMaterials.isEmpty ||
            combineMaterials.toSet().length != combineMaterials.length ||
            combineMaterials.length > 4 - target.limitCount)) {
      throw SilentException('Invalid limit-break target or material count');
    }
    for (final userSvtId in combineMaterials) {
      if (userSvtId == targetUserSvtId) {
        throw SilentException('Combine material should not be same as target: $userSvtId');
      }
      final userSvt = mstData.userSvt[userSvtId];
      if (userSvt == null) {
        throw SilentException('Unknown material CE userSvtId: $userSvtId');
      }
      final ce = userSvt.dbCE;
      if (ce == null) {
        throw SilentException('Unknown material CE: $userSvtId');
      }
      if (userSvt.isLocked()) {
        throw SilentException('Unlock CE first: $userSvtId');
      }
      if (!limitBreakOnly && userSvt.isChoice()) {
        throw SilentException('CE in choice! $userSvtId');
      }
      if (limitBreakOnly && (userSvt.svtId != target.svtId || !SvtEquipLimitBreakGroup._canUseAsMaterial(userSvt))) {
        throw SilentException('Invalid limit-break material: $userSvtId');
      }
    }
    await agent.servantEquipCombine(baseUserSvtId: targetUserSvtId, materialSvtIds: combineMaterials.toList());
  }

  List<SvtEquipLimitBreakGroup> getSvtEquipLimitBreakGroups({bool includeStorage = false}) {
    final inventoryBySvtId = <int, List<UserServantEntity>>{};
    for (final card in includeStorage ? mstData.userSvtAndStorage : mstData.userSvt) {
      inventoryBySvtId.putIfAbsent(card.svtId, () => []).add(card);
    }
    final ownedMaxLimitSvtIds = mstData.ownedMaxLimitSvtIds;
    final groups = <SvtEquipLimitBreakGroup>[];
    for (final inventory in inventoryBySvtId.values) {
      final ce = inventory.first.dbCE;
      if (ce == null || ce.flags.contains(SvtFlag.svtEquipExp) || ce.rarity < 2 || ce.rarity > 5) continue;
      if (ce.rarity == 3 && ce.obtain == CEObtain.permanent && ownedMaxLimitSvtIds.contains(ce.id)) continue;

      final targets = inventory
          .where((card) => !card.isWithdraw() && card.limitCount >= 0 && card.limitCount < 4)
          .toList();
      targets.sort((a, b) {
        if (a.isLocked() != b.isLocked()) return a.isLocked() ? -1 : 1;
        final limit = b.limitCount.compareTo(a.limitCount);
        if (limit != 0) return limit;
        // main-slot target avoids a storage takeout
        if (isInStorage(a) != isInStorage(b)) return isInStorage(a) ? 1 : -1;
        final level = b.lv.compareTo(a.lv);
        if (level != 0) return level;
        return a.createdAt.compareTo(b.createdAt);
      });
      final target = targets.firstOrNull;
      if (target == null) continue;
      final copies = inventory.where((card) => card.id != target.id).toList();
      copies.sort((a, b) {
        final isMaterialA = SvtEquipLimitBreakGroup._canUseAsMaterial(a);
        final isMaterialB = SvtEquipLimitBreakGroup._canUseAsMaterial(b);
        if (isMaterialA != isMaterialB) return isMaterialA ? -1 : 1;
        // consume main-slot copies first: fewer takeouts are needed
        if (isInStorage(a) != isInStorage(b)) return isInStorage(a) ? 1 : -1;
        if (a.isLocked() != b.isLocked()) return a.isLocked() ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      });
      final group = SvtEquipLimitBreakGroup(target: target, copies: copies);
      if (group.materials.isNotEmpty) groups.add(group);
    }
    groups.sort((a, b) {
      final count = b.materials.length.compareTo(a.materials.length);
      if (count != 0) return count;
      final rarity = (b.target.dbCE?.rarity ?? 0).compareTo(a.target.dbCE?.rarity ?? 0);
      if (rarity != 0) return rarity;
      final limit = b.target.limitCount.compareTo(a.target.limitCount);
      if (limit != 0) return limit;
      final level = b.target.lv.compareTo(a.target.lv);
      return level != 0 ? level : a.target.svtId.compareTo(b.target.svtId);
    });
    return groups;
  }

  Future<void> svtEquipLimitBreak({
    required SvtEquipLimitBreakGroup preview,
    required Set<int> materialIds,
    bool includeStorage = false,
  }) async {
    final current = getSvtEquipLimitBreakGroups(includeStorage: includeStorage)
        .firstWhereOrNull((group) => group.target.svtId == preview.target.svtId);
    if (current == null || current.target.id != preview.target.id) {
      throw SilentException('礼装状态已变化，请刷新后重新选择强化');
    }
    final selected = current.selectedFrom(materialIds);
    if (selected.length != materialIds.length || selected.isEmpty) {
      throw SilentException('强化材料已变化，请刷新后重新选择强化');
    }

    final takeoutIds = storageTakeoutIds([current.target, ...selected]);
    if (takeoutIds.isNotEmpty) {
      final remaining = svtEquipMainRemaining;
      if (takeoutIds.length > remaining) {
        throw SilentException('所持剩余 $remaining，需移出 ${takeoutIds.length} 张');
      }
      await agent.storageTakeout(userSvtIds: takeoutIds);
      runtime.update();
      // verify the move landed: combine would fail on a storage card
      final stuck = takeoutIds
          .where((id) => !mstData.userSvt.containsKey(id) || mstData.userSvtStorage.containsKey(id))
          .toList();
      if (stuck.isNotEmpty) {
        throw SilentException('移出后状态异常: ${stuck.join(", ")}');
      }
    }

    if (!current.target.isLocked()) {
      await agent.cardStatusSync(
        changeUserSvtIds: [current.target.id],
        revokeUserSvtIds: [],
        isStorage: false,
        isLock: true,
        isChoice: false,
      );
      runtime.update();
    }

    final unlockIds = selected.where((card) => card.isLocked()).map((card) => card.id).toList();
    if (unlockIds.isNotEmpty) {
      await agent.cardStatusSync(
        changeUserSvtIds: [],
        revokeUserSvtIds: unlockIds,
        isStorage: false,
        isLock: true,
        isChoice: false,
      );
      runtime.update();
    }

    await svtEquipCombine(
      targetUserSvtId: current.target.id,
      combineMaterials: selected.map((card) => card.id).toList(),
      limitBreakOnly: true,
    );
    runtime.update();
  }

  Future<void> loopSvtEquipCombine([int count = 1]) async {
    final gachaOption = agent.user.gacha;
    runtime.displayToast('Combine Craft Essence ...');
    while (count > 0) {
      final targetCEs = mstData.userSvt.where((userSvt) {
        final ce = db.gameData.craftEssencesById[userSvt.svtId];
        if (ce == null) return false;
        if (!userSvt.isLocked()) return false;
        final maxLv = userSvt.maxLv;
        if (maxLv == null || userSvt.lv >= maxLv - 1) return false;
        if (gachaOption.ceEnhanceBaseUserSvtIds.contains(userSvt.id)) return true;
        if (gachaOption.ceEnhanceBaseSvtIds.contains(userSvt.svtId)) {
          return userSvt.limitCount == 4;
        }
        return false;
      }).toList();
      if (targetCEs.isEmpty) {
        throw SilentException('No valid Target Craft Essence');
      }
      targetCEs.sort2((e) => e.lv);
      final targetCE = targetCEs.first;
      List<UserServantEntity> combineMaterialCEs = getMaterialSvtEquips(
        baseUserSvtId: targetCE.id,
        includeExp3: gachaOption.feedExp3,
        includeExp4: gachaOption.feedExp4,
      );
      if (combineMaterialCEs.isEmpty) {
        runtime.update();
        return;
      }
      await agent.servantEquipCombine(
        baseUserSvtId: targetCE.id,
        materialSvtIds: combineMaterialCEs.map((e) => e.id).toList(),
      );
      count -= 1;
      runtime.agentData.gachaResultStat.lastEnhanceBaseCE = targetCE;
      runtime.agentData.gachaResultStat.lastEnhanceMaterialCEs = combineMaterialCEs.toList();
      runtime.agentData.gachaResultStat.lastEnhanceMaterialCEs.sort((a, b) => CraftFilterData.compare(a.dbCE, b.dbCE));
      runtime.update();
    }
  }

  List<UserServantEntity> getMaterialSvtEquips({
    int baseUserSvtId = 0,
    bool includeExp3 = false,
    bool includeExp4 = false,
  }) {
    const minExpCopies = 3;
    final ownedMaxLimitSvtIds = mstData.ownedMaxLimitSvtIds;
    final remainingExpCopies = <int, int>{};
    for (final card in mstData.userSvtAndStorage) {
      final ce = card.dbCE;
      if (ce == null || !ce.flags.contains(SvtFlag.svtEquipExp)) continue;
      remainingExpCopies.update(card.svtId, (count) => count + 1, ifAbsent: () => 1);
    }

    final candidates = mstData.userSvt.where((userSvt) {
      if (userSvt.id == baseUserSvtId) return false;
      final ce = db.gameData.craftEssencesById[userSvt.svtId];
      if (ce == null || userSvt.isLocked() || userSvt.isChoice() || userSvt.lv != 1) return false;
      final isExp = ce.flags.contains(SvtFlag.svtEquipExp);
      if (!isExp) {
        if (userSvt.limitCount != 0) return false;
        final requiresMaxLimitCopy = ce.rarity != 1 && ce.rarity != 2;
        if (requiresMaxLimitCopy && !ownedMaxLimitSvtIds.contains(userSvt.svtId)) return false;
      }
      if (ce.rarity > 4) {
        return false;
      } else if (ce.rarity == 4) {
        return includeExp4 && isExp;
      } else if (ce.rarity == 3) {
        if (isExp) {
          return includeExp3;
        }
        return ce.obtain == CEObtain.permanent;
      } else {
        if (ce.collectionNo <= 10) return false; // won't in FP gacha
        return true;
      }
    }).toList();
    candidates.sort2((e) => -e.createdAt);

    final materials = <UserServantEntity>[];
    for (final card in candidates) {
      final remaining = remainingExpCopies[card.svtId];
      if (remaining != null) {
        if (remaining <= minExpCopies) continue;
        remainingExpCopies[card.svtId] = remaining - 1;
      }
      materials.add(card);
      if (materials.length == 20) break;
    }
    return materials;
  }

  //
  Future<void> svtCombine({int? loopCount}) async {
    final options = agent.user.svtCombine;
    while ((loopCount ?? options.loopCount) > 0) {
      final UserServantEntity? baseUserSvt = mstData.userSvt[options.baseUserSvtId];
      if (baseUserSvt == null) throw SilentException('user svt ${options.baseUserSvtId} not found');
      final baseSvt = baseUserSvt.dbSvt;
      if (baseSvt == null) throw SilentException('svt ${baseUserSvt.svtId} not found');
      if (baseSvt.rarity == 0 ||
          !const [SvtType.normal, SvtType.heroine].contains(baseSvt.type) ||
          baseSvt.collectionNo == 0) {
        throw SilentException('Invalid base svt');
      }
      final maxLv = baseUserSvt.maxLv;
      if (maxLv == null || baseUserSvt.lv >= maxLv) {
        throw SilentException('Lv.${baseUserSvt.lv}>=maxLv $maxLv');
      }
      bool isSameClass(int classId) => classId != SvtClass.ALL.value && classId == baseSvt.classId;
      bool getsClassBonus(int classId) => classId == SvtClass.ALL.value || isSameClass(classId);
      final classBonusFilter = options.svtMaterialClassBonus;

      List<UserServantEntity> candidateMaterialSvts = mstData.userSvt.where((userSvt) {
        final svt = userSvt.dbEntity;
        if (svt == null || svt.type != SvtType.combineMaterial) return false;
        if (userSvt.isLocked() || userSvt.lv != 1) return false;
        if (!options.svtMaterialRarities.contains(svt.rarity)) return false;
        return classBonusFilter == null || classBonusFilter == getsClassBonus(svt.classId);
      }).toList();
      candidateMaterialSvts.sortByList((userSvt) {
        final svt = userSvt.dbEntity!;
        return [isSameClass(svt.classId) ? 0 : 1, svt.rarity];
      });

      List<int> materialSvtIds = [];
      final curLvExp = baseSvt.expGrowth.getOrNull(baseUserSvt.lv - 1),
          nextAsenExp = baseSvt.expGrowth.getOrNull((baseUserSvt.maxLv ?? baseSvt.lvMax) - 1);
      if (curLvExp == null || nextAsenExp == null || curLvExp >= nextAsenExp || curLvExp > baseUserSvt.exp) {
        throw SilentException('no valid exp data found: $curLvExp <= ${baseUserSvt.exp} <= $nextAsenExp');
      }
      int needExp = nextAsenExp - baseUserSvt.exp;
      int totalGetExp = 0, totalUseQp = 0;
      for (final userSvt in candidateMaterialSvts) {
        final svt = userSvt.dbEntity!;
        final classMultiplier = getsClassBonus(svt.classId) ? 1.2 : 1;
        int getExp = (1000 * pow(3, svt.rarity - 1) * classMultiplier).round();
        int useQp = ((100 + (baseUserSvt.lv - 1) * 30) * ([1, 1.5, 2, 4, 6][baseSvt.rarity - 1])).round();
        if (totalGetExp >= needExp || materialSvtIds.length >= options.maxMaterialCount) break;
        if (options.doubleExp) getExp *= 2;
        totalGetExp += getExp;
        totalUseQp += useQp;
        materialSvtIds.add(userSvt.id);
      }

      if (materialSvtIds.isEmpty) {
        throw SilentException('No valid 种火 found');
      }

      await agent.servantCombine(
        baseUserSvtId: options.baseUserSvtId,
        materialSvtIds: materialSvtIds,
        useQp: totalUseQp,
        getExp: totalGetExp,
      );
      if (loopCount != null) {
        loopCount -= 1;
      } else {
        options.loopCount -= 1;
      }
      runtime.update();
    }
  }

  Future<void> svtStatusUp() async {
    final options = agent.user.svtCombine;
    final UserServantEntity? baseUserSvt = mstData.userSvt[options.baseUserSvtId];
    if (baseUserSvt == null) throw SilentException('user svt ${options.baseUserSvtId} not found');
    final svt = baseUserSvt.dbSvt;
    if (svt == null) throw SilentException('svt ${baseUserSvt.svtId} not found');
    int needHpAdjust = max(0, 100 - baseUserSvt.adjustHp), needAtkAdjust = max(0, 100 - baseUserSvt.adjustAtk);
    if (needHpAdjust <= 0 && needAtkAdjust <= 0) throw SilentException('Already fou3 max');

    List<UserServantEntity> candidateMaterialSvts = mstData.userSvt.where((userSvt) {
      final fouSvt = userSvt.dbEntity;
      if (fouSvt == null || fouSvt.type != SvtType.statusUp) return false;
      if (userSvt.isLocked() || userSvt.lv != 1) return false;
      if (fouSvt.rarity > 3) return false;
      if (!options.svtMaterialRarities.contains(fouSvt.rarity)) return false;
      if (fouSvt.classId != SvtClass.ALL.value && fouSvt.classId != svt.classId) return false;
      return true;
    }).toList();
    candidateMaterialSvts.sortByList((e) => [e.dbEntity?.rarity ?? 999, -e.createdAt]);

    List<int> materialUserSvtIds = [];
    int totalUseQp = 0;
    for (final userSvt in candidateMaterialSvts) {
      if (materialUserSvtIds.length >= options.maxMaterialCount) break;
      if (needHpAdjust <= 0 && needAtkAdjust <= 0) break;
      final fouSvt = userSvt.dbEntity!;
      bool isAddHp = userSvt.svtId ~/ 100000 == 95, isAddAtk = userSvt.svtId ~/ 100000 == 96;
      int addValue = const {1: 1, 2: 2, 3: 5, 4: 2, 5: 10}[fouSvt.rarity]!;
      int useQp = ((100 + (baseUserSvt.lv - 1) * 30) * ([1, 1.5, 2, 4, 6][svt.rarity - 1])).round();
      if (isAddHp && needHpAdjust > 0) {
        materialUserSvtIds.add(userSvt.id);
        needHpAdjust -= addValue;
        totalUseQp += useQp;
      } else if (isAddAtk && needAtkAdjust > 0) {
        materialUserSvtIds.add(userSvt.id);
        needAtkAdjust -= addValue;
        totalUseQp += useQp;
      }
    }

    if (materialUserSvtIds.isEmpty) {
      throw SilentException('No valid foukun found');
    }

    await agent.servantCombine(
      baseUserSvtId: options.baseUserSvtId,
      materialSvtIds: materialUserSvtIds,
      useQp: totalUseQp,
      getExp: 10 * materialUserSvtIds.length,
    );
    runtime.update();
  }
}
