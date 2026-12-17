import 'dart:math';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/modules/common/filter_group.dart';
import 'package:chaldea/app/modules/common/misc.dart';
import 'package:chaldea/app/tools/item_center.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../command_code/cmd_code_list.dart';
import '../../item/item.dart';
import 'leveling_cost_page.dart';

class SvtPlanTab extends StatefulWidget {
  final Servant svt;

  const SvtPlanTab({super.key, required this.svt});

  @override
  State<StatefulWidget> createState() => _SvtPlanTabState();
}

enum BondPlanField {
  level,
  currentLimit,
  targetLimit,
  value;

  String get label => switch (this) {
    .level => '${S.current.bond} Lv.',
    .value => S.current.info_bond_points,
    .currentLimit => '${S.current.current_} ${S.current.bond_limit}',
    .targetLimit => '${S.current.target} ${S.current.bond_limit}',
  };
}

typedef BondPlanValues = ({int level, int currentLimit, int targetLimit, int value});

class _SvtPlanTabState extends State<SvtPlanTab> {
  /// in edit mode, change skill lv_a to lv_b and take out the items
  bool enhanceMode = false;
  late TextEditingController _coinEditController;
  SvtPlan enhancePlan = SvtPlan.empty();

  Servant get svt => widget.svt;

  SvtPlan get plan => svt.curPlan;

  SvtStatus get status => svt.status;

  @override
  void initState() {
    super.initState();
    _coinEditController = TextEditingController(text: db.curUser.items[svt.coin?.item.id]?.toString());
  }

  @override
  void dispose() {
    super.dispose();
    _coinEditController.dispose();
  }

  bool showDetail(SvtPlanDetail detail) {
    return !db.settings.display.hideSvtPlanDetails.contains(detail);
  }

  @override
  Widget build(BuildContext context) {
    final inputMode = db.settings.display.svtPlanInputMode;
    if (svt.skills.isEmpty) {
      return Center(child: Text('${svt.lName.l} has no skills'));
    }
    status.validate(svt);
    final curVal = status.cur;
    final targetVal = enhanceMode ? enhancePlan : plan;
    targetVal.validate(curVal);
    // ascension part
    List<Widget> children = [];

    if (showDetail(SvtPlanDetail.ascension)) {
      children.add(
        TileGroup(
          header: S.current.ascension_up,
          children: <Widget>[
            buildPlanRow(
              inputMode: inputMode,
              leading: const SizedBox(
                width: 33,
                height: 33,
                child: Center(child: FaIcon(FontAwesomeIcons.seedling, size: 28, color: Colors.lightGreen)),
              ),
              title: S.current.ascension_up,
              start: curVal.ascension,
              end: targetVal.ascension,
              minVal: 0,
              maxVal: 4,
              onValueChanged: (_start, _end) {
                status.cur.favorite = plan.favorite = true;
                curVal.ascension = _start;
                targetVal.ascension = _end;
                updateState();
              },
              detailPageBuilder: (context) => LevelingCostPage(
                costList: svt.ascensionMaterials,
                title: S.current.ascension_up,
                curLv: curVal.ascension,
                targetLv: targetVal.ascension,
              ),
            ),
          ],
        ),
      );
    }

    //skill part
    if (showDetail(SvtPlanDetail.activeSkill)) {
      List<Widget> skillWidgets = [];
      for (final skillNum in kActiveSkillNums) {
        final index = skillNum - 1;
        final skills = svt.groupedActiveSkills[skillNum] ?? [];
        if (skills.isEmpty) continue;
        final skill = svt.getDefaultSkill(skills, db.curUser.region) ?? skills.last;
        skillWidgets.add(
          buildPlanRow(
            inputMode: inputMode,
            leading: db.getIconImage(skill.icon, width: 33, onTap: skill.routeTo),
            title: Transl.skillNames(skill.name).l,
            start: curVal.skills[index],
            end: targetVal.skills[index],
            minVal: 1,
            maxVal: 10,
            onValueChanged: (_start, _end) {
              status.cur.favorite = true;
              curVal.skills[index] = _start;
              targetVal.skills[index] = _end;
              updateState();
            },
            detailPageBuilder: (context) => LevelingCostPage(
              costList: svt.skillMaterials,
              title: '${S.current.skill} $skillNum - ${Transl.skillNames(skill.name).l}',
              curLv: curVal.skills[index],
              targetLv: targetVal.skills[index],
            ),
          ),
        );
      }
      children.add(TileGroup(header: S.current.skill_up, children: skillWidgets));
    }

    // append skill
    if (showDetail(SvtPlanDetail.appendSkill)) {
      List<Widget> appendSkillWidgets = [];
      for (int index = 0; index < kAppendSkillNums.length; index++) {
        final skill = svt.appendPassive.getOrNull(index)?.skill;
        if (skill == null) continue;
        appendSkillWidgets.add(
          buildPlanRow(
            inputMode: inputMode,
            leading: db.getIconImage(skill.icon, width: 33, onTap: skill.routeTo),
            title: Transl.skillNames(skill.name).l,
            start: curVal.appendSkills[index],
            end: targetVal.appendSkills[index],
            minVal: 0,
            maxVal: 10,
            labelFormatter: (v) => v == 0 ? '-' : v.toString(),
            onValueChanged: (_start, _end) {
              status.cur.favorite = true;
              curVal.appendSkills[index] = _start;
              targetVal.appendSkills[index] = _end;
              updateState();
            },
            detailPageBuilder: (context) => LevelingCostPage(
              costList: {
                if (svt.coin != null) 0: LvlUpMaterial(items: [ItemAmount(amount: 120, item: svt.coin!.item)], qp: 0),
                ...svt.appendSkillMaterials,
              },
              title: '${S.current.append_skill} ${index + 1} - ${Transl.skillNames(skill.name).l}',
              curLv: curVal.appendSkills[index],
              targetLv: targetVal.appendSkills[index],
            ),
          ),
        );
      }
      children.add(TileGroup(header: S.current.append_skill, children: appendSkillWidgets));
    }

    // costume part
    if (showDetail(SvtPlanDetail.costume)) {
      List<Widget> dressWidgets = [];
      for (final costume in svt.costumesForPlan.values) {
        dressWidgets.add(
          buildPlanRow(
            inputMode: costume.costumeCollectionNo > 0 ? .dropdown : null,
            leading: InkWell(
              child: db.getIconImage(
                svt.extraAssets.faces.costume?[costume.battleCharaId] ??
                    db.gameData.costumesByCharaId[costume.battleCharaId]?.icon ??
                    Atlas.assetItem(Items.costumeIconId),
                aspectRatio: 132 / 144,
                width: 33,
                placeholder: (ctx) => db.getIconImage(Atlas.assetItem(Items.costumeIconId)),
              ),
              onTap: () {
                router.push(url: Routes.costumeI(costume.collectionPriorCharaId));
              },
            ),
            title: costume.lName.l,
            subtitle: Transl.isJP ? null : costume.name,
            start: curVal.costumes[costume.battleCharaId] ?? 0,
            end: targetVal.costumes[costume.battleCharaId] ?? 0,
            minVal: 0,
            maxVal: 1,
            onValueChanged: (_start, _end) {
              status.cur.favorite = true;
              curVal.costumes[costume.battleCharaId] = _start;
              targetVal.costumes[costume.battleCharaId] = _end;
              updateState();
            },
            detailPageBuilder: (context) => LevelingCostPage(
              costList: {0: ?svt.costumeMaterialsForPlan[costume.battleCharaId]},
              title: '${S.current.costume_unlock} - ${costume.lName.l}',
            ),
          ),
        );
      }

      if (dressWidgets.isNotEmpty) {
        children.add(TileGroup(header: S.current.costume_unlock, children: dressWidgets));
      }
    }
    final grailLevels = db.gameData.constData.svtGrailCost[svt.rarity]?.keys;
    final extraParts1 = [
      if (showDetail(SvtPlanDetail.coin) && svt.coin != null)
        ListTile(
          dense: true,
          // horizontalTitleGap: 3,
          leading: InkWell(
            child: Item.iconBuilder(context: context, item: svt.coin!.item, width: 33),
          ),
          title: Text(S.current.servant_coin),
          subtitle: Text('${S.current.coin_summon_num}: ${svt.coin?.summonNum}'),
          trailing: db.onUserData(
            (context, snapshot) => TextButton(
              onPressed: () {
                InputCancelOkDialog.number(
                  title: S.current.servant_coin,
                  initValue: db.curUser.items[svt.coin?.item.id],
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  onSubmit: (v) {
                    final coinId = svt.coin?.item.id;
                    if (coinId != null) {
                      db.curUser.items[coinId] = v;
                      updateState();
                    }
                  },
                ).showDialog(context);
              },
              child: Text(
                '${(db.curUser.items[svt.coin?.item.id] ?? 0)}',
                style: const TextStyle(decoration: TextDecoration.underline),
              ),
            ),
          ),
        ),
      if (showDetail(SvtPlanDetail.grail) && svt.lvMax > 0 && grailLevels != null && grailLevels.isNotEmpty)
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.grailId, width: 33),
          title: S.current.grail_up,
          start: curVal.grail,
          end: targetVal.grail,
          minVal: 0,
          maxVal: Maths.max(grailLevels),
          labelFormatter: (v) => svt.grailedLv(v).toString(),
          trailingLabelFormatter: (a, b) =>
              '${svt.grailedLv(a)}→'
                      '${svt.grailedLv(b!)}'
                  .padLeft(7),
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.grail = _start;
            targetVal.grail = _end;
            updateState();
          },
          detailPageBuilder: (context) => LevelingCostPage(
            title: S.current.grail_up,
            costList: svt.grailUpMaterials,
            curLv: curVal.grail,
            targetLv: targetVal.grail,
            levelFormatter: (v) => svt.grailedLv(v).toString(),
          ),
        ),
      if (showDetail(SvtPlanDetail.noblePhantasm))
        buildPlanRow(
          inputMode: inputMode,
          leading: db.getIconImage(Atlas.assetItem(Items.npRankUpIconId), width: 33),
          title: S.current.noble_phantasm_level,
          start: curVal.npLv,
          end: targetVal.npLv,
          minVal: 0,
          maxVal: 5,
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.npLv = _start;
            targetVal.npLv = _end;
            updateState();
          },
          detailPageBuilder: (context) => const SimpleConfirmDialog(title: Text('Not Used yet')),
        ),
      SwitchListTile.adaptive(
        dense: true,
        value: status.grandSvt,
        secondary: db.getIconImage(
          SvtClassX.clsIcon(db.gameData.grandGraphDetails[svt.classId]?.grandClassId ?? svt.classId, 5),
          width: 28,
        ),
        contentPadding: EdgeInsetsDirectional.only(start: 16),
        onChanged: (v) async {
          if (v) {
            final prevGrandSvts = db.gameData.servantsWithDup.values
                .where(
                  (e) =>
                      e.status.favorite &&
                      e.status.grandSvt &&
                      e.collectionNo != svt.collectionNo &&
                      e.classId == svt.classId,
                )
                .toList();
            if (prevGrandSvts.isNotEmpty) {
              final confirm = await SimpleConfirmDialog(
                title: Text(S.current.grand_servant),
                content: Text.rich(
                  TextSpan(
                    children: [
                      for (final psvt in prevGrandSvts) ...[
                        CenterWidgetSpan(child: psvt.iconBuilder(context: context, width: 24)),
                        TextSpan(text: psvt.lName.l),
                      ],
                      TextSpan(text: ' → '),
                      CenterWidgetSpan(child: svt.iconBuilder(context: context, width: 24)),
                      TextSpan(text: svt.lName.l),
                    ],
                  ),
                ),
              ).showDialog(context);
              if (confirm != true) return;
              for (final psvt in prevGrandSvts) {
                psvt.status.grandSvt = false;
              }
            }
            status.favorite = true;
          }
          status.grandSvt = v;
          db.notifyUserdata();
          if (mounted) setState(() {});
        },
        title: Text(S.current.grand_servant),
      ),
    ];
    if (extraParts1.isNotEmpty) {
      children.add(TileGroup(header: S.current.general_others, children: extraParts1));
    }
    if (showDetail(SvtPlanDetail.bondLimit) && svt.bondGrowth.isNotEmpty) {
      children.add(_buildBondEditor(targetVal));
    }

    // Extra part2: fou-kun
    final extraParts2 = <Widget>[
      if (showDetail(SvtPlanDetail.fou5)) ...[
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.hpFou5b, width: 33),
          title: '${kStarChar}5 HP ${S.current.foukun}',
          start: curVal.fouHp5,
          end: targetVal.fouHp5,
          minVal: 0,
          maxVal: 10,
          labelFormatter: (v) => (v * 100).toString(),
          trailingLabelFormatter: (a, b) => '${curVal.fouHp5 * 100}→${targetVal.fouHp5 * 100}',
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.fouHp5 = _start;
            targetVal.fouHp5 = _end;
            updateState();
          },
          detailPageBuilder: null,
        ),
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.atkFou5b, width: 33),
          title: '${kStarChar}5 ATK ${S.current.foukun}',
          start: curVal.fouAtk5,
          end: targetVal.fouAtk5,
          minVal: 0,
          maxVal: 10,
          labelFormatter: (v) => (v * 100).toString(),
          trailingLabelFormatter: (a, b) => '${curVal.fouAtk5 * 100}→${targetVal.fouAtk5 * 100}',
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.fouAtk5 = _start;
            targetVal.fouAtk5 = _end;
            updateState();
          },
          detailPageBuilder: null,
        ),
      ],
      if (showDetail(SvtPlanDetail.fou4)) ...[
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.hpFou4, width: 33),
          title: '${kStarChar}4 HP ${S.current.foukun}',
          start: curVal.fouHp4,
          end: targetVal.fouHp4,
          minVal: 0,
          maxVal: 50,
          labelFormatter: (v) => (v * 20).toString(),
          trailingLabelFormatter: (a, b) => '${curVal.fouHp4 * 20}→${targetVal.fouHp4 * 20}',
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.fouHp4 = _start;
            targetVal.fouHp4 = _end;
            updateState();
          },
          detailPageBuilder: null,
        ),
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.atkFou4, width: 33),
          title: '${kStarChar}4 ATK ${S.current.foukun}',
          start: curVal.fouAtk4,
          end: targetVal.fouAtk4,
          minVal: 0,
          maxVal: 50,
          labelFormatter: (v) => (v * 20).toString(),
          trailingLabelFormatter: (a, b) => '${curVal.fouAtk4 * 20}→${targetVal.fouAtk4 * 20}',
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.fouAtk4 = _start;
            targetVal.fouAtk4 = _end;
            updateState();
          },
          detailPageBuilder: null,
        ),
      ],
      if (showDetail(SvtPlanDetail.fou3)) ...[
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.hpFou3, width: 33),
          title: '${kStarChar}3 HP ${S.current.foukun}',
          start: curVal.fouHp3,
          end: targetVal.fouHp3,
          minVal: 0,
          maxVal: 20,
          labelFormatter: (v) => (v * 50).toString(),
          trailingLabelFormatter: (a, b) => '${curVal.fouHp3 * 50}→${targetVal.fouHp3 * 50}',
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.fouHp3 = _start;
            targetVal.fouHp3 = _end;
            updateState();
          },
          detailPageBuilder: null,
        ),
        buildPlanRow(
          inputMode: inputMode,
          leading: Item.iconBuilder(context: context, item: null, itemId: Items.atkFou3, width: 33),
          title: '${kStarChar}3 ATK ${S.current.foukun}',
          start: curVal.fouAtk3,
          end: targetVal.fouAtk3,
          minVal: 0,
          maxVal: 20,
          labelFormatter: (v) => (v * 50).toString(),
          trailingLabelFormatter: (a, b) => '${curVal.fouAtk3 * 50}→${targetVal.fouAtk3 * 50}',
          onValueChanged: (_start, _end) {
            status.cur.favorite = true;
            curVal.fouAtk3 = _start;
            targetVal.fouAtk3 = _end;
            updateState();
          },
          detailPageBuilder: null,
        ),
      ],
    ];
    if (extraParts2.isNotEmpty) {
      children.add(TileGroup(header: S.current.event_item_extra, children: extraParts2));
    }
    if (showDetail(SvtPlanDetail.commandCode)) {
      children.add(_buildCmdCodePlanner());
    }

    if (svt.collectionNo > 0) {
      children.add(
        TileGroup(
          header: kLaplaceName,
          children: [
            CheckboxListTile(
              dense: true,
              title: Text(S.current.pin_to_top),
              value: db.settings.gameplay.pinnedSvtIds.contains(svt.id),
              onChanged: (v) {
                setState(() {
                  db.settings.gameplay.pinnedSvtIds.toggle(svt.id);
                });
              },
            ),
          ],
        ),
      );
    }

    return Column(
      children: <Widget>[
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsetsDirectional.only(bottom: 16),
            itemCount: children.length,
            itemBuilder: (context, index) => children[index],
          ),
        ),
        buildButtonBar(targetVal),
      ],
    );
  }

  BondPlanValues _bondValues(SvtPlan target) {
    final current = status;
    return (
      level: current.bond,
      currentLimit: current.cur.bondLimit,
      targetLimit: target.bondLimit,
      value: current.bondValue,
    );
  }

  Widget _buildBondEditor(SvtPlan target) {
    final current = status;
    final maxLevel = min(kBondLvMax, svt.bondGrowth.length);
    final next = current.bondNext(svt);
    final progress = svt.getCurLvBondData(current.bond, current.bondValue);
    final editValue = !enhanceMode && maxLevel > 0 ? () => _editBondValue(maxLevel) : null;
    final theme = Theme.of(context);

    Widget dropdown(BondPlanField field, int value, int minLevel) {
      final editable =
          (!enhanceMode || (field == BondPlanField.targetLimit && !svt.isDupSvt)) && maxLevel >= max(minLevel, 1);
      return Semantics(
        label: field.label,
        child: DropdownButton<int>(
          value: value,
          items: [
            for (int level = minLevel; level <= maxLevel; level++)
              DropdownMenuItem(
                value: level,
                child: Text('$level', textScaler: const TextScaler.linear(0.9)),
              ),
            if (value > maxLevel) DropdownMenuItem(value: value, enabled: false, child: Text('$value')),
          ],
          onChanged: editable
              ? (level) {
                  if (level != null && level != value) _editBond(field, level);
                }
              : null,
        ),
      );
    }

    return TileGroup(
      header: S.current.bond,
      children: [
        CustomTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 16),
          leading: db.getIconImage(
            'https://static.atlasacademy.io/JP/Terminal/Info/CommonUIAtlas/img_bond_category.png',
            width: 33,
          ),
          title: AutoSizeText(BondPlanField.level.label, maxLines: 1),
          trailing: dropdown(.level, current.bond, 0),
        ),
        CustomTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 16),
          title: AutoSizeText(S.current.bond_limit, maxLines: 1),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              dropdown(.currentLimit, current.cur.bondLimit, kBondLvDefaultMax),
              const Text('   →   '),
              dropdown(.targetLimit, target.bondLimit, enhanceMode ? current.cur.bondLimit : kBondLvDefaultMax),
            ],
          ),
          trailingIcon: IconButton(
            icon: Icon(Icons.info_outline, color: theme.colorScheme.primary),
            tooltip: svt.isDupSvt ? S.current.bond_lanterns : null,
            onPressed: () {
              if (svt.isDupSvt) {
                SimpleConfirmDialog(
                  title: Text(S.current.bond_lanterns),
                  content: Text(S.current.duplicated_servant_primary_plan_hint),
                  showCancel: false,
                ).showDialog(context);
                return;
              }
              LevelingCostPage(
                title: S.current.bond_limit,
                curLv: current.cur.bondLimit,
                targetLv: target.bondLimit,
                costList: {
                  for (int level = kBondLvDefaultMax; level < kBondLvMax; level++)
                    level: LvlUpMaterial(
                      items: [
                        ItemAmount(
                          amount: 1,
                          item: level < kNormalLanternBondLvMax ? Items.lantern : Items.greatLantern,
                        ),
                      ],
                      qp: QpCost.bondLimit(level, level + 1),
                    ),
                },
              ).showDialog(context);
            },
          ),
        ),
        CustomTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 16),
          title: Text(S.current.info_bond_points),
          onTap: editValue,
          trailing: TextButton(
            onPressed: editValue,
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
            child: Text(current.bondValue.formatSep(), style: const TextStyle(decoration: TextDecoration.underline)),
          ),
          trailingIcon: IconButton(
            icon: Icon(Icons.info_outline, color: theme.colorScheme.primary),
            tooltip: S.current.info_bond_points,
            onPressed: () => _showBondValueInfo(current.bond, maxLevel),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: LevelProgressBar(
                  elapsed: progress.elapsed,
                  total: progress.total,
                  atLimit: current.isReachBondLimit,
                ),
              ),
              Text(
                'NEXT ${next == null || next == 0 ? '-' : next.formatSep()}',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editBondValue(int maxLevel) async {
    final current = status;
    final maxValue = svt.bondValueAtLevel(maxLevel)!;
    final level = current.bond;
    final helperText = [
      if (svt.bondValueAtLevel(level) case final int value) 'Lv.$level ${value.formatSep()}',
      if (level < maxLevel)
        if (svt.bondValueAtLevel(level + 1) case final int value) 'Lv.${level + 1} ${value.formatSep()}',
    ].join('\n');
    final input = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => Theme(
        data: Theme.of(context)
            .copyWith(inputDecorationTheme: Theme.of(context).inputDecorationTheme.copyWith(helperMaxLines: 4)),
        child: InputCancelOkDialog.number(
          title: BondPlanField.value.label,
          initValue: current.bondValue,
          helperText: helperText.isEmpty ? null : helperText,
          validate: (value) => 0 <= value && value <= maxValue,
        ),
      ),
    );
    if (input == null || !mounted || !identical(current, status)) return;
    final edited = int.parse(input);
    if (edited != current.bondValue) await _editBond(.value, edited);
  }

  void _showBondValueInfo(int currentLevel, int maxLevel) {
    final theme = Theme.of(context);
    Widget cell(String text, {bool highlighted = false, bool numeric = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Text(
        text,
        textAlign: numeric ? TextAlign.end : TextAlign.start,
        style: highlighted ? const TextStyle(fontWeight: FontWeight.bold) : null,
      ),
    );

    SimpleConfirmDialog(
      title: Text(S.current.info_bond_points),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Table(
          columnWidths: const {0: FlexColumnWidth(1), 1: FlexColumnWidth(2), 2: FlexColumnWidth(2)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                cell('Lv.'),
                cell(S.current.info_bond_points_single, numeric: true),
                cell(S.current.info_bond_points_sum, numeric: true),
              ],
            ),
            for (int level = 0; level <= maxLevel; level++)
              TableRow(
                decoration: level == currentLevel ? BoxDecoration(color: theme.colorScheme.secondaryContainer) : null,
                children: [
                  cell('$level', highlighted: level == currentLevel),
                  cell(
                    (svt.bondValueAtLevel(level)! - (svt.bondValueAtLevel(level - 1) ?? 0)).formatSep(),
                    highlighted: level == currentLevel,
                    numeric: true,
                  ),
                  cell(svt.bondValueAtLevel(level)!.formatSep(), highlighted: level == currentLevel, numeric: true),
                ],
              ),
          ],
        ),
      ),
      showCancel: false,
    ).showDialog(context);
  }

  Future<void> _editBond(BondPlanField field, int edited) async {
    if (enhanceMode) {
      if (field != BondPlanField.targetLimit) return;
      setState(() => enhancePlan.bondLimit = edited);
      return;
    }

    final current = status;
    final target = plan;
    final before = _bondValues(target);
    final proposal = BondPlan.proposeEdit(svt, before, field, edited);
    if (proposal.needsConfirmation) {
      final confirmed = await _confirmBondChanges(before, proposal.values, field);
      if (!confirmed ||
          !mounted ||
          enhanceMode ||
          !identical(status, current) ||
          !identical(plan, target) ||
          _bondValues(target) != before) {
        return;
      }
    }

    // Edits apply to this copy. To share bond across copies, update the other statuses here.
    final after = proposal.values;
    if (field != BondPlanField.targetLimit || before.currentLimit != after.currentLimit) current.favorite = true;
    current
      ..bond = after.level
      ..bondValue = after.value;
    current.cur.bondLimit = after.currentLimit;
    target.bondLimit = after.targetLimit;
    updateState();
  }

  Future<bool> _confirmBondChanges(BondPlanValues before, BondPlanValues after, BondPlanField field) async {
    final color = Theme.of(context).colorScheme;
    final legalLimits = (
      min: SvtStatus.bondLimitForLevel(after.level, kBondLvDefaultMax),
      max: SvtStatus.bondLimitForLevel(after.level, kBondLvMax),
    );
    final limitRange = svt.bondValueRangeForLimit(after.currentLimit);
    final minPoints = svt.bondValueAtLevel(after.level);
    final nextLevelPoints = svt.bondValueAtLevel(after.level + 1);
    final maxLevelPoints = nextLevelPoints == null
        ? (after.level == kBondLvMax ? minPoints : null)
        : nextLevelPoints - 1;
    final levelPoints = minPoints == null || maxLevelPoints == null
        ? null
        : (min: minPoints, max: min(maxLevelPoints, limitRange?.max ?? maxLevelPoints));
    final changedLimit = field == BondPlanField.currentLimit || field == BondPlanField.targetLimit;
    final levelRange = (
      min: after.currentLimit == kBondLvDefaultMax ? 0 : after.currentLimit - 1,
      max: after.currentLimit,
    );

    Widget change(BondPlanField label, int old, int value, [({int min, int max})? range]) {
      final display = old == value ? value.formatSep() : '${old.formatSep()} → ${value.formatSep()}';
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.label),
            Text(display),
            if (range != null)
              Text(
                '［${range.min.formatSep()} – ${range.max.formatSep()}］',
                style: TextStyle(color: color.onSurfaceVariant),
              ),
          ],
        ),
      );
    }

    final confirmed = await SimpleConfirmDialog(
      title: Text('${S.current.edit} ${S.current.bond}?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          change(.level, before.level, after.level, changedLimit ? levelRange : null),
          change(.currentLimit, before.currentLimit, after.currentLimit, changedLimit ? null : legalLimits),
          if (before.targetLimit != after.targetLimit) change(.targetLimit, before.targetLimit, after.targetLimit),
          change(.value, before.value, after.value, changedLimit ? limitRange : levelPoints),
        ],
      ),
    ).showDialog(context);
    return confirmed == true;
  }

  Widget buildPlanRow({
    Widget? leading,
    String? title,
    Widget? titleWidget,
    String? subtitle,
    required int start,
    int? end,
    required int minVal,
    required int maxVal,
    int? divisions,
    String Function(int v)? labelFormatter,
    String Function(int a, int? b)? trailingLabelFormatter,
    required void Function(int start, int end) onValueChanged,
    SvtPlanInputMode? inputMode = .dropdown, // null: hidden input
    WidgetBuilder? detailPageBuilder,
    String? separator,
  }) {
    assert(minVal <= start && start <= maxVal);
    start = start.clamp(minVal, maxVal);
    if (end != null) {
      assert(start <= end && end <= maxVal);
      end = end.clamp(start, maxVal);
    }
    labelFormatter ??= (v) => v.toString();
    trailingLabelFormatter ??= (a, b) {
      String s = labelFormatter!(a).padLeft(2);
      if (b != null) s += '${separator ?? "→"}${labelFormatter(b).padRight(2)}';
      return s;
    };
    if (title != null) {
      titleWidget ??= AutoSizeText(title, maxLines: 1);
    }

    Widget trailingIcon;
    if (detailPageBuilder != null) {
      trailingIcon = IconButton(
        icon: Icon(Icons.info_outline, color: Theme.of(context).colorScheme.primary),
        onPressed: () => showDialog(context: context, builder: detailPageBuilder, useRootNavigator: false),
      );
    } else {
      trailingIcon = const SizedBox(width: 16);
    }
    if (inputMode == .slider) {
      Widget slider;
      if (end == null) {
        slider = Slider(
          min: minVal.toDouble(),
          max: maxVal.toDouble(),
          divisions: divisions ?? (maxVal - minVal).round(),
          value: start.toDouble(),
          label: labelFormatter(start),
          onChanged: enhanceMode
              ? null
              : (v) {
                  onValueChanged(v.round(), -1);
                },
        );
      } else {
        slider = RangeSlider(
          min: minVal.toDouble(),
          max: maxVal.toDouble(),
          divisions: divisions ?? (maxVal - minVal).round(),
          values: RangeValues(start.toDouble(), end.toDouble()),
          labels: RangeLabels(labelFormatter(start), labelFormatter(end)),
          onChanged: (v) {
            // enhance mode: don't modify start
            if (v.start.round() != start || v.end.round() != end) {
              onValueChanged(enhanceMode ? start : v.start.round(), v.end.round());
            }
          },
        );
      }
      return CustomTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 16),
        titlePadding: EdgeInsets.zero,
        leading: leading,
        title: titleWidget == null
            ? null
            : Padding(padding: const EdgeInsetsDirectional.only(start: 6, top: 4), child: titleWidget),
        subtitle: SliderTheme(
          data: SliderThemeData(
            trackHeight: 2,
            valueIndicatorShape: const PaddleSliderValueIndicatorShape(),
            rangeValueIndicatorShape: const PaddleRangeSliderValueIndicatorShape(),
            rangeTickMarkShape: const RoundRangeSliderTickMarkShape(tickMarkRadius: 1.2),
            tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 1.2),
            activeTickMarkColor: Colors.grey[200],
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            rangeThumbShape: const RoundRangeSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: SizedBox(height: 23, child: slider),
        ),
        trailing: Text(trailingLabelFormatter(start, end), style: kMonoStyle),
        trailingIcon: trailingIcon,
      );
    } else if (inputMode == .dropdown) {
      Widget selector;
      if (end == null) {
        selector = DropdownButton<int>(
          value: start,
          items: List.generate(
            maxVal - minVal + 1,
            (index) => DropdownMenuItem(
              value: minVal + index,
              child: Text(labelFormatter!(minVal + index), textScaler: const TextScaler.linear(0.9)),
            ),
          ),
          // disable at enhance mode
          onChanged: enhanceMode
              ? null
              : (v) {
                  if (v != null) onValueChanged(v, -1);
                },
        );
      } else {
        final items = List.generate(
          (maxVal - minVal) ~/ (divisions ?? 1) + 1,
          (index) => minVal + index * (divisions ?? 1),
        );
        selector = RangeSelector<int>(
          start: start,
          end: end,
          startEnabled: !enhanceMode,
          startItems: items,
          endItems: items,
          itemBuilder: (context, v) => Text(labelFormatter!(v), textScaler: const TextScaler.linear(0.9)),
          onChanged: (_start, _end) {
            onValueChanged(enhanceMode ? start : _start, _end);
          },
          separator: separator == null ? null : Text('   $separator   '),
        );
      }
      return CustomTile(
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 0, 0),
        // titlePadding: .zero,
        leading: leading,
        title: titleWidget,
        subtitle: subtitle == null ? null : AutoSizeText(subtitle, maxLines: 1, minFontSize: 10),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[selector, trailingIcon]),
      );
    } else {
      return CustomTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 16),
        // titlePadding: .zero,
        leading: leading,
        title: titleWidget,
        subtitle: subtitle == null ? null : AutoSizeText(subtitle, maxLines: 1, minFontSize: 10),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[trailingIcon]),
      );
    }
  }

  Widget _buildCmdCodePlanner() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SHeader('${S.current.command_code}/${S.current.beast_footprint}'),
        Material(
          color: Theme.of(context).cardColor,
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: const {
              0: FixedColumnWidth(56),
              1: FixedColumnWidth(28),
              2: FixedColumnWidth(36),
              // 3: cc skill
              4: FixedColumnWidth(32),
            },
            border: TableBorder.all(color: const Color.fromRGBO(162, 169, 177, 1), width: 0.25),
            children: List.generate(svt.cards.length, (index) {
              final code = db.gameData.commandCodes[status.getCmdCode(index)];
              final footprint = status.cmdCardStrengthen?.getOrNull(index) ?? 0;
              Widget footWidget = GameCardMixin.cardIconBuilder(
                context: context,
                icon: Atlas.assetItem(ItemIconId.beastFootprint),
                aspectRatio: 1,
                width: 32,
                padding: const EdgeInsets.all(2),
                text: footprint > 0 ? (footprint * 20).toString() : null,
              );
              if (footprint <= 0) {
                footWidget = Opacity(opacity: 0.6, child: footWidget);
              }
              footWidget = InkWell(
                onTap: () {
                  SingleCupertinoPicker(
                    title: Text(S.current.beast_footprint),
                    initialItem: footprint,
                    builder: (context) => List.generate(26, (i) => Text((i * 20).toString())),
                    itemExtent: 36,
                    onSelected: (v) {
                      status.setCmdCard(index, v);
                      db.notifyUserdata();
                      if (mounted) setState(() {});
                    },
                  ).showDialog(context);
                },
                child: footWidget,
              );
              return TableRow(
                children: [
                  Center(child: CommandCardWidget(card: svt.cards[index], width: 48)),
                  Center(child: footWidget),
                  InkWell(
                    onTap: () {
                      router.pushBuilder(
                        builder: (context) => CmdCodeListPage(
                          onSelected: (selectedCode) {
                            status.setCmdCode(index, selectedCode.collectionNo);
                            db.notifyUserdata();
                            if (mounted) setState(() {});
                          },
                        ),
                        detail: false,
                      );
                    },
                    child: db.getIconImage(
                      code?.icon ?? Atlas.common.emptySkillIcon,
                      height: 36,
                      aspectRatio: 1,
                      padding: const EdgeInsets.all(4),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: GestureDetector(
                      onTap: code?.routeTo,
                      child: Text(
                        code?.skills.getOrNull(0)?.lDetail ?? '',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      setState(() {
                        status.setCmdCode(index, null);
                        db.notifyUserdata();
                      });
                    },
                    icon: const Icon(Icons.remove_circle_outline, size: 18),
                    tooltip: S.current.remove,
                  ),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }

  static bool useActiveSkill = true;

  Widget buildButtonBar(SvtPlan targetPlan) {
    final curVal = status.cur;
    List<Widget> buttons = [];
    // 强化 or 取消
    if (enhanceMode) {
      buttons.add(
        TextButton(
          onPressed: () {
            setState(() {
              enhanceMode = !enhanceMode;
            });
          },
          child: Text(S.current.cancel),
        ),
      );
    } else {
      buttons.add(
        TextButton(
          onPressed: () {
            final Map<int, int> items = Item.sortMapByPriority(db.itemCenter.calcOneSvt(svt, status.cur, plan).all);
            _showItemsDialog(title: S.current.demands, items: items, showCancel: false, showSubOwned: true);
          },
          child: Text(S.current.demands),
        ),
      );
      buttons.add(
        FilledButton(
          onPressed: () {
            setState(() {
              // reset enhance plan every time enter the enhance mode
              enhancePlan = SvtPlan.fromJson(curVal.toJson());
              enhanceMode = !enhanceMode;
            });
          },
          child: Text(S.current.enhance),
        ),
      );
    }

    // 确定
    if (enhanceMode) {
      buttons.add(FilledButton(onPressed: _onEnhance, child: Text(S.current.ok)));
    }
    buttons.addAll([
      const SizedBox(height: 28, child: VerticalDivider(width: 8, thickness: 1)),
      FilterOption(
        selected: false,
        value: null,
        child: Text(useActiveSkill ? '${S.current.active_skill_short}:' : '${S.current.append_skill_short}:'),
        onChanged: (v) {
          setState(() {
            useActiveSkill = !useActiveSkill;
          });
        },
      ),
      SizedBox(width: 8),
    ]);

    // Lv.x or ≠
    final _rightPlan = enhanceMode ? targetPlan : plan;
    final skillsLeft = curVal.getSkills(useActiveSkill);
    buttons.add(
      DropdownButton<int>(
        value: skillsLeft.toSet().length == 1 ? skillsLeft.first : null,
        items: [
          const DropdownMenuItem(value: -1, child: Text('x+1')),
          for (int index = useActiveSkill ? 1 : 0; index <= 10; index++)
            DropdownMenuItem(value: index, child: Text('Lv.$index')),
        ],
        hint: const Text('Lv.≠'),
        onChanged: enhanceMode
            ? null
            : (v) {
                if (v == -1) {
                  for (int i = 0; i < skillsLeft.length; i++) {
                    skillsLeft[i] += 1;
                  }
                } else if (v != null) {
                  skillsLeft.fillRange(0, skillsLeft.length, v);
                }
                curVal.favorite = true;
                curVal.validate(null, svt);
                _rightPlan.validate(curVal, svt);
                updateState();
              },
      ),
    );
    buttons.add(const Text(' → '));

    final skillsRight = _rightPlan.getSkills(useActiveSkill);
    buttons.add(
      DropdownButton<int>(
        value: skillsRight.toSet().length == 1 ? skillsRight.first : null,
        items: [
          const DropdownMenuItem(value: -1, child: Text('x+1')),
          for (int index = useActiveSkill ? 1 : 0; index <= 10; index++)
            DropdownMenuItem(value: index, child: Text('Lv.$index')),
        ],
        hint: const Text('Lv.≠'),
        onChanged: (v) {
          if (v == -1) {
            for (int i = 0; i < skillsRight.length; i++) {
              skillsRight[i] += 1;
            }
          } else if (v != null) {
            skillsRight.fillRange(0, skillsRight.length, v);
          }
          curVal.favorite = true;
          _rightPlan.validate(curVal, svt);
          updateState();
        },
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: Divider.createBorderSide(context, width: 0.5))),
      child: SafeArea(
        child: Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: OverflowBar(children: buttons),
          ),
        ),
      ),
    );
  }

  void updateState() {
    EasyDebounce.debounce('svt_plan_changed', const Duration(milliseconds: 500), () {
      svt.updateStat();
    });
    if (mounted) setState(() {});
  }

  void _onEnhance() {
    final user = db.curUser;
    final current = status;
    final target = plan;
    final before = _bondValues(target);
    final draft = SvtPlan.fromJson(enhancePlan.toJson())..favorite = true;
    final curPlan = current.cur.favorite ? current.cur : (SvtPlan.fromJson(current.cur.toJson())..favorite = true);
    final Map<int, int> enhanceItems = Item.sortMapByPriority(db.itemCenter.calcOneSvt(svt, curPlan, draft).all);

    _showItemsDialog(
      title: S.current.enhance_warning,
      items: enhanceItems,
      showCancel: true,
      showSubOwned: true,
      onConfirm: () async {
        bool isCurrent() =>
            mounted &&
            enhanceMode &&
            identical(db.curUser, user) &&
            identical(status, current) &&
            identical(plan, target) &&
            _bondValues(target) == before;
        if (!isCurrent()) return;

        final bondUpgrade = BondPlan.proposeEnhancement(svt, before, draft.bondLimit);
        if (bondUpgrade != null) {
          if (!await _confirmBondChanges(before, bondUpgrade, .currentLimit) || !isCurrent()) return;
        }

        Maths.sumDict([user.items, Maths.multiplyDict(enhanceItems, -1)], inPlace: true);
        final after = bondUpgrade ?? before;
        current
          ..cur = draft
          ..bond = after.level
          ..bondValue = after.value;
        target.bondLimit = after.targetLimit;
        enhanceMode = false;
        updateState();
      },
    );
  }

  void _showItemsDialog({
    required String title,
    required Map<int, int> items,
    required bool showCancel,
    VoidCallback? onConfirm,
    bool showSubOwned = false,
  }) {
    showDialog(
      context: context,
      useRootNavigator: false,
      builder: (context) => ValueStatefulBuilder<bool>(
        initValue: false,
        builder: (context, value) {
          Map<int, int> shownItems = Map.of(items);
          if (value.value) {
            for (final itemId in shownItems.keys.toList()) {
              shownItems.addNum(itemId, -max(0, db.curUser.items[itemId] ?? 0));
            }
            shownItems.removeWhere((key, value) => value <= 0);
          }
          return SimpleConfirmDialog(
            title: Text(title),
            showCancel: showCancel,
            onTapOk: onConfirm,
            content: shownItems.isEmpty
                ? const Text('Nothing')
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      children: [
                        for (final entry in shownItems.entries)
                          Item.iconBuilder(
                            context: context,
                            item: db.gameData.items[entry.key],
                            icon: Item.getIcon(entry.key),
                            text: entry.value.format(),
                            width: 48,
                            onTap: () {
                              router.pushPage(ItemDetailPage(itemId: entry.key));
                            },
                          ),
                      ],
                    ),
                  ),
            actions: [
              if (showSubOwned)
                TextButton(
                  onPressed: () {
                    value.value = !value.value;
                  },
                  child: Text(
                    S.current.item_stat_sub_owned,
                    style: TextStyle(color: value.value ? Theme.of(context).disabledColor : null),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

abstract final class BondPlan {
  static ({BondPlanValues values, bool needsConfirmation}) proposeEdit(
    Servant svt,
    BondPlanValues current,
    BondPlanField field,
    int edited,
  ) {
    var (:level, :currentLimit, :targetLimit, :value) = current;
    bool needsConfirmation;
    switch (field) {
      case .level:
        level = edited;
        if (svt.bondLevelForValue(value) != level) value = svt.bondValueAtLevel(level)!;
        currentLimit = _limitForPoints(svt, level, value, currentLimit);
        needsConfirmation = value != current.value || currentLimit != current.currentLimit;
      case .value:
        value = edited;
        level = svt.bondLevelForValue(value);
        currentLimit = _limitForPoints(svt, level, value, currentLimit);
        final reachedNext = level == current.level + 1 && value == svt.bondValueAtLevel(level);
        needsConfirmation = currentLimit != current.currentLimit || (level != current.level && !reachedNext);
      case .currentLimit:
      case .targetLimit:
        if (field == BondPlanField.targetLimit) targetLimit = edited;
        currentLimit = field == BondPlanField.currentLimit ? edited : min(currentLimit, targetLimit);
        if (currentLimit != current.currentLimit) {
          final range = svt.bondValueRangeForLimit(currentLimit)!;
          value = value.clamp(range.min, range.max);
          level = svt.bondLevelForValue(value);
        }
        needsConfirmation =
            field == BondPlanField.targetLimit && currentLimit != current.currentLimit ||
            level != current.level ||
            value != current.value;
    }
    return (
      values: (level: level, currentLimit: currentLimit, targetLimit: max(currentLimit, targetLimit), value: value),
      needsConfirmation: needsConfirmation,
    );
  }

  static BondPlanValues? proposeEnhancement(Servant svt, BondPlanValues current, int limit) {
    if (limit <= current.currentLimit) return null;
    final level = limit - 1;
    return (
      level: level,
      currentLimit: limit,
      targetLimit: max(current.targetLimit, limit),
      value: svt.bondValueAtLevel(level)!,
    );
  }

  static int _limitForPoints(Servant svt, int level, int value, int currentLimit) {
    final range = svt.bondValueRangeForLimit(currentLimit);
    final validLimit = range == null
        ? SvtStatus.bondLimitForLevel(level, currentLimit) == currentLimit
        : range.min <= value && value <= range.max;
    if (validLimit) return currentLimit;

    final lowestLimit = SvtStatus.bondLimitForLevel(level, kBondLvDefaultMax);
    final upper = svt.bondValueAtLevel(lowestLimit);
    return upper != null && value > upper ? lowestLimit + 1 : lowestLimit;
  }
}
