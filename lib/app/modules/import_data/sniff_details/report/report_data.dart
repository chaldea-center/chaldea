import 'dart:math';

import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/app/faker/runtime.dart';
import 'package:chaldea/app/tools/item_center.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';

import 'report_grand_support.dart';

typedef UserQuestStat = ({UserQuestEntity userQuest, Quest quest, int count});

enum ErrorType { appVer, gameData, gacha, shop, unknownGacha }

class ErrorDetail {
  final ErrorType type;
  final String? requiredAppVer;
  final int? dataTimestamp;

  const ErrorDetail(this.type, {this.requiredAppVer, this.dataTimestamp});

  String get message => switch (type) {
    .appVer => S.current.chaldea_report_warning_app_version(requiredAppVer!),
    .gameData => S.current.chaldea_report_warning_game_data(dataTimestamp!.sec2date().toDateString()),
    .gacha => S.current.chaldea_report_warning_gacha,
    .shop => S.current.chaldea_report_warning_shop,
    .unknownGacha => S.current.chaldea_report_warning_unknown_gacha,
  };
}

class FgoAnnualReportData {
  final MasterDataManager mstData;
  final Region region;
  DateTime? serverTime;
  final UserGameEntity userGame;
  final UserEquipEntity? masterEquip;
  final MagusGrade? magusGrade;
  final List<({UserServantEntity svt, UserServantCollectionEntity? collection})> companions;
  final ReportGrandData grand;
  final Map<int, int> _ownedItemCounts;

  List<ErrorDetail> errors = [];

  DateTime createdAt = DateTime.now();
  int curYear = DateTime.now().year;
  String? avatarUrl; // custom url or base64 string
  int totalLogin = 0;

  // svt stat
  static const List<SvtClass> kSvtClassGroup = [...SvtClassX.regular, SvtClass.EXTRA1, SvtClass.EXTRA2];
  List<int> regionReleasedPlayableSvtIds = [];
  Map<int, int> regionReleasedPlayableSvtCountByRarity = {};
  Map<SvtClass, int> regionReleasedPlayableSvtCountByClass = {};
  Map<int, UserServantCollectionEntity> ownedSvtCollections = {};
  Map<SvtClass, int> ownedSvtCollectionByClass = {};
  Map<int, int> ownedSvtCollectionByRarity = {};
  int curSsrTdLv = 0;

  // bond
  List<int> regionReleasedBondEquipIds = [];
  Map<int, UserServantCollectionEntity> bond10SvtCollections = {};
  Map<int, UserServantCollectionEntity> bond15SvtCollections = {};
  Map<int, List<UserServantEntity>> bondEquipHistoryByYear = {};
  List<int> get ownedSvtReleasedBondEquipIds {
    List<int> _mineReleasedBondEquipIds = [
      for (final equipId in regionReleasedBondEquipIds)
        if (ownedSvtCollections.containsKey(db.gameData.craftEssencesById[equipId]?.bondEquipOwner)) equipId,
    ];
    return _mineReleasedBondEquipIds;
  }

  Map<int, int> get ownedBondCountsByLevel {
    final counts = <int, int>{};
    for (final collection in ownedSvtCollections.values) {
      counts.addNum(collection.friendshipRank, 1);
    }
    return counts;
  }

  Map<int, int> get contractedBondEquipCountsByYear {
    final eligibleEquipIds = ownedSvtReleasedBondEquipIds.toSet();
    return bondEquipHistoryByYear.map(
      (year, equips) => MapEntry(year, equips.where((equip) => eligibleEquipIds.contains(equip.svtId)).length),
    );
  }

  // cultivation milestones
  int ownedLv100Count = 0;
  int ownedLv120Count = 0;
  int owned310Count = 0;
  int owned810Count = 0;
  int owned999Count = 0;
  int owned999AppendCount = 0;

  // theoretically consumed materials (empty plan -> current), top 3 per rarity
  Map<ItemBGType, List<(int itemId, int count)>> consumedTopItems = {};
  int consumedQp = 0;

  // master currency holdings
  int stoneCount = 0;
  int quartzFragmentCount = 0;
  int summonTicketCount = 0;

  // summon
  Map<int, MstGacha> mstGachas = {};
  Map<int, MstShop> mstShops = {};
  Map<int, UserGachaEntity> userStoneGachas = {};
  List<UserGachaEntity> luckyBagGachas = [];
  bool get hasSummonData =>
      friendPullCount > 0 ||
      userStoneGachas.isNotEmpty ||
      mstGachas.isNotEmpty ||
      !errors.any((error) => error.type == .gacha);
  int friendPullCount = 0;
  int storyPullCount = 0;
  int estimatedStoryPullCount = 0;
  int unknownPullCount = 0;
  int unknownGachaCount = 0;
  int totalSummonSsrCount = 0;
  int totalSummonPullCount = 0;
  int get luckyBagCount => luckyBagGachas.length;
  int get limitedPullCount => totalSummonPullCount - storyPullCount - unknownPullCount;
  int get summonRateSsrCount => max(0, totalSummonSsrCount - luckyBagCount);
  int get summonRatePullCount => max(0, totalSummonPullCount - luckyBagCount);
  double get summonSsrRate => calculateSummonSsrRate(ssrCount: summonRateSsrCount, pullCount: summonRatePullCount);

  // Round before grading so the displayed rate and the lucky grade cannot disagree
  // for values on opposite sides of a threshold that format to the same two digits.
  static double calculateSummonSsrRate({required int ssrCount, required int pullCount}) {
    if (pullCount <= 0) return 0.0;
    final rate = ssrCount / pullCount * 100;
    return double.parse(rate.clamp(0.0, 100.0).toStringAsFixed(2));
  }

  GachaLuckyGrade get luckyGrade => GachaLuckyGrade.fromRate(summonSsrRate);
  String summonComment = ""; // rand
  List<UserGachaEntity> mostPullGachas = [];
  List<UserGachaEntity> mostPullGachasThisYear = [];

  // quests
  static const int kMaxQuestCount = 100;
  static const grandDuelKind = 'grand-duel';
  static const grandSubstituteKind = 'grand-substitute';
  static const grandBattleWars = {
    8396: (cls: SvtClass.saber, kind: grandDuelKind),
    8406: (cls: SvtClass.archer, kind: grandDuelKind),
    8399: (cls: SvtClass.lancer, kind: grandDuelKind),
    8404: (cls: SvtClass.rider, kind: grandDuelKind),
    8407: (cls: SvtClass.caster, kind: grandDuelKind),
    8405: (cls: SvtClass.assassin, kind: grandDuelKind),
    8398: (cls: SvtClass.berserker, kind: grandDuelKind),
    8402: (cls: SvtClass.EXTRA1, kind: grandDuelKind),
    8403: (cls: SvtClass.EXTRA2, kind: grandDuelKind),
    8413: (cls: SvtClass.EXTRA, kind: grandSubstituteKind),
  };
  final Map<int, int> grandBattleClearCounts;
  final List<({int raidDay, int clearNum, int classId})> part2FinalChapterRaids;
  List<UserQuestStat> mostClearFreeQuests = [];
  List<UserQuestStat> mostClearEventFreeQuests = [];
  List<UserQuestStat> mostClearRaidQuests = [];
  List<UserQuestStat> mostChallengeFailQuests = [];

  // misc
  List<UserServantCollectionEntity> usedLanternSvt = [];
  int get usedLanternCount => Maths.sum(usedLanternSvt.map((e) => e.usedLanternCount));
  int get usedGreatLanternCount => Maths.sum(usedLanternSvt.map((e) => e.usedGreatLanternCount));

  List<UserShopEntity> svtAnonymousShops = [];
  int get usedSvtAnonymousCount => Maths.sum(svtAnonymousShops.map((e) => e.num));

  int usedCrystalCountActive = 0;
  int usedCrystalCountPassive = 0;
  int get usedCrystalCount => usedCrystalCountActive + usedCrystalCountPassive;

  Map<UserServantEntity, int> usedGrailUserSvts = {};
  int get usedGrailCount => Maths.sum(usedGrailUserSvts.values);

  int ownedItemCount(int itemId) => itemId == Items.qpId ? userGame.qp : _ownedItemCounts[itemId] ?? 0;

  FgoAnnualReportData({required this.mstData, required this.region, required this.userGame, required this.serverTime})
    : masterEquip = mstData.userEquip[userGame.userEquipId],
      magusGrade = mstData.magusGrade,
      companions = _readCompanions(mstData, userGame),
      grand = ReportGrandData.read(mstData),
      grandBattleClearCounts = _readGrandBattleClearCounts(mstData),
      part2FinalChapterRaids = _readPart2FinalChapterRaids(mstData),
      _ownedItemCounts = {
        for (final id in [Items.lanternId, Items.greatLanternId, Items.grailId, Items.crystalId, Items.svtAnonymousId])
          id: mstData.getItemOrSvtNum(id),
      };

  static List<({UserServantEntity svt, UserServantCollectionEntity? collection})> _readCompanions(
    MasterDataManager data,
    UserGameEntity user,
  ) {
    final servants = {data.getUserSvt(user.pushUserSvtId), data.getUserSvt(user.favoriteUserSvtId)};
    return [for (final svt in servants.nonNulls) (svt: svt, collection: data.userSvtCollection[svt.svtId])];
  }

  static Map<int, int> _readGrandBattleClearCounts(MasterDataManager data) {
    final battles = <int, int>{};
    final remap = db.gameData.constData.sameQuestRemapList;
    for (final warId in grandBattleWars.keys) {
      final groups = <int, int>{};
      for (final quest in db.gameData.wars[warId]?.quests ?? const <Quest>[]) {
        if (!quest.afterClear.isRepeat || quest.isNoBattle || quest.phases.every(quest.phasesNoBattle.contains)) {
          continue;
        }
        final rawClears = data.userQuest[quest.id]?.clearNum ?? 0;
        final clears = quest.flags.contains(QuestFlag.dropFirstTimeOnly) ? min(1, rawClears) : rawClears;
        final key = remap[quest.id]?.reduce(min) ?? quest.id;
        groups.update(key, (previous) => max(previous, clears), ifAbsent: () => clears);
      }
      battles[warId] = Maths.sum(groups.values);
    }
    return battles;
  }

  static List<({int raidDay, int clearNum, int classId})> _readPart2FinalChapterRaids(MasterDataManager data) {
    final war = db.gameData.wars[db.gameData.constData.constants.chapter2LastWarId];
    if (war == null) return [];
    final groups = <int, ({int clearNum, int? classId})>{};
    for (final quest in war.quests) {
      if (!quest.isAnyRaid || !quest.afterClear.isRepeat) continue;
      // A raidAlive condition can reference an event different from the war's event.
      final raid = quest.releaseConditions.where((cond) => cond.type == .raidAlive).singleOrNull;
      if (raid == null) continue;
      final raidDay = raid.value;
      final previous = groups[raidDay];
      final phaseKey = quest.id * 100 + (quest.phases.firstOrNull ?? 1);
      final classId = db.gameData.questPhaseDetails[phaseKey]?.classIds.firstOrNull;
      groups[raidDay] = (
        clearNum: (previous?.clearNum ?? 0) + (data.userQuest[quest.id]?.clearNum ?? 0),
        classId: previous?.classId ?? classId,
      );
    }
    return [
      for (final MapEntry(key: raidDay, value: (:clearNum, :classId)) in groups.entries)
        (raidDay: raidDay, clearNum: clearNum, classId: classId ?? SvtClass.unknown.value),
    ]..sort((a, b) {
      final byClass = a.classId.compareTo(b.classId);
      return byClass == 0 ? a.raidDay.compareTo(b.raidDay) : byClass;
    });
  }

  static SvtClass _classGroupOf(SvtClass svtClass) =>
      kSvtClassGroup.firstWhere((group) => SvtClassX.match(svtClass, group), orElse: () => SvtClass.unknown);

  static List<String> blockingReasons(Region? reportRegion) {
    final filters = db.settings.filters;
    final gameData = db.gameData;
    return [
      if (filters.removeOldDataRegion != null || gameData.removeOldDataRegion != null)
        S.current.chaldea_report_blocked_old_data,
      if (gameData.spoilerRegion?.isJP == false ||
          (reportRegion != null && !filters.spoilerRegion.isJP && filters.spoilerRegion != reportRegion))
        S.current.chaldea_report_blocked_unreleased_data,
    ];
  }

  static Future<FgoAnnualReportData> parse({
    FakerRuntime? runtime,
    required MasterDataManager mstData,
    required Region region,
    required DateTime? serverTime,
    int? year,
    Duration? expireAfter,
  }) async {
    final report = FgoAnnualReportData(
      mstData: mstData,
      region: region,
      userGame: mstData.user!,
      serverTime: serverTime,
    );
    report
      .._readHeader(year)
      .._readServants()
      .._readBonds()
      .._readQuests()
      .._readMaterialConsumption()
      .._readCurrency();
    await report._loadSummonAndShopMetadata(expireAfter);
    report
      .._readSummons()
      .._readShopExchanges();
    return report;
  }

  void _readHeader(int? year) {
    final dataRequiredAppVer = db.runtimeData.dataRequiredAppVer;
    if (dataRequiredAppVer != null) {
      errors.add(ErrorDetail(.appVer, requiredAppVer: dataRequiredAppVer.versionString));
    }
    final upgradableDataVersion = db.runtimeData.upgradableDataVersion;
    final installedTimestamp = db.gameData.version.timestamp;
    if (upgradableDataVersion != null &&
        upgradableDataVersion.timestamp > installedTimestamp &&
        (upgradableDataVersion.timestamp > DateTime.now().timestamp - 7 * kSecsPerDay ||
            upgradableDataVersion.timestamp > installedTimestamp + 10 * kSecsPerDay)) {
      errors.add(ErrorDetail(.gameData, dataTimestamp: installedTimestamp));
    }

    totalLogin = mstData.userLogin.first.totalLoginCount;
    if (year == null) {
      final now = DateTime.now();
      if (now.month == 1 && userGame.createdAt.sec2date().year < now.year) {
        year = now.year - 1;
      } else {
        year = now.year;
      }
    }
    curYear = year;
  }

  void _readServants() {
    final _regionReleasedSvtIds = db.gameData.mappingData.entityRelease.ofRegion(region);
    for (final svt in db.gameData.servantsById.values) {
      if (svt.collectionNo > 0 && svt.isUserSvt && (region.isJP || _regionReleasedSvtIds?.contains(svt.id) == true)) {
        regionReleasedPlayableSvtIds.add(svt.id);
        regionReleasedPlayableSvtCountByRarity.addNum(svt.rarity, 1);
        regionReleasedPlayableSvtCountByClass.addNum(_classGroupOf(svt.className), 1);
      }
    }
    ownedSvtCollections = {
      for (final collection in mstData.userSvtCollection)
        if (collection.isGet && regionReleasedPlayableSvtIds.contains(collection.svtId)) collection.svtId: collection,
    };
    for (final collection in ownedSvtCollections.values) {
      final svt = db.gameData.servantsById[collection.svtId];
      if (svt != null) {
        ownedSvtCollectionByRarity.addNum(svt.rarity, 1);
      }
      ownedSvtCollectionByClass.addNum(_classGroupOf(svt?.className ?? SvtClass.unknown), 1);
    }
    final enhancementBySvtId = <int, ({int lv, int active, int combined})>{};
    for (final userSvt in mstData.userSvtAndStorage) {
      final grailCount = userSvt.getExceedCountByGrail();
      if (grailCount > 0) {
        usedGrailUserSvts[userSvt] = grailCount;
      }
      usedCrystalCountActive += userSvt.skillLvs.where((e) => e == 10).length;
      final svt = db.gameData.servantsById[userSvt.svtId];
      if (svt == null || svt.collectionNo <= 0 || !svt.isUserSvt) continue;
      if (svt.rarity == 5) {
        curSsrTdLv += userSvt.treasureDeviceLv1;
      }

      // A combined milestone must be met by one copy of the servant.
      final active = userSvt.skillLvs.reduce(min);
      final combined = active >= 9 ? min(active, mstData.getSvtAppendSkillLvs(userSvt).reduce(min)) : 0;
      final previous = enhancementBySvtId[userSvt.svtId];
      enhancementBySvtId[userSvt.svtId] = (
        lv: max(previous?.lv ?? 0, userSvt.lv),
        active: max(previous?.active ?? 0, active),
        combined: max(previous?.combined ?? 0, combined),
      );
    }
    for (final skill in mstData.userSvtAppendPassiveSkillLv) {
      usedCrystalCountPassive += skill.appendPassiveSkillLvs.where((e) => e == 10).length;
    }
    for (final MapEntry(key: svtId, value: (:lv, :active, :combined)) in enhancementBySvtId.entries) {
      if (lv >= 100) ownedLv100Count++;
      if (lv >= 120) ownedLv120Count++;
      // Skill distributions use the same contracted roster as their denominator.
      if (!ownedSvtCollections.containsKey(svtId)) continue;
      if (active >= 10) owned310Count++;
      if (combined >= 10) owned810Count++;
      if (active >= 9) owned999Count++;
      if (combined >= 9) owned999AppendCount++;
    }
  }

  void _readBonds() {
    for (final collection in ownedSvtCollections.values) {
      final svt = db.gameData.servantsById[collection.svtId];
      if (!collection.isGet) continue;
      if (svt == null || svt.collectionNo == 0 || !svt.isUserSvt) continue;
      if (collection.usedAllLanternCount > 0) usedLanternSvt.add(collection);
      if (collection.friendshipRank >= kBondLvDefaultMax) bond10SvtCollections[collection.svtId] = collection;
      if (collection.friendshipRank >= kNormalLanternBondLvMax) {
        bond15SvtCollections[collection.svtId] = collection;
      }
    }
    final releasedSvtEquipIds = db.gameData.mappingData.entityRelease.ofRegion(region);
    final regionBondEquips = {
      for (final ce in db.gameData.craftEssencesById.values)
        if (ce.flags.contains(SvtFlag.svtEquipFriendShip) &&
            (region == Region.jp || releasedSvtEquipIds?.contains(ce.id) == true))
          ce.id: ce,
    };
    regionReleasedBondEquipIds = regionBondEquips.keys.toList();
    for (final userSvtEquip in mstData.userSvt.followedBy(mstData.userSvtStorage)) {
      if (regionBondEquips.containsKey(userSvtEquip.svtId)) {
        (bondEquipHistoryByYear[region.getDateTimeByOffset(userSvtEquip.createdAt).year] ??= []).add(userSvtEquip);
      }
    }
  }

  Future<void> _loadSummonAndShopMetadata(Duration? expireAfter) async {
    final _rawGachas = await AtlasApi.rawGachas(region: region, expireAfter: expireAfter);
    final _extraGachas = await AtlasApi.rawGachasExtra(region: region, expireAfter: expireAfter);
    if (_rawGachas == null || _extraGachas == null) {
      errors.add(const ErrorDetail(.gacha));
    }

    mstGachas = {
      for (final gacha in [...?_rawGachas, ...?_extraGachas]) gacha.id: gacha,
    };

    final _shops = await AtlasApi.rawShops(region: region, expireAfter: expireAfter);
    if (_shops == null) {
      errors.add(const ErrorDetail(.shop));
    } else {
      mstShops = {for (final shop in _shops) shop.id: shop};
    }
  }

  void _readSummons() {
    final tutorialId = db.gameData.constData.constants.tutorialGachaId;
    for (final userGacha in mstData.userGacha) {
      final id = userGacha.gachaId;
      final gacha = mstGachas[id];
      if (gacha?.isFpGacha == true || id < 100) {
        friendPullCount += userGacha.num;
        continue;
      }
      if (id != tutorialId) {
        // Missing CN metadata uses the tentative ID range from summon history.
        final isStory = const {'ストーリー召喚', '剧情召唤', '劇情召喚', 'Story Summon', '스토리 소환'}.contains(gacha?.name.trim());
        if (isStory) {
          storyPullCount += userGacha.num;
        } else if (gacha == null && region == Region.cn && id > 10000 && id < 1000000) {
          storyPullCount += userGacha.num;
          estimatedStoryPullCount += userGacha.num;
        } else if (gacha == null && userGacha.num > 0) {
          unknownPullCount += userGacha.num;
          unknownGachaCount++;
        }
      }
      userStoneGachas[id] = userGacha;
      if (gacha != null && gacha.isLuckyBag) {
        luckyBagGachas.add(userGacha);
      }
      totalSummonPullCount += userGacha.num;
    }
    if (unknownGachaCount > 0 || estimatedStoryPullCount > 0) {
      errors.add(const ErrorDetail(.unknownGacha));
    }

    final _userGachas = userStoneGachas.values.toList();
    _userGachas.sort2((e) => -e.num);
    mostPullGachas = _userGachas.toList();
    mostPullGachasThisYear = _userGachas.where((userGacha) {
      final gacha = mstGachas[userGacha.gachaId];
      if (gacha == null || gacha.openedAt <= 0 || gacha.closedAt < gacha.openedAt) return false;
      if (gacha.closedAt - gacha.openedAt >= 365 * kSecsPerDay) return false;
      final openedAt = region.getDateTimeByOffset(gacha.openedAt),
          closedAt = region.getDateTimeByOffset(gacha.closedAt);
      return openedAt.year == curYear || closedAt.year == curYear;
    }).toList();

    totalSummonSsrCount += countSummonedSsrs(ownedSvtCollections.values);

    // lucky bag
    luckyBagGachas.sortByList((userGacha) {
      final gacha = mstGachas[userGacha.gachaId];
      return <int>[gacha == null ? 0 : 1, -(gacha?.openedAt ?? userGacha.gachaId), -userGacha.gachaId];
    });
  }

  void _readQuests() {
    List<UserQuestStat> freeQuests = [];
    List<UserQuestStat> eventFreeQuests = [];
    List<UserQuestStat> raidQuests = [];
    List<UserQuestStat> challengeFailQuests = [];

    for (final userQuest in mstData.userQuest) {
      final quest = db.gameData.quests[userQuest.questId];
      if (quest == null) continue;
      void _add(List<UserQuestStat> quests, int count) {
        quests.add((userQuest: userQuest, quest: quest, count: count));
      }

      final (:successNum, :failNum) = userQuest.getSuccessFailedNum(quest);

      if (quest.isRepeatRaid) {
        _add(raidQuests, successNum);
      } else if (quest.isAnyFree) {
        if (quest.closedAt > kNeverClosedTimestamp ||
            quest.isMainStoryFree ||
            quest.war?.parentWars.contains(WarId.grandBoardWar) == true) {
          _add(freeQuests, successNum);
        } else {
          _add(eventFreeQuests, successNum);
        }
      }

      if (failNum > 0) {
        _add(challengeFailQuests, failNum);
      }
    }

    freeQuests.sortByList((e) => [-e.count, -e.userQuest.updatedAt, -e.quest.id]);
    eventFreeQuests.sortByList((e) => [-e.count, -e.userQuest.updatedAt, -e.quest.id]);
    raidQuests.sortByList((e) => [-e.count, -e.userQuest.updatedAt, -e.quest.id]);
    challengeFailQuests.sortByList((e) => [-e.count, -e.userQuest.updatedAt, -e.quest.id]);

    mostClearFreeQuests = freeQuests.take(kMaxQuestCount).toList();
    mostClearEventFreeQuests = eventFreeQuests.take(kMaxQuestCount).toList();
    mostClearRaidQuests = raidQuests.take(kMaxQuestCount).toList();
    mostChallengeFailQuests = challengeFailQuests.take(kMaxQuestCount).toList();
  }

  void _readMaterialConsumption() {
    final reportUser = User();
    for (final userBoard in mstData.userClassBoardSquare) {
      final status = reportUser.classBoardStatusOf(userBoard.classBoardBaseId);
      status.unlockedSquares = userBoard.classBoardUnlockSquareIds.toSet();
      status.enhancedSquares = userBoard.classBoardSquareIds.toSet();
    }
    final itemCenter = ItemCenter(reportUser);
    final consumedItems = <int, int>{};
    final countedSvtIds = <int>{};
    final countedAppendUnlocks = <int, Set<int>>{};
    try {
      for (final userSvt in mstData.userSvtAndStorage) {
        final svt = db.gameData.servantsById[userSvt.svtId];
        if (svt == null || svt.collectionNo <= 0 || !svt.isUserSvt) continue;
        final current = mstData.getSvtStatus(userSvt).cur;
        final start = SvtPlan.empty()..favorite = true;
        if (!countedSvtIds.add(userSvt.svtId)) {
          start
            ..costumes = current.costumes
            ..bondLimit = current.bondLimit;
        }
        // Level 1 represents a shared unlock. Levels above it belong to each copy.
        final unlocked = countedAppendUnlocks.putIfAbsent(userSvt.svtId, () => {});
        for (final (index, level) in current.appendSkills.indexed) {
          if (level > 0 && !unlocked.add(index)) start.appendSkills[index] = 1;
        }
        consumedItems.addDict(itemCenter.calcOneSvt(svt, start, current).all);
      }
      consumedItems.addDict(itemCenter.calcClassBoardCostAll(SvtMatCostDetailType.consumed));
    } finally {
      itemCenter.dispose();
    }
    consumedQp = consumedItems[Items.qpId] ?? 0;
    for (final bgType in [ItemBGType.gold, ItemBGType.silver, ItemBGType.bronze]) {
      final group = consumedItems.entries.where((entry) {
        final item = db.gameData.items[entry.key];
        return entry.value > 0 &&
            item?.background == bgType &&
            item?.category == ItemCategory.normal &&
            entry.key != Items.crystalId &&
            entry.key != Items.qpId;
      }).toList()..sort((a, b) => a.value == b.value ? a.key.compareTo(b.key) : b.value.compareTo(a.value));
      if (group.isNotEmpty) {
        consumedTopItems[bgType] = group.take(3).map((e) => (e.key, e.value)).toList();
      }
    }
  }

  void _readCurrency() {
    stoneCount = mstData.getItemOrSvtNum(Items.stoneId);
    quartzFragmentCount = mstData.getItemOrSvtNum(Items.quartzFragmentId);
    summonTicketCount = mstData.getItemOrSvtNum(Items.summonTicketId);
  }

  void _readShopExchanges() {
    for (final userShop in mstData.userShop) {
      final shop = mstShops[userShop.shopId];
      bool isAnonymousShop;
      if (shop != null) {
        isAnonymousShop = shop.shopType == ShopType.svtAnonymous.value;
      } else {
        isAnonymousShop = userShop.isSvtAnonymousShop(region: region);
      }
      if (isAnonymousShop) svtAnonymousShops.add(userShop);
    }
  }

  static int countSummonedSsrs(Iterable<UserServantCollectionEntity> collections) {
    int count = 0;
    for (final collection in collections) {
      final svt = db.gameData.servantsById[collection.svtId];
      if (svt == null || svt.rarity != 5 || !collection.isGet) continue;
      // Mash and the gifted Solomon should never contribute to the summon rate.
      if (const [800100, 2801200].contains(collection.svtId)) continue;
      if (const [
        SvtObtain.eventReward,
        SvtObtain.clearReward,
        SvtObtain.unavailable,
      ].any((e) => svt.obtains.contains(e))) {
        continue;
      }
      count += collection.totalGetNum;
    }
    return count;
  }
}

enum GachaLuckyGrade {
  grandLucky,
  lucky,
  middle,
  notLucky,
  unlucky,
  veryUnlucky;

  // 0-100
  static GachaLuckyGrade fromRate(double percent) {
    if (percent >= 1.25) return grandLucky;
    if (percent >= 1.15) return lucky;
    if (percent >= 1.05) return middle;
    if (percent >= 1.0) return notLucky;
    if (percent >= 0.85) return unlucky;
    return veryUnlucky;
  }

  String get shownName => switch (this) {
    grandLucky => S.current.chaldea_report_luck_grand_lucky,
    lucky => S.current.chaldea_report_luck_lucky,
    middle => S.current.chaldea_report_luck_mid_lucky,
    notLucky => S.current.chaldea_report_luck_not_lucky,
    unlucky => S.current.chaldea_report_luck_unlucky,
    veryUnlucky => S.current.chaldea_report_luck_very_unlucky,
  };

  String get comment => switch (this) {
    grandLucky => S.current.chaldea_report_luck_grand_lucky_desc,
    lucky => S.current.chaldea_report_luck_lucky_desc,
    middle => S.current.chaldea_report_luck_mid_lucky_desc,
    notLucky => S.current.chaldea_report_luck_not_lucky_desc,
    unlucky => S.current.chaldea_report_luck_unlucky_desc,
    veryUnlucky => S.current.chaldea_report_luck_very_unlucky_desc,
  };
}
