import 'dart:math';

import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/packages/language.dart';
import 'package:chaldea/utils/utils.dart';

import 'report_data.dart';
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
    if (code.length >= 7) return '${code.substring(0, 3)}${'*' * (code.length - 6)}${code.substring(code.length - 3)}';
    if (code.length >= 5) return '${code.substring(0, 2)}${'*' * (code.length - 4)}${code.substring(code.length - 2)}';
    if (code.length >= 2) return '${code[0]}${'*' * (code.length - 1)}';
    return '*' * code.length;
  }
}

class _ReportProjector {
  final FgoAnnualReportData report;
  final Language language;
  final DateTime now;

  _ReportProjector(this.report, this.language, this.now);

  late final _assets = AssetURL(report.region);

  ChaldeaReportViewData project() {
    final user = report.userGame;
    final companions = {
      ?report.mstData.getUserSvt(user.pushUserSvtId),
      ?report.mstData.getUserSvt(user.favoriteUserSvtId),
    };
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
      'svts': companions.map(_companion).toList(),
      if (report.hasSummonData) 'gachas': _gachas(),
      if (report.errors.isNotEmpty) 'warnings': report.errors.map(_warning).toList(),
      'svtCollections': _collections(),
      'bonds': _bonds(),
      'quests': {
        'free': report.mostClearFreeQuests.take(1).map(_quest).toList(),
        'eventFree': report.mostClearEventFreeQuests.take(1).map(_quest).toList(),
        'raid': report.mostClearRaidQuests.take(1).map(_quest).toList(),
        'challengeFail': report.mostChallengeFailQuests.take(1).map(_quest).toList(),
      },
      'items': _items(),
    });
  }

  Map<String, Object?> _warning(ErrorDetail warning) {
    return {
      'type': warning.type.name,
      if (warning.type == .appVer) 'params': {'requiredAppVer': warning.requiredAppVer},
      if (warning.type == .gameData) 'params': {'dataTimestamp': warning.dataTimestamp},
    };
  }

  Map<String, Object?> _master() {
    final user = report.userGame;
    final equipId = report.mstData.userEquip[user.userEquipId]?.equipId ?? 0;
    final assets = (db.gameData.mysticCodes[equipId] ?? db.gameData.mysticCodes[210])?.extraAssets;
    final female = user.genderType == 2;
    final grade = report.mstData.magusGrade;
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
      'equipId': equipId,
      'figure': female ? assets?.masterFigure.female ?? '' : assets?.masterFigure.male ?? '',
      'face': female ? assets?.masterFace.female ?? '' : assets?.masterFace.male ?? '',
      'friendCodeMasked': ChaldeaReportViewData.maskFriendCode(user.friendCode),
      'createdAt': user.createdAt,
      'totalLogin': report.totalLogin,
      'ageDays': user.createdAt > 0 ? max(0, ageDays) : 0,
      'pushUserSvtId': user.pushUserSvtId,
      'favoriteUserSvtId': user.favoriteUserSvtId,
      if (grade != null) 'magusGrade': grade.name,
    };
  }

  Map<String, Object?> _companion(UserServantEntity instance) {
    final id = instance.svtId;
    final svt = db.gameData.servantsById[id];
    final collection = report.mstData.userSvtCollection[id];
    final display = _displayLimit(instance);
    final rarity =
        svt?.getAscended(Servant.dispLimitCountToLimitCount(display), (e) => e.overwriteRarity) ?? svt?.rarity;
    final rarityType =
        (instance.exceedCount > 0 ? (instance.lv >= 120 ? 3 : (instance.lv >= 100 ? 2 : 1)) : 0) +
        (rarity == 0 ? 1 : 0);
    final grand = report.mstData.userSvtGrand.any((entry) => entry.userSvtId == instance.id);
    return {
      'userSvtId': instance.id,
      'svtId': id,
      'lv': instance.lv,
      'tdLv': instance.treasureDeviceLv1,
      'dispLimitCount': display,
      'bondLv': collection?.friendshipRank ?? 0,
      'maxBondLv': collection?.maxFriendshipRank ?? 0,
      'names': _names(svt?.lName),
      'image': _status(id, svt, display),
      if (svt != null && rarity != null) ...{
        'rarityIcon': '${AssetURL.i.publicDir}/CharaGraphOption/rarity${rarity}_$rarityType.png',
        'classIcon': SvtClassX.clsIcon(
          grand ? svt.classId + 10000 : svt.classId,
          instance.exceedCount > 0 ? max(rarity, 5) : rarity,
          null,
          Hosts0.kAtlasAssetHostGlobal,
        ),
      },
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
            'className': group.name,
            'count':
                (report.ownedSvtCollectionByClass[group] ?? 0) +
                (group == SvtClass.EXTRA2 ? report.ownedSvtCollectionByClass[SvtClass.unknown] ?? 0 : 0),
          },
      ],
      'ssrTdLvSum': report.curSsrTdLv,
    };
  }

  Map<String, Object?> _gachas() {
    final rate = report.summonSsrRate.isFinite ? report.summonSsrRate.clamp(0.0, 100.0) : 0.0;
    return {
      'pulls': max(0, report.summonPullCount),
      'ssrs': max(0, report.summonSsrCount),
      'ssrRate': rate,
      'luckyGrade': GachaLuckyGrade.fromRate(rate).name,
      'luckyBagCount': report.luckyBagGachas.length,
      'top': report.mostPullGachas.take(3).map(_gacha).toList(),
      'topThisYear': report.mostPullGachasThisYear.take(3).map(_gacha).toList(),
    };
  }

  Map<String, Object?> _gacha(UserGachaEntity record) {
    final gacha = report.mstGachas[record.gachaId];
    final imageId = gacha?.imageId ?? 0;
    return {
      'gachaId': record.gachaId,
      'num': record.num,
      'imageId': imageId,
      'openedAt': gacha?.openedAt ?? 0,
      'closedAt': gacha?.closedAt ?? 0,
      'name': _text(gacha?.name ?? '#${record.gachaId}'),
      if (imageId > 0) 'banner': _assets.summonBanner(imageId),
    };
  }

  Map<String, Object?> _bonds() {
    final levels = <int, int>{};
    for (final collection in report.ownedSvtCollections.values) {
      levels.update(collection.friendshipRank, (count) => count + 1, ifAbsent: () => 1);
    }
    final ranks = levels.keys.toList()..sort();
    final availableBondEquips = report.ownedSvtReleasedBondEquipIds.toSet();
    final bondCountsByYear = <int, int>{};
    for (final MapEntry(key: year, value: equips) in report.bondEquipHistoryByYear.entries) {
      if (year < 2015) continue;
      final count = equips.where((equip) => availableBondEquips.contains(equip.svtId)).length;
      if (count > 0) bondCountsByYear[year] = count;
    }
    final years = bondCountsByYear.keys.toList()..sort();
    final top = report.bond15SvtCollections.values.toList()
      ..sort((a, b) => b.friendshipRank.compareTo(a.friendshipRank));
    final topIds = top.take(5).map((e) => e.svtId).toSet();
    final instances = <int, UserServantEntity>{};
    for (final instance in report.mstData.userSvtAndStorage) {
      if (topIds.contains(instance.svtId)) instances.putIfAbsent(instance.svtId, () => instance);
    }
    return {
      'byLv': [
        for (final rank in ranks) {'lv': rank, 'count': levels[rank]},
      ],
      'lv10Plus': report.bond10SvtCollections.length,
      'lv15Plus': report.bond15SvtCollections.length,
      'ceThisYear': bondCountsByYear[report.curYear] ?? 0,
      'releasedBondEquipCount': availableBondEquips.length,
      'ceByYear': [
        for (final year in years) {'year': year, 'count': bondCountsByYear[year]!},
      ],
      'svts': [for (final collection in top.take(5)) _bondServant(collection, instances[collection.svtId])],
    };
  }

  Map<String, Object?> _bondServant(UserServantCollectionEntity collection, UserServantEntity? instance) {
    final id = collection.svtId;
    final svt = db.gameData.servantsById[id];
    return {
      'svtId': id,
      'bondLv': collection.friendshipRank,
      'maxBondLv': collection.maxFriendshipRank,
      'names': _names(svt?.lName),
      'image': _status(id, svt, instance == null ? 3 : _displayLimit(instance)),
    };
  }

  Map<String, Object?> _quest(UserQuestStat entry) {
    final quest = entry.quest;
    final (:successNum, :failNum) = entry.userQuest.getSuccessFailedNum(quest);
    final image = quest.spot?.shownImage;
    final translations = quest.lName;
    final names = _names(translations);
    final name = db.settings.locale
        .resolvedPreferredRegions(language.code)
        .map(translations.maybeOf)
        .nonNulls
        .firstWhere((s) => s.trim().isNotEmpty, orElse: () => translations.default_);
    return {
      'questId': quest.id,
      'successNum': successNum,
      'failNum': failNum,
      'name': _text(name),
      if (names.length > 1) 'names': names,
      'spotId': quest.spotId,
      'spotImage': ?image,
    };
  }

  Map<String, Object?> _items() {
    final stock = report.mstData.getItemOrSvtNum;
    return {
      'lantern': {'used': report.usedLanternCount, 'owned': stock(Items.lanternId)},
      'greatLantern': {'used': report.usedGreatLanternCount, 'owned': stock(Items.greatLanternId)},
      'grail': {'used': report.usedGrailCount, 'owned': stock(Items.grailId)},
      'crystal': {
        'usedActive': report.usedCrystalCountActive,
        'usedAppend': report.usedCrystalCountPassive,
        'owned': stock(Items.crystalId),
      },
      'svtAnonymous': {'exchanges': report.usedSvtAnonymousCount, 'owned': stock(Items.svtAnonymousId)},
    };
  }

  String _text(String value) => value.length <= 512 ? value : String.fromCharCodes(value.runes.take(256));
}
