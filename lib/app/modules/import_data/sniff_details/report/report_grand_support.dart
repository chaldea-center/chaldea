import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';

class ReportGrandData {
  final List<UserServantGrandEntity> slots;
  final Map<int, UserServantEntity> _cards;
  final Map<int, UserServantAppendPassiveSkillEntity> _appendUnlocks;
  final Map<int, UserServantAppendPassiveSkillLvEntity> _appendUpgrades;
  final Map<int, UserServantCommandCodeEntity> _servantCodes;
  final Map<int, UserCommandCodeEntity> _codes;

  ReportGrandData._({
    required this.slots,
    required this._cards,
    required this._appendUnlocks,
    required this._appendUpgrades,
    required this._servantCodes,
    required this._codes,
  });

  factory ReportGrandData.read(MasterDataManager data) {
    final slots = data.userSvtGrand.where(ReportGrandSupport._isConfigured).toList();
    final cards = <int, UserServantEntity>{};
    final appendUnlocks = <int, UserServantAppendPassiveSkillEntity>{};
    final appendUpgrades = <int, UserServantAppendPassiveSkillLvEntity>{};
    final servantCodes = <int, UserServantCommandCodeEntity>{};
    final codes = <int, UserCommandCodeEntity>{};
    for (final slot in slots) {
      for (final id in [
        slot.userSvtId,
        slot.equipTarget1?.userSvtId,
        slot.equipTarget2?.userSvtId,
        slot.equipTarget3?.userSvtId,
      ].nonNulls) {
        if (data.getUserSvt(id) case final card?) cards[id] = card;
      }
      if (data.userSvtAppendPassiveSkill[slot.svtId] case final unlocked?) appendUnlocks[slot.svtId] = unlocked;
      if (data.userSvtAppendPassiveSkillLv[slot.userSvtId] case final upgraded?) {
        appendUpgrades[slot.userSvtId] = upgraded;
      }
      if (data.userSvtCommandCode[slot.svtId] case final equipped?) {
        servantCodes[slot.svtId] = equipped;
        for (final id in equipped.userCommandCodeIds) {
          if (data.userCommandCode[id] case final code?) codes[id] = code;
        }
      }
    }
    return ReportGrandData._(
      slots: slots,
      cards: cards,
      appendUnlocks: appendUnlocks,
      appendUpgrades: appendUpgrades,
      servantCodes: servantCodes,
      codes: codes,
    );
  }

  bool hasServant(int userSvtId) => slots.any((slot) => slot.userSvtId == userSvtId);
}

class ReportGrandSupport {
  static const firstGraphId = 10001;
  static const slotCount = 11;

  final int grandGraphId;
  final int grandClassId;
  final int userSvtId;
  final int svtId;
  final String? narrowFigure;
  final int lv;
  final int tdLv;
  final List<int> skillLvs;
  final List<int> appendLvs;
  final int? hp;
  final int? atk;
  final SvtFrameType frameType;
  final List<ReportGrandEquip?> equips;
  final bool equip2SkillChange;
  final List<({int type, int codeId})> commandCards;

  ReportGrandSupport._({
    required this.grandGraphId,
    required this.grandClassId,
    required this.userSvtId,
    required this.svtId,
    required this.narrowFigure,
    required this.lv,
    required this.tdLv,
    required this.skillLvs,
    required this.appendLvs,
    required this.hp,
    required this.atk,
    required this.frameType,
    required this.equips,
    required this.equip2SkillChange,
    required this.commandCards,
  });

  static bool _isConfigured(UserServantGrandEntity slot) =>
      slot.grandGraphId >= firstGraphId &&
      slot.grandGraphId < firstGraphId + slotCount &&
      slot.userSvtId > 0 &&
      slot.svtId > 0;

  static Map<int, ReportGrandSupport> fromData(ReportGrandData data) => {
    for (final slot in data.slots) slot.grandGraphId: _readSlot(data, slot),
  };

  static ReportGrandSupport _readSlot(ReportGrandData data, UserServantGrandEntity slot) {
    final current = data._cards[slot.userSvtId];
    final unit = current?.svtId == slot.svtId ? current : null;
    final svt = db.gameData.servantsById[slot.svtId];
    final grand = db.gameData.grandGraphs[slot.grandGraphId]?.details.firstWhereOrNull(
      (detail) => detail.baseClassId == svt?.classId,
    );
    final equips = [
      for (final target in [slot.equipTarget1, slot.equipTarget2, slot.equipTarget3])
        ReportGrandEquip._read(target, data._cards[target?.userSvtId]),
    ];
    final lv = unit?.lv ?? slot.lv;
    final rarity = svt?.getAscended(unit?.limitCount ?? slot.limitCount, (data) => data.overwriteRarity) ?? svt?.rarity;
    final frameType = lv >= 120
        ? (rarity == 0 ? SvtFrameType.goldBlackGreat : SvtFrameType.goldRedGreat)
        : db.gameData.constData.svtGrailCost[rarity]?[unit?.exceedCount ?? slot.exceedCount]?.frameType ??
              SvtFrameType.goldRed;
    final baseHp = unit?.hp ?? slot.hp;
    final baseAtk = unit?.atk ?? slot.atk;
    final userCodes = data._servantCodes[slot.svtId]?.userCommandCodeIds;
    final serializedCodes = {for (final code in slot.commandCode) code.idx: code.commandCodeId};
    final appendUpgrades = data._appendUpgrades[slot.userSvtId];
    final appendLvs = MasterDataManager.resolveSvtAppendSkillLvs(data._appendUnlocks[slot.svtId], appendUpgrades);
    if (appendUpgrades == null) {
      final snapshot = _snapshotAppendLevels(svt, slot);
      for (final (index, level) in snapshot.indexed) {
        if (level > appendLvs[index]) appendLvs[index] = level;
      }
    }

    // Use the recorded stats and equipped instances. Display forms only affect the art.
    return ReportGrandSupport._(
      grandGraphId: slot.grandGraphId,
      grandClassId: grand?.grandClassId ?? 0,
      userSvtId: slot.userSvtId,
      svtId: slot.svtId,
      narrowFigure: svt == null ? null : _portrait(svt, unit, slot),
      lv: lv,
      tdLv: unit?.treasureDeviceLv1 ?? slot.treasureDeviceLv,
      skillLvs: unit?.skillLvs ?? [slot.skillLv1, slot.skillLv2, slot.skillLv3],
      appendLvs: appendLvs,
      hp: baseHp > 0 && grand != null ? baseHp + grand.adjustHp + Maths.sum(equips.nonNulls.map((eq) => eq._hp)) : null,
      atk: baseAtk > 0 && grand != null
          ? baseAtk + grand.adjustAtk + Maths.sum(equips.nonNulls.map((eq) => eq._atk))
          : null,
      frameType: frameType,
      equips: equips,
      equip2SkillChange: slot.equipTarget2SkillChange > 0,
      commandCards: [
        for (final (index, type) in (svt?.cards ?? const <int>[]).take(5).indexed)
          (
            type: type,
            codeId: userCodes == null
                ? (serializedCodes[index] ?? 0)
                : (data._codes[userCodes.getOrNull(index)]?.commandCodeId ?? 0),
          ),
      ],
    );
  }

  static List<int> _snapshotAppendLevels(Servant? svt, UserServantGrandEntity slot) {
    final levels = {for (final skill in slot.appendPassiveSkill) skill.skillId: skill.skillLv};
    return [
      for (final (index, _) in kAppendSkillNums.indexed)
        levels[svt?.appendPassive.firstWhereOrNull((skill) => skill.num == 100 + index)?.skill.id] ?? 0,
    ];
  }

  static String? _portrait(Servant base, UserServantEntity? unit, UserServantGrandEntity slot) {
    final transformed = (unit?.transformVal ?? 0) > 0 ? base.script?.transformInfo?.saveTransformSvt : null;
    final figure = transformed ?? base;
    final ascension = unit?.limitCount ?? slot.limitCount;
    // A snapshot records the general display stage but lacks the independent card-image setting.
    final storedStage = unit == null
        ? slot.dispLimitCount
        : (transformed == null ? unit.imageLimitCount : unit.imageLimitCount2);
    // Random-selection history lives in the game client. Use the saved card stage for a stable report.
    final defaultStage = const {0: 1, 1: 2, 2: 2, 3: 3, 4: 4}[ascension] ?? ascension;
    final stage = storedStage != null && storedStage > 0 ? storedStage : defaultStage;
    final urls = figure.extraAssets.narrowFigure;
    if (stage > 4) {
      final costume = figure.costume.values.firstWhereOrNull((costume) => costume.id == stage);
      final url = urls.costume?[costume?.battleCharaId];
      if (url != null) return url;
    }

    final imageStage = stage > 4 ? defaultStage : stage;
    return urls.ascension?[imageStage] ?? urls.ascension?.values.firstOrNull;
  }
}

class ReportGrandEquip {
  final int id;
  final int limitCount;
  final int lv;
  final int _hp;
  final int _atk;

  const ReportGrandEquip._(this.id, this.limitCount, this.lv, this._hp, this._atk);

  static ReportGrandEquip? _read(EquipTargetInfo? target, UserServantEntity? current) {
    if (target == null || target.svtId <= 0) return null;
    final unit = current?.svtId == target.svtId ? current : null;
    return ReportGrandEquip._(
      target.svtId,
      unit?.limitCount ?? target.limitCount,
      unit?.lv ?? target.lv,
      unit?.hp ?? target.hp,
      unit?.atk ?? target.atk,
    );
  }
}
