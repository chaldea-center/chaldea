// ignore_for_file: non_constant_identifier_names

import 'package:material_ui/material_ui.dart';

import 'package:chaldea/app/modules/buff/buff_detail.dart';
import 'package:chaldea/utils/utils.dart';

import '../../app/app.dart';
import '../../app/tools/gamedata_loader.dart';
import '../db.dart';
import '_helper.dart';
import 'common.dart';
import 'const_data.dart';
import 'func.dart' show FuncType;
import 'mappings.dart';
import 'skill.dart' show FuncTargetType;
import 'vals.dart';

part '../../generated/models/gamedata/buff.g.dart';

@JsonSerializable()
class Buff with RouteInfo {
  final int id;
  final String name;
  final String detail;
  final String? icon;
  @BuffTypeConverter()
  final BuffType type;
  final int buffGroup;
  final BuffScript script;
  Map<String, dynamic> get originalScript => script.source;
  @TraitListConverter()
  final List<int> vals;
  @TraitListConverter()
  final List<int> tvals; // not for game play
  @TraitListConverter()
  final List<int> ckSelfIndv;
  @TraitListConverter()
  final List<int> ckOpIndv;
  final int maxRate; // don't set default value in api-c

  Buff({
    required this.id,
    required this.name,
    required this.detail,
    this.icon,
    this.type = BuffType.unknown,
    this.buffGroup = 0,
    BuffScript? script,
    Map<String, dynamic>? originalScript,
    this.vals = const [],
    this.tvals = const [],
    this.ckSelfIndv = const [],
    this.ckOpIndv = const [],
    this.maxRate = 0,
  }) : script = (script ?? BuffScript())..setSource(originalScript);

  @override
  String get route => Routes.buffI(id);
  @override
  void routeTo({Widget? child, bool popDetails = false, Region? region}) {
    return super.routeTo(
      child: child ?? BuffDetailPage(buff: this, region: region),
      popDetails: popDetails,
    );
  }

  Transl<String, String> get lName {
    if (name.isNotEmpty) return Transl.buffNames(name);
    // Some enum keys have a dedicated name template, e.g. addIndividuality.
    if (Transl.md.buffNames.containsKey(type.name)) return Transl.buffNames(type.name);
    return Transl.buffType(type);
  }

  Transl<String, String> get lDetail => Transl.buffDetail(detail);

  List<BuffAction> get buffActions => type.buffActions;

  static String formatRate(BuffType type, int rate) {
    int? base = type.percentBase;
    if (base == null) return rate.toString();
    return rate.format(percent: true, base: base);
  }

  factory Buff.fromJson(Map<String, dynamic> json) {
    return GameDataLoader.instance.tmp.getBuff(json["id"] as int, () => _$BuffFromJson(json));
  }

  Map<String, dynamic> toJson() => _$BuffToJson(this);

  int? get percentBase => type.percentBase;
}

@JsonSerializable()
class BuffRelationOverwrite {
  final Map<int, Map<int, RelationOverwriteDetail>> atkSide;
  final Map<int, Map<int, RelationOverwriteDetail>> defSide;

  BuffRelationOverwrite({
    Map<dynamic, Map<dynamic, RelationOverwriteDetail>> atkSide = const {},
    Map<dynamic, Map<dynamic, RelationOverwriteDetail>> defSide = const {},
  }) : atkSide = _resolve(atkSide),
       defSide = _resolve(defSide);

  static Map<int, Map<int, RelationOverwriteDetail>> _resolve(Map<dynamic, Map<dynamic, RelationOverwriteDetail>> src) {
    final Map<int, Map<int, RelationOverwriteDetail>> result = {};
    for (final (cls1, details) in src.items) {
      final clsId1 = SvtClassConverter.parseClassId(cls1);
      if (clsId1 == 0) continue;
      final v = result[clsId1] = {};
      for (final (cls2, detail) in details.items) {
        final clsId2 = SvtClassConverter.parseClassId(cls2);
        if (clsId2 == 0) continue;
        v[clsId2] = detail;
      }
    }
    return result;
  }

  factory BuffRelationOverwrite.fromJson(Map<String, dynamic> json) => _$BuffRelationOverwriteFromJson(json);

  Map<String, dynamic> toJson() => _$BuffRelationOverwriteToJson(this);
}

@JsonSerializable()
class RelationOverwriteDetail {
  int damageRate;
  ClassRelationOverwriteType type;

  RelationOverwriteDetail({required this.damageRate, required this.type});

  factory RelationOverwriteDetail.fromJson(Map<String, dynamic> json) => _$RelationOverwriteDetailFromJson(json);

  Map<String, dynamic> toJson() => _$RelationOverwriteDetailToJson(this);
}

enum BuffCheckIndivType {
  orType(0),
  andType(1),
  bothOrOnlyInGroup(2), // bothOrType
  bothAndAllType(3), // bothAndType
  bothOrAll(4);

  const BuffCheckIndivType(this.value);
  final int value;
}

@JsonSerializable(includeIfNull: false)
class BuffScript with DataScriptBase {
  int? checkIndvType; // 1-AND, default-OR
  bool get checkIndvTypeAnd => checkIndvType == 1 || checkIndvType == 3;

  @BuffTypeConverter()
  List<BuffType>? CheckOpponentBuffTypes;
  BuffRelationOverwrite? relationId;
  int? get INDIVIDUALITIE => const TraitConverter().fromJsonNull(source["INDIVIDUALITIE"]); // self indiv?
  int? get INDIVIDUALITIE_COUNT_ABOVE => toInt('INDIVIDUALITIE_COUNT_ABOVE'); // "≥", only for `INDIVIDUALITIE`
  int? get INDIVIDUALITIE_COUNT_BELOW => toInt('INDIVIDUALITIE_COUNT_BELOW'); // "≤", only for `INDIVIDUALITIE`
  List<int>? get INDIVIDUALITIE_AND => const TraitListConverter().fromJsonNull(source["INDIVIDUALITIE_AND"]);
  List<int>? get INDIVIDUALITIE_OR => const TraitListConverter().fromJsonNull(source["INDIVIDUALITIE_OR"]);
  int? get individualityCondTargetType => toInt('individualityCondTargetType');

  /// JP BuffEntity.BuffConditionIndividualityData.CompareValue defaults to at least one matching actor.
  String get individualityTargetCount {
    final condition = source['individualityTargetCount']?.toString();
    return condition == null || condition.isEmpty ? '>=1' : condition;
  }

  static final _nonDigits = RegExp(r'[^0-9]');

  /// Used by BuffConditionIndividualityData.CompareValue via BattleUtility.CheckValueSatisfiesCondition
  /// and ParseConditionValue, and directly by CondBuffValueData.CompareValue in the JP client.
  /// The entire string selects one operator and one Int32 threshold, including when it contains a slash.
  /// `<` / `>` are strict unless the string contains '='.
  static bool matchesValueCondition(int value, String condition) {
    final parsed = int.tryParse(condition.replaceAll(_nonDigits, ''));
    final threshold = parsed != null && parsed <= 0x7fffffff ? parsed : 0;
    if (condition.contains('!=') || condition.contains('<>')) return value != threshold;

    final inclusive = condition.contains('=');
    if (condition.contains('>')) return inclusive ? value >= threshold : value > threshold;
    if (condition.contains('<')) return inclusive ? value <= threshold : value < threshold;
    return value == threshold;
  }

  List<int>? get UpBuffRateBuffIndiv =>
      const TraitListConverter().fromJsonNull(source["UpBuffRateBuffIndiv"]); // Oberon
  int? get TargetIndiv => const TraitConverter().fromJsonNull(source["TargetIndiv"]);
  BuffConvert? convert;

  String? get ReleaseText => source['ReleaseText'];
  int? get DamageRelease => toInt('DamageRelease'); // remove this buff when receive damage
  int? get HP_LOWER => toInt('HP_LOWER'); // Passionlip
  int? get HP_HIGHER => toInt('HP_HIGHER'); // buff 5297
  String? get CounterMessage => source['CounterMessage'];
  String? get avoidanceText => source['avoidanceText'];
  String? get gutsText => source['gutsText'];
  String? get missText => source['missText'];
  int? get AppId => toInt('AppId');
  int? get IncludeIgnoreIndividuality => toInt('IncludeIgnoreIndividuality');
  int? get ProgressSelfTurn => toInt('ProgressSelfTurn');
  int? get extendLowerLimit => toInt('extendLowerLimit');
  int? get useFirstTimeInTurn => toInt('useFirstTimeInTurn');
  int? get fromMasterEquip => toInt('fromMasterEquip');
  int? get fromCommandSpell => toInt('fromCommandSpell');
  int? get ExcludeUnSubStateIndiv => toInt('ExcludeUnSubStateIndiv');

  int? get IndvAddBuffPassive => toInt('IndvAddBuffPassive');
  List<int>? get ckSelfCountIndividuality => toList('ckSelfCountIndividuality');
  List<int>? get ckOpCountIndividuality => toList('ckOpCountIndividuality');
  int? get ckIndvCountAbove => toInt('ckIndvCountAbove');
  int? get ckIndvCountBelow => toInt('ckIndvCountBelow');
  int? get condGrantorRelativePosition => toInt('condGrantorRelativePosition');

  List<List<int>>? get NotPierceIndividuality =>
      const Trait2dListConverter().fromJsonNull(source["NotPierceIndividuality"]);

  List<CondBuffValueData>? get condBuffValue {
    final v = source['condBuffValue'];
    if (v == null || v is! List || v.isEmpty) return null;
    return [for (final x in v) CondBuffValueData.fromJson(Map.from(x))];
  }

  List<BuffScript>? get INDIVIDUALITIE_MULTI_OR {
    final v = source['INDIVIDUALITIE_MULTI_OR'];
    if (v == null || v is! List || v.isEmpty) return null;
    return [for (final x in v) BuffScript.fromJson(Map.from(x))..setSource(Map.from(x))];
  }

  BuffScript({this.checkIndvType, this.CheckOpponentBuffTypes, this.relationId, this.convert});

  factory BuffScript.fromJson(Map<String, dynamic> json) => _$BuffScriptFromJson(json);

  Map<String, dynamic> toJson() => Map.from(source)..addAll(_$BuffScriptToJson(this));
}

@JsonSerializable(includeIfNull: false)
class CondBuffValueData {
  int? buffType;
  String? condValue;
  List<int>? buffIndividualitie;
  int? buffCheckIndvType;
  int? valueCondTargetType;
  int? filterActivePassive;
  int? filterSubStateEnable;

  bool get checkIndvTypeAnd => buffCheckIndvType == 1 || buffCheckIndvType == 3;
  BuffConditionTargetType? get valueCondTargetTypeEnum => BuffConditionTargetType.fromId(valueCondTargetType ?? -1);

  CondBuffValueData({
    this.buffType,
    this.condValue,
    this.buffIndividualitie,
    this.buffCheckIndvType,
    this.valueCondTargetType,
    this.filterActivePassive,
    this.filterSubStateEnable,
  });

  factory CondBuffValueData.fromJson(Map<String, dynamic> json) => _$CondBuffValueDataFromJson(json);

  Map<String, dynamic> toJson() => _$CondBuffValueDataToJson(this);
}

// Conditional Battle Buff, need to update act state
enum BuffConditionType {
  HP_HIGHER(0), // ignore: constant_identifier_names
  HP_LOWER(1), // ignore: constant_identifier_names
  INDIVIDUALITIE(2), // ignore: constant_identifier_names
  INDIVIDUALITIE_OR(3), // ignore: constant_identifier_names
  INDIVIDUALITIE_AND(4); // ignore: constant_identifier_names

  const BuffConditionType(this.value);
  final int value;
}

/// Convert [targets] to [convertBuffs]
@JsonSerializable(includeIfNull: false)
class BuffConvert {
  BuffConvertLimitType targetLimit;
  BuffConvertType convertType;
  //  list[int] | list[NiceTrait] | list[dict[str, Any]=Buff]
  @protected
  List<dynamic> targets;
  List<Buff> targetBuffs;
  List<Buff> convertBuffs;
  BuffConvertScript? script;
  int effectId;
  @TraitListConverter()
  List<int> targetIndividualities;

  BuffConvert({
    this.targetLimit = BuffConvertLimitType.all,
    this.convertType = BuffConvertType.none,
    this.targets = const [],
    this.targetBuffs = const [],
    this.targetIndividualities = const [],
    this.convertBuffs = const [],
    this.script,
    this.effectId = 0,
  });

  factory BuffConvert.fromJson(Map<String, dynamic> json) => _$BuffConvertFromJson(json);

  Map<String, dynamic> toJson() => _$BuffConvertToJson(this);
}

@JsonSerializable()
class BuffConvertScript {
  List<String>? OverwritePopupText;
  BuffConvertScript({this.OverwritePopupText});
  factory BuffConvertScript.fromJson(Map<String, dynamic> json) => _$BuffConvertScriptFromJson(json);

  Map<String, dynamic> toJson() => _$BuffConvertScriptToJson(this);
}

enum BuffConvertType { none, buff, individuality }

enum BuffConvertLimitType { all, self }

enum ClassRelationOverwriteType { overwriteForce, overwriteMoreThanTarget, overwriteLessThanTarget }

class BuffTypeConverter extends JsonConverter<BuffType, String> {
  const BuffTypeConverter();

  @override
  BuffType fromJson(String value) {
    BuffType? result = decodeEnumNullable(_$BuffTypeEnumMap, value) ?? deprecatedTypes[value];
    if (result == null) {
      int? intValue = ConstGameData.deprecatedEnums['BuffType']?[value];
      if (intValue != null) {
        result = BuffType.fromId(intValue);
      }
    }
    return result ?? BuffType.unknown;
  }

  @override
  String toJson(BuffType obj) => _$BuffTypeEnumMap[obj] ?? obj.name;

  static Map<String, BuffType> deprecatedTypes = {
    "commandattackFunction": BuffType.commandattackAfterFunction,
    "upDefencecommanDamage": BuffType.upDefenceCommanddamage,
    "downDefencecommanDamage": BuffType.downDefenceCommanddamage,
    "attackFunction": BuffType.attackAfterFunction,
    "commandcodeattackFunction": BuffType.commandcodeattackBeforeFunction,
    // //
    // "upSelfdamage": BuffType.upDefenceDamage,
    // "downSelfdamage": BuffType.downDefenceDamage,
    // "downCommanstar": BuffType.downCommandstar,
    // "downCommandnpLegacy": BuffType.downCommandnp,
  };
}

@JsonEnum(alwaysCreate: true)
enum BuffType {
  unknown(-2), // custom
  invalid(-1),
  none(0),
  upCommandatk(1),
  upStarweight(2),
  upCriticalpoint(3),
  downCriticalpoint(4),
  regainNp(5),
  regainStar(6),
  regainHp(7),
  reduceHp(8),
  upAtk(9),
  downAtk(10),
  upDamage(11),
  downDamage(12),
  addDamage(13),
  subDamage(14),
  upNpdamage(15),
  downNpdamage(16),
  upDropnp(17),
  upCriticaldamage(18),
  downCriticaldamage(19),
  upSelfdamage(20), // Deprecated, move to upDefenceDamage(214)
  downSelfdamage(21), // Deprecated, move to downDefenceDamage(215)
  addSelfdamage(22),
  subSelfdamage(23),
  avoidance(24),
  breakAvoidance(25),
  invincible(26),
  upGrantstate(27),
  downGrantstate(28),
  upTolerance(29),
  downTolerance(30),
  avoidState(31),
  donotAct(32),
  donotSkill(33),
  donotNoble(34),
  donotRecovery(35),
  disableGender(36),
  guts(37),
  upHate(38),
  addIndividuality(40),
  subIndividuality(41),
  upDefence(42),
  downDefence(43),
  upCommandstar(50),
  upCommandnp(51),
  upCommandall(52),
  downCommandall(60),
  downStarweight(61),
  reduceNp(62),
  downDropnp(63),
  upGainHp(64),
  downGainHp(65),
  downCommandatk(66),
  downCommanstar(67), // Deprecated, moved to downCommandstar(224)
  downCommandnpLegacy(68), // Deprecated, moved to downCommandnp(221)
  upCriticalrate(70),
  downCriticalrate(71),
  pierceInvincible(72),
  avoidInstantdeath(73),
  upResistInstantdeath(74),
  upNonresistInstantdeath(75),
  delayFunction(76),
  regainNpUsedNoble(77),
  deadFunction(78),
  upMaxhp(79),
  downMaxhp(80),
  addMaxhp(81),
  subMaxhp(82),
  battlestartFunction(83),
  wavestartFunction(84),
  selfturnendFunction(85),
  damageFunction(86),
  upGivegainHp(87),
  downGivegainHp(88),
  commandattackAfterFunction(89), // commandattackFunction
  deadattackFunction(90),
  upSpecialdefence(91),
  downSpecialdefence(92),
  upDamagedropnp(93),
  downDamagedropnp(94),
  entryFunction(95),
  upChagetd(96),
  reflectionFunction(97),
  upGrantSubstate(98),
  downGrantSubstate(99),
  upToleranceSubstate(100),
  downToleranceSubstate(101),
  upGrantInstantdeath(102),
  downGrantInstantdeath(103),
  gutsRatio(104),
  upDefencecommandall(105),
  downDefencecommandall(106),
  overwriteBattleclass(107),
  overwriteClassrelatioAtk(108),
  overwriteClassrelatioDef(109),
  upDamageIndividuality(110),
  downDamageIndividuality(111),
  upDamageIndividualityActiveonly(112),
  downDamageIndividualityActiveonly(113),
  upNpturnval(114),
  downNpturnval(115),
  multiattack(116),
  upGiveNp(117),
  downGiveNp(118),
  upResistanceDelayNpturn(119),
  downResistanceDelayNpturn(120),
  pierceDefence(121),
  upGutsHp(122),
  downGutsHp(123),
  upFuncgainNp(124),
  downFuncgainNp(125),
  upFuncHpReduce(126),
  downFuncHpReduce(127),
  upDefenceCommanddamage(128), // upDefencecommanDamage
  downDefenceCommanddamage(129), // downDefencecommanDamage
  npattackPrevBuff(130),
  fixCommandcard(131),
  donotGainnp(132),
  fieldIndividuality(133),
  donotActCommandtype(134),
  upDamageEventPoint(135),
  upDamageSpecial(136),
  attackAfterFunction(137), // attackFunction
  commandcodeattackBeforeFunction(138), // commandcodeattackFunction
  donotNobleCondMismatch(139),
  donotSelectCommandcard(140),
  donotReplace(141),
  shortenUserEquipSkill(142),
  tdTypeChange(143),
  overwriteClassRelation(144),
  tdTypeChangeArts(145),
  tdTypeChangeBuster(146),
  tdTypeChangeQuick(147),
  commandattackBeforeFunction(148),
  gutsFunction(149),
  upCriticalRateDamageTaken(150),
  downCriticalRateDamageTaken(151),
  upCriticalStarDamageTaken(152),
  downCriticalStarDamageTaken(153),
  skillRankUp(154),
  avoidanceIndividuality(155),
  changeCommandCardType(156),
  specialInvincible(157),
  preventDeathByDamage(158),
  commandcodeattackAfterFunction(159),
  attackBeforeFunction(160),
  donotSkillSelect(161),
  buffRate(162),
  invisibleBattleChara(163),
  counterFunction(165),
  notTargetSkill(166),
  hpReduceToRegain(167),
  selfturnstartFunction(168),
  overwriteDeadType(169),
  upActionCount(170),
  downActionCount(171),
  shiftGuts(172),
  shiftGutsRatio(173),
  masterSkillValueUp(174),
  buffConvert(175),
  subFieldIndividuality(176),
  commandcodeattackBeforeFunctionMainOnly(177),
  commandcodeattackAfterFunctionMainOnly(178),
  commandattackBeforeFunctionMainOnly(179),
  commandattackAfterFunctionMainOnly(180),
  attackBeforeFunctionMainOnly(181),
  attackAfterFunctionMainOnly(182),
  warBoardNotAttacked(183),
  warBoardIgnoreDefeatpoint(184),
  skillAfterFunction(185),
  treasureDeviceAfterFunction(186),
  skillAfterFunctionMainOnly(187),
  treasureDeviceAfterFunctionMainOnly(188),
  preventInvisibleWhenInstantDeath(189),
  overwriteSubattribute(190),
  avoidanceAttackDeathDamage(191),
  avoidFunctionExecuteSelf(192),
  pierceSubdamage(193),
  continueFunction(194),
  addSpecialdamage(195),
  subSpecialdamage(196),
  addFuncHpReduce(197),
  subFuncHpReduce(198),
  changeBgm(199),
  confirmCommandFunction(200),
  skillBeforeFunction(201),
  skillTargetedBeforeFunction(202),
  fieldIndividualityChangedFunction(203),
  treasureDeviceBeforeFunction(204),
  stepInAfterFunction(205),
  shortenSkillAfterUseSkill(206),
  pierceSpecialInvincible(207),
  functionedFunction(208),
  donotActCommandcard(209),
  upNpdamageIndividualitySum(210),
  comboStartFunction(211),
  comboEndFunction(212),
  overwriteSvtCardType(213),
  upDefenceDamage(214), // relacing upSelfdamage(20)
  downDefenceDamage(215), // replacing downSelfdamage(21)
  upDefenceCriticaldamage(216),
  downDefenceCriticaldamage(217),
  upDefenceNpdamage(218),
  downDefenceNpdamage(219),
  upDefenceCommandnp(220),
  downCommandnp(221), // replacing downCommandnp(68)
  downDefenceCommandnp(222),
  upDefenceCommandstar(223),
  downCommandstar(224), // replacing downCommanstar(67)
  downDefenceCommandstar(225),
  wavestartAnimationBeforeFunction(226),
  subFixedSelfdamage(227),
  overwriteFixedDefenceDamage(228),
  extendActionCount(229),
  gutsBeforeFunction(230),
  overwriteBuffUseRate(231),
  upBuffUseRate(232),
  downBuffUseRate(233),
  reactiveDamageGainHp(234),
  upHateToGrantedOpponent(235),
  upBaseHp(236),
  addBaseHp(237),
  substituteInstantDeath(238),
  substituteAddState(239),
  otherTreasureDevicePreBeforeFunction(240),
  attackPhaseStartFunction(241),
  treasureDevicePostAfterFunction(242),
  multiDeadFunction(243),
  multiGutsFunction(244),
  multiGutsBeforeFunction(245),
  limitMaxNp(246),
  limitMinNp(247),
  lastSelfturnprogressFunction(248), // not BuffAction yet
  addMaxBattlePoint(249),
  subMaxBattlePoint(250),
  selfturnprogressFunction(251),

  /// Allows Noble Phantasm use at 0% NP or zero enemy charge.
  bufftype252(252),
  enemyTurnEndFunction(253),

  toFieldChangeField(10001),
  toFieldAvoidBuff(10002),
  toFieldSubIndividualityField(10003),
  classboardCommandSpellAfterFunction(200001);

  final int value;
  const BuffType(this.value);

  static BuffType? fromId(int v) {
    return BuffType.values.firstWhereOrNull((e) => e.value == v);
  }

  List<BuffAction> get buffActions => db.gameData.constData.buffTypeActionMap[this] ?? [];
  int? get percentBase {
    int? base = kBuffTypePercentType[this];
    for (final action in buffActions) {
      base ??= kBuffActionPercentTypes[action];
    }
    return base;
  }

  bool get isTdTypeChange =>
      const [tdTypeChange, tdTypeChangeArts, tdTypeChangeBuster, tdTypeChangeQuick].contains(this);
}

final Map<BuffType, List<BuffValueTriggerType Function(DataVals)>> kBuffValueTriggerTypes = () {
  final types = <BuffType, BuffValueTriggerType Function(DataVals)>{
    BuffType.counterFunction: (v) =>
        BuffValueTriggerType(buffType: BuffType.counterFunction, skill: v.CounterId, level: v.CounterLv ?? 0),
    BuffType.npattackPrevBuff: (v) => BuffValueTriggerType(
      buffType: BuffType.npattackPrevBuff,
      skill: v.SkillID,
      level: v.SkillLV,
      position: v.Value,
    ),
  };

  final normalTriggerBuffTypes = {
    BuffType.delayFunction,
    BuffType.deadFunction,
    BuffType.battlestartFunction,
    BuffType.wavestartFunction,
    BuffType.selfturnendFunction,
    BuffType.damageFunction,
    BuffType.commandattackAfterFunction,
    BuffType.deadattackFunction,
    BuffType.entryFunction,
    BuffType.reflectionFunction,
    BuffType.attackAfterFunction,
    BuffType.commandcodeattackBeforeFunction,
    BuffType.commandattackBeforeFunction,
    BuffType.gutsFunction,
    BuffType.commandcodeattackAfterFunction,
    BuffType.attackBeforeFunction,
    BuffType.selfturnstartFunction,
    BuffType.commandcodeattackBeforeFunctionMainOnly,
    BuffType.commandcodeattackAfterFunctionMainOnly,
    BuffType.commandattackBeforeFunctionMainOnly,
    BuffType.commandattackAfterFunctionMainOnly,
    BuffType.attackBeforeFunctionMainOnly,
    BuffType.attackAfterFunctionMainOnly,
    BuffType.skillAfterFunction,
    BuffType.treasureDeviceAfterFunction,
    BuffType.skillAfterFunctionMainOnly,
    BuffType.treasureDeviceAfterFunctionMainOnly,
    BuffType.continueFunction,
    BuffType.confirmCommandFunction,
    BuffType.skillBeforeFunction,
    BuffType.skillTargetedBeforeFunction,
    BuffType.fieldIndividualityChangedFunction,
    BuffType.treasureDeviceBeforeFunction,
    BuffType.stepInAfterFunction,
    BuffType.functionedFunction,
    BuffType.comboStartFunction,
    BuffType.comboEndFunction,
    BuffType.wavestartAnimationBeforeFunction,
    BuffType.gutsBeforeFunction,
    BuffType.otherTreasureDevicePreBeforeFunction,
    BuffType.attackPhaseStartFunction,
    BuffType.treasureDevicePostAfterFunction,
    BuffType.multiDeadFunction,
    BuffType.multiGutsFunction,
    BuffType.multiGutsBeforeFunction,
    BuffType.lastSelfturnprogressFunction,
    BuffType.selfturnprogressFunction,
    BuffType.enemyTurnEndFunction,
    BuffType.classboardCommandSpellAfterFunction,
  };

  for (final type in BuffType.values.reversed.take(5)) {
    if (type.name.endsWith('Function')) {
      assert(normalTriggerBuffTypes.contains(type), '$type is trigger function? If yes, add it');
      normalTriggerBuffTypes.add(type);
    }
  }

  for (final type in normalTriggerBuffTypes) {
    types[type] = (v) => BuffValueTriggerType(buffType: type, skill: v.Value, level: v.Value2, rate: v.UseRate);
  }

  return <BuffType, List<BuffValueTriggerType Function(DataVals)>>{
    for (final (k, v) in types.items) k: [v],
    BuffType.substituteInstantDeath: [
      (v) => BuffValueTriggerType(
        buffType: BuffType.substituteInstantDeath,
        skill: v.SubstituteSkillId,
        level: v.SubstituteSkillId,
        rate: v.SubstituteRate,
      ),
      (v) => BuffValueTriggerType(
        buffType: BuffType.substituteInstantDeath,
        skill: v.ResistSkillId,
        level: v.ResistSkillId,
        // rate: v.UseBuffResistRate,
      ),
    ],
  };
}();

final Map<FuncType, List<BuffValueTriggerType Function(DataVals)>> kFuncValueTriggerTypes = () {
  final types = <FuncType, List<BuffValueTriggerType Function(DataVals)>>{};

  for (final type in {FuncType.generateBattleSkillDrop}) {
    types[type] = [
      (v) => BuffValueTriggerType(buffType: null, funcType: type, skill: v.Value, level: v.Value2, rate: v.UseRate),
    ];
  }

  return types;
}();

class BuffValueTriggerType {
  final BuffType? buffType;
  final FuncType? funcType;
  final int? skill;
  int? level;
  final int? rate;
  final int? position;
  BuffValueTriggerType({
    required this.buffType,
    this.funcType,
    required this.skill,
    required this.level,
    this.rate,
    this.position,
  });
}

enum BuffConditionTargetType {
  none(0),
  ptAll(1),
  enemyAll(2),
  fieldAll(3),
  ptFull(4),
  enemyFull(5),
  ptOtherAll(6),
  ptOtherFull(7),
  fieldOtherAll(8),
  relativePositionPt(9);

  const BuffConditionTargetType(this.value);
  final int value;

  static BuffConditionTargetType? fromId(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return null;
  }

  // display only, don't use for battle
  FuncTargetType? toFuncTargetForDisplay() {
    return switch (this) {
      none => FuncTargetType.self,
      ptAll => FuncTargetType.ptAll,
      enemyAll => FuncTargetType.enemyAll,
      fieldAll => FuncTargetType.fieldAll,
      ptFull => FuncTargetType.ptFull,
      enemyFull => FuncTargetType.enemyFull,
      ptOtherAll => null,
      ptOtherFull => FuncTargetType.ptOtherFull,
      fieldOtherAll => null,
      relativePositionPt => null,
    };
  }

  String get dispName {
    final funcTargetType = toFuncTargetForDisplay();
    if (funcTargetType != null) return Transl.funcTargetType(funcTargetType).l;
    return name;
  }
}
