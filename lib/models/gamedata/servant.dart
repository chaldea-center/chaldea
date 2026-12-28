import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/generated/l10n.dart' show S;
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../app/app.dart';
import '../../app/tools/gamedata_loader.dart';
import '../db.dart';
import '../userdata/filter_data.dart';
import '../userdata/userdata.dart';
import '_helper.dart';
import 'common.dart';
import 'const_data.dart';
import 'constants.dart';
import 'game_card.dart';
import 'individuality.dart';
import 'item.dart';
import 'mappings.dart';
import 'quest.dart' show Gift;
import 'script.dart';
import 'skill.dart';
import 'wiki_data.dart';

part '../../generated/models/gamedata/servant.g.dart';

const int kSuperAokoSvtId = 2501500;
const int kHydeSvtId = 600710;
const int kFrancescaSvtId = 505700;
const List<int> kPlayableTransformSvtIds = [kHydeSvtId, kSuperAokoSvtId, 1002100, kFrancescaSvtId];
const String _kSuperAokoIcon = "https://static.wikia.nocookie.net/fategrandorder/images/1/15/S413NP1IconRaw.webp";
const String _kSuperAokoBorderedIcon = "https://static.wikia.nocookie.net/fategrandorder/images/c/c2/S413NP1Icon.webp";

@JsonSerializable()
class BasicServant with GameCardMixin {
  @override
  int id;
  @override
  int collectionNo;
  @override
  String name;
  String? overwriteName;
  SvtType type;
  @JsonKey(unknownEnumValue: SvtFlag.unknown)
  List<SvtFlag> flags;
  int classId;
  ServantSubAttribute attribute;
  @override
  int rarity;
  int atkMax;
  int hpMax;

  @protected
  String face;
  Map<int, BasicCostume> costume;

  BasicServant({
    required this.id,
    this.collectionNo = 0,
    this.name = "",
    this.overwriteName,
    this.type = SvtType.normal,
    this.flags = const [],
    this.classId = 0,
    this.attribute = ServantSubAttribute.none,
    this.rarity = 0,
    this.atkMax = 0,
    this.hpMax = 0,
    required this.face,
    this.costume = const {},
  }) {
    if (id == kSuperAokoSvtId && name == '蒼崎青子') {
      name = 'スーパー青子';
    }
  }

  factory BasicServant.fromJson(Map<String, dynamic> json) {
    final id = json["id"] as int;
    if (json["type"] == null) {
      // classId and attribute can be overridden
      json = Map.from(GameDataLoader.instance.tmp.gameJson!["entities"][id.toString()])..addAll(json);
    }
    return _$BasicServantFromJson(json);
  }

  bool get isUserSvt =>
      ((type == SvtType.normal || type == SvtType.heroine) && collectionNo > 0) ||
      (kPlayableTransformSvtIds.contains(id));

  bool get isCollectionSvt => collectionNo > 0 && (type == .normal || type == .heroine || type == .enemyCollection);

  bool get isServantType => const [
    SvtType.normal,
    SvtType.heroine,
    SvtType.enemy,
    SvtType.enemyCollection,
    SvtType.enemyCollectionDetail,
  ].contains(type);

  @override
  Transl<String, String> get lName => Transl.svtNames(name);

  @override
  String? get icon {
    if (id == kSuperAokoSvtId) return _kSuperAokoIcon;
    return _fixEnemyFace(face);
  }

  String? _fixEnemyFace(String? _face) {
    if (_face == null || collectionNo > 0) return _face;
    final match = RegExp(r'/(?:f_)?(\d+)\.png').firstMatch(_face);
    if (match != null) {
      final imgId = int.parse(match.group(1)!);
      int svtId = imgId ~/ 10, limit = imgId % 10;
      final limits = ConstData.svtFaceLimits[svtId];
      if (limits != null && limits.isNotEmpty && !limits.contains(limit)) {
        limit = limits.first;
        return _face.replaceFirst('$imgId', '$svtId$limit');
      }
    }
    return _face;
  }

  bool get shouldBordered =>
      type == SvtType.combineMaterial || type == SvtType.statusUp || className == SvtClass.uOlgaMarie;

  @override
  String? get borderedIcon {
    if (id == kSuperAokoSvtId) return _kSuperAokoBorderedIcon;
    return shouldBordered ? bordered(icon) : icon;
  }

  SvtClass get className => kSvtClassIds[classId] ?? SvtClass.none;
  String get clsIcon => SvtClassX.clsIcon(classId, rarity);

  @override
  String get route => Routes.servantI(id);

  String get routeIfItem {
    if (Items.specialSvtMat.contains(id)) return Routes.itemI(id);
    return route;
  }

  Map<String, dynamic> toJson() => _$BasicServantToJson(this);

  BasicServant.fromNice(Servant svt)
    : id = svt.id,
      collectionNo = svt.collectionNo,
      name = svt.name,
      overwriteName = null,
      type = svt.type,
      flags = svt.flags.toList(),
      classId = svt.classId,
      attribute = svt.attribute,
      rarity = svt.rarity,
      atkMax = svt.atkMax,
      hpMax = svt.hpMax,
      face = svt.icon ?? Atlas.common.unknownEnemyIcon,
      costume = Map.of(svt.profile.costume);
}

@JsonSerializable()
class Servant extends BasicServant {
  String ruby;
  String battleName;
  int cost;
  int lvMax; // Mash is at Lv70
  ExtraAssets extraAssets;
  Gender gender;
  @TraitListConverter()
  List<int> traits;
  @JsonKey(name: 'starAbsorb')
  int criticalWeight; // mstSvtLimit.criticalWeight
  int starGen; // mstSvt.starRate
  int instantDeathChance; // mstSvt.deathRate
  List<int> cards;
  Map<int, CardDetail> cardDetails;
  int atkBase;
  // int atkMax;
  int hpBase;
  // int hpMax;
  List<int> relateQuestIds;
  List<int> trialQuestIds;
  int growthCurve; // expType
  List<int> bondGrowth;
  List<int> expFeed;
  Map<int, List<Gift>> bondGifts;
  @protected
  int bondEquip;
  List<int> bondEquips;
  List<int> valentineEquip;
  List<ValentineScript> valentineScript;
  int? bondEquipOwner;
  int? valentineEquipOwner;
  @JsonKey(readValue: Servant._readLimits)
  Map<int, SvtLimitEntity> limits;
  AscensionAdd ascensionAdd;
  List<ServantTrait> traitAdd;
  List<ServantChange> svtChange;
  List<ServantLimitImage> ascensionImage;
  List<SvtOverwrite> overwrites;
  Map<int, LvlUpMaterial> ascensionMaterials;
  Map<int, LvlUpMaterial> skillMaterials;
  Map<int, LvlUpMaterial> appendSkillMaterials;
  Map<int, LvlUpMaterial> costumeMaterials;
  Map<int, LvlUpMaterial> get costumeMaterialsForPlan {
    final transformSvt = script?.transformInfo?.saveTransformSvt;
    if (transformSvt == null || transformSvt.profile.costume.isEmpty) return costumeMaterials;
    return {...transformSvt.costumeMaterials, ...costumeMaterials};
  }

  ServantCoin? coin;
  ServantScript? script;
  List<SvtScript> charaScripts;
  List<NiceSkill> skills;
  List<NiceSkill> classPassive;
  List<NiceSkill> extraPassive;
  List<NiceSkill> get extraPassiveNonEvent =>
      extraPassive.where((skill) => skill.extraPassive.every((e) => e.getValidEventIds().isNotEmpty)).toList();
  List<ServantAppendPassiveSkill> appendPassive;
  List<NiceTd> noblePhantasms;
  NiceLore profile;

  @override
  String get face => icon!;
  @override
  Map<int, NiceCostume> get costume => profile.costume;
  Map<int, NiceCostume> get costumesForPlan {
    final transformSvt = script?.transformInfo?.saveTransformSvt;
    if (transformSvt == null || transformSvt.profile.costume.isEmpty) return profile.costume;
    return {...costume, ...transformSvt.costume};
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  final int originalCollectionNo;
  @JsonKey(includeFromJson: false, includeToJson: false)
  late SvtExpData curveData = SvtExpData.from(
    type: growthCurve,
    atkBase: atkBase,
    atkMax: atkMax,
    hpBase: hpBase,
    hpMax: hpMax,
  );
  List<int> get atkGrowth => curveData.atk;
  List<int> get hpGrowth => curveData.hp; // [1:]
  List<int> get expGrowth => curveData.exp; // [0:]

  SvtExpData growCurveForLimit(int limitCount) {
    final ascAtkBase = getAscended(limitCount, (attr) => attr.overwriteAtkBase);
    final ascAtkMax = getAscended(limitCount, (attr) => attr.overwriteAtkMax);
    final ascHpBase = getAscended(limitCount, (attr) => attr.overwriteHpBase);
    final ascHpMax = getAscended(limitCount, (attr) => attr.overwriteHpMax);
    final ascGrowthType = getAscended(limitCount, (attr) => attr.overwriteExpType);
    if (ascHpMax != null || ascHpBase != null || ascAtkMax != null || ascAtkBase != null) {
      return SvtExpData.from(
        type: ascGrowthType ?? growthCurve,
        atkBase: ascAtkBase ?? atkBase,
        atkMax: ascAtkMax ?? atkMax,
        hpBase: ascHpBase ?? hpBase,
        hpMax: ascHpMax ?? hpMax,
      );
    }
    return curveData;
  }

  static Object? _readLimits(Map data, String key) {
    final value = data[key];
    if (value is Map) {
      return value.values.toList();
    }
    return value;
  }

  Servant({
    required super.id,
    super.collectionNo = 0,
    int? originalCollectionNo,
    super.name = "",
    this.ruby = "",
    this.battleName = "",
    super.classId = 0,
    super.type = SvtType.normal,
    super.flags = const [],
    super.rarity = 0,
    this.cost = 0,
    this.lvMax = 0,
    this.gender = Gender.unknown,
    super.attribute = ServantSubAttribute.none,
    this.atkBase = 0,
    super.atkMax = 0,
    this.hpBase = 0,
    super.hpMax = 0,
    ExtraAssets? extraAssets,
    this.traits = const [],
    this.criticalWeight = 0,
    this.starGen = 0,
    this.instantDeathChance = 0,
    List<dynamic> cards = const [],
    Map<dynamic, CardDetail> cardDetails = const {},
    this.relateQuestIds = const [],
    this.trialQuestIds = const [],
    this.growthCurve = 0,
    this.bondGrowth = const [],
    this.expFeed = const [],
    this.bondGifts = const {},
    this.bondEquip = 0,
    List<int>? bondEquips,
    this.valentineEquip = const [],
    this.valentineScript = const [],
    this.bondEquipOwner,
    this.valentineEquipOwner,
    List<SvtLimitEntity>? limits,
    AscensionAdd? ascensionAdd,
    this.traitAdd = const [],
    this.svtChange = const [],
    this.ascensionImage = const [],
    this.overwrites = const [],
    this.ascensionMaterials = const {},
    this.skillMaterials = const {},
    this.appendSkillMaterials = const {},
    this.costumeMaterials = const {},
    this.coin,
    this.script,
    this.charaScripts = const [],
    this.skills = const [],
    this.classPassive = const [],
    this.extraPassive = const [],
    this.appendPassive = const [],
    this.noblePhantasms = const [],
    NiceLore? profile,
    // basic, don't use
    super.face = "",
    super.overwriteName,
    super.costume = const {},
  }) : originalCollectionNo = originalCollectionNo ?? collectionNo,
       extraAssets = extraAssets ?? ExtraAssets(),
       cards = [for (final card in cards) const CardTypeConverter().fromJson(card)],
       cardDetails = cardDetails.map((k, v) => MapEntry(const CardTypeConverter().fromJson(k), v)),
       ascensionAdd = ascensionAdd ?? AscensionAdd(),
       bondEquips = bondEquips ?? (bondEquip == 0 ? [] : [bondEquip]),
       limits = {for (final limit in limits ?? <SvtLimitEntity>[]) limit.limitCount: limit},
       profile = profile ?? NiceLore() {
    preprocess();
  }

  Servant copyWith({int? collectionNo}) {
    return Servant(
      id: id,
      collectionNo: collectionNo ?? this.collectionNo,
      originalCollectionNo: originalCollectionNo,
      name: name,
      ruby: ruby,
      battleName: battleName,
      classId: classId,
      type: type,
      flags: flags,
      rarity: rarity,
      cost: cost,
      lvMax: lvMax,
      extraAssets: extraAssets,
      gender: gender,
      attribute: attribute,
      traits: traits,
      criticalWeight: criticalWeight,
      starGen: starGen,
      instantDeathChance: instantDeathChance,
      cards: cards,
      cardDetails: cardDetails,
      atkBase: atkBase,
      atkMax: atkMax,
      hpBase: hpBase,
      hpMax: hpMax,
      relateQuestIds: relateQuestIds,
      trialQuestIds: trialQuestIds,
      growthCurve: growthCurve,
      bondGrowth: bondGrowth,
      expFeed: expFeed,
      bondGifts: bondGifts,
      bondEquip: bondEquip,
      bondEquips: bondEquips.toList(),
      valentineEquip: valentineEquip,
      valentineScript: valentineScript,
      bondEquipOwner: bondEquipOwner,
      valentineEquipOwner: valentineEquipOwner,
      limits: limits.values.toList(),
      ascensionAdd: ascensionAdd,
      traitAdd: traitAdd,
      svtChange: svtChange,
      ascensionImage: ascensionImage,
      ascensionMaterials: ascensionMaterials,
      skillMaterials: skillMaterials,
      appendSkillMaterials: appendSkillMaterials,
      costumeMaterials: costumeMaterials,
      coin: coin,
      script: script,
      skills: skills,
      classPassive: classPassive,
      extraPassive: extraPassive,
      appendPassive: appendPassive,
      noblePhantasms: noblePhantasms,
      profile: profile,
    );
  }

  factory Servant.fromJson(Map<String, dynamic> json) => _$ServantFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$ServantToJson(this);

  @JsonKey(includeFromJson: false, includeToJson: false)
  Map<int, List<NiceSkill>> groupedActiveSkills = {};
  @JsonKey(includeFromJson: false, includeToJson: false)
  Map<int, List<NiceTd>> groupedNoblePhantasms = {};

  void preprocess() {
    if (id == kSuperAokoSvtId && name == '蒼崎青子') {
      name = 'スーパー青子';
    }

    List<int> _applyAttributeChange(List<NiceTrait> indivs, ServantSubAttribute? attribute) {
      List<int> resolvedTraits = indivs.isEmpty ? traits : indivs.map((e) => e.signedId).toList();
      final targetTrait = attribute?.trait?.value;
      if (targetTrait == null || resolvedTraits.any((e) => e == targetTrait)) {
        return indivs.map((e) => e.signedId).toList();
      }
      return resolvedTraits.where((e) => !Trait.isSvtSubAttribute(e)).toList()..add(targetTrait);
    }

    ascensionAdd.individuality2 = AscensionAddEntry(
      ascension: {
        for (final (k, v) in ascensionAdd.individuality.ascension.items)
          k: _applyAttributeChange(v, ascensionAdd.attribute.ascension[k]),
      },
      costume: {
        for (final (k, v) in ascensionAdd.individuality.costume.items)
          k: _applyAttributeChange(v, ascensionAdd.attribute.costume[k]),
      },
    );

    appendPassive.sort2((e) => e.num * 100 + e.priority);
    // groupedActiveSkills
    groupedActiveSkills.clear();
    for (final skill in List.of(skills)..sort2((e) => e.svt.priority)) {
      final _skills = groupedActiveSkills.putIfAbsent(skill.svt.num, () => []);
      // Mash has two same skill but different priority
      _skills.removeWhere((e) => e.id == skill.id && e.svt.priority < skill.svt.priority);
      _skills.add(skill);
    }
    groupedActiveSkills = sortDict(groupedActiveSkills);

    // groupedNoblePhantasms
    groupedNoblePhantasms.clear();
    List<int> excludeSvtChangeTds = [for (final change in svtChange) ...change.beforeTreasureDeviceIds];
    for (final td in List.of(noblePhantasms)..sort2((e) => e.svt.priority)) {
      // skip Iori's unknown TD
      if (collectionNo == 405 && td.id == 106099) continue;
      // 151-154
      if (excludeSvtChangeTds.contains(td.id)) continue;
      final tds = groupedNoblePhantasms.putIfAbsent(td.svt.num, () => []);
      tds.removeWhere((e) => e.id == td.id && e.svt.priority < td.svt.priority);
      tds.add(td);
    }
    groupedNoblePhantasms = sortDict(groupedNoblePhantasms);
  }

  bool get isDupSvt => originalCollectionNo != collectionNo;

  ServantSubAttribute getAttribute(int limitCount) {
    final attriAdd = ascensionAdd.attribute.all[limitCount];
    if (attriAdd != null && attriAdd != ServantSubAttribute.default_) return attriAdd;
    return attribute;
  }

  @override
  String? get icon {
    if (id == kSuperAokoSvtId) return _kSuperAokoIcon;

    final _icons = <String>[
      ...?extraAssets.faces.transformGroup?.values,
      ...?extraAssets.faces.ascension?.values,
      ...?extraAssets.faces.equip?.values,
      // ...?extraAssets.faces.cc?.values,
    ];
    String? _icon;
    final limits = ConstData.svtFaceLimits[id];
    if (limits != null && limits.isNotEmpty) {
      final imgIds = limits.map((e) => '_$id$e.png').toList();
      _icon = _icons.firstWhereOrNull((url) => imgIds.any((e) => url.contains(e)));
    }
    _icon ??= _icons.firstOrNull;
    return _fixEnemyFace(_icon);
  }

  @override
  bool get shouldBordered =>
      originalCollectionNo > 0 ||
      (type == SvtType.combineMaterial ||
          type == SvtType.statusUp ||
          className == SvtClass.uOlgaMarie ||
          const [kHydeSvtId, kSuperAokoSvtId, 1002100, kFrancescaSvtId].contains(id) // transform servants
          ) ||
      (script?.transformInfo?.saveTransform ?? 0) > 0;

  String? get charaGraph => extraAssets.charaGraph.ascension?[1];

  String? get customIcon => customIconFor(null);

  String? customIconFor(User? user) {
    if (originalCollectionNo <= 0) return borderedIcon;
    String? _icon;
    if (isCollectionSvt) {
      _icon = db.userData.customSvtIcon[collectionNo];
    }
    if (_icon != null) return _icon;

    if (db.userData.preferAprilFoolIcon) {
      _icon = aprilFoolBorderedIcon;
      if (_icon != null) return _icon;
    }
    int ascension = db.userData.svtAscensionIcon;
    if (db.userData.svtAscensionIcon == -1 && isUserSvt) {
      ascension = statusFor(user).cur.ascension;
    }
    if (ascensionImage.isNotEmpty && isCollectionSvt) {
      final limits = ascensionImage.where((e) => e.limitCount == ascension).toList();
      if (limits.isNotEmpty &&
          limits.every((e) => e.condType == CondType.questClear && !db.gameData.quests.containsKey(e.condTargetId))) {
        ascension = limits.last.defaultLimitCount;
      }
    }

    _icon = extraAssets.faces.transformGroup?[ascension] ?? extraAssets.faces.ascension?[ascension] ?? icon;
    if (db.gameData.isJustAddedCard(id)) return _icon;
    return bordered(_icon);
  }

  String? get aprilFoolIcon {
    // JP 2021
    // if (originalCollectionNo <= 0 || originalCollectionNo > 306) return null;
    // if ([83, 149, 151, 152, 168, 240].contains(originalCollectionNo)) {
    //   return null;
    // }
    // final padded = originalCollectionNo.toString().padLeft(3, '0');
    // return '${HostsX.atlasAsset.kGlobal}/JP/FFO/Atlas/Sprite/icon_servant_$padded.png';
    // return '${HostsX.atlasAsset.kGlobal}/JP/FFO/Atlas/Sprite_bordered/icon_servant_${padded}_bordered.png';

    // JP 2026
    if (originalCollectionNo <= 0 || originalCollectionNo > 466) return null;
    return "https://static.atlasacademy.io/JP/External/JP_AF_2026/Faces/f_${id}4.png";
  }

  String? get aprilFoolBorderedIcon {
    // final aprilFoolIcon = this.aprilFoolIcon;
    // if (aprilFoolIcon == null) return null;
    return bordered(aprilFoolIcon);
  }

  int battleCharaToLimitCount(int battleCharaId) {
    return profile.costume[battleCharaId]?.id ?? battleCharaId;
  }

  static int limitCountToDispLimitCount(int limitCount) {
    return const <int, int>{0: 1, 1: 2, 2: 2, 3: 3, 4: 3}[limitCount] ?? limitCount;
  }

  static int dispLimitCountToLimitCount(int dispLimitCount) {
    return const <int, int>{0: 0, 1: 0, 2: 2, 3: 4, 4: 4}[dispLimitCount] ?? dispLimitCount;
  }

  static int dispLimitCountToMinLimitCount(int dispLimitCount) {
    return const <int, int>{0: 0, 1: 0, 2: 1, 3: 3, 4: 4}[dispLimitCount] ?? dispLimitCount;
  }

  static int getBaseSvtId(int svtId) {
    return db.gameData.entities[svtId]?.type == SvtType.svtMaterialTd ? svtId - 1 : svtId;
  }

  static int? getMaterialTdSvtId(int baseSvtId) {
    final materialSvtId = baseSvtId + 1;
    return db.gameData.entities[materialSvtId]?.type == SvtType.svtMaterialTd ? materialSvtId : null;
  }

  // not limitCount=0-4
  String? ascendIcon(int ascOrCostumeIdOrCharaId, {int? transformVal, bool bordered = true}) {
    if (id == kSuperAokoSvtId) {
      return bordered ? _kSuperAokoBorderedIcon : _kSuperAokoIcon;
    }
    final idx = ascOrCostumeIdOrCharaId;
    final ascs = extraAssets.faces.ascension ?? const {};
    final costumes = extraAssets.faces.costume ?? const {};
    String? _icon;
    if (idx < 0) {
      return null;
    } else if (idx < 10) {
      if (ascs.containsKey(0)) {
        // enemy faces may contain limitCount 0-4
        _icon = ascs[idx];
      } else {
        _icon = ascs[BattleUtils.limitCountToDisp(idx)];
      }
      _icon ??= ascs.values.firstOrNull;
    } else if (idx < 100) {
      final charaId = profile.costume.values.firstWhereOrNull((e) => e.id == idx)?.battleCharaId;
      _icon = costumes[charaId];
    }
    _icon ??= costumes[idx] ?? ascs.values.firstOrNull;

    if (bordered && shouldBordered) _icon = this.bordered(_icon);
    return _fixEnemyFace(_icon);
  }

  String get classCard {
    int imageId =
        db.gameData.constData.svtClassCardImageIdRemap[collectionNo] ??
        db.gameData.constData.classInfo[classId]?.imageId ??
        13;
    final overwriteImageIds = script?.overwriteClassImageId;
    if (overwriteImageIds != null) {
      if (id == 205500) {
        // Urðr
        imageId = 40;
      } else {
        imageId = overwriteImageIds.firstOrNull?.imageId ?? imageId;
      }
    }
    return Atlas.classCard(rarity, imageId);
  }

  Set<String> get classCards {
    final defaultImageId = db.gameData.constData.classInfo[classId]?.imageId;
    return {
      classCard,
      if (script?.overwriteClassImageId != null)
        for (final overwrite in script!.overwriteClassImageId!) Atlas.classCard(rarity, overwrite.imageId),
      if (defaultImageId != null) Atlas.classCard(rarity, defaultImageId),
    };
  }

  @override
  Widget iconBuilder({
    required BuildContext context,
    double? width,
    double? height,
    double? aspectRatio = 132 / 144,
    String? text,
    EdgeInsets? padding,
    VoidCallback? onTap,
    ImageWithTextOption? option,
    bool jumpToDetail = true,
    bool popDetail = false,
    String? overrideIcon,
    String? name,
    bool showName = false,
    int? transformVal,
  }) {
    option = ImageWithTextOption(
      errorWidget: (context, url, error) => CachedImage(imageUrl: Atlas.common.unknownEnemyIcon),
    ).merge(option);
    if (transformVal == 1) {
      overrideIcon ??= script?.transformInfo?.saveTransformSvt?.customIcon;
    }
    overrideIcon ??= customIcon;
    return super.iconBuilder(
      context: context,
      width: width,
      height: height,
      aspectRatio: aspectRatio,
      text: text,
      padding: padding,
      onTap: onTap,
      option: option,
      jumpToDetail: jumpToDetail,
      popDetail: popDetail,
      overrideIcon: overrideIcon,
      name: name,
      showName: showName,
    );
  }

  String get zeroLimitName => ascensionAdd.overWriteServantName.ascension[0] ?? name;

  @override
  Transl<String, String> get lName => Transl.svtNames(ascensionAdd.overWriteServantName.ascension[0] ?? name);

  Transl<String, String> get lAscName {
    int asc = db.userData.svtAscensionIcon == -1 && isUserSvt ? status.cur.ascension : db.userData.svtAscensionIcon;
    String _name = ascensionAdd.overWriteServantName.ascension[asc] ?? name;
    return Transl.svtNames(_name);
  }

  Transl<String, String> lBattleName([int ascOrCostumeIdOrCharaId = 0]) {
    final _battleName = getAscended(ascOrCostumeIdOrCharaId, (add) => add.overWriteServantBattleName);
    return Transl.svtNames(_battleName ?? battleName);
  }

  Set<String> get allNames {
    return <String>{
      name,
      battleName,
      ...ascensionAdd.overWriteServantName.all.values,
      ...ascensionAdd.overWriteServantBattleName.all.values,
      ...ascensionAdd.overwriteSvtDetailName.all.values,
      ...svtChange.map((e) => e.name),
      ...svtChange.map((e) => e.battleName),
    };
  }

  NiceCostume? getCostume(int costumeIdOrCharaId) {
    return profile.costume[costumeIdOrCharaId] ??
        profile.costume.values.firstWhereOrNull((c) => c.id == costumeIdOrCharaId);
  }

  String getLimitName(int limit) {
    if (limit < 10) return '${S.current.ascension_short} $limit';
    final costume = getCostume(limit);
    if (costume != null) return costume.lName.l.setMaxLines(1);
    return '${S.current.costume} $limit';
  }

  /// Display stages 2 and 3 cover two ascensions each; costumes keep their own names.
  static List<String> groupLimitNames(Servant? svt, Iterable<int> limitCounts) {
    final limitsByStage = <int, List<int>>{};
    final otherNames = <String>[];
    for (final limit in limitCounts.toList()..sort()) {
      if (limit >= 0 && limit <= 4) {
        limitsByStage.putIfAbsent(limitCountToDispLimitCount(limit), () => []).add(limit);
      } else {
        otherNames.add(svt?.getLimitName(limit) ?? '$limit');
      }
    }
    return [
      for (final entry in limitsByStage.entries)
        '${S.current.ascension_stage_short} ${entry.key} (${S.current.ascension} ${entry.value.join('/')})',
      ...otherNames,
    ];
  }

  T? getAscended<T>(
    int ascOrCostumeId,
    AscensionAddEntry<T> Function(AscensionAdd v) attri, {
    bool ignoreEmptyList = true,
  }) {
    final entries = attri(ascensionAdd);
    T? _checkList(T? x) {
      if (x != null && x is List && ignoreEmptyList && x.isEmpty) return null;
      return x;
    }

    T? result = _checkList(entries.ascension[ascOrCostumeId]) ?? _checkList(entries.costume[ascOrCostumeId]);
    if (ascOrCostumeId > 0) {
      result ??= _checkList(
        ascOrCostumeId < 100
            ? entries.costume[profile.costume.values.firstWhereOrNull((c) => c.id == ascOrCostumeId)?.battleCharaId]
            : entries.costume[profile.costume.values.firstWhereOrNull((c) => c.battleCharaId == ascOrCostumeId)?.id],
      );
    }

    return result;
  }

  ServantExtra get extra {
    if (isCollectionSvt) {
      return db.gameData.wiki.servants[originalCollectionNo] ??= ServantExtra(collectionNo: originalCollectionNo);
    }
    return ServantExtra(collectionNo: originalCollectionNo);
  }

  List<SvtObtain> get obtains {
    // ignore: invalid_use_of_protected_member
    final _obtains = extra.obtains;
    if (type == SvtType.enemyCollectionDetail && _obtains.length == 1 && _obtains.contains(SvtObtain.unknown)) {
      return [SvtObtain.unavailable];
    }
    return _obtains;
  }

  Set<int> get traitsAll => getAllTraits();

  /// Excludes form-specific traits by limit count or costume battle character ID.
  Set<int> getAllTraits({Set<int> excludedLimitCounts = const {}}) {
    if (excludedLimitCounts.isEmpty && _traitsAll != null) return _traitsAll!;
    final excluded = excludedLimitCounts.map(battleCharaToLimitCount).toSet();
    final allTraits = {
      ...traits,
      for (final (limit, ids) in ascensionAdd.individuality2.all.items)
        if (!excluded.contains(battleCharaToLimitCount(limit))) ...ids,
      for (final add in traitAdd)
        if (!excluded.contains(battleCharaToLimitCount(add.limitCount))) ...add.trait,
    };
    if (excluded.isEmpty) _traitsAll = allTraits;
    return allTraits;
  }

  Set<int>? _traitsAll;

  List<int> getIndividuality(int? eventId, int limitCount) {
    eventId ??= 0;
    final indivs = (getAscended(limitCount, (v) => v.individuality2) ?? traits).toList();
    for (final add in traitAdd) {
      if (add.eventId != 0 && eventId != add.eventId) continue;
      if (add.limitCount != -1) {
        if (battleCharaToLimitCount(limitCount) != add.limitCount) continue;
      }
      // add.condType; almost questClear
      indivs.addAll(add.trait);
    }
    return indivs;
  }

  int grailedLv(int grails) {
    final costs = db.gameData.constData.svtGrailCost[rarity]?[grails];
    if (costs == null) return lvMax;
    return costs.addLvMax + lvMax;
  }

  Map<int, LvlUpMaterial> get grailUpMaterials {
    Map<int, LvlUpMaterial> materials = {};
    final costs = db.gameData.constData.svtGrailCost[rarity];
    if (costs != null) {
      // NPC/special servants have no coin data, so coins can be omitted.
      final coinItem = coin?.item;
      for (final endLv in costs.keys) {
        if (collectionNo == 1 && endLv <= 2) continue;
        materials[endLv - 1] = LvlUpMaterial(
          items: [
            ItemAmount(amount: 1, item: Items.grail),
            if (coinItem != null && lvMax + costs[endLv]!.addLvMax > 100) ItemAmount(amount: 30, item: coinItem),
          ],
          qp: costs[endLv]!.qp,
        );
      }
    }
    return materials;
  }

  void updateStat() {
    db.itemCenter.updateSvts(svts: [this]);
  }

  Iterable<NiceSkill> eventSkills({required int eventId, required bool includeZero}) {
    return extraPassive.where(
      (skill) => skill.shouldActiveSvtEventSkill(eventId: eventId, svtId: id, includeZero: includeZero),
    );
  }

  NiceSkill? getDefaultSkill(List<NiceSkill> skills, Region region) {
    skills = skills.where((e) => e.svt.num > 0).toList();
    final priorities = db.gameData.mappingData.skillPriority[id]?.ofRegion(region);
    // if (originalCollectionNo == 1 && priorities != null) {
    //   skills = skills.where((e) => priorities[e.id] != null).toList();
    // }
    if (skills.isEmpty) return skills.last;
    if (region == Region.jp) {
      return Maths.findMax<NiceSkill, int>(skills, (e) => e.svt.priority);
    } else {
      return Maths.findMax<NiceSkill, int>(skills, (e) => priorities?[e.id] ?? -1);
    }
  }

  int get _statusCollectionNo => id == kFrancescaSvtId ? 467 : collectionNo;

  SvtStatus get status => db.curUser.svtStatusOf(_statusCollectionNo);

  SvtStatus statusFor(User? user) => user == null ? status : user.servants[_statusCollectionNo] ?? SvtStatus();

  SvtPlan get curPlan => db.curUser.svtPlanOf(_statusCollectionNo);

  SvtPlan planFor(User? user) => user == null ? curPlan : user.curSvtPlan[_statusCollectionNo] ?? SvtPlan();

  ({int total, int elapsed, int next, int curTotal, int nextTotal}) getCurLvExpData(int lv, int exp) {
    final curTotal = expGrowth.getOrNull(lv - 1) ?? 0, nextTotal = expGrowth.getOrNull(lv) ?? curTotal;
    exp = exp.clamp(curTotal, nextTotal);
    return (
      total: nextTotal - curTotal,
      elapsed: exp - curTotal,
      next: nextTotal - exp,
      curTotal: curTotal,
      nextTotal: nextTotal,
    );
  }

  ({int total, int elapsed, int next, int curTotal, int nextTotal}) getCurLvBondData(int lv, int bond) {
    final curTotal = bondGrowth.getOrNull(lv - 1) ?? 0, nextTotal = bondGrowth.getOrNull(lv) ?? curTotal;

    bond = bond.clamp(curTotal, nextTotal);
    return (
      total: nextTotal - curTotal,
      elapsed: bond - curTotal,
      next: nextTotal - bond,
      curTotal: curTotal,
      nextTotal: nextTotal,
    );
  }

  int? bondValueAtLevel(int level) => level == 0 ? 0 : bondGrowth.getOrNull(level - 1);

  Map<int, List<Gift>> get allBondGifts {
    final giftsByLevel = bondGifts.map((level, gifts) => MapEntry(level, gifts.toList()));
    if (!isUserSvt) return giftsByLevel;

    final rewardRarity = id == kMashSvtId ? 4 : rarity;
    for (int level = 6; level <= bondGrowth.length && level <= kBondLvMax; level++) {
      final extraGifts = switch (level) {
        >= 6 && <= 9 => switch (rewardRarity) {
          0 || 4 => Gift.kGiftStone2,
          1 => level <= 8 ? Gift.kGiftGoldApple1 : Gift.kGiftStone1,
          2 => level <= 7 ? Gift.kGiftGoldApple1 : Gift.kGiftStone1,
          3 => Gift.kGiftStone1,
          5 => Gift.kGiftStone3,
          _ => const <Gift>[],
        },
        >= 11 && <= 15 => Gift.kGiftStone30,
        16 => Gift.kBondGiftLv16,
        _ => const <Gift>[],
      };
      if (extraGifts.isEmpty) continue;

      final gifts = giftsByLevel.putIfAbsent(level, () => []);
      // Preserve the quantity from game data when it already grants the same item.
      final items = {for (final gift in gifts) (gift.type, gift.objectId)};
      gifts.addAll(extraGifts.where((gift) => items.add((gift.type, gift.objectId))));
    }
    return giftsByLevel;
  }

  int bondLevelForValue(int value) {
    int level = 0;
    for (final threshold in bondGrowth.take(kBondLvMax)) {
      if (value < threshold) break;
      level++;
    }
    return level;
  }

  ({int min, int max})? bondValueRangeForLimit(int limit) {
    final lower = bondValueAtLevel(limit == kBondLvDefaultMax ? 0 : limit - 1);
    final upper = bondValueAtLevel(limit);
    if (lower == null || upper == null) return null;
    return (min: lower, max: upper);
  }

  // read-only, don't use for battle
  List<BattlePoint> get battlePoints {
    List<BattlePoint> bps = [];
    for (final bp in ConstData.battlePoints.values) {
      for (final bpSvt in bp.svts) {
        if (bpSvt.svtId == id ||
            (bpSvt.individuality != null &&
                Individuality.checkSignedMultiIndividuality(
                  selfArray: traitsAll.toList(),
                  signedTargetsArray: bpSvt.individuality!,
                ))) {
          bps.add(bp);
          break;
        }
      }
    }
    return bps;
  }
}

@JsonSerializable()
class BasicCraftEssence with GameCardMixin {
  @override
  int id;
  @override
  int collectionNo;
  @override
  String name;
  SvtType type;
  @JsonKey(unknownEnumValue: SvtFlag.unknown)
  List<SvtFlag> flags;
  @override
  int rarity;
  int atkMax;
  int hpMax;
  String? face;

  BasicCraftEssence({
    required this.id,
    this.collectionNo = 0,
    required this.name,
    this.type = SvtType.servantEquip,
    this.flags = const [],
    this.rarity = 0,
    this.atkMax = 0,
    this.hpMax = 0,
    this.face,
  });

  factory BasicCraftEssence.fromJson(Map<String, dynamic> json) => _$BasicCraftEssenceFromJson(json);

  @override
  String? get icon => face;

  @override
  Transl<String, String> get lName => Transl.ceNames(name);

  @override
  String get route => Routes.craftEssenceI(id);

  Map<String, dynamic> toJson() => _$BasicCraftEssenceToJson(this);
}

@JsonSerializable()
class CraftEssence extends BasicCraftEssence {
  @RegionConverter()
  Region? region;
  String ruby;
  int cost;
  int lvMax;
  ExtraAssets extraAssets;
  int atkBase;
  // int atkMax;
  int hpBase;
  // int hpMax;
  int growthCurve;
  List<int> expFeed;
  int? _bondEquipOwner;
  int? get bondEquipOwner {
    if (_bondEquipOwner != null && _bondEquipOwner != 0) return _bondEquipOwner;
    if (const [9309050, 9311670].contains(id)) return kMashSvtId;
    return null;
  }

  int? valentineEquipOwner;
  List<ValentineScript> valentineScript;
  AscensionAdd ascensionAdd;
  ServantScript? script;
  List<NiceSkill> skills;
  NiceLore profile;

  @override
  String get face => icon!;

  @JsonKey(includeFromJson: false, includeToJson: false)
  late SvtExpData curveData = SvtExpData.from(
    type: growthCurve,
    atkBase: atkBase,
    atkMax: atkMax,
    hpBase: hpBase,
    hpMax: hpMax,
  );
  List<int> get atkGrowth => curveData.atk;
  List<int> get hpGrowth => curveData.hp;
  List<int> get expGrowth => curveData.exp;

  CraftEssence({
    this.region,
    required super.id,
    super.collectionNo = 0,
    required super.name,
    this.ruby = "",
    super.type = SvtType.servantEquip,
    super.flags = const [],
    super.rarity = 0,
    this.cost = 0,
    this.lvMax = 0,
    ExtraAssets? extraAssets,
    this.atkBase = 0,
    super.atkMax = 0,
    this.hpBase = 0,
    super.hpMax = 0,
    this.growthCurve = 0,
    this.expFeed = const [],
    this._bondEquipOwner,
    this.valentineEquipOwner,
    this.valentineScript = const [],
    AscensionAdd? ascensionAdd,
    this.script,
    this.skills = const [],
    NiceLore? profile,
    super.face = "",
  }) : extraAssets = extraAssets ?? ExtraAssets(),
       ascensionAdd = ascensionAdd ?? AscensionAdd(),
       profile = profile ?? NiceLore();

  factory CraftEssence.fromJson(Map<String, dynamic> json) => _$CraftEssenceFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$CraftEssenceToJson(this);

  double get sortId {
    final region = this.region;
    if (region == null) return collectionNo.toDouble();
    return -region.index * 1000000.0 + collectionNo;
  }

  @override
  String? get icon => extraAssets.faces.equip?[id];

  @override
  String? get borderedIcon => collectionNo > 0 && !db.gameData.isJustAddedCard(id) ? bordered(icon) : icon;

  String? get equipFace => extraAssets.equipFace.equip?[id];
  String? get charaGraph => extraAssets.charaGraph.equip?[id];

  CraftEssenceExtra get extra =>
      db.gameData.wiki.craftEssences[collectionNo] ??= CraftEssenceExtra(collectionNo: collectionNo);

  bool get isRegionSpecific => region != null;

  ({List<List<int>> traits, int rateCount})? getBondBonusData({bool includeNoTraitLimit = false}) {
    if (collectionNo <= 0 || isRegionSpecific) return null;
    List<NiceSkill> _skills;
    if (rarity < 5) return null;
    _skills = getActivatedSkills(true)[1] ?? <NiceSkill>[];
    if (_skills.isEmpty) return null;
    if (_skills.length > 1) return null;
    final results = [
      for (final skill in _skills)
        for (final func in skill.functions)
          if (func.funcType == FuncType.servantFriendshipUp &&
              (func.svals.firstOrNull?.EventId ?? 0) == 0 &&
              ((func.functvals.isNotEmpty || func.overWriteTvalsList.isNotEmpty) || includeNoTraitLimit))
            (rateCount: func.svals.firstOrNull?.RateCount ?? 0, traits: func.getResultTvalsList()),
    ];
    if (results.isEmpty) return null;
    results.sort2((e) => e.rateCount);
    return results.last;
  }

  CEObtain get obtain {
    // DO NOT change if-else order
    if (flags.contains(SvtFlag.svtEquipFriendShip)) {
      return CEObtain.bond;
    } else if (flags.contains(SvtFlag.svtEquipExp)) {
      return CEObtain.exp;
    } else if (flags.contains(SvtFlag.svtEquipChocolate)) {
      // choco also has svtEquipEventReward
      return CEObtain.valentine;
    } else if (flags.contains(SvtFlag.svtEquipManaExchange)) {
      if (rarity == 4 && skills.expand((e) => e.functions).any((func) => func.funcType == FuncType.eventDropRateUp)) {
        return CEObtain.drop;
      }
      // Grand Board quest reward ce
      if (const {9408540, 9408600, 9408650, 9408700, 9408710, 9408840, 9408920, 9408970, 9408980}.contains(id)) {
        return CEObtain.eventReward;
      }
      return CEObtain.manaShop;
    } else if (flags.contains(SvtFlag.svtEquipEventReward)) {
      return CEObtain.eventReward;
    } else if (flags.contains(SvtFlag.svtEquipCampaign)) {
      return CEObtain.campaign;
    } else if (flags.contains(SvtFlag.svtEquipEvent)) {
      return CEObtain.limited;
    }
    return extra.obtain;
  }

  CraftATKType get atkType {
    return atkMax > 0
        ? hpMax > 0
              ? CraftATKType.mix
              : CraftATKType.atk
        : hpMax > 0
        ? CraftATKType.hp
        : CraftATKType.none;
  }

  String get cardBack {
    final color = Atlas.classColor(rarity);
    return Atlas.asset('ClassCard/class_${color}_103.png');
  }

  CraftStatus get status => db.curUser.ceStatusOf(collectionNo);

  CraftStatus statusFor(User? user) => user == null ? status : user.craftEssences[collectionNo] ?? CraftStatus();

  ({int total, int elapsed, int next, int curTotal, int nextTotal}) getCurLvExpData(int lv, int exp) {
    final curTotal = expGrowth.getOrNull(lv - 1) ?? 0, nextTotal = expGrowth.getOrNull(lv) ?? curTotal;
    exp = exp.clamp(curTotal, nextTotal);
    return (
      total: nextTotal - curTotal,
      elapsed: exp - curTotal,
      next: nextTotal - exp,
      curTotal: curTotal,
      nextTotal: nextTotal,
    );
  }

  Iterable<NiceSkill> eventSkills(int eventId) {
    return skills.where((skill) => skill.isCraftEventSkill(svtId: id, eventId: eventId));
  }

  Map<int, List<NiceSkill>> getActivatedSkills(bool mlb) {
    final grouped = <int, List<NiceSkill>>{};
    for (final skill in skills) {
      grouped.putIfAbsent(skill.svt.num, () => []).add(skill);
    }
    sortDict(grouped, inPlace: true);
    for (final skillNum in grouped.keys.toList()) {
      final skillsForNum = grouped[skillNum]!;
      skillsForNum.sort2((e) => e.svt.priority);
      final mlbSkills = skillsForNum.where((s) => s.svt.condLimitCount == (mlb ? 4 : 0)).toList();
      if (mlbSkills.isNotEmpty) {
        grouped[skillNum] = mlbSkills;
      }
    }
    return grouped;
  }

  bool get canBeGrandSvtRewardEquip {
    if (collectionNo <= 0) return false;
    final funcTypes = skills.expand((e) => e.functions).map((e) => e.funcType).toSet();
    if (funcTypes.difference(const {
      FuncType.servantFriendshipUp,
      FuncType.expUp,
      FuncType.qpUp,
      FuncType.qpDropUp,
      FuncType.userEquipExpUp,
      FuncType.friendPointUp,
      FuncType.friendPointUpDuplicate,
      FuncType.eventDropRateUp,
    }).isNotEmpty) {
      return false;
    }
    return true;
  }
}

@JsonSerializable()
class ExtraAssetsUrl {
  final Map<int, String>? ascension;
  final Map<int, String>? story;
  final Map<int, String>? costume;
  final Map<int, String>? equip;
  final Map<int, String>? cc;
  final Map<String, String>? imagePartsGroup;
  final Map<int, String>? transformGroup;

  const ExtraAssetsUrl({
    this.ascension,
    this.story,
    this.costume,
    this.equip,
    this.cc,
    this.imagePartsGroup,
    this.transformGroup,
  });

  Iterable<String> get allUrls sync* {
    if (ascension != null) yield* ascension!.values;
    if (costume != null) yield* costume!.values;
    if (equip != null) yield* equip!.values;
    if (cc != null) yield* cc!.values;
    if (story != null) yield* story!.values;
    if (imagePartsGroup != null) yield* imagePartsGroup!.values;
    if (transformGroup != null) yield* transformGroup!.values;
  }

  factory ExtraAssetsUrl.fromJson(Map<String, dynamic> json) => _$ExtraAssetsUrlFromJson(json);

  Map<String, dynamic> toJson() => _$ExtraAssetsUrlToJson(this);
}

@JsonSerializable()
class ExtraCCAssets {
  ExtraAssetsUrl charaGraph;
  ExtraAssetsUrl faces;

  ExtraCCAssets({required this.charaGraph, required this.faces});

  factory ExtraCCAssets.fromJson(Map<String, dynamic> json) => _$ExtraCCAssetsFromJson(json);

  Map<String, dynamic> toJson() => _$ExtraCCAssetsToJson(this);
}

@JsonSerializable()
class ExtraAssets extends ExtraCCAssets {
  // ExtraAssetsUrl charaGraph; // 1,2,3,4
  // ExtraAssetsUrl faces; // 1,2,3,4
  ExtraAssetsUrl charaGraphEx;
  ExtraAssetsUrl charaGraphName;
  ExtraAssetsUrl narrowFigure; // 1,2,3,4
  ExtraAssetsUrl charaFigure; // 1,2,3: dispLimitCount
  Map<int, ExtraAssetsUrl> charaFigureForm;
  Map<int, ExtraAssetsUrl> charaFigureMulti;
  Map<int, ExtraAssetsUrl> charaFigureMultiCombine;
  Map<int, ExtraAssetsUrl> charaFigureMultiLimitUp;
  ExtraAssetsUrl commands; // 1,2,3: dispLimitCount
  ExtraAssetsUrl status; // 1,2,3: dispLimitCount
  ExtraAssetsUrl equipFace;
  ExtraAssetsUrl image;
  ExtraAssetsUrl spriteModel;
  ExtraAssetsUrl charaGraphChange;
  ExtraAssetsUrl narrowFigureChange;
  ExtraAssetsUrl facesChange;

  ExtraAssets({
    super.charaGraph = const ExtraAssetsUrl(),
    super.faces = const ExtraAssetsUrl(),
    this.charaGraphEx = const ExtraAssetsUrl(),
    this.charaGraphName = const ExtraAssetsUrl(),
    this.narrowFigure = const ExtraAssetsUrl(),
    this.charaFigure = const ExtraAssetsUrl(),
    this.charaFigureForm = const {},
    this.charaFigureMulti = const {},
    this.charaFigureMultiCombine = const {},
    this.charaFigureMultiLimitUp = const {},
    this.commands = const ExtraAssetsUrl(),
    this.status = const ExtraAssetsUrl(),
    this.equipFace = const ExtraAssetsUrl(),
    this.image = const ExtraAssetsUrl(),
    this.spriteModel = const ExtraAssetsUrl(),
    this.charaGraphChange = const ExtraAssetsUrl(),
    this.narrowFigureChange = const ExtraAssetsUrl(),
    this.facesChange = const ExtraAssetsUrl(),
  });

  factory ExtraAssets.fromJson(Map<String, dynamic> json) => _$ExtraAssetsFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$ExtraAssetsToJson(this);
}

@JsonSerializable()
class CardDetail {
  List<int> hitsDistribution;
  @TraitListConverter()
  List<int> attackIndividuality;
  CommandCardAttackType attackType;
  int? damageRate;
  int? attackNpRate;
  int? defenseNpRate;
  int? dropStarRate;
  int? forceAttackFunctionTargetAll; // bool
  List<int>? positionDamageRates;
  SvtCardPositionDamageRatesSlideType? positionDamageRatesSlideType;
  List<SvtCardAddOverwriteRateData>? overwriteRates;

  CardDetail({
    this.hitsDistribution = const [],
    this.attackIndividuality = const [],
    this.attackType = CommandCardAttackType.one,
    this.damageRate,
    this.attackNpRate,
    this.defenseNpRate,
    this.dropStarRate,
    this.forceAttackFunctionTargetAll,
    this.positionDamageRates,
    this.positionDamageRatesSlideType,
    this.overwriteRates,
  });

  factory CardDetail.fromJson(Map<String, dynamic> json) => _$CardDetailFromJson(json);

  Map<String, dynamic> toJson() => _$CardDetailToJson(this);
}

@JsonSerializable()
class SvtCardAddOverwriteRateData {
  String condType; // TargetNumEqual/TargetNumBelow/TargetNumAbove
  int condValue;
  int? damageRate;
  int? attackNpRate;
  int? defenseNpRate;
  int? dropStarRate;
  int? iconBuffId;

  SvtCardAddOverwriteRateData({
    this.condType = '',
    this.condValue = 0,
    this.damageRate,
    this.attackNpRate,
    this.defenseNpRate,
    this.dropStarRate,
    this.iconBuffId,
  });

  factory SvtCardAddOverwriteRateData.fromJson(Map<String, dynamic> json) =>
      _$SvtCardAddOverwriteRateDataFromJson(json);

  Map<String, dynamic> toJson() => _$SvtCardAddOverwriteRateDataToJson(this);
}

@JsonSerializable()
class SvtLimitEntity {
  // until 2024/7/7, only limit 0-4, no costume
  int limitCount;
  int? rarity;
  @protected
  int? lvMax; // use [Servant.ascensionAdd.lvMax], CE doesn't store limits
  int? hpBase;
  int? hpMax;
  int? atkBase;
  int? atkMax;
  int? criticalWeight;
  String? strength;
  String? endurance;
  String? agility;
  String? magic;
  String? luck;
  String? np;
  String? deity;
  ServantPolicy? policy;
  ServantPersonality? personality;

  SvtLimitEntity({
    required this.limitCount,
    this.rarity,
    this.lvMax,
    this.hpBase,
    this.hpMax,
    this.atkBase,
    this.atkMax,
    this.criticalWeight,
    this.strength,
    this.endurance,
    this.agility,
    this.magic,
    this.luck,
    this.np,
    this.deity,
    this.policy,
    this.personality,
  });

  factory SvtLimitEntity.fromJson(Map<String, dynamic> json) => _$SvtLimitEntityFromJson(json);

  Map<String, dynamic> toJson() => _$SvtLimitEntityToJson(this);
}

@JsonSerializable(genericArgumentFactories: true)
class AscensionAddEntry<T> {
  final Map<int, T> ascension;
  final Map<int, T> costume;

  Map<int, T> get all => {...ascension, ...costume};

  @protected
  const AscensionAddEntry({this.ascension = const {}, this.costume = const {}});

  factory AscensionAddEntry.fromJson(Map<String, dynamic> json) => _$AscensionAddEntryFromJson(json, _fromJsonT<T>);

  static T _fromJsonT<T>(Object? obj) {
    if (obj == null) {
      return null as T;
    } else if (T == List<int>) {
      return (obj as List<dynamic>).map((e) => (e as num).toInt()).toList() as T;
    } else if (T == List<OverwriteValue>) {
      return (obj as List<dynamic>).map((e) => OverwriteValue.fromJson(Map<String, dynamic>.from(e as Map))).toList()
          as T;
    } else if (T == List<NiceTrait>) {
      return (obj as List<dynamic>).map((e) => NiceTrait.fromJson(Map<String, dynamic>.from(e as Map))).toList() as T;
    } else if (T == List<CommonRelease>) {
      return (obj as List<dynamic>).map((e) => CommonRelease.fromJson(Map<String, dynamic>.from(e as Map))).toList()
          as T;
    } else if (T == ServantSubAttribute) {
      return const ServantSubAttributeConverter().fromJson(obj) as T;
    } else if (obj is int || obj is double || obj is String) {
      return obj as T;
    }
    throw FormatException('unknown type: ${obj.runtimeType}');
  }

  static Object? _toJsonT<T>(T value) {
    if (value == null) {
      return null;
    } else if (value is int || value is double || value is String) {
      return value;
    } else if (value is List<NiceTrait>) {
      return value.map((e) => e.toJson()).toList();
    } else if (value is List<OverwriteValue>) {
      return value.map((e) => e.toJson()).toList();
    } else if (value is List<CommonRelease>) {
      return value.map((e) => e.toJson()).toList();
    } else if (value is ServantSubAttribute) {
      return const ServantSubAttributeConverter().toJson(value);
    }
    throw FormatException('unknown type: ${value.runtimeType} : $T');
  }

  Map<String, dynamic> toJson() => _$AscensionAddEntryToJson(this, _toJsonT);
}

@JsonSerializable()
class OverwriteValue {
  int id;
  String value;

  OverwriteValue({required this.id, required this.value});

  factory OverwriteValue.fromJson(Map<String, dynamic> json) => _$OverwriteValueFromJson(json);

  Map<String, dynamic> toJson() => _$OverwriteValueToJson(this);
}

@JsonSerializable()
class AscensionAdd {
  AscensionAddEntry<ServantSubAttribute> attribute;
  @protected
  AscensionAddEntry<List<NiceTrait>> individuality;
  // apply attribute change
  @JsonKey(includeFromJson: false, includeToJson: false)
  AscensionAddEntry<List<int>> individuality2;
  AscensionAddEntry<int> voicePrefix;
  AscensionAddEntry<String> overWriteServantName;
  AscensionAddEntry<String> overWriteServantBattleName;
  AscensionAddEntry<String> overwriteSvtDetailName;
  AscensionAddEntry<List<OverwriteValue>> overwriteSkillName;
  AscensionAddEntry<String> overWriteTDName;
  AscensionAddEntry<String> overWriteTDRuby;
  AscensionAddEntry<String> overWriteTDFileName;
  AscensionAddEntry<String> overWriteTDRank;
  AscensionAddEntry<String> overWriteTDTypeText;
  AscensionAddEntry<int> overwriteAtkBase;
  AscensionAddEntry<int> overwriteAtkMax;
  AscensionAddEntry<List<int>> overwriteClassPassive;
  AscensionAddEntry<int> overwriteCost;
  AscensionAddEntry<int> overwriteExpType;
  AscensionAddEntry<int> overwriteHpBase;
  AscensionAddEntry<int> overwriteHpMax;
  AscensionAddEntry<int> overwriteRarity;

  AscensionAddEntry<int> lvMax;
  // AscensionAddEntry<int> rarity;
  AscensionAddEntry<String> charaGraphChange;
  AscensionAddEntry<String> faceChange;
  AscensionAddEntry<List<CommonRelease>> charaGraphChangeCommonRelease;
  AscensionAddEntry<List<CommonRelease>> faceChangeCommonRelease;

  AscensionAdd({
    this.attribute = const AscensionAddEntry(),
    this.individuality = const AscensionAddEntry(),
    this.voicePrefix = const AscensionAddEntry(),
    this.overWriteServantName = const AscensionAddEntry(),
    this.overWriteServantBattleName = const AscensionAddEntry(),
    this.overwriteSvtDetailName = const AscensionAddEntry(),
    this.overwriteSkillName = const AscensionAddEntry(),
    this.overWriteTDName = const AscensionAddEntry(),
    this.overWriteTDRuby = const AscensionAddEntry(),
    this.overWriteTDFileName = const AscensionAddEntry(),
    this.overWriteTDRank = const AscensionAddEntry(),
    this.overWriteTDTypeText = const AscensionAddEntry(),
    this.overwriteAtkBase = const AscensionAddEntry(),
    this.overwriteAtkMax = const AscensionAddEntry(),
    this.overwriteClassPassive = const AscensionAddEntry(),
    this.overwriteCost = const AscensionAddEntry(),
    this.overwriteExpType = const AscensionAddEntry(),
    this.overwriteHpBase = const AscensionAddEntry(),
    this.overwriteHpMax = const AscensionAddEntry(),
    this.overwriteRarity = const AscensionAddEntry(),
    this.lvMax = const AscensionAddEntry(),
    // this.rarity = const AscensionAddEntry(),
    this.charaGraphChange = const AscensionAddEntry(),
    this.faceChange = const AscensionAddEntry(),
    this.charaGraphChangeCommonRelease = const AscensionAddEntry(),
    this.faceChangeCommonRelease = const AscensionAddEntry(),
  }) : individuality2 = AscensionAddEntry(
         ascension: individuality.ascension.map((k, v) => MapEntry(k, v.toIntList())),
         costume: individuality.costume.map((k, v) => MapEntry(k, v.toIntList())),
       );

  factory AscensionAdd.fromJson(Map<String, dynamic> json) => _$AscensionAddFromJson(json);

  Map<String, dynamic> toJson() => _$AscensionAddToJson(this);
}

@JsonSerializable()
class ServantChange {
  List<int> beforeTreasureDeviceIds;
  List<int> afterTreasureDeviceIds;
  int svtId;
  int priority;
  @CondTypeConverter()
  CondType condType;
  int condTargetId;
  int condValue;
  String name;
  String ruby;
  String battleName;
  int svtVoiceId;
  int limitCount;
  int flag;
  int battleSvtId;

  ServantChange({
    required this.beforeTreasureDeviceIds,
    required this.afterTreasureDeviceIds,
    required this.svtId,
    required this.priority,
    required this.condType,
    required this.condTargetId,
    required this.condValue,
    required this.name,
    this.ruby = "",
    this.battleName = "",
    required this.svtVoiceId,
    required this.limitCount,
    required this.flag,
    required this.battleSvtId,
  });

  factory ServantChange.fromJson(Map<String, dynamic> json) => _$ServantChangeFromJson(json);

  Map<String, dynamic> toJson() => _$ServantChangeToJson(this);
}

@JsonSerializable()
class ServantLimitImage {
  int limitCount;
  int priority;
  int defaultLimitCount;
  @CondTypeConverter()
  CondType condType;
  int condTargetId;
  int condNum;

  ServantLimitImage({
    required this.limitCount,
    this.priority = 0,
    required this.defaultLimitCount,
    required this.condType,
    required this.condTargetId,
    required this.condNum,
  });

  factory ServantLimitImage.fromJson(Map<String, dynamic> json) => _$ServantLimitImageFromJson(json);

  Map<String, dynamic> toJson() => _$ServantLimitImageToJson(this);
}

@JsonSerializable()
class ServantAppendPassiveSkill {
  int num;
  int priority;
  NiceSkill skill;
  List<ItemAmount> unlockMaterials;

  ServantAppendPassiveSkill({
    required this.num,
    required this.priority,
    required this.skill,
    required this.unlockMaterials,
  });

  factory ServantAppendPassiveSkill.fromJson(Map<String, dynamic> json) => _$ServantAppendPassiveSkillFromJson(json);

  Map<String, dynamic> toJson() => _$ServantAppendPassiveSkillToJson(this);
}

@JsonSerializable()
class ServantCoin {
  int summonNum;
  Item item;

  ServantCoin({required this.summonNum, required this.item});

  factory ServantCoin.fromJson(Map<String, dynamic> json) => _$ServantCoinFromJson(json);

  Map<String, dynamic> toJson() => _$ServantCoinToJson(this);
}

@JsonSerializable()
class ServantTrait {
  int idx;
  @TraitListConverter()
  List<int> trait;
  int limitCount; // -1: all, 0-4, Murasama event skill 940296
  @CondTypeConverter()
  CondType condType;
  int condId;
  int condNum;
  int eventId;
  int startedAt; // may be 0
  int endedAt;

  ServantTrait({
    required this.idx,
    this.trait = const [],
    this.limitCount = -1,
    this.condType = CondType.none,
    this.condId = 0,
    this.condNum = 0,
    this.eventId = 0,
    this.startedAt = 0,
    this.endedAt = 0,
  });

  bool get isAlwaysValid =>
      eventId == 0 &&
      limitCount == -1 &&
      condType == CondType.none &&
      (endedAt == 0 || endedAt > kNeverClosedTimestamp);

  factory ServantTrait.fromJson(Map<String, dynamic> json) => _$ServantTraitFromJson(json);

  Map<String, dynamic> toJson() => _$ServantTraitToJson(this);
}

@JsonSerializable()
class LoreCommentAdd {
  int idx;
  @CondTypeConverter()
  CondType condType;
  List<int> condValues;
  int condValue2;

  LoreCommentAdd({required this.idx, required this.condType, required this.condValues, this.condValue2 = 0});

  factory LoreCommentAdd.fromJson(Map<String, dynamic> json) => _$LoreCommentAddFromJson(json);

  Map<String, dynamic> toJson() => _$LoreCommentAddToJson(this);
}

@JsonSerializable()
class LoreComment {
  int id;
  int priority;
  String condMessage;
  String comment;
  @CondTypeConverter()
  CondType condType;
  List<int>? condValues;
  int condValue2;
  List<LoreCommentAdd> additionalConds;

  LoreComment({
    required this.id,
    this.priority = 0,
    this.condMessage = "",
    this.comment = '',
    this.condType = CondType.none,
    this.condValues,
    this.condValue2 = 0,
    this.additionalConds = const [],
  });

  factory LoreComment.fromJson(Map<String, dynamic> json) => _$LoreCommentFromJson(json);

  Map<String, dynamic> toJson() => _$LoreCommentToJson(this);
}

@JsonSerializable()
class LoreStatus {
  String? strength;
  String? endurance;
  String? agility;
  String? magic;
  String? luck;
  String? np;
  ServantPolicy? policy;
  ServantPersonality? personality;
  String? deity;

  LoreStatus({
    this.strength,
    this.endurance,
    this.agility,
    this.magic,
    this.luck,
    this.np,
    this.policy,
    this.personality,
    this.deity,
  });

  factory LoreStatus.fromJson(Map<String, dynamic> json) => _$LoreStatusFromJson(json);

  Map<String, dynamic> toJson() => _$LoreStatusToJson(this);
}

@JsonSerializable()
class BasicCostume with RouteInfo {
  int id; // e.g. 11
  int costumeCollectionNo;
  int battleCharaId;
  String name;
  String shortName;

  int get collectionPriorCharaId => costumeCollectionNo == 0 ? battleCharaId : costumeCollectionNo;

  BasicCostume({
    required this.id,
    this.costumeCollectionNo = 0,
    required this.battleCharaId,
    this.name = "",
    this.shortName = "",
  });

  factory BasicCostume.fromJson(Map<String, dynamic> json) => _$BasicCostumeFromJson(json);

  Map<String, dynamic> toJson() => _$BasicCostumeToJson(this);

  Transl<String, String> get lName => Transl.costumeNames(name);
  Transl<int, String> get lDetail =>
      Transl.costumeDetail(costumeCollectionNo == 0 ? battleCharaId : costumeCollectionNo);

  String get face => 'https://static.atlasacademy.io/JP/Faces/f_${battleCharaId}0.png';

  String get icon => face;

  String get borderedIcon => icon.replaceAll('.png', '_bordered.png');

  String get charaGraph => 'https://static.atlasacademy.io/JP/CharaGraph/$battleCharaId/$battleCharaId.png';

  Servant? get owner => db.gameData.others.costumeSvtMap[battleCharaId];

  @override
  String get route => Routes.costumeI(collectionPriorCharaId);
}

@JsonSerializable()
class NiceCostume extends BasicCostume {
  String detail;
  int priority;

  NiceCostume({
    required super.id,
    super.costumeCollectionNo = 0,
    required super.battleCharaId,
    super.name = "",
    super.shortName = "",
    this.detail = "",
    this.priority = 0,
  });

  factory NiceCostume.fromJson(Map<String, dynamic> json) => _$NiceCostumeFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$NiceCostumeToJson(this);
}

@JsonSerializable()
class VoiceCond {
  VoiceCondType condType;
  int value;
  List<int> valueList;
  int eventId;

  VoiceCond({this.condType = VoiceCondType.unknown, required this.value, this.valueList = const [], this.eventId = 0});

  factory VoiceCond.fromJson(Map<String, dynamic> json) => _$VoiceCondFromJson(json);

  Map<String, dynamic> toJson() => _$VoiceCondToJson(this);
}

@JsonSerializable()
class VoicePlayCond {
  int condGroup;
  @CondTypeConverter()
  CondType condType;
  int targetId;
  int condValue;
  List<int> condValues;

  VoicePlayCond({
    required this.condGroup,
    required this.condType,
    required this.targetId,
    required this.condValue,
    this.condValues = const [],
  });

  factory VoicePlayCond.fromJson(Map<String, dynamic> json) => _$VoicePlayCondFromJson(json);

  Map<String, dynamic> toJson() => _$VoicePlayCondToJson(this);
}

@JsonSerializable()
class VoiceLine {
  String? name;
  @CondTypeConverter()
  CondType condType;
  int condValue;
  int? priority;
  SvtVoiceType svtVoiceType;
  String overwriteName;
  ScriptLink? summonScript;
  List<String> id;
  List<String> audioAssets;
  List<double> delay;
  List<int> face;
  List<int> form; // can be empty
  List<String> text; // can be empty
  String subtitle;
  List<VoiceCond> conds;
  List<VoicePlayCond> playConds;

  VoiceLine({
    this.name,
    this.condType = CondType.none,
    this.condValue = 0,
    this.priority,
    this.svtVoiceType = SvtVoiceType.unknown,
    this.overwriteName = "",
    this.summonScript,
    this.id = const [],
    this.audioAssets = const [],
    this.delay = const [],
    this.face = const [],
    this.form = const [],
    this.text = const [],
    this.subtitle = "",
    this.conds = const [],
    this.playConds = const [],
  });

  factory VoiceLine.fromJson(Map<String, dynamic> json) => _$VoiceLineFromJson(json);

  Map<String, dynamic> toJson() => _$VoiceLineToJson(this);
}

@JsonSerializable()
class VoiceGroup {
  int svtId;
  int voicePrefix;
  SvtVoiceType type;
  List<VoiceLine> voiceLines;

  VoiceGroup({required this.svtId, this.voicePrefix = 0, this.type = SvtVoiceType.unknown, this.voiceLines = const []});

  factory VoiceGroup.fromJson(Map<String, dynamic> json) => _$VoiceGroupFromJson(json);

  Map<String, dynamic> toJson() => _$VoiceGroupToJson(this);
}

@JsonSerializable()
class NiceLore {
  String cv;
  String illustrator;
  LoreStatus? stats;
  @protected
  Map<int, NiceCostume> costume;
  List<LoreComment> comments;
  List<VoiceGroup> voices;

  NiceLore({
    this.cv = '',
    this.illustrator = '',
    this.stats,
    this.costume = const {},
    this.comments = const [],
    this.voices = const [],
  });

  factory NiceLore.fromJson(Map<String, dynamic> json) => _$NiceLoreFromJson(json);

  Map<String, dynamic> toJson() => _$NiceLoreToJson(this);

  Map<int, NiceCostume> get costumeCollections => {
    for (final (k, v) in costume.items)
      if (v.costumeCollectionNo > 0) k: v,
  };
}

@JsonSerializable()
class ServantScript with DataScriptBase {
  @JsonKey(name: 'SkillRankUp')
  Map<int, List<int>>? skillRankUp;
  bool? svtBuffTurnExtend;
  ExtraAssets? maleImage;
  ServantTransformInfo? transformInfo;
  // List<ImagePartsGroup>? imagePartsGroup;
  List<OverwriteSvtClassImageId>? overwriteClassImageId;

  ServantScript({
    this.skillRankUp,
    this.svtBuffTurnExtend,
    this.maleImage,
    this.transformInfo,
    this.overwriteClassImageId,
  });

  factory ServantScript.fromJson(Map<String, dynamic> json) => _$ServantScriptFromJson(json)..setSource(json);

  Map<String, dynamic> toJson() => Map.from(source)..addAll(_$ServantScriptToJson(this));
}

@JsonSerializable()
class ServantTransformInfo {
  int? saveTransform;
  int? saveTransformDefault;
  // String? condSpriteColor;
  // String? condLabelColor;
  // String? condLabelTitle;
  // int? isNotSkillChange;
  // int? isNotClassSkillChange;
  // int? isNotProfileParameterChange;

  Servant? get saveTransformSvt => db.gameData.servantsById[saveTransform];
  BasicServant? get saveTransformEntity =>
      db.gameData.servantsById[saveTransform] ?? db.gameData.entities[saveTransform];

  ServantTransformInfo({this.saveTransform, this.saveTransformDefault});

  factory ServantTransformInfo.fromJson(Map<String, dynamic> json) => _$ServantTransformInfoFromJson(json);

  Map<String, dynamic> toJson() => _$ServantTransformInfoToJson(this);
}

@JsonSerializable()
class OverwriteSvtClassImageId {
  int imageId;
  List<CommonRelease> releaseConditions;

  OverwriteSvtClassImageId({this.imageId = 0, this.releaseConditions = const []});

  factory OverwriteSvtClassImageId.fromJson(Map<String, dynamic> json) => _$OverwriteSvtClassImageIdFromJson(json);

  Map<String, dynamic> toJson() => _$OverwriteSvtClassImageIdToJson(this);
}

@JsonSerializable()
class SvtScript {
  SvtScriptExtendData? extendData;
  int id;
  int form;
  int faceX;
  int faceY;
  int bgImageId;
  double scale;
  int offsetX;
  int offsetY;
  int offsetXMyroom;
  int offsetYMyroom;
  int? svtId;
  int? limitCount;

  SvtScript({
    this.extendData,
    required this.id,
    this.form = 0,
    this.faceX = 0,
    this.faceY = 0,
    this.bgImageId = 0,
    this.scale = 1.0,
    this.offsetX = 0,
    this.offsetY = 0,
    this.offsetXMyroom = 0,
    this.offsetYMyroom = 0,
    this.svtId,
    this.limitCount,
  });

  // bool get isHeight1024 => (extendData?.faceSize ?? 256) != 256;
  // bool get isHeight768 => (extendData?.faceSize ?? 256) == 256;

  factory SvtScript.fromJson(Map<String, dynamic> json) => _$SvtScriptFromJson(json);

  Map<String, dynamic> toJson() => _$SvtScriptToJson(this);

  List<int> getFaceSize() => extendData?.getFaceSize() ?? SvtScriptExtendData.kDefaultFaceSize;
}

@JsonSerializable(includeIfNull: false)
class SvtScriptExtendData {
  static const kDefaultFaceSize = [256, 256];
  Object? faceSize; // default 256, int or list[int] (multi chara)
  List<int>? faceSizeRect;
  int? myroomForm;
  int? combineResultMultipleForm;
  // conds?: { condType: number; value: number }[];
  // "photoSvtPosition": [-260, 284],
  // "photoSvtScale": 0.85
  List<int>? photoSvtPosition;
  double? photoSvtScale;
  // offsets<x,y>
  // List<int>? TerminalOffset
  // List<int>? BattleBondOffset

  List<int> getFaceSize() {
    final faceSizeRect = this.faceSizeRect;
    if (faceSizeRect != null && faceSizeRect.length >= 2 && faceSizeRect[0] > 0 && faceSizeRect[1] > 0) {
      return [faceSizeRect[0], faceSizeRect[1]];
    }
    final faceSize = this.faceSize;
    if (faceSize is int && faceSize > 0) return [faceSize, faceSize];
    if (faceSize is List && faceSize.length >= 2) {
      final width = faceSize[0];
      final height = faceSize[1];
      if (width is int && height is int && width > 0 && height > 0) return [width, height];
    }
    return kDefaultFaceSize;
  }

  SvtScriptExtendData({
    this.faceSize,
    this.faceSizeRect,
    this.myroomForm,
    this.combineResultMultipleForm,
    this.photoSvtPosition,
    this.photoSvtScale,
  });
  factory SvtScriptExtendData.fromJson(Map<String, dynamic> json) => _$SvtScriptExtendDataFromJson(json);

  Map<String, dynamic> toJson() => _$SvtScriptExtendDataToJson(this);
}

@JsonSerializable()
class SvtOverwriteValue {
  NiceTd? noblePhantasm;

  SvtOverwriteValue({this.noblePhantasm});
  factory SvtOverwriteValue.fromJson(Map<String, dynamic> json) => _$SvtOverwriteValueFromJson(json);

  Map<String, dynamic> toJson() => _$SvtOverwriteValueToJson(this);
}

@JsonSerializable()
class SvtOverwrite {
  ServantOverwriteType type;
  int priority;
  @CondTypeConverter()
  CondType condType;
  int condTargetId;
  int condValue;
  SvtOverwriteValue? overwriteValue;

  SvtOverwrite({
    this.type = ServantOverwriteType.none,
    this.priority = 0,
    this.condType = CondType.none,
    this.condTargetId = 0,
    this.condValue = 0,
    this.overwriteValue,
  });
  factory SvtOverwrite.fromJson(Map<String, dynamic> json) => _$SvtOverwriteFromJson(json);

  Map<String, dynamic> toJson() => _$SvtOverwriteToJson(this);
}

// @JsonSerializable()
// class ServantBattlePoint {
//   BattlePoint battlePoint;
//   ServantBattlePoint({
//     required this.battlePoint,
//   });
//   factory ServantBattlePoint.fromJson(Map<String, dynamic> json) => _$ServantBattlePointFromJson(json);

//   Map<String, dynamic> toJson() => _$ServantBattlePointToJson(this);
// }

@JsonSerializable()
class BattlePoint {
  int id;
  String name;
  @JsonKey(unknownEnumValue: BattlePointFlag.none)
  List<BattlePointFlag> flags;
  List<BattlePointPhase> phases;
  List<SvtBattlePoint> svts;
  BattlePointScript? script;

  BattlePoint({
    required this.id,
    this.name = '',
    this.flags = const [],
    this.phases = const [],
    this.svts = const [],
    this.script,
  });
  factory BattlePoint.fromJson(Map<String, dynamic> json) => _$BattlePointFromJson(json);

  Map<String, dynamic> toJson() => _$BattlePointToJson(this);
}

@JsonSerializable()
class BattlePointPhase {
  int phase;
  int value;
  String name;
  int effectId;
  BattlePointPhase({required this.phase, required this.value, this.name = '', this.effectId = 0});
  factory BattlePointPhase.fromJson(Map<String, dynamic> json) => _$BattlePointPhaseFromJson(json);

  Map<String, dynamic> toJson() => _$BattlePointPhaseToJson(this);
}

@JsonSerializable()
class SvtBattlePoint {
  int svtId; // -1 if not svt id
  @Trait2dListConverter()
  List<List<int>>? individuality;

  SvtBattlePoint({this.svtId = -1, this.individuality});

  factory SvtBattlePoint.fromJson(Map<String, dynamic> json) => _$SvtBattlePointFromJson(json);

  Map<String, dynamic> toJson() => _$SvtBattlePointToJson(this);
}

@JsonSerializable()
class BattlePointScript {
  List<BattlePointScriptMaxChange>? maxChange;
  int? maxLimit;
  int? defaultMax; // 0

  BattlePointScript({this.maxChange, this.maxLimit, this.defaultMax});

  factory BattlePointScript.fromJson(Map<String, dynamic> json) => _$BattlePointScriptFromJson(json);

  Map<String, dynamic> toJson() => _$BattlePointScriptToJson(this);
}

@JsonSerializable()
class BattlePointScriptMaxChange {
  @TraitListConverter()
  List<int>? individuality;
  int? value; // 0

  BattlePointScriptMaxChange({this.individuality, this.value});

  factory BattlePointScriptMaxChange.fromJson(Map<String, dynamic> json) => _$BattlePointScriptMaxChangeFromJson(json);

  Map<String, dynamic> toJson() => _$BattlePointScriptMaxChangeToJson(this);
}

enum SvtType {
  normal,
  heroine,
  combineMaterial,
  enemy,
  enemyCollection,
  servantEquip,
  statusUp,
  svtEquipMaterial,
  enemyCollectionDetail,
  all,
  commandCode,
  svtMaterialTd;

  // though enemyCollectionDetail should not be
  static const kServantTypes = [normal, heroine, enemy, enemyCollection, enemyCollectionDetail];
  bool get isServantType => kServantTypes.contains(this);
}

enum SvtFlag {
  unknown,
  onlyUseForNpc,
  svtEquipFriendShip,
  ignoreCombineLimitSpecial,
  svtEquipExp,
  svtEquipChocolate,
  svtEquipManaExchange,
  svtEquipCampaign,
  svtEquipEvent,
  svtEquipEventReward,
  svtEquipRarityLevelNumMission,
}

@JsonEnum(alwaysCreate: true)
enum ServantSubAttribute {
  @JsonValue('default')
  default_(-1, null),
  none(0, null),
  human(1, Trait.attributeHuman),
  sky(2, Trait.attributeSky),
  earth(3, Trait.attributeEarth),
  star(4, Trait.attributeStar),
  beast(5, Trait.attributeBeast),
  @JsonValue('void')
  void_(10, null);

  const ServantSubAttribute(this.value, this.trait);
  final int value;
  final Trait? trait;

  String get name2 => const ServantSubAttributeConverter().toJson(this);

  static const validValues = <ServantSubAttribute>[human, sky, earth, star, beast];
}

class ServantSubAttributeConverter extends JsonConverter<ServantSubAttribute, dynamic> {
  const ServantSubAttributeConverter();
  @override
  ServantSubAttribute fromJson(dynamic value) {
    if (value == null) return ServantSubAttribute.none;
    if (value is int) {
      return ServantSubAttribute.values.firstWhere((e) => e.value == value, orElse: () => ServantSubAttribute.none);
    } else if (value is String) {
      return deprecatedTypes[value] ?? decodeEnum(_$ServantSubAttributeEnumMap, value, ServantSubAttribute.none);
    } else {
      throw UnsupportedError("ServantSubAttribute value must be int or string: ${value.runtimeType} $value");
    }
  }

  @override
  String toJson(ServantSubAttribute obj) => _$ServantSubAttributeEnumMap[obj] ?? obj.name;

  static Map<String, ServantSubAttribute> deprecatedTypes = {
    "ground": ServantSubAttribute.earth,
    "earth": ServantSubAttribute.earth,
  };
}

enum ServantPolicy {
  none(0),
  neutral(1), // 中立
  chaotic(2), // 混沌
  lawful(3), // 秩序
  // (4), // 中庸
  // (5), // 秩序／混沌
  // (6), // 空密
  unknown(-1);

  const ServantPolicy(this.value);
  final int value;
}

enum ServantPersonality {
  none(0),
  good(1), // 善
  evil(2), // 悪
  // (3), // 中立
  madness(4), // 狂
  balanced(5), // 中庸
  goodAndEvil(6), // 善／悪
  bride(7), // 花嫁
  summer(8), // 夏
  beast(9), // 獣
  unknown(-1);

  const ServantPersonality(this.value);
  final int value;
}

enum VoiceCondType {
  birthDay,
  event,
  friendship,
  svtGet,
  svtGroup,
  questClear,
  notQuestClear,
  levelUp,
  limitCount,
  limitCountCommon,
  countStop,
  isnewWar,
  eventEnd,
  eventNoend,
  eventMissionAction,
  masterMission,
  limitCountAbove,
  eventShopPurchase,
  eventPeriod,
  friendshipAbove,
  spacificShopPurchase,
  friendshipBelow,
  costume,
  levelUpLimitCount,
  levelUpLimitCountAbove,
  levelUpLimitCountBelow,
  svtExceedCount,
  svtExceedCountAbove,
  svtExceedCountBelow,
  unknown,
}

enum SvtVoiceType {
  unknown,
  home,
  groeth,
  firstGet,
  eventJoin,
  eventReward,
  battle,
  treasureDevice,
  masterMission,
  eventShop,
  homeCostume,
  boxGachaTalk,
  battleEntry,
  battleWin,
  eventTowerReward,
  guide,
  eventDailyPoint,
  tddamage,
  treasureBox,
  warBoard,
  eventDigging,
  eventExpedition,
  eventRecipe,
  eventFortification,
  eventTrade,
  sum,
}

enum Gender {
  male(1, Trait.genderMale),
  female(2, Trait.genderFemale),
  unknown(3, Trait.genderUnknown);

  const Gender(this.value, this.trait);
  final int value;
  final Trait trait;
}

enum CommandCardAttackType { one, all }

enum ServantOverwriteType { none, treasureDevice }

enum BattlePointFlag {
  none,
  notTargetOtherPlayer,
  hideUiGaugeAllTime,
  hideUiGaugeWhenCantAddPoint,
  hideUiGaugeWhenCantAddPointAndFollowerSupport,
  battlePointCheckAsPercentage,
  resetValueOnContinue,
}

enum SvtCardPositionDamageRatesSlideType { none, front, back }
