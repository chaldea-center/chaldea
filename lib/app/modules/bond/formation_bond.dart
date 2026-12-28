import 'dart:async';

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
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../battle/formation/team.dart';
import '../quest/breakdown/restriction.dart';
import 'bond_rules.dart';
import 'formation_bond_calc.dart';
import 'solver/results.dart';
import 'solver/solver.dart';

/// Runtime state for the page. The persisted settings live in [FormationBondOption].
class _FormationBondRuntime {
  _FormationBondRuntime({required this.userBacked});

  final bool userBacked;
  final ValueNotifier<int> resultUpdates = ValueNotifier(0);
  bool restored = false;
  BondSolverResult? solverResult;
  QuestPhase? resultQuest;
  FormationBondOption? resultOption;
  String? solverError;
  BondSolverRunState runState = BondSolverRunState.idle;
  bool get solving => runState.isRunning;
  StreamIterator<BondSolverResult>? search;
  int searchRevision = 0;
  int lastDebugSecond = -1;

  int stopSearch() {
    final revision = ++searchRevision;
    final previous = search;
    search = null;
    unawaited(
      previous?.cancel().catchError((Object error, StackTrace stack) {
        logger.e('Could not cancel bond solver search', error, stack);
      }),
    );
    return revision;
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
  late User _user;
  FormationBondOption get option => widget.option ?? _user.formationBondOption;
  late final _FormationBondRuntime _runtime = _FormationBondRuntime(userBacked: widget.option == null);
  int _accountRevision = 0;
  Object? _restoreError;
  bool _selectingQuest = false;
  // runtime formation, converted from/to [FormationBondOption.teamFormation] on load/save
  BattleTeamSetup formation = BattleTeamSetup();
  QuestPhase? questEntity;

  // Both exclusion pickers keep a page-local filter: they must survive
  // repeated picking inside this page, but mutating the shared
  // db.runtimeData filters would leak into the servant list and team setup
  // pages, which read the same instances.
  final _excludeSvtFilter = SvtFilterData(useGrid: true);
  final _extraAllowedSvtFilter = SvtFilterData(useGrid: true);
  final _excludeCeFilter = CraftFilterData(useGrid: true)..obtain.options = {CEObtain.davinciBondBonus};

  bool _isCurrentAccount(int revision) => mounted && revision == _accountRevision;

  bool _isCurrentSearch(int revision) => mounted && revision == _runtime.searchRevision;

  void updateSharedInput(VoidCallback change, {int? accountRevision}) {
    if (!_isCurrentAccount(accountRevision ?? _accountRevision) || !_runtime.restored) return;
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
    _useAccount(db.curUser);
    if (_runtime.userBacked && option.teamFormation.svts.every((svt) => svt == null)) {
      option.teamFormation.svts[2] = SvtSaveData(supportType: SupportSvtType.friend);
    }
    if ((option.quest?.id ?? 0) == 0) {
      option.quest = BattleQuestInfo(id: 94137202, phase: 1, enemyHash: null, region: option.quest?.region);
    }
    unawaited(_restore());
  }

  void _useAccount(User user) {
    _user = user;
    option.releaseReference = BondReleaseReference.values.byName(user.region.name);
  }

  void _selectUser(User? user) {
    if (user == null || identical(user, _user)) return;
    if (_runtime.userBacked && _runtime.restored) saveData();
    _runtime.stopSearch();
    setState(() {
      _accountRevision++;
      _runtime.clearResults();
      _restoreError = null;
      _selectingQuest = false;
      _useAccount(user);
      if (_runtime.userBacked) {
        _runtime.restored = false;
      } else if (_runtime.restored) {
        // An editor opened before the switch may still hold the old slot objects.
        formation = formation.copy();
      }
      _tabController.index = 0;
    });
    if (_runtime.userBacked) unawaited(db.saveUserData());
    if (!_runtime.restored) unawaited(_restore());
  }

  /// Restore runtime formation and quest for the option captured on entry.
  /// The restore may finish after another account has been selected.
  Future<void> _restore() async {
    final revision = _accountRevision;
    final option = this.option;
    try {
      final questInfo = option.quest;
      final quest = questInfo == null || questInfo.id <= 0
          ? null
          : db.gameData.getQuestPhase(questInfo.id, questInfo.phase) ??
                await AtlasApi.questPhase(questInfo.id, questInfo.phase);
      if (!_isCurrentAccount(revision)) return;

      final saved = option.teamFormation;
      final svts = <PlayerSvtData>[];
      for (final slot in saved.svts) {
        svts.add(await PlayerSvtData.fromStoredData(slot));
        if (!_isCurrentAccount(revision)) return;
      }
      final restoredFormation = BattleTeamSetup(svts: svts)..mysticCodeData.loadStoredData(saved.mysticCode);
      setState(() {
        questEntity = quest;
        formation = restoredFormation;
        _runtime.restored = true;
      });
    } catch (error, stack) {
      if (!_isCurrentAccount(revision)) return;
      logger.e('Could not restore bond solver formation', error, stack);
      setState(() => _restoreError = error);
    }
  }

  @override
  void dispose() {
    _runtime.stopSearch();
    _runtime.resultUpdates.dispose();
    _tabController.dispose();
    if (_runtime.restored) saveData();
    if (_runtime.userBacked) unawaited(db.saveUserData());
    super.dispose();
  }

  /// Persist runtime formation/quest into the option supplied to this page.
  void saveData() {
    option.teamFormation = formation.toFormationData();
    if (questEntity != null) option.quest = BattleQuestInfo.quest(questEntity!);
  }

  Future<void> clearSvtInfo() async {
    final revision = _accountRevision;
    final confirmed = await SimpleConfirmDialog(title: Text('${S.current.clear} ${S.current.servant}'))
        .showDialog(context);
    if (confirmed != true) return;
    updateSharedInput(() {
      for (var index = 0; index < formation.svts.length; index++) {
        final slot = formation.svts[index];
        if (slot.supportType.isSupport) continue;
        slot.resetSvtInfo();
        if (index < option.svtBonus.length) option.svtBonus[index] = FormationBondSvtBonus();
      }
    }, accountRevision: revision);
  }

  Future<void> clearCeInfo() async {
    final revision = _accountRevision;
    final confirmed = await SimpleConfirmDialog(title: Text('${S.current.clear} ${S.current.craft_essence_short}'))
        .showDialog(context);
    if (confirmed != true) return;
    updateSharedInput(() {
      for (final slot in formation.svts) {
        slot.resetCeInfo();
      }
    }, accountRevision: revision);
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
    if (!_runtime.restored || _runtime.solving) return;
    final quest = questEntity;
    if (quest == null) {
      EasyLoading.showError(S.current.battle_no_quest_phase);
      return;
    }
    final revision = _runtime.stopSearch();
    try {
      if (!await _prepareFormation(revision) || !_isCurrentSearch(revision)) return;
      if (!await _validateForSolve(quest) || !_isCurrentSearch(revision)) return;

      setState(() {
        _runtime.clearResults();
        _runtime.runState = BondSolverRunState.preparing;
      });
      _tabController.animateTo(1);
      // Defer preparation until the tab transition has painted.
      await Future<void>.delayed(_tabController.animationDuration);
      if (!_isCurrentSearch(revision)) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!_isCurrentSearch(revision)) return;

      final solveFormation = formation.copy();
      final solveOption = _buildSolverRequest(quest, solveFormation);
      _runtime.resultQuest = quest;
      _runtime.resultOption = solveOption;
      if (_runtime.userBacked) {
        saveData();
        await db.saveUserData();
        if (!_isCurrentSearch(revision)) return;
      }
      _runtime.lastDebugSecond = -1;
      if (kDebugMode) debugPrint('[BondSolver] search started: quest ${quest.id}/${quest.phase}');
      final search = StreamIterator(
        FormationBondSolver.solveProgressively(
          option: solveOption,
          quest: quest,
          formation: solveFormation,
          user: _user,
          onSearchStarted: () {
            if (!_isCurrentSearch(revision)) return;
            _runtime.runState = BondSolverRunState.searching;
            _runtime.resultUpdates.value++;
          },
        ),
      );
      _runtime.search = search;
      while (await search.moveNext()) {
        if (!_isCurrentSearch(revision)) return;
        final solved = search.current;
        _runtime.solverResult = solved;
        _runtime.resultUpdates.value++;
        _runtime.logProgress(solved);
      }
      if (!_isCurrentSearch(revision)) return;
      _runtime.search = null;
      _runtime.runState = BondSolverRunState.completed;
      _runtime.resultUpdates.value++;
      if (kDebugMode) debugPrint('[BondSolver] search finished: proven=${_runtime.solverResult?.provenOptimal}');
    } catch (error, stack) {
      if (!_isCurrentSearch(revision)) return;
      _runtime.stopSearch();
      _runtime.solverError = error.toString();
      _runtime.runState = BondSolverRunState.failed;
      _runtime.resultUpdates.value++;
      logger.e('Bond solver search failed', error, stack);
      _showSearchError(error);
    }
  }

  Future<bool> _prepareFormation(int revision) async {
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
      if (confirmed != true || !_isCurrentSearch(revision)) return false;
    }
    setState(() {
      for (var p = limit; p < formation.svts.length; p++) {
        formation.svts[p] = PlayerSvtData.base();
        if (p < option.svtBonus.length) option.svtBonus[p] = FormationBondSvtBonus();
      }
    });
    await WidgetsBinding.instance.endOfFrame;
    return true;
  }

  Future<bool> _validateForSolve(QuestPhase quest) async {
    try {
      FormationBondSolver.validateFormation(option: option, formation: formation, quest: quest);
      return true;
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
    } on BondGrandLimitError {
      await SimpleConfirmDialog(
        title: Text(S.current.bond_max_grand_servants),
        content: Text(S.current.bond_fixed_grands_over_limit),
        showCancel: false,
      ).showDialog(context);
    } on BondStoryCostumeError catch (error) {
      final svt = formation.svts[error.position].dispSvt!;
      await SimpleConfirmDialog(
        title: Text(S.current.battle_change_ascension),
        content: Text('#${error.position + 1}: ${svt.lName.l} · ${svt.getLimitName(error.limitCount)}'),
        showCancel: false,
      ).showDialog(context);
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
            Text(quest.lNameWithChapter),
            const SizedBox(height: 8),
            for (final entry in quest.restrictions)
              if (entry.restriction.type == RestrictionType.individuality)
                QuestRestrictionDescriptor(restriction: entry, showReleaseHint: false),
          ],
        ),
        showCancel: false,
      ).showDialog(context);
    }
    return false;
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
    final revision = _accountRevision;
    InputCancelOkDialog.number(
      title: title,
      initValue: initial,
      validate: (v) => v >= 0,
      onSubmit: (v) => updateSharedInput(() => update(v), accountRevision: revision),
      hintText: hintText,
    ).showDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(S.current.team_bond, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [_accountDropdown()],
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
      body: _runtime.restored ? _buildTabs() : _buildRestoreStatus(),
    );
  }

  Widget _buildRestoreStatus() {
    final error = _restoreError;
    if (error == null) return const Center(child: CircularProgressIndicator());
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText('${S.current.failed}\n$error', textAlign: TextAlign.center),
            TextButton(
              onPressed: () {
                if (_restoreError == null) return;
                setState(() => _restoreError = null);
                unawaited(_restore());
              },
              child: Text(S.current.refresh),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectQuest(int? initialId) async {
    if (_selectingQuest) return;
    final revision = _accountRevision;
    setState(() => _selectingQuest = true);
    try {
      final input = await InputCancelOkDialog.number(
        title: '${S.current.quest} ID',
        initValue: initialId,
        validate: (v) => v > 0,
      ).showDialog<String>(context);
      if (input == null || !_isCurrentAccount(revision)) return;

      final id = int.parse(input);
      final quest = db.gameData.quests[id] ?? await AtlasApi.quest(id);
      if (!_isCurrentAccount(revision)) return;
      if (quest == null) {
        EasyLoading.showError(S.current.not_found);
        return;
      }
      final phase = quest.phases.length == 1
          ? quest.phases.single
          : await router.showDialog<int>(
              builder: (context) => SimpleDialog(
                title: Text(S.current.quest_phase),
                children: [
                  for (final phase in quest.phases)
                    ListTile(
                      enabled: !quest.phasesNoBattle.contains(phase),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      onTap: () => Navigator.pop(context, phase),
                      title: Text('${S.current.quest_phase} $phase'),
                    ),
                ],
              ),
            );
      if (phase == null || !quest.phases.contains(phase) || !_isCurrentAccount(revision)) return;

      final selected = db.gameData.getQuestPhase(quest.id, phase) ?? await AtlasApi.questPhase(quest.id, phase);
      if (!_isCurrentAccount(revision)) return;
      if (selected == null) {
        EasyLoading.showError(S.current.not_found);
        return;
      }
      updateSharedInput(() {
        questEntity = selected;
        option.quest = BattleQuestInfo.quest(selected);
        option.maxGrandServants = null;
      });
    } catch (error, stack) {
      if (!_isCurrentAccount(revision)) return;
      logger.e('Could not select bond solver quest', error, stack);
      EasyLoading.showError('${S.current.failed}\n$error');
    } finally {
      if (_isCurrentAccount(revision)) setState(() => _selectingQuest = false);
    }
  }

  Widget _buildQuestPicker() {
    final info = option.quest;
    final quest = questEntity ?? db.gameData.getQuestPhase(info?.id ?? 0, info?.phase);
    final metadata = quest ?? db.gameData.quests[info?.id];
    final bond = quest?.bond ?? db.gameData.questPhaseDetails[(info?.id ?? 0) * 100 + (info?.phase ?? 1)]?.bond;
    return ListTile(
      dense: true,
      title: Text('${S.current.quest} ID'),
      subtitle: Text(
        [
          metadata?.lNameWithChapter ?? '—',
          '${S.current.base_bond}: ${bond ?? '—'}',
          if (questEntity == null && (info?.id ?? 0) > 0) S.current.battle_no_quest_phase,
        ].join('\n'),
      ),
      onTap: metadata?.routeTo,
      trailing: TextButton(
        onPressed: _selectingQuest ? null : () => _selectQuest(info?.id ?? quest?.id),
        child: _selectingQuest
            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(
                quest == null
                    ? info == null
                          ? '0'
                          : '${info.id}/${info.phase}'
                    : quest.phases.length > 1
                    ? '${quest.id}/${quest.phase}'
                    : '${quest.id}',
              ),
      ),
    );
  }

  Widget _buildTabs() {
    final quest = questEntity;
    final dateEnabled = BondReleaseRules.hasClosingDate(quest);
    final eventId = quest?.logicEventId;
    final revision = _accountRevision;
    validate();
    late final eventSkillIds = option.availableBondSkillIds(quest, eventId);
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
    final inputContent = ListView(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 12),
      children: [
        TileGroup(
          header: '${S.current.quest} / ${S.current.bond}',
          footer: option.releaseReference == BondReleaseReference.questClosedAt
              ? S.current.bond_release_quest_closed_hint
              : null,
          children: [
            _buildQuestPicker(),
            ListTile(
              dense: true,
              title: Text(
                '${S.current.time}(${S.current.servant}/${S.current.craft_essence_short}/${S.current.costume})',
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
                            ? TextStyle(color: Theme.of(context).disabledColor)
                            : null,
                      ),
                    ),
                ],
                onChanged: (reference) {
                  if (reference != null) {
                    updateSharedInput(() => option.releaseReference = reference, accountRevision: revision);
                  }
                },
              ),
            ),
          ],
        ),
        TileGroup(
          header: S.current.team,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
          children: [
            TeamSetupCard(
              key: ObjectKey(_user),
              formation: formation,
              quest: quest,
              user: _user,
              playerRegion: Region.jp,
              playerSvtSource: option.favoriteSvtOnly
                  ? PreferPlayerSvtDataSource.current
                  : PreferPlayerSvtDataSource.none,
              svtInfoBuilder: (_) => null,
              ceInfoBuilder: (_, _) => null,
              onChanged: () => updateSharedInput(() {}, accountRevision: revision),
            ),
            Center(
              child: Wrap(
                crossAxisAlignment: .center,
                children: [
                  Text('${S.current.clear}  '),
                  TextButton(style: kTextButtonDenseStyle, onPressed: clearSvtInfo, child: Text(S.current.servant)),
                  TextButton(
                    style: kTextButtonDenseStyle,
                    onPressed: clearCeInfo,
                    child: Text(S.current.craft_essence_short),
                  ),
                ],
              ),
            ),
          ],
        ),
        TileGroup(
          header: '${S.current.general_custom} / ${S.current.bond} 15 / ${S.current.bond_limit}',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  for (final index in range(option.svtBonus.length))
                    Expanded(child: Center(child: buildExtraBonus(index))),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  for (final index in range(results.length))
                    Expanded(child: Center(child: buildResult(index, results[index]))),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text.rich(
                TextSpan(
                  text: '${S.current.total} ',
                  children: [
                    TextSpan(
                      text: Maths.sum(results.map((e) => e.totalBond)).toString(),
                      style: TextStyle(color: Theme.of(context).colorScheme.secondary),
                    ),
                    const TextSpan(text: '  COST '),
                    TextSpan(
                      text: option.effectiveCost(quest, formation).toString(),
                      style: TextStyle(color: Theme.of(context).colorScheme.secondary),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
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
                    subtitle: eventSkillIds.isEmpty || eventId == null || eventId == 0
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
              trailing: DropdownButton<int>(
                value: option.teapotTimes,
                items: [
                  for (final times in [1, 2, 3])
                    DropdownMenuItem(value: times, child: Text(times == 1 ? '--' : '×$times')),
                ],
                onChanged: (v) {
                  if (v == null || !_isCurrentAccount(revision)) return;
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
    return TabBarView(
      controller: _tabController,
      children: [
        KeepAliveBuilder(
          builder: (context) => Column(
            children: [
              Expanded(child: inputContent),
              ValueListenableBuilder<int>(
                valueListenable: _runtime.resultUpdates,
                builder: (context, _, child) => _buildSolveBar(),
              ),
            ],
          ),
        ),
        KeepAliveBuilder(
          builder: (context) => ValueListenableBuilder<int>(
            valueListenable: _runtime.resultUpdates,
            builder: (context, _, child) => BondSolverResultsTab(
              solved: _runtime.solverResult,
              formation: formation,
              user: _user,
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
    );
  }

  Widget _accountDropdown() => db.onUserData((context, _) {
    final users = db.userData.users;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: DropdownButton<User>(
        value: users.contains(_user) ? _user : null,
        underline: const SizedBox.shrink(),
        items: [
          for (final user in users)
            DropdownMenuItem(
              value: user,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 136),
                child: Text('[${user.region.localName}] ${user.name}', overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
        onChanged: _selectUser,
      ),
    );
  });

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
    final revision = _accountRevision;
    final grandRules = BondGrandRules.forQuest(questEntity);
    final standardCost = ConstData.userLevel[ConstData.maxUserLevel]?.maxCost ?? 0;
    return [
      Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        margin: const EdgeInsets.fromLTRB(8, 12, 8, 4),
        child: ListTile(
          dense: true,
          leading: Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.onSecondaryContainer),
          title: Text(S.current.drop_calc_solve),
          subtitle: const Text('Limits and filters'),
        ),
      ),
      TileGroup(
        header: S.current.settings_general,
        children: [
          ListTile(
            dense: true,
            title: const Text('COST'),
            subtitle: Text('${Region.jp.localName} COST ${ConstData.maxUserCost} (Lv.${ConstData.maxUserLevel})'),
            trailing: TextButton(
              onPressed: () => _editNumber(
                title: 'Max COST',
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
              items: [for (var n = 1; n <= 6; n++) DropdownMenuItem(value: n, child: Text('$n'))],
              onChanged: (n) {
                if (n != null) updateSharedInput(() => option.maxServants = n, accountRevision: revision);
              },
            ),
          ),
          if (grandRules != null)
            ListTile(
              dense: true,
              title: Text(S.current.bond_max_grand_servants),
              trailing: DropdownButton<int>(
                value: grandRules.ownedLimit(option.maxGrandServants),
                items: [
                  for (var count = 0; count <= grandRules.maxOwned; count++)
                    DropdownMenuItem(value: count, child: Text('$count')),
                ],
                onChanged: (count) {
                  if (count != null) {
                    updateSharedInput(() => option.maxGrandServants = count, accountRevision: revision);
                  }
                },
              ),
            ),
        ],
      ),
      TileGroup(
        header: '${S.current.filter} - ${S.current.servant}',
        children: [
          SwitchListTile.adaptive(
            dense: true,
            title: Text(S.current.bond_search_fixed_ascensions),
            subtitle: Text(
              option.searchFixedAscensions
                  ? S.current.bond_search_fixed_ascensions_on_hint
                  : S.current.bond_search_fixed_ascensions_off_hint,
            ),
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
            subtitle: Text('0 = ${S.current.general_any}'),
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
              user: _user,
              onSelected: (svt) => updateSharedInput(() => option.excludedSvts.add(svt.id), accountRevision: revision),
            ),
          );
        },
        onRemove: (id) => updateSharedInput(() => option.excludedSvts.remove(id), accountRevision: revision),
      ),
      BondExcludedCards(
        title: S.current.bond_solver_extra_allowed_svts,
        ids: option.extraAllowedSvts,
        servant: true,
        onAdd: () {
          router.pushPage(
            ServantListPage(
              filterData: _extraAllowedSvtFilter,
              user: _user,
              onSelected: (svt) =>
                  updateSharedInput(() => option.extraAllowedSvts.add(svt.id), accountRevision: revision),
            ),
          );
        },
        onRemove: (id) => updateSharedInput(() => option.extraAllowedSvts.remove(id), accountRevision: revision),
      ),
      BondExcludedCards(
        title: '${S.current.exclude} - ${S.current.craft_essence}',
        ids: option.excludedCes,
        servant: false,
        onAdd: () {
          router.pushPage(
            CraftListPage(
              filterData: _excludeCeFilter,
              user: _user,
              onSelected: (ce) => updateSharedInput(() => option.excludedCes.add(ce.id), accountRevision: revision),
            ),
          );
        },
        onRemove: (id) => updateSharedInput(() => option.excludedCes.remove(id), accountRevision: revision),
      ),
    ];
  }

  Widget buildExtraBonus(int index) {
    final deckSvt = formation.svts.getOrNull(index);
    if (deckSvt == null || deckSvt.svt == null || deckSvt.supportType.isSupport) return const SizedBox.shrink();
    final detail = option.svtBonus[index];
    final revision = _accountRevision;

    Widget _textButton(String text, VoidCallback onTap) {
      Widget child = InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: 18),
          padding: EdgeInsets.symmetric(vertical: 2),
          child: AutoSizeText(
            text,
            maxLines: 1,
            minFontSize: 2,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      );
      return child;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        _textButton('+${detail.addValue}', () {
          InputCancelOkDialog.number(
            title: 'Bond Add Value',
            autofocus: true,
            initValue: detail.addValue,
            validate: (v) => v >= 0,
            onSubmit: (value) => updateSharedInput(() => detail.addValue = value, accountRevision: revision),
          ).showDialog(context);
        }),
        _textButton('+${detail.addRate.format(percent: true, base: 10)}', () {
          InputCancelOkDialog(
            title: 'Bond Add Percent(%)',
            autofocus: true,
            initValue: (detail.addValue / 10).format(),
            validate: (s) => (double.parse(s) * 10).toInt() >= 0,
            onSubmit: (s) =>
                updateSharedInput(() => detail.addRate = (double.parse(s) * 10).toInt(), accountRevision: revision),
          ).showDialog(context);
        }),
        Checkbox(
          visualDensity: VisualDensity.compact,
          value: detail.isBond15,
          onChanged: (v) => updateSharedInput(() => detail.isBond15 = v!),
        ),
        Checkbox(
          visualDensity: VisualDensity.compact,
          value: detail.isBondReachLimit,
          onChanged: (v) => updateSharedInput(() => detail.isBondReachLimit = v!),
        ),
      ],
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
