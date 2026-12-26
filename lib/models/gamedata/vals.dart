// ignore_for_file: non_constant_identifier_names

import '_helper.dart';
import 'func.dart' show FuncTargetType;

part '../../generated/models/gamedata/vals.g.dart';

@JsonSerializable(createFactory: false, createToJson: false)
class DataVals {
  Map<String, dynamic> _vals;
  DataVals? get DependFuncVals => _vals['DependFuncVals'] == null ? null : DataVals(_vals['DependFuncVals']);

  DataVals([Map<dynamic, dynamic>? sourceVals]) : _vals = Map.from(sourceVals ?? {});

  Map<String, dynamic> getSourceVals() => _vals;

  static dynamic _deepCopy(dynamic value) {
    if (value is List) {
      return value.map((e) => _deepCopy(e)).toList();
    } else if (value is Map) {
      return value.map((k, v) => MapEntry(k, _deepCopy(v)));
    } else {
      return value;
    }
  }

  factory DataVals.fromJson(Map<String, dynamic> json) => DataVals(_deepCopy(json));

  Map<String, dynamic> toJson({bool sort = true}) {
    final entries = Map<String, dynamic>.from(_deepCopy(_vals)).entries.toList();
    if (sort) {
      entries.sort((a, b) => a.key.compareTo(b.key));
    }
    return Map.fromEntries(entries);
  }

  @override
  bool operator ==(Object other) {
    return other is DataVals && hashCode == other.hashCode;
  }

  T? get<T>(String key) => _vals[key];

  void set(String key, dynamic value) {
    if (value == null) {
      _vals.remove(key);
    } else {
      _vals[key] = value;
    }
  }

  @override
  int get hashCode {
    return toJson().toString().hashCode;
  }

  T? _get<T>(String key) {
    final v = _vals[key];
    try {
      return v as T?;
    } catch (e) {
      assert(() {
        throw FormatException('[DataVals]: decode "$key"($T) failed, received "$v"(${v.runtimeType})');
      }());
      return null;
    }
  }

  List<T>? _list<T>(String key) {
    final v = _vals[key];
    if (v != null && v is! List) {
      if (T == int && v is int) {
        return <T>[v as T];
      }
      assert(() {
        throw FormatException('[DataVals]: decode list "$key"($T) failed, received "$v"(${v.runtimeType})');
      }());
      return null;
    }
    return (v as List<dynamic>?)?.cast();
  }

  List<List<T>>? _2dList<T>(String key) {
    final v = _vals[key];
    if (v == null) return null;
    if (v is String && T == int) {
      try {
        List<List<int>> array = [];
        for (String v1 in v.split('|')) {
          v1 = v1.trim();
          if (v1.isEmpty) continue;
          array.add(<int>[for (final part in v1.split('/')) ?int.tryParse(part)]);
        }
        return array as List<List<T>>;
      } catch (e) {
        return null;
      }
    }
    if (v is! List || v.any((e) => e is! List)) {
      assert(() {
        throw FormatException('[DataVals]: decode 2d list "$key"($T) failed, received "$v"(${v.runtimeType})');
      }());
      return null;
    }
    return v.map((e) => (e as List<dynamic>).cast<T>()).toList();
  }

  /// Mirrors `DataVals.isParam`: key presence only, a present key may hold 0.
  bool hasParam(String key) => _vals.containsKey(key);

  /// Mirrors `DataVals.GetParam(type, defaultValue)`.
  int getParam(String key, [int defaultValue = 0]) => _get<int>(key) ?? defaultValue;

  /// Mirrors `isParam` + `GetParam`: absent → [whenAbsent], present → value != 0.
  bool getParamBool(String key, [bool whenAbsent = false]) => hasParam(key) ? getParam(key) != 0 : whenAbsent;

  /// Mirrors `DataVals.GetValsList`: list as-is, `"1/2"` split, non-zero int wrapped, else null.
  List<int>? getValsList(String key) => _paramList(key, dropNegative: false);

  /// Mirrors `DataVals.GetParamArray`: same as [getValsList] but a non-positive int yields null.
  List<int>? getParamArray(String key) => _paramList(key, dropNegative: true);

  List<int>? _paramList(String key, {required bool dropNegative}) {
    final v = _vals[key];
    if (v is List) return v.cast<int>();
    if (v is String) return [for (final part in v.split('/')) ?int.tryParse(part.trim())];
    final n = _get<int>(key);
    return n == null || n == 0 || (dropNegative && n < 0) ? null : [n];
  }

  List<T>? _parseObjList<T>(String key, T Function(Map<String, dynamic> json) fromJson) {
    final v = _vals[key];
    assert(v == null || v is List, '$key: $v');
    if (v == null || v is! List) return null;
    return v.map((e) => fromJson(Map<String, dynamic>.from(e))).toList();
  }

  // start fields

  /// probability, 1000 -> 100%
  int? get Rate => _get('Rate');

  /// 3 Turns/3ターン/3回合
  int? get Turn => _get('Turn');

  /// 3 Times/3回/3次
  int? get Count => _get('Count');
  int? get Value => _get('Value');
  int? get Value2 {
    final v = _vals['Value2'];
    if (v is int) return v;
    return null;
  }

  String? get Value2Str {
    final v = _vals['Value2'];
    if (v is String) return v;
    return null;
  }

  /// probability, 1000 -> 100%
  int? get UseRate => _get('UseRate');
  int? get Target => _get('Target');
  int? get Correction => _get('Correction');
  int? get ParamAdd => _get('ParamAdd');
  int? get ParamMax => _get('ParamMax');
  bool get isHideMiss => getParam('HideMiss') == 1;
  bool get isOnField => getParam('OnField') > 0;
  int? get HideNoEffect => _get('HideNoEffect');
  bool get isUnaffected => getParam('Unaffected') == 1;
  // SHOW_STATE = 1;
  // HIDE_STATE = -1;
  // SHOW_DEFF_STATE = -2;
  // SHOW_STATE_STATUS_BUFF_ONLY = 2;
  // SHOW_STATE_DAMAGE_AND_COMMANDCARD_BUFF = 3;
  int? get ShowState => _get('ShowState');
  int? get AuraEffectId => _get('AuraEffectId');
  int? get ActSet => _get('ActSet');
  int? get ActSetWeight => _get('ActSetWeight');
  bool get isShowQuestNoEffect => getParamBool('ShowQuestNoEffect');
  int? get CheckDead => _get('CheckDead');
  int? get RatioHPHigh => _get('RatioHPHigh');
  int? get RatioHPLow => _get('RatioHPLow');
  bool get isSetPassiveFrame => hasParam('SetPassiveFrame');
  bool get isSetPlayerSideBg => getParam('SetPlayerSideBg') == 1;
  bool get isSetEnemySideBg => getParam('SetEnemySideBg') == 1;
  bool get isProcPassive => hasParam('ProcPassive');
  bool get isProcActive => hasParam('ProcActive');
  bool get isHideParam => hasParam('HideParam');
  int? get SkillID => _get('SkillID');
  int? get SkillLV => _get('SkillLV');
  bool get isShowCardOnly => getParamBool('ShowCardOnly');
  bool get isEffectSummon => getParamBool('EffectSummon');
  int? get RatioHPRangeHigh => _get('RatioHPRangeHigh');
  int? get RatioHPRangeLow => _get('RatioHPRangeLow');
  List<int>? get TargetList => _list('TargetList');
  bool get isOpponentOnly => getParamBool('OpponentOnly');
  int? get StatusEffectId => _get('StatusEffectId');
  bool get isEndBattle => getParamBool('EndBattle');
  bool get isLoseBattle => getParamBool('LoseBattle');
  List<int>? get AddIndividualtyList => _list('AddIndividualtyList'); // an array version of `AddIndividualty`
  int? get AddLinkageTargetIndividualty => _get('AddLinkageTargetIndividualty');
  int? get SameBuffLimitTargetIndividuality => _get('SameBuffLimitTargetIndividuality');
  int? get SameBuffLimitNum => _get('SameBuffLimitNum');
  bool get isCheckDuplicate => getParam('CheckDuplicate') > 0;
  int? get OnFieldCount => _get('OnFieldCount');
  List<int>? get TargetRarityList => _list('TargetRarityList');
  int? get DependFuncId => _get('DependFuncId');
  bool get isInvalidHide => getParam('InvalidHide') > 0;
  int? get OutEnemyNpcId => _get('OutEnemyNpcId');
  int? get InEnemyNpcId => _get('InEnemyNpcId');
  int? get OutEnemyPosition => _get('OutEnemyPosition');
  bool get isIgnoreIndividuality => getParam('IgnoreIndividuality') > 0;
  int? get StarHigher => _get('StarHigher');
  bool get isChangeTDCommandType => getParamBool('ChangeTDCommandType');
  int? get ShiftNpcId => _get('ShiftNpcId');
  int? get DisplayLastFuncInvalidType => _get('DisplayLastFuncInvalidType');
  List<int>? get AndCheckIndividualityList => _list('AndCheckIndividualityList');
  List<List<int>>? get AndOrCheckIndividualityList => _2dList('AndOrCheckIndividualityList');
  bool get isWinBattleNotRelatedSurvivalStatus => getParamBool('WinBattleNotRelatedSurvivalStatus');
  bool get isForceSelfInstantDeath => getParam('ForceSelfInstantDeath') > 0;
  bool get isChangeMaxBreakGauge => getParam('ChangeMaxBreakGauge') > 0;
  int? get ParamAddMaxValue => _get('ParamAddMaxValue');
  int? get ParamAddMaxCount => _get('ParamAddMaxCount');
  bool get isLossHpChangeDamage => getParam('LossHpChangeDamage') > 0;
  bool get isIncludePassiveIndividuality => getParam('IncludePassiveIndividuality') > 0;
  int? get MotionChange => _get('MotionChange');
  int? get PopLabelDelay => _get('PopLabelDelay');
  bool get isNoTargetNoAct => getParam('NoTargetNoAct') > 0;
  int? get CardIndex => _get('CardIndex');
  int? get CardIndividuality => _get('CardIndividuality');
  bool get isWarBoardTakeOverBuff => getParam('WarBoardTakeOverBuff') > 0;
  List<int>? get ParamAddSelfIndividuality => _list('ParamAddSelfIndividuality');
  List<int>? get ParamAddOpIndividuality => _list('ParamAddOpIndividuality');
  List<int>? get ParamAddFieldIndividuality => _list('ParamAddFieldIndividuality'); // quest field indiv
  int? get ParamAddValue => _get('ParamAddValue');
  int? get MultipleGainStar => _get('MultipleGainStar');
  bool get isNoCheckIndividualityIfNotUnit => hasParam('NoCheckIndividualityIfNotUnit');
  bool get isForcedEffectSpeedOne => getParamBool('ForcedEffectSpeedOne');
  int? get SetLimitCount => _get('SetLimitCount');
  bool get isCheckEnemyFieldSpace => getParam('CheckEnemyFieldSpace') == 1;
  int? get TriggeredFuncPosition => _get('TriggeredFuncPosition');
  int? get TriggeredFuncPositionDisp => _get('TriggeredFuncPositionDisp'); // custom, for display
  int? get DamageCount => _get('DamageCount');
  List<int>? get DamageRates => _list('DamageRates');
  List<int>? get OnPositions => _list('OnPositions');
  List<int>? get OffPositions => _list('OffPositions');
  List<int>? get TargetIndiv => getValsList('TargetIndiv');
  bool get isIncludeIgnoreIndividuality => getParam('IncludeIgnoreIndividuality') == 1;
  bool get isEvenIfWinDie => getParam('EvenIfWinDie') == 1;
  int? get CallSvtEffectId => _get('CallSvtEffectId');
  bool get isForceAddState => hasParam('ForceAddState');
  bool get isUnSubState => getParam('UnSubState') > 0;
  bool get isStun2WaitMode => getParam('IsStun2WaitMode') == 1;
  bool get isForceSubState => hasParam('ForceSubState');
  bool get isIgnoreIndivUnreleaseable => getParam('IgnoreIndivUnreleaseable') > 0;
  bool get isOnParty => getParam('OnParty') == 1;
  int? get CounterId => _get('CounterId');
  int? get CounterLv => _get('CounterLv');
  int? get CounterOc => _get('CounterOc');
  bool get isUseTreasureDevice => getParam('UseTreasureDevice') == 1;
  bool get isSkillReaction => getParam('SkillReaction') == 1;

  /// Absent means true. Only meaningful when the func has a linked unit
  /// (game: `HasLinkedFuncUnit && IsBehaveAsFamilyBuff`).
  bool get isBehaveAsFamilyBuff => getParamBool('BehaveAsFamilyBuff', true);
  bool get isUnSubStateWhileLinkedToOthers => hasParam('UnSubStateWhileLinkedToOthers');
  // int? get AllowSubBgmPlaying => _get('AllowSubBgmPlaying');
  bool get isNotAccompanyWhenLinkedTargetMoveState => hasParam('NotAccompanyWhenLinkedTargetMoveState');
  List<int>? get NotTargetSkillIdArray => _list('NotTargetSkillIdArray');
  bool get isShortTurn => hasParam('ShortTurn');
  List<int>? get FieldIndividuality => _list('FieldIndividuality');
  int? get BGId => _get('BGId');
  int? get BGType => _get('BGType');
  int? get BgmId => _get('BgmId');
  bool get isTakeOverFieldState => hasParam('TakeOverFieldState');
  bool get isTakeOverNextWaveBGAndBGM => getParam('TakeOverNextWaveBGAndBGM') > 0;
  bool get isRemoveFieldBuffActorDeath => hasParam('RemoveFieldBuffActorDeath');
  int? get FieldBuffGrantType => _get('FieldBuffGrantType');
  int? get Priority => _get('Priority');
  List<int>? get AddIndividualityEx => _list('AddIndividualityEx');
  bool get isIgnoreResistance => hasParam('IgnoreResistance');

  /// The game passes the raw value as the gain-NP `activeOnly` argument and compares
  /// it there (`< 1`); this flag expresses `GetParam(117) >= 1`.
  bool get isGainNpTargetPassiveIndividuality => getParam('GainNpTargetPassiveIndividuality') >= 1;
  List<int>? get HpReduceToRegainIndiv => getParamArray('HpReduceToRegainIndiv');
  bool get isDisplayActualRecoveryHpFlag => hasParam('DisplayActualRecoveryHpFlag');
  int? get ShiftDeckIndex => _get('ShiftDeckIndex');
  String? get PopValueText => _get('PopValueText');
  bool get isLossHpPerNow => hasParam('IsLossHpPerNow');
  List<int>? get CopyTargetFunctionType => _list('CopyTargetFunctionType');
  bool get isCopyFunctionTargetPTOnly => getParam('CopyFunctionTargetPTOnly') == 1;
  bool get isIgnoreValueUp => hasParam('IgnoreValueUp');
  // skill 964295 ["Value", "Value2"]
  List<String>? get ApplyValueUp => _list('ApplyValueUp');
  bool get isActNoDamageBuff => getParam('ActNoDamageBuff') == 1;
  int? get ActSelectIndex => _get('ActSelectIndex');
  List<int>? get CopyTargetBuffType => _list('CopyTargetBuffType');
  List<int>? get NotSkillCopyTargetFuncIds => _list('NotSkillCopyTargetFuncIds');
  List<int>? get NotSkillCopyTargetIndividualities => _list('NotSkillCopyTargetIndividualities');
  int? get ClassIconAuraEffectId => _get('ClassIconAuraEffectId');
  int? get ActMasterGenderType => _get('ActMasterGenderType');
  int? get IntervalTurn => _get('IntervalTurn');
  int? get IntervalCount => _get('IntervalCount');
  int? get TriggeredFieldCountTarget => _get('TriggeredFieldCountTarget');

  String? get TriggeredFieldCountRange => _get('TriggeredFieldCountRange');
  List<int>? get TargetEnemyRange => _list('TargetEnemyRange'); // 1/2/3

  // TriggeredFuncPositionSameTarget > TriggeredFuncPositionAll > TriggeredFuncPosition
  int? get TriggeredFuncPositionSameTarget => _get('TriggeredFuncPositionSameTarget');
  int? get TriggeredFuncPositionAll => _get('TriggeredFuncPositionAll');
  List<String>? get TriggeredTargetHpRange {
    final v = _vals['TriggeredTargetHpRange'];
    if (v is String) {
      return v.split('/');
    }
    return v;
  }

  List<String>? get TriggeredTargetHpRateRange {
    final v = _vals['TriggeredTargetHpRateRange'];
    if (v is String) {
      return v.split('/');
    }
    return v;
  }

  bool get isExcludeUnSubStateIndiv => hasParam('ExcludeUnSubStateIndiv');
  bool get isProgressTurnOnBoard => getParam('ProgressTurnOnBoard') == 1;
  bool get isCheckTargetResurrectable => hasParam('CheckTargetResurrectable');
  bool get isCancelTransform => hasParam('CancelTransform');
  bool get isUnSubStateWhenContinue => getParam('UnSubStateWhenContinue') > 0;
  bool get isCheckTargetHaveDefeatPoint => hasParam('CheckTargetHaveDefeatPoint');
  int? get NPFixedDamageValue => _get('NPFixedDamageValue');
  bool get isIgnoreShiftSafeDamage => getParam('IgnoreShiftSafeDamage') == 1;
  bool get isActAttackFunction => getParam('ActAttackFunction') > 0;
  bool get isDelayRemoveBuffExpiredOnPlayerTurn => getParam('DelayRemoveBuffExpiredOnPlayerTurn') > 0;
  bool get isAllowRemoveBuff => hasParam('AllowRemoveBuff');
  bool get isNotExecFunctionIfKeepAliveOnWarBoard => getParam('NotExecFunctionIfKeepAliveOnWarBoard') > 0;
  List<int>? get SnapShotParamAddSelfIndv => _list('SnapShotParamAddSelfIndv');
  List<int>? get SnapShotParamAddOpIndv => _list('SnapShotParamAddOpIndv');
  List<int>? get SnapShotParamAddFieldIndv => _list('SnapShotParamAddFieldIndv');
  int? get SnapShotParamAddValue => _get('SnapShotParamAddValue');
  int? get SnapShotParamAddMaxValue => _get('SnapShotParamAddMaxValue');
  int? get SnapShotParamAddMaxCount => _get('SnapShotParamAddMaxCount');
  bool get isNotExecOnTransform => getParam('NotExecOnTransform') == 1;
  bool get isNotRemoveOnTransform => getParam('NotRemoveOnTransform') == 1;
  int? get PriorityBgm => _get('PriorityBgm');
  bool get isBgmAllowSubPlaying => getParam('BgmAllowSubPlaying') == 1;
  int? get BgPriority => _get('BgPriority');
  bool get isPriorityBg => hasParam('PriorityBg');
  bool get isResetPriorityBgmAtWaveStart => hasParam('ResetPriorityBgmAtWaveStart');
  bool get isControlOtherBgmAtOverStageBgm_Priority => hasParam('ControlOtherBgmAtOverStageBgm_Priority');
  List<int>? get ControlOtherBgmAtOverStageBgm_Target => getParamArray('ControlOtherBgmAtOverStageBgm_Target');
  bool get isExtendBuffHalfTurnInOpponentTurn => hasParam('ExtendBuffHalfTurnInOpponentTurn');
  bool get isShortenBuffHalfTurnInOpponentTurn => hasParam('ShortenBuffHalfTurnInOpponentTurn');
  bool get isExtendBuffHalfTurnInPartyTurn => hasParam('ExtendBuffHalfTurnInPartyTurn');
  bool get isShortenBuffHalfTurnInPartyTurn => hasParam('ShortenBuffHalfTurnInPartyTurn');
  bool get isLinkageBuffGrantSuccessEvenIfOtherFailed => hasParam('LinkageBuffGrantSuccessEvenIfOtherFailed');
  String? get DisplayNoEffectCauses => _get('DisplayNoEffectCauses');
  int? get BattlePointId => _get('BattlePointId');
  int? get BattlePointValue => _get('BattlePointValue');
  int? get BattlePointUiUpdateType => _get('BattlePointUiUpdateType');
  bool get isBattlePointOverwrite => getParamBool('BattlePointOverwrite');
  // [CheckOverChargeStageRange]: 0~4 => OC1~5
  List<String>? get CheckOverChargeStageRange => _list('CheckOverChargeStageRange');
  List<ValCheckBattlePointPhaseRange>? get CheckBattlePointPhaseRange =>
      _parseObjList('CheckBattlePointPhaseRange', ValCheckBattlePointPhaseRange.fromJson);
  List<int>? get StartingPosition => _list('StartingPosition');
  int? get FriendShipAbove => _get('FriendShipAbove');
  List<ValDamageRateBattlePointPhase>? get DamageRateBattlePointPhase =>
      _parseObjList('DamageRateBattlePointPhase', ValDamageRateBattlePointPhase.fromJson);
  int? get ParamAddBattlePointPhaseId => _get('ParamAddBattlePointPhaseId');
  int? get ParamAddBattlePointPhaseValue => _get('ParamAddBattlePointPhaseValue');
  List<int>? get ShortenMaxCountEachSkill => _list('ShortenMaxCountEachSkill');
  bool get isChargeHpMaxBeforeBreakGaugeUp => getParam('ChargeHpMaxBeforeBreakGaugeUp') == 1;
  List<int>? get TargetFunctionIndividuality => _list('TargetFunctionIndividuality');
  List<int>? get TargetBuffIndividuality => _list('TargetBuffIndividuality');

  bool get isTargetEnemyClass => getParam('TargetEnemyClass') == 1;
  int? get ParamAddIndividualityTargetType => _get('ParamAddIndividualityTargetType'); // default -1
  List<int>? get TriggeredFuncIndexAndCheckList => _list('TriggeredFuncIndexAndCheckList');
  int? get FuncCheckTargetIndividualityTargetType => _get('FuncCheckTargetIndividualityTargetType');
  int? get FuncCheckTargetIndividualityCountHigher => _get('FuncCheckTargetIndividualityCountHigher');
  int? get FuncCheckTargetIndividualityCountLower => _get('FuncCheckTargetIndividualityCountLower');
  int? get FuncCheckTargetIndividualityCountEqual => _get('FuncCheckTargetIndividualityCountEqual');
  List<List<int>>? get ParamAddSelfIndividualityAndCheck => _2dList('ParamAddSelfIndividualityAndCheck');
  List<List<int>>? get ParamAddOpIndividualityAndCheck => _2dList('ParamAddOpIndividualityAndCheck');
  List<List<int>>? get ParamAddFieldIndividualityAndCheck => _2dList('ParamAddFieldIndividualityAndCheck');
  List<List<int>>? get SnapShotParamAddSelfIndividualityAndCheck =>
      _2dList('SnapShotParamAddSelfIndividualityAndCheck');
  List<List<int>>? get SnapShotParamAddOpIndividualityAndCheck => _2dList('SnapShotParamAddOpIndividualityAndCheck');
  List<List<int>>? get SnapShotParamAddFieldIndividualityAndCheck =>
      _2dList('SnapShotParamAddFieldIndividualityAndCheck');
  int? get EnemyCountChangeTime => _get('EnemyCountChangeTime');
  int? get EnemyCountChangeEffectId => _get('EnemyCountChangeEffectId');
  int? get EnemyCountWaitTimeAfterMessage => _get('EnemyCountWaitTimeAfterMessage');
  bool get isWaitMessageEnd => getParam('WaitMessageEnd') > 0;
  int? get MessageStartDelayTime => _get('MessageStartDelayTime');
  bool get isContinueDisplayMessage => getParam('ContinueDisplayMessage') > 0;
  int? get StartIntervalTurn => _get('StartIntervalTurn');
  int? get StartIntervalCount => _get('StartIntervalCount');
  int? get CommonReleaseId => _get('CommonReleaseId');
  bool get isForceTurnProgressIfTimingIsOverInPartyTurn => getParam('ForceTurnProgressIfTimingIsOverInPartyTurn') == 1;
  bool get isForceTurnProgressIfTimingIsOverInOpponentTurn =>
      getParam('ForceTurnProgressIfTimingIsOverInOpponentTurn') == 1;
  int? get OverwriteFuncInvalidType => _get('OverwriteFuncInvalidType');
  int? get BgmFadeTime => _get('BgmFadeTime');
  bool get isKeepChangeModelAfterContinue => getParamBool('KeepChangeModelAfterContinue');
  int? get DefenceDamageHigher => _get('DefenceDamageHigher');
  int? get SameIndivBuffActorOnField => _get('SameIndivBuffActorOnField');
  bool get isSyncUsedSameIndivBuffActorOnField => getParam('SyncUsedSameIndivBuffActorOnField') > 0;
  int? get OnlyMaxFuncGroupId => _get('OnlyMaxFuncGroupId');
  bool get isUseAttack => getParam('UseAttack') == 1;
  int? get CondParamAddType => _get('CondParamAddType');
  int? get CondParamAddValue => _get('CondParamAddValue');
  int? get CondParamAddMaxValue => _get('CondParamAddMaxValue');
  List<int>? get CondParamAddTargetId => _list('CondParamAddTargetId');
  int? get CondParamRangeType => _get('CondParamRangeType');
  int? get CondParamRangeMaxCount => _get('CondParamRangeMaxCount');
  int? get CondParamRangeMaxValue => _get('CondParamRangeMaxValue');
  List<int>? get CondParamRangeTargetId => _list('CondParamRangeTargetId');
  bool get isExecOnce => getParam('ExecOnce') == 1;
  List<List<int>>? get ApplyBuffIndividuality => _2dList('ApplyBuffIndividuality');
  bool get isExecWhenCanNotAttack => getParam('ExecWhenCanNotAttack') == 1;
  bool get isExecEvenCardSelectState => getParam('ExecEvenCardSelectState') == 1;
  int? get IgnoredCheckBuffType => _get('IgnoredCheckBuffType');
  int? get OverwriteShift => _get('OverwriteShift');
  bool get isIgnoreShiftWhiteFade => getParam('IgnoreShiftWhiteFade') == 1;
  List<int>? get BackStepTargets => _list('BackStepTargets');
  List<int>? get ReplacePositionTargets => _list('ReplacePositionTargets');

  /// 3-state: absent applies to every svt, 1 support only, 0 non-support only.
  int? get ApplySupportSvt => _get('ApplySupportSvt');
  int? get ApplyHighestValueInFieldGroup => _get('ApplyHighestValueInFieldGroup');
  bool get isClassIconChangeSaveGrand => getParam('IsClassIconChangeSaveGrand') > 0;
  int? get ExecuteEffectId => _get('ExecuteEffectId');
  int? get PriorityUpHate => _get('PriorityUpHate');
  bool get isJudgeUseEveryTime => getParam('JudgeUseEveryTime') == 1;
  bool get isIgnoreDeathRate => getParam('IgnoreDeathRate') == 1;
  int? get SubstituteRate => _get('SubstituteRate');
  int? get SubstituteResist => _get('SubstituteResist');
  bool get isUseSvtResistRate => getParam('UseSvtResistRate') == 1;
  bool get isUseBuffResistRate => getParam('UseBuffResistRate') == 1;
  int? get SubstituteSkillId => _get('SubstituteSkillId');
  int? get SubstituteSkillLv => _get('SubstituteSkillLv');
  int? get ResistSkillId => _get('ResistSkillId');
  int? get ResistSkillLv => _get('ResistSkillLv');
  String? get SubstitutePopupText => _get('SubstitutePopupText');
  int? get SubstitutePopupIconId => _get('SubstitutePopupIconId');
  String? get ResistPopupText => _get('ResistPopupText');
  int? get ResistPopupIconId => _get('ResistPopupIconId');
  List<int>? get SubstituteEffectList => _list('SubstituteEffectList');
  List<int>? get ResistEffectList => _list('ResistEffectList');
  bool get isEnablePassiveBuffConvert => getParam('EnablePassiveBuffConvert') > 0;
  int? get FieldBuffApplyTarget => _get('FieldBuffApplyTarget'); // enum FieldBuffApplyTargetType
  int? get MaxGainNp => _get('MaxGainNp');
  int? get MaxHastenNpTurn => _get('MaxHastenNpTurn');
  int? get FunctionTriggerActorTargetFlag =>
      _get('FunctionTriggerActorTargetFlag'); // flag list, enum FuncTriggerActorTargetFlag
  bool get isTurnProgressWithoutGrantActor => getParam('IsTurnProgressWithoutGrantActor') > 0;
  bool get isFuncCheckFieldIndividuality => hasParam('IsFuncCheckFieldIndividuality');
  bool get isIgnoreTargetFuncResult => getParam('IgnoreTargetFuncResult') == 1;
  bool get isExecuteWhenHideText => getParam('ExecuteWhenHideText') == 1;
  bool get isSkipCheckAlive => getParam('SkipCheckAlive') == 1;
  int? get CallServantPosition => _get('CallServantPosition');
  bool get isNotActIfAlreadyAvoidStateBuff => getParam('NotActIfAlreadyAvoidStateBuff') == 1;
  bool get isAvoidFieldBuff => getParam('AvoidFieldBuff') == 1;
  bool get isUseUserSpecifiedLimitCount => getParam('UseUserSpecifiedLimitCount') == 1;
  bool get isParamAddOpCheckDead => getParam('ParamAddOpCheckDead') == 1;
  int? get ResultAggregateGroupId => _get('ResultAggregateGroupId');
  int? get SelfTurnProgressGroup => _get('SelfTurnProgressGroup');
  int? get EnemyCountWaitTimeAfterEffect => _get('EnemyCountWaitTimeAfterEffect');
  List<ValTriggeredTargetBattlePointRateRange>? get TriggeredTargetBattlePointRateRange =>
      _parseObjList('TriggeredTargetBattlePointRateRange', ValTriggeredTargetBattlePointRateRange.fromJson);
  bool get isOnlyAvailableSkill => getParam('OnlyAvailableSkill') == 1;
  int? get UserEquipSkillMaxTargetNum => _get('UserEquipSkillMaxTargetNum');
  bool get isShowMasterPopupDuringNoblePhantasm => getParam('ShowMasterPopupDuringNoblePhantasm') == 1;
  List<List<int>>? get TypeIndividualityEachFunc => _2dList('TypeIndividualityEachFunc');
  bool get isNotRemoveOnShift => getParam('NotRemoveOnShift') == 1;
  bool get isExecuteForEachTargetFuncExecution => getParam('ExecuteForEachTargetFuncExecution') > 0;
  String? get TriggeredTargetNpRange => _get('TriggeredTargetNpRange');
  String? get TriggeredStarRange => _get('TriggeredStarRange');
  String? get CheckSelectedNpRange => _get('CheckSelectedNpRange');
  String? get TriggeredTargetNpTurnRange => _get('TriggeredTargetNpTurnRange');
  String? get CheckSelectedNpTurnRange => _get('CheckSelectedNpTurnRange');

  //
  int? get Individuality => _get('Individuality');
  int? get EventId => _get('EventId');
  int? get AddCount => _get('AddCount');
  int? get RateCount => _get('RateCount');
  int? get DropRateCount => _get('DropRateCount');
  // custom fields
  int? get CommandSpellId => _get('CommandSpellId');
  // end fields

  // methods

  List<int> getAddIndividuality() {
    return [...?AddIndividualtyList, ...?AddIndividualityEx];
  }

  /// Mirrors `FunctionUnitCheck.IsSatisfySupportSvtExec(isSupport)`.
  bool isSatisfySupportSvt(bool isSupport) {
    final v = ApplySupportSvt;
    return v == null || (v < 1) != isSupport;
  }

  static final _rangeClausePattern = RegExp(r'^(?:(<=|>=|!=|<>|==|=|<|>)\s*(\d+)|(\d+)\s*(<=|>=|<|>)?)$');

  /// Mirrors JP `DataVals.IsSatisfyRangeCondition`, shared by the `IsSatisfyAboveBelowCondition`
  /// (`<N`/`N<`) and `IsSatisfyAboveBelowCond` (`<=N`/`N<=`) wrappers. Clauses split on '/'
  /// must all pass; both wrappers compare inclusively, even for `<N`/`N<` (`forceEqual`).
  /// `<` wrapper: [TriggeredFieldCountRange], [TriggeredTargetHpRange], [TriggeredTargetHpRateRange].
  /// `<=` wrapper: [CheckOverChargeStageRange], [CheckBattlePointPhaseRange],
  /// [TriggeredTargetBattlePointRateRange], [TriggeredTargetNpRange], [TriggeredStarRange],
  /// [CheckSelectedNpRange], [TriggeredTargetNpTurnRange], [CheckSelectedNpTurnRange].
  /// Other operator spellings are Chaldea extensions. Bare numbers, '=', '==', '!=', and '<>'
  /// use equality semantics based on the separate single comparison in `BuffScript.matchesValueCondition`.
  static bool isSatisfyRangeText(int value, {String? rangeText, List<String>? ranges, bool forceEqual = false}) {
    final clauses = ranges ?? rangeText?.split('/') ?? const <String>[];
    if (clauses.length == 1 && clauses.single.isEmpty) return true;
    for (final clause in clauses) {
      final match = _rangeClausePattern.firstMatch(clause.trim());
      if (match == null) return false;
      final threshold = int.tryParse((match.group(2) ?? match.group(3))!);
      if (threshold == null) return false;

      final operator =
          match.group(1) ??
          switch (match.group(4)) {
            '<' => '>',
            '<=' => '>=',
            '>' => '<',
            '>=' => '<=',
            _ => '=',
          };
      final matches = switch (operator) {
        '<' => forceEqual ? value <= threshold : value < threshold,
        '>' => forceEqual ? value >= threshold : value > threshold,
        '<=' => value <= threshold,
        '>=' => value >= threshold,
        '!=' || '<>' => value != threshold,
        _ => value == threshold,
      };
      if (!matches) return false;
    }
    return true;
  }

  /// Formats range clauses for display. The original clauses are used for battle checks.
  static List<String> beautifyRangeTexts(List<String> ranges) {
    if (ranges.length == 1) {
      final m = RegExp(r'^(\d+)(<=|<)$').firstMatch(ranges.single);
      final String range = switch (m?.group(2)) {
        '<=' => '>=${m?.group(1)}',
        '<' => '>${m?.group(1)}',
        _ => ranges.single,
      };
      ranges = [range];
    }
    return ranges.map((e) => e.replaceAll('>=', '≥').replaceAll('<=', '≤')).toList();
  }
}

@JsonSerializable()
class ValCheckBattlePointPhaseRange {
  int battlePointId;
  List<String> range;

  ValCheckBattlePointPhaseRange({required this.battlePointId, required this.range});

  factory ValCheckBattlePointPhaseRange.fromJson(Map<String, dynamic> json) =>
      _$ValCheckBattlePointPhaseRangeFromJson(json);

  Map<String, dynamic> toJson() => _$ValCheckBattlePointPhaseRangeToJson(this);
}

@JsonSerializable()
class ValTriggeredTargetBattlePointRateRange {
  int battlePointId;
  List<String> range;

  ValTriggeredTargetBattlePointRateRange({required this.battlePointId, this.range = const []});

  factory ValTriggeredTargetBattlePointRateRange.fromJson(Map<String, dynamic> json) =>
      _$ValTriggeredTargetBattlePointRateRangeFromJson(json);

  Map<String, dynamic> toJson() => _$ValTriggeredTargetBattlePointRateRangeToJson(this);
}

@JsonSerializable()
class ValDamageRateBattlePointPhase {
  int battlePointPhase;
  int value;

  ValDamageRateBattlePointPhase({required this.battlePointPhase, required this.value});

  factory ValDamageRateBattlePointPhase.fromJson(Map<String, dynamic> json) =>
      _$ValDamageRateBattlePointPhaseFromJson(json);

  Map<String, dynamic> toJson() => _$ValDamageRateBattlePointPhaseToJson(this);
}

enum FieldBuffApplyTargetType {
  none(0),
  player(1),
  enemy(2),
  all(3);

  const FieldBuffApplyTargetType(this.value);
  final int value;

  static FieldBuffApplyTargetType fromValue(int value) =>
      values.firstWhere((e) => e.value == value, orElse: () => none);

  bool get onPlayer => this == player || this == all;
  bool get onEnemy => this == enemy || this == all;
}

enum FuncTriggerActorTargetFlag {
  none(0),
  self(1),
  partyOther(2),
  opponents(4),
  partyOtherAll(8),
  opponentsAll(16);

  const FuncTriggerActorTargetFlag(this.value);
  final int value;

  static List<FuncTriggerActorTargetFlag> fromValue(int? value) {
    if (value == null || value == 0) return [];
    return [
      for (final v in values)
        if (v.value != 0 && v.value & value != 0) v,
    ];
  }

  FuncTargetType toFuncTarget() {
    return switch (this) {
      .none => FuncTargetType.noTarget,
      .self => FuncTargetType.self,
      .partyOther => .ptOther,
      .opponents => .enemyAll,
      .partyOtherAll => .ptOtherFull,
      .opponentsAll => .enemyFull,
    };
  }
}
