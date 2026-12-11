import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../battle/formation/formation_storage.dart';

/// Opens a lightweight dialog to export a bond team to Local Teams
/// (`db.curUser.battleSim.teams`), supporting both direct one-click save
/// and opening [FormationEditor] to overwrite or manage existing local teams.
Future<void> exportBondTeamToLocal({
  required BuildContext context,
  required BattleTeamFormation formation,
  required QuestPhase? quest,
  String? defaultName,
}) async {
  final controller = TextEditingController(text: defaultName ?? '');
  try {
    final action = await router.showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.current.bond_export_local_team),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  labelText: S.current.bond_team_name,
                  hintText: defaultName,
                ),
              ),
              if (quest != null) ...[
                const SizedBox(height: 8),
                Text(
                  quest.lNameWithChapter,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(S.current.cancel)),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, 'manage'),
            child: Text(S.current.bond_export_open_manager),
          ),
          FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: Text(S.current.bond_export_save_direct)),
        ],
      ),
    );
    if (!context.mounted || action == null) return;

    final copy = BattleTeamFormation.fromJson(formation.toJson());
    final trimmed = controller.text.trim();
    if (trimmed.isNotEmpty) copy.name = trimmed;

    final shareData = BattleShareData(
      appBuild: AppInfo.buildNumber,
      quest: quest == null ? null : BattleQuestInfo.quest(quest),
      formation: copy,
    );

    if (action == 'save') {
      db.curUser.battleSim.teams.add(shareData);
      db.notifyUserdata();
      await db.saveUserData();
      EasyLoading.showSuccess(
        '${S.current.saved}: ${copy.name ?? '${S.current.team} ${db.curUser.battleSim.teams.length}'}',
      );
    } else if (action == 'manage') {
      await router.pushPage(FormationEditor(teamToSave: shareData));
    }
  } finally {
    controller.dispose();
  }
}
