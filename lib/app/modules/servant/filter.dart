import 'dart:math';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/effect.dart';
import 'package:chaldea/models/gamedata/individuality.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../common/filter_group.dart';
import '../common/filter_page_base.dart';
import '../effect_search/util.dart';

class ServantFilterPage extends FilterPage<SvtFilterData> {
  final bool planMode;
  final bool showSort;
  final bool showPlans;

  const ServantFilterPage({
    super.key,
    required super.filterData,
    super.onChanged,
    super.onReset,
    required this.planMode,
    this.showSort = true,
    this.showPlans = true,
    super.extraFilters,
  });

  @override
  _ServantFilterPageState createState() => _ServantFilterPageState();

  static bool filter(
    SvtFilterData filterData,
    Servant svt, {
    bool planMode = false,
    int eventId = 0,
    SvtStatus? svtStat,
    SvtPlan? svtPlan,
    Region useCostumeTraitForRegion = .jp,
    Iterable<List<int>>? bondBonusTraits,
  }) {
    svtStat ??= svt.status;
    svtPlan ??= svt.curPlan;
    final favoriteState = planMode ? filterData.planFavorite : filterData.favorite;
    if (!favoriteState.check(svtStat.cur.favorite)) {
      return false;
    }

    if (filterData.planCompletion.options.isNotEmpty) {
      if (!svtStat.favorite) return false;
      final planCompletion = <SvtPlanScope>[
        // The select-all marker must be neutral when every selected scope is required.
        if (filterData.planCompletion.matchAll) SvtPlanScope.all,
        if (svtPlan.ascension > svtStat.cur.ascension) SvtPlanScope.ascension,
        if ([for (var i = 0; i < kActiveSkillNums.length; i++) svtPlan.skills[i] > svtStat.cur.skills[i]].any((e) => e))
          SvtPlanScope.active,
        if ([for (var i = 0; i < kAppendSkillNums.length; i++) svtPlan.appendSkills[i] > svtStat.cur.appendSkills[i]]
            .any((e) => e))
          SvtPlanScope.append,
        if ([
          for (var costume in svt.costumesForPlan.values)
            (svtPlan.costumes[costume.battleCharaId] ?? 0) > (svtStat.cur.costumes[costume.battleCharaId] ?? 0),
        ].any((e) => e))
          SvtPlanScope.costume,
        if (svtStat.cur.bondLimit < svtPlan.bondLimit) SvtPlanScope.bondLimit,
        if ([
          svtPlan.grail > svtStat.cur.grail,
          svtPlan.fouHp5 > svtStat.cur.fouHp5,
          svtPlan.fouAtk5 > svtStat.cur.fouAtk5,
          svtPlan.fouHp4 > svtStat.cur.fouHp4,
          svtPlan.fouAtk4 > svtStat.cur.fouAtk4,
          svtPlan.fouHp3 > svtStat.cur.fouHp3,
          svtPlan.fouAtk3 > svtStat.cur.fouAtk3,
        ].any((e) => e))
          SvtPlanScope.misc,
      ];
      if (!filterData.planCompletion.matchAny(planCompletion)) return false;
    }
    // svt data filter
    // skill level
    if (filterData.curStatus.options.isNotEmpty) {
      if (!svtStat.favorite) return false;
      int minActive = Maths.min(svtStat.cur.skills, 0);
      int append2 = svtStat.cur.appendSkills[1];
      int minAppend = Maths.min(svtStat.cur.appendSkills.where((e) => e > 0), -1);
      final values = [
        svtStat.cur.ascension < 4 ? SvtStatusState.asc3 : SvtStatusState.asc4,
        minActive == 10 ? SvtStatusState.active10 : (minActive == 9 ? SvtStatusState.active9 : SvtStatusState.active8),
        append2 < 9 ? SvtStatusState.appendTwo8 : SvtStatusState.appendTwo9,
        if (minAppend != -1) minAppend < 9 ? SvtStatusState.append8 : SvtStatusState.append9,
      ];

      if (!filterData.curStatus.matchAny(values)) {
        return false;
      }
    }
    if (!filterData.miscStatus.matchAny([
      svt.isDupSvt ? SvtStatusMiscType.secondarySvt : SvtStatusMiscType.primarySvt,
      if (svtStat.grandSvt) SvtStatusMiscType.grandSvt,
    ])) {
      return false;
    }

    int? comparedBond = filterData.bondValue.radioValue;
    if (comparedBond == -1 && filterData.customBondValue >= 0) comparedBond = filterData.customBondValue;

    if (comparedBond != null && comparedBond >= 0 && filterData.bondCompare.options.isNotEmpty) {
      final bond = svtStat.bond;
      if (filterData.bondCompare.options.every((c) => !c.test(bond, comparedBond!))) {
        return false;
      }
    }
    if (filterData.bondLimitState.isNotEmpty) {
      if (!svtStat.favorite) return false;
      final state = svtStat.isReachBondLimit ? SvtBondLimitState.atLimit : SvtBondLimitState.belowLimit;
      if (!filterData.bondLimitState.matchOne(state)) return false;
    }

    // class name
    if (!filterData.svtClass.matchOne(svt.className, compare: SvtClassX.match)) {
      return false;
    }
    if (!filterData.rarity.matchAny({svt.rarity, ...svt.ascensionAdd.overwriteRarity.all.values})) {
      return false;
    }
    if (filterData.cardDeck.isNotEmpty) {
      final cardType = CardDeckType.resolve(svt.cards);
      if (!filterData.cardDeck.matchOne(cardType)) {
        return false;
      }
    }

    if (filterData.tdCardType.options.isNotEmpty && filterData.tdType.options.isNotEmpty) {
      if (!svt.noblePhantasms.any(
        (np) => filterData.tdCardType.contain(np.svt.card) && filterData.tdType.contain(np.damageType),
      )) {
        return false;
      }
    } else {
      if (!filterData.tdCardType.matchAny(svt.noblePhantasms.map((e) => e.svt.card).toList())) {
        return false;
      }
      if (!filterData.tdType.matchAny(svt.noblePhantasms.map((e) => e.damageType))) {
        return false;
      }
    }

    // plan status
    if (!filterData.priority.matchOne(svtStat.priority)) {
      return false;
    }
    // end plan status

    final region = filterData.region.radioValue;
    if (region != null && region != Region.jp) {
      final released = db.gameData.mappingData.entityRelease.ofRegion(region);
      if (released?.contains(svt.id) == false) {
        return false;
      }
    }

    if (!filterData.obtain.matchAny(svt.obtains)) {
      return false;
    }

    if (!filterData.attribute.matchAny({svt.attribute, ...svt.ascensionAdd.attribute.all.values})) {
      return false;
    }
    final policy = svt.profile.stats?.policy ?? ServantPolicy.none,
        personality = svt.profile.stats?.personality ?? ServantPersonality.none;
    if (!filterData.policy.matchAny({policy, ...svt.limits.values.map((e) => e.policy ?? policy)})) {
      return false;
    }
    if (!filterData.personality.matchAny({
      personality,
      ...svt.limits.values.map((e) => e.personality ?? personality),
    })) {
      return false;
    }

    final traits = _traitsForRegion(svt, region).map((e) => kTraitIdMapping[e] ?? Trait.unknown).toSet();
    if (!filterData.gender.matchAny({svt.gender, ...Gender.values.where((e) => traits.contains(e.trait))})) {
      return false;
    }

    if (!filterData.trait.matchAny(traits)) {
      return false;
    }
    if (filterData.bondBonusCeIds.isNotEmpty) {
      bool _checkCe(List<int> selfTraits, int ceId) {
        final bonusData = db.gameData.others.bondBonusCes[ceId];
        if (bonusData == null) return false;
        return Individuality.checkSignedMultiIndividuality(selfArray: selfTraits, signedTargetsArray: bonusData.traits);
      }

      final limits = {...range(5), ...svt.costume.keys, ...svt.ascensionAdd.individuality2.all.keys};
      final traitsByLimit =
          bondBonusTraits ??
          limits.map((limitCount) {
            final traits = svt.getIndividuality(eventId, limitCount);
            if (!useCostumeTraitForRegion.isJP && traits.contains(Trait.hasCostume.value)) {
              if (!db.gameData.mappingData.isSvtTraitRelease(
                svtCollectionNo: svt.collectionNo,
                trait: Trait.hasCostume.value,
                region: useCostumeTraitForRegion,
              )) {
                traits.removeWhere((e) => e == Trait.hasCostume.value);
              }
            }
            return traits;
          });
      if (!traitsByLimit.any((traits) {
        return (filterData.bondBonusCeIds.matchAll
            ? filterData.bondBonusCeIds.options.every
            : filterData.bondBonusCeIds.options.any)((ceId) => _checkCe(traits, ceId));
      })) {
        return false;
      }
    }
    if (filterData.effectType.isNotEmpty || filterData.targetTrait.isNotEmpty || filterData.effectTarget.isNotEmpty) {
      final mappingData = db.gameData.mappingData;
      final effectRegion = region ?? Region.jp;
      List<BaseFunction> funcs = [
        if (filterData.effectScope.contain(SvtEffectScope.active))
          for (final skill in svt.skills)
            if (mappingData.isSvtSkillRelease(svtId: svt.id, skillId: skill.id, region: effectRegion))
              ...skill.filteredFunction(includeTrigger: true),
        if (filterData.effectScope.contain(SvtEffectScope.passive))
          for (final skill in svt.classPassive) ...skill.filteredFunction(includeTrigger: true),
        if (filterData.effectScope.contain(SvtEffectScope.passive))
          for (final skill in svt.extraPassive)
            if (skill.extraPassive.any((e) => e.getValidEventIds().isEmpty))
              ...skill.filteredFunction(includeTrigger: true),
        if (filterData.effectScope.contain(SvtEffectScope.append))
          for (final skill in svt.appendPassive) ...skill.skill.filteredFunction(includeTrigger: true),
        if (filterData.effectScope.contain(SvtEffectScope.td))
          for (final td in svt.noblePhantasms)
            if (mappingData.isSvtTdRelease(svtId: svt.id, tdId: td.id, region: effectRegion))
              ...td.filteredFunction(includeTrigger: true),
      ];
      if (filterData.effectTarget.isNotEmpty) {
        funcs.retainWhere((func) {
          return filterData.effectTarget.matchOne(EffectTarget.fromFunc(func.funcTargetType));
        });
      }
      if (filterData.targetTrait.isNotEmpty) {
        funcs.retainWhere((func) => EffectFilterUtil.checkFuncTraits(func, filterData.targetTrait));
      }
      if (funcs.isEmpty) return false;
      if (filterData.effectType.options.isEmpty) return true;
      if (filterData.effectType.matchAll) {
        if (!filterData.effectType.options.every((effect) => funcs.any((func) => effect.match(func)))) {
          return false;
        }
      } else {
        if (!filterData.effectType.options.any((effect) => funcs.any((func) => effect.match(func)))) {
          return false;
        }
      }
    }
    final freeSvtEvent = filterData.freeExchangeSvtEvent.radioValue;
    if (freeSvtEvent != null) {
      if (!freeSvtEvent.shop.any(
        (shop) =>
            (shop.purchaseType == PurchaseType.servant || shop.purchaseType == PurchaseType.eventSvtJoin) &&
            shop.targetIds.contains(svt.id),
      )) {
        return false;
      }
    }
    if (filterData.isEventSvt && eventId > 0) {
      if (svt.eventSkills(eventId: eventId, includeZero: false).isEmpty) {
        return false;
      }
    }
    return true;
  }

  static Iterable<int> _traitsForRegion(Servant svt, Region? region) {
    if (region == null || region.isJP) return svt.traitsAll;
    final mapping = db.gameData.mappingData;
    final released = mapping.costumeRelease.ofRegion(region);
    final Set<int> traits;
    if (released == null || released.isEmpty) {
      traits = svt.traitsAll;
    } else {
      final individuality = svt.ascensionAdd.individuality2;
      traits = {
        ...svt.traits,
        for (final ids in individuality.ascension.values) ...ids,
        for (final (battleCharaId, ids) in individuality.costume.items)
          if (released.contains(battleCharaId)) ...ids,
      };
      for (final add in svt.traitAdd) {
        final costume = add.limitCount >= 10 ? svt.getCostume(add.limitCount) : null;
        if (costume == null || released.contains(costume.battleCharaId)) traits.addAll(add.trait);
      }
    }
    return traits.where(
      (id) => mapping.isSvtTraitRelease(svtCollectionNo: svt.collectionNo, trait: id, region: region),
    );
  }
}

class _ServantFilterPageState extends FilterPageState<SvtFilterData, ServantFilterPage> {
  int _lastResetTime = 0;
  List<Event> freeExchangeSvtEvents = [];

  @override
  void initState() {
    super.initState();
    freeExchangeSvtEvents = db.gameData.events.values.where((e) => e.isExchangeSvtEvent && e.shop.isNotEmpty).toList();
    freeExchangeSvtEvents.sort2((e) => -e.startedAt);
  }

  @override
  Widget build(BuildContext context) {
    return buildAdaptive(
      title: Text(S.current.filter, textScaler: const TextScaler.linear(0.8)),
      actions: getDefaultActions(
        onTapReset: () {
          filterData.reset();
          final now = DateTime.now().timestamp;
          if (now - _lastResetTime < 2) {
            filterData.favorite = FavoriteState.all;
          }
          _lastResetTime = now;
          widget.onReset?.call();
          update();
        },
      ),
      content: getListViewBody(
        restorationId: 'svt_list_filter',
        children: [
          getGroup(
            header: S.current.filter_shown_type,
            children: [
              if (!widget.planMode)
                FilterGroup.display(
                  useGrid: filterData.useGrid,
                  onChanged: (v) {
                    if (v != null) filterData.useGrid = v;
                    update();
                  },
                ),
              FilterGroup<FavoriteState>(
                options: FavoriteState.values,
                combined: true,
                values: FilterRadioData.nonnull(widget.planMode ? filterData.planFavorite : filterData.favorite),
                padding: EdgeInsets.zero,
                optionBuilder: (v) {
                  return Text.rich(
                    TextSpan(
                      children: [
                        CenterWidgetSpan(child: Icon(v.icon, size: 16)),
                        TextSpan(text: v.shownName),
                      ],
                    ),
                  );
                },
                onFilterChanged: (v, _) {
                  if (widget.planMode) {
                    filterData.planFavorite = v.radioValue!;
                  } else {
                    filterData.favorite = v.radioValue!;
                  }
                  update();
                },
              ),
            ],
          ),
          if (widget.showSort)
            getGroup(
              header: S.current.filter_sort,
              children: [
                for (int i = 0; i < min(4, filterData.sortKeys.length); i++)
                  getSortButton<SvtCompare>(
                    prefix: '${i + 1}',
                    value: filterData.sortKeys[i],
                    items: {for (final e in SvtCompare.values) e: e.showName},
                    onSortAttr: (key) {
                      filterData.sortKeys[i] = key ?? filterData.sortKeys[i];
                      update();
                    },
                    reversed: filterData.sortReversed[i] ?? filterData.sortKeys[i].defaultReversed,
                    onSortDirectional: (reversed) {
                      filterData.sortReversed[i] = reversed;
                      update();
                    },
                  ),
              ],
            ),
          ...?widget.extraFilters?.call(context, update),
          buildClassFilter(filterData.svtClass),
          FilterGroup<int>(
            title: Text(S.current.filter_sort_rarity, style: textStyle),
            options: const [0, 1, 2, 3, 4, 5],
            values: filterData.rarity,
            optionBuilder: (v) => Text('$v$kStarChar'),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<int>(
            title: Text(S.current.noble_phantasm, style: textStyle),
            options: [CardType.arts.value, CardType.buster.value, CardType.quick.value],
            values: filterData.tdCardType,
            optionBuilder: (v) => Text(CardType.getName(v).toTitle()),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<TdEffectFlag>(
            values: filterData.tdType,
            options: TdEffectFlag.values,
            optionBuilder: (v) => Text(Transl.enums(v, (enums) => enums.tdEffectFlag).l),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          getGroup(
            header: S.current.bond,
            children: [
              FilterGroup<CompareOperator>(
                combined: true,
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                innerPadding: const .symmetric(horizontal: 12),
                options: CompareOperator.values,
                values: filterData.bondCompare,
                optionBuilder: (v) => Text(v.text),
                onFilterChanged: (v, last) {
                  if (v.contain(CompareOperator.lessThan) && v.contain(CompareOperator.moreThan)) {
                    if (last == CompareOperator.lessThan) {
                      v.options.remove(CompareOperator.moreThan);
                    } else if (last == CompareOperator.moreThan) {
                      v.options.remove(CompareOperator.lessThan);
                    }
                  }
                  if (v.options.isEmpty && last != null) {
                    v.options.add(last);
                  }
                  setState(() {
                    update();
                  });
                },
              ),
              FilterGroup<int>(
                combined: true,
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                innerPadding: const .symmetric(horizontal: 12),
                options: const [5, 6, 9, 10, -1],
                values: filterData.bondValue,
                optionBuilder: (v) {
                  String text;
                  if (v >= 0) {
                    text = v.toString();
                  } else {
                    if (filterData.bondValue.radioValue == -1 && filterData.customBondValue >= 0) {
                      text = filterData.customBondValue.toString();
                    } else {
                      text = 'X';
                    }
                  }
                  return Text(text);
                },
                onFilterChanged: (_, lastChanged) async {
                  if (lastChanged != -1) {
                    setState(() {
                      filterData.customBondValue = -1;
                      update();
                    });
                    return;
                  }
                  if (!mounted) return;
                  final int? selectedBond = await router.showDialog(
                    builder: (context) => SimpleDialog(
                      title: Text(S.current.general_custom),
                      children: [
                        SimpleDialogOption(
                          child: Text(S.current.reset),
                          onPressed: () {
                            Navigator.pop(context, null);
                          },
                        ),
                        for (final bond in range(5, kBondLvMax + 1))
                          SimpleDialogOption(
                            child: Text('${S.current.bond} $bond'),
                            onPressed: () {
                              Navigator.pop(context, bond);
                            },
                          ),
                      ],
                    ),
                  );
                  if (selectedBond != null) {
                    filterData.bondValue.set(-1);
                    filterData.customBondValue = selectedBond;
                  } else {
                    filterData.bondValue.reset();
                    filterData.customBondValue = -1;
                  }
                  if (mounted) {
                    setState(() {
                      update();
                    });
                  }
                },
              ),
              FilterGroup<SvtBondLimitState>(
                combined: true,
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                innerPadding: const .symmetric(horizontal: 8),
                options: SvtBondLimitState.values,
                values: filterData.bondLimitState,
                optionBuilder: (v) => Text(switch (v) {
                  .atLimit => S.current.bond_at_limit,
                  .belowLimit => S.current.bond_below_limit,
                }),
                onFilterChanged: (_, _) => update(),
              ),
              FilterGroup<int>(
                padding: EdgeInsets.zero,
                title: Text(S.current.bond_bonus, style: textStyle),
                options: db.gameData.others.bondBonusCes.keys.toList(),
                showMatchAll: true,
                values: filterData.bondBonusCeIds,
                constraints: const BoxConstraints(),
                shrinkWrap: true,
                optionBuilder: (v) =>
                    db.gameData.craftEssencesById[v]?.iconBuilder(
                      context: context,
                      jumpToDetail: false,
                      height: 36,
                      padding: EdgeInsets.all(3),
                    ) ??
                    Text(v.toString()),
                onFilterChanged: (value, _) {
                  update();
                },
              ),
            ],
          ),
          if (widget.showPlans) ...[
            buildGroupDivider(text: S.current.plan),
            FilterGroup<int>(
              title: Text(
                '${S.current.priority} (${S.current.display_setting} - ${S.current.setting_priority_tagging})',
                style: textStyle,
              ),
              options: const [1, 2, 3, 4, 5],
              values: filterData.priority,
              optionBuilder: (value) {
                String text = value.toString();
                final tag = db.settings.gameplay.priorityTags[value];
                if (tag != null && tag.isNotEmpty) {
                  text += ' $tag';
                }
                return Text(text);
              },
              onFilterChanged: (value, _) {
                update();
              },
            ),
            FilterGroup<SvtPlanScope>(
              title: Text(S.current.filter_plan_not_reached, style: textStyle),
              options: SvtPlanScope.values,
              values: filterData.planCompletion,
              showMatchAll: true,
              optionBuilder: (v) {
                return Text(switch (v) {
                  SvtPlanScope.all => '(${S.current.general_all})',
                  SvtPlanScope.ascension => S.current.ascension_short,
                  SvtPlanScope.active => S.current.active_skill_short,
                  SvtPlanScope.append => S.current.append_skill_short,
                  SvtPlanScope.costume => S.current.costume,
                  SvtPlanScope.bondLimit => S.current.bond_lanterns,
                  SvtPlanScope.misc => S.current.general_others,
                });
              },
              onFilterChanged: (value, lastChanged) {
                if (lastChanged == SvtPlanScope.all) {
                  if (value.contain(SvtPlanScope.all)) {
                    value.options = SvtPlanScope.values.toSet();
                  } else {
                    value.options.clear();
                  }
                } else if (lastChanged != null) {
                  value.options.remove(SvtPlanScope.all);
                }
                update();
              },
            ),
            FilterGroup<SvtStatusState>(
              title: Text("${S.current.current_}: ${S.current.ascension_short}/${S.current.active_skill_short}"),
              options: const [
                SvtStatusState.asc3,
                SvtStatusState.asc4,
                SvtStatusState.active8,
                SvtStatusState.active9,
                SvtStatusState.active10,
              ],
              values: filterData.curStatus,
              optionBuilder: (v) => Text(v.shownName),
              onFilterChanged: (value, _) {
                update();
              },
            ),
            FilterGroup<SvtStatusState>(
              title: Text(
                "${S.current.current_}: ${S.current.append_skill_short}2/${S.current.append_skill_short}(Unlocked only)",
              ),
              options: const [
                SvtStatusState.appendTwo8,
                SvtStatusState.appendTwo9,
                // SvtStatusState.appendTwo10,
                SvtStatusState.append8,
                SvtStatusState.append9,
                // SvtStatusState.append10,
              ],
              values: filterData.curStatus,
              optionBuilder: (v) => Text(v.shownName),
              onFilterChanged: (value, _) {
                update();
              },
            ),
            FilterGroup<SvtStatusMiscType>(
              title: Text(S.current.general_others),
              options: SvtStatusMiscType.values,
              values: filterData.miscStatus,
              optionBuilder: (v) => Text(v.shownName),
              onFilterChanged: (v, _) {
                setState(() {
                  update();
                });
              },
            ),
          ],
          buildGroupDivider(text: S.current.gamedata),
          FilterGroup<Region>(
            title: Text(S.current.game_server, style: textStyle),
            options: Region.values,
            values: filterData.region,
            optionBuilder: (v) => Text(v.localName),
            onFilterChanged: (v, _) {
              update();
            },
          ),
          FilterGroup<SvtObtain>(
            title: Text(S.current.filter_obtain, style: textStyle),
            options: SvtObtain.values,
            values: filterData.obtain,
            optionBuilder: (v) => Text(Transl.svtObtain(v).l),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<ServantSubAttribute>(
            title: Text(S.current.svt_sub_attribute, style: textStyle),
            options: ServantSubAttribute.validValues,
            values: filterData.attribute,
            optionBuilder: (v) => Text(Transl.svtSubAttribute(v).l),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<ServantPolicy>(
            title: Text(S.current.svt_attribute, style: textStyle),
            options: ServantPolicy.values.sublist(1, ServantPolicy.values.length - 1),
            values: filterData.policy,
            optionBuilder: (v) => Text(Transl.servantPolicy(v).l),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<ServantPersonality>(
            values: filterData.personality,
            options: ServantPersonality.values.sublist(1, ServantPersonality.values.length - 1),
            optionBuilder: (v) => Text(Transl.servantPersonality(v).l),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<Gender>(
            title: Text(S.current.gender, style: textStyle),
            options: Gender.values.toList(),
            values: filterData.gender,
            optionBuilder: (v) => Text(Transl.gender(v).l),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<CardDeckType>(
            title: Text(S.current.info_cards, style: textStyle),
            options: CardDeckType.values,
            values: filterData.cardDeck,
            optionBuilder: (v) => v == CardDeckType.others
                ? Text(S.current.general_others)
                : Text.rich(
                    TextSpan(
                      children: [
                        for (final (card, count, color) in [
                          ('Q', v.q, Colors.green.shade800),
                          ('A', v.a, Colors.blue.shade800),
                          ('B', v.b, Colors.red),
                        ])
                          TextSpan(
                            text: card * count,
                            style: TextStyle(color: color),
                          ),
                      ],
                    ),
                  ),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<Trait>(
            title: Text(S.current.trait, style: textStyle),
            options: _traitsForFilter.toList(),
            values: filterData.trait,
            optionBuilder: (v) => Text(Transl.traitName(v.value)),
            showMatchAll: true,
            showInvert: true,
            onFilterChanged: (value, _) {
              update();
            },
          ),
          buildGroupDivider(text: S.current.effect_search),
          FilterGroup<SvtEffectScope>(
            title: Text(S.current.effect_scope),
            options: SvtEffectScope.values,
            values: filterData.effectScope,
            optionBuilder: (v) => Text(v.shownName),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<EffectTarget>(
            title: Text(S.current.effect_target),
            options: EffectTarget.values,
            values: filterData.effectTarget,
            optionBuilder: (v) => Text(v.shownName),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          EffectFilterUtil.buildTraitFilter(context, filterData.targetTrait, update),
          FilterGroup<SkillEffect>(
            title: Text(S.current.effect_type),
            options: _getValidEffects(SkillEffect.kAttack),
            values: filterData.effectType,
            showMatchAll: true,
            showInvert: false,
            optionBuilder: (v) => Text(v.lName),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          const SizedBox(height: 4),
          FilterGroup<SkillEffect>(
            options: _getValidEffects(SkillEffect.kDefence),
            values: filterData.effectType,
            optionBuilder: (v) => Text(v.lName),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          const SizedBox(height: 4),
          FilterGroup<SkillEffect>(
            options: _getValidEffects(SkillEffect.kDebuffRelated),
            values: filterData.effectType,
            optionBuilder: (v) => Text(v.lName),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          const SizedBox(height: 4),
          FilterGroup<SkillEffect>(
            options: _getValidEffects(SkillEffect.kOthers),
            values: filterData.effectType,
            optionBuilder: (v) => Text(v.lName),
            onFilterChanged: (value, _) {
              update();
            },
          ),
          FilterGroup<Event>(
            title: Text(S.current.free_exchange_svt),
            options: freeExchangeSvtEvents.toList(),
            values: filterData.freeExchangeSvtEvent,
            optionBuilder: (v) => Text(v.lShortName.l.setMaxLines(1)),
            onFilterChanged: (value, _) {
              update();
            },
          ),
        ],
      ),
    );
  }

  List<SkillEffect> _getValidEffects(List<SkillEffect> effects) {
    return effects.where((v) => !SkillEffect.svtIgnores.contains(v)).toList();
  }
}

const _traitsForFilter = <Trait>{
  // ce
  Trait.hasCostume,
  Trait.livingHuman,
  Trait.havingAnimalsCharacteristics, // 兽科
  //
  Trait.dragon,
  Trait.riding,
  Trait.divine,
  Trait.humanoid, //?
  Trait.demonBeast,
  Trait.king,
  Trait.roman,
  Trait.arthur,
  Trait.saberface,
  Trait.weakToEnumaElish,
  Trait.brynhildsBeloved,
  Trait.greekMythologyMales,
  Trait.threatToHumanity,
  Trait.demonic,
  Trait.giant,
  Trait.superGiant,
  Trait.skyOrEarthExceptPseudoAndDemiServant,
  Trait.hominidaeServant,
  Trait.demonicBeastServant, // 魔兽型
  Trait.childServant,
  Trait.existenceOutsideTheDomain,
  Trait.oni,
  Trait.genji,
  Trait.mechanical,
  Trait.fae,
  Trait.knightsOfTheRound,
  Trait.fairyTaleServant,
  Trait.divineSpirit,
  Trait.summerModeServant,
  Trait.immuneToPigify,
};
