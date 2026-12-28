import 'dart:math';

import 'package:chaldea/models/gamedata/mst_tables.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/packages/language.dart';
import 'package:chaldea/utils/utils.dart';

import 'report_data.dart';
import 'report_grand_support.dart';
import 'report_share_codec.dart';

class ChaldeaReportViewData {
  final Map<String, Object?> _json;

  ChaldeaReportViewData._(this._json);

  factory ChaldeaReportViewData.fromReport(FgoAnnualReportData report, {Language? language, DateTime? now}) {
    final blockers = FgoAnnualReportData.blockingReasons(report.region);
    if (blockers.isNotEmpty) throw StateError(blockers.join('\n'));
    language ??= Language.current;
    if (!Language.officialLanguages.contains(language)) language = Language.en;
    return _ReportProjector(report, language, now ?? DateTime.now()).project();
  }

  Map<String, Object?> toJson() => _json;

  Uri shareUri() => ReportShareCodec.encode(_json, Uri.parse(ChaldeaUrl.app(ReportShareCodec.path)));

  static String maskFriendCode(String code) {
    const mask = '∗';
    if (code.length >= 7) return '${code.substring(0, 3)}${mask * (code.length - 6)}${code.substring(code.length - 3)}';
    if (code.length >= 5) return '${code.substring(0, 2)}${mask * (code.length - 4)}${code.substring(code.length - 2)}';
    if (code.length >= 2) return '${code[0]}${mask * (code.length - 1)}';
    return mask * code.length;
  }
}

class _ReportProjector {
  static final _materialIconPath = RegExp(r'/Items/([0-9]+)(?:_bordered)?\.png$');

  final FgoAnnualReportData report;
  final Language language;
  final DateTime now;

  _ReportProjector(this.report, this.language, this.now);

  late final _assets = AssetURL(report.region);

  ChaldeaReportViewData project() {
    final grandSupports = ReportGrandSupport.fromData(report.grand).values;
    final grandBattleClearCounts = report.grandBattleClearCounts;
    return ChaldeaReportViewData._({
      'v': ReportShareCodec.version,
      'page': ReportShareCodec.page,
      'lang': language.code,
      'region': report.region.name,
      'curYear': report.curYear,
      'build': {
        'appVer': AppInfo.versionString,
        'buildNumber': AppInfo.buildNumber,
        'generatedAt': now.timestamp,
        'serverTime': report.serverTime?.timestamp,
      },
      'master': _master(),
      'svts': [
        for (final (:svt, :collection) in report.companions)
          _companion(svt, collection, isGrand: report.grand.hasServant(svt.id)),
      ],
      if (grandSupports.isNotEmpty) 'grandSupports': grandSupports.map(_grandSupport).toList(),
      if (report.hasSummonData) 'gachas': _gachas(),
      if (report.errors.isNotEmpty) 'warnings': report.errors.map(_warning).toList(),
      'svtCollections': _collections(),
      'bonds': _bonds(),
      'quests': {
        'free': report.mostClearFreeQuests.take(1).map(_quest).toList(),
        'eventFree': report.mostClearEventFreeQuests.take(1).map(_quest).toList(),
        'raid': report.mostClearRaidQuests.take(1).map(_quest).toList(),
        'challengeFail': report.mostChallengeFailQuests.take(1).map(_quest).toList(),
        if (report.part2FinalChapterRaids.any((raid) => raid.clearNum > 0))
          'part2FinalChapterRaids': [
            for (final raid in report.part2FinalChapterRaids)
              {'raidDay': raid.raidDay, 'clearNum': raid.clearNum, 'classId': raid.classId},
          ],
        if (grandBattleClearCounts.values.any((count) => count > 0))
          'grandBattles': [
            for (final MapEntry(key: warId, value: (:cls, :kind)) in FgoAnnualReportData.grandBattleWars.entries)
              if (grandBattleClearCounts[warId] case final clearNum?
                  when kind == FgoAnnualReportData.grandDuelKind || clearNum > 0)
                {'warId': warId, 'clearNum': clearNum, 'classId': cls.value, 'kind': kind},
          ],
      },
      'items': _items(),
    });
  }

  Map<String, Object?> _grandSupport(ReportGrandSupport slot) => {
    'grandGraphId': slot.grandGraphId,
    'grandClassId': slot.grandClassId,
    'frameType': slot.frameType.index,
    if (slot.equip2SkillChange && slot.equips[1] != null) 'equip2SkillChange': true,
    'svt': {
      'userSvtId': slot.userSvtId,
      'svtId': slot.svtId,
      'narrowFigure': ?slot.narrowFigure,
      'lv': slot.lv,
      'tdLv': slot.tdLv,
      'hp': slot.hp,
      'atk': slot.atk,
      'skillLvs': slot.skillLvs,
      'appendLvs': slot.appendLvs,
    },
    'equips': [
      for (final equip in slot.equips)
        if (equip == null) null else {'equipId': equip.id, 'limitCount': equip.limitCount, 'lv': equip.lv},
    ],
  };

  Map<String, Object?> _warning(ErrorDetail warning) {
    return {
      'type': warning.type.name,
      if (warning.type == .appVer) 'params': {'requiredAppVer': warning.requiredAppVer},
      if (warning.type == .gameData) 'params': {'dataTimestamp': warning.dataTimestamp},
      if (warning.type == .unknownGacha) 'params': {'count': report.unknownGachaCount},
    };
  }

  Map<String, Object?> _master() {
    final user = report.userGame;
    final assets =
        (db.gameData.mysticCodes[report.masterEquip?.equipId ?? 0] ?? db.gameData.mysticCodes[210])?.extraAssets;
    final female = user.genderType == 2;
    final grade = report.magusGrade;
    final created = report.region.getDateTimeByOffset(user.createdAt);
    final today = report.region.getDateTimeByOffset(now.timestamp);
    final ageDays = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(created.year, created.month, created.day)).inDays;
    return {
      'name': _text(user.displayName),
      'gender': user.genderType,
      'lv': user.lv,
      'figure': female ? assets?.masterFigure.female ?? '' : assets?.masterFigure.male ?? '',
      'face': female ? assets?.masterFace.female ?? '' : assets?.masterFace.male ?? '',
      'friendCodeMasked': ChaldeaReportViewData.maskFriendCode(user.friendCode),
      'createdAt': user.createdAt,
      'totalLogin': report.totalLogin,
      'ageDays': user.createdAt > 0 ? max(0, ageDays) : 0,
      'stone': report.stoneCount,
      'quartzFragment': report.quartzFragmentCount,
      'summonTicket': report.summonTicketCount,
      'pushUserSvtId': user.pushUserSvtId,
      'favoriteUserSvtId': user.favoriteUserSvtId,
      if (grade != null) 'magusGrade': grade.name,
    };
  }

  Map<String, Object?> _companion(
    UserServantEntity instance,
    UserServantCollectionEntity? collection, {
    required bool isGrand,
  }) {
    final id = instance.svtId;
    final svt = db.gameData.servantsById[id];
    final display = _displayLimit(instance);
    final rarity =
        svt?.getAscended(Servant.dispLimitCountToLimitCount(display), (e) => e.overwriteRarity) ?? svt?.rarity;
    final rarityType =
        (instance.exceedCount > 0 ? (instance.lv >= 120 ? 3 : (instance.lv >= 100 ? 2 : 1)) : 0) +
        (rarity == 0 ? 1 : 0);
    return {
      'userSvtId': instance.id,
      'svtId': id,
      'lv': instance.lv,
      'tdLv': instance.treasureDeviceLv1,
      'dispLimitCount': display,
      'bondLv': collection?.friendshipRank ?? 0,
      'maxBondLv': collection?.maxFriendshipRank ?? 0,
      'image': _status(id, svt, display),
      if (svt != null && rarity != null) ...{
        'rarityIcon': '${AssetURL.i.publicDir}/CharaGraphOption/rarity${rarity}_$rarityType.png',
        'classIcon': SvtClassX.clsIcon(
          isGrand ? svt.classId + 10000 : svt.classId,
          instance.exceedCount > 0 ? max(rarity, 5) : rarity,
          null,
          Hosts0.kAtlasAssetHostGlobal,
        ),
      },
      'names': _names(svt?.lName),
    };
  }

  Map<String, String> _names(Transl<String, String>? names) {
    if (names == null) return {};
    return {
      'ja': _text(names.jp),
      for (final region in Region.values.skip(1))
        if (names.maybeOf(region) case final String name when name.trim().isNotEmpty) region.language.code: _text(name),
    };
  }

  int _displayLimit(UserServantEntity instance) =>
      instance.transformVal == 1 ? instance.dispLimitCount2 ?? instance.dispLimitCount : instance.dispLimitCount;

  String _status(int id, Servant? svt, int display) {
    final status = svt?.extraAssets.status;
    final charaId = display > 10 ? svt?.costume.values.firstWhereOrNull((e) => e.id == display)?.battleCharaId : null;
    return status?.ascension?[display] ??
        status?.costume?[display] ??
        status?.costume?[charaId] ??
        _assets.status(id, 3);
  }

  Map<String, Object?> _collections() {
    final rarities = {...report.regionReleasedPlayableSvtCountByRarity.keys, ...report.ownedSvtCollectionByRarity.keys};
    final sorted = rarities.toList()..sort((a, b) => b.compareTo(a));
    return {
      'owned': report.ownedSvtCollections.length,
      'released': report.regionReleasedPlayableSvtIds.length,
      'ssrTdLvSum': report.curSsrTdLv,
      'lv100': report.ownedLv100Count,
      'lv120': report.ownedLv120Count,
      'skillActive10': report.owned310Count,
      'skillAll10': report.owned810Count,
      'skillActive9': report.owned999Count,
      'skillAll9': report.owned999AppendCount,
      'byRarity': [
        for (final rarity in sorted)
          {
            'rarity': rarity,
            'owned': report.ownedSvtCollectionByRarity[rarity] ?? 0,
            'released': report.regionReleasedPlayableSvtCountByRarity[rarity] ?? 0,
          },
      ],
      'byClass': [
        for (final group in FgoAnnualReportData.kSvtClassGroup)
          {
            'classId': group.value,
            'owned': _classCount(report.ownedSvtCollectionByClass, group),
            'released': _classCount(report.regionReleasedPlayableSvtCountByClass, group),
          },
      ],
    };
  }

  int _classCount(Map<SvtClass, int> counts, SvtClass group) {
    final count = counts[group] ?? 0;
    return group == SvtClass.EXTRA2 ? count + (counts[SvtClass.unknown] ?? 0) : count;
  }

  Map<String, Object?> _gachas() {
    return {
      'pulls': report.totalSummonPullCount,
      'ssrs': report.totalSummonSsrCount,
      if (report.summonRatePullCount > 0) 'ssrRate': report.summonSsrRate,
      'luckyGrade': report.errors.any((error) => error.type == .gacha) ? 'unknown' : report.luckyGrade.name,
      'luckyBagCount': report.luckyBagCount,
      'friendPulls': report.friendPullCount,
      'limitedPulls': report.limitedPullCount,
      'storyPulls': report.storyPullCount,
      'unknownPulls': report.unknownPullCount,
      if (report.estimatedStoryPullCount > 0) 'estimatedStoryPulls': report.estimatedStoryPullCount,
      'top': report.mostPullGachas.take(3).map(_gacha).toList(),
      'topThisYear': report.mostPullGachasThisYear.take(3).map(_gacha).toList(),
    };
  }

  Map<String, Object?> _gacha(UserGachaEntity record) {
    final gacha = report.mstGachas[record.gachaId];
    return {
      'gachaId': record.gachaId,
      'pulls': record.num,
      'imageId': gacha?.imageId ?? 0,
      'openedAt': gacha?.openedAt ?? 0,
      'closedAt': gacha?.closedAt ?? 0,
      'name': _text(gacha?.name ?? '#${record.gachaId}'),
    };
  }

  Map<String, Object?> _bonds() {
    final levels = report.ownedBondCountsByLevel;
    final ranks = levels.keys.toList()..sort();
    final bondCountsByYear = report.contractedBondEquipCountsByYear;
    final years = bondCountsByYear.keys.where((year) => year >= 2015 && bondCountsByYear[year]! > 0).toList()..sort();
    return {
      'lv10Plus': report.bond10SvtCollections.length,
      'lv15Plus': report.bond15SvtCollections.length,
      'releasedCeCount': report.ownedSvtReleasedBondEquipIds.length,
      'byLv': {for (final rank in ranks) '$rank': levels[rank]!},
      'ceByYear': {for (final year in years) '$year': bondCountsByYear[year]!},
    };
  }

  Map<String, Object?> _quest(UserQuestStat entry) {
    final quest = entry.quest;
    final (:successNum, :failNum) = entry.userQuest.getSuccessFailedNum(quest);
    final image = quest.spot?.shownImage;
    return {
      'questId': quest.id,
      'successNum': successNum,
      'failNum': failNum,
      'spotId': quest.spotId,
      'spotImage': ?image,
      'names': _names(quest.lName),
    };
  }

  Map<String, Object?> _items() {
    final stock = report.ownedItemCount;
    return {
      'byId': {
        Items.qpId.toString(): {'owned': stock(Items.qpId), 'used': report.consumedQp},
        Items.lanternId.toString(): {'owned': stock(Items.lanternId), 'used': report.usedLanternCount},
        Items.greatLanternId.toString(): {'owned': stock(Items.greatLanternId), 'used': report.usedGreatLanternCount},
        Items.grailId.toString(): {'owned': stock(Items.grailId), 'used': report.usedGrailCount},
      },
      'crystal': {
        'usedActive': report.usedCrystalCountActive,
        'usedAppend': report.usedCrystalCountPassive,
        'owned': stock(Items.crystalId),
      },
      'svtAnonymous': {'exchanges': report.usedSvtAnonymousCount, 'owned': stock(Items.svtAnonymousId)},
      'consumedTop': {
        for (final bgType in [ItemBGType.gold, ItemBGType.silver, ItemBGType.bronze])
          bgType.name: [
            for (final (itemId, count) in report.consumedTopItems[bgType] ?? const <(int, int)>[])
              {'itemId': itemId, 'count': count, 'iconId': ?_materialIconId(itemId)},
          ],
      },
    };
  }

  int? _materialIconId(int itemId) {
    final icon = Item.getIcon(itemId, bordered: false);
    final path = icon == null ? null : Uri.tryParse(icon)?.path;
    return path == null ? null : int.tryParse(_materialIconPath.firstMatch(path)?.group(1) ?? '');
  }

  String _text(String value) => value.length <= 512 ? value : String.fromCharCodes(value.runes.take(256));
}
