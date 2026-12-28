import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import 'svt_selector.dart';

class TeamSetupCard extends StatefulWidget {
  final BattleTeamSetup formation;
  final QuestPhase? quest;
  final Region? playerRegion;
  final User? user;
  final bool enableEdit;
  final bool showEmptyBackup;
  final VoidCallback? onChanged;
  final PreferPlayerSvtDataSource? playerSvtSource;
  final String? Function(PlayerSvtData playerSvtData)? svtInfoBuilder;
  final String? Function(SvtEquipData equip, SvtEquipTarget target)? ceInfoBuilder;

  const TeamSetupCard({
    super.key,
    required this.formation,
    required this.quest,
    this.playerRegion,
    this.user,
    this.enableEdit = true,
    this.showEmptyBackup = true,
    this.onChanged,
    this.playerSvtSource,
    this.svtInfoBuilder,
    this.ceInfoBuilder,
  });

  @override
  State<TeamSetupCard> createState() => _TeamSetupCardState();
}

class _TeamSetupCardState extends State<TeamSetupCard> {
  BattleTeamSetup get formation => widget.formation;

  final hovered = ValueNotifier<String?>(null);

  @override
  Widget build(BuildContext context) {
    final frontlineSvts = formation.getOnFieldSvtDataList(), backupSvts = formation.getBackupSvtDataList();
    return ValueListenableBuilder(
      valueListenable: hovered,
      builder: (context, _, _) => ResponsiveLayout(
        horizontalDivider: kIndentDivider,
        children: [
          partyOrganization(frontlineSvts, S.current.team_starting_member),
          if (widget.showEmptyBackup || backupSvts.any((e) => e.svt != null))
            partyOrganization(backupSvts, S.current.team_backup_member),
        ],
      ),
    );
  }

  Responsive partyOrganization(List<PlayerSvtData> svts, String title) {
    return Responsive(
      small: 6,
      middle: 6,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodySmall),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final svt in svts)
                Expanded(
                  child: ServantSelector(
                    hovered: hovered,
                    playerSvtData: svt,
                    playerRegion: widget.playerRegion,
                    user: widget.user,
                    questPhase: widget.quest,
                    playerSvtSource: widget.playerSvtSource,
                    onChanged: () {
                      if (mounted) setState(() {});
                      widget.onChanged?.call();
                    },
                    onDragSvt: widget.enableEdit ? (svtFrom) => onDrag(svtFrom, svt, false) : null,
                    onDragCE: widget.enableEdit ? (svtFrom) => onDrag(svtFrom, svt, true) : null,
                    enableEdit: widget.enableEdit,
                    svtInfoBuilder: widget.svtInfoBuilder,
                    ceInfoBuilder: widget.ceInfoBuilder,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void onDrag(PlayerSvtData from, PlayerSvtData to, bool isCE) {
    final allSvts = formation.svts.toList();
    final fromIndex = allSvts.indexOf(from), toIndex = allSvts.indexOf(to);
    if (fromIndex < 0 || toIndex < 0 || fromIndex == toIndex) return;
    if (isCE) {
      final tmp = from.equip1.copy();
      from.equip1 = to.equip1.copy();
      to.equip1 = tmp;
    } else {
      allSvts[fromIndex] = to;
      allSvts[toIndex] = from;
      formation.svts.setAll(0, allSvts);
    }

    if (mounted) setState(() {});
    widget.onChanged?.call();
  }
}
