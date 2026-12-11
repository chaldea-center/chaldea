import 'dart:math';

import 'package:intl/intl.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import 'report_grand_support.dart';

class ReportGrandSupportBoard extends StatelessWidget {
  final Map<int, ReportGrandSupport> slots;
  final Region region;
  final int pushUserSvtId;

  const ReportGrandSupportBoard({super.key, required this.slots, required this.region, required this.pushUserSvtId});

  static const _pitch = 110.0;
  static const _wideWidth = 1254.0;
  static const _compactWidth = 704.0;
  // Use the width of the board itself so a resizable window doesn't jump to tiny single-row numbers.
  static const _wideMinWidth = 890.0;

  @override
  Widget build(BuildContext context) {
    if (slots.isEmpty) return const SizedBox.shrink();
    final title = S.of(context).chaldea_report_grand_graph;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
          child: Row(
            children: [
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
              if (title != 'Grand Graph') const Text('GRAND GRAPH'),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= _wideMinWidth;
            final width = wide ? _wideWidth : _compactWidth;
            final height = wide ? 572.0 : 1114.0;
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: _GrandBackdrop(width: width, height: height, wide: wide),
                    ),
                    for (var index = 0; index < ReportGrandSupport.slotCount; index++) _slot(index, wide, width),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _slot(int index, bool wide, double width) {
    final secondRow = !wide && index >= 6;
    final column = secondRow ? index - 6 : index;
    final rowLength = wide ? ReportGrandSupport.slotCount : (secondRow ? 5 : 6);
    final left = (width - _GrandCard.width - (rowLength - 1) * _pitch) / 2 + column * _pitch;
    final top = 96.0 + (secondRow ? 542 : 0);
    final slot = slots[ReportGrandSupport.firstGraphId + index];
    final released = index < 9 || region.isJP || slot != null;
    final style = (index < 9 ? index + 1 : index - 1).toString();
    return Positioned(
      top: top - 80,
      left: left,
      width: _GrandCard.width,
      height: _GrandCard.height + 80,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 25,
            width: 68,
            height: 68,
            child: _GrandArt(_GrandArt.grand('icon_class_${slot == null ? 'off' : 'on'}${style.padLeft(3, '0')}')),
          ),
          Positioned(
            bottom: 0,
            child: slot == null
                ? SizedBox(
                    width: _GrandCard.width,
                    height: _GrandCard.height,
                    child: _GrandArt(
                      _GrandArt.grand(
                        'formation_grand_${released ? 'blank' : 'locked_support'}_${style.padLeft(2, '0')}',
                      ),
                    ),
                  )
                : _GrandCard(slot: slot, isPush: pushUserSvtId == slot.userSvtId, region: region),
          ),
        ],
      ),
    );
  }
}

class _GrandCard extends StatelessWidget {
  static const width = 118.0;
  static const height = 444.0;
  static const _figure = Rect.fromLTWH(7, 7, 104, 261);
  static const _cardBounds = Rect.fromLTWH(0, 0, width, height);
  static const _equipHeight = 47.0;
  static const _firstEquipTop = 257.0;
  static final _statFormat = NumberFormat.decimalPattern('en');

  final ReportGrandSupport slot;
  final bool isPush;
  final Region region;

  const _GrandCard({required this.slot, required this.isPush, required this.region});

  @override
  Widget build(BuildContext context) {
    final frame = switch (slot.frameType) {
      .black => 10002,
      .goldRed || .goldRedGreat => 10001,
      .goldBlack || .goldBlackGreat => 10003,
      _ => 10000,
    };
    final classIcon = ConstData.classInfo[slot.grandClassId]?.iconImageId;
    final servant = db.gameData.servantsById[slot.svtId];
    return Semantics(
      container: true,
      label: servant?.lName.l,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _sprite(_cardBounds, _GrandArt.grand('formation_grand_framebg_$frame')),
            if (slot.narrowFigure case final portrait?) _sprite(_figure, portrait, fit: BoxFit.cover),
            _sprite(_cardBounds, _GrandArt.grand('formation_grand_frame_$frame')),
            if (classIcon != null) ...[
              _sprite(const Rect.fromLTWH(4, 2, 41, 41), _GrandArt.classIcon('class3_$classIcon')),
              _sprite(const Rect.fromLTWH(1, 36, 50, 12), _GrandArt.classIcon('class3_txt_$classIcon')),
            ],
            for (final (index, equip) in slot.equips.indexed) ..._equip(index, equip),
            _sprite(const Rect.fromLTWH(6, 223, 15, 15), _GrandArt.skill('icon_skill_mini')),
            _number(const Rect.fromLTWH(20, 224, 58, 16), _levels(slot.skillLvs), size: 14),
            _sprite(const Rect.fromLTWH(82, 223, 16, 15), _GrandArt.common('icon_nplv')),
            _number(const Rect.fromLTWH(96, 224, 18, 16), slot.tdLv == 0 ? '–' : '${slot.tdLv}', size: 14),
            _sprite(const Rect.fromLTWH(6, 240, 15, 15), _GrandArt.skill('icon_append_mini')),
            _number(const Rect.fromLTWH(20, 241, 89, 16), _levels(slot.appendLvs), size: 14),
            _number(const Rect.fromLTWH(19, 399, 30, 17), '${slot.lv}', size: 15, alignment: Alignment.centerRight),
            for (final (index, card) in slot.commandCards.indexed) _commandCard(index, card.type, card.codeId),
            _number(
              const Rect.fromLTWH(58, 417, 45, 12),
              _stat(slot.hp),
              color: const Color(0xFFFFE87B),
              size: 12,
              alignment: Alignment.centerRight,
            ),
            _number(
              const Rect.fromLTWH(58, 429, 45, 12),
              _stat(slot.atk),
              color: const Color(0xFFFFE87B),
              size: 12,
              alignment: Alignment.centerRight,
            ),
            if (isPush) _sprite(const Rect.fromLTWH(44, -11, 30, 30), _GrandArt.common('icon_push')),
          ],
        ),
      ),
    );
  }

  List<Widget> _equip(int index, ReportGrandEquip? equip) {
    final top = _firstEquipTop + index * _equipHeight;
    return [
      _sprite(
        Rect.fromLTWH(6, top, 106, _equipHeight),
        equip == null ? _GrandArt.grand('formation_blank_grand_0${index + 2}') : AssetURL.i.equipFace(equip.id, 0),
        fallback: equip == null ? null : _GrandArt.grand('formation_blank_grand_0${index + 2}'),
      ),
      if (index == 1 && equip != null)
        _sprite(
          Rect.fromLTWH(8, top + 2, 17, 17),
          slot.equip2SkillChange ? AssetURL.i.eventUi('func_group_icon_385') : _GrandArt.common('img_bond_category'),
        ),
      if (equip?.limitCount == 4) _sprite(Rect.fromLTWH(98, top + 31, 14, 14), _GrandArt.common('icon_limit_on')),
    ];
  }

  Widget _commandCard(int index, int type, int codeId) {
    final typeName = CardType.isBuster(type) ? 'buster' : CardType.fromId(type)?.name;
    if (typeName == null) return const SizedBox.shrink();
    return Positioned(
      left: 51 + index * 11.8,
      top: 399,
      width: 12,
      height: 16,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _GrandArt(_GrandArt.common('icon_commandcard_$typeName')),
          if (codeId > 0)
            Padding(padding: const EdgeInsets.all(1), child: _GrandArt(AssetURL(region).commandCode(codeId))),
        ],
      ),
    );
  }

  Widget _sprite(Rect rect, String url, {BoxFit fit = BoxFit.fill, String? fallback}) => Positioned.fromRect(
    rect: rect,
    child: _GrandArt(url, fit: fit, fallback: fallback),
  );

  String _levels(List<int> values) => values.map((lv) => lv == 0 ? '–' : '$lv').join('/');

  String _stat(int? value) => value == null ? '–' : _statFormat.format(value);

  Widget _number(
    Rect rect,
    String text, {
    Color color = Colors.white,
    double size = 14,
    Alignment alignment = Alignment.centerLeft,
  }) {
    final style = TextStyle(fontSize: size, height: 1, fontWeight: FontWeight.w700);
    return Positioned.fromRect(
      rect: rect,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Stack(
          children: [
            ExcludeSemantics(
              child: Text(
                text,
                style: style.copyWith(
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2.2
                    ..color = const Color(0xFF152230),
                ),
              ),
            ),
            Text(text, style: style.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

class _GrandBackdrop extends StatelessWidget {
  static const _imageSize = Size(1034, 492);
  static const _sourceLeft = 106.0;
  static const _sourceWidth = 825.0;
  static const _cap = 40.0;

  final double width;
  final double height;
  final bool wide;

  const _GrandBackdrop({required this.width, required this.height, required this.wide});

  @override
  Widget build(BuildContext context) {
    final sourceCenter = _sourceWidth - 2 * _cap;
    final center = min(sourceCenter, width - 2 * _cap);
    final extension = max(0.0, (width - _sourceWidth) / 2);
    final centerLeft = _sourceLeft + (_sourceWidth - center) / 2;
    final right = _sourceLeft + _sourceWidth - _cap;
    // Keep the central artwork and the corner caps at the same scale as the cards.
    final columns = [
      (source: _sourceLeft, length: _cap, dest: 0.0, size: _cap),
      if (extension > 0) (source: _sourceLeft + _cap, length: 1.0, dest: _cap, size: extension),
      (source: centerLeft, length: center, dest: _cap + extension, size: center),
      if (extension > 0) (source: right - 1, length: 1.0, dest: width - _cap - extension, size: extension),
      (source: right, length: _cap, dest: width - _cap, size: _cap),
    ];
    final growth = height - _imageSize.height;
    final first = wide ? growth : 270.0;
    // Extra height falls behind the cards. The top, gap between rows and footer use the original artwork.
    final rows = [
      (source: 0.0, length: 232.0, dest: 0.0, size: 232.0),
      (source: 231.0, length: 2.0, dest: 232.0, size: first),
      if (wide)
        (source: 232.0, length: 260.0, dest: 232 + first, size: 260.0)
      else ...[
        (source: 232.0, length: 160.0, dest: 232 + first, size: 160.0),
        (source: 391.0, length: 2.0, dest: 392 + first, size: growth - first),
        (source: 392.0, length: 100.0, dest: height - 100, size: 100.0),
      ],
    ];
    return Stack(
      children: [
        for (final column in columns)
          for (final row in rows)
            Positioned(
              left: column.dest,
              top: row.dest,
              width: column.size,
              height: row.size,
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox(
                  width: column.length,
                  height: row.length,
                  child: Stack(
                    children: [
                      Positioned(
                        left: -column.source,
                        top: -row.source,
                        width: _imageSize.width,
                        height: _imageSize.height,
                        child: _GrandArt(_GrandArt.grand('formation_grand_bg')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _GrandArt extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final String? fallback;

  const _GrandArt(this.url, {this.fit = BoxFit.fill, this.fallback});

  static String grand(String file) => AssetURL.i.extract('GrandServantList/DownloadGrandServantListAtlas1/$file.png');

  static String common(String file) => AssetURL.i.extract('Battle/Common/CommonUIAtlas/$file.png');

  static String skill(String file) => AssetURL.i.extract('Event/DownloadEvent/DownloadEventAtlas1/$file.png');

  static String classIcon(String file) =>
      AssetURL.i.extract('ClassIcons/DownloadClassIcons/DownloadClassIconsAtlas/$file.png');

  @override
  Widget build(BuildContext context) => CachedImage(
    imageUrl: url,
    cachedOption: CachedImageOption(
      fit: fit,
      placeholder: (context, _) => const SizedBox.expand(),
      errorWidget: (context, _, _) => fallback == null ? const SizedBox.expand() : _GrandArt(fallback!, fit: fit),
    ),
  );
}
