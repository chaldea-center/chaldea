import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/utils.dart';

import '../db.dart';
import '../userdata/userdata.dart';
import '_helper.dart';
import 'common.dart';
import 'constants.dart';
import 'event.dart';
import 'item.dart';
import 'mst_tables.dart';
import 'servant.dart';
import 'skill.dart';

export 'mst_tables.dart';

part '../../generated/models/gamedata/mst_data.g.dart';

@JsonSerializable(createToJson: false)
class FateTopLogin {
  @JsonKey(name: 'response')
  List<FateResponseDetail> responses;
  Map<String, dynamic> cache;
  String sign;

  FateTopLogin({this.responses = const [], Map<String, dynamic>? cache, String? sign})
    : cache = cache ?? {},
      sign = sign ?? '' {
    mstData.updateCache(this.cache);
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  Map<String, dynamic>? rawMap;
  @JsonKey(includeFromJson: false, includeToJson: false)
  Region? region;
  @JsonKey(includeFromJson: false, includeToJson: false)
  final mstData = MasterDataManager();

  DateTime? get serverTime => (cache['serverTime'] as int?)?.sec2date();

  FateResponseDetail getResponse(String nid) {
    final result = getResponseNull(nid);
    if (result != null) return result;
    final errors = responses.where((e) => !e.isSuccess()).map((e) => '[${e.nid}] ${e.resCode} ${e.fail}').toList();
    if (errors.isNotEmpty) {
      throw Exception('response nid="$nid" not found, error found:\n${errors.join("\n")}');
    }
    throw Exception('response nid="$nid" not found: ${responses.map((e) => "[${e.nid}] ${e.resCode}").join(" ")}');
  }

  T? parseResponse<T>(String nid, T Function(Map<String, dynamic>) fromJson) {
    try {
      return fromJson(Map<String, dynamic>.from(getResponse(nid).success!));
    } catch (e, s) {
      logger.d('parse response "$nid" failed', e, s);
      return null;
    }
  }

  FateResponseDetail? getResponseNull(String nid) {
    for (final resp in responses) {
      if (resp.nid == nid) return resp;
    }
    return null;
  }

  bool isSuccess(String nid) {
    return responses.any((e) => e.nid == nid && e.isSuccess());
  }

  factory FateTopLogin.fromJson(Map<String, dynamic> data) => _$FateTopLoginFromJson(data)..rawMap = Map.of(data);

  factory FateTopLogin.parseAny(dynamic data) => FateTopLogin.fromJson(parseToMap(data));

  static Map<String, dynamic> parseToMap(dynamic data) {
    if (data is Map) {
      return Map.from(data);
    }
    if (data is String) {
      return Map.from(jsonDecode(tryBase64Decode(data)));
    }
    if (data is List<int>) {
      List<int> bytes = data;
      if (ByteFormatDetector.isGzip(bytes)) {
        bytes = gzip.decode(bytes);
      } else if (ByteFormatDetector.isZlib(bytes)) {
        bytes = ZLibCodec(raw: false).decode(bytes);
      } else if (ByteFormatDetector.isJsonMap(bytes) || ByteFormatDetector.isJsonMapBase64(bytes)) {
        // do nothing
      } else {
        try {
          bytes = ZLibCodec(raw: true).decode(bytes);
        } catch (e, s) {
          logger.t('not deflate compressed: ${bytes.take(10).toList()}', e, s);
        }
      }
      return Map.from(jsonDecode(tryBase64Decode(utf8.decode(bytes))));
    }
    throw FormatException('Unsupported format: ${data.runtimeType}');
  }

  static String tryBase64Decode(String content) {
    content = content.trim();
    try {
      // eyJy
      if (content.startsWith('ey')) {
        content = utf8.decode(base64Decode(Uri.decodeFull(content).trim()));
      }
    } catch (e) {
      //
    }
    return content;
  }

  /// base64 maybe url-encoded
  static FateTopLogin fromBase64(String encoded) {
    encoded = tryBase64Decode(encoded);
    final json = Map<String, dynamic>.from(jsonDecode(encoded));
    return FateTopLogin.fromJson(json)..region = guessRegion(json);
  }

  // may be deflate, gzip
  static FateTopLogin fromBytes(List<int> bytes) {
    String? contents;
    try {
      contents = utf8.decode(bytes);
    } catch (e) {} // ignore: empty_catches
    if (contents == null) {
      try {
        if (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
          contents = utf8.decode(gzip.decode(bytes));
        }
      } catch (e) {} // ignore: empty_catches
    }
    if (contents == null) {
      try {
        contents = utf8.decode(ZLibCodec(raw: true).decode(bytes));
      } catch (e) {} // ignore: empty_catches
    }
    if (contents == null) {
      if (kIsWeb) {
        throw const FormatException("Unknown byte format, web doesn't support gzip/deflate");
      } else {
        throw const FormatException("Unknown byte format, gzip or raw deflate or plain utf8");
      }
    }
    return fromBase64(contents);
  }

  static List _cacheEntries(Map? data, String tableName) {
    final Map cache = (data?['cache'] as Map?) ?? const {};
    final replaced = (cache['replaced'] as Map?)?[tableName];
    final updated = (cache['updated'] as Map?)?[tableName];
    if (replaced is List && updated is List) return [...replaced, ...updated];
    if (replaced is List) return replaced;
    if (updated is List) return updated;
    return const [];
  }

  static Region? guessRegion(Map? data) {
    try {
      final Map replaced = (data?['cache']?['replaced'] as Map?) ?? const {};
      if (replaced.containsKey('globalUser')) return Region.na;

      final List userGames = (replaced['userGame'] as List?) ?? const [];
      if (userGames.isEmpty) return null;
      final Map? userGame = userGames[0] as Map?;
      if (userGame == null) return null;

      final mstTotalLogins = _cacheEntries(data, 'mstTotalLogin');
      if (!userGame.containsKey('appuid')) {
        for (final entry in mstTotalLogins) {
          if (entry is Map && entry['script']?.toString().contains('netmarble.com') == true) return Region.kr;
        }
        return Region.jp;
      }

      for (final entry in mstTotalLogins) {
        if (entry is! Map) continue;
        final text = entry['script']?.toString() ?? '';
        if (text.contains('fate-go.com.tw')) return Region.tw;
        if (text.contains('biligame.net')) return Region.cn;
      }
      return null;
    } catch (e, s) {
      if (kDebugMode) rethrow;
      logger.t('guessRegion failed', e, s);
      return null;
    }
  }
}

// ResponseData.cs
@JsonSerializable(createToJson: false)
class FateResponseDetail {
  String? resCode;
  Map? success;
  Map? fail;
  String? nid;
  // CN
  String? usk;
  List<String>? encryptApi;

  bool isSuccess() => resCode == '00' || resCode == '0';

  int? get code => resCode == null ? null : int.tryParse(resCode!);

  FateResponseDetail({this.resCode, this.success, this.fail, this.nid, this.usk, this.encryptApi});

  factory FateResponseDetail.fromJson(Map<String, dynamic> data) => _$FateResponseDetailFromJson(data);
}

class MasterDataManager extends MasterDataManagerBase {
  late final _MasterDataHelper helper = _MasterDataHelper(this);

  bool get isLoggedIn => user != null && userSvt.isNotEmpty;

  bool get isCurPlanUser => db.curUser.lastImportId != null && db.curUser.lastImportId == user?.friendCode;

  /// The local user this game account is bound to (matched by import
  /// identity), or null when unbound. Faker windows resolve their display
  /// user through this instead of requiring the bound user to be current.
  User? get boundUser {
    final code = user?.friendCode;
    if (code == null) return null;
    for (final u in db.userData.users) {
      if (u.lastImportId == code) return u;
    }
    return null;
  }

  int? getItemLeft(int itemId) => boundUser?.itemsLeft[itemId];

  Iterable<UserServantEntity> get userSvtAndStorage => userSvt.followedBy(userSvtStorage);
  UserServantEntity? getUserSvt(int userSvtId) => userSvt[userSvtId] ?? userSvtStorage[userSvtId];

  /// svtIds owning at least one max limit-break copy. Withdrawn copies are
  /// excluded: they are not valid combine material, so they must not count as
  /// an existing max-limit instance when protecting copies from being consumed.
  Set<int> get ownedMaxLimitSvtIds => {
    for (final card in userSvtAndStorage)
      if (card.limitCount == 4 && !card.isWithdraw()) card.svtId,
  };

  /// Group-wide: true even for a copy already at NP5. A `svtMaterialTd` id is
  /// resolved to its base servant first.
  bool hasTdUpgradeCopy(int svtId) {
    final baseSvtId = Servant.getBaseSvtId(svtId);
    if (db.gameData.servantsById[baseSvtId] == null) return false;
    final materialTdSvtId = Servant.getMaterialTdSvtId(baseSvtId);
    var copies = 0;
    var anyBelowMax = false;
    var hasMaterial = false;
    for (final other in userSvt) {
      if (other.svtId == baseSvtId) {
        copies++;
        if (other.treasureDeviceLv1 < 5) anyBelowMax = true;
      } else if (other.svtId == materialTdSvtId) {
        hasMaterial = true;
      }
    }
    if (!anyBelowMax) return false;
    return hasMaterial || copies >= 2;
  }

  MagusGrade? get magusGrade {
    if (isQuestClear(4000709)) {
      return MagusGrade.pride;
    }
    if (isQuestClear(1000822)) {
      return MagusGrade.cause;
    }
    // return MagusGrade.none;
    return null;
  }

  bool isQuestClear(int questId) => (userQuest[questId]?.clearNum ?? 0) > 0;

  bool isQuestPhaseClear(int questId, int questPhase) {
    if (questPhase <= 0) return isQuestClear(questId);
    final _userQuest = userQuest[questId];
    if (_userQuest == null) return false;
    return _userQuest.questPhase >= questPhase;
  }

  List<int> getSvtAppendSkillLvs(UserServantEntity userSvt) =>
      resolveSvtAppendSkillLvs(userSvtAppendPassiveSkill[userSvt.svtId], userSvtAppendPassiveSkillLv[userSvt.id]);

  static List<int> resolveSvtAppendSkillLvs(
    UserServantAppendPassiveSkillEntity? unlocked,
    UserServantAppendPassiveSkillLvEntity? appendLv,
  ) {
    final Map<int, int> lvs = Map.fromIterable(unlocked?.unlockNums ?? <int>[], value: (_) => 1);
    if (appendLv != null) {
      lvs.addAll(Map.fromIterables(appendLv.appendPassiveSkillNums, appendLv.appendPassiveSkillLvs));
    }
    return List.generate(kAppendSkillNums.length, (index) => lvs[100 + index] ?? 0);
  }

  int getSvtAppendSkillLv(UserServantEntity userSvt, int skillNum) {
    final appendLv = userSvtAppendPassiveSkillLv[userSvt.id];
    if (appendLv != null) {
      for (final (index, skillNum2) in appendLv.appendPassiveSkillNums.indexed) {
        if (skillNum2 == skillNum) return appendLv.appendPassiveSkillLvs[index];
      }
    }
    if (userSvtAppendPassiveSkill[userSvt.svtId]?.unlockNums.contains(skillNum) == true) {
      return 1;
    }
    return 0;
  }

  int getItemOrSvtNum(
    int itemId, {
    int defaultValue = 0,
    bool sumEquipLimitCount = true,
    List<int> eventIds = const [],
  }) {
    final user = this.user;
    if (itemId == Items.qpId) {
      return user?.qp ?? defaultValue;
    } else if (itemId == Items.stoneId) {
      // stone=free+charge
      if (user != null) {
        // in CN key=login response, `stone` field not exist in userGame
        return user.stone == 0 ? user.freeStone + user.chargeStone : user.stone;
      }
      return defaultValue;
    } else if (itemId == Items.manaPrismId) {
      return user?.mana ?? defaultValue;
    } else if (itemId == Items.rarePrismId) {
      return user?.rarePri ?? defaultValue;
    }
    int? count = userItem[itemId]?.num;
    if (count != null) return count;
    final item = db.gameData.items[itemId];
    if (item != null) {
      if (item.type == ItemType.eventPoint) {
        final ref = db.gameData.others.eventPointItems[itemId];
        if (ref != null) {
          final point = userEventPoint[UserEventPointEntity.createPK(ref.eventId, ref.groupId)];
          return point?.value ?? defaultValue;
        }
        for (final eventId in [item.eventId, ...eventIds]) {
          if (eventId == 0) continue;
          for (final candidateEventId in eventIds) {
            final point = userEventPoint[UserEventPointEntity.createPK(candidateEventId, item.eventGroupId)];
            if (candidateEventId != 0 && point != null) return point.value;
          }
        }
        return userEventPoint[UserEventPointEntity.createPK(item.eventId, item.eventGroupId)]?.value ?? defaultValue;
      }
      if (item.type == ItemType.svtCoin) {
        return userSvtCoin[item.value]?.num ?? defaultValue;
      }
    }

    final svt = db.gameData.entities[itemId];
    if (svt != null) {
      switch (svt.type) {
        case SvtType.normal:
        case SvtType.heroine:
        case SvtType.combineMaterial:
        case SvtType.statusUp:
        case SvtType.svtMaterialTd:
          count = userSvt.where((e) => e.svtId == svt.id).length;
        case SvtType.servantEquip:
          final equips = userSvt.where((e) => e.svtId == svt.id);
          count = sumEquipLimitCount ? Maths.sum(equips.map((e) => e.limitCount + 1)) : equips.length;
        case SvtType.enemy:
        case SvtType.enemyCollection:
        case SvtType.enemyCollectionDetail:
        case SvtType.svtEquipMaterial:
        case SvtType.all:
        case SvtType.commandCode:
          break;
      }
    }
    return count ?? defaultValue;
  }

  ({int svtCount, int svtEquipCount, int ccCount, int unknownCount}) countSvtKeep({bool isStorage = false}) {
    int svtCount = 0, svtEquipCount = 0, unknownCount = 0;
    for (final svt in (isStorage ? userSvtStorage : userSvt)) {
      // may contains region specific CEs
      final ce = db.gameData.craftEssencesById[svt.svtId];
      if (ce != null) {
        if (!ce.flags.contains(SvtFlag.svtEquipFriendShip)) {
          svtEquipCount += 1;
        }
        continue;
      }
      final dbSvt = db.gameData.entities[svt.svtId];
      if (dbSvt == null) {
        unknownCount += 1;
      } else {
        svtCount += 1;
      }
    }
    return (
      svtCount: svtCount,
      svtEquipCount: svtEquipCount,
      ccCount: userCommandCode.length,
      unknownCount: unknownCount,
    );
  }

  Map<int, int> get randomMissionProgress {
    return {
      for (final v in userEventRandomMission)
        if (v.isInProgress) v.missionId: userEventMissionFix[v.missionId]?.num ?? 0,
    };
  }

  MissionProgressType getMissionProgress(int missionId) {
    return MissionProgressType.fromValue(userEventMission[missionId]?.missionProgressType ?? 0);
  }

  ({MissionProgressType progressType, List<({int? progress, int targetNum})> progresses}) resolveMissionProgress(
    EventMission mission,
  ) {
    final eventMissionFix = userEventMissionFix[mission.id];
    if (eventMissionFix != null) {
      // progressType=eventMissionFix.progressType;
      // progressNum = eventMissionFix.num;
    }
    List<({int? progress, int targetNum})> progresses = [];
    // DIDN'T consider condGroup
    for (final cond in mission.clearConds) {
      int? progressNum;
      if (cond.condType == CondType.missionConditionDetail) {
        progressNum = Maths.sum(cond.targetIds.map((e) => userEventMissionCondDetail[e]?.progressNum));
      } else if (cond.condType == CondType.eventMissionClear) {
        progressNum = cond.targetIds.where((missionId) => getMissionProgress(missionId).isClearOrAchieve).length;
      } else if (cond.condType == CondType.questClear) {
        progressNum = cond.targetIds.where(isQuestClear).length;
      }
      progresses.add((progress: progressNum, targetNum: cond.targetNum));
    }

    return (progressType: getMissionProgress(mission.id), progresses: progresses);
  }

  SvtStatus getSvtStatus(UserServantEntity userSvt) {
    final svtId = userSvt.svtId;
    final svt = db.gameData.servantsById[svtId];
    if (svt == null || svt.collectionNo == 0) return SvtStatus();
    final status0 = svt.status;
    final collection = userSvtCollection[svtId];
    SvtStatus status = SvtStatus(
      cur: SvtPlan(
        favorite: true,
        ascension: userSvt.limitCount,
        skills: userSvt.skillLvs,
        appendSkills: getSvtAppendSkillLvs(userSvt),
        costumes: collection?.costumeIdsTo01(),
        grail: userSvt.exceedCount,
        fouHp5: max(0, (userSvt.adjustHp - 200) ~/ 10),
        fouAtk5: max(0, (userSvt.adjustAtk - 200) ~/ 10),
        fouHp4: max(0, (userSvt.adjustHp - 100) ~/ 2),
        fouAtk4: max(0, (userSvt.adjustAtk - 100) ~/ 2),
        fouHp3: min(100, userSvt.adjustHp ~/ 5),
        fouAtk3: min(100, userSvt.adjustAtk ~/ 5),
        bondLimit: collection?.maxFriendshipRank ?? kBondLvDefaultMax,
        npLv: userSvt.treasureDeviceLv1,
      ),
      priority: status0.priority,
      bond: collection?.friendshipRank ?? 0,
      bondValue: collection?.friendship ?? 0,
      equipCmdCodes: userSvtCommandCode[svtId]?.userCommandCodeIds
          .map((userCCId) => db.gameData.commandCodesById[userCommandCode[userCCId]?.commandCodeId]?.collectionNo)
          .toList(),
      cmdCardStrengthen: userSvtCommandCard[svtId]?.commandCardParam.map((e) => e ~/ 20).toList(),
      grandSvt: userSvtGrand.lookup.values.any((e) => e.userSvtId == userSvt.id),
    );
    return status..validateBond(svt);
  }

  CraftStatus getSvtEquipStatus(UserServantEntity userSvt) {
    return CraftStatus(status: CraftStatus.owned, lv: userSvt.lv, limitCount: userSvt.limitCount);
  }
}

class _MasterDataHelper {
  @protected
  final MasterDataManager mstData;
  const _MasterDataHelper(this.mstData);

  int getQuestClearCountFromIds(List<int> questIds) {
    return Maths.sum(questIds.map((e) => mstData.userQuest[e]?.clearNum ?? 0));
  }

  int getQuestChallengeCountFromIds(List<int> questIds) {
    return Maths.sum(questIds.map((e) => mstData.userQuest[e]?.challengeNum ?? 0));
  }
}

enum MagusGrade {
  // none('無'),
  // frame('末子'),
  // count('長子'),
  cause('開位'),
  // fes('祭位'),
  pride('典位')
  // brand('色位'),
  // grand('冠位')
  ;

  const MagusGrade(this.gradeName);
  final String gradeName;

  String? get icon => switch (this) {
    cause => 'https://static.atlasacademy.io/file/aa-fgo-extract-jp/Battle/Common/CommonUIAtlas/icon_grade_1.png',
    pride => 'https://static.atlasacademy.io/JP/ClassIcons/icon_grade_2.png',
  };
}
