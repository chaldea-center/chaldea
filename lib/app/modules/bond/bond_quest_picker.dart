import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/app/app.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import 'bond_rules.dart';

enum _QuestCategory { all, event, grandOrdeal, mainFree, daily }

/// Resolves a [Quest] to a concrete [QuestPhase], prompting the user if the
/// quest has multiple battle phases. Local data is checked before network.
Future<QuestPhase?> resolveBondQuestPhase(BuildContext context, Quest quest) async {
  final battlePhases = quest.phases.where((p) => !quest.phasesNoBattle.contains(p)).toList();
  final phases = battlePhases.isNotEmpty ? battlePhases : quest.phases;
  if (phases.isEmpty) {
    EasyLoading.showError(S.current.not_found);
    return null;
  }

  int? phase;
  if (phases.length == 1) {
    phase = phases.single;
  } else {
    phase = await router.showDialog<int>(
      builder: (context) => SimpleDialog(
        title: Text('${quest.lDispName} · ${S.current.quest_phase}'),
        children: [
          for (final p in quest.phases)
            Builder(
              builder: (context) {
                final bond =
                    db.gameData.questPhases[quest.id * 100 + p]?.bond ??
                    db.gameData.questPhaseDetails[quest.id * 100 + p]?.bond;
                return ListTile(
                  enabled: !quest.phasesNoBattle.contains(p),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  onTap: () => Navigator.pop(context, p),
                  title: Text('${S.current.quest_phase} $p'),
                  trailing: bond != null && bond > 0
                      ? Text('${S.current.base_bond} ${bond.formatSep()}', style: Theme.of(context).textTheme.bodySmall)
                      : null,
                );
              },
            ),
        ],
      ),
    );
  }
  if (phase == null || !quest.phases.contains(phase)) return null;

  final questPhase =
      db.gameData.getQuestPhase(quest.id, phase) ?? await showEasyLoading(() => AtlasApi.questPhase(quest.id, phase!));
  if (!context.mounted) return null;
  if (questPhase == null) {
    EasyLoading.showError(S.current.not_found);
    return null;
  }
  return questPhase;
}

/// Prompts for a raw Quest ID, resolving locally first with Atlas API fallback.
Future<void> promptBondQuestById({
  required BuildContext context,
  int? initialId,
  required ValueChanged<QuestPhase> onSelected,
}) async {
  await InputCancelOkDialog.number(
    title: '${S.current.quest} ID',
    initValue: initialId,
    validate: (v) => v > 0,
    onSubmit: (v) async {
      final quest = db.gameData.quests[v] ?? await showEasyLoading(() => AtlasApi.quest(v));
      if (!context.mounted) return;
      if (quest == null) {
        EasyLoading.showError(S.current.not_found);
        return;
      }
      final questPhase = await resolveBondQuestPhase(context, quest);
      if (!context.mounted || questPhase == null) return;
      onSelected(questPhase);
    },
  ).showDialog(context);
}

/// Rich quest summary card for the Formation Bond input page.
class BondQuestCard extends StatelessWidget {
  final BattleQuestInfo? info;
  final QuestPhase? quest;
  final int teapotTimes;
  final ValueChanged<QuestPhase> onChanged;
  final VoidCallback onBrowseFromEvents;

  const BondQuestCard({
    super.key,
    required this.info,
    required this.quest,
    required this.teapotTimes,
    required this.onChanged,
    required this.onBrowseFromEvents,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = quest ?? db.gameData.getQuestPhase(info?.id ?? 0, info?.phase);
    final metadata = resolved ?? db.gameData.quests[info?.id];
    final bond = resolved?.bond ?? db.gameData.questPhaseDetails[(info?.id ?? 0) * 100 + (info?.phase ?? 1)]?.bond;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final spotImg = metadata?.spot?.shownImage;
    final isGrand = resolved?.isUseGrandBoard == true || BondGrandRules.forQuest(resolved) != null;
    final idText = resolved == null
        ? (info == null ? '—' : '${info!.id}/${info!.phase}')
        : (resolved.phases.length > 1 ? '${resolved.id}/${resolved.phase}' : '${resolved.id}');
    final parentTitle = metadata?.event?.shownName ?? metadata?.war?.lShortName;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: metadata?.routeTo,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (spotImg != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 10, top: 2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: db.getIconImage(spotImg, width: 44),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(right: 10, top: 2),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(Icons.place_outlined, color: colors.onSurfaceVariant),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          metadata?.lNameWithChapter ?? S.current.battle_no_quest_phase,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (parentTitle != null && parentTitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            parentTitle.setMaxLines(1),
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _InfoBadge(
                              icon: Icons.favorite_outline,
                              label: bond == null
                                  ? '${S.current.base_bond} —'
                                  : teapotTimes > 1
                                  ? '${S.current.base_bond} ${bond.formatSep()} ×$teapotTimes'
                                  : '${S.current.base_bond} ${bond.formatSep()}',
                              backgroundColor: colors.primaryContainer,
                              foregroundColor: colors.onPrimaryContainer,
                            ),
                            if (metadata != null && metadata.recommendLv.isNotEmpty)
                              _InfoBadge(
                                label: 'Lv.${metadata.recommendLv}',
                                backgroundColor: colors.surfaceContainerHighest,
                                foregroundColor: metadata.highlightColor(context) ?? colors.onSurfaceVariant,
                              ),
                            if (isGrand)
                              _InfoBadge(
                                icon: Icons.workspace_premium_outlined,
                                label: S.current.grand_servant,
                                backgroundColor: colors.tertiaryContainer,
                                foregroundColor: colors.onTertiaryContainer,
                              ),
                            _InfoBadge(
                              label: 'ID $idText',
                              backgroundColor: colors.surfaceContainerLow,
                              foregroundColor: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (metadata != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Icon(DirectionalIcons.keyboard_arrow_forward(context), color: colors.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                onPressed: () async {
                  final picked = await router.pushPage<QuestPhase>(
                    BondQuestPickerPage(
                      initialQuestId: resolved?.id ?? info?.id,
                      onBrowseFromEvents: onBrowseFromEvents,
                    ),
                  );
                  if (picked != null) onChanged(picked);
                },
                icon: const Icon(Icons.search, size: 18),
                label: Text(S.current.bond_select_quest),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    promptBondQuestById(context: context, initialId: info?.id ?? resolved?.id, onSelected: onChanged),
                icon: const Icon(Icons.tag, size: 18),
                label: Text(S.current.bond_input_quest_id),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  const _InfoBadge({this.icon, required this.label, required this.backgroundColor, required this.foregroundColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: backgroundColor, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: foregroundColor), const SizedBox(width: 4)],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: foregroundColor, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _IndexedQuest {
  final Quest quest;
  final _QuestCategory category;
  final int baseBond;
  final int sortTime;
  final bool ongoing;
  final bool isGrand;
  final String subtitle;
  final String searchBlob;

  const _IndexedQuest({
    required this.quest,
    required this.category,
    required this.baseBond,
    required this.sortTime,
    required this.ongoing,
    required this.isGrand,
    required this.subtitle,
    required this.searchBlob,
  });
}

/// Full-page searchable, categorized quest picker for Formation Bond.
class BondQuestPickerPage extends StatefulWidget {
  final int? initialQuestId;
  final VoidCallback? onBrowseFromEvents;

  const BondQuestPickerPage({super.key, this.initialQuestId, this.onBrowseFromEvents});

  @override
  State<BondQuestPickerPage> createState() => _BondQuestPickerPageState();
}

class _BondQuestPickerPageState extends State<BondQuestPickerPage> {
  final TextEditingController _searchController = TextEditingController();
  late final List<_IndexedQuest> _allEntries;
  _QuestCategory _category = _QuestCategory.all;
  bool _sortByBond = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _allEntries = _buildIndex();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_IndexedQuest> _buildIndex() {
    final entries = <_IndexedQuest>[];
    final seenIds = <int>{};
    final region = db.curUser.region;

    for (final quest in db.gameData.quests.values) {
      if (quest.phases.isEmpty || !seenIds.add(quest.id)) continue;
      final war = quest.war;
      final event = quest.event ?? war?.eventReal;
      final lastPhase = quest.phases.last;
      final phaseKey = quest.id * 100 + lastPhase;
      final phaseObj = db.gameData.questPhases[phaseKey];
      final detailObj = db.gameData.questPhaseDetails[phaseKey];
      final baseBond = phaseObj?.bond ?? detailObj?.bond ?? 0;

      final isGrandWar =
          war?.isGrandBoardWar == true ||
          (quest.id >= 4000801 && quest.id <= 4000848) ||
          phaseObj?.isUseGrandBoard == true;
      final isOrdeal = quest.warId == WarId.ordealCall || war?.parentWarId == WarId.ordealCall;
      final isDaily = quest.warId == WarId.daily || quest.warId == WarId.chaldeaGate;
      final isMainFree = quest.isMainStoryFree && !isOrdeal && !isGrandWar;
      final isEventFarmable = event != null && (quest.isAnyFree || quest.isRepeatRaid || quest.isLaplaceSharable);

      _QuestCategory? category;
      if (isGrandWar || (isOrdeal && (quest.isAnyFree || quest.isRepeatRaid || baseBond > 0))) {
        category = _QuestCategory.grandOrdeal;
      } else if (isEventFarmable) {
        category = _QuestCategory.event;
      } else if (isDaily && quest.isAnyFree) {
        category = _QuestCategory.daily;
      } else if (isMainFree) {
        category = _QuestCategory.mainFree;
      } else {
        continue;
      }

      final ongoing = event?.isOnGoing(region) == true;
      final sortTime = event?.startedAt ?? quest.openedAt;
      final subtitle = event?.shownName ?? war?.lShortName ?? '';
      final blob = <String?>[
        quest.id.toString(),
        quest.lDispName,
        quest.lName.l,
        quest.lName.jp,
        quest.lName.cn,
        quest.lName.na,
        quest.lSpot.l,
        subtitle,
        quest.recommendLv,
      ].whereType<String>().where((s) => s.isNotEmpty).join(' ').toLowerCase();

      entries.add(
        _IndexedQuest(
          quest: quest,
          category: category,
          baseBond: baseBond,
          sortTime: sortTime,
          ongoing: ongoing,
          isGrand: isGrandWar,
          subtitle: subtitle.setMaxLines(1),
          searchBlob: blob,
        ),
      );
    }
    return entries;
  }

  List<_IndexedQuest> _filtered() {
    final terms = _query.trim().toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final list = _allEntries.where((entry) {
      if (_category != _QuestCategory.all && entry.category != _category) return false;
      for (final term in terms) {
        if (!entry.searchBlob.contains(term)) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      if (_sortByBond) {
        final bondCmp = b.baseBond.compareTo(a.baseBond);
        if (bondCmp != 0) return bondCmp;
      } else {
        if (a.ongoing != b.ongoing) return a.ongoing ? -1 : 1;
        final timeCmp = b.sortTime.compareTo(a.sortTime);
        if (timeCmp != 0) return timeCmp;
      }
      final prioCmp = b.quest.priority.compareTo(a.quest.priority);
      if (prioCmp != 0) return prioCmp;
      return b.quest.id.compareTo(a.quest.id);
    });
    return list;
  }

  Future<void> _selectQuest(Quest quest) async {
    final phase = await resolveBondQuestPhase(context, quest);
    if (!mounted || phase == null) return;
    Navigator.pop(context, phase);
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(S.current.bond_select_quest),
        actions: [
          IconButton(
            tooltip: _sortByBond ? S.current.bond_sort_by_recent : S.current.bond_sort_by_bond,
            icon: Icon(_sortByBond ? Icons.favorite : Icons.schedule),
            onPressed: () => setState(() => _sortByBond = !_sortByBond),
          ),
          IconButton(
            tooltip: S.current.bond_input_quest_id,
            icon: const Icon(Icons.tag),
            onPressed: () => promptBondQuestById(
              context: context,
              initialId: widget.initialQuestId,
              onSelected: (phase) {
                if (mounted) Navigator.pop(context, phase);
              },
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPad = constraints.maxWidth > 760 ? (constraints.maxWidth - 720) / 2 : 0.0;
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(horizontalPad + 12, 8, horizontalPad + 12, 4),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: S.current.bond_search_quest_hint,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPad + 12, vertical: 4),
                child: SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (cat, label) in [
                        (_QuestCategory.all, S.current.bond_category_all),
                        (_QuestCategory.event, S.current.event),
                        (_QuestCategory.grandOrdeal, S.current.bond_category_grand_ordeal),
                        (_QuestCategory.mainFree, S.current.main_story),
                        (_QuestCategory.daily, S.current.chaldea_gate),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(label),
                            selected: _category == cat,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _category = cat),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.onBrowseFromEvents != null)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPad + 12),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: Icon(Icons.explore_outlined, size: 20, color: colors.primary),
                    title: Text(S.current.bond_browse_events_story, style: theme.textTheme.bodySmall),
                    trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context), size: 18),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onBrowseFromEvents!();
                    },
                  ),
                ),
              const Divider(height: 1),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off, size: 36, color: colors.onSurfaceVariant),
                            const SizedBox(height: 8),
                            Text(S.current.not_found, style: theme.textTheme.bodyMedium),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () => promptBondQuestById(
                                context: context,
                                initialId: int.tryParse(_query.trim()) ?? widget.initialQuestId,
                                onSelected: (phase) {
                                  if (mounted) Navigator.pop(context, phase);
                                },
                              ),
                              icon: const Icon(Icons.tag, size: 18),
                              label: Text(S.current.bond_input_quest_id),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 4),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
                        itemBuilder: (context, index) {
                          final entry = items[index];
                          final q = entry.quest;
                          final selected = q.id == widget.initialQuestId;
                          final spotImg = q.spot?.shownImage;
                          return ListTile(
                            dense: true,
                            selected: selected,
                            leading: spotImg != null
                                ? db.getIconImage(spotImg, width: 40)
                                : const SizedBox(width: 40, child: Icon(Icons.place_outlined)),
                            title: Text.rich(
                              TextSpan(
                                children: [
                                  if (entry.ongoing)
                                    TextSpan(
                                      text: '● ',
                                      style: TextStyle(color: colors.primary),
                                    ),
                                  if (q.recommendLv.isNotEmpty)
                                    TextSpan(
                                      text: 'Lv.${q.recommendLv} ',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: q.highlightColor(context) ?? colors.onSurfaceVariant,
                                      ),
                                    ),
                                  TextSpan(text: q.lDispName),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${entry.subtitle.isEmpty ? '' : '${entry.subtitle} · '}ID ${q.id}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (entry.baseBond > 0)
                                  Text(
                                    '${entry.baseBond.formatSep()} ${S.current.bond}',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                if (entry.isGrand)
                                  Text(
                                    S.current.grand_servant,
                                    style: theme.textTheme.labelSmall?.copyWith(color: colors.tertiary),
                                  ),
                              ],
                            ),
                            onTap: () => _selectQuest(q),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
