import 'dart:convert';
import 'dart:math' show max;

import 'package:archive/archive.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/gamedata.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/utils/basic.dart';
import 'package:chaldea/utils/url.dart';

import '../../utils/atlas.dart';
import '../../utils/extension.dart';
import '../db.dart';
import '_helper.dart';
import 'filter_data.dart';
import 'userdata.dart' show ClassBoardPlan, User;

part '../../generated/models/userdata/battle.g.dart';

void _removeEmptyListOrDefault(
  Map<String, dynamic> data, {
  required List<String> checkEmptyListKeys,
  bool removeAllNull = false,
  bool removeAllZero = false,
  required Map<String, Object> checkDefaultValueKeys,
}) {
  for (final key in checkEmptyListKeys) {
    if (!data.containsKey(key)) continue;
    final value = data[key];
    bool remove = false;
    if (value == null) {
      remove = true;
    } else if (value is List) {
      if (value.isEmpty) {
        remove = true;
      } else if (removeAllNull && value.every((e) => e == null)) {
        remove = true;
      } else if (removeAllZero && value.every((e) => e == 0)) {
        remove = true;
      }
    }
    if (remove) {
      data.remove(key);
    }
  }

  for (final (key, defaultValue) in checkDefaultValueKeys.items) {
    if (!data.containsKey(key)) continue;
    final value = data[key];
    if (value == defaultValue) {
      data.remove(key);
    }
  }
}

@JsonSerializable(converters: [RegionConverter()])
class BattleSimUserData {
  @protected
  Set<int> pingedCEs; // collectionNo
  @protected
  Set<int> pingedSvts; // collectionNo
  // questId, teamIds
  Map<int, Set<int>> favoriteTeams;
  List<BattleShareData> teams;

  BattleSimUserData({
    Set<int>? pingedCEs,
    Set<int>? pingedSvts,
    Map<int, Set<int>>? favoriteTeams,
    List<BattleShareData>? teams,
  }) : pingedCEs = pingedCEs ?? {},
       pingedSvts = pingedSvts ?? {},
       favoriteTeams = favoriteTeams ?? {},
       teams = teams ?? [] {
    validate();
  }

  void validate() {
    // when migrating, check [formations] isEmpty
    // if (formations.isEmpty) {
    //   formations.add(BattleTeamFormation());
    // }
  }
  bool isTeamFavorite(int? questId, int teamId) {
    if (questId != null) {
      return favoriteTeams[questId]?.contains(teamId) == true;
    } else {
      return favoriteTeams.values.any((ids) => ids.contains(teamId));
    }
  }

  factory BattleSimUserData.fromJson(Map<String, dynamic> json) => _$BattleSimUserDataFromJson({
    ...json,
    // Missing legacy fields used to receive these defaults. Explicit empty
    // collections must remain empty after migration.
    'pingedCEs': json['pingedCEs'] ?? [18, 28, 34, 48, 1080],
    'pingedSvts': json['pingedSvts'] ?? [215, 284, 314, 316, 357],
  });

  Map<String, dynamic> toJson() => _$BattleSimUserDataToJson(this);
}

@JsonSerializable(converters: [RegionConverter()])
class BattleSimSetting {
  // settings
  Region? playerRegion;
  PreferPlayerSvtDataSource playerDataSource;

  // save data
  String? previousQuestPhase;
  PlayerSvtDefaultData defaultLvs;
  BattleShareData curTeam;
  // filters
  SvtFilterData svtFilterData;
  CraftFilterData craftFilterData;

  TdDamageOptions tdDmgOptions;

  bool recordScreenshotJpg;
  int recordScreenshotRatio; // 10-30
  bool recordShowTwoColumn;

  bool manualAllySkillTarget;

  BattleSimSetting({
    this.playerRegion,
    this.playerDataSource = PreferPlayerSvtDataSource.current,
    this.previousQuestPhase,
    PlayerSvtDefaultData? defaultLvs,
    BattleShareData? curTeam,
    SvtFilterData? svtFilterData,
    CraftFilterData? craftFilterData,
    TdDamageOptions? tdDmgOptions,
    this.recordScreenshotJpg = false,
    this.recordScreenshotRatio = 10,
    this.recordShowTwoColumn = false,
    this.manualAllySkillTarget = false,
  }) : defaultLvs = defaultLvs ?? PlayerSvtDefaultData(),
       curTeam = curTeam ?? BattleShareData(quest: null, formation: BattleTeamFormation()),
       svtFilterData = svtFilterData ?? SvtFilterData(useGrid: true),
       craftFilterData = craftFilterData ?? CraftFilterData(useGrid: true),
       tdDmgOptions = tdDmgOptions ?? TdDamageOptions() {
    validate();
    this.craftFilterData.obtain.options = CEObtain.values.toSet().difference({
      CEObtain.valentine,
      CEObtain.exp,
      CEObtain.campaign,
    });
  }

  void validate() {
    //
  }

  factory BattleSimSetting.fromJson(Map<String, dynamic> json) => _$BattleSimSettingFromJson(json);

  Map<String, dynamic> toJson() => _$BattleSimSettingToJson(this);
}

@JsonSerializable(includeIfNull: false)
class BattleShareData {
  static const int kMinBuild = 933; //2.4.1
  static const int kDataVer = 2;
  int? minBuild;
  int? appBuild; // app ver for uploaded data
  BattleQuestInfo? quest;
  BattleShareDataOption options;
  @JsonKey(name: 'team')
  BattleTeamFormation formation;
  BattleReplayDelegateData? delegate;
  List<BattleRecordData> actions;
  bool isCritTeam;

  BattleShareData({
    this.minBuild,
    this.appBuild,
    required this.quest,
    BattleShareDataOption? options,
    required this.formation,
    this.delegate,
    List<BattleRecordData>? actions,
    this.isCritTeam = false,
  }) : options = options ?? BattleShareDataOption(),
       actions = actions ?? [];

  factory BattleShareData.fromJson(Map<String, dynamic> json) => _$BattleShareDataFromJson(json);

  Map<String, dynamic> toJson() {
    // final team2 = BattleTeamFormation.fromJson(formation.toJson());
    // for (final svt in [...team2.onFieldSvts, ...team2.backupSvts]) {
    //   svt?.customPassives.clear();
    //   svt?.customPassiveLvs.clear();
    // }
    return _$BattleShareDataToJson(
      BattleShareData(
        minBuild: kMinBuild,
        appBuild: appBuild ?? AppInfo.buildNumber,
        quest: quest,
        options: options,
        formation: formation,
        delegate: delegate,
        actions: actions,
      ),
    );
  }

  BattleShareData copy() {
    return BattleShareData.fromJson(toJson());
  }

  Uri toUriV2() {
    String data = toDataV2();
    Uri shareUri = Uri.parse(ChaldeaUrl.deepLink('/laplace/share'));
    shareUri = shareUri.replace(
      queryParameters: <String, String>{
        "data": data,
        if (quest != null) ...{
          "questId": quest!.id.toString(),
          "phase": quest!.phase.toString(),
          "enemyHash": ?quest!.enemyHash,
        },
      },
    );
    return shareUri;
  }

  String toDataV2() {
    final shareData = jsonEncode(this);
    String data = base64UrlEncode(GZipEncoder().encode(utf8.encode(shareData), level: DeflateLevel.bestCompression));
    return 'G$data';
  }

  // keep 4 bytes for format in the future
  static BattleShareData? parseUri(Uri uri) {
    final content = uri.queryParameters['data'];
    if (content == null) return null;
    return parse(content);
  }

  static BattleShareData? parse(String content) {
    if (content.length < 4) return null;
    final method = content.substring(0, 1);
    // final ver = v.substring(1, 2);
    if (method == 'G') {
      return _parseGzip(content.substring(1));
    } else if (content.startsWith('H4s')) {
      // old format
      return _parseGzip(content);
    }
    return null;
  }

  static BattleShareData _parseGzip(String encoded) {
    final bytes = GZipDecoder().decodeBytes(base64Decode(encoded), verify: true, throwOnError: true);
    final data = jsonDecode(utf8.decode(bytes));
    return BattleShareData.fromJson(data);
  }

  //

  bool hasUsedMCSkills() {
    if ((formation.mysticCode.mysticCodeId ?? 0) > 0 && formation.mysticCode.level > 0) {
      if (actions.any((e) => e.type == BattleRecordDataType.skill && e.svt == null)) {
        return true;
      }
    }
    return false;
  }

  bool usedMysticCodeSkill(int checkIndex) {
    return actions.any((action) => action.usedMysticCode(checkIndex));
  }

  bool containsTdCardType(int cardType) {
    return actions.any((action) => action.containsTdCardType(cardType));
  }

  int get critsCount => Maths.sum(actions.map((e) => e.countCrits()));

  int get normalAttackCount => Maths.sum(actions.map((e) => e.countNormalAttacks()));

  int get tdAttackCount => Maths.sum(actions.map((e) => e.countTdAttacks()));
}

@JsonSerializable()
class BattleShareDataOption {
  @protected
  bool mightyChain;
  bool? disableEvent;
  Map<int, int>? pointBuffs; // <groupId, pointBuffId>
  bool? simulateAi;
  Set<int>? enemyRateUp; // indiv

  BattleShareDataOption({
    this.mightyChain = true,
    this.disableEvent,
    this.pointBuffs,
    this.simulateAi,
    this.enemyRateUp,
  });

  factory BattleShareDataOption.fromJson(Map<String, dynamic> json) => _$BattleShareDataOptionFromJson(json);

  Map<String, dynamic> toJson() => _$BattleShareDataOptionToJson(this);
}

@JsonSerializable(includeIfNull: false, converters: [RegionConverter()])
class BattleQuestInfo {
  int id;
  int phase;
  String? enemyHash;
  Region? region;

  BattleQuestInfo({required this.id, required this.phase, required this.enemyHash, this.region});

  BattleQuestInfo.quest(QuestPhase quest, {this.region})
    : id = quest.id,
      phase = quest.phase,
      enemyHash = quest.enemyHash;

  String toUrl() {
    String url = '$id/$phase';
    if (enemyHash != null) {
      url += '?hash=$enemyHash';
    }
    if (region == Region.jp || region == Region.na) {
      url = '${region?.upper}/$url';
    }
    return url;
  }

  factory BattleQuestInfo.fromJson(Map<String, dynamic> json) => _$BattleQuestInfoFromJson(json);

  Map<String, dynamic> toJson() => _$BattleQuestInfoToJson(this);

  BattleQuestInfo copy() => BattleQuestInfo(id: id, phase: phase, enemyHash: enemyHash, region: region);

  static BattleQuestInfo? fromQuery(Map<String, String> query) {
    final id = int.tryParse(query['questId'] ?? "");
    final phase = int.tryParse(query['phase'] ?? "") ?? db.gameData.quests[id]?.phases.lastOrNull;
    final enemyHash = query['enemyHash'];
    if (id != null && phase != null) {
      return BattleQuestInfo(id: id, phase: phase, enemyHash: enemyHash);
    }
    return null;
  }
}

@JsonSerializable()
class BattleTeamFormation {
  String? name;
  MysticCodeSaveData mysticCode;
  @JsonKey(includeToJson: false)
  List<SvtSaveData?> svts;
  // Deprecated
  @protected
  List<SvtSaveData?> get onFieldSvts => List.generate(3, (index) => svts.getOrNull(index));
  @protected
  List<SvtSaveData?> get backupSvts => List.generate(3, (index) => svts.getOrNull(index + 3));

  BattleTeamFormation({
    this.name,
    MysticCodeSaveData? mysticCode,
    List<SvtSaveData?>? svts,
    @protected List<SvtSaveData?>? onFieldSvts,
    @protected List<SvtSaveData?>? backupSvts,
  }) : mysticCode = mysticCode ?? MysticCodeSaveData(),
       // Never invent data for absent slots here: whether a position holds a
       // support servant is the user's choice, set when a setup is created.
       svts = svts != null && svts.isNotEmpty
           ? List.generate(max(6, svts.length), (index) => svts.getOrNull(index))
           : [
               ...List.generate(3, (index) => onFieldSvts?.getOrNull(index)),
               ...List.generate(3, (index) => backupSvts?.getOrNull(index)),
             ];

  BattleTeamFormation.fromList({String? name, MysticCodeSaveData? mysticCode, List<SvtSaveData?>? svts})
    : this(name: name, mysticCode: mysticCode, onFieldSvts: svts?.take(3).toList(), backupSvts: svts?.skip(3).toList());

  factory BattleTeamFormation.fromJson(Map<String, dynamic> json) => _$BattleTeamFormationFromJson(json);

  Map<String, dynamic> toJson() => _$BattleTeamFormationToJson(this);

  BattleTeamFormation copy() => BattleTeamFormation.fromJson(toJson());

  String shownName(int index) {
    String text = '${S.current.team} ${index + 1}';
    if (name != null && name!.isNotEmpty) {
      text += ': $name';
    }
    return text;
  }

  List<int> get allCardIds {
    Set<int> ids = {};
    for (final svt in svts) {
      final svtId = svt?.svtId;
      if (svt != null && svtId != null && svtId > 0) {
        ids.add(svtId);
        if (svt.equip1.id != null) {
          ids.add(svt.equip1.id!);
        }
      }
    }
    return ids.toList();
  }

  int getTotalCost() {
    int totalCost = 0;
    for (final svtData in svts) {
      final svt = db.gameData.servantsById[svtData?.svtId];
      if (svtData == null || svt == null || svtData.supportType.isSupport) continue;
      totalCost += svt.getAscended(svtData.limitCount, (v) => v.overwriteCost) ?? svt.cost;
      final ce = db.gameData.craftEssencesById[svtData.equip1.id];
      if (ce != null) totalCost += ce.cost;
    }
    return totalCost;
  }
}

@JsonSerializable(includeIfNull: false)
class SvtSaveData {
  int? svtId;
  int limitCount;
  int transformVal;
  List<int?> skillIds;
  List<int> skillLvs;
  List<int> appendLvs;
  int? tdId;
  int tdLv;

  int lv;
  int atkFou;
  int hpFou;

  // for support or custom
  int? fixedAtk;
  int? fixedHp;

  @protected
  int? ceId;
  @protected
  bool ceLimitBreak;
  @protected
  int ceLv;
  SvtEquipSaveData equip1;
  SvtEquipSaveData? equip2;
  SvtEquipSaveData? equip3;

  SupportSvtType supportType;

  List<int> cardStrengthens;
  List<int?> commandCodeIds;
  Set<int> disabledExtraSkills;
  Set<int> allowedExtraSkills;
  List<BaseSkill> customPassives;
  List<int> customPassiveLvs;

  bool grandSvt;
  ClassBoardStatisticsData? classBoardData;

  SvtSaveData({
    this.svtId,
    this.limitCount = 4,
    this.transformVal = 0,
    List<int>? skillLvs,
    List<int?>? skillIds,
    List<int>? appendLvs,
    this.tdId = 0,
    this.tdLv = 5,
    this.lv = 1,
    this.atkFou = 1000,
    this.hpFou = 1000,
    this.fixedAtk,
    this.fixedHp,
    this.ceId,
    this.ceLimitBreak = false,
    this.ceLv = 0,
    SvtEquipSaveData? equip1,
    this.equip2,
    this.equip3,
    this.supportType = SupportSvtType.none,
    List<int>? cardStrengthens,
    List<int?>? commandCodeIds,
    Set<int>? disabledExtraSkills,
    Set<int>? allowedExtraSkills,
    List<BaseSkill>? customPassives,
    List<int>? customPassiveLvs,
    this.grandSvt = false,
    this.classBoardData,
  }) : skillLvs = skillLvs ?? [10, 10, 10],
       skillIds = List.generate(kActiveSkillNums.length, (index) => skillIds?.getOrNull(index)),
       appendLvs = List.generate(kAppendSkillNums.length, (index) => appendLvs?.getOrNull(index) ?? 0),
       equip1 = equip1 ?? SvtEquipSaveData(id: ceId, limitBreak: ceLimitBreak, lv: ceLv),
       cardStrengthens = List.generate(5, (index) => cardStrengthens?.getOrNull(index) ?? 0),
       commandCodeIds = List.generate(5, (index) => commandCodeIds?.getOrNull(index)),
       disabledExtraSkills = disabledExtraSkills ?? {},
       allowedExtraSkills = allowedExtraSkills ?? {},
       customPassives = List<BaseSkill>.from(customPassives ?? []),
       customPassiveLvs = customPassiveLvs ?? [];

  factory SvtSaveData.fromJson(Map<String, dynamic> json) => _$SvtSaveDataFromJson(json);

  /// Clears servant fields, keeping [supportType] and [equip1].
  void resetSvtInfo() {
    svtId = null;
    limitCount = 4;
    transformVal = 0;
    skillIds = List.generate(kActiveSkillNums.length, (index) => null);
    skillLvs = [10, 10, 10];
    appendLvs = List.generate(kAppendSkillNums.length, (index) => 0);
    tdId = 0;
    tdLv = 5;
    lv = 1;
    atkFou = 1000;
    hpFou = 1000;
    fixedAtk = null;
    fixedHp = null;
    cardStrengthens = List.generate(5, (index) => 0);
    commandCodeIds = List.generate(5, (index) => null);
    disabledExtraSkills = {};
    allowedExtraSkills = {};
    customPassives = [];
    customPassiveLvs = [];
    grandSvt = false;
    classBoardData = null;
    equip2 = null;
    equip3 = null;
  }

  /// Clears every CE slot, keeping [supportType].
  void resetCeInfo() {
    ceId = null;
    ceLimitBreak = false;
    ceLv = 0;
    equip1 = SvtEquipSaveData();
    equip2 = null;
    equip3 = null;
  }

  Map<String, dynamic> toJson() {
    if ((svtId == null || svtId == 0) && !supportType.isSupport && equip1.id == null) return {};
    this
      ..ceId = equip1.id
      ..ceLimitBreak = equip1.limitBreak
      ..ceLv = equip1.lv;
    if (classBoardData case ClassBoardStatisticsData(isEmpty: true, grandBondEquipSkillChange: false)) {
      classBoardData = null;
    }
    final data = _$SvtSaveDataToJson(this);
    _removeEmptyListOrDefault(
      data,
      checkEmptyListKeys: [
        'appendLvs',
        'cardStrengthens',
        'commandCodeIds',
        'disabledExtraSkills',
        'allowedExtraSkills',
        'customPassives',
        'customPassiveLvs',
      ],
      removeAllNull: true,
      removeAllZero: true,
      checkDefaultValueKeys: {"transformVal": 0, "grandSvt": false},
    );
    return data;
  }
}

@JsonSerializable()
class SvtEquipSaveData {
  int? id;
  bool limitBreak;
  int lv;

  SvtEquipSaveData({this.id, this.limitBreak = false, this.lv = 0});

  factory SvtEquipSaveData.fromJson(Map<String, dynamic> json) => _$SvtEquipSaveDataFromJson(json);

  Map<String, dynamic> toJson() => _$SvtEquipSaveDataToJson(this);

  SvtEquipSaveData copy() {
    return SvtEquipSaveData(id: id, limitBreak: limitBreak, lv: lv);
  }
}

@JsonSerializable()
class MysticCodeSaveData {
  int? mysticCodeId;
  int level;

  MysticCodeSaveData({this.mysticCodeId, this.level = 0});

  factory MysticCodeSaveData.fromJson(Map<String, dynamic> json) => _$MysticCodeSaveDataFromJson(json);

  Map<String, dynamic> toJson() => _$MysticCodeSaveDataToJson(this);
}

@JsonSerializable()
class ClassBoardStatisticsData {
  bool grandBondEquipSkillChange;
  List<int> classBoardSquares;
  List<int> grandClassBoardSquares;
  List<ClassStatisticsInfo> classStatistics;

  ClassBoardStatisticsData({
    this.grandBondEquipSkillChange = false,
    List<int>? classBoardSquares,
    List<int>? grandClassBoardSquares,
    List<ClassStatisticsInfo>? classStatistics,
  }) : classBoardSquares = classBoardSquares ?? [],
       grandClassBoardSquares = grandClassBoardSquares ?? [],
       classStatistics = classStatistics ?? [];

  bool get isEmpty =>
      classBoardSquares.isEmpty && grandClassBoardSquares.isEmpty && classStatistics.every((e) => e.typeVal == 0);

  bool get isNotEmpty => !isEmpty;

  static Map<int, Set<num>> getMaxCounts(ClassBoard? grandBoard) {
    if (grandBoard == null) return {};
    final valsList = [
      for (final square in grandBoard.squares)
        for (final func in square.targetSkill?.functions ?? square.targetCommandSpell?.functions ?? <NiceFunction>[])
          if (func.svals.isNotEmpty) func.svals.first,
    ];
    final types = valsList.map((e) => e.CondParamRangeType ?? e.CondParamAddType ?? 0).toSet()..remove(0);
    final result = <int, Set<num>>{};
    for (final type in types.toList()..sort()) {
      final counts = <num>{};
      for (final vals in valsList) {
        if (vals.CondParamRangeType == type) {
          counts.add(vals.CondParamRangeMaxCount ?? 0);
        } else if (vals.CondParamAddType == type) {
          final maxValue = vals.CondParamAddMaxValue;
          final value = vals.CondParamAddValue ?? 0;
          if (maxValue != null && value > 0) counts.add(maxValue / value);
        }
      }
      counts.remove(0);
      result[type] = counts;
    }
    return result;
  }

  void applyMaxCounts(int classId, Map<int, Set<num>> maxCounts) {
    for (final entry in maxCounts.entries) {
      final count = entry.value.singleOrNull;
      if (count != null) getClassStatistic(entry.key, classId).typeVal = count.toInt();
    }
  }

  ClassStatisticsInfo getClassStatistic(int type, int targetId) {
    ClassStatisticsInfo? result = classStatistics.firstWhereOrNull((e) => e.type == type && e.classId == targetId);
    if (result != null) return result;
    result = ClassStatisticsInfo(type: type, classId: targetId);
    classStatistics.add(result);
    return result;
  }

  int getClassStatVal(int type, List<int> targetIds) {
    int result = 0;
    if (type == ClassStatisticsType.enhancedSquareNum.value) {
      // for EX1/2, all classes have same value for type 1
      for (final targetId in targetIds) {
        int targetVal = 0;
        final board = db.gameData.classBoards.values.firstWhereOrNull(
          (e) => e.classes.map((c) => c.classId).contains(targetId),
        );
        List<int> updatedTargetIds = board == null ? [targetId] : board.classes.map((e) => e.classId).toList();
        for (final info in classStatistics) {
          if (info.type == type && updatedTargetIds.contains(info.classId)) {
            targetVal = max(targetVal, info.typeVal);
          }
        }
        result += targetVal;
      }
    } else {
      for (final info in classStatistics) {
        if (info.type == type && targetIds.contains(info.classId)) {
          result += info.typeVal;
        }
      }
    }
    return result;
  }

  void clearGrandData() {
    grandClassBoardSquares.clear();
    grandBondEquipSkillChange = false;
    classStatistics.clear();
  }

  factory ClassBoardStatisticsData.fromJson(Map<String, dynamic> json) => _$ClassBoardStatisticsDataFromJson(json);

  Map<String, dynamic> toJson() => _$ClassBoardStatisticsDataToJson(this);

  ClassBoardStatisticsData copy() {
    return ClassBoardStatisticsData.fromJson(toJson());
  }
}

@JsonSerializable()
class ClassStatisticsInfo {
  int classId;
  int type;
  int typeVal;

  ClassStatisticsInfo({this.classId = 0, this.type = 0, this.typeVal = 0});

  factory ClassStatisticsInfo.fromJson(Map<String, dynamic> json) => _$ClassStatisticsInfoFromJson(json);

  Map<String, dynamic> toJson() => _$ClassStatisticsInfoToJson(this);
}

enum ClassStatisticsType {
  enhancedSquareNum(1),
  totalSvtBondLevel(2),
  svtCount(3), // dup?
  totalSvtLevel(4), // 90 per ssr
  totalSvtActiveSkillLevel(5); // 30 per svt

  const ClassStatisticsType(this.value);
  final int value;

  String get dispName {
    return switch (this) {
      enhancedSquareNum => '${S.current.class_board_square} ${S.current.unlock} ${S.current.counts}',
      totalSvtBondLevel => '${S.current.servant} ${S.current.bond} ${S.current.total}',
      svtCount => '${S.current.total} ${S.current.servant} ${S.current.counts}',
      totalSvtLevel => '${S.current.total} ${S.current.servant} ${S.current.level}',
      totalSvtActiveSkillLevel =>
        '${S.current.total} ${S.current.servant} ${S.current.active_skill} ${S.current.level}',
    };
  }

  static ClassStatisticsType? fromId(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return null;
  }
}

@JsonSerializable()
class PlayerSvtDefaultData {
  bool useMaxLv;
  int lv;
  bool useDefaultTdLv;
  int tdLv;
  int limitCount;
  int activeSkillLv;
  List<int> appendLvs;

  int atkFou; // 0-100-200-300
  int hpFou;
  List<int> cardStrengthens;

  bool ceMaxLimitBreak;
  bool ceMaxLv;

  int? ceId;

  List<int?> commandCodeIds;

  bool grandSvt;

  bool grandBondEquip;
  bool grandBondEquipSkillChange;
  int? grandRewardCeId;

  PreferClassBoardDataSource classBoard;
  PreferClassBoardDataSource grandBoard;

  PlayerSvtDefaultData({
    this.lv = 90,
    this.useMaxLv = true,
    this.tdLv = 5,
    this.useDefaultTdLv = true,
    this.limitCount = 4,
    this.activeSkillLv = 10,
    List<int>? appendLvs,
    this.atkFou = 100,
    this.hpFou = 100,
    List<int>? cardStrengthens,
    this.ceMaxLimitBreak = false,
    this.ceMaxLv = false,
    this.ceId,
    List<int?>? commandCodeIds,
    this.grandSvt = false,
    this.grandBondEquip = false,
    this.grandBondEquipSkillChange = false,
    this.grandRewardCeId,
    this.classBoard = PreferClassBoardDataSource.none,
    this.grandBoard = PreferClassBoardDataSource.none,
  }) : appendLvs = List.generate(kAppendSkillNums.length, (index) => appendLvs?.getOrNull(index) ?? 0),
       cardStrengthens = List.generate(5, (index) => cardStrengthens?.getOrNull(index) ?? 0),
       commandCodeIds = List.generate(5, (index) => commandCodeIds?.getOrNull(index)) {
    validate();
  }

  factory PlayerSvtDefaultData.fromJson(Map<String, dynamic> json) => _$PlayerSvtDefaultDataFromJson(json);

  Map<String, dynamic> toJson() => _$PlayerSvtDefaultDataToJson(this);

  void validate() {
    lv = lv.clamp(1, 120);
    tdLv = tdLv.clamp(1, 5);
    limitCount = limitCount.clamp(0, 4);
    atkFou = atkFou.clamp(0, 300);
    hpFou = hpFou.clamp(0, 300);
    activeSkillLv = activeSkillLv.clamp(1, 10);
    for (int index = 0; index < appendLvs.length; index++) {
      appendLvs[index] = appendLvs[index].clamp(0, 10);
    }
    for (int index = 0; index < cardStrengthens.length; index++) {
      cardStrengthens[index] = cardStrengthens[index].clamp(0, 25);
    }
  }
}

@JsonSerializable()
class CustomSkillData {
  int? skillId;
  String name;
  int cd;
  SkillType skillType;
  List<CustomFuncData> effects;
  bool buffOnly;
  bool hasTurnCount;

  CustomSkillData({
    this.skillId,
    this.name = '',
    this.cd = 0,
    this.skillType = SkillType.passive,
    List<CustomFuncData>? effects,
    this.buffOnly = false,
    this.hasTurnCount = true,
  }) : effects = effects ?? [];

  factory CustomSkillData.fromJson(Map<String, dynamic> json) => _$CustomSkillDataFromJson(json);

  Map<String, dynamic> toJson() => _$CustomSkillDataToJson(this);

  int getSkillId() {
    return skillId = -(1000000 + DateTime.now().timestamp % 1000000);
  }

  NiceSkill? buildSkill() {
    List<NiceFunction> funcs = [];
    for (final effect in effects) {
      final func = effect.buildFunc(hasTurnCount);
      if (func == null) continue;
      if (buffOnly && func.buffs.isEmpty) continue;
      funcs.add(func);
    }
    if (funcs.isEmpty) return null;
    name = name.trim();
    final skill = NiceSkill(
      id: getSkillId(),
      name: name.isEmpty ? '${S.current.skill} ${getSkillId()}' : name,
      type: skillType,
      icon: Atlas.common.unknownSkillIcon,
      functions: funcs,
      priority: 99999,
      coolDown: [cd >= 0 ? cd : 0],
    );
    return skill;
  }
}

@JsonSerializable()
class CustomFuncData {
  int? funcId; // funcId = -1 * originalFuncId
  int? buffId;

  int turn;
  int count;
  int rate;

  int value;
  bool enabled; // for no value, sureHit

  bool useValue;

  FuncTargetType target;

  CustomFuncData({
    this.funcId,
    this.buffId,
    this.turn = -1,
    this.count = -1,
    this.rate = 5000,
    this.value = 0,
    this.enabled = false,
    this.useValue = true,
    this.target = FuncTargetType.self,
  });

  factory CustomFuncData.fromJson(Map<String, dynamic> json) => _$CustomFuncDataFromJson(json);

  Map<String, dynamic> toJson() => _$CustomFuncDataToJson(this);

  bool get isValid => buff != null && baseFunc != null && (useValue ? value != 0 : enabled);
  //
  Buff? get buff => db.gameData.baseBuffs[buffId];
  BaseFunction? get baseFunc => db.gameData.baseFunctions[funcId?.abs()];

  String? get icon {
    return buff?.icon ?? baseFunc?.funcPopupIcon;
  }

  String get popupText {
    final _text = buff?.name ?? baseFunc?.funcPopupText;
    if (_text == null) return 'Func $funcId';
    return Transl.funcPopuptextBase(_text).l;
  }

  int? get percentBase => buff?.percentBase ?? kFuncValPercentType[baseFunc?.funcType];

  String getValueText(bool addPercent) {
    final base = percentBase;
    if (base == null || base == 0) return value.toString();
    String valueText = (value / base).format(compact: false);
    if (addPercent) valueText += '%';
    return valueText;
  }

  int? parseValue(String text) {
    final base = percentBase;
    if (base != null) {
      text = text.replaceAll('%', '').trim();
      final v = text.isEmpty ? 0.0 : double.tryParse(text);
      if (v == null || !v.isFinite) return null;
      return (v * base).toInt();
    } else {
      return text.isEmpty ? 0 : int.tryParse(text);
    }
  }

  NiceFunction? buildFunc(bool hasTurnCount) {
    final func = baseFunc;
    Buff? buff = this.buff;
    if (func == null) return null;
    if (buffId != null && buff == null) return null;
    if ((useValue && value == 0) || (!useValue && !enabled)) {
      return null;
    }
    Map<String, dynamic> vals = {
      'Rate': rate,
      if (useValue) 'Value': value,
      if (buff != null) 'Turn': hasTurnCount ? turn : -1,
      if (buff != null) 'Count': hasTurnCount ? count : -1,
    };

    return NiceFunction(
      funcId: -func.funcId,
      funcType: func.funcType,
      funcTargetType: target,
      funcTargetTeam: FuncApplyTarget.all,
      funcPopupText: func.funcPopupText,
      funcPopupIcon: func.funcPopupIcon,
      functvals: func.functvals.toList(),
      vals: func.vals.toList(),
      buffs: [?buff],
      svals: [DataVals(vals)],
    );
  }

  // common used

  static CustomFuncData _buff(int funcId, int buffId, [bool hasValue = true]) =>
      CustomFuncData(funcId: funcId, buffId: buffId, useValue: hasValue);
  static CustomFuncData _debuff(int funcId, int buffId, [bool hasValue = true]) =>
      CustomFuncData(funcId: funcId, buffId: buffId, useValue: hasValue, target: FuncTargetType.enemyAll);

  static CustomFuncData get gainNp => CustomFuncData(funcId: -476);
  static CustomFuncData get gainStar => CustomFuncData(funcId: -460);
  static CustomFuncData get upDamage => _buff(-1077, 129);
  static CustomFuncData get upAtk => _buff(-146, 126);
  static CustomFuncData get upQuick => _buff(-100, 100);
  static CustomFuncData get upArts => _buff(-109, 101);
  static CustomFuncData get upBuster => _buff(-118, 102);
  static CustomFuncData get upNpDamage => _buff(-247, 138);
  static CustomFuncData get upQuickAtk => _buff(-30181, 30070);
  static CustomFuncData get upArtsAtk => _buff(-30182, 30071);
  static CustomFuncData get upBusterAtk => _buff(-30183, 30072);
  static CustomFuncData get addDamage => _buff(-265, 136);
  static CustomFuncData get upChargeTd => _buff(-753, 227);
  static CustomFuncData get upCriticaldamage => _buff(-199, 142);
  static CustomFuncData get upDropNp => _buff(-336, 140);
  static CustomFuncData get upCriticalpoint => _buff(-295, 117);
  static CustomFuncData get regainNp => _buff(-324, 119);
  static CustomFuncData get breakAvoidance => _buff(-288, 154, false);
  static CustomFuncData get pierceInvincible => _buff(-510, 189, false);
  static CustomFuncData get downDef => _debuff(-197, 148);
  static CustomFuncData get downQuick => _debuff(-1596, 504);
  static CustomFuncData get downArts => _debuff(-1602, 505);
  static CustomFuncData get downBuster => _debuff(-1608, 506);
  static CustomFuncData get addSelfDamage => _debuff(-955, 150);

  static List<CustomFuncData> get allTypes => [
    gainNp,
    gainStar,
    upDamage,
    upAtk,
    upQuick,
    upArts,
    upBuster,
    upNpDamage,
    upQuickAtk,
    upArtsAtk,
    upBusterAtk,
    addDamage,
    upChargeTd,
    upCriticaldamage,
    upDropNp,
    upCriticalpoint,
    regainNp,
    breakAvoidance,
    pierceInvincible,
    downDef,
    downQuick,
    downArts,
    downBuster,
    addSelfDamage,
  ];

  static List<CustomFuncData> get tdDmgTypes => [
    upDamage,
    upAtk,
    upQuick,
    upArts,
    upBuster,
    upNpDamage,
    upQuickAtk,
    upArtsAtk,
    upBusterAtk,
    addDamage,
    upDropNp,
    upCriticalpoint,
    downDef,
    downQuick,
    downArts,
    downBuster,
    addSelfDamage,
  ];
}

@JsonSerializable(converters: [_QuestEnemyConverter(), RegionConverter()])
class TdDamageOptions {
  QuestEnemy enemy;
  List<int> supports;

  // only use some fields
  // DamageParameters params = DamageParameters();
  int enemyCount;
  PreferPlayerSvtDataSource usePlayerSvt;

  // class board & grand graph
  PreferClassBoardDataSource classBoard;
  bool grandSvt;
  PreferClassBoardDataSource grandBoard;
  bool get isUseGrandBoard => grandSvt && !grandBoard.isNone;
  BondEquipType equip2Type;
  int equip3;

  bool addDebuffImmune;
  bool addDebuffImmuneEnemy;
  bool upResistSubState; // 5000
  bool enableActiveSkills;
  bool twiceActiveSkill;
  bool twiceSkillOnTurn3;
  List<bool> appendSkills;
  // bool includeRefundAfterTd = true; // 重蓄力
  SvtLv svtLv;
  int fouHpAtk;
  int tdR3;
  int tdR4;
  int tdR5;
  int oc;
  bool fixedOC;
  Region region;
  // CE & MC
  int? ceId;
  int ceLv;
  bool ceMLB;
  int? mcId;
  int mcLv;

  CustomSkillData extraBuffs;
  @JsonKey(includeFromJson: false, includeToJson: false)
  List<(BaseSkill, int)> enemySkills = [];
  List<int> fieldTraits;
  int warId;
  int random;
  int probabilityThreshold;

  bool forceDamageNpSe;
  int? damageNpIndivSumCount;
  bool damageNpHpRatioMax;
  bool simpleMode;

  TdDamageOptions({
    QuestEnemy? enemy,
    List<int>? supports,
    this.enemyCount = 1,
    this.usePlayerSvt = PreferPlayerSvtDataSource.none,
    this.classBoard = PreferClassBoardDataSource.none,
    this.grandSvt = false,
    this.grandBoard = PreferClassBoardDataSource.none,
    this.equip2Type = BondEquipType.none,
    this.equip3 = 0,
    this.addDebuffImmune = true,
    this.addDebuffImmuneEnemy = false,
    this.upResistSubState = true,
    this.enableActiveSkills = true,
    this.twiceActiveSkill = false,
    this.twiceSkillOnTurn3 = false,
    List<bool>? appendSkills,
    this.svtLv = SvtLv.maxLv,
    this.fouHpAtk = 1000,
    this.tdR3 = 5,
    this.tdR4 = 2,
    this.tdR5 = 1,
    this.oc = 1,
    this.fixedOC = true,
    this.region = Region.jp,
    this.ceId,
    this.ceLv = 0,
    this.ceMLB = true,
    this.mcId,
    this.mcLv = 10,
    CustomSkillData? extraBuffs,
    List<int>? fieldTraits,
    this.warId = 0,
    this.random = 1000,
    this.probabilityThreshold = 1000,
    this.forceDamageNpSe = false,
    this.damageNpIndivSumCount,
    this.damageNpHpRatioMax = false,
    this.simpleMode = true,
  }) : enemy = enemy ?? QuestEnemy.blankEnemy(),
       supports = supports ?? [],
       appendSkills = List.generate(kAppendSkillNums.length, (i) => appendSkills?.getOrNull(i) ?? false),
       extraBuffs = extraBuffs ?? CustomSkillData(buffOnly: true, hasTurnCount: false),
       fieldTraits = fieldTraits ?? [];

  void initBuffs() {
    final buffMap = {for (final e in extraBuffs.effects) e.buffId: e};
    List<CustomFuncData> effects = [];
    for (final effect in CustomFuncData.tdDmgTypes) {
      final prevData = buffMap[effect.buffId];
      if (prevData == null) {
        effects.add(effect);
      } else {
        prevData
          ..funcId = effect.funcId
          ..buffId = effect.buffId
          ..useValue = effect.useValue
          ..target = FuncTargetType.self;
        effects.add(prevData);
      }
    }
    extraBuffs
      ..skillType = SkillType.passive
      ..hasTurnCount = false
      ..buffOnly = true
      ..effects = effects;
  }

  static const List<int> optionalSupports = [37, 62, 150, 215, 241, 284, 314, 316, 353, 357];

  factory TdDamageOptions.fromJson(Map<String, dynamic> json) => _$TdDamageOptionsFromJson(json);

  Map<String, dynamic> toJson() => _$TdDamageOptionsToJson(this);
}

class _QuestEnemyConverter extends JsonConverter<QuestEnemy, Map> {
  const _QuestEnemyConverter();
  @override
  QuestEnemy fromJson(Map json) => QuestEnemy.fromJson(Map.from(json));

  @override
  Map toJson(QuestEnemy enemy) => enemy.toJson();
}

enum SvtLv {
  maxLv(null), // Mash's at 70 by default
  lv90(90),
  lv100(100),
  lv120(120);

  const SvtLv(this.lv);
  final int? lv;
}

enum PreferPlayerSvtDataSource {
  none,
  current,
  target;

  bool get isNone => this == PreferPlayerSvtDataSource.none;

  PreferPlayerSvtDataSource resolve(bool favorite) => favorite && !isNone ? this : none;

  String get shownName => switch (this) {
    none => S.current.disabled,
    current => S.current.current_,
    target => S.current.target,
  };
  String get detailName => switch (this) {
    none => S.current.default_lvs,
    current => S.current.current_,
    target => S.current.target,
  };
}

enum PreferClassBoardDataSource {
  none,
  current,
  target,
  full;

  bool get isNone => this == none;

  String get shownName {
    return switch (this) {
      PreferClassBoardDataSource.none => S.current.disabled,
      PreferClassBoardDataSource.current => S.current.current_,
      PreferClassBoardDataSource.target => S.current.target,
      PreferClassBoardDataSource.full => "Max",
    };
  }

  ClassBoardPlan getPlan(ClassBoard board, {User? user}) {
    switch (this) {
      case none:
        return ClassBoardPlan();
      case current:
        return user == null ? board.status : user.classBoards[board.id] ?? ClassBoardPlan();
      case target:
        if (user == null) return board.plan_;
        final currentPlan = user.classBoards[board.id];
        final targetPlan = user.curPlan_.classBoards[board.id];
        return ClassBoardPlan(
          unlockedSquares: {...?targetPlan?.unlockedSquares, ...?currentPlan?.unlockedSquares},
          enhancedSquares: {...?targetPlan?.enhancedSquares, ...?currentPlan?.enhancedSquares},
        );
      case full:
        return ClassBoardPlan.full(board);
    }
  }
}

enum BondEquipType {
  none,
  bond,
  skillChange;

  String get shownName {
    return switch (this) {
      none => 'None',
      bond => S.current.bond_craft,
      skillChange => "50NP",
    };
  }
}

enum FollowerType {
  none(0),
  friend(1),
  notFriend(2),
  npc(3),
  npcNoTd(4),
  follow(5);

  const FollowerType(this.value);
  final int value;
}

enum SupportSvtType {
  none,
  friend,
  npc;

  bool get isSupport => this != SupportSvtType.none;

  String get shownName {
    switch (this) {
      case SupportSvtType.none:
        return S.current.item_own;
      case SupportSvtType.friend:
        return S.current.support_servant_short;
      case SupportSvtType.npc:
        return 'NPC';
    }
  }

  static SupportSvtType fromFollowerType(int value) {
    final type = FollowerType.values.firstWhereOrNull((e) => e.value == value);
    switch (type) {
      case FollowerType.none || null:
        return none;
      case FollowerType.friend || FollowerType.notFriend || FollowerType.follow:
        return friend;
      case FollowerType.npc || FollowerType.npcNoTd:
        return npc;
    }
  }
}

@JsonSerializable()
class BattleReplayDelegateData {
  static List<int>? _readTdTypeChanges(Map data, String key) {
    List? values = data[key];
    if (values == null) return null;
    return values.map<int>((e) {
      if (e is int) return e;
      return CardType.values.firstWhere((card) => card.name == e).value;
    }).toList();
  }

  List<int?> actWeightSelections;
  List<int?> skillActSelectSelections;
  @JsonKey(readValue: BattleReplayDelegateData._readTdTypeChanges)
  List<int> tdTypeChanges;
  List<int?> ptRandomIndexes;
  List<bool> canActivateDecisions;
  List<int> damageSelections;
  List<List<int>> replaceMemberIndexes; // [(x,y)]
  @JsonKey(includeIfNull: false)
  int? finalChapterRaidClearCount;

  BattleReplayDelegateData({
    List<int?>? actWeightSelections,
    List<int?>? skillActSelectSelections,
    List<int>? tdTypeChanges,
    List<int?>? ptRandomIndexes,
    List<bool>? canActivateDecisions,
    List<int>? damageSelections,
    List<List<int>>? replaceMemberIndexes,
    this.finalChapterRaidClearCount,
  }) : actWeightSelections = actWeightSelections ?? [],
       skillActSelectSelections = skillActSelectSelections ?? [],
       tdTypeChanges = tdTypeChanges ?? [],
       ptRandomIndexes = ptRandomIndexes ?? [],
       canActivateDecisions = canActivateDecisions ?? [],
       damageSelections = damageSelections ?? [],
       replaceMemberIndexes = replaceMemberIndexes ?? [];

  factory BattleReplayDelegateData.fromJson(Map<String, dynamic> json) => _$BattleReplayDelegateDataFromJson(json);

  Map<String, dynamic> toJson() {
    final data = _$BattleReplayDelegateDataToJson(this);
    data.removeWhere((key, value) => value is List && value.isEmpty);
    return data;
  }

  BattleReplayDelegateData copy() {
    return BattleReplayDelegateData.fromJson(toJson());
  }
}

@JsonSerializable()
class BattleActionOptions {
  int playerTarget;
  int enemyTarget;
  int random;
  int threshold;
  // for upload data, this is not allowed
  @JsonKey(includeFromJson: false, includeToJson: false)
  bool tailoredExecution;

  BattleActionOptions({
    this.playerTarget = 0,
    this.enemyTarget = 0,
    this.random = 900,
    this.threshold = 1000,
    this.tailoredExecution = false,
  });

  factory BattleActionOptions.fromJson(Map<String, dynamic> json) => _$BattleActionOptionsFromJson(json);

  Map<String, dynamic> toJson() => _$BattleActionOptionsToJson(this);
}

enum BattleRecordDataType { base, skill, attack }

@JsonSerializable(includeIfNull: false)
class BattleRecordData {
  BattleRecordDataType type;
  int? svt;
  int? skill;
  List<BattleAttackRecordData>? attacks;
  BattleActionOptions options;

  BattleRecordData({
    this.type = BattleRecordDataType.base,
    this.svt,
    this.skill,
    this.attacks,
    BattleActionOptions? options,
  }) : options = options ?? BattleActionOptions();

  BattleRecordData.skill({this.svt, this.skill, BattleActionOptions? options})
    : type = BattleRecordDataType.skill,
      options = options ?? BattleActionOptions();

  BattleRecordData.attack({List<BattleAttackRecordData>? attacks, BattleActionOptions? options})
    : type = BattleRecordDataType.attack,
      attacks = attacks ?? [],
      options = options ?? BattleActionOptions();

  factory BattleRecordData.fromJson(Map<String, dynamic> json) => _$BattleRecordDataFromJson(json);

  Map<String, dynamic> toJson() => _$BattleRecordDataToJson(this);

  bool usedMysticCode(int checkIndex) {
    return type == BattleRecordDataType.skill && svt == null && skill == checkIndex;
  }

  bool containsTdCardType(int cardType) {
    return attacks?.any((cardAction) => cardAction.isTD && CardType.matches(cardAction.cardType, cardType)) ?? false;
  }

  int countCrits() {
    return attacks?.where((e) => e.critical).length ?? 0;
  }

  int countNormalAttacks() {
    return attacks?.where((e) => !e.isTD && !CardType.isExtra(e.cardType)).length ?? 0;
  }

  int countTdAttacks() {
    return attacks?.where((e) => e.isTD).length ?? 0;
  }
}

@JsonSerializable()
class BattleAttackRecordData {
  int svt;
  int? card;
  bool isTD;
  bool critical;
  @CardTypeConverter()
  int cardType;

  BattleAttackRecordData({this.svt = 0, this.card, this.isTD = false, this.critical = false, this.cardType = 0});

  factory BattleAttackRecordData.fromJson(Map<String, dynamic> json) => _$BattleAttackRecordDataFromJson(json);

  Map<String, dynamic> toJson() => _$BattleAttackRecordDataToJson(this);
}

enum BondReleaseReference {
  jp,
  cn,
  tw,
  na,
  kr,
  questClosedAt;

  Region get region => switch (this) {
    cn => Region.cn,
    tw => Region.tw,
    na => Region.na,
    kr => Region.kr,
    jp || questClosedAt => Region.jp,
  };
}

@JsonSerializable()
class FormationBondOption {
  BattleTeamFormation teamFormation;
  // Keep the id/phase reference when loading fails so it can be retried.
  BattleQuestInfo? quest;
  bool enableEvent;
  // <eventId, <campaign idx, enabled>>
  Map<int, Map<int, bool>> campaigns;
  int? fixedDate;
  List<FormationBondSvtBonus> svtBonus;
  bool frontlineBonus;
  int teapotTimes;
  int? maxCost;
  bool favoriteSvtOnly;
  bool favoriteSvtEquipOnly;
  BondReleaseReference releaseReference;
  int maxBond;
  bool bondNotFullOnly;
  Set<int> excludedSvts;
  Set<int> extraAllowedSvts;
  Set<int> excludedCes;

  /// Usable formation positions, including support.
  int maxServants;
  bool searchFixedAscensions;
  int? maxGrandServants;

  FormationBondOption({
    BattleTeamFormation? teamFormation,
    BattleQuestInfo? quest,
    this.enableEvent = true,
    Map<int, Map<int, bool>>? campaigns,
    this.fixedDate,
    List<FormationBondSvtBonus>? svtBonus,
    this.frontlineBonus = true,
    this.teapotTimes = 1,
    this.maxCost,
    this.favoriteSvtOnly = true,
    this.favoriteSvtEquipOnly = true,
    this.releaseReference = BondReleaseReference.jp,
    this.maxBond = 15,
    this.bondNotFullOnly = false,
    Set<int>? excludedSvts,
    Set<int>? extraAllowedSvts,
    Set<int>? excludedCes,
    this.maxServants = 6,
    this.searchFixedAscensions = true,
    this.maxGrandServants,
  }) : quest = quest ?? BattleQuestInfo(id: 94137202, phase: 1, enemyHash: null),
       teamFormation = teamFormation ?? BattleTeamFormation(),
       campaigns = campaigns ?? {},
       svtBonus = svtBonus ?? List.generate(6, (_) => FormationBondSvtBonus()),
       excludedSvts = excludedSvts ?? {},
       extraAllowedSvts = extraAllowedSvts ?? {},
       excludedCes = excludedCes ?? {};

  factory FormationBondOption.fromJson(Map<String, dynamic> json) {
    final option = _$FormationBondOptionFromJson(json);
    // The new-construction default must not replace an existing empty selection.
    if (json['quest'] == null) option.quest = null;
    if (json['favoriteSvtOnly'] == null && json['favoriteOnly'] is bool) {
      final legacy = json['favoriteOnly'] as bool;
      option.favoriteSvtOnly = legacy;
      option.favoriteSvtEquipOnly = legacy;
    }
    return option;
  }

  Map<String, dynamic> toJson() => _$FormationBondOptionToJson(this);

  FormationBondOption copy() {
    final option = FormationBondOption(
      teamFormation: teamFormation.copy(),
      quest: quest,
      enableEvent: enableEvent,
      campaigns: {for (final entry in campaigns.entries) entry.key: Map.of(entry.value)},
      fixedDate: fixedDate,
      svtBonus: [for (final bonus in svtBonus) bonus.copy()],
      frontlineBonus: frontlineBonus,
      teapotTimes: teapotTimes,
      maxCost: maxCost,
      favoriteSvtOnly: favoriteSvtOnly,
      favoriteSvtEquipOnly: favoriteSvtEquipOnly,
      releaseReference: releaseReference,
      maxBond: maxBond,
      bondNotFullOnly: bondNotFullOnly,
      excludedSvts: Set.of(excludedSvts),
      extraAllowedSvts: Set.of(extraAllowedSvts),
      excludedCes: Set.of(excludedCes),
      maxServants: maxServants,
      searchFixedAscensions: searchFixedAscensions,
      maxGrandServants: maxGrandServants,
    );
    option.quest = quest?.copy();
    return option;
  }
}

@JsonSerializable()
class FormationBondSvtBonus {
  int addValue;
  int addRate;
  bool isBond15;
  bool isBondReachLimit;

  FormationBondSvtBonus({this.addValue = 0, this.addRate = 0, this.isBond15 = false, this.isBondReachLimit = false});

  factory FormationBondSvtBonus.fromJson(Map<String, dynamic> json) => _$FormationBondSvtBonusFromJson(json);

  Map<String, dynamic> toJson() => _$FormationBondSvtBonusToJson(this);

  FormationBondSvtBonus copy() => FormationBondSvtBonus(
    addValue: addValue,
    addRate: addRate,
    isBond15: isBond15,
    isBondReachLimit: isBondReachLimit,
  );
}
