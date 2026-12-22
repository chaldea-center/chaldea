import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/descriptors/skill_descriptor.dart';
import 'package:chaldea/app/modules/command_code/cmd_code_list.dart';
import 'package:chaldea/app/modules/craft_essence/craft_list.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

class PlayerSvtDefaultLvEditPage extends StatefulWidget {
  const PlayerSvtDefaultLvEditPage({super.key});

  @override
  State<PlayerSvtDefaultLvEditPage> createState() => _PlayerSvtDefaultLvEditPageState();
}

class _PlayerSvtDefaultLvEditPageState extends State<PlayerSvtDefaultLvEditPage> {
  PlayerSvtDefaultData get defaultLvs => db.settings.battleSim.defaultLvs;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.current.default_lvs)),
      body: ListView(
        children: [
          CheckboxListTile(
            dense: true,
            title: Text('Lv. @${S.current.max_limit_break}'),
            value: defaultLvs.useMaxLv,
            onChanged: (v) {
              setState(() {
                if (v != null) defaultLvs.useMaxLv = v;
              });
            },
          ),
          disable(
            disabled: defaultLvs.useMaxLv,
            child: SliderWithPrefix(
              label: 'Level',
              min: 1,
              max: 120,
              value: defaultLvs.lv,
              onChange: (v) {
                setState(() {
                  defaultLvs.lv = v.round();
                });
              },
            ),
          ),
          SliderWithPrefix(
            label: S.current.ascension_short,
            min: 0,
            max: 4,
            value: defaultLvs.limitCount,
            onChange: (v) {
              setState(() {
                defaultLvs.limitCount = v.round();
              });
            },
          ),
          FouSlider(
            label: 'ATK ${S.current.foukun}',
            value: defaultLvs.atkFou * 10,
            onChange: (v) => setState(() => defaultLvs.atkFou = v ~/ 10),
          ),
          FouSlider(
            label: 'HP ${S.current.foukun}',
            value: defaultLvs.hpFou * 10,
            onChange: (v) => setState(() => defaultLvs.hpFou = v ~/ 10),
          ),
          const Divider(height: 16),
          CheckboxListTile(
            dense: true,
            title: Text('${S.current.np_short} Lv: ${S.current.general_default}'),
            subtitle: Text('0-3$kStarChar+${S.current.event}: Lv.5, 4$kStarChar: Lv.2, 5$kStarChar: Lv.1'),
            value: defaultLvs.useDefaultTdLv,
            onChanged: (v) {
              setState(() {
                if (v != null) defaultLvs.useDefaultTdLv = v;
              });
            },
          ),
          disable(
            disabled: defaultLvs.useDefaultTdLv,
            child: SliderWithPrefix(
              label: '${S.current.np_short} Lv',
              min: 1,
              max: 5,
              value: defaultLvs.tdLv,
              onChange: (v) {
                setState(() {
                  defaultLvs.tdLv = v.round();
                });
              },
            ),
          ),
          const Divider(height: 16),
          SliderWithPrefix(
            label: S.current.active_skill_short,
            min: 1,
            max: 10,
            value: defaultLvs.activeSkillLv,
            onChange: (v) {
              setState(() {
                defaultLvs.activeSkillLv = v.round();
              });
            },
          ),
          const Divider(height: 16),
          for (int index = 0; index < defaultLvs.appendLvs.length; index++)
            SliderWithPrefix(
              label: '${S.current.append_skill_short}${index + 1}',
              min: 0,
              max: 10,
              value: defaultLvs.appendLvs[index],
              onChange: (v) {
                setState(() {
                  defaultLvs.appendLvs[index] = v.round();
                });
              },
            ),
          const Divider(height: 16),
          CheckboxListTile(
            dense: true,
            title: Text('${S.current.craft_essence}: ${S.current.max_limit_break}'),
            value: defaultLvs.ceMaxLimitBreak,
            onChanged: (v) {
              setState(() {
                if (v != null) defaultLvs.ceMaxLimitBreak = v;
              });
            },
          ),
          CheckboxListTile(
            dense: true,
            title: Text('${S.current.craft_essence}: Lv. MAX'),
            value: defaultLvs.ceMaxLv,
            onChanged: (v) {
              setState(() {
                if (v != null) defaultLvs.ceMaxLv = v;
              });
            },
          ),
          const Divider(height: 16),
          _buildEquips(),
          SwitchListTile.adaptive(
            dense: true,
            value: defaultLvs.grandSvt,
            secondary: _grandClassIcon,
            onChanged: (v) {
              setState(() {
                defaultLvs.grandSvt = v;
              });
            },
            title: Text(S.current.grand_servant),
          ),
          _buildClassBoard(),
          _buildCmdCodePlanner(),
          const Divider(height: 16),
          SFooter(S.current.default_lvs_hint),
        ],
      ),
    );
  }

  Widget get _grandClassIcon {
    final grandClassId = db.gameData.grandGraphDetails.values.firstOrNull?.grandClassId;
    if (grandClassId == null) return const SizedBox(width: 24);
    return db.getIconImage(SvtClassX.clsIcon(grandClassId, 5), width: 24);
  }

  Widget _ceTile({
    required SvtEquipTarget equipTarget,
    required int? ceId,
    required ValueChanged<int?> onChanged,
    List<List<int>>? pinnedGroups,
  }) {
    final ce = db.gameData.craftEssencesById[ceId];
    return ListTile(
      dense: true,
      leading: ce?.iconBuilder(context: context, width: 32) ?? const SizedBox(width: 32),
      title: Text(ce?.lName.l ?? 'None'),
      subtitle: Text('[${equipTarget.name}]'),
      trailing: ce == null
          ? Icon(DirectionalIcons.keyboard_arrow_forward(context))
          : IconButton(
              onPressed: () {
                setState(() => onChanged(null));
              },
              icon: const Icon(Icons.remove_circle_outline, size: 18),
              tooltip: S.current.remove,
            ),
      onTap: () async {
        await router.pushPage(
          CraftListPage(
            onSelected: (selected) {
              if (equipTarget == SvtEquipTarget.reward && !selected.canBeGrandSvtRewardEquip) {
                EasyLoading.showError(S.current.invalid_input);
                return;
              }
              onChanged(selected.id);
            },
            filterData: null,
            pinnedGroups: pinnedGroups,
          ),
          detail: true,
        );
        if (mounted) setState(() {});
      },
    );
  }

  Widget _buildEquips() {
    final List<Widget> children = [
      _ceTile(equipTarget: SvtEquipTarget.normal, ceId: defaultLvs.ceId, onChanged: (v) => defaultLvs.ceId = v),
    ];
    if (defaultLvs.grandSvt) {
      final skillId = ConstData.constants.grandFriendshipEquipSkillId;
      final changeSkill = db.gameData.baseSkills[skillId];
      children.addAll([
        const Divider(),
        CheckboxListTile(
          dense: true,
          value: defaultLvs.grandBondEquip,
          onChanged: (v) {
            setState(() {
              defaultLvs.grandBondEquip = v!;
            });
          },
          title: Text('${S.current.bond} ${S.current.craft_essence}'),
          subtitle: Text('[${SvtEquipTarget.bond.name}]'),
          contentPadding: const EdgeInsetsDirectional.only(start: 18, end: 16),
        ),
        SimpleAccordion(
          headerBuilder: (context, _) {
            return CheckboxListTile(
              dense: true,
              value: defaultLvs.grandBondEquipSkillChange,
              onChanged: defaultLvs.grandBondEquip
                  ? (v) {
                      setState(() {
                        defaultLvs.grandBondEquipSkillChange = v!;
                      });
                    }
                  : null,
              title: Text(S.current.bond_equip_change_skill),
              subtitle: Text('${changeSkill?.lName.l ?? skillId}'),
              contentPadding: const EdgeInsetsDirectional.only(start: 18),
              secondary: db.getIconImage(changeSkill?.icon ?? Atlas.common.emptySkillIcon, width: 28),
            );
          },
          contentBuilder: (context) {
            if (changeSkill == null) return Text('Skill $skillId');
            return SkillDescriptor(skill: changeSkill);
          },
        ),
        const Divider(),
        _ceTile(
          equipTarget: SvtEquipTarget.reward,
          ceId: defaultLvs.grandRewardCeId,
          onChanged: (v) => defaultLvs.grandRewardCeId = v,
          pinnedGroups: [
            [
              for (final ce in db.gameData.craftEssences.values)
                if (ce.canBeGrandSvtRewardEquip && ce.rarity == 5) ce.id,
            ],
          ],
        ),
      ]);
    }
    return TileGroup(header: S.current.craft_essence, children: children);
  }

  Widget _buildClassBoard() {
    Widget dropdown(PreferClassBoardDataSource value, ValueChanged<PreferClassBoardDataSource>? onChanged) {
      return DropdownButton<PreferClassBoardDataSource>(
        isDense: true,
        value: value,
        items: PreferClassBoardDataSource.values.map((source) {
          return DropdownMenuItem(
            value: source,
            child: Text(source.shownName, textScaler: const TextScaler.linear(0.9)),
          );
        }).toList(),
        onChanged: onChanged == null
            ? null
            : (v) {
                if (v != null) onChanged(v);
              },
      );
    }

    return TileGroup(
      header: S.current.class_board,
      children: [
        ListTile(
          dense: true,
          title: Text(S.current.class_board),
          trailing: dropdown(defaultLvs.classBoard, (v) => setState(() => defaultLvs.classBoard = v)),
        ),
        ListTile(
          dense: true,
          enabled: defaultLvs.grandSvt,
          title: Text(S.current.grand_board),
          trailing: dropdown(
            defaultLvs.grandBoard,
            defaultLvs.grandSvt ? (v) => setState(() => defaultLvs.grandBoard = v) : null,
          ),
        ),
      ],
    );
  }

  Widget _buildCmdCodePlanner() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SHeader(S.current.command_code),
        Material(
          color: Theme.of(context).cardColor,
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: List.generate(defaultLvs.commandCodeIds.length, (index) {
              final code = db.gameData.commandCodes[defaultLvs.commandCodeIds[index]];
              return TableRow(
                children: [
                  Center(child: Text('${index + 1}')),
                  InkWell(
                    onTap: () {
                      router.pushBuilder(
                        builder: (context) => CmdCodeListPage(
                          onSelected: (selectedCode) {
                            setState(() {
                              defaultLvs.commandCodeIds[index] = selectedCode.collectionNo;
                            });
                          },
                          filterData: db.settings.filters.cmdCodeFilterData,
                        ),
                        detail: false,
                      );
                    },
                    onLongPress: code?.routeTo,
                    child: db.getIconImage(
                      code?.icon ?? Atlas.asset('SkillIcons/skill_999999.png'),
                      height: 60,
                      aspectRatio: 132 / 144,
                      padding: const EdgeInsets.all(4),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      setState(() {
                        defaultLvs.commandCodeIds[index] = null;
                      });
                    },
                    icon: const Icon(Icons.remove_circle_outline, size: 18),
                    tooltip: S.current.remove,
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: SliderWithPrefix(
                      titled: true,
                      label: S.current.card_strengthen,
                      min: 0,
                      max: 500,
                      value: defaultLvs.cardStrengthens[index] * 20,
                      onChange: (v) {
                        setState(() {
                          defaultLvs.cardStrengthens[index] = v.round() ~/ 20;
                        });
                      },
                    ),
                  ),
                ],
              );
            }),
            columnWidths: const {0: FixedColumnWidth(32), 1: FixedColumnWidth(56), 2: FixedColumnWidth(32)},
            border: TableBorder.all(color: const Color.fromRGBO(162, 169, 177, 1), width: 0.25),
          ),
        ),
      ],
    );
  }

  Widget disable({required bool disabled, required Widget child}) {
    if (!disabled) return child;
    return Opacity(opacity: 0.5, child: AbsorbPointer(child: child));
  }
}
