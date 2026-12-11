import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:image/image.dart' as img_lib;
import 'package:tuple/tuple.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/battle/models/battle.dart';
import 'package:chaldea/app/battle/utils/battle_logger.dart';
import 'package:chaldea/app/battle/utils/battle_utils.dart';
import 'package:chaldea/app/modules/common/builders.dart';
import 'package:chaldea/app/modules/common/misc.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/app_info.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/screenshot.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../quest/quest_card.dart';
import '../formation/formation_card.dart';
import 'svt_detail.dart';

class BattleRecorderPanel extends StatefulWidget {
  final BattleData? battleData;
  final List<BattleRecord>? records;
  final QuestPhase? quest;
  final BattleOptions? options;
  final BattleTeamSetup? team;
  final bool initShowTeam;
  final bool initShowQuest;
  const BattleRecorderPanel({
    super.key,
    this.battleData,
    this.records,
    this.quest,
    this.options,
    this.team,
    this.initShowTeam = false,
    this.initShowQuest = false,
  });

  @override
  State<BattleRecorderPanel> createState() => _BattleRecorderPanelState();
}

class _BattleRecorderPanelState extends State<BattleRecorderPanel> {
  bool showDetail = false;
  late bool showQuest = widget.initShowQuest;
  late bool showTeam = widget.initShowTeam;
  bool get showTwoColumn => db.settings.battleSim.recordShowTwoColumn;

  final controller = ScreenshotController();

  @override
  Widget build(BuildContext context) {
    // one column: max width 640
    // two columns: fixed at 512*2=1024
    Widget panel = DecoratedBox(
      decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor),
      child: BattleRecorderPanelBase(
        battleData: widget.battleData,
        records: widget.records,
        showDetail: showDetail,
        quest: showQuest ? widget.quest : null,
        options: widget.options,
        team: showTeam ? widget.team : null,
        showTwoColumn: showTwoColumn,
      ),
    );
    if (showTwoColumn) {
      panel = FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(width: 1024, child: panel),
      );
    } else {
      panel = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: panel);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        buildActions(),
        Screenshot(controller: controller, child: panel),
        if ((widget.records ?? widget.battleData?.recorder.records)?.any((e) => e is BattleAttackRecord) == true)
          SFooter.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: 'DMG',
                  style: TextStyle(color: Colors.red),
                ),
                const TextSpan(text: '/'),
                const TextSpan(
                  text: 'NP',
                  style: TextStyle(color: Colors.blue),
                ),
                const TextSpan(text: '/'),
                const TextSpan(
                  text: 'Star',
                  style: TextStyle(color: Colors.green),
                ),
                const TextSpan(text: ': '),
                TextSpan(text: S.current.damage_recorder_param_hint),
              ],
            ),
          ),
      ],
    );
  }

  Widget buildActions() {
    return Row(
      children: [
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            S.current.battle_records,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(decoration: TextDecoration.underline),
            // textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          onPressed: () {
            setState(() {
              db.settings.battleSim.recordShowTwoColumn = !showTwoColumn;
            });
          },
          icon: const FaIcon(FontAwesomeIcons.tableColumns, size: 16),
          color: showTwoColumn ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor,
          tooltip: 'Two Columns',
          visualDensity: VisualDensity.standard,
        ),
        if (widget.quest != null)
          IconButton(
            onPressed: () {
              setState(() {
                showQuest = !showQuest;
              });
            },
            icon: const FaIcon(FontAwesomeIcons.dragon, size: 16),
            color: showQuest ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor,
            tooltip: 'Show Quest',
            visualDensity: VisualDensity.standard,
          ),
        if (widget.team != null)
          IconButton(
            onPressed: () {
              setState(() {
                showTeam = !showTeam;
              });
            },
            icon: const Icon(Icons.groups_3),
            color: showTeam ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor,
            tooltip: 'Show Team',
            visualDensity: VisualDensity.standard,
          ),
        IconButton(
          onPressed: () {
            setState(() {
              showDetail = !showDetail;
            });
          },
          icon: const Icon(Icons.text_fields),
          color: showDetail ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor,
          tooltip: 'Show svt/skill name',
          visualDensity: VisualDensity.standard,
        ),
        IconButton(
          onPressed: onTapScreenshot,
          icon: const Icon(Icons.camera_alt),
          tooltip: S.current.screenshots,
          color: Theme.of(context).colorScheme.primary,
          visualDensity: VisualDensity.standard,
        ),
      ],
    );
  }

  Future<void> onTapScreenshot() async {
    showDialog(
      context: context,
      useRootNavigator: false,
      builder: (context) {
        return SimpleDialog(
          title: Text(S.current.screenshots),
          children: [
            SimpleDialogOption(
              onPressed: () async {
                showQuest = true;
                showTeam = true;
                showDetail = true;
                if (mounted) setState(() {});
                Navigator.pop(context);
                EasyLoading.show();
                // in case image is evicted from memory and needs reload
                await Future.delayed(const Duration(milliseconds: 500));
                SchedulerBinding.instance.addPostFrameCallback((timeStamp) {
                  doScreenshot();
                });
              },
              padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 24.0),
              child: Text(S.current.recorder_screenshot_full_view),
            ),
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                doScreenshot();
              },
              padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 24.0),
              child: Text(S.current.recorder_screenshot_current_view),
            ),
            kIndentDivider,
            StatefulBuilder(
              builder: (context, update) {
                return ListTileTheme.merge(
                  minLeadingWidth: 24,
                  child: CheckboxListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    // materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    title: const Text("Compress to JPG"),
                    subtitle: PlatformU.supportCopyImage ? const Text("Only for save, don't check for copy") : null,
                    value: db.settings.battleSim.recordScreenshotJpg,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (v) {
                      db.settings.battleSim.recordScreenshotJpg = v!;
                      update(() {});
                    },
                  ),
                );
              },
            ),
            StatefulBuilder(
              builder: (context, update) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(start: 24),
                  child: SliderWithPrefix(
                    titled: true,
                    label: S.current.resolution,
                    min: 10,
                    max: 30,
                    value: db.settings.battleSim.recordScreenshotRatio.clamp(10, 30),
                    valueFormatter: (v) => '×${v / 10}',
                    onChange: (v) {
                      db.settings.battleSim.recordScreenshotRatio = v.round();
                      update(() {});
                    },
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> doScreenshot() async {
    if (!mounted) {
      EasyLoading.dismiss();
      return;
    }
    if (!EasyLoading.isShow) EasyLoading.show();
    try {
      final box = context.findRenderObject() as RenderBox?;
      double ratio = db.settings.battleSim.recordScreenshotRatio / 10;
      ratio = ratio.clamp(1.0, 3.0);
      if (showTwoColumn && box != null && box.hasSize) {
        final width = box.size.width;
        if (width < 1024 && width > 0) {
          ratio *= 1024 / width;
        }
      }
      Uint8List? data = await controller.capture(pixelRatio: ratio * MediaQuery.of(context).devicePixelRatio);
      if (data == null) {
        EasyLoading.showError('Something went wrong.');
        return;
      }
      EasyLoading.dismiss();
      if (!mounted) return;
      bool useJpg = false;
      if (db.settings.battleSim.recordScreenshotJpg) {
        try {
          data = img_lib.encodeJpg(img_lib.decodePng(data)!, quality: 70);
          useJpg = true;
        } catch (e) {
          useJpg = false;
          print(e);
        }
      }

      final quest = widget.battleData?.niceQuest;
      final t = DateTime.now();
      String fn = [t.month, t.day, t.hour, t.minute, t.second].map((e) => e.toString().padLeft(2, '0')).join('_');
      fn = "battle_log_${quest?.id}_${quest?.phase}_$fn.${useJpg ? 'jpg' : 'png'}";

      ImageActions.showSaveShare(context: context, data: data, destFp: joinPaths(db.paths.downloadDir, fn));
    } catch (e) {
      EasyLoading.showError(e.toString());
    }
  }
}

/// One unit of the column layout: a panel element, one record, or a merged run of same-kind group records.
class _SplitItem {
  final double estimatedHeight;
  final Widget widget;
  final RecordBreakMode breakMode;

  /// Wave headers and standalone panel elements start a card; other items continue one.
  final bool startsCard;

  /// Standalone elements (quest/team/options cards, footer) already carry their own surface.
  final bool wrapInCard;

  const _SplitItem({
    required this.estimatedHeight,
    required this.widget,
    required this.breakMode,
    required this.startsCard,
    this.wrapInCard = false,
  });

  bool get canBeLastInColumn => breakMode != RecordBreakMode.bindNext;
}

class BattleRecorderPanelBase extends StatelessWidget {
  final BattleData? battleData;
  final List<BattleRecord>? records;
  final QuestPhase? quest;
  final BattleOptions? options;
  final BattleTeamSetup? team;
  final bool showDetail;
  final bool showTwoColumn;

  const BattleRecorderPanelBase({
    super.key,
    this.battleData,
    this.records,
    this.quest,
    this.options,
    this.team,
    required this.showDetail,
    required this.showTwoColumn,
  });

  @override
  Widget build(BuildContext context) {
    final items = buildSplitItems(context);
    if (showTwoColumn) {
      final splitIndex = findSplitIndex(items, hasTrailingFooter: battleData?.isBattleWin == true);
      if (splitIndex != null) {
        final leftItems = items.sublist(0, splitIndex);
        final rightItems = items.sublist(splitIndex);
        final cutTop = rightItems.isNotEmpty && !rightItems.first.startsCard;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: renderRuns(leftItems, cutBottom: cutTop),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: renderRuns(rightItems, cutTop: cutTop),
              ),
            ),
          ],
        );
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: renderRuns(items),
    );
  }

  List<_SplitItem> buildSplitItems(BuildContext context) {
    final items = <_SplitItem>[
      if (battleData?.niceQuest?.isLaplaceSharable == false)
        _SplitItem(
          estimatedHeight: 10,
          widget: createCard(
            Text(S.current.laplace_quest_complex_ai_hint, style: Theme.of(context).textTheme.bodySmall),
          ),
          breakMode: RecordBreakMode.free,
          startsCard: true,
        ),
      if (quest != null)
        _SplitItem(estimatedHeight: 308.0, widget: getQuest(quest!), breakMode: RecordBreakMode.free, startsCard: true),
      if (team != null)
        _SplitItem(
          estimatedHeight: 115.0,
          widget: getTeam(context, team!),
          breakMode: RecordBreakMode.free,
          startsCard: true,
        ),
      if (options != null) getOptions(context, options!),
    ];

    final records = this.records ?? battleData?.recorder.records ?? [];
    final justStarted =
        records.length == 2 && records[0] is BattleProgressWaveRecord && records[1] is BattleProgressTurnRecord;
    if (!justStarted) {
      List<(double, Widget)> groupChildren = [];
      RecordBreakMode? groupKind;
      List<BattleErrorMessageRecord> pendingErrors = [];

      void flushGroup() {
        if (groupChildren.isEmpty) return;
        items.add(
          _SplitItem(
            estimatedHeight: Maths.sum(groupChildren.map((e) => e.$1)),
            widget: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: groupChildren.map((e) => e.$2).toList(),
            ),
            breakMode: groupKind!,
            startsCard: false,
            wrapInCard: true,
          ),
        );
        groupChildren = [];
        groupKind = null;
      }

      void flushErrors({RecordBreakMode? nextMode}) {
        if (pendingErrors.isEmpty) return;
        final errors = pendingErrors;
        pendingErrors = [];
        final height = errors.first.estimatedHeight;
        final widget = buildErrorGroup(context, errors);
        if (groupKind == nextMode && groupKind != null) {
          groupChildren.add((height, widget));
          return;
        }
        flushGroup();
        items.add(
          _SplitItem(
            estimatedHeight: height,
            widget: widget,
            breakMode: errors.first.breakMode,
            startsCard: false,
            wrapInCard: true,
          ),
        );
      }

      for (final record in records) {
        if (record is BattleErrorMessageRecord) {
          pendingErrors.add(record);
          continue;
        }
        final child = buildRecordWidget(context, record);
        if (child == null) continue;
        final mode = record.breakMode;
        // Hidden records do not interrupt a run of visible errors.
        flushErrors(nextMode: mode);
        if (mode == RecordBreakMode.groupSkill || mode == RecordBreakMode.groupAttack) {
          if (groupKind != null && groupKind != mode) flushGroup();
          groupKind ??= mode;
          groupChildren.add(child);
          continue;
        }
        flushGroup();
        items.add(
          _SplitItem(
            estimatedHeight: child.$1,
            widget: child.$2,
            breakMode: mode,
            startsCard: record is BattleProgressWaveRecord,
            wrapInCard: true,
          ),
        );
      }
      flushErrors();
      flushGroup();
    }

    if (battleData?.isBattleWin == true) {
      items.add(
        _SplitItem(
          estimatedHeight: 21,
          widget: Center(
            child: Text(
              'Created by Chaldea App v${AppInfo.versionString}'
              '\n${HostsX.appHost}/laplace',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
          breakMode: RecordBreakMode.free,
          startsCard: true,
        ),
      );
    }
    return items;
  }

  /// Null when the record is not displayed.
  (double, Widget)? buildRecordWidget(BuildContext context, BattleRecord record) {
    switch (record) {
      case BattleProgressWaveRecord r:
        return (
          r.estimatedHeight,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: Text('${S.current.quest_wave} ${r.wave}', style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
        );
      case BattleProgressTurnRecord r:
        return (
          r.estimatedHeight,
          Center(child: Text('${S.current.battle_turn} ${r.turn}', style: Theme.of(context).textTheme.titleSmall)),
        );
      case BattleSkipWaveRecord r:
        return (
          r.estimatedHeight,
          Text(
            'Skip Wave ${r.wave}',
            style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.bold),
            textScaler: const TextScaler.linear(1.2),
          ),
        );
      case BattleSkillRecord r:
        return (r.estimatedHeight, buildSkillLog(context, r));
      case BattleOrderChangeRecord r:
        return (
          r.estimatedHeight,
          prefixIndicator(
            context,
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Order Change',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const TextSpan(text: ': '),
                  ...drawSvt(context, r.onField),
                  const TextSpan(text: '⇄ '),
                  ...drawSvt(context, r.backup),
                ],
              ),
            ),
          ),
        );
      case BattleAttacksInitiationRecord r:
        return (
          r.estimatedHeight,
          prefixIndicator(
            context,
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: S.current.battle_attack,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const TextSpan(text: ': '),
                  if (r.attacks.isEmpty) TextSpan(text: S.current.skip_current_turn),
                  for (final attack in r.attacks) ...drawSvt(context, attack.actor, attack.cardData),
                ],
              ),
            ),
            color: Colors.red,
            top: r.attacks.isEmpty ? 8 : null,
          ),
        );
      case BattleAttackRecord r:
        return (r.estimatedHeight, _AttackDetailWidget(record: r, battleData: battleData));
      case BattleInstantDeathRecord r:
        return (r.estimatedHeight, _InstantDeathDetailWidget(record: r, battleData: battleData));
      case BattleMessageRecord r:
        Widget child = Text.rich(
          TextSpan(
            children: [
              TextSpan(text: r.message, style: r.style),
              if (r.target != null) ...[const TextSpan(text: ': '), ...drawSvt(context, r.target!)],
            ],
          ),
          textAlign: r.textAlign,
        );
        if (r.showIndicator) {
          child = prefixIndicator(context, child, top: 8);
        }
        if (r.alignment != null) {
          child = Align(alignment: r.alignment!, child: child);
        }
        return (r.estimatedHeight, child);
      case BattleErrorMessageRecord _:
      case BattleSkillActivationRecord _:
      case BattleLossHpRecord _:
      case BattleReduceHpRecord _:
        return null;
    }
  }

  Widget buildErrorGroup(BuildContext context, List<BattleErrorMessageRecord> errors) {
    final title = '${S.current.error} ×${errors.length}';
    final color = Theme.of(context).colorScheme.error;
    String formatError(BattleErrorMessageRecord error) => '${error.message} · ${error.label} #${error.id}';
    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 480,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: errors.length,
                itemBuilder: (context, index) => SelectableText(formatError(errors[index])),
                separatorBuilder: (context, index) => const Divider(),
              ),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(S.current.ok))],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: color, size: 16),
            const SizedBox(width: 4),
            Text(
              title,
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(formatError(errors.first), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
  }

  /// Null when no valid split exists; ties prefer a wave-card boundary.
  int? findSplitIndex(List<_SplitItem> items, {required bool hasTrailingFooter}) {
    final n = items.length;
    if (n < 2) return null;
    final prefixHeights = List<double>.filled(n + 1, 0.0);
    for (int i = 0; i < n; i++) {
      prefixHeights[i + 1] = prefixHeights[i] + items[i].estimatedHeight;
    }
    final totalHeight = prefixHeights[n];
    const eps = 1e-6;
    int? bestIndex;
    double bestDelta = 0;
    bool bestCutsCard = false;
    for (int i = 1; i < n; i++) {
      if (!items[i - 1].canBeLastInColumn) continue;
      // don't leave the right column with only the footer
      if (hasTrailingFooter && i >= n - 1) continue;
      final delta = (2 * prefixHeights[i] - totalHeight).abs();
      final cutsCard = !items[i].startsCard;
      if (bestIndex == null ||
          delta < bestDelta - eps ||
          (delta <= bestDelta + eps && cutsCard != bestCutsCard && !cutsCard)) {
        bestIndex = i;
        bestDelta = delta;
        bestCutsCard = cutsCard;
      }
    }
    return bestIndex;
  }

  /// [cutTop]/[cutBottom] square off the edges where the column break cuts through a card.
  List<Widget> renderRuns(List<_SplitItem> items, {bool cutTop = false, bool cutBottom = false}) {
    final widgets = <Widget>[];
    int i = 0;
    while (i < items.length) {
      final start = i;
      while (i + 1 < items.length && !items[i + 1].startsCard) {
        i++;
      }
      final run = items.sublist(start, i + 1);
      final isFirst = start == 0;
      final isLast = i == items.length - 1;
      if (run.first.wrapInCard) {
        widgets.add(
          createCard(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: run.map((e) => e.widget).toList(),
            ),
            cutTop: cutTop && isFirst,
            cutBottom: cutBottom && isLast,
          ),
        );
      } else {
        widgets.addAll(run.map((e) => e.widget));
      }
      i++;
    }
    return widgets;
  }

  Widget prefixIndicator(BuildContext context, Widget child, {Color? color, double? top}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: top ?? 14),
          child: Icon(Icons.circle, color: color ?? Colors.green, size: 8),
        ),
        const SizedBox(width: 4),
        Flexible(child: child),
      ],
    );
  }

  Widget buildSkillLog(BuildContext context, BattleSkillRecord record) {
    final actor = record.activator;
    final skill = record.skill;
    List<InlineSpan> spans = [const CenterWidgetSpan(child: SizedBox(height: 32, width: 1))];
    if (record.prefix != null) {
      spans.add(TextSpan(text: record.prefix));
    }
    if (actor != null) {
      spans.addAll(drawSvt(context, actor));
    }
    final pskill = skill.skill;
    String? prefix;
    switch (record.skill.type) {
      case SkillInfoType.masterEquip:
        prefix = S.current.mystic_code;
        break;
      case SkillInfoType.commandSpell:
        prefix = S.current.command_spell;
        break;
      case SkillInfoType.custom:
        prefix = S.current.general_custom;
        break;
      default:
        break;
    }
    spans.addAll([
      if (record.skill.type == SkillInfoType.commandSpell)
        CenterWidgetSpan(child: CachedImage(imageUrl: AssetURL.i.buffIcon(387), width: 18, height: 18)),
      if (prefix != null) TextSpan(text: '$prefix: '),
      TextSpan(text: '${S.current.skill} '),
      if (skill.skillNum > 0) TextSpan(text: '${skill.skillNum} ', style: kMonoStyle),
      if (pskill?.icon != null)
        CenterWidgetSpan(
          child: db.getIconImage(
            pskill!.icon,
            height: 18,
            aspectRatio: 1,
            onTap: pskill.routeTo,
            padding: const EdgeInsets.symmetric(vertical: 7),
            placeholder: (context) => CachedImage(imageUrl: Atlas.common.unknownEnemyIcon),
          ),
        ),
      if (pskill != null &&
          (pskill.icon == null ||
              showDetail ||
              !const [SkillInfoType.svtSelf, SkillInfoType.masterEquip].contains(record.skill.type)))
        SharedBuilder.textButtonSpan(
          context: context,
          text: '${pskill.lName.l} ',
          onTap: pskill.routeTo,
          style: (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      if (skill.skillLv != 0 && showDetail) TextSpan(text: 'Lv.${skill.skillLv} '),
    ]);
    if (pskill != null) {
      final target = findSkillTarget(pskill, record.fromPlayer, record.targetPlayerSvt, record.targetEnemySvt);
      if (target != null) {
        spans.add(TextSpan(text: '  ${S.current.target}: '));
        spans.addAll(drawSvt(context, target));
      }
    }
    List<InlineSpan> paramSpans = [];
    final transl = Transl.miscScope('SelectAddInfo');
    if (record.param.selectAddIndex != null) {
      final selectAddIndex = record.param.selectAddIndex!;
      final btn = pskill?.script?.SelectAddInfo?.getOrNull(skill.skillLv - 1)?.btn.getOrNull(selectAddIndex);
      paramSpans.add(
        btn == null ? TextSpan(text: '${transl('Option').l} ${selectAddIndex + 1} ') : btn.buildSpan(selectAddIndex),
      );
    }
    paramSpans.addAll(record.param.actSetDescriptions.map((description) => TextSpan(text: description)));
    if (paramSpans.isNotEmpty) {
      spans.addAll([
        const TextSpan(text: '  ('),
        ...divideList(paramSpans, const TextSpan(text: ', ')),
        const TextSpan(text: ')'),
      ]);
    }
    return prefixIndicator(context, Text.rich(TextSpan(children: spans)));
  }

  List<InlineSpan> drawSvt(BuildContext context, BattleServantData svt, [CommandCardData? card]) {
    final TextStyle? style = svt.isEnemy ? const TextStyle(fontStyle: FontStyle.italic) : null;

    return <InlineSpan>[
      TextSpan(
        text: '${svt.fieldIndex + 1}-',
        style: const TextStyle(fontFamily: kMonoFont).merge(style),
      ),
      CenterWidgetSpan(
        child: svt.iconBuilder(context: context, height: 32, battleData: battleData),
      ),
      if (card != null) ...[
        CenterWidgetSpan(child: CommandCardWidget(card: card.cardType, width: 32)),
        if (card.critical)
          TextSpan(
            text: '${S.current.critical_attack} ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        if (card.isTD)
          TextSpan(
            text: '${S.current.np_short} ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
      ],
      if (showDetail)
        TextSpan(
          text: svt.lBattleName,
          style: (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).merge(style),
          recognizer: TapGestureRecognizer()..onTap = () => _onTapSvt(svt),
        ),
      const TextSpan(text: '  '),
    ];
  }

  BattleServantData? findSkillTarget(
    SkillOrTd skill,
    bool isPlayer,
    BattleServantData? playerSvt,
    BattleServantData? enemySvt,
  ) {
    List<NiceFunction> functions = skill.functions;
    if (skill.script?.condBranchSkillInfo?.isNotEmpty == true) {
      // assume always ally
      return isPlayer ? playerSvt : enemySvt;
    }
    for (final func in functions) {
      if (func.funcTargetTeam == FuncApplyTarget.enemy && isPlayer) continue;
      if (func.funcTargetTeam == FuncApplyTarget.player && !isPlayer) continue;
      final ally = isPlayer ? playerSvt : enemySvt;
      final enemy = isPlayer ? enemySvt : playerSvt;
      switch (func.funcTargetType) {
        // one ally
        case FuncTargetType.ptOne:
        case FuncTargetType.ptOneOther:
        case FuncTargetType.playerAttackPreselectTargetPtOne:
          return ally;
        // one enemy
        case FuncTargetType.enemy:
        case FuncTargetType.enemyOther:
          return enemy;
        // unknown
        case FuncTargetType.ptAnother:
        case FuncTargetType.enemyAnother:
        case FuncTargetType.ptselectOneSub: // order change or shuffle
        case FuncTargetType.ptselectSub:
        // no single target
        case FuncTargetType.self:
        case FuncTargetType.ptAll:
        case FuncTargetType.enemyAll:
        case FuncTargetType.ptFull:
        case FuncTargetType.enemyFull:
        case FuncTargetType.ptOther:
        case FuncTargetType.ptOtherFull:
        case FuncTargetType.enemyOtherFull:
        case FuncTargetType.ptSelfAnotherFirst:
        case FuncTargetType.ptSelfAnotherLast:
        case FuncTargetType.commandTypeSelfTreasureDevice:
        case FuncTargetType.fieldOther:
        case FuncTargetType.enemyOneNoTargetNoAction:
        case FuncTargetType.ptOneHpLowestValue:
        case FuncTargetType.ptOneHpLowestRate:
        case FuncTargetType.fieldAll:
        // no single target but unused yet
        case FuncTargetType.ptSelfBefore:
        case FuncTargetType.ptSelfAfter:
        // random
        case FuncTargetType.ptRandom:
        case FuncTargetType.enemyRandom:
        case FuncTargetType.ptOneAnotherRandom:
        case FuncTargetType.ptSelfAnotherRandom:
        case FuncTargetType.enemyOneAnotherRandom:
        case FuncTargetType.enemyRange:
        case FuncTargetType.handCommandcardRandomOne:
        case FuncTargetType.noTarget:
        case FuncTargetType.fieldRandom:
          continue;
        case FuncTargetType.unknown:
          continue;
      }
    }
    return null;
  }

  void _onTapSvt(BattleServantData svt) {
    router.pushPage(BattleSvtDetail(svt: svt, battleData: null));
  }

  Widget getQuest(QuestPhase quest) {
    return QuestCard(
      offline: false,
      quest: quest,
      displayPhases: {quest.phase: quest.enemyHashOrTotal},
      battleOnly: true,
      showFace: !quest.isLaplaceSharable,
      preferredPhases: [quest],
    );
  }

  Widget getTeam(BuildContext context, BattleTeamSetup team) {
    return Card(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8.0))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FormationCard(formation: team.toFormationData(), showAllMysticCodeIcon: true),
            // TeamSetupCard(
            //   onFieldSvts: team.onFieldSvtDataList,
            //   backupSvts: team.backupSvtDataList,
            //   team: team,
            //   quest: quest,
            //   enableEdit: false,
            //   showEmptyBackup: false,
            // ),
            // if (team.mysticCodeData.enabled)
            //   getMysticCode(context, team.mysticCodeData.mysticCode!, team.mysticCodeData.level),
          ],
        ),
      ),
    );
  }

  _SplitItem getOptions(BuildContext context, BattleOptions options) {
    List<Widget> children = [];
    double height = 0;
    if (options.pointBuffs.isNotEmpty) {
      final groupIds = options.pointBuffs.keys.toList();
      groupIds.sort();
      children.add(
        Text.rich(
          TextSpan(
            text: '${S.current.event_point}: ',
            children: groupIds.map<InlineSpan>((groupId) {
              final pointBuff = options.pointBuffs[groupId]!;
              final group = db.gameData.others.eventPointBuffGroups[groupId];
              final icon = group?.icon ?? pointBuff.icon;
              return TextSpan(
                children: [
                  CenterWidgetSpan(child: db.getIconImage(icon, width: 18)),
                  TextSpan(text: group?.lName.l ?? "Group $groupId ", style: Theme.of(context).textTheme.bodySmall),
                  if (pointBuff.skillIcon != null)
                    CenterWidgetSpan(child: db.getIconImage(pointBuff.skillIcon, width: 18)),
                  if (pointBuff.lv > 0)
                    TextSpan(text: ' Lv${pointBuff.lv}; ')
                  else
                    TextSpan(text: ' ${pointBuff.eventPoint}; '),
                ],
              );
            }).toList(),
          ),
        ),
      );
      height += 26;
    }
    if (children.isEmpty) {
      return _SplitItem(
        estimatedHeight: height,
        widget: const SizedBox.shrink(),
        breakMode: RecordBreakMode.free,
        startsCard: true,
      );
    }
    return _SplitItem(
      estimatedHeight: height,
      widget: createCard(Column(mainAxisSize: MainAxisSize.min, children: children)),
      breakMode: RecordBreakMode.free,
      startsCard: true,
    );
  }

  Widget createCard(Widget child, {bool cutTop = false, bool cutBottom = false}) {
    const radius = Radius.circular(8.0);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: cutTop ? Radius.zero : radius,
          topRight: cutTop ? Radius.zero : radius,
          bottomLeft: cutBottom ? Radius.zero : radius,
          bottomRight: cutBottom ? Radius.zero : radius,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: 16, right: 16, top: cutTop ? 0 : 6, bottom: cutBottom ? 0 : 6),
        child: child,
      ),
    );
  }

  Widget getMysticCode(BuildContext context, MysticCode mysticCode, int level) {
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: Divider.createBorderSide(context))),
      child: ListTile(
        leading: db.getIconImage(mysticCode.icon, width: 56, aspectRatio: 1),
        title: Text('${mysticCode.lName.l}  Lv.$level', textScaler: const TextScaler.linear(0.9)),
        subtitle: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final skill in mysticCode.skills)
              db.getIconImage(
                skill.icon ?? Atlas.common.unknownSkillIcon,
                width: 24,
                height: 24,
                padding: const EdgeInsets.all(2),
              ),
          ],
        ),
      ),
    );
  }
}

mixin MultiTargetsWrapper {
  Widget buildContent({
    required BuildContext context,
    required bool isActorEnemy,
    required bool isTargetEnemy,
    required WidgetBuilder actorBuilder,
    // <isEnemy, index, builder>
    required List<Tuple3<bool, int, WidgetBuilder>> targets,
    WidgetBuilder placeholder = _defaultPlaceholder,
  }) {
    Map<int, WidgetBuilder> enemyBuilders = {
      for (final target in targets)
        if (target.item1) target.item2: target.item3,
    };
    final maxEnemyIndex = Maths.max(enemyBuilders.keys, -1);

    List<Widget> enemies = [
      for (int index = 0; index < ((maxEnemyIndex + 1) / 3).ceil() * 3; index++)
        enemyBuilders[index]?.call(context) ?? placeholder(context),
    ];

    Map<int, WidgetBuilder> playerBuilders = {
      for (final target in targets)
        if (!target.item1) target.item2: target.item3,
    };
    final maxPlayerIndex = Maths.max(playerBuilders.keys, -1);

    List<Widget> players = [
      for (int index = 0; index < ((maxPlayerIndex + 1) / 3).ceil() * 3; index++)
        playerBuilders[index]?.call(context) ?? placeholder(context),
    ];

    List<Widget> allEntities = [...enemies, ...players.reversed];
    if (allEntities.isEmpty) allEntities.addAll(List.generate(3, (index) => placeholder(context)));

    Widget enemyParty = ResponsiveLayout(
      rowDirection: TextDirection.rtl, // enemy rtl
      verticalDirection: VerticalDirection.up,
      verticalAlign: CrossAxisAlignment.center,
      children: [for (final enemy in allEntities) Responsive(small: 4, child: enemy)],
    );
    final borderSide = Divider.createBorderSide(context);
    return Container(
      decoration: BoxDecoration(border: Border.fromBorderSide(borderSide), borderRadius: BorderRadius.circular(8)),
      margin: const EdgeInsets.all(2),
      child: Row(
        textDirection: isActorEnemy ? TextDirection.ltr : TextDirection.rtl,
        children: [
          Expanded(
            flex: 11,
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border.symmetric(vertical: borderSide)),
              child: actorBuilder(context),
            ),
          ),
          Expanded(
            flex: 30,
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border.symmetric(vertical: borderSide)),
              child: enemyParty,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildCardInfo({
    required BuildContext context,
    required BattleServantData? actor,
    required CommandCardData card,
  }) {
    if (actor == null) return _defaultPlaceholder(context);
    final cardColor = CardType.isQuick(card.cardType)
        ? Colors.green
        : CardType.isBuster(card.cardType)
        ? Colors.red
        : CardType.isArts(card.cardType)
        ? Colors.blue
        : null;
    return Text.rich(
      TextSpan(
        children: divideList([
          if (card.isTD) TextSpan(text: '${S.current.np_short} Lv.${actor.tdLv}'),
          if (actor.isPlayer && card.isTD) TextSpan(text: card.np.format(percent: true, base: 100)),
          TextSpan(
            text: CardType.getName(card.cardType).toTitle(),
            style: TextStyle(color: cardColor),
          ),
          if (card.critical) TextSpan(text: S.current.critical_attack),
        ], const TextSpan(text: ' ')),
      ),
      style: const TextStyle(decoration: TextDecoration.underline),
      textAlign: TextAlign.center,
      textScaler: const TextScaler.linear(0.8),
    );
  }

  static Widget _defaultPlaceholder(BuildContext context) {
    Widget child = CachedImage(
      imageUrl: 'https://static.atlasacademy.io/JP/Enemys/0.png',
      height: 72,
      placeholder: (context, url) => const SizedBox.shrink(),
    );
    if (!Theme.of(context).isDarkMode) {
      // invert color
      child = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          //R G  B  A  Const
          -1, 0, 0, 0, 255,
          0, -1, 0, 0, 255,
          0, 0, -1, 0, 255,
          0, 0, 0, 1, 0,
        ]),
        child: child,
      );
    }
    // child = Padding(padding: const EdgeInsets.symmetric(vertical: 40), child: child);
    return child;
  }

  Widget coloredText(String data, Color? color, [VoidCallback? onTap]) {
    Widget child = Text(
      data,
      style: TextStyle(color: color),
      textAlign: TextAlign.center,
      textScaler: const TextScaler.linear(0.85),
    );
    if (onTap != null) {
      child = InkWell(onTap: onTap, child: child);
    }
    return child;
  }
}

class _AttackDetailWidget extends StatelessWidget with MultiTargetsWrapper {
  final BattleData? battleData;
  final BattleAttackRecord record;
  const _AttackDetailWidget({required this.battleData, required this.record});

  String fmtHp(int value) {
    return value.format(compact: false, groupSeparator: ",");
  }

  @override
  Widget build(BuildContext context) {
    return buildContent(
      context: context,
      isActorEnemy: record.attacker.isEnemy,
      isTargetEnemy: record.targets.any((e) => e.target.isEnemy),
      actorBuilder: buildAttacker,
      targets: [
        for (final target in record.targets)
          Tuple3(target.target.isEnemy, target.target.fieldIndex, (context) => buildDefender(context, target, record)),
      ],
    );
  }

  Widget buildAttacker(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(child: buildAttackerCard(context)),
          Text(
            '${record.attacker.fieldIndex + 1}-${record.attacker.lBattleName}',
            maxLines: 1,
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          if (record.card != null) buildCardInfo(context: context, actor: record.attacker, card: record.card!),
          if (record.targets.isNotEmpty || record.damage != 0) ...[
            record.targets.any((e) => e.damageParams.isNotMinRoll)
                ? coloredText('DMG ${fmtHp(record.damage)}*', Colors.red)
                : coloredText('DMG ${fmtHp(record.damage)}', Colors.red),
            if (record.attacker.isPlayer && (record.card != null || record.attackNp != 0))
              coloredText('NP ${record.attackNp / 100}', Colors.blue),
            if (record.attacker.isPlayer && (record.card != null || record.star != 0))
              coloredText('Star ${record.star / 1000}', Colors.green),
          ],
        ],
      ),
    );
  }

  Widget buildAttackerCard(BuildContext context) {
    final card = record.card;
    if (card == null) {
      return record.attacker.iconBuilder(context: context, width: 48, battleData: battleData);
    }
    List<Widget> stackChildren = [
      Positioned.fill(
        child: record.attacker.iconBuilder(context: context, width: 48, battleData: battleData, showClsIcon: true),
      ),
    ];
    final String cardName = CardType.getName(card.cardType);
    if (CardType.isQAB(card.cardType)) {
      stackChildren.add(
        Positioned(
          left: -2,
          right: -2,
          bottom: -6,
          child: db.getIconImage(AssetURL.i.commandAtlas('card_icon_$cardName'), fit: BoxFit.fitWidth),
        ),
      );
      if (card.isTD) {
        final td = card.td;
        if (td != null && td.icon != null) {
          stackChildren.add(
            Positioned(
              left: -2,
              right: -2,
              bottom: -4,
              child: ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: 0.5,
                  child: CachedImage(
                    imageUrl: td.icon,
                    cachedOption: CachedImageOption(
                      fit: BoxFit.contain,
                      errorWidget: (context, url, error) => Text(S.current.noble_phantasm),
                    ),
                  ),
                ),
              ),
            ),
          );
        } else {
          stackChildren.add(Positioned.fill(child: Text(S.current.noble_phantasm)));
        }
      } else {
        stackChildren.add(
          Positioned(
            left: 2,
            right: 2,
            bottom: 0,
            child: db.getIconImage(AssetURL.i.commandAtlas('card_txt_$cardName'), fit: BoxFit.fitWidth),
          ),
        );
      }
    } else if (CardType.isExtra(card.cardType)) {
      stackChildren.add(
        Positioned(
          left: 2,
          right: -4,
          bottom: 0,
          child: db.getIconImage(AssetURL.i.commandAtlas('card_txt_$cardName'), fit: BoxFit.fitWidth),
        ),
      );
    }
    final oc = card.oc;
    if (oc != null && oc > 1 && oc <= 5) {
      stackChildren.add(
        Positioned(
          top: -2,
          right: -16,
          child: CachedImage(
            imageUrl:
                "https://static.atlasacademy.io/file/aa-fgo-extract-jp/Battle/Common/BattleUIAtlas/icon_oc_0${oc - 1}.png",
            width: 32,
            aspectRatio: 108 / 65,
          ),
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 50, maxHeight: 56),
      child: InkWell(
        onTap: () => router.pushPage(BattleSvtDetail(svt: record.attacker, battleData: battleData)),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: stackChildren),
      ),
    );
  }

  Widget buildDefender(BuildContext context, AttackResultDetail detail, BattleAttackRecord record) {
    final result = detail.result;
    final baseInfo = AttackBaseInfo(
      actor: record.attacker,
      target: detail.target,
      targetBefore: detail.targetBefore,
      card: record.card,
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: BattleSvtAvatar(
              svt: detail.target,
              size: 42,
              showHpBar: true,
              onTap: () {
                router.pushPage(BattleSvtDetail(svt: detail.target, battleData: battleData));
              },
            ),
          ),
          Text(
            detail.target.lBattleName,
            maxLines: 1,
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          coloredText('HP ${fmtHp(detail.target.hp)}', null),
          coloredText(
            "DMG ${fmtHp(result.totalDamage)}${detail.damageParams.isNotMinRoll ? '*' : ''}",
            Colors.red,
            () => showParams(
              context,
              DamageParamDialog(
                baseInfo,
                detail.damageParams,
                detail.result,
                minResult: detail.minResult,
                maxResult: detail.maxResult,
              ),
            ),
          ),
          if (detail.damageParams.isNotMinRoll)
            coloredText("RNG ${(detail.damageParams.random / 1000).format()}", Colors.red.shade400, null),
          if (record.card != null || result.totalNpGains != 0)
            if (detail.target.isEnemy)
              coloredText(
                'NP ${Maths.sum(result.npGains) / 100}',
                Colors.blue,
                () => showParams(
                  context,
                  AttackerNpParamDialog(
                    baseInfo,
                    detail.attackNpParams,
                    detail.result,
                    minResult: detail.minResult,
                    maxResult: detail.maxResult,
                  ),
                ),
              )
            else
              coloredText(
                'NP ${Maths.sum(result.defNpGains) / 100}',
                Colors.blue,
                () => showParams(
                  context,
                  DefenseNpParamDialog(
                    baseInfo,
                    detail.defenseNpParams,
                    detail.result,
                    minResult: detail.minResult,
                    maxResult: detail.maxResult,
                  ),
                ),
              ),
          if (record.card != null || result.totalStars != 0)
            if (detail.target.isEnemy)
              coloredText(
                'Star ${Maths.sum(result.stars) / 1000}',
                Colors.green,
                () => showParams(
                  context,
                  StarParamDialog(
                    baseInfo,
                    detail.starParams,
                    detail.result,
                    minResult: detail.minResult,
                    maxResult: detail.maxResult,
                  ),
                ),
              ),
          if (record.card != null)
            if (detail.target.isEnemy)
              coloredText('Overkill ${result.overkillCount}/${result.overkillStates.length}', Colors.yellow.shade900),
        ],
      ),
    );
  }

  void showParams(BuildContext context, Widget child) {
    showDialog(context: context, useRootNavigator: false, builder: (context) => child);
  }
}

extension BattleSvtDataUI on BattleServantData {
  Widget iconBuilder({
    required BuildContext context,
    String? overrideIcon,
    double? width,
    double? height,
    double? aspectRatio,
    String? text,
    VoidCallback? onTap,
    BattleData? battleData,
    bool showClsIcon = false,
    ImageWithTextOption? option,
    bool showGrandSvt = true,
  }) {
    final icon = niceEnemy?.icon ?? niceSvt?.ascendIcon(limitCount) ?? Atlas.common.unknownEnemyIcon;
    onTap ??= () => router.pushPage(BattleSvtDetail(svt: this, battleData: battleData));
    option = ImageWithTextOption(
      errorWidget: (context, url, error) => CachedImage(imageUrl: Atlas.common.unknownEnemyIcon),
    ).merge(option);
    Widget child = GameCardMixin.cardIconBuilder(
      context: context,
      icon: icon,
      width: width,
      height: height,
      aspectRatio: aspectRatio ?? (isPlayer ? 132 / 144 : 1),
      onTap: onTap,
      text: text,
      option: option,
    );

    List<Widget> stackChildren = [];
    final dim = width ?? height;
    if (dim != null) {
      if (showGrandSvt && isGrandSvt) {
        stackChildren.add(
          Positioned(
            top: -1,
            left: -1,
            child: db.getIconImage(SvtClassX.clsIcon(baseClassId, 5), width: dim / 2.3, aspectRatio: 1),
          ),
        );
      } else if (showClsIcon && !icon.contains('_bordered.png')) {
        stackChildren.add(
          Positioned(
            left: 0,
            top: 0,
            child: db.getIconImage(SvtClassX.clsIcon(logicalClassId, rarity), width: dim / 3.2),
          ),
        );
      }
    }

    if (stackChildren.isNotEmpty) {
      child = Stack(children: [child, ...stackChildren]);
    }
    return child;
  }
}

class AttackBaseInfo {
  final BattleServantData? actor;
  final BattleServantData target;
  final BattleServantData? targetBefore;
  final CommandCardData? card;
  AttackBaseInfo({required this.actor, required this.target, this.targetBefore, required this.card});
}

mixin _ParamDialogMixin {
  Widget buildCardInfo(BuildContext context, AttackBaseInfo info) {
    final card = info.card;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(
          TextSpan(
            children: [
              if (info.actor != null) CenterWidgetSpan(child: info.actor!.iconBuilder(context: context, width: 24)),
              if (card != null) ...[
                CenterWidgetSpan(child: CommandCardWidget(card: card.cardType, width: 28)),
                if (card.isTD) TextSpan(text: '${S.current.np_short} Lv${info.actor?.tdLv} OC${card.oc}'),
                if (card.critical) TextSpan(text: S.current.critical_attack),
              ],
              const TextSpan(
                text: ' vs. ',
                style: TextStyle(fontStyle: FontStyle.italic),
              ),
              CenterWidgetSpan(child: info.target.iconBuilder(context: context, width: 24)),
            ],
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ),
    );
  }

  Widget oneParam(String key, String value, [String? icon]) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          if (icon != null) ...[db.getIconImage(icon, width: 18, aspectRatio: 1), const SizedBox(width: 6)],
          Expanded(child: Text(key, style: const TextStyle(fontSize: 14))),
          Text(value, style: const TextStyle(fontSize: 14), textAlign: TextAlign.end),
        ],
      ),
    );
  }

  Widget listValueWithOverkill(
    List<int> values,
    List<bool> overskills,
    String Function(int v) format, {
    List<bool>? npLimitedStates,
  }) {
    const style = TextStyle(fontSize: 13);
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Wrap(
          alignment: WrapAlignment.end,
          children: divideList(
            List.generate(values.length, (index) {
              final value = values[index],
                  ok = overskills.getOrNull(index),
                  npLimited = npLimitedStates?.getOrNull(index);
              assert(ok != null, [values, overskills]);

              List<InlineSpan> tooltips = [
                if (ok == true)
                  TextSpan(
                    text: "Overkill",
                    style: TextStyle(color: Colors.yellow.shade900),
                  ),
                if (npLimited == true)
                  const TextSpan(
                    text: "Max NP Limited",
                    style: TextStyle(decoration: TextDecoration.underline),
                  ),
              ];

              final text = format(value);
              final textStyle = style.merge(
                TextStyle(
                  color: ok == true ? Colors.yellow.shade900 : null,
                  decoration: npLimited == true ? TextDecoration.underline : null,
                ),
              );

              Widget child = Text(text, style: textStyle);
              if (tooltips.isNotEmpty) {
                child = Tooltip(
                  richMessage: TextSpan(
                    children: [
                      TextSpan(text: text, style: textStyle),
                      const TextSpan(text: ': '),
                      ...divideList(tooltips, const TextSpan(text: ', ')),
                    ],
                  ),
                  child: child,
                );
              }

              return child;
            }),
            const Text(',', style: style),
          ),
        ),
      ),
    );
  }

  String cardBuffIcon(int cardType) {
    if (CardType.isArts(cardType)) {
      return buffIcon(313);
    } else if (CardType.isBuster(cardType)) {
      return buffIcon(314);
    } else if (CardType.isQuick(cardType)) {
      return buffIcon(312);
    } else if (CardType.isExtra(cardType)) {
      return buffIcon(388);
    }

    // none, blank, weak, strength
    return buffIcon(302);
  }

  String buffIcon(int id) => 'https://static.atlasacademy.io/JP/BuffIcons/bufficon_$id.png';
  String skillIcon(int id) => 'https://static.atlasacademy.io/JP/SkillIcons/skill_${id.toString().padLeft(5, '0')}.png';

  Widget buildDialog({
    required BuildContext context,
    required String title,
    required List<Widget> children,
    bool wrapDialog = true,
  }) {
    final bgColor = Theme.of(context).hoverColor;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int index = 0; index < children.length; index++)
          Container(
            color: index.isOdd ? bgColor : null,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: children[index],
          ),
      ],
    );
    if (!wrapDialog) return content;

    return SimpleConfirmDialog(
      title: Text(title),
      scrollable: true,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(20.0, 8.0, 20.0, 24.0),
      showCancel: false,
      content: content,
    );
  }
}

class DamageParamDialog extends StatelessWidget with _ParamDialogMixin {
  final AttackBaseInfo info;
  final DamageParameters params;
  final DamageResult result;
  final DamageResult? minResult;
  final DamageResult? maxResult;
  final bool wrapDialog;

  const DamageParamDialog(
    this.info,
    this.params,
    this.result, {
    super.key,
    this.wrapDialog = true,
    this.minResult,
    this.maxResult,
  });

  @override
  Widget build(BuildContext context) {
    final classAttackCorrection = toModifier(ConstData.classInfo[params.attackerClass]?.attackRate ?? 1000);
    final damageRate = toModifier(params.damageRate);
    final isNpSpecificDamage =
        params.isNp &&
        {
          FuncType.damageNpIndividual,
          FuncType.damageNpAndOrCheckIndividuality,
          FuncType.damageNpIndividualSum,
          FuncType.damageNpStateIndividualFix,
          FuncType.damageNpRare,
          FuncType.damageNpBattlePointPhase,
        }.contains(params.damageFunction?.funcType);
    final npSpecificAttackRate = toModifier(params.npSpecificAttackRate);
    final hitsPercent = params.totalHits / 100.0;
    final random = toModifier(params.random);
    final classAdvantage = toModifier(params.classAdvantage);
    final attributeAdvantage = toModifier(
      ConstData.getAttributeRelation(params.attackerAttribute, params.defenderAttribute),
    );
    final firstCardBonus = shouldIgnoreFirstCardBonus(params.isNp, params.firstCardType)
        ? 0
        : params.chainType.isMightyChain()
        ? toModifier(ConstData.getCardInfo(CardType.buster.value, 1).addAtk)
        : toModifier(ConstData.getCardInfo(params.firstCardType, 1).addAtk);
    final busterChainMod =
        (!params.isNp && CardType.isBuster(params.currentCardType) && params.chainType.isSameColorChain()
                ? toModifier(ConstData.constants.chainbonusBusterRate) * params.attack
                : 0)
            .toInt();
    final extraModifier = toModifier(
      params.chainType.isSameColorChain()
          ? ConstData.constants.extraAttackRateGrand
          : ConstData.constants.extraAttackRateSingle,
    );
    final atkSum = max(toModifier(params.attackBuff - params.defenseBuff), -1);
    final cardSum = max(toModifier(params.cardBuff - params.cardResist), -1);
    final specificSum = max(
      toModifier(
        params.damageBuff -
            params.damageDefBuff +
            (params.critical ? params.criticalDamageBuff - params.criticalDamageDefBuff : 0) +
            (params.isNp ? params.npDamageBuff - params.npDamageDefBuff : 0),
      ),
      0.001 - 1,
    );
    final specialDamage = max(toModifier(params.specialDamageBuff), 0.01 - 1);
    final specialDefense = min(toModifier(params.specialDefenseBuff), 1);
    final damageAdd = params.damageAdditionBuff + params.damageReceiveAdditionBuff;

    return buildDialog(
      context: context,
      title: S.current.battle_damage_parameters,
      wrapDialog: wrapDialog,
      children: [
        buildCardInfo(context, info),
        oneParam(S.current.battle_damage, result.totalDamage.toString()),
        if (minResult != null && maxResult != null)
          oneParam('', '(${minResult!.totalDamage}~${maxResult!.totalDamage})'),
        if (result.damages.any((e) => e > 0))
          listValueWithOverkill(result.damages, result.overkillStates, (v) => v.toString()),
        if (info.targetBefore != null) oneParam('HP', '${info.targetBefore!.hp} → ${info.target.hp}'),
        oneParam(S.current.battle_random, random.toStringAsFixed(3)),
        oneParam('ATK', params.attack.toString()),
        oneParam(S.current.class_attack_rate, classAttackCorrection.format()),
        if (params.damageRate != 1000 || params.damageRateModifier != 1000)
          oneParam(
            S.current.battle_damage_rate,
            (damageRate * toModifier(params.damageRateModifier)).format(percent: true, maxDigits: 4),
          ),
        if (isNpSpecificDamage)
          oneParam(S.current.np_sp_damage_rate, npSpecificAttackRate.format(percent: true, maxDigits: 4)),
        if (params.totalHits != 100) oneParam('Hits', hitsPercent.format(percent: true, maxDigits: 4)),
        oneParam(S.current.class_advantage, classAdvantage.format()),
        oneParam(S.current.sub_attribute_advantage, attributeAdvantage.format()),
        if (firstCardBonus != 0) oneParam(S.current.battle_first_card_bonus, firstCardBonus.format()),
        if (busterChainMod != 0) oneParam(S.current.battle_buster_chain, busterChainMod.toString()),
        if (CardType.isExtra(params.currentCardType)) oneParam(S.current.battle_extra_rate, extraModifier.format()),
        oneParam(Transl.buffNames('攻撃力アップ').l, atkSum.format(percent: true, maxDigits: 4), buffIcon(300)),
        oneParam(
          Transl.buffNames('カード性能アップ').l,
          cardSum.format(percent: true, maxDigits: 4),
          cardBuffIcon(params.currentCardType),
        ),
        oneParam(Transl.buffNames('威力アップ').l, specificSum.format(percent: true, maxDigits: 4), buffIcon(302)),
        if (params.specialDamageBuff != 0)
          oneParam(Transl.buffNames('特殊威力アップ').l, specialDamage.format(percent: true, maxDigits: 4), buffIcon(359)),
        if (params.specialDefenseBuff != 0)
          oneParam(Transl.buffNames('特殊耐性アップ').l, specialDefense.format(percent: true, maxDigits: 4), buffIcon(334)),
        oneParam(Transl.buffNames('ダメージプラス').l, damageAdd.toString(), buffIcon(302)),
      ],
    );
  }
}

class AttackerNpParamDialog extends StatelessWidget with _ParamDialogMixin {
  final AttackBaseInfo info;
  final AttackNpGainParameters params;
  final DamageResult result;
  final bool wrapDialog;
  final DamageResult? minResult;
  final DamageResult? maxResult;

  const AttackerNpParamDialog(
    this.info,
    this.params,
    this.result, {
    super.key,
    this.wrapDialog = true,
    this.minResult,
    this.maxResult,
  });

  @override
  Widget build(BuildContext context) {
    final attackerNpCharge = params.attackerNpCharge / 10000;
    final defenderNpRate = toModifier(params.defenderNpRate);
    final cardRate = toModifier(params.cardAttackNpRate);
    final cardSum = max(toModifier(params.cardBuff - params.cardResist), -1);
    final npGainBuff = toModifier(params.npGainBuff - 1000);

    return buildDialog(
      context: context,
      title: S.current.battle_atk_np_parameters,
      wrapDialog: wrapDialog,
      children: [
        buildCardInfo(context, info),
        oneParam(S.current.np_refund, (result.totalNpGains / 100).format(precision: 2)),
        if (minResult != null && maxResult != null)
          oneParam('', '(${minResult!.totalNpGains / 100}~${maxResult!.totalNpGains / 100})'),
        if (result.npGains.any((e) => e > 0))
          listValueWithOverkill(
            result.npGains,
            result.overkillStates,
            (v) => (v / 100).format(precision: 2),
            npLimitedStates: result.npMaxLimited,
          ),
        oneParam(S.current.attack_np_rate, attackerNpCharge.format(percent: true)),
        oneParam(S.current.np_gain_mod, defenderNpRate.format()),
        if (params.cardAttackNpRate != 1000)
          oneParam(S.current.battle_card_np_rate, cardRate.format(percent: true, maxDigits: 4)),
        oneParam(
          Transl.buffNames('カード性能アップ').l,
          cardSum.format(percent: true, maxDigits: 4),
          cardBuffIcon(params.currentCardType),
        ),
        oneParam(Transl.buffNames('NP獲得アップ').l, npGainBuff.format(percent: true, maxDigits: 4), buffIcon(303)),
      ],
    );
  }
}

class DefenseNpParamDialog extends StatelessWidget with _ParamDialogMixin {
  final AttackBaseInfo info;
  final DefendNpGainParameters params;
  final DamageResult result;
  final bool wrapDialog;
  final DamageResult? minResult;
  final DamageResult? maxResult;

  const DefenseNpParamDialog(
    this.info,
    this.params,
    this.result, {
    super.key,
    this.wrapDialog = true,
    this.minResult,
    this.maxResult,
  });

  @override
  Widget build(BuildContext context) {
    final defenderNpGainRate = params.defenderNpGainRate / 100;
    final attackerNpRate = params.attackerNpRate / 1000;
    final npGainBuff = toModifier(params.npGainBuff - 1000);
    final defenseNpGainBuff = toModifier(params.defenseNpGainBuff - 1000);
    return buildDialog(
      context: context,
      title: "Defend NP Params",
      wrapDialog: wrapDialog,
      children: [
        buildCardInfo(context, info),
        oneParam("NP Gain", (result.totalDefNpGains / 100).format(precision: 2)),
        if (minResult != null && maxResult != null)
          oneParam('', '(${minResult!.totalDefNpGains / 100}~${maxResult!.totalDefNpGains / 100})'),
        if (result.defNpGains.any((e) => e > 0))
          listValueWithOverkill(
            result.defNpGains,
            result.overkillStates,
            (v) => (v / 100).format(precision: 2),
            npLimitedStates: result.defNpMaxLimited,
          ),
        oneParam(S.current.defense_np_rate, defenderNpGainRate.format()),
        oneParam(S.current.attack_np_rate, attackerNpRate.format()),
        if (params.cardDefNpRate != 1000)
          oneParam(S.current.battle_card_np_rate, params.cardDefNpRate.format(percent: true, maxDigits: 4, base: 10)),
        oneParam(
          Transl.buffNames('被ダメージ時NP獲得アップ').l,
          defenseNpGainBuff.format(percent: true, maxDigits: 4),
          buffIcon(335),
        ),
        oneParam(Transl.buffNames('NP獲得アップ').l, npGainBuff.format(percent: true, maxDigits: 4), buffIcon(303)),
      ],
    );
  }
}

class StarParamDialog extends StatelessWidget with _ParamDialogMixin {
  final AttackBaseInfo info;
  final StarParameters params;
  final DamageResult result;
  final bool wrapDialog;
  final DamageResult? minResult;
  final DamageResult? maxResult;

  const StarParamDialog(
    this.info,
    this.params,
    this.result, {
    super.key,
    this.wrapDialog = true,
    this.minResult,
    this.maxResult,
  });

  @override
  Widget build(BuildContext context) {
    final attackerStarGen = toModifier(params.attackerStarGen);
    final defenderStarRate = toModifier(params.defenderStarRate);
    final cardRate = toModifier(params.cardDropStarRate);
    final cardSum = max(toModifier(params.cardBuff - params.cardResist), -1);
    final starGenBuff = toModifier(params.starGenBuff - params.enemyStarGenResist);

    return buildDialog(
      context: context,
      title: S.current.battle_star_parameters,
      wrapDialog: wrapDialog,
      children: [
        buildCardInfo(context, info),
        oneParam(S.current.critical_star, (result.totalStars / 1000).format()),
        if (minResult != null && maxResult != null)
          oneParam('', '(${minResult!.totalStars / 1000}~${maxResult!.totalStars / 1000})'),
        if (result.stars.any((e) => e > 0))
          listValueWithOverkill(result.stars, result.overkillStates, (v) => (v / 1000).format()),
        oneParam(S.current.info_star_rate, attackerStarGen.format()),
        oneParam(S.current.crit_star_mod, defenderStarRate.format()),
        if (params.cardDropStarRate != 1000)
          oneParam(S.current.battle_card_star_rate, cardRate.format(percent: true, maxDigits: 4)),
        oneParam(
          Transl.buffNames('カード性能アップ').l,
          cardSum.format(percent: true, maxDigits: 4),
          cardBuffIcon(params.currentCardType),
        ),
        oneParam(Transl.buffNames('スター発生アップ').l, starGenBuff.format(percent: true, maxDigits: 4), buffIcon(321)),
      ],
    );
  }
}

class _InstantDeathDetailWidget extends StatelessWidget with MultiTargetsWrapper {
  final BattleData? battleData;
  final BattleInstantDeathRecord record;

  const _InstantDeathDetailWidget({this.battleData, required this.record});

  bool get isKillSelf =>
      record.targets.length == 1 && record.targets.single.target.uniqueId == record.activator?.uniqueId;

  @override
  Widget build(BuildContext context) {
    return buildContent(
      context: context,
      isActorEnemy: record.activator?.isEnemy == true,
      isTargetEnemy: record.targets.any((e) => e.target.isEnemy),
      actorBuilder: buildActor,
      targets: [
        for (final target in record.targets)
          Tuple3(target.target.isEnemy, target.target.fieldIndex, (context) => buildTarget(context, target)),
      ],
    );
  }

  Widget buildActor(BuildContext context) {
    final actor = record.activator;
    if (actor == null) return MultiTargetsWrapper._defaultPlaceholder(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isKillSelf)
            Center(
              child: actor.iconBuilder(context: context, width: 48, battleData: battleData),
            ),
          InkWell(
            onTap: () => router.pushPage(BattleSvtDetail(svt: actor, battleData: battleData)),
            child: Text(
              '${actor.fieldIndex + 1}-${actor.lBattleName}',
              maxLines: 1,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
          if (record.card?.isTD == true) buildCardInfo(context: context, actor: actor, card: record.card!),
          coloredText(S.current.instant_death, null),
        ],
      ),
    );
  }

  Widget buildTarget(BuildContext context, InstantDeathResultDetail detail) {
    final params = detail.params;

    VoidCallback? onTap;
    if (!params.isForce) {
      onTap = () {
        showDialog(
          context: context,
          useRootNavigator: false,
          builder: (context) => InstantDeathParamDialog(
            AttackBaseInfo(actor: record.activator, target: detail.target, card: record.card),
            params,
          ),
        );
      };
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isKillSelf)
            Center(
              child: detail.target.iconBuilder(context: context, width: 48, battleData: battleData),
            ),
          InkWell(
            onTap: () => router.pushPage(BattleSvtDetail(svt: detail.target, battleData: battleData)),
            child: Text(
              detail.target.lBattleName,
              maxLines: 1,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
          if (params.success)
            coloredText(
              params.isForce
                  ? S.current.force_instant_death
                  : params.isManualSuccess
                  ? '${S.current.instant_death}※'
                  : S.current.instant_death,
              Colors.red,
              onTap,
            )
          else
            coloredText(params.resultString, Colors.blue, onTap),
          if (!params.isForce) coloredText('${detail.params.activateRate / 10}%', null, onTap),
        ],
      ),
    );
  }
}

class InstantDeathParamDialog extends StatelessWidget with _ParamDialogMixin {
  final AttackBaseInfo info;
  final InstantDeathParameters params;
  final bool wrapDialog;
  const InstantDeathParamDialog(this.info, this.params, {super.key, this.wrapDialog = true});

  @override
  Widget build(BuildContext context) {
    final enemyDeathRate = params.deathRate.format(percent: true, precision: 3, base: 10);
    final funcRate = params.functionRate.format(percent: true, precision: 3, base: 10);
    final upDeathRate = params.buffRate.format(percent: true, precision: 3, base: 10);
    return buildDialog(
      context: context,
      title: S.current.instant_death_params,
      wrapDialog: wrapDialog,
      children: [
        buildCardInfo(context, info),
        oneParam('[${S.current.target}]${S.current.info_death_rate}', enemyDeathRate),
        oneParam(S.current.death_effect_rate, funcRate),
        oneParam(Transl.buffNames('即死付与率アップ').l, upDeathRate, buffIcon(337)),
        DividerWithTitle(title: S.current.results, height: 12),
        oneParam('', '$enemyDeathRate×$funcRate×(1+$upDeathRate)'),
        oneParam(S.current.death_chance, params.activateRate.format(percent: true, precision: 3, base: 10)),
        oneParam(
          '',
          [params.resultString, if (params.isManualSuccess) '(${S.current.battle_tailored_execution})'].join('\n'),
        ),
      ],
    );
  }
}
