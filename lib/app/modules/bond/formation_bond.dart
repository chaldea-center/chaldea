import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/battle/models/user.dart';
import 'package:chaldea/app/modules/common/builders.dart';
import 'package:chaldea/app/modules/craft_essence/craft_list.dart';
import 'package:chaldea/app/modules/servant/servant_list.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../battle/formation/team.dart';
import '../quest/breakdown/quest_phase.dart';
import '../quest/breakdown/restriction.dart';
import 'bond_quest_picker.dart';
import 'bond_rules.dart';
import 'formation_bond_calc.dart';
import 'local_team_export.dart';
import 'solver/results.dart';
import 'solver/solver.dart';

/// Runtime state for the page. The persisted settings live in [FormationBondOption].
class _FormationBondRuntime {
  _FormationBondRuntime({required this.userBacked});

  final bool userBacked;
  final ValueNotifier<int> resultRevision = ValueNotifier(0);
  bool restored = false;
  BondSolverResult? solverResult;
  QuestPhase? resultQuest;
  FormationBondOption? resultOption;
  String? solverError;
  BondSolverRunState runState = BondSolverRunState.idle;
  bool get solving => runState.isRunning;
  StreamSubscription<BondSolverResult>? search;
  int searchRevision = 0;
  int lastDebugSecond = -1;

  void stopSearch() {
    searchRevision++;
    search?.cancel();
    search = null;
  }

  void clearResults() {
    solverResult = null;
    resultQuest = null;
    resultOption = null;
    solverError = null;
    runState = BondSolverRunState.idle;
  }

  void logProgress(BondSolverResult solved) {
    if (!kDebugMode) return;
    final second = solved.elapsedMilliseconds ~/ 1000;
    if (second == lastDebugSecond && !solved.provenOptimal) return;
    lastDebugSecond = second;
    debugPrint(
      '[BondSolver] ${solved.isCeFirst ? "CE-first" : "general"} '
      'elapsed=${solved.elapsedMilliseconds}ms steps=${solved.visitedNodes}'
      '${solved.possibleCombinations == null ? "" : "/${solved.possibleCombinations}"} '
      'best=${solved.best?.totalBond} candidates=${solved.candidates.length} proven=${solved.provenOptimal}',
    );
  }
}

class FormationBondPage extends StatefulWidget {
  /// Callers supply a temporary option if edits must not affect the current user.
  final FormationBondOption? option;
  const FormationBondPage({super.key, this.option});

  @override
  State<FormationBondPage> createState() => _FormationBondPageState();
}

class _FormationBondPageState extends State<FormationBondPage> with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(length: 2, vsync: this);
  late final User _user = db.userData.curUser;
  late final FormationBondOption option = widget.option ?? _user.formationBondOption;
  late final _FormationBondRuntime _runtime = _FormationBondRuntime(userBacked: widget.option == null);
  // runtime formation, converted from/to [FormationBondOption.teamFormation] on load/save
  final BattleTeamSetup formation = BattleTeamSetup();
  QuestPhase? questEntity;

  // Both exclusion pickers keep a page-local filter: they must survive
  // repeated picking inside this page, but mutating the shared
  // db.runtimeData filters would leak into the servant list and team setup
  // pages, which read the same instances.
  final _excludeSvtFilter = SvtFilterData(useGrid: true);
  final _excludeCeFilter = CraftFilterData(useGrid: true)..obtain.options = {CEObtain.davinciBondBonus};

  void updateSharedInput(VoidCallback change) {
    if (!mounted) return;
    final hadSearch = _runtime.solving || _runtime.solverResult != null;
    _runtime.stopSearch();
    setState(() {
      change();
      _runtime.clearResults();
    });
    if (_runtime.userBacked) db.notifyUserdata();
    if (hadSearch) EasyLoading.showToast(S.current.bond_solver_results_outdated);
  }

  @override
  void initState() {
    super.initState();
    if (_runtime.userBacked && option.teamFormation.svts.every((svt) => svt == null)) {
      option.teamFormation.svts[2] = SvtSaveData(supportType: SupportSvtType.friend);
    }
    if ((option.quest?.id ?? 0) == 0) {
      option.quest = BattleQuestInfo(id: 94137202, phase: 1, enemyHash: null, region: option.quest?.region);
    }
    restore();
  }

  /// Restore the two non-JSON runtime values (team setup, quest entity) from the option.
  /// Quest resolution falls back to network; a failed reference remains available for retry.
  Future<void> restore() async {
    final questInfo = option.quest;
    if (questInfo != null && questInfo.id > 0) {
      questEntity =
          db.gameData.getQuestPhase(questInfo.id, questInfo.phase) ??
          await AtlasApi.questPhase(questInfo.id, questInfo.phase);
    }

    final saved = option.teamFormation;
    final svts = <PlayerSvtData>[];
    for (int index = 0; index < max(6, saved.svts.length); index++) {
      svts.add(await PlayerSvtData.fromStoredData(saved.svts.getOrNull(index)));
    }
    formation.svts
      ..clear()
      ..addAll(svts);
    formation.mysticCodeData.loadStoredData(saved.mysticCode);
    _runtime.restored = true;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    QuestPhaseWidget.removePhaseSelectCallback(_onQuestPhasePickedFromBrowse);
    _runtime.stopSearch();
    _runtime.resultRevision.dispose();
    _tabController.dispose();
    if (_runtime.restored) saveData();
    if (_runtime.userBacked) unawaited(db.saveUserData());
    super.dispose();
  }

  void _onQuestPhasePickedFromBrowse(QuestPhase picked) {
    QuestPhaseWidget.removePhaseSelectCallback(_onQuestPhasePickedFromBrowse);
    if (!mounted) return;
    updateSharedInput(() {
      questEntity = picked;
      option.quest = BattleQuestInfo.quest(picked);
      option.maxGrandServants = null;
    });
  }

  void _browseQuestFromEvents() {
    QuestPhaseWidget.addPhaseSelectCallback(_onQuestPhasePickedFromBrowse);
    router.push(url: Routes.events, detail: true);
  }

  /// Persist runtime formation/quest into the option supplied to this page.
  void saveData() {
    option.teamFormation = formation.toFormationData();
    if (questEntity != null) option.quest = BattleQuestInfo.quest(questEntity!);
  }

  Future<void> clearSvtInfo() async {
    final confirmed = await SimpleConfirmDialog(title: Text('${S.current.clear} ${S.current.servant}'))
        .showDialog(context);
    if (!mounted || confirmed != true) return;
    updateSharedInput(() {
      for (var index = 0; index < formation.svts.length; index++) {
        final slot = formation.svts[index];
        if (slot.supportType.isSupport) continue;
        slot.resetSvtInfo();
        if (index < option.svtBonus.length) option.svtBonus[index] = FormationBondSvtBonus();
      }
    });
  }

  Future<void> clearCeInfo() async {
    final confirmed = await SimpleConfirmDialog(title: Text('${S.current.clear} ${S.current.craft_essence_short}'))
        .showDialog(context);
    if (!mounted || confirmed != true) return;
    updateSharedInput(() {
      for (final slot in formation.svts) {
        slot.resetCeInfo();
      }
    });
  }

  void validate() {
    option.validate(questEntity);
  }

  List<SvtBondBonusResult> calcResults() => option.calcResults(questEntity, formation);

  String strTime(int t) => t.sec2date().toStringShort(omitSec: true);

  String _strRate(int value) => value.format(percent: true, base: 10);

  FormationBondOption _buildSolverRequest(QuestPhase quest, BattleTeamSetup team) {
    final solveOption = option.copy();
    solveOption.validate(quest);
    solveOption
      ..quest = BattleQuestInfo.quest(quest)
      ..teamFormation = team.toFormationData();
    return solveOption;
  }

  Future<void> solve() async {
    if (!_runtime.restored) return;
    final selectedQuest = questEntity;
    if (selectedQuest == null) {
      EasyLoading.showError(S.current.battle_no_quest_phase);
      return;
    }
    if (_runtime.userBacked && db.userData.curUser.id != _user.id) {
      EasyLoading.showError(S.current.bond_solver_active_user_changed);
      return;
    }
    final limit = option.maxServants.clamp(1, 6);
    final extraBonus = option.svtBonus
        .skip(limit)
        .any((bonus) => bonus.addRate != 0 || bonus.addValue != 0 || bonus.isBond15 || bonus.isBondReachLimit);
    final excess =
        extraBonus ||
        formation.svts
            .skip(limit)
            .any(
              (deck) =>
                  deck.svt != null ||
                  deck.supportType.isSupport ||
                  deck.grandSvt ||
                  [deck.equip1, deck.equip2, deck.equip3].any((equip) => equip.ce != null),
            );
    if (excess) {
      final confirmed = await SimpleConfirmDialog(
        title: Text('${S.current.clear} ${limit + 1}–6'),
        content: Text(S.current.bond_clear_excess_positions),
      ).showDialog(context);
      if (!mounted || confirmed != true) return;
    }
    setState(() {
      for (var p = limit; p < formation.svts.length; p++) {
        formation.svts[p] = PlayerSvtData.base();
        if (p < option.svtBonus.length) option.svtBonus[p] = FormationBondSvtBonus();
      }
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    try {
      FormationBondSolver.validateFormation(option: option, formation: formation, quest: selectedQuest);
    } on BondFormationException catch (error) {
      await SimpleConfirmDialog(
        title: Text('${S.current.team} · ${S.current.invalid_input}'),
        content: Text(
          '${S.current.craft_essence}: ${error.conflicts.length} > 1\n\n${error.conflicts.map((slot) {
            final ce = db.gameData.craftEssencesById[slot.ceId]!;
            return '#${slot.position + 1} / equip${slot.equip}: ${ce.lName.l}';
          }).join('\n')}',
        ),
        showCancel: false,
      ).showDialog(context);
      return;
    } on BondGrandLimitError {
      await SimpleConfirmDialog(
        title: Text(S.current.bond_max_grand_servants),
        content: Text(S.current.bond_fixed_grands_over_limit),
        showCancel: false,
      ).showDialog(context);
      return;
    } on BondStoryCostumeError catch (error) {
      final svt = formation.svts[error.position].dispSvt!;
      await SimpleConfirmDialog(
        title: Text(S.current.battle_change_ascension),
        content: Text('#${error.position + 1}: ${svt.lName.l} · ${svt.getLimitName(error.limitCount)}'),
        showCancel: false,
      ).showDialog(context);
      return;
    } on BondServantRestrictionError catch (error) {
      final svt = db.gameData.servantsById[error.servantId]!;
      await SimpleConfirmDialog(
        title: Text('${S.current.team} · ${S.current.invalid_input}'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('#${error.position + 1}: ${svt.lName.l}'),
            Text(selectedQuest.lNameWithChapter),
            const SizedBox(height: 8),
            for (final entry in selectedQuest.restrictions)
              if (entry.restriction.type == RestrictionType.individuality)
                QuestRestrictionDescriptor(restriction: entry, showReleaseHint: false),
          ],
        ),
        showCancel: false,
      ).showDialog(context);
      return;
    }
    final revision = ++_runtime.searchRevision;
    await _runtime.search?.cancel();
    if (!mounted || revision != _runtime.searchRevision) return;
    setState(() {
      _runtime.clearResults();
      _runtime.runState = BondSolverRunState.preparing;
    });
    try {
      _tabController.animateTo(1);
      // Defer preparation until the tab transition has painted.
      await Future<void>.delayed(_tabController.animationDuration);
      if (!mounted || revision != _runtime.searchRevision) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || revision != _runtime.searchRevision) return;
      if (_runtime.userBacked && db.userData.curUser.id != _user.id) {
        setState(_runtime.clearResults);
        EasyLoading.showError(S.current.bond_solver_active_user_changed);
        return;
      }
      // Selection/restoration resolves missing phases before Solve is available.
      // Bundled phases are authoritative, including Grand Board restrictions.
      final solveQuest = db.gameData.getQuestPhase(selectedQuest.id, selectedQuest.phase) ?? selectedQuest;
      _runtime.resultQuest = solveQuest;
      final solveFormation = formation.copy();
      final solveOption = _buildSolverRequest(solveQuest, solveFormation);
      _runtime.resultOption = solveOption;
      if (_runtime.userBacked) {
        saveData();
        await db.saveUserData();
      }
      if (!mounted || revision != _runtime.searchRevision) return;
      _runtime.lastDebugSecond = -1;
      if (kDebugMode) debugPrint('[BondSolver] search started: quest ${solveQuest.id}/${solveQuest.phase}');
      _runtime.search =
          FormationBondSolver.solveProgressively(
            option: solveOption,
            quest: solveQuest,
            formation: solveFormation,
            onSearchStarted: () {
              if (!mounted || revision != _runtime.searchRevision) return;
              _runtime.runState = BondSolverRunState.searching;
              _runtime.resultRevision.value++;
            },
          ).listen(
            (solved) {
              if (!mounted || revision != _runtime.searchRevision) return;
              _runtime.solverResult = solved;
              _runtime.resultRevision.value++;
              _runtime.logProgress(solved);
            },
            onError: (Object e) {
              if (!mounted || revision != _runtime.searchRevision) return;
              setState(() {
                _runtime.solverError = e.toString();
                _runtime.runState = BondSolverRunState.failed;
              });
              _showSearchError(e);
              if (kDebugMode) debugPrint('[BondSolver] search failed: $e');
            },
            onDone: () {
              if (!mounted || revision != _runtime.searchRevision) return;
              // An error event is followed by done; preserve the failure reason.
              if (_runtime.solving) _runtime.runState = BondSolverRunState.completed;
              _runtime.search = null;
              _runtime.resultRevision.value++;
              if (kDebugMode) {
                debugPrint('[BondSolver] search finished: proven=${_runtime.solverResult?.provenOptimal}');
              }
            },
          );
    } catch (e) {
      if (!mounted || revision != _runtime.searchRevision) return;
      setState(() {
        _runtime.solverError = e.toString();
        _runtime.runState = BondSolverRunState.failed;
      });
      _showSearchError(e);
      if (kDebugMode) debugPrint('[BondSolver] search failed during preparation: $e');
    }
  }

  void _showSearchError(Object error) {
    SimpleConfirmDialog(
      title: Text(S.current.failed),
      content: SelectableText(error.toString()),
      showCancel: false,
      confirmText: S.current.ok,
      scrollable: true,
    ).showDialog(context);
  }

  void cancelSolve() {
    if (!_runtime.solving) return;
    _runtime.stopSearch();
    if (kDebugMode) debugPrint('[BondSolver] search cancelled: proven=${_runtime.solverResult?.provenOptimal}');
    setState(() => _runtime.runState = BondSolverRunState.cancelled);
  }

  void _editNumber({
    required String title,
    required int? initial,
    required void Function(int) update,
    String? hintText,
  }) {
    InputCancelOkDialog.number(
      title: title,
      initValue: initial,
      validate: (v) => v >= 0,
      onSubmit: (v) => updateSharedInput(() => update(v)),
      hintText: hintText,
    ).showDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    final quest = questEntity;
    final dateEnabled = BondReleaseRules.hasClosingDate(quest);
    final eventId = quest?.logicEventId;
    final eventSkillIds = {
      if (eventId != null)
        for (final svt in db.gameData.servantsNoDup.values)
          for (final skill in svt.extraPassive)
            if (skill.functions.any((e) => e.funcType == FuncType.servantFriendshipUp))
              for (final extraPassive in skill.extraPassive)
                if (extraPassive.getValidEventIds().contains(eventId)) skill.id,
    }.toList()..sort();
    // A stored date reference must survive until its quest finishes restoring.
    if (_runtime.restored) validate();
    final results = calcResults();
    // resolve id/idx-keyed campaigns into runtime Event/EventCampaign instances
    final eventCampaignToggles = <(Event, EventCampaign, bool)>[];
    for (final (eventId, eventCampaigns) in option.campaigns.items) {
      final event = db.gameData.events[eventId];
      if (event == null) continue;
      for (final (idx, enabled) in eventCampaigns.items) {
        final campaign = event.campaigns.firstWhereOrNull((e) => e.idx == idx);
        if (campaign == null) continue;
        eventCampaignToggles.add((event, campaign, enabled));
      }
    }
    final totalManualBond = Maths.sum(results.map((e) => e.totalBond));
    final standardCost = ConstData.userLevel[ConstData.maxUserLevel]?.maxCost ?? 0;
    final effectiveMaxCost = option.maxCost ?? standardCost;
    final overCost = effectiveMaxCost > 0 && formation.totalCost > effectiveMaxCost;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final inputContent = LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPad = max(4.0, (constraints.maxWidth - 720) / 2);
        return ListView(
          padding: EdgeInsets.fromLTRB(horizontalPad, 6, horizontalPad, 16),
          children: [
            TileGroup(
              header: '${S.current.quest} / ${S.current.bond}',
              footer: option.releaseReference == BondReleaseReference.questClosedAt
                  ? S.current.bond_release_quest_closed_hint
                  : null,
              children: [
                BondQuestCard(
                  info: option.quest,
                  quest: quest,
                  teapotTimes: option.teapotTimes,
                  onBrowseFromEvents: _browseQuestFromEvents,
                  onChanged: (v) => updateSharedInput(() {
                    questEntity = v;
                    option.quest = BattleQuestInfo.quest(v);
                    option.maxGrandServants = null;
                  }),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  dense: true,
                  title: Text(
                    '${S.current.time} (${S.current.servant}/${S.current.craft_essence_short}/${S.current.costume})',
                  ),
                  trailing: DropdownButton<BondReleaseReference>(
                    value: option.releaseReference,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final reference in BondReleaseReference.values)
                        DropdownMenuItem(
                          value: reference,
                          enabled: reference != BondReleaseReference.questClosedAt || dateEnabled,
                          child: Text(
                            reference == BondReleaseReference.questClosedAt
                                ? (dateEnabled
                                      ? Region.jp.getDateTimeByOffset(quest!.closedAt).toString().substring(0, 10)
                                      : S.current.date)
                                : reference.region.localName,
                            style: reference == BondReleaseReference.questClosedAt && !dateEnabled
                                ? TextStyle(color: theme.disabledColor)
                                : null,
                          ),
                        ),
                    ],
                    onChanged: (reference) {
                      if (reference != null) updateSharedInput(() => option.releaseReference = reference);
                    },
                  ),
                ),
              ],
            ),
            TileGroup(
              header: S.current.team,
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              children: [
                TeamSetupCard(
                  formation: formation,
                  quest: quest,
                  playerRegion: Region.jp,
                  playerSvtSource: option.favoriteSvtOnly
                      ? PreferPlayerSvtDataSource.current
                      : PreferPlayerSvtDataSource.none,
                  svtInfoBuilder: (_) => null,
                  ceInfoBuilder: (_, _) => null,
                  onChanged: () => updateSharedInput(() {}),
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      style: kTextButtonDenseStyle,
                      onPressed: formation.svts.every((s) => s.isEmpty)
                          ? null
                          : () {
                              final saved = formation.toFormationData();
                              final defaultName = quest == null
                                  ? '${S.current.bond} ${totalManualBond.formatSep()}'
                                  : '${quest.lDispName} · ${S.current.bond} ${totalManualBond.formatSep()}';
                              exportBondTeamToLocal(
                                context: context,
                                formation: saved,
                                quest: quest,
                                defaultName: defaultName,
                              );
                            },
                      icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                      label: Text(S.current.bond_export_local_team),
                    ),
                    TextButton(
                      style: kTextButtonDenseStyle,
                      onPressed: clearSvtInfo,
                      child: Text('${S.current.clear} ${S.current.servant}'),
                    ),
                    TextButton(
                      style: kTextButtonDenseStyle,
                      onPressed: clearCeInfo,
                      child: Text('${S.current.clear} ${S.current.craft_essence_short}'),
                    ),
                  ],
                ),
              ],
            ),
            TileGroup(
              header: '${S.current.general_custom} / ${S.current.bond} 15 / ${S.current.bond_limit}',
              children: [
                _buildBonusAndPreviewTable(context, results),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.favorite, size: 16, color: colors.primary),
                      const SizedBox(width: 6),
                      Text(
                        '${S.current.total} ${totalManualBond.formatSep()}',
                        style: theme.textTheme.titleSmall?.copyWith(color: colors.primary, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 20),
                      Text(
                        'COST ${formation.totalCost}/$effectiveMaxCost',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: overCost ? colors.error : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            TileGroup(
              header: '${S.current.bond_bonus} ${S.current.settings_tab_name}',
              children: [
                SimpleAccordion(
                  headerBuilder: (context, expanded) => ListTile(
                    dense: true,
                    title: Text(S.current.event),
                    subtitle: Text(
                      '${(option.enableEvent ? 1 : 0) + eventCampaignToggles.where((entry) => entry.$3).length}'
                      '/${eventCampaignToggles.length + 1}',
                    ),
                  ),
                  contentBuilder: (context) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile.adaptive(
                        dense: true,
                        title: Text(S.current.event_skill),
                        subtitle: eventSkillIds.isEmpty
                            ? null
                            : Text('${db.gameData.events[eventId]?.lShortName.l ?? eventId}'),
                        value: option.enableEvent,
                        onChanged: (v) => updateSharedInput(() => option.enableEvent = v),
                      ),
                      if (eventSkillIds.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final skillId in eventSkillIds)
                                Text.rich(
                                  SharedBuilder.textButtonSpan(
                                    context: context,
                                    text: db.gameData.baseSkills[skillId]?.lName.l ?? skillId.toString(),
                                    onTap: () => router.push(url: Routes.skillI(skillId)),
                                  ),
                                  style: const TextStyle(fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                      for (final (event, campaign, enabled) in eventCampaignToggles)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: SwitchListTile.adaptive(
                                dense: true,
                                title: Text(event.lShortName.l),
                                subtitle: Text(
                                  '${S.current.bond} ${campaign.calcType.operatorText}${campaign.value.format(percent: true, base: 10)}'
                                  '\n${strTime(event.startedAt)}~${strTime(event.endedAt)}',
                                ),
                                value: enabled,
                                onChanged: (v) =>
                                    updateSharedInput(() => (option.campaigns[event.id] ??= {})[campaign.idx] = v),
                              ),
                            ),
                            IconButton(
                              onPressed: event.routeTo,
                              icon: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                ListTile(
                  dense: true,
                  leading: Item.iconBuilder(
                    context: context,
                    item: null,
                    itemId: Items.teapotId,
                    width: 28,
                    jumpToDetail: false,
                  ),
                  title: Text(Transl.itemNames('星見のティーポット').l),
                  trailing: SegmentedButton<int>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 10)),
                    ),
                    segments: const [
                      ButtonSegment<int>(value: 1, label: Text('×1')),
                      ButtonSegment<int>(value: 2, label: Text('×2')),
                      ButtonSegment<int>(value: 3, label: Text('×3')),
                    ],
                    selected: {option.teapotTimes},
                    onSelectionChanged: (values) {
                      final v = values.firstOrNull;
                      if (v == null || v == option.teapotTimes) return;
                      setState(() => option.teapotTimes = v);
                      if (_runtime.userBacked) db.notifyUserdata();
                    },
                  ),
                ),
                SwitchListTile.adaptive(
                  dense: true,
                  value: option.frontlineBonus,
                  title: Text('${S.current.bond_bonus}: ${S.current.team_starting_member}'),
                  subtitle: Text(
                    '${Transl.funcTargetType(FuncTargetType.self).l}+20%; '
                    '[${S.current.support_servant_short}] ${Transl.funcTargetType(FuncTargetType.ptFull).l} +4%',
                  ),
                  onChanged: (v) => updateSharedInput(() => option.frontlineBonus = v),
                ),
              ],
            ),
            ..._solverSection(),
          ],
        );
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(S.current.team_bond),
        bottom: FixedHeight.tabBar(
          TabBar(
            controller: _tabController,
            tabs: [
              Tab(text: S.current.team),
              Tab(text: S.current.results),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          KeepAliveBuilder(
            builder: (context) => Column(
              children: [
                Expanded(child: inputContent),
                ValueListenableBuilder<int>(
                  valueListenable: _runtime.resultRevision,
                  builder: (context, _, child) => _buildSolveBar(),
                ),
              ],
            ),
          ),
          KeepAliveBuilder(
            builder: (context) => ValueListenableBuilder<int>(
              valueListenable: _runtime.resultRevision,
              builder: (context, _, child) => BondSolverResultsTab(
                solved: _runtime.solverResult,
                formation: formation,
                option: _runtime.resultOption ?? option,
                teapotTimes: option.teapotTimes,
                quest: _runtime.resultQuest ?? questEntity,
                runState: _runtime.runState,
                error: _runtime.solverError,
                onCancel: cancelSolve,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSolveBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _runtime.solving || !_runtime.restored || questEntity == null ? null : solve,
                icon: const Icon(Icons.auto_awesome),
                label: Text(S.current.bond_solver_solve_max_bond),
              ),
            ),
            if (_runtime.solving) ...[
              const SizedBox(width: 8),
              FilledButton(onPressed: cancelSolve, child: Text(S.current.cancel)),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _solverSection() {
    final grandRules = BondGrandRules.forQuest(questEntity);
    final standardCost = ConstData.userLevel[ConstData.maxUserLevel]?.maxCost ?? 0;
    final effectiveCost = option.maxCost ?? standardCost;
    final colors = Theme.of(context).colorScheme;
    final summaryChips = <String>[
      'COST ≤ $effectiveCost',
      '${option.maxServants.clamp(1, 6)} ${S.current.servant}',
      if (grandRules != null) '${S.current.grand_servant} ≤ ${grandRules.ownedLimit(option.maxGrandServants)}',
      if (option.favoriteSvtOnly) '${S.current.favorite} ${S.current.servant}',
      if (option.favoriteSvtEquipOnly) '${S.current.favorite} ${S.current.craft_essence_short}',
      if (option.excludedSvts.isNotEmpty || option.excludedCes.isNotEmpty)
        '${S.current.exclude} ${option.excludedSvts.length + option.excludedCes.length}',
    ];
    return [
      TileGroup(
        header: '${S.current.drop_calc_solve} · ${S.current.settings_general}',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final chip in summaryChips)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(chip, style: Theme.of(context).textTheme.labelSmall),
                  ),
              ],
            ),
          ),
          ListTile(
            dense: true,
            title: const Text('COST'),
            subtitle: Text('${Region.jp.localName} COST ${ConstData.maxUserCost} (Lv.${ConstData.maxUserLevel})'),
            trailing: TextButton(
              onPressed: () => _editNumber(
                title: 'COST',
                initial: option.maxCost ?? standardCost,
                update: (v) => option.maxCost = v == 0 ? null : v,
                hintText: '0 = ${S.current.general_default}',
              ),
              child: Text(
                option.maxCost == null
                    ? '$standardCost (${S.current.general_default})'
                    : '${option.maxCost} / $standardCost',
              ),
            ),
          ),
          ListTile(
            dense: true,
            title: Text(S.current.bond_max_servants),
            trailing: DropdownButton<int>(
              value: option.maxServants.clamp(1, 6),
              underline: const SizedBox.shrink(),
              items: [for (var n = 1; n <= 6; n++) DropdownMenuItem(value: n, child: Text('$n'))],
              onChanged: (n) {
                if (n != null) updateSharedInput(() => option.maxServants = n);
              },
            ),
          ),
          if (grandRules != null)
            ListTile(
              dense: true,
              title: Text(S.current.bond_max_grand_servants),
              trailing: DropdownButton<int>(
                value: grandRules.ownedLimit(option.maxGrandServants),
                underline: const SizedBox.shrink(),
                items: [
                  for (var count = 0; count <= grandRules.maxOwned; count++)
                    DropdownMenuItem(value: count, child: Text('$count')),
                ],
                onChanged: (count) {
                  if (count != null) updateSharedInput(() => option.maxGrandServants = count);
                },
              ),
            ),
          ListTile(
            dense: true,
            title: Text(S.current.bond_max_candidates),
            trailing: TextButton(
              onPressed: () => InputCancelOkDialog.number(
                title: '${S.current.bond_max_candidates} (1–200)',
                initValue: option.maxCandidateTeams,
                validate: (v) => v >= 1 && v <= 200,
                onSubmit: (v) => updateSharedInput(() => option.maxCandidateTeams = v),
              ).showDialog(context),
              child: Text('${option.maxCandidateTeams}'),
            ),
          ),
        ],
      ),
      TileGroup(
        header:
            '${S.current.filter} - ${S.current.servant} '
            '(${S.current.cur_account}: [${db.curUser.region.localName}] ${db.curUser.name})',
        children: [
          SwitchListTile.adaptive(
            dense: true,
            title: Text(S.current.bond_search_fixed_ascensions),
            value: option.searchFixedAscensions,
            onChanged: (v) => updateSharedInput(() => option.searchFixedAscensions = v),
          ),
          SwitchListTile.adaptive(
            dense: true,
            title: Text(S.current.favorite),
            subtitle: Text(S.current.servant),
            value: option.favoriteSvtOnly,
            onChanged: (v) => updateSharedInput(() => option.favoriteSvtOnly = v),
          ),
          ListTile(
            dense: true,
            title: Text(S.current.bond),
            trailing: TextButton(
              onPressed: () => _editNumber(
                title: '${S.current.bond}≤',
                initial: option.maxBond,
                update: (v) => option.maxBond = v,
                hintText: '0 = ${S.current.general_any}',
              ),
              child: Text(option.maxBond <= 0 ? S.current.general_any : '≤${option.maxBond}'),
            ),
          ),
          SwitchListTile.adaptive(
            dense: true,
            title: Text(S.current.bond_not_full_only),
            value: option.bondNotFullOnly,
            onChanged: (v) => updateSharedInput(() => option.bondNotFullOnly = v),
          ),
          const Divider(indent: 16, endIndent: 16),
          SwitchListTile.adaptive(
            dense: true,
            title: Text(S.current.favorite),
            subtitle: Text('${S.current.craft_essence} (${S.current.card_status_owned})'),
            value: option.favoriteSvtEquipOnly,
            onChanged: (v) => updateSharedInput(() => option.favoriteSvtEquipOnly = v),
          ),
        ],
      ),
      BondExcludedCards(
        title: '${S.current.exclude} - ${S.current.servant}',
        ids: option.excludedSvts,
        servant: true,
        onAdd: () {
          router.pushPage(
            ServantListPage(
              filterData: _excludeSvtFilter,
              onSelected: (svt) {
                if (mounted) updateSharedInput(() => option.excludedSvts.add(svt.id));
              },
            ),
          );
        },
        onRemove: (id) => updateSharedInput(() => option.excludedSvts.remove(id)),
      ),
      BondExcludedCards(
        title: '${S.current.exclude} - ${S.current.craft_essence}',
        ids: option.excludedCes,
        servant: false,
        onAdd: () {
          router.pushPage(
            CraftListPage(
              filterData: _excludeCeFilter,
              onSelected: (ce) {
                if (mounted) updateSharedInput(() => option.excludedCes.add(ce.id));
              },
            ),
          );
        },
        onRemove: (id) => updateSharedInput(() => option.excludedCes.remove(id)),
      ),
    ];
  }

  Widget _buildBonusAndPreviewTable(BuildContext context, List<SvtBondBonusResult> results) {
    final labelStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    const labelWidth = 62.0;

    Widget row(String label, List<Widget> cells) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: labelWidth,
              child: Text(label, style: labelStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            for (final cell in cells) Expanded(child: Center(child: cell)),
          ],
        ),
      );
    }

    Widget slotButton(String text, VoidCallback onTap) {
      return InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 22),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: AutoSizeText(
            text,
            maxLines: 1,
            minFontSize: 8,
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 12),
          ),
        ),
      );
    }

    final slotCount = option.svtBonus.length;
    bool isOwnedFixed(int index) {
      final deck = formation.svts.getOrNull(index);
      return deck != null && deck.svt != null && !deck.supportType.isSupport;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row('#', [for (var i = 0; i < slotCount; i++) Text('#${i + 1}', style: labelStyle)]),
          row(S.current.bond_fixed_value, [
            for (var i = 0; i < slotCount; i++)
              if (!isOwnedFixed(i))
                Text('–', style: labelStyle)
              else
                slotButton('+${option.svtBonus[i].addValue}', () {
                  InputCancelOkDialog.number(
                    title: S.current.bond_fixed_value,
                    autofocus: true,
                    initValue: option.svtBonus[i].addValue,
                    validate: (v) => v >= 0,
                    onSubmit: (value) => updateSharedInput(() => option.svtBonus[i].addValue = value),
                  ).showDialog(context);
                }),
          ]),
          row(S.current.bond_percent_rate, [
            for (var i = 0; i < slotCount; i++)
              if (!isOwnedFixed(i))
                Text('–', style: labelStyle)
              else
                slotButton('+${option.svtBonus[i].addRate.format(percent: true, base: 10)}', () {
                  InputCancelOkDialog(
                    title: S.current.bond_percent_rate,
                    autofocus: true,
                    initValue: (option.svtBonus[i].addRate / 10).format(),
                    validate: (s) {
                      final parsed = double.tryParse(s);
                      return parsed != null && (parsed * 10).round() >= 0;
                    },
                    onSubmit: (s) =>
                        updateSharedInput(() => option.svtBonus[i].addRate = (double.parse(s) * 10).round()),
                  ).showDialog(context);
                }),
          ]),
          row('${S.current.bond} 15', [
            for (var i = 0; i < slotCount; i++)
              if (!isOwnedFixed(i))
                Text('–', style: labelStyle)
              else
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  value: option.svtBonus[i].isBond15,
                  onChanged: (v) => updateSharedInput(() => option.svtBonus[i].isBond15 = v ?? false),
                ),
          ]),
          row(S.current.bond_limit, [
            for (var i = 0; i < slotCount; i++)
              if (!isOwnedFixed(i))
                Text('–', style: labelStyle)
              else
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  value: option.svtBonus[i].isBondReachLimit,
                  onChanged: (v) => updateSharedInput(() => option.svtBonus[i].isBondReachLimit = v ?? false),
                ),
          ]),
          const Divider(height: 12),
          row(S.current.bond, [for (var i = 0; i < results.length; i++) buildResult(i, results[i])]),
        ],
      ),
    );
  }

  Widget buildResult(int index, SvtBondBonusResult result) {
    final deckSvt = formation.svts.getOrNull(index);
    if (deckSvt == null || deckSvt.svt == null) return const SizedBox.shrink();
    final detail = option.svtBonus[index];
    if (deckSvt.supportType.isSupport) {
      return Text('-', style: Theme.of(context).textTheme.bodySmall);
    } else if (detail.isBondReachLimit) {
      return Text('Lv.MAX', style: Theme.of(context).textTheme.bodySmall);
    }

    Widget _row(String text, [double? textScaleFactor]) {
      return InkWell(
        onTap: () {
          Widget _param(String name, String value) {
            return ListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(name), trailing: Text(value));
          }

          SimpleConfirmDialog(
            title: Text('Params'),
            scrollable: true,
            showCancel: false,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (k, v) in <String, String>{
                  "baseValue": result.baseValue.toString(),
                  "equipAddRate": _strRate(result.equipAddRate),
                  "equipAddValue": result.equipAddValue.toString(),
                  "eventAddRate": _strRate(result.eventAddRate),
                  "eventAddValue": result.eventAddValue.toString(),
                  "customAddRate": _strRate(result.customAddRate),
                  "customAddValue": result.customAddValue.toString(),
                  "frontlineAddRate": _strRate(result.frontlineAddRate),
                }.items)
                  _param(k, v),
                kDefaultDivider,
                for (final (k, v) in <String, String>{
                  "totalAddRate": _strRate(result.totalAddRate),
                  "totalAddValue": '+${result.totalAddValue}',
                  "teapotTimes": '×${result.teapotTimes}',
                  "totalBond": result.totalBond.toString(),
                }.items)
                  _param(k, v),
              ],
            ),
          ).showDialog(context);
        },
        child: AutoSizeText(text, maxLines: 1, maxFontSize: 16, minFontSize: 2, textScaleFactor: textScaleFactor),
      );
    }

    final totalBond = result.totalBond;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [_row('+${totalBond - result.baseValue}', 0.9), _row(totalBond.toString())],
    );
  }
}
