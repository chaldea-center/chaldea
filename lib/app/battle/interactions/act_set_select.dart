import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/widgets/widgets.dart';

import '_dialog.dart';

class FuncActSetSelector extends StatelessWidget {
  final Map<int, String> options;
  final String? title;
  final bool showSkip;
  const FuncActSetSelector({super.key, required this.options, this.title, this.showSkip = true});

  static Map<int, String> buildOptions(Map<int, List<NiceFunction>> actSets) {
    final transl = Transl.miscScope('SelectAddInfo');
    return {
      for (final entry in actSets.entries)
        entry.key: '${transl('Option').l} ${entry.key}: ${entry.value.map((e) => e.lPopupText.l).join(', ')}',
    };
  }

  static String? describeSelection(Map<int, String> options, int? selection) {
    if (selection == null) return null;
    final option = selection == -1 ? S.current.skip : options[selection];
    if (option == null) return null;
    final label = S.current.battle_select_effect;
    return '$label: $option';
  }

  static Future<int?> showOptions(
    BattleData battleData,
    Map<int, String> options, {
    String? title,
    bool showSkip = true,
  }) {
    if (!battleData.mounted) return Future.value();
    return showUserConfirm<int?>(
      context: battleData.context!,
      allowNull: showSkip,
      builder: (context, _) => FuncActSetSelector(options: options, title: title, showSkip: showSkip),
    );
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> children = [];
    final setIds = options.keys.toList();
    for (int index = 0; index < setIds.length; index++) {
      final setId = setIds[index];
      children.add(
        TextButton(
          onPressed: () => Navigator.of(context).pop(setId),
          child: Padding(
            padding: const EdgeInsets.all(4.0),
            child: Text(options[setId]!, style: const TextStyle(fontSize: 18)),
          ),
        ),
      );
    }
    if (showSkip) {
      children.add(
        TextButton(
          onPressed: () => Navigator.of(context).pop(-1),
          child: Padding(
            padding: const EdgeInsets.all(4.0),
            child: Text(S.current.skip, style: const TextStyle(fontSize: 18)),
          ),
        ),
      );
    }
    return SimpleConfirmDialog(
      title: Text(title ?? S.current.battle_select_effect),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
      showOk: false,
      showCancel: false,
    );
  }
}
