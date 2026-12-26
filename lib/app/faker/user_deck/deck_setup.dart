import 'dart:convert';
import 'dart:math';

import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/modules/quest/breakdown/restriction.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/gamedata/quest.dart';
import 'package:chaldea/models/models.dart' show GameCardMixin, Servant;
import 'package:chaldea/models/userdata/battle.dart';
import 'package:chaldea/packages/json_viewer/json_viewer.dart';
import 'package:chaldea/packages/packages.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../modules/battle/formation/formation_card.dart';
import '../../modules/bond/bond_bonus.dart';
import '../../modules/bond/bond_rules.dart';
import '../../modules/bond/formation_bond.dart';
import '../_shared/faker_ui.dart';
import '../_shared/select_svt.dart';
import '../_shared/select_svt_equip.dart';
import '../_shared/select_user_equip.dart';
import '../enhance/svt_combine.dart';
import '../runtime.dart';
import 'deck_list.dart';

const int _kMaxDeckNameLength = 20;

class _DragSvtData {
  final DeckServantData svt;

  _DragSvtData(this.svt);
}

class _DragCEData {
  final DeckServantData svt;

  _DragCEData(this.svt);
}

typedef EventDeckRequestParam = ({int eventId, int questId, int phase, int deckNo, QuestPhase? questPhase});

class UserDeckSetupPage extends StatefulWidget {
  final FakerRuntime runtime;
  final int activeDeckId;
  final EventDeckRequestParam? eventDeckParam;
  final UserEventDeckEntity? newEventDeck;

  const UserDeckSetupPage({super.key, required this.runtime, required this.activeDeckId})
    : eventDeckParam = null,
      newEventDeck = null;
  const UserDeckSetupPage.event({
    super.key,
    required this.runtime,
    required EventDeckRequestParam this.eventDeckParam,
    this.newEventDeck,
  }) : activeDeckId = 0;

  @override
  State<UserDeckSetupPage> createState() => _UserDeckSetupPageState();
}

class _UserDeckSetupPageState extends State<UserDeckSetupPage> with FakerRuntimeStateMixin {
  @override
  late final FakerRuntime runtime = widget.runtime;

  late DeckServantEntity deckInfo;
  late final eventDeckParam = widget.eventDeckParam;
  // in mstData
  DeckServantEntity? _originalDeckInfo;
  UserDeckEntity? _userDeckEntity;
  UserEventDeckEntity? _userEventDeckEntity;

  late final bool isEventDeck = widget.activeDeckId == 0 && (eventDeckParam?.deckNo ?? 0) != 0;

  int? get maxDeckCost =>
      (eventDeckParam?.questPhase?.extraDetail?.isInfinityCost ?? 0) != 0 ? null : mstData.user?.costMax ?? 0;

  @override
  void initState() {
    super.initState();
    initData();
  }

  void initData() {
    refreshDeckInfo();
    if (_originalDeckInfo != null) {
      deckInfo = DeckServantEntity.fromJson(Map.from(jsonDecode(jsonEncode(_originalDeckInfo!))));
    } else {
      deckInfo = DeckServantEntity.empty(
        userEquipId: mstData.user?.userEquipId ?? 0,
        supportInitDeckIndex: eventDeckParam?.questPhase?.getSupportInitDeckIndex(),
      );
    }
  }

  void refreshDeckInfo() {
    if (isEventDeck) {
      final param = widget.eventDeckParam!;
      _userEventDeckEntity =
          mstData.userEventDeck[UserEventDeckEntity.createPK(param.eventId, param.deckNo)] ?? widget.newEventDeck;
      _originalDeckInfo = _userEventDeckEntity?.deckInfo;
    } else {
      _userDeckEntity = mstData.userDeck[widget.activeDeckId];
      _originalDeckInfo = _userDeckEntity?.deckInfo;
    }
  }

  @override
  Widget build(BuildContext context) {
    refreshDeckInfo();
    final eventParam = widget.eventDeckParam;
    final questPhase = eventParam?.questPhase;
    final extraDetail = questPhase?.extraDetail;
    final grandBoardDetails = [
      'ignoreSyncEquipGrand ${(extraDetail?.ignoreSyncEquipGrand ?? 0) != 0 ? '✅' : '❌'}',
      if (extraDetail?.isUseGrandBoardInitPos case final positions?) 'isUseGrandBoardInitPos [${positions.join(',')}]',
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEventDeck
              ? 'Event Deck ${eventParam?.eventId}-${eventParam?.deckNo}'
              : 'Deck ${_userDeckEntity?.deckNo ?? widget.activeDeckId} ${_userDeckEntity?.name ?? ""}',
        ),
        actions: [runtime.buildMenuButton(context)],
      ),
      body: FakerTileTheme(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  if (_userDeckEntity != null)
                    ListTile(
                      dense: true,
                      title: Text('Deck Name'),
                      trailing: TextButton(
                        onPressed: () {
                          InputCancelOkDialog(
                            title: 'Deck Name',
                            initValue: _userDeckEntity?.name,
                            maxLength: _kMaxDeckNameLength,
                            validate: isDeckNameValid,
                            onSubmit: (value) {
                              runtime.runTask(() => doDeckEditName(value));
                            },
                          ).showDialog(context);
                        },
                        child: Text(_userDeckEntity!.name),
                      ),
                    ),
                  DividerWithTitle(title: 'Original'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: FormationCard(
                      formation: BattleTeamFormationX.fromUserDeck(
                        deckInfo: _originalDeckInfo,
                        mstData: mstData,
                        questPhase: questPhase,
                      ),
                      userSvtCollections: mstData.userSvtCollection.lookup,
                      showBond: true,
                    ),
                  ),
                  DividerWithTitle(title: S.current.preview),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: FormationCard(
                      formation: BattleTeamFormationX.fromUserDeck(
                        deckInfo: deckInfo,
                        mstData: mstData,
                        questPhase: questPhase,
                      ),
                      userSvtCollections: mstData.userSvtCollection.lookup,
                      showBond: true,
                    ),
                  ),
                  DividerWithTitle(title: '${S.current.edit} (COST ${getTotalCost()}/${maxDeckCost ?? '∞'})'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      spacing: 4,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final svt in deckInfo.svts) Flexible(flex: 10, child: buildSvt(svt)),
                        Flexible(flex: 8, child: buildMasterEquip()),
                      ],
                    ),
                  ),
                  kDefaultDivider,
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () {
                          router.pushPage(JsonViewerPage(jsonDecode(jsonEncode(deckInfo))));
                        },
                        child: Text('JSON'),
                      ),
                      TextButton(
                        onPressed: () {
                          initData();
                          if (mounted) setState(() {});
                        },
                        child: Text(S.current.reset),
                      ),
                      TextButton(
                        onPressed: () {
                          for (final (index, svt) in deckInfo.svts.indexed) {
                            svt.initPos = index + 1;
                          }
                          if (mounted) setState(() {});
                        },
                        child: Text('Reset initPos'),
                      ),
                      TextButton(
                        onPressed: () {
                          router.pushPage(
                            UserDeckListPage(
                              runtime: runtime,
                              mstData: mstData,
                              onSelected: (selectedDeck) {
                                if (isEventDeck) {
                                  //
                                } else {
                                  if (selectedDeck.id == _userDeckEntity?.id) {
                                    EasyLoading.showToast('Do not select same deck');
                                    return;
                                  }
                                }
                                final _deckInfo = makeUserDeckCopy(selectedDeck).deckInfo;
                                if (_deckInfo != null) deckInfo = _deckInfo;
                                if (mounted) setState(() {});
                              },
                              enableEdit: false,
                            ),
                          );
                        },
                        child: Text('Copy from'),
                      ),
                      if (db.runtimeData.clipBoard.bondSolverTeam != null)
                        TextButton(
                          onPressed: _importBondTeam,
                          child: Text('${S.current.import_data} · ${S.current.team_bond}'),
                        ),
                    ],
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () async {
                          final option = db.curUser.formationBondOption.copy()
                            ..teamFormation = BattleTeamFormationX.fromUserDeck(
                              deckInfo: deckInfo,
                              mstData: mstData,
                              questPhase: questPhase,
                            )
                            ..quest = questPhase == null ? null : BattleQuestInfo.quest(questPhase)
                            ..svtBonus = List.generate(6, (_) => FormationBondSvtBonus());
                          await router.pushPage(FormationBondPage(option: option));
                          if (mounted) setState(() {});
                        },
                        child: Text(S.current.team_bond),
                      ),
                      TextButton(
                        onPressed: () {
                          router.pushPage(BondBonusHomePage(svts: deckServants, initialIndex: 1));
                        },
                        child: Text('${S.current.bond} Table'),
                      ),
                    ],
                  ),
                  if (questPhase != null) ...[
                    kDefaultDivider,
                    ListTile(
                      dense: true,
                      title: Text(questPhase.lNameWithChapter),
                      subtitle: Text('phase ${questPhase.phase}/${Maths.max(questPhase.phases)}'),
                      trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                      onTap: questPhase.routeTo,
                    ),
                    if (questPhase.isUseGrandBoard)
                      ListTile(
                        dense: true,
                        title: Text(S.current.grand_board_war),
                        subtitle: Text(grandBoardDetails.join(' / ')),
                      ),
                    if (questPhase.restrictions.isNotEmpty)
                      ListTile(
                        dense: true,
                        title: Text('${questPhase.restrictions.length} ${S.current.quest_restriction}'),
                        trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                        onTap: () {
                          router.pushPage(
                            QuestRestrictionPage(
                              restrictions: questPhase.restrictions,
                              questName: questPhase.lNameWithChapter,
                            ),
                          );
                        },
                      ),
                    if (questPhase.flags.isNotEmpty)
                      ListTile(
                        dense: true,
                        title: const Text('flags'),
                        subtitle: Text.rich(
                          TextSpan(
                            children: divideList([
                              for (final flag in questPhase.flags)
                                TextSpan(
                                  text: flag.name,
                                  style: flag.name.toLowerCase().contains('support')
                                      ? TextStyle(color: Colors.blue)
                                      : null,
                                ),
                            ], const TextSpan(text: ' / ')),
                          ),
                        ),
                      ),
                    if (extraDetail != null)
                      ExpansionTile(
                        initiallyExpanded: true,
                        title: const Text('script'),
                        children: [
                          JsonViewer.card(extraDetail.source, margin: const EdgeInsets.symmetric(horizontal: 8)),
                        ],
                      ),
                  ],
                ],
              ),
            ),
            kDefaultDivider,
            FakerActionBar(
              groups: [
                [
                  runtime.buildCircularProgress(context: context, padding: EdgeInsets.symmetric(horizontal: 8)),
                  isEventDeck
                      ? FilledButton.tonal(
                          onPressed: () {
                            SimpleConfirmDialog(
                              title: Text(
                                'Setup event deck ${widget.eventDeckParam?.eventId}-${widget.eventDeckParam?.deckNo}',
                              ),
                              onTapOk: () {
                                runtime.runTask(doUserEventDeckSetup);
                              },
                            ).showDialog(context);
                          },
                          child: Text('Setup'),
                        )
                      : FilledButton.tonal(
                          onPressed: () {
                            SimpleConfirmDialog(
                              title: Text('Setup deck ${_userDeckEntity?.deckNo ?? widget.activeDeckId}'),
                              onTapOk: () {
                                runtime.runTask(doUserDeckSetup);
                              },
                            ).showDialog(context);
                          },
                          child: Text('Setup'),
                        ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Owned servants of this deck, empty slots and supports skipped.
  List<Servant> get deckServants => [
    for (final deckSvt in deckInfo.svts) ?db.gameData.servantsById[mstData.userSvt[deckSvt.userSvtId]?.svtId],
  ];

  Widget buildSvt(DeckServantData deckSvt) {
    final questPhase = widget.eventDeckParam?.questPhase;
    final userSvt = mstData.userSvt[deckSvt.userSvtId];
    final grand =
        questPhase?.isUseGrandBoard == true && userSvt != null && !deckSvt.isFollowerSvt && !deckSvt.isFollowerNPC
        ? mstData.userSvtGrand.firstWhereOrNull((e) => e.userSvtId == userSvt.id)
        : null;
    final userSvtCollection = mstData.userSvtCollection[userSvt?.svtId];
    final mySvt = db.gameData.servantsById[userSvt?.svtId];
    final npc = deckSvt.npcFollowerSvtId == 0
        ? null
        : questPhase?.supportServants.firstWhereOrNull(
            (support) => support.npcSvtFollowerId == deckSvt.npcFollowerSvtId,
          );
    SupportServant? fixedSupport = questPhase?.supportServants.firstWhereOrNull(
      (e) => deckSvt.initPos != null && e.script?.eventDeckIndex == deckSvt.initPos,
    );
    // edit mode should show original data
    fixedSupport = null;

    Widget baseSvtWidget = GameCardMixin.cardIconBuilder(
      context: context,
      icon: userSvt?.icon ?? (npc ?? fixedSupport)?.svt.icon ?? Atlas.common.emptySvtIcon,
      width: 56,
      aspectRatio: 132 / 144,
      option: ImageWithTextOption(
        textAlign: TextAlign.left,
        // fontSize: 14,
        alignment: Alignment.bottomLeft,
        errorWidget: (context, url, error) => CachedImage(imageUrl: Atlas.common.unknownEnemyIcon),
      ),
      text: userSvt != null
          ? ' ◈ ${userSvtCollection?.friendshipRank}\n Lv.${userSvt.lv} NP${userSvt.treasureDeviceLv1}'
          : deckSvt.npcFollowerSvtId != 0 && npc == null
          ? ' NPC ${deckSvt.npcFollowerSvtId}'
          : null,
      onTap: deckSvt.isFollowerSvt
          ? null
          : () {
              router.pushBuilder(
                builder: (context) => SelectUserSvtPage(
                  runtime: runtime,
                  inUseUserSvtIds: deckInfo.svts.map((e) => e.userSvtId).toList(),
                  onSelected: (selectedUserSvt) {
                    if (deckSvt.userSvtId == selectedUserSvt.id) return;
                    _clearGrandEffects(deckSvt);
                    deckSvt.userSvtId = selectedUserSvt.id;
                    for (final _deckSvt in deckInfo.svts) {
                      if (_deckSvt != deckSvt && _deckSvt.userSvtId == deckSvt.userSvtId) {
                        _deckSvt.userSvtId = 0;
                        _deckSvt.userSvtEquipIds = [0];
                        _deckSvt.equipTarget2SkillChange = 0;
                      }
                    }
                    if (mounted) setState(() {});
                  },
                ),
              );
            },
    );

    baseSvtWidget = GestureDetector(
      onLongPress: () {
        void _setDeckSvt(DeckServantData newDeck) {
          final index = deckInfo.svts.indexOf(deckSvt);
          if (index < 0) {
            EasyLoading.showError('not found in deck list');
            return;
          }
          deckInfo.svts[index] = newDeck;
          if (mounted) setState(() {});
        }

        router.showDialog(
          builder: (context) => SimpleDialog(
            title: Text(mySvt?.lName.l ?? npc?.lName.l ?? fixedSupport?.lName.l ?? 'svt ${deckSvt.svtId}'),
            children: [
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading:
                    mySvt?.iconBuilder(context: context, overrideIcon: userSvt?.icon) ??
                    (npc ?? fixedSupport)?.svt.iconBuilder(context: context),
                title: Text(mySvt?.lName.l ?? (npc ?? fixedSupport)?.svt.lName.l ?? 'svt ${deckSvt.userSvtId}'),
                subtitle: Text(
                  <String>[
                    'pos ${deckSvt.id}',
                    if (mySvt != null) "mySvt ${deckSvt.userSvtId}(No.${mySvt.collectionNo})",
                    if (npc != null) "npc ${npc.npcSvtFollowerId}(No.${npc.svt.shownId})",
                    if (fixedSupport != null)
                      "fixedSupport ${fixedSupport.npcSvtFollowerId}(No.${fixedSupport.svt.shownId})",
                    if (deckSvt.isFollowerSvt) "isFollower",
                  ].join(', '),
                ),
              ),
              kDefaultDivider,
              if (grand != null)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(deckSvt.isGrandSvt() ? 'Disable Grand Servant Effects' : 'Enable Grand Servant Effects'),
                  onTap: () {
                    Navigator.pop(context);
                    if (deckSvt.isGrandSvt()) {
                      _clearGrandEffects(deckSvt);
                    } else {
                      _enableGrandEffects(deckSvt, grand);
                    }
                    if (mounted) setState(() {});
                  },
                ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(S.current.clear),
                onTap: () {
                  Navigator.pop(context);
                  _setDeckSvt(DeckServantData.user(pos: deckSvt.id, initPos: deckSvt.initPos));
                },
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text('Set Support'),
                onTap: () {
                  Navigator.pop(context);
                  _setDeckSvt(DeckServantData.support(pos: deckSvt.id, initPos: deckSvt.initPos));
                },
              ),
              if (questPhase != null && questPhase.supportServants.isNotEmpty)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text('Choose NPC'),
                  onTap: () {
                    Navigator.pop(context);
                    if (!mounted) return;
                    router.showDialog(
                      builder: (context) {
                        return SimpleDialog(
                          title: Text('Choose NPC'),
                          children: [
                            for (final support in questPhase.supportServants)
                              ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                                leading: support.svt.iconBuilder(context: context),
                                title: Text(support.lName.l),
                                subtitle: Text('npcId ${support.npcSvtFollowerId}'),
                                onTap: () {
                                  Navigator.pop(context);
                                  _setDeckSvt(
                                    DeckServantData.npc(pos: deckSvt.id, npcFollowerSvtId: support.npcSvtFollowerId),
                                  );
                                },
                              ),
                          ],
                        );
                      },
                    );
                  },
                ),
              if (userSvt != null) kDefaultDivider,
              if (userSvt != null)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text('从者强化'),
                  trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                  onTap: () {
                    Navigator.pop(context);
                    runtime.agent.user.svtCombine.baseUserSvtId = userSvt.id;
                    router.pushPage(SvtCombinePage(runtime: runtime));
                  },
                ),
            ],
          ),
        );
      },
      child: baseSvtWidget,
    );
    if (deckSvt.isFollowerSvt || deckSvt.isFollowerNPC) {
      baseSvtWidget = Stack(
        clipBehavior: Clip.none,
        children: [
          baseSvtWidget,
          Positioned(
            top: -5,
            right: -5,
            child: Opacity(
              opacity: deckSvt.isFollowerNPC ? 0.6 : 1,
              child: db.getIconImage(AssetURL.i.items(12), width: deckSvt.isFollowerNPC ? 18 : 24, aspectRatio: 1),
            ),
          ),
        ],
      );
    }

    Widget svtIcon = DragTarget<_DragSvtData>(
      builder: (context, candidateData, rejectedData) => baseSvtWidget,
      onAcceptWithDetails: (detail) {
        onDrag(detail.data.svt, deckSvt, false);
      },
    );
    svtIcon = Draggable<_DragSvtData>(data: _DragSvtData(deckSvt), feedback: svtIcon, child: svtIcon);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.start,
      spacing: 1,
      children: [
        Text.rich(TextSpan(text: deckSvt.initPos.toString()), style: Theme.of(context).textTheme.bodySmall),
        svtIcon,
        for (final index in range(max(1, deckSvt.userSvtEquipIds.length))) buildSvtEquip(deckSvt, index),
      ],
    );
  }

  void _enableGrandEffects(DeckServantData svt, UserServantGrandEntity grand) {
    svt.userSvtEquipIds = [
      grand.equipTarget1?.userSvtId ?? 0,
      grand.equipTarget2?.userSvtId ?? 0,
      grand.equipTarget3?.userSvtId ?? 0,
    ];
    svt.equipTarget2SkillChange = grand.equipTarget2SkillChange;
  }

  void _clearGrandEffects(DeckServantData svt) {
    svt.userSvtEquipIds = [svt.userSvtEquipIds.firstOrNull ?? 0];
    svt.equipTarget2SkillChange = 0;
  }

  bool _canEditEquip(DeckServantData svt) =>
      !svt.isFollowerSvt &&
      !svt.isFollowerNPC &&
      (!svt.isGrandSvt() || (eventDeckParam?.questPhase?.extraDetail?.ignoreSyncEquipGrand ?? 0) != 0);

  void _setDeckEquip(DeckServantData svt, int position, int userSvtEquipId) {
    final equipIds = svt.userSvtEquipIds;
    if (equipIds.length <= position) equipIds.fixLength(position == 0 ? 1 : max(3, position + 1), () => 0);
    equipIds[position] = userSvtEquipId;
    if (position == 1 && userSvtEquipId == 0) svt.equipTarget2SkillChange = 0;
  }

  Widget buildSvtEquip(DeckServantData deckSvt, int position) {
    if (deckSvt.userSvtEquipIds.length <= position) _setDeckEquip(deckSvt, position, 0);
    final userSvtEquip = mstData.userSvt[deckSvt.userSvtEquipIds[position]];
    final svtEquip = db.gameData.craftEssencesById[userSvtEquip?.svtId];
    final npc = deckSvt.npcFollowerSvtId == 0
        ? null
        : widget.eventDeckParam?.questPhase?.supportServants.firstWhereOrNull(
            (support) => support.npcSvtFollowerId == deckSvt.npcFollowerSvtId,
          );
    SupportServant? fixedSupport = widget.eventDeckParam?.questPhase?.supportServants.firstWhereOrNull(
      (e) => deckSvt.initPos != null && e.script?.eventDeckIndex == deckSvt.initPos,
    );
    fixedSupport = null;

    Widget baseSvtEquipWidget = GameCardMixin.cardIconBuilder(
      context: context,
      icon:
          svtEquip?.equipFace ?? (npc ?? fixedSupport)?.equips.firstOrNull?.equip.equipFace ?? Atlas.common.emptyCeIcon,
      width: 56,
      aspectRatio: 150 / 68,
      text: userSvtEquip != null
          ? [' Lv.${userSvtEquip.lv}', if (userSvtEquip.limitCount == 4) ' $kStarChar2'].join()
          : null,
      option: ImageWithTextOption(
        textAlign: TextAlign.left,
        // fontSize: 14,
        alignment: Alignment.bottomLeft,
      ),
      onTap: !_canEditEquip(deckSvt)
          ? null
          : () {
              router.pushBuilder(
                builder: (context) => SelectUserSvtEquipPage(
                  runtime: runtime,
                  inUseUserSvtIds: deckInfo.svts.expand((e) => e.userSvtEquipIds).toList(),
                  onSelected: (selectedSvtEquip) {
                    if (deckSvt.userSvtEquipIds.getOrNull(position) == selectedSvtEquip.id) return;
                    for (final svt in deckInfo.svts) {
                      if (svt.isFollowerSvt || svt.isFollowerNPC) continue;
                      final usedPosition = svt.userSvtEquipIds.indexOf(selectedSvtEquip.id);
                      if (usedPosition >= 0) {
                        EasyLoading.showInfo('CE already in use at pos ${svt.id}, equip${usedPosition + 1}');
                        return;
                      }
                    }
                    _setDeckEquip(deckSvt, position, selectedSvtEquip.id);
                    if (mounted) setState(() {});
                  },
                ),
              );
            },
    );
    if (_canEditEquip(deckSvt) && userSvtEquip != null) {
      baseSvtEquipWidget = GestureDetector(
        onLongPress: () {
          SimpleConfirmDialog(
            title: Text('Clear CE'),
            content: Text.rich(
              TextSpan(
                text: 'pos ${deckSvt.id} ',
                children: [
                  if (svtEquip != null) CenterWidgetSpan(child: svtEquip.iconBuilder(context: context, width: 24)),
                  TextSpan(text: svtEquip?.lName.l ?? 'No.${userSvtEquip.id}. '),
                  TextSpan(text: 'Lv.${userSvtEquip.lv}, limit ${userSvtEquip.limitCount}'),
                ],
              ),
            ),
            onTapOk: () {
              _setDeckEquip(deckSvt, position, 0);
              if (mounted) setState(() {});
            },
          ).showDialog(context);
        },
        child: baseSvtEquipWidget,
      );
    }
    if (position != 0 || !_canEditEquip(deckSvt)) return baseSvtEquipWidget;
    Widget svtEquipIcon = DragTarget<_DragCEData>(
      builder: (context, candidateData, rejectedData) => baseSvtEquipWidget,
      onAcceptWithDetails: (detail) {
        onDrag(detail.data.svt, deckSvt, true);
      },
    );
    svtEquipIcon = Draggable<_DragCEData>(data: _DragCEData(deckSvt), feedback: svtEquipIcon, child: svtEquipIcon);
    return svtEquipIcon;
  }

  void onDrag(DeckServantData from, DeckServantData to, bool isCE) {
    final allSvts = deckInfo.svts;

    final fromIndex = allSvts.indexOf(from), toIndex = allSvts.indexOf(to);

    if (fromIndex < 0 || toIndex < 0 || fromIndex == toIndex) return;
    final fixedPositions = <int>[
      for (final e in widget.eventDeckParam?.questPhase?.supportServants ?? const []) ?e.script?.eventDeckIndex,
    ];
    bool hasFixedSupport =
        fixedPositions.isNotEmpty && (fixedPositions.contains(from.initPos) || fixedPositions.contains(to.initPos));
    if (hasFixedSupport &&
        widget.eventDeckParam?.questPhase?.flags.contains(QuestFlag.supportSvtEditablePosition) != true) {
      return;
    }
    if (isCE) {
      if (!_canEditEquip(from) || !_canEditEquip(to)) return;
      if (from.userSvtId == 0 || to.userSvtId == 0) return;
      if (hasFixedSupport) return;
      assert(from.userSvtEquipIds.isNotEmpty && to.userSvtEquipIds.isNotEmpty);
      if (from.userSvtEquipIds.isEmpty) from.userSvtEquipIds.add(0);
      if (to.userSvtEquipIds.isEmpty) to.userSvtEquipIds.add(0);
      int fromId = from.userSvtEquipIds[0];
      int toId = to.userSvtEquipIds[0];
      from.userSvtEquipIds[0] = toId;
      to.userSvtEquipIds[0] = fromId;
    } else {
      int fromId = from.id;
      int toId = to.id;
      allSvts[fromIndex] = to..id = fromId;
      allSvts[toIndex] = from..id = toId;
    }
    if (mounted) setState(() {});
  }

  Widget buildMasterEquip() {
    final userEquip = mstData.userEquip[deckInfo.userEquipId];
    final equip = db.gameData.mysticCodes[userEquip?.equipId];
    final cost = getTotalCost(), maxCost = maxDeckCost;
    Widget child = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(' ', style: Theme.of(context).textTheme.bodySmall),
        db.getIconImage(equip?.icon, width: 56, aspectRatio: 1),
        Text("Lv.${userEquip?.lv ?? '-'}", textScaler: const TextScaler.linear(0.9)),
        Text(
          cost.toString(),
          style: TextStyle(
            color: maxCost != null && cost > maxCost
                ? Theme.of(context).colorScheme.error
                : Theme.of(context).textTheme.bodySmall?.color,
          ),
          textScaler: const TextScaler.linear(0.9),
        ),
      ],
    );
    child = InkWell(
      onTap: () {
        router.pushBuilder(
          builder: (context) => SelectUserEquipPage(
            runtime: runtime,
            inUseUserEquipId: deckInfo.userEquipId,
            onSelected: (selectedUserEquip) {
              deckInfo.userEquipId = selectedUserEquip.id;
              if (mounted) setState(() {});
            },
          ),
        );
      },
      child: child,
    );
    return child;
  }

  UserDeckEntity makeUserDeckCopy(UserDeckEntity entity) {
    final entity2 = UserDeckEntity.fromJson(Map.from(jsonDecode(jsonEncode(entity))));
    entity2.userId = 0;
    return entity2;
  }

  void _importBondTeam() {
    final team = db.runtimeData.clipBoard.bondSolverTeam;
    if (team == null) return;
    final quest = isEventDeck ? eventDeckParam?.questPhase : null;
    final noSupport = (quest?.getSupportInitDeckIndex() ?? 3) < 1;
    final forcedSupportPos =
        quest?.extraDetail?.eventDeckIndex ??
        (quest?.flags.contains(QuestFlag.supportSvtMultipleSet) == true ? 6 : null);
    final grandPositions = quest?.extraDetail?.isUseGrandBoardInitPos;
    final sourceSlots = team.formation.svts;
    final inventory = <int, List<UserServantEntity>>{};
    for (final card in mstData.userSvt) {
      inventory.putIfAbsent(card.svtId, () => []).add(card);
    }
    final originalSlots = [...?_originalDeckInfo?.svts]..sort((a, b) => a.id.compareTo(b.id));
    final originalMaxLimitBreakEquips = [
      for (final slot in originalSlots)
        if (!slot.isFollowerSvt && !slot.isFollowerNPC)
          for (final id in slot.userSvtEquipIds)
            if (mstData.userSvt[id] case final equip? when equip.limitCount == 4) equip,
    ];
    final grands = {for (final grand in mstData.userSvtGrand) grand.userSvtId: grand};
    final positions = {for (final slot in deckInfo.svts) slot.id: slot};
    final usedSvts = <int>{}, usedEquips = <int>{};
    final skipped = <String>[], warnings = <String>[];
    var usesSyncedGrand = false;
    var hasRegularSupport = false;

    void importEquip(
      DeckServantData target,
      int position,
      SvtEquipSaveData? equip,
      List<({int id, bool limitBreak})>? alternatives,
    ) {
      final id = equip?.id;
      if (equip == null || id == null || id == 0) {
        _setDeckEquip(target, position, 0);
        return;
      }
      final UserServantEntity? card;
      if (alternatives == null) {
        final currentEquipId = target.userSvtEquipIds.getOrNull(position);
        final exact = inventory[id]?.where(
          (entry) => (entry.limitCount == 4) == equip.limitBreak && !usedEquips.contains(entry.id),
        );
        card = exact?.firstWhereOrNull((entry) => entry.id == currentEquipId) ?? exact?.firstOrNull;
      } else {
        final variants = alternatives.toSet();
        bool matches(UserServantEntity entry) =>
            !usedEquips.contains(entry.id) && variants.contains((id: entry.svtId, limitBreak: entry.limitCount == 4));
        card = originalMaxLimitBreakEquips.firstWhereOrNull(matches) ?? mstData.userSvt.firstWhereOrNull(matches);
      }
      if (card != null) {
        usedEquips.add(card.id);
        _setDeckEquip(target, position, card.id);
        return;
      }
      final ce = db.gameData.craftEssencesById[id];
      final mlb = equip.limitBreak ? ' $kStarChar2' : '';
      skipped.add('#${target.id} · ${S.current.craft_essence_short} ${position + 1} · ${ce?.lName.l ?? id}$mlb');
      _setDeckEquip(target, position, 0);
    }

    DeckServantData importSlot(int index) {
      final pos = index + 1;
      final source = sourceSlots.getOrNull(index);
      final original = positions[pos];
      final initPos = original?.initPos ?? pos;
      final target = DeckServantData.user(pos: pos, initPos: initPos);
      final fixedNpcs = quest?.supportServants.where((npc) => npc.script?.eventDeckIndex == initPos).toList() ?? [];
      final fixedNpc =
          fixedNpcs.firstWhereOrNull((npc) => npc.npcSvtFollowerId == original?.npcFollowerSvtId) ??
          (fixedNpcs.length == 1 ? fixedNpcs.single : null);
      if (fixedNpcs.isNotEmpty) {
        if (source?.supportType != SupportSvtType.npc || fixedNpc == null) {
          warnings.add('#$pos · ${S.current.support_servant_forced}');
        }
        return fixedNpc == null
            ? DeckServantData.support(pos: pos, initPos: initPos)
            : DeckServantData.npc(pos: pos, initPos: initPos, npcFollowerSvtId: fixedNpc.npcSvtFollowerId);
      }
      if (!noSupport && forcedSupportPos == initPos) {
        if (source?.supportType != SupportSvtType.friend) warnings.add('#$pos · ${S.current.support_servant_forced}');
        return DeckServantData.support(pos: pos, initPos: initPos);
      }
      if (source == null) return target;
      if (source.supportType.isSupport) {
        if (!noSupport && forcedSupportPos == null) {
          if (source.supportType == SupportSvtType.friend) {
            if (isEventDeck || !hasRegularSupport) {
              hasRegularSupport = true;
              return DeckServantData.support(pos: pos, initPos: initPos);
            }
          } else {
            final npcs = quest?.supportServants.where((npc) => npc.script?.eventDeckIndex == null).toList() ?? [];
            final npc = source.svtId == null
                ? npcs.firstWhereOrNull((npc) => npc.npcSvtFollowerId == original?.npcFollowerSvtId) ??
                      (npcs.length == 1 ? npcs.single : null)
                : npcs.firstWhereOrNull(
                    (npc) => npc.svt.id == source.svtId && npc.limit.limitCount == source.limitCount,
                  );
            if (npc != null) {
              return DeckServantData.npc(pos: pos, initPos: initPos, npcFollowerSvtId: npc.npcSvtFollowerId);
            }
          }
        }
        skipped.add('#$pos · ${source.supportType.shownName}');
        return target;
      }

      final id = source.svtId;
      if (id == null || id == 0) return target;
      final svt = db.gameData.servantsById[id];
      final name = svt?.lName.l ?? '#$id';
      final grandAllowed =
          quest?.isUseGrandBoard == true && (grandPositions == null || grandPositions.contains(initPos));
      final allowedAscensions = team.allowedAscensions[index];
      final form = source.transformVal == 1 ? svt?.script?.transformInfo?.saveTransformSvt ?? svt : svt;
      final available = inventory[id]?.where((card) => !usedSvts.contains(card.id));
      final registered = source.grandSvt && grandAllowed
          ? available?.where((card) => grands.containsKey(card.id))
          : null;
      final eligible = registered?.isNotEmpty == true ? registered : available;

      int displayStage(UserServantEntity card) =>
          card.transformVal == 1 ? card.dispLimitCount2 ?? 0 : card.dispLimitCount;

      bool matchesAscension(UserServantEntity card) {
        if (allowedAscensions == null) return true;
        if (form == null || (card.transformVal ?? 0) != source.transformVal) return false;
        final limit = BondReleaseRules.limitForDisplayStage(form, displayStage(card), card.limitCount);
        return allowedAscensions.contains(limit);
      }

      final userSvt = eligible?.firstWhereOrNull(matchesAscension) ?? eligible?.firstOrNull;
      if (userSvt == null) {
        skipped.add('#$pos · ${S.current.servant} · $name');
        return target;
      }
      usedSvts.add(userSvt.id);
      target.userSvtId = userSvt.id;
      if (allowedAscensions != null && !matchesAscension(userSvt)) {
        final stage = displayStage(userSvt);
        final currentForm = userSvt.transformVal == 1 ? svt?.script?.transformInfo?.saveTransformSvt ?? svt : svt;
        final currentLimit = currentForm == null
            ? null
            : BondReleaseRules.limitForDisplayStage(currentForm, stage, userSvt.limitCount);
        final currentStage = stage > 0 ? stage : Servant.limitCountToDispLimitCount(userSvt.limitCount);
        String stageName(Servant? form, int stage, int? limit) {
          if (stage >= 10) return form?.getLimitName(stage) ?? '$stage';
          final stageLabel = '${S.current.ascension_stage_short} $stage';
          return limit == null ? stageLabel : '$stageLabel (${S.current.ascension_short} $limit)';
        }

        final allowedNames = allowedAscensions
            .map((limit) => stageName(form, Servant.limitCountToDispLimitCount(limit), limit))
            .join(' / ');
        warnings.add(
          '#$pos · $name\n'
          '${S.current.current_} ${stageName(currentForm, currentStage, currentLimit)} → '
          '${S.current.battle_change_ascension} $allowedNames',
        );
      }
      final grand = source.grandSvt && grandAllowed ? grands[userSvt.id] : null;
      if (grand != null) {
        _enableGrandEffects(target, grand);
        usesSyncedGrand |= !_canEditEquip(target);
      } else if (source.grandSvt && quest?.isUseGrandBoard == true) {
        warnings.add('#$pos · $name · ${S.current.grand_board}');
      }
      return target;
    }

    final imported = List.generate(6, importSlot);
    // Reserve registered CEs that this import cannot replace.
    for (final target in imported) {
      if (!target.isGrandSvt()) continue;
      if (_canEditEquip(target)) {
        usedEquips.add(target.userSvtEquipIds[1]);
      } else {
        usedEquips.addAll(target.userSvtEquipIds);
      }
    }
    // Reserve exact requests before matching repeatable CE slots.
    final equipChanges = <({DeckServantData target, int position, SvtEquipSaveData? equip})>[];
    for (final (index, target) in imported.indexed) {
      final source = sourceSlots.getOrNull(index);
      if (source == null || target.userSvtId == 0 || !_canEditEquip(target)) continue;
      equipChanges.add((target: target, position: 0, equip: source.equip1));
      if (target.isGrandSvt()) equipChanges.add((target: target, position: 2, equip: source.equip3));
    }
    for (final flexible in [false, true]) {
      for (final change in equipChanges) {
        final alternatives = team.equivalentEquips[(slot: change.target.id - 1, equip: change.position)];
        if ((alternatives != null) != flexible) continue;
        importEquip(change.target, change.position, change.equip, alternatives);
      }
    }
    final ownCount = imported.where((slot) => slot.userSvtId != 0).length;
    final supportCount = imported.where((slot) => slot.isFollowerSvt).length;
    final ceCount = imported.expand((slot) => slot.userSvtEquipIds).where((id) => id != 0).length;
    final requestedOwn = sourceSlots
        .where((slot) => slot != null && (slot.svtId ?? 0) != 0 && !slot.supportType.isSupport)
        .length;
    final applied = ownCount > 0 || (requestedOwn == 0 && supportCount > 0);
    if (applied) {
      setState(() => deckInfo.svts = imported);
      final maxCost = maxDeckCost;
      final cost = getTotalCost();
      if (maxCost != null && cost > maxCost) warnings.add('COST $cost/$maxCost');
      if (!isEventDeck && supportCount != 1) warnings.add('Should be only 1 support svt');
    }
    if (usesSyncedGrand) warnings.add('Grand equips use the registered loadout. Check for duplicate CEs.');
    if (applied && skipped.isEmpty && warnings.isEmpty) {
      EasyLoading.showToast(S.current.import_data_success);
    } else {
      final heading = Theme.of(context).textTheme.titleSmall;
      SimpleConfirmDialog(
        title: Text('${S.current.import_data} · ${S.current.team_bond}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              [
                '${S.current.servant} $ownCount/$requestedOwn',
                if (applied && supportCount > 0) '${S.current.support_servant_short} $supportCount',
                if (applied && ceCount > 0) '${S.current.craft_essence_short} $ceCount',
              ].join(' · '),
            ),
            if (skipped.isNotEmpty) ...[Text(S.current.failed, style: heading), Text(skipped.join('\n'))],
            if (warnings.isNotEmpty) ...[Text(S.current.warning, style: heading), Text(warnings.join('\n'))],
          ],
        ),
        showCancel: false,
        confirmText: MaterialLocalizations.of(context).closeButtonLabel,
        scrollable: true,
      ).showDialog(context);
    }
  }

  void _checkDuplicateEquips() {
    final equippedAt = <int, String>{};
    for (final svt in deckInfo.svts) {
      if (svt.isFollowerSvt || svt.isFollowerNPC) continue;
      for (final (index, equipId) in svt.userSvtEquipIds.indexed) {
        if (equipId == 0) continue;
        final location = 'pos ${svt.id}, equip${index + 1}';
        final previous = equippedAt[equipId];
        if (previous != null) throw SilentException('Duplicate CE at $previous and $location');
        equippedAt[equipId] = location;
      }
    }
  }

  Future<void> doUserDeckSetup() async {
    refreshDeckInfo();
    final userDeckEntity = _userDeckEntity == null ? null : makeUserDeckCopy(_userDeckEntity!);
    if (widget.activeDeckId == 0 || userDeckEntity == null || userDeckEntity.id == 0 || deckInfo.svts.isEmpty) {
      throw SilentException('No user deck');
    }
    if (deckInfo.waveSvts.isNotEmpty) {
      throw SilentException('waveSvts not supported');
    }
    for (final (index, svt) in deckInfo.svts.sublist(0, 3).indexed) {
      if (!svt.isFollowerSvt && svt.userSvtId == 0) {
        throw SilentException('Frontline svt must exist: pos ${index + 1}');
      }
    }
    if (deckInfo.svts.where((e) => e.isFollowerSvt).length != 1) {
      throw SilentException('Should be only 1 support svt');
    }
    for (final (index, svt) in deckInfo.svts.indexed) {
      if (svt.id != index + 1) {
        throw SilentException('pos=${index + 1} id=${svt.id} not equal');
      }
    }
    _checkTotalCost();
    final newUserDeck = userDeckEntity..deckInfo = deckInfo;
    _checkDuplicateEquips();
    await runtime.agent.deckSetup(activeDeckId: widget.activeDeckId, userDeck: newUserDeck);
    initData();
    if (mounted) setState(() {});
  }

  Future<void> doUserEventDeckSetup() async {
    refreshDeckInfo();
    final param = widget.eventDeckParam;
    if (param == null || param.deckNo == 0) {
      throw SilentException('Invalid event deck id');
    }
    if (_userEventDeckEntity == null) {
      throw SilentException('No event deck found, init event inside game first');
    }
    if (deckInfo.svts.isEmpty) {
      throw SilentException('Empty deck svts');
    }
    if (deckInfo.waveSvts.isNotEmpty) {
      throw SilentException('waveSvts not supported');
    }
    for (final (index, svt) in deckInfo.svts.indexed) {
      if (svt.id != index + 1) {
        throw SilentException('pos=${index + 1} id=${svt.id} not equal');
      }
    }
    _checkTotalCost();
    _checkDuplicateEquips();
    // In the game client, grandSvtInfo carries changes to the account's registered loadout.
    await runtime.agent.eventDeckSetup(
      userEventDeck: null,
      deckInfo: deckInfo,
      eventId: param.eventId,
      questId: param.questId,
      phase: param.phase,
    );
    initData();
    if (mounted) setState(() {});
  }

  Future<void> doDeckEditName(String name) async {
    final deck = _userDeckEntity;
    if (deck == null) {
      throw SilentException('UserDeck is null');
    }
    if (!isDeckNameValid(name)) {
      throw SilentException('Invalid name: "$name"');
    }
    await agent.deckEditName(deckId: deck.id, deckName: name);
    initData();
    if (mounted) setState(() {});
  }

  bool isDeckNameValid(String name) {
    name = name.trim();
    if (name.isEmpty) return false;
    if (name == _userDeckEntity?.name) return false;
    if (kEmojiRegExp.hasMatch(name)) return false;
    if (name.length > _kMaxDeckNameLength) return false; // PARTY_ORGANIZATION_INPUT_DECK_NAME_EXPLANATION
    // LocalizationManager.ReplaceNameTag(name)
    return true;
  }

  void _checkTotalCost() {
    final maxCost = maxDeckCost;
    if (maxCost == null) return;
    final cost = getTotalCost();
    if (cost > maxCost) throw SilentException('COST $cost>$maxCost');
  }

  int getTotalCost() {
    int cost = 0;
    for (final deckSvt in deckInfo.svts) {
      if (deckSvt.isFollowerSvt) continue;
      final userSvt = mstData.userSvt[deckSvt.userSvtId];
      final svt = db.gameData.servantsById[userSvt?.svtId];
      if (svt != null) {
        cost += svt.getAscended(userSvt?.dispIconLimitCount ?? -1, (v) => v.overwriteCost) ?? svt.cost;
      }

      final userSvtEquip = mstData.userSvt[deckSvt.userSvtEquipIds.firstOrNull];
      final svtEquip = db.gameData.craftEssencesById[userSvtEquip?.svtId];
      if (svtEquip != null) {
        cost += svtEquip.cost;
      }
    }
    return cost;
  }
}
