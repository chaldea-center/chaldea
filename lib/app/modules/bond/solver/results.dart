import 'dart:async';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/battle/models/user.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/models/runtime_data.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../battle/formation/formation_card.dart';
import '../../common/builders.dart';
import '../bond_rules.dart';
import 'solver.dart';

/// The card grid used by the solver's card filters.
class BondExcludedCards extends StatelessWidget {
  final String title;
  final Set<int> ids;
  final bool servant;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  const BondExcludedCards({
    super.key,
    required this.title,
    required this.ids,
    required this.servant,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = ids.toList()..sort();
    return AddRemoveList<int>(title: Text(title), items: sorted, onAdd: onAdd, onRemove: onRemove, itemBuilder: _card);
  }

  Widget _card(BuildContext context, int id) {
    final card = servant ? db.gameData.servantsById[id] : db.gameData.craftEssencesById[id];
    return card?.iconBuilder(context: context, width: 42) ??
        GameCardMixin.cardIconBuilder(
          context: context,
          icon: servant ? Atlas.common.unknownEnemyIcon : Atlas.common.emptyCeIcon,
          width: 42,
          aspectRatio: 132 / 144,
          text: '#$id',
        );
  }
}

/// Search lifetime is separate from candidate availability and score proof.
enum BondSolverRunState {
  idle,
  preparing,
  searching,
  completed,
  cancelled,
  failed;

  bool get isRunning => this == preparing || this == searching;

  String conclusion(BondSolverResult? result) {
    if (result?.provenOptimal != true) return S.current.bond_solver_maximum_not_proven;
    return result!.best == null ? S.current.bond_solver_no_feasible_team : S.current.bond_solver_maximum_proven;
  }

  String describe(BondSolverResult? result) => switch (this) {
    idle => S.current.not_started,
    preparing => '${S.current.search}…',
    searching => result?.provenOptimal == true ? conclusion(result) : '${S.current.search}…',
    completed =>
      result?.provenOptimal == true
          ? '${S.current.completed} · ${conclusion(result)}'
          : '${S.current.ended} · ${conclusion(result)}',
    cancelled => '${S.current.cancelled} · ${conclusion(result)}',
    failed => S.current.failed,
  };
}

/// Renders immutable search output using the current display-only teapot multiplier.
class BondSolverResultsTab extends StatelessWidget {
  static final _ascensions = Expando<Map<int, BondAscensionRequirement>>();
  static final _traitCeCounts = Expando<Map<int, int>>();
  static const _ceIconWidth = 28.0;
  static const _ceTitleGap = 10.0;

  BondAscensionRequirement _ascensionRequirement(BondSolvedTeam team, BondSolvedSlot slot) {
    final prepared = team.cachedAscensionRequirement(slot.position);
    if (prepared != null) return prepared;
    final quest = this.quest;
    if (quest == null) return const BondAscensionRequirement([], []);
    final cache = _ascensions[team] ??= {};
    return cache.putIfAbsent(
      slot.position,
      () => FormationBondSolver.ascensionRequirement(
        team: team,
        target: slot,
        option: option,
        quest: quest,
        formation: formation,
      ),
    );
  }

  final BondSolverResult? solved;
  final BattleTeamSetup formation;
  final User user;
  final FormationBondOption option;
  final int teapotTimes;
  final QuestPhase? quest;
  final BondSolverRunState runState;

  bool get solving => runState.isRunning;
  String get status => runState.describe(solved);
  final String? error;
  final VoidCallback? onCancel;

  const BondSolverResultsTab({
    super.key,
    required this.solved,
    required this.formation,
    required this.user,
    required this.option,
    required this.teapotTimes,
    required this.quest,
    required this.runState,
    required this.error,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final result = solved;
    final best = result?.best;
    final teams = result == null || best == null
        ? const <BondSolvedTeam>[]
        : (result.candidates.isEmpty ? [best] : result.candidates);
    final showDiagnostics = solving || result != null;
    final leadingItems = showDiagnostics ? 1 : 0;
    return Column(
      children: [
        _summary(context, result, teams.length),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: leadingItems + (teams.isEmpty ? 1 : teams.length),
            itemBuilder: (context, index) {
              if (showDiagnostics && index == 0) return _diagnostics(result);
              if (teams.isEmpty) return _emptyState(context, result);
              return _candidateCard(context, result!, teams, index - leadingItems);
            },
          ),
        ),
      ],
    );
  }

  Widget _summary(BuildContext context, BondSolverResult? result, int teamCount) {
    final best = result?.best;
    final colorScheme = Theme.of(context).colorScheme;
    final statusIcon = switch (runState) {
      BondSolverRunState.failed => Icons.error_outline,
      BondSolverRunState.cancelled => Icons.cancel_outlined,
      BondSolverRunState.preparing || BondSolverRunState.searching => Icons.search,
      _ =>
        result?.provenOptimal == true
            ? best == null
                  ? Icons.search_off
                  : Icons.verified_outlined
            : Icons.info_outline,
    };
    final failed = runState == BondSolverRunState.failed;
    final statusText = failed && error != null ? '${S.current.failed} · $error' : status;
    final countText = runState == BondSolverRunState.idle ? null : '$teamCount ${S.current.team}';
    final statusStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: failed ? colorScheme.error : colorScheme.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            dense: true,
            leading: const Icon(Icons.place_outlined),
            title: Text(quest?.lNameWithChapter ?? S.current.quest, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_baseBondLabel()),
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Highest', style: Theme.of(context).textTheme.labelSmall),
                Text(
                  best == null ? '—' : _formatBond(best.totalBond * teapotTimes),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colorScheme.primary),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Icon(statusIcon, size: 16, color: failed ? colorScheme.error : colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: countText == null ? statusText : '$countText, $statusText',
                    hint: S.current.details,
                    child: Tooltip(
                      message: S.current.details,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => _showStatusDetails(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              if (countText != null) Text('$countText · ', style: statusStyle),
                              Flexible(
                                child: Text(
                                  statusText,
                                  style: statusStyle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (solving && onCancel != null) ...[
                  const SizedBox(width: 8),
                  FilledButton(onPressed: onCancel, child: Text(S.current.cancel)),
                ],
              ],
            ),
          ),
          if (result != null) _candidatePools(context, result),
          if (solving) const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: _DiscreteSearchIndicator()),
        ],
      ),
    );
  }

  String _baseBondLabel() {
    final baseBond = quest?.bond;
    if (baseBond == null) return '${S.current.base_bond} —';
    final baseText = _formatBond(baseBond);
    if (teapotTimes <= 1) return '${S.current.base_bond} $baseText';
    final adjustedBase = _formatBond(baseBond * teapotTimes);
    return '${S.current.base_bond} $baseText × $teapotTimes = $adjustedBase';
  }

  String _formatBond(int value) => value.format(compact: false, groupSeparator: ',');

  String? _bondMultiplier(int totalBond, int baseBond) =>
      baseBond > 0 ? '(×${(totalBond / baseBond).toStringAsFixed(2)})' : null;

  TextSpan _bondMultiplierSpan(BuildContext context, String text) {
    final theme = Theme.of(context);
    return TextSpan(
      text: text,
      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
  }

  String get _resultsHelp => S.current.bond_solver_results_help;

  void _showStatusDetails(BuildContext context) {
    final message = [status, ?error, if (solved != null) _resultsHelp].join('\n\n');
    SimpleConfirmDialog(
      title: Text(S.current.search),
      content: SelectableText(message),
      showCancel: false,
      confirmText: S.current.ok,
      scrollable: true,
    ).showDialog(context);
  }

  Widget _emptyState(BuildContext context, BondSolverResult? result) {
    if (result?.provenOptimal != true || result?.best != null) return const SizedBox.shrink();
    final message = S.current.bond_solver_no_feasible_team;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.groups_2_outlined, size: 36, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _candidateCard(BuildContext context, BondSolverResult result, List<BondSolvedTeam> teams, int teamIndex) {
    final team = teams[teamIndex].previewTeam;
    final quest = this.quest;
    if (quest == null) return const SizedBox.shrink();
    final preview = _previewFormation(team);
    final score = team.totalBond * teapotTimes;
    final ownSlots = option.maxServants.clamp(1, 6) - team.slots.where((slot) => slot.isSupport).length;
    final teamBaseBond = quest.bond * ownSlots;
    final theme = Theme.of(context);
    final multiplier = _bondMultiplier(score, teamBaseBond);
    final title = Text.rich(
      TextSpan(
        text: '${S.current.team} ${teamIndex + 1}: $score',
        children: [if (multiplier != null) _bondMultiplierSpan(context, ' $multiplier')],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (teamIndex == 0 || team.totalBond != teams[teamIndex - 1].totalBond)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '$score ${S.current.bond}',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.only(start: 16),
                title: multiplier == null
                    ? title
                    : Tooltip(
                        message:
                            '${S.current.base_bond} ${_formatBond(quest.bond)} × $ownSlots'
                            ' = ${_formatBond(teamBaseBond)}',
                        child: title,
                      ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'COST ${team.totalCost}/${result.maxCost}',
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    IconButton(
                      tooltip: S.current.copy,
                      style: IconButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.all(8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      onPressed: () => _copyTeam(team, result),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    FormationCard(
                      formation: preview,
                      questPhase: quest,
                      showMysticCode: false,
                      svtInfoBuilder: (_) => null,
                      ceInfoBuilder: (_, _) => null,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _bondValues(context, team, quest, preview),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _copyTeam(BondSolvedTeam team, BondSolverResult result) {
    final allowedAscensions = <int, List<int>>{};
    final equivalentEquips = <({int slot, int equip}), List<({int id, bool limitBreak})>>{};
    for (final slot in team.slots) {
      if (slot.isSupport || slot.servantId == null) continue;
      final requirement = _ascensionRequirement(team, slot);
      final servant = (slot.fixedServant ? formation.svts[slot.position].dispSvt : null) ?? _ownServant(slot);
      if (requirement.restricted &&
          servant != null &&
          BondReleaseRules.playableLimit(servant, slot.limitCount ?? 4) != null) {
        allowedAscensions[slot.position] = [
          for (final limit in requirement.allowed)
            if (BondReleaseRules.playableLimit(servant, limit) != null) limit,
        ];
      }
      final freeEquips = {if (!slot.fixedEquip1) 0: slot.equip1, if (!slot.fixedEquip3) 2: slot.equip3};
      for (final (position, ce) in freeEquips.items) {
        if (ce == null) continue;
        final variants = result.repeatableOwnedCeVariants[(id: ce.id, limitBreak: ce.limitBreak)];
        if (variants != null) equivalentEquips[(slot: slot.position, equip: position)] = variants;
      }
    }
    db.runtimeData.clipBoard.bondSolverTeam = BondSolverTeamData(
      formation: _previewFormation(team, forExport: true),
      allowedAscensions: allowedAscensions,
      equivalentEquips: equivalentEquips,
    );
    EasyLoading.showToast(S.current.copied);
  }

  BattleTeamFormation _previewFormation(BondSolvedTeam team, {bool forExport = false}) {
    final applied = team.applyTo(formation, option.copy(), forExport: forExport);
    final preview = applied.toFormationData();
    for (final slot in team.slots) {
      if (!slot.isSupport) continue;
      final support = applied.svts[slot.position];
      preview.svts[slot.position] =
          support.toStoredData() ??
          SvtSaveData(
            supportType: support.supportType,
            grandSvt: support.grandSvt,
            equip1: support.equip1.toStoredData(),
            equip3: support.equip3.toStoredDataNull(),
          );
    }
    return preview;
  }

  /// The slot's account-owned servant, or null for support/NPC/unresolvable ids.
  Servant? _ownServant(BondSolvedSlot slot) {
    final id = slot.servantId;
    if (id == null || slot.isSupport) return null;
    final svt = db.gameData.servantsById[id] ?? db.gameData.entities[id];
    return svt is Servant ? svt : null;
  }

  Widget _bondValues(BuildContext context, BondSolvedTeam team, QuestPhase quest, BattleTeamFormation preview) {
    final byPosition = {for (final slot in team.slots) slot.position: slot};
    final base = quest.bond * teapotTimes;
    final levelGroup = AutoSizeGroup();
    final deltaGroup = AutoSizeGroup();
    final totalGroup = AutoSizeGroup();
    final traitCeCounts = _traitCeCounts[team] ??= {
      for (final slot in team.slots)
        if (!slot.isSupport && slot.bond != 0) slot.position: team.traitCeBonusesFor(slot, quest, option).length,
    };
    final showTraitCeRow = traitCeCounts.values.any((count) => count > 0);
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var p = 0; p < 6; p++)
          Flexible(
            flex: 10,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: FormationCard.kCardWidth),
              child: SizedBox(
                width: double.infinity,
                child: Builder(
                  builder: (context) {
                    final slot = byPosition[p];
                    if (slot == null || slot.isSupport || slot.servantId == null) {
                      return Center(child: Text('–', style: Theme.of(context).textTheme.bodySmall));
                    }
                    final requirement = _ascensionRequirement(team, slot);
                    final servant = _ownServant(slot);
                    final status = servant?.statusFor(user);
                    final favorite = status?.favorite == true ? status : null;
                    final progress = favorite == null
                        ? null
                        : servant!.getCurLvBondData(favorite.bond, favorite.bondValue);
                    final traitCeCount = traitCeCounts[p] ?? 0;
                    final total = slot.bond * teapotTimes;
                    final delta = total == 0 ? 0 : total - base;
                    return InkWell(
                      onTap: () => _showBondDetails(context, team, slot, preview.svts[p]),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AutoSizeText(
                              favorite == null ? 'Lv.-' : 'Lv.${favorite.bond}/${favorite.cur.bondLimit}',
                              group: levelGroup,
                              maxLines: 1,
                              minFontSize: 8,
                              style: textTheme.labelSmall,
                            ),
                            if (progress == null)
                              const SizedBox(height: 5)
                            else
                              LevelProgressBar(
                                elapsed: progress.elapsed,
                                total: progress.total,
                                atLimit: favorite?.isReachBondLimit,
                                minHeight: 3,
                                padding: const EdgeInsets.fromLTRB(1, 1, 1, 1),
                              ),
                            AutoSizeText(
                              delta >= 0 ? '+$delta' : '$delta',
                              group: deltaGroup,
                              maxLines: 1,
                              minFontSize: 7,
                              style: textTheme.labelSmall?.copyWith(fontSize: 9),
                            ),
                            AutoSizeText(
                              '$total',
                              group: totalGroup,
                              maxLines: 1,
                              minFontSize: 9,
                              style: textTheme.bodySmall,
                            ),
                            if (showTraitCeRow)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: SizedBox(
                                  height: 12,
                                  child: traitCeCount == 0
                                      ? null
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.style_outlined,
                                              size: 10,
                                              semanticLabel: '${S.current.trait} · ${S.current.craft_essence}',
                                            ),
                                            Flexible(
                                              child: AutoSizeText(
                                                '×$traitCeCount',
                                                maxLines: 1,
                                                minFontSize: 7,
                                                style: textTheme.labelSmall,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            if (requirement.restricted) _ascensionSegments(context, requirement),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _ascensionSegments(BuildContext context, BondAscensionRequirement requirement) {
    final theme = Theme.of(context);
    final allowedColor = theme.brightness == Brightness.dark ? Colors.green.shade300 : Colors.green.shade800;
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 1),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gap = (constraints.maxWidth / requirement.all.length * 0.16).clamp(0.0, 1.0);
          return SizedBox(
            height: 3,
            child: Row(
              children: [
                for (final limit in requirement.all)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: gap),
                      child: Container(
                        height: requirement.allowed.contains(limit) ? 3 : 1.5,
                        decoration: BoxDecoration(
                          color: requirement.allowed.contains(limit) ? allowedColor : theme.colorScheme.error,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showBondDetails(
    BuildContext context,
    BondSolvedTeam team,
    BondSolvedSlot target,
    SvtSaveData? previewSlot,
  ) async {
    final quest = this.quest;
    if (quest == null) return;
    final totalBond = target.bond * teapotTimes;
    final multiplier = _bondMultiplier(totalBond, quest.bond);
    final details = FormationBondSolver.recipientDetails(
      team: team,
      target: target,
      option: option,
      quest: quest,
      formation: formation,
    );
    final requirement = _ascensionRequirement(team, target);
    final targetSvt = db.gameData.servantsById[target.servantId] ?? db.gameData.entities[target.servantId];
    String? previewIcon;
    if (previewSlot != null) {
      final baseSvt = db.gameData.servantsById[previewSlot.svtId];
      final transformSvt = previewSlot.transformVal > 0 ? baseSvt?.script?.transformInfo?.saveTransformSvt : null;
      previewIcon =
          (transformSvt ?? baseSvt)?.ascendIcon(previewSlot.limitCount) ??
          db.gameData.entities[previewSlot.svtId]?.icon ??
          Atlas.common.emptySvtIcon;
    }
    final ownSvt = _ownServant(target);
    final status = ownSvt?.statusFor(user);
    final favoriteStatus = status?.favorite == true ? status : null;
    final nextBond = ownSvt == null || favoriteStatus == null ? null : favoriteStatus.bondNext(ownSvt);
    final formSvt = (target.fixedServant ? formation.svts[target.position].dispSvt : null) ?? targetSvt;
    String limitName(int limit) => formSvt is Servant ? formSvt.getLimitName(limit) : '$limit';
    final limitsByStage = <int, List<int>>{};
    final otherLimitNames = <String>[];
    for (final limit in requirement.allowed) {
      if (limit >= 0 && limit <= 4) {
        final stage = Servant.limitCountToDispLimitCount(limit);
        limitsByStage.putIfAbsent(stage, () => []).add(limit);
      } else {
        otherLimitNames.add(limitName(limit));
      }
    }
    final allowedFormNames = [
      for (final MapEntry(key: stage, value: limits) in limitsByStage.entries)
        '${S.current.ascension_stage_short} $stage (${S.current.ascension} ${limits.join('/')})',
      ...otherLimitNames,
    ];

    await router.showDialog<void>(
      context: context,
      builder: (context) => SimpleConfirmDialog(
        showCancel: false,
        scrollable: true,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(24, 12, 24, 16),
        title: Text.rich(
          TextSpan(
            children: [
              if (targetSvt != null) ...[
                CenterWidgetSpan(
                  child: targetSvt.iconBuilder(context: context, width: 28, overrideIcon: previewIcon),
                ),
                const TextSpan(text: ' '),
              ],
              TextSpan(text: targetSvt?.lName.l ?? 'SVT ${target.servantId}'),
            ],
          ),
          maxLines: 1,
          overflow: .ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: .min,
            children: [
              Column(
                spacing: 4,
                children: [
                  _bondSummaryRow(
                    context,
                    '${S.current.bond} Lv.',
                    favoriteStatus == null ? '-' : '${favoriteStatus.bond}/${favoriteStatus.cur.bondLimit}',
                  ),
                  _bondSummaryRow(context, 'NEXT', nextBond == null || nextBond == 0 ? '-' : nextBond.formatSep()),
                  _bondSummaryRow(context, S.current.base_bond, _formatBond(quest.bond)),
                  _bondSummaryRow(context, '${S.current.total} ${S.current.bond}', _formatBond(totalBond), multiplier),
                ],
              ),
              kDefaultDivider,
              if (requirement.restricted)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(S.current.ascension),
                  subtitle: Text(allowedFormNames.join(' / ')),
                ),
              if (requirement.unreleasedCostumes.isNotEmpty)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(S.current.bond_excluded_unreleased_costumes),
                  subtitle: Text(requirement.unreleasedCostumes.map(limitName).join(' / ')),
                ),
              if (details?.atBondLimit == true)
                _bondDetailRow(S.current.bond_limit, 'Lv.MAX')
              else if (details != null) ...[
                ..._bonusRows(context, team, details),
                if (teapotTimes > 1) _bondDetailRow(Transl.itemNames('星見のティーポット').l, '×$teapotTimes'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _bondSummaryRow(BuildContext context, String title, String value, [String? multiplier]) {
    final theme = Theme.of(context);
    final tileTheme = ListTileTheme.of(context);
    final titleStyle = (tileTheme.titleTextStyle ?? theme.textTheme.bodyLarge)?.copyWith(fontSize: 13);
    final valueStyle = (tileTheme.leadingAndTrailingTextStyle ?? theme.textTheme.labelSmall)?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Row(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: Text(title, style: titleStyle)),
        Expanded(
          child: Text.rich(
            TextSpan(text: value, children: [if (multiplier != null) _bondMultiplierSpan(context, ' $multiplier')]),
            style: valueStyle,
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }

  Iterable<Widget> _bonusRows(BuildContext context, BondSolvedTeam team, BondRecipientDetails details) sync* {
    final frontlineBonuses = [
      if (details.frontlineRate != 0) (S.current.team_starting_member, details.frontlineRate),
      if (details.supportFrontlineRate != 0)
        ('${S.current.team_starting_member} · ${S.current.support_servant}', details.supportFrontlineRate),
    ];
    if (frontlineBonuses.isNotEmpty) {
      yield _bondDetailRow(
        frontlineBonuses.map((bonus) => bonus.$1).join('\n'),
        frontlineBonuses.map((bonus) => _bonusText(bonus.$2, 0)).join('\n'),
      );
    }
    (int, int, int)? previousGroup;
    for (final bonus in details.craftEssences.toList()..sort(_compareCeBonuses)) {
      final group = _ceBonusGroup(bonus);
      if (previousGroup != null && previousGroup != group) {
        yield const Divider(height: 0, thickness: 0.5, indent: _ceIconWidth + _ceTitleGap);
      }
      previousGroup = group;
      final ce = db.gameData.craftEssencesById[bonus.ce.id];
      final wearer = team.slots.firstWhere((slot) => slot.position == bonus.wearerPosition);
      final traitSummary = bonus.targetTraitGroups
          .map((group) => group.map((trait) => Transl.traitName(trait)).join(' & '))
          .join(' / ');
      final title = [
        '#${bonus.wearerPosition + 1}',
        if (wearer.isSupport) S.current.support_servant,
        ce?.lName.l ?? '#${bonus.ce.id}',
      ].join(' · ');
      yield _bondDetailRow(
        title,
        _bonusText(bonus.rate, bonus.value),
        maxTitleLines: 1,
        leading:
            ce?.iconBuilder(context: context, width: _ceIconWidth, jumpToDetail: false) ??
            const SizedBox(width: _ceIconWidth),
        subtitle: traitSummary.isEmpty ? null : traitSummary,
        onTap: ce?.routeTo,
      );
    }
    for (final bonus in details.eventSkills) {
      yield _bondDetailRow(
        bonus.skill.lName.l,
        _bonusText(bonus.rate, bonus.value),
        subtitle: '#${bonus.sourcePosition + 1} ${S.current.event_skill}',
        onTap: () => router.push(url: Routes.skillI(bonus.skill.id)),
      );
    }
    for (final bonus in details.campaigns) {
      yield _bondDetailRow(
        bonus.event.lShortName.l,
        _bonusText(bonus.rate, 0),
        subtitle: S.current.event_campaign,
        onTap: bonus.event.routeTo,
      );
    }
    if (details.customRate != 0 || details.customValue != 0) {
      yield _bondDetailRow(S.current.general_custom, _bonusText(details.customRate, details.customValue));
    }
    for (final source in details.bond15Sources) {
      final servant = db.gameData.servantsById[source.servantId];
      yield _bondDetailRow(
        '${S.current.bond} Lv. 15',
        _bonusText(kBond15BonusRate, 0),
        subtitle: '#${source.position + 1} · ${servant?.lName.l ?? source.servantId}',
      );
    }
    final cap = ConstData.constants.maxFriendShipUpRatio;
    final uncappedRate = details.uncappedRate;
    if (uncappedRate > cap) {
      yield _bondDetailRow(S.current.bond_bonus, '${_bonusText(uncappedRate, 0)} → ${_bonusText(cap, 0)}');
    }
  }

  (int, int, int) _ceBonusGroup(BondCeRecipientBonus bonus) =>
      bonus.hasTraitCondition ? (0, 0, 0) : (bonus.rate != 0 ? 1 : 2, bonus.rate, bonus.value);

  int _compareCeBonuses(BondCeRecipientBonus a, BondCeRecipientBonus b) {
    final byGroup = _ceBonusGroup(a).$1.compareTo(_ceBonusGroup(b).$1);
    if (byGroup != 0) return byGroup;
    final byRate = b.rate.compareTo(a.rate);
    if (byRate != 0) return byRate;
    final byValue = b.value.compareTo(a.value);
    if (byValue != 0) return byValue;
    final ces = db.gameData.craftEssencesById;
    final byNumber = (ces[b.ce.id]?.collectionNo ?? 0).compareTo(ces[a.ce.id]?.collectionNo ?? 0);
    return byNumber == 0 ? a.wearerPosition.compareTo(b.wearerPosition) : byNumber;
  }

  String _bonusText(int rate, int value) => [
    if (rate != 0) '${rate > 0 ? '+' : ''}${rate.format(percent: true, base: 10)}',
    if (value != 0) '${value > 0 ? '+' : ''}${_formatBond(value)}',
  ].join(' · ');

  Widget _bondDetailRow(
    String title,
    String amount, {
    int maxTitleLines = 2,
    String? subtitle,
    Widget? leading,
    VoidCallback? onTap,
  }) {
    final compact = leading != null;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: _ceIconWidth,
      horizontalTitleGap: _ceTitleGap,
      visualDensity: compact ? VisualDensity.standard : null,
      minTileHeight: compact ? 32 : null,
      minVerticalPadding: compact ? 3 : null,
      titleAlignment: compact ? ListTileTitleAlignment.center : null,
      leading: leading,
      title: Text(
        title,
        maxLines: maxTitleLines,
        overflow: TextOverflow.ellipsis,
        style: compact ? const TextStyle(fontSize: 12, height: 1.2) : null,
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: compact ? const TextStyle(fontSize: 11, height: 1.2) : null,
            ),
      trailing: Text(amount, textAlign: TextAlign.end),
      onTap: onTap,
    );
  }

  /// How much the search was allowed to draw from. A null id list means that
  /// pool was never built — the team had no free slot for it — so the whole
  /// row collapses rather than reporting a misleading zero.
  Widget _candidatePools(BuildContext context, BondSolverResult result) {
    final svtIds = result.candidateSvtIds;
    final ces = result.candidateCes;
    if (svtIds == null && ces == null) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall;
    Widget label(IconData icon, String text, {Color? color, bool tappable = false}) => Row(
      mainAxisSize: .min,
      children: [
        Icon(icon, size: 16, color: color ?? colorScheme.onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
          text,
          style: style?.copyWith(color: color, decoration: tappable ? TextDecoration.underline : null),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 4,
        children: [
          if (svtIds != null) label(Icons.person_outline, '${S.current.servant} ${svtIds.length}'),
          if (ces != null)
            InkWell(
              onTap: () => _showCandidateCes(context, ces),
              child: label(
                Icons.style_outlined,
                '${S.current.craft_essence} ${ces.traitRestricted.length}+',
                color: colorScheme.primary,
                tappable: true,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showCandidateCes(BuildContext context, BondCandidateCes ces) async {
    final groups = [
      ('Trait-restricted', ces.traitRestricted, null),
      ('Limited repeats', ces.limited, null),
      ('Unlimited repeats', ces.repeatable, '∞'),
    ];
    final sections = [
      for (final (title, ids, badge) in groups)
        if (ids.isNotEmpty) (title, [for (final id in ids) ?db.gameData.craftEssencesById[id]], badge),
    ];
    await router.showDialog<void>(
      context: context,
      builder: (context) => SimpleConfirmDialog(
        showCancel: false,
        title: Text(S.current.craft_essence),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: sections.isEmpty
              ? const Text('—')
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        for (final (title, cards, badge) in sections) ...[
                          Text(title, style: Theme.of(context).textTheme.titleSmall),
                          SharedBuilder.grid<CraftEssence>(
                            context: context,
                            items: cards,
                            builder: (context, ce) => ce.iconBuilder(context: context, width: 42, text: badge),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _diagnostics(BondSolverResult? solved) {
    final combinations = solved?.possibleCombinations;
    final visited = solved?.visitedNodes.formatSep();
    final method = solved == null ? '—' : (solved.isCeFirst ? 'CE-first search' : 'General search');
    final evaluated = switch (solved?.isCeFirst) {
      null => '—',
      false => '$visited nodes',
      true => combinations == null ? '$visited CE combinations' : '$visited/$combinations CE combinations',
    };
    final elapsed = switch (solved?.elapsedMilliseconds) {
      null => '—',
      final ms when ms < 1000 => '$ms ms',
      final ms when ms < 60000 => '${(ms / 1000).toStringAsFixed(3)} s',
      final ms => '${ms ~/ 60000} m ${ms ~/ 1000 % 60} s',
    };
    return SimpleAccordion(
      headerBuilder: (context, expanded) => const ListTile(dense: true, title: Text('Search details')),
      contentBuilder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(dense: true, title: const Text('Method'), trailing: Text(method)),
          ListTile(dense: true, title: const Text('Evaluated'), trailing: Text(evaluated)),
          ListTile(dense: true, title: const Text('Elapsed'), trailing: Text(elapsed)),
          ListTile(
            dense: true,
            title: const Text('Candidate choices'),
            trailing: Text(solved?.itemCount.toString() ?? '—'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(_resultsHelp, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

/// A low-frequency activity cue, not a completion percentage.
class _DiscreteSearchIndicator extends StatefulWidget {
  const _DiscreteSearchIndicator();
  @override
  State<_DiscreteSearchIndicator> createState() => _DiscreteSearchIndicatorState();
}

class _DiscreteSearchIndicatorState extends State<_DiscreteSearchIndicator> {
  int segment = 0;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() => segment = (segment + 1) % 5);
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: S.current.search,
      child: Row(
        children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Container(
                height: 3,
                decoration: BoxDecoration(
                  color: i == segment ? colors.primary : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
