import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/modules/common/builders.dart';
import 'package:chaldea/app/tools/icon_cache_manager.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/packages.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

class ScriptParsedData {
  Uri? _uri;
  ScriptState state = ScriptState();
  List<ScriptComponent> components = [];
  ScriptParsedData();

  Uri? get uri => _uri;

  void init(String scriptUrl, [Region? overrideRegion]) {
    _uri = Uri.parse(scriptUrl);
    state.region = overrideRegion ?? RegionX.tryParse(_uri!.pathSegments.first) ?? Region.jp;
    _uri = _uri!.replace(pathSegments: [state.region.upper, ..._uri!.pathSegments.skip(1)]);
    state.fullscreen = false;
  }

  void reset() {
    components.clear();
    state
      ..fullscreen = false
      ..fulltext = null
      ..bgmPlayer.stop()
      ..sePlayer.stop()
      ..voicePlayer.stop();
  }

  Future<void> load({bool force = false}) async {
    if (_uri == null) return;
    if (force) {
      await AtlasIconLoader.i.deleteFromDisk(_uri!.toString());
    }

    final fp = await AtlasIconLoader.i.get(_uri!.toString(), allowWeb: true);
    String? fulltext;
    if (fp != null) {
      fulltext = await FilePlus(fp).readAsString();
    }
    parseScript(fulltext ?? "");
  }

  void parseScript(String fulltext) {
    reset();
    state.fulltext = fulltext;
    final lines = const LineSplitter().convert(fulltext.trim());
    List<ScriptComponent> children = [];
    ScriptDialog? lastDialog;
    for (int lineNo = 0; lineNo < lines.length; lineNo++) {
      String line = lines[lineNo].trim();
      if (line.isEmpty) continue;
      if (lineNo == 0 && line.startsWith('＄')) continue;

      if (line == '[k]') {
        if (lastDialog != null) {
          lastDialog = null;
        } else {
          print('line $lineNo: got [k] but lastDialog is empty');
        }
        continue;
      }
      if (line == '？！' || line == '?!') {
        children.add(ScriptSelect(line, null, null, []));
        continue;
      }
      // ？1,1000：狩りに行く（ロビンフッド同行）
      final selectMatch = ScriptSelect.regexp.firstMatch(line);
      if (selectMatch != null) {
        final index = selectMatch.group(1), routeId = selectMatch.group(2);
        children.add(
          ScriptSelect(
            selectMatch.group(0)!,
            index,
            routeId == null ? null : int.parse(routeId),
            _parseDialog(selectMatch.group(3)!),
          ),
        );
        continue;
      }
      if (RegExp(r'^\[[^\[\]]+\]$').hasMatch(line)) {
        final cmd = ScriptCommand.parse(line);
        if (cmd.command == 'enableFullScreen') {
          state.fullscreen = true;
        }
        // Control flow tags always form their own block-level line.
        if (const {'ifClear', 'else', 'endIf'}.contains(cmd.command)) {
          lastDialog = null;
          children.add(cmd);
          continue;
        }
        (lastDialog?.contents ?? children).add(cmd);
        continue;
      }
      if (line.startsWith('＠')) {
        String speaker = line.substring(1);
        speaker = RegExp(r'^[A-Z]+：(.+)$').firstMatch(speaker)?.group(1) ?? speaker;
        lastDialog = ScriptDialog(speaker, _parseDialog(speaker), '', []);
        children.add(lastDialog);
        continue;
      } else if (lastDialog == null) {
        lastDialog = ScriptDialog('', [], line, _parseDialog(line));
        children.add(lastDialog);
        continue;
      } else {
        lastDialog.contents.addAll(_parseDialog(line));
        if (line.endsWith('[k]')) {
          lastDialog = null;
        }
        continue;
      }
    }
    components = children;
  }

  List<ScriptComponent> _parseDialog(String dialog) {
    final _childReg = RegExp(r'\[[^\[\]]+\]');
    List<ScriptComponent> out = [];
    final p1 = dialog.split(_childReg);
    dialog.splitMapJoin(
      _childReg,
      onMatch: (match) {
        out.add(ScriptText(p1.removeAt(0)));
        out.add(ScriptCommand.parse(match.group(0)!));
        return '';
      },
    );
    out.addAll(p1.map((e) => ScriptText(e)));
    return out;
  }
}

enum _CompType {
  none,
  color,
  fontSize,
  // align, cannot assign align to TextSpan
}

class _TextStyleState {
  TextStyle style;
  ScriptComponent component;
  _CompType type;
  _TextStyleState({required this.style, required this.component, required this.type});
}

class ScriptState {
  String? fulltext;
  AssetURL assetUrl = AssetURL(Region.jp);
  Region _region = Region.jp;
  Region get region => _region;
  set region(Region v) {
    _region = v;
    assetUrl = AssetURL(_region);
  }

  bool fullscreen = false;
  final bgmPlayer = MyAudioPlayer<String>();
  final sePlayer = MyAudioPlayer<String>();
  final voicePlayer = MyAudioPlayer<String>();
  List<_TextStyleState> dialogStyleStack = [];

  void push(TextStyle style, ScriptComponent component, _CompType type) {
    dialogStyleStack.add(_TextStyleState(style: style, component: component, type: type));
  }

  void pop(bool Function(_TextStyleState c) test) {
    final index = dialogStyleStack.lastIndexWhere((e) => test(e));
    if (index < 0) {
      print('popping style not found');
      return;
    }
    if (index != dialogStyleStack.length - 1) {
      print('Warning: popping non-last style: No.${index + 1}/${dialogStyleStack.length} styles');
    }
    dialogStyleStack.removeAt(index);
  }

  void clear() {
    dialogStyleStack.clear();
  }

  TextStyle mergeStyles() {
    TextStyle style = const TextStyle();
    for (final s in dialogStyleStack) {
      style = style.merge(s.style);
    }
    return style;
  }

  TextSpan textSpan({
    String? text,
    List<InlineSpan>? children,
    TextStyle? style,
    GestureRecognizer? recognizer,
    MouseCursor? mouseCursor,
    PointerEnterEventListener? onEnter,
    PointerExitEventListener? onExit,
    String? semanticsLabel,
    Locale? locale,
    bool? spellOut,
  }) {
    TextStyle? mergedStyle;
    if (style != null || dialogStyleStack.isNotEmpty) {
      mergedStyle = mergeStyles();
      if (style != null) mergedStyle = mergedStyle.merge(style);
    }
    return TextSpan(
      text: text,
      children: children,
      style: mergedStyle,
      recognizer: recognizer,
      mouseCursor: mouseCursor,
      onEnter: onEnter,
      onExit: onExit,
      semanticsLabel: semanticsLabel,
      locale: locale,
      spellOut: spellOut,
    );
  }
}

class ScriptDialog extends ScriptTexts {
  String speakerSrc;
  List<ScriptComponent> speaker;

  ScriptDialog(this.speakerSrc, this.speaker, super.contents, super.src);

  @override
  String toString() {
    return 'Dialog $speakerSrc\n${contents.join('\n')}';
  }

  @override
  List<InlineSpan> buildContent(BuildContext context, ScriptState state, {bool hideSpeaker = false}) {
    state.clear();
    List<InlineSpan> spans = [];
    if (!hideSpeaker) {
      state.push(headerStyle.copyWith(color: Theme.of(context).colorScheme.primary), this, _CompType.none);
      spans.add(state.textSpan(text: kHeaderLeading));
      for (final c in speaker) {
        spans.addAll(c.build(context, state));
      }
      spans.add(state.textSpan(text: '\n'));
    }
    state.clear();
    state.push(bodyStyle, this, _CompType.none);
    for (final p in contents) {
      spans.addAll(p.build(context, state));
    }
    state.clear();
    return spans;
  }
}

class ScriptText extends ScriptComponent {
  ScriptText(super.src);

  @override
  String toString() {
    return 'Text: $src';
  }

  @override
  List<InlineSpan> buildContent(BuildContext context, ScriptState state) {
    return [state.textSpan(text: src)];
  }
}

class ScriptTexts extends ScriptComponent {
  List<ScriptComponent> contents;

  ScriptTexts(super.src, this.contents);

  @override
  String toString() {
    return 'Texts: $contents';
  }

  @override
  List<InlineSpan> buildContent(BuildContext context, ScriptState state) {
    return [for (final c in contents) ...c.build(context, state)];
  }
}

class ScriptSelect extends ScriptTexts {
  String? index; // "?"=no select(skip) (?), null = select end
  int? routeId;
  ScriptSelect(super.src, this.index, this.routeId, super.contents);

  static const _choiceStyle = TextStyle(color: Colors.blue);

  static RegExp get regexp => RegExp(r'^[？?]\s*(\d+|[\?？])?\s*(?:[,，]\s*(\d+)\s*)?[：:](.*)$');

  @override
  List<InlineSpan> buildContent(BuildContext context, ScriptState state) {
    if (index == null) {
      return [
        state.textSpan(text: S.current.script_choice_end, style: _choiceStyle),
        if (!kIsWeb) const WidgetSpan(child: Divider(thickness: 2)),
      ];
    }
    return [
      if (!kIsWeb && index == 1.toString()) const WidgetSpan(child: Divider(thickness: 2)),
      state.textSpan(text: '${S.current.script_choice} $index: ', style: _choiceStyle),
      if (routeId != null)
        TextSpan(
          text: ' 【Route $routeId】',
          style: const TextStyle(color: Colors.amber),
        ),
      for (final p in contents) ...p.build(context, state),
      // const TextSpan(text: '\n'),
    ];
  }
}

class UnknownScript extends ScriptComponent {
  UnknownScript(super.src);
  @override
  String toString() {
    return 'Unknown: $src';
  }

  @override
  List<InlineSpan> buildContent(BuildContext context, ScriptState state) {
    return [state.textSpan(text: '${kHeaderLeading}Unknown Script\n', style: headerStyle), state.textSpan(text: src)];
  }
}

class ScriptCommand extends ScriptComponent {
  String command;
  List<String> args;
  ScriptCommand(super.src, this.command, [this.args = const []]);

  factory ScriptCommand.parse(String code) {
    code = code.trim();
    if (code.startsWith('[') && code.endsWith(']')) {
      code = code.substring(1, code.length - 1);
    }
    final cells = code.split(RegExp(r'\s+'));
    return ScriptCommand(code, cells.first, cells.sublist(1));
  }

  @override
  String toString() {
    return 'Command: $command(${args.join(', ')})';
  }

  String get arg1 => args[0];
  String get arg2 => args[1];
  String? get arg1n => args.getOrNull(0);
  String? get arg2n => args.getOrNull(1);
  ScriptReaderFilterData get filterData => db.settings.filters.scriptReaderFilterData;
  @override
  List<InlineSpan> buildContent(BuildContext context, ScriptState state) {
    // [#text:ruby], :ruby may not exist
    if (src.startsWith('#')) {
      final aa = src.substring(1).split(':');
      if (aa.length == 1) return [TextSpan(text: aa.first)];
      return [
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.ideographic,
          child: RubyText([RubyTextData(aa.first, ruby: aa.sublist(1).join(':'))], style: state.mergeStyles()),
        ),
      ];
    }
    // [&male:female]
    if (src.startsWith('&') && src.contains(':')) {
      final match = RegExp(r'^&(.*):(.*)$').firstMatch(src);
      if (match != null) {
        return [
          state.textSpan(
            text: match.group(1),
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
          state.textSpan(text: '('),
          state.textSpan(
            text: match.group(2),
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
          state.textSpan(text: ')'),
        ];
      }
    }
    // color [ffffff]
    if (command.length == 6) {
      final hex = int.tryParse('0xff$command');
      if (hex != null) {
        state.push(TextStyle(color: Color(hex)), this, _CompType.color);
        return [];
      }
    }

    const codeStyle = TextStyle(color: Colors.redAccent);
    const boldStyle = TextStyle(fontWeight: FontWeight.bold);
    switch (command) {
      case '-': // color/font end closure, should be the last one
        state.pop((c) => true);
        return [];
      case 'f': // [f large] font
      case 'font':
      case 'fontSize':
        final tag = args.getOrNull(0)?.trim();
        if (tag == '-') {
          state.pop((c) => c.type == _CompType.fontSize);
          return [];
        } else {
          final bodySize = state.dialogStyleStack.getOrNull(0)?.style.fontSize ?? 16.0;
          final sizes = <String, double>{
            // "-", //30
            'x-small': 18, //18?
            'small': 24,
            'medium': 30,
            'large': 48,
            'x-large': 64,
          };
          final size = sizes[tag];
          if (size == null) break;
          state.push(TextStyle(fontSize: size / 30 * bodySize), this, _CompType.fontSize);
          return [];
        }
      case "r":
      case "sr":
      case "csr":
        return [state.textSpan(text: '\n')];
      case 'line':
        int length = double.tryParse(args.getOrNull(0) ?? '1')?.toInt() ?? 1;
        if (length < 1) length = 1;
        return [
          state.textSpan(
            text: '\u3000' * length,
            style: const TextStyle(decoration: TextDecoration.lineThrough),
          ),
        ];
      case '%1':
        return [
          state.textSpan(
            text: Transl.misc('Fujimaru').of(state.region),
            style: TextStyle(color: Colors.amber[800]),
          ),
        ];
      case 'i':
      case 'image':
        // npc languages etc, mostly inline
        final segs = args.getOrNull(0)?.split(':');
        final imgName = segs?.getOrNull(0), ruby = segs?.getOrNull(1);
        if (imgName != null) {
          final url = state.assetUrl.marks(imgName);
          return [
            WidgetSpan(
              child: CachedImage(
                imageUrl: url,
                showSaveOnLongPress: true,
                placeholder: (context, url) => Text.rich(state.textSpan(text: src)),
              ),
            ),
            if (ruby != null && ruby.isNotEmpty) TextSpan(text: '($ruby) '),
          ];
        }
        break;
      case 'scene':
        if (!filterData.scene) return [];
        return _buildImages([state.assetUrl.back(arg1n, state.fullscreen)]);
      // case 'sceneSet':
      //   if (!filterData.scene) return [];
      //   return _buildImages([assetUrl.back(arg2n,state.fullscreen)]);
      case 'bScene':
        if (!filterData.scene) return [];
        return _buildImages([for (final id in arg1.split(RegExp(r'[,，]'))) id.split(RegExp(r'[：:]'))[0]]);
      case 'masterScene':
        if (!filterData.scene) return [];
        return _buildImages(args.skip(1).take(2).map((e) => state.assetUrl.back(e, state.fullscreen)));
      // case 'masterSet':
      // case 'masterImageSet':
      //   if (!filterData.scene) return [];
      //   return _buildImages(args.skip(1).take(2).map((e) => assetUrl.image(e)));
      case 'pictureFrame':
      case 'pictureFrameTop':
        if (!filterData.scene) return [];
        // closure: [pictureFrame img] ... [pictureFrame]
        if (args.isEmpty) return [];
        return _buildImages([state.assetUrl.image(arg1)]);
      // case "horizontalImageSet":
      // case "verticalImageSet":
      case "imageChange":
        // case "imageSet":
        if (!filterData.scene) return [];
        if (args.length < 2) return [];
        return _buildImages([state.assetUrl.image(arg2)]);
      case 'se':
      case 'seLoop':
        if (!filterData.soundEffect) return [];
        if (args.isEmpty) break;
        final filename = args[0];
        String folder = "SE";
        if (filename.startsWith('ba')) {
          folder = 'Battle';
        } else if (filename.startsWith('ad')) {
          folder = 'SE';
        } else if (filename.startsWith('ar')) {
          folder = 'ResidentSE';
        } else if (filename.startsWith(RegExp(r'2\d_'))) {
          folder = 'SE_${filename.substring(0, 2)}';
        }
        return [
          WidgetSpan(
            child: SoundPlayButton(name: filename, url: state.assetUrl.audio(folder, filename), player: state.sePlayer),
          ),
        ];
      case 'cueSe':
      case "cueSeContinue":
        if (!filterData.bgm) return [];
        if (args.length < 2) break;
        return [
          WidgetSpan(
            child: SoundPlayButton(name: arg2, url: state.assetUrl.audio(arg1, arg2), player: state.sePlayer),
          ),
        ];
      case 'bgm':
      case 'jingle':
        if (!filterData.bgm) return [];
        if (args.isEmpty) break;
        final filename = args[0];
        return [
          WidgetSpan(
            child: SoundPlayButton(
              name: filename,
              url: state.assetUrl.audio(filename, filename),
              player: state.bgmPlayer,
            ),
          ),
        ];
      case 'tVoice': // valentine voice
      case 'tVoiceUser': // female/male voices
        if (!filterData.voice) return [];
        int count = min(command == 'tVoice' ? 1 : 2, (args.length / 2).floor());
        return [
          for (int index = 0; index < count; index++)
            WidgetSpan(
              child: SoundPlayButton(
                name: null,
                url: state.assetUrl.audio(args[index * 2], args[index * 2 + 1]),
                player: state.voicePlayer,
              ),
            ),
        ];
      case 'voice':
        if (!filterData.voice) return [];
        final result = _getCharaVoiceAssetUrl(state.assetUrl, arg1);
        return [
          if (result != null)
            WidgetSpan(
              child: SoundPlayButton(name: null, url: result.$1, player: state.voicePlayer),
            ),
        ];
      case 'movie':
      case 'criMovie':
        if (args.isEmpty) break;
        final url = state.assetUrl.movie(arg1);
        return [
          WidgetSpan(
            child: filterData.video
                ? GestureDetector(
                    onLongPress: () {
                      router.pushPage(VideoPlayPage(url: url, title: arg1));
                    },
                    child: MyVideoPlayer.url(url: url, autoPlay: filterData.autoPlayVideo),
                  )
                : MyVideoPlayer.defaultFailedBuilder(context, url, null),
          ),
        ];
      case 'selectionUse':
        return [
          state.textSpan(text: 'Selection Use: ', style: boldStyle),
          for (final arg in args) state.textSpan(text: '$arg ', style: codeStyle),
        ];
      case 'flag':
        return [
          state.textSpan(text: 'Flag: ', style: boldStyle),
          state.textSpan(text: 'Set '),
          if (args.isNotEmpty) state.textSpan(text: arg1, style: codeStyle),
          if (args.length > 1) ...[state.textSpan(text: ' to '), state.textSpan(text: arg2, style: codeStyle)],
        ];
      case 'label':
        return [
          state.textSpan(text: 'Label  ', style: boldStyle),
          for (final arg in args) state.textSpan(text: '$arg  ', style: codeStyle),
        ];
      case 'branch':
        return [
          state.textSpan(text: 'Branch: ', style: boldStyle),
          state.textSpan(text: 'Go to label '),
          for (final arg in args) state.textSpan(text: '$arg  ', style: codeStyle),
        ];
      case 'masterBranch':
        return [
          state.textSpan(text: 'Master Branch: ', style: boldStyle),
          for (final arg in args) state.textSpan(text: '$arg  ', style: codeStyle),
        ];
      case 'revivalBranch':
        return [
          state.textSpan(text: 'Revival Branch: ', style: boldStyle),
          for (final arg in args) state.textSpan(text: '$arg  ', style: codeStyle),
        ];
      case 'ifClear':
        final releaseId = int.tryParse(args.getOrNull(0) ?? '');
        return [
          state.textSpan(text: 'Condition: ', style: boldStyle),
          state.textSpan(text: 'If '),
          SharedBuilder.textButtonSpan(
            context: context,
            text: releaseId == null ? src : 'Common Release $releaseId',
            onTap: releaseId == null
                ? null
                : () {
                    router.push(url: Routes.commonReleaseI(releaseId), region: state.region);
                  },
          ),
        ];
      case 'else':
        return [state.textSpan(text: 'Condition: Else', style: boldStyle)];
      case 'endIf':
        return [state.textSpan(text: 'Condition: End If', style: boldStyle)];
      case 'branchQuestClear':
      case 'branchQuestNotClear':
        final label = args.getOrNull(0);
        final questId = int.tryParse(args.getOrNull(1) ?? "");
        final phase = args.getOrNull(2);
        final quest = db.gameData.quests[questId];
        bool notClear = command == 'branchQuestNotClear';
        return [
          state.textSpan(text: 'Branch: ', style: boldStyle),
          state.textSpan(text: 'Go to label '),
          state.textSpan(text: '$label', style: codeStyle),
          state.textSpan(text: ' if'),
          if (notClear) state.textSpan(text: ' NOT'),
          state.textSpan(text: ' cleared quest '),
          SharedBuilder.textButtonSpan(
            context: context,
            text: quest == null || quest.lDispName.isEmpty ? 'Quest $questId' : quest.lDispName,
            onTap: questId == null
                ? null
                : () {
                    router.push(url: Routes.questI(questId));
                  },
          ),
          if (phase != null) state.textSpan(text: ' phase $phase'),
        ];
      // case 'tVoiceUser': // valentine voice
      case 'align': // valentine voice
        return [];
      // ALWAYS ignore
      case 'backEffect':
      case 'backEffectStart':
      case 'backEffectPause':
      case 'backEffectDestroy':
      case 'backEffectStop':
      case 'bgmStop':
      case 'blur':
      case 'blurOff':
      case 'cameraFilter':
      case 'cameraHome':
      case 'cameraMove':
      case 'charaChange':
      case 'charaCrossFade':
      case 'charaDepth':
      case 'charaBackEffect':
      case 'charaBackEffectDestroy':
      case 'charaBackEffectStop':
      case 'charaEffect':
      case 'charaEffectDestroy':
      case 'charaEffectStop':
      case 'charaFace':
      case 'charaFaceFade':
      case 'charaFadeTime':
      case 'charaFadein':
      case 'charaFadeinFSL':
      case 'charaFadeinFSR':
      case 'charaFadeinFSSideL':
      case 'charaFadeinFSSideR':
      case 'charaFadeout':
      case 'charaFilter':
      case 'charaLayer':
      case 'charaMove':
      case 'charaMoveFSL':
      case 'charaMoveFSR':
      case 'charaMoveReturn':
      case 'charaMoveReturnFSL':
      case 'charaMoveReturnFSR':
      case 'charaMoveReturnFSSideL':
      case 'charaMoveReturnFSSideR':
      case 'charaMoveFSSideL':
      case 'charaMoveFSSideR':
      case 'charaMoveScale':
      case 'charaPut':
      case 'charaPutFSL':
      case 'charaPutFSR':
      case 'charaRoll':
      case 'charaRollMove':
      case 'charaScale':
      case 'charaSet':
      case 'charaShake':
      case 'charaShakeStop':
      case 'charaSpecialEffect':
      case 'charaSpecialEffectStop':
      case 'charaTalk':
      case 'clear':
      case 'communicationChara':
      case 'communicationCharaClear':
      case 'communicationCharaFace':
      case 'communicationCharaLoop':
      case 'cueSeStop':
      case 'cueSeVolume':
      case 'distortionstart':
      case 'distortionstop':
      case 'end':
      case 'effect':
      case 'effectDestroy':
      case 'effectStop':
      case 'enableFullScreen':
      case 'equipSet':
      case 'fadein':
      case 'fadeMove':
      case 'fadeout':
      case 'flashin':
      case 'flashout':
      case 'flashOff':
      case 'fowardEffect':
      case 'fowardEffectStart':
      case 'fowardEffectPause':
      case 'fowardEffectStop':
      case 'fowardEffectDestroy':
      case 'imageSet':
      case 'input':
      case 'maskin':
      case 'maskout':
      case 'messageOff':
      case 'messageShake':
      case 'masterSet':
      case 'masterImageSet':
      case 'overlayFadein':
      case 's': // dialog speed
      case 'sceneSet':
      case 'seStop':
      case 'seVolume':
      case 'shake':
      case 'shakeStop':
      case 'skip':
      case 'soundStopAll':
      case 'soundStopAllFade':
      case 'speed':
      case 'subBlur':
      case 'subBlurOff':
      case 'subCameraFilter':
      case 'subCameraOff':
      case 'subCameraOn':
      case 'subCameraMove':
      case 'subCameraHome':
      case 'subRenderDepth':
      case 'subRenderFadein':
      case 'subRenderFadeinFSL':
      case 'subRenderFadeinFSR':
      case 'subRenderFadeinFSSideL':
      case 'subRenderFadeinFSSideR':
      case 'subRenderMoveFSSideL':
      case 'subRenderMoveFSSideR':
      case 'subRenderFadeout':
      case 'subRenderMove':
      case 'subRenderMoveFSL':
      case 'subRenderMoveFSR':
      case 'talkNameBack':
      case 'wait':
      case 'wipeFilter':
      case 'wipein':
      case 'wipeout':
      case 'wipeOff':
      case 'turnPageOff':
      case 'turnPageOn':
      case 'twt':
      case 'wt':
      case 'fsmObjSetState':
      case 'fsmObjDestroy':
      case 'fsmObjLayer':
      case 'fsmObjSet':
      case 'tapSkip':
      case 'autoAndBackLog':
      case 'messageChange':
      case 'messageAlign':
        return [];
      default:
        if (_kSkipCommands000.contains(command)) return [];
        for (final prefix in const ['charaMove', 'subRender']) {
          if (command.startsWith(prefix)) return [];
        }
        break;
    }
    return [state.textSpan(text: '[$src]')];
  }

  (String url, String name)? _getCharaVoiceAssetUrl(AssetURL assetUrl, String name) {
    final segs = name.split('_');
    segs.removeWhere((e) => e.isEmpty);
    if (name.startsWith('NP_')) {
      return (assetUrl.audio('NoblePhantasm_${segs[1]}', name), name);
    } else if (segs.length >= 3) {
      final svtId = segs[0], fn = segs[2];
      if (fn.startsWith('B')) {
        if (fn.length == 4 && const ["B05", "B06", "B07", "B80", "B81", "B82"].contains(fn.substring(0, 3))) {
          return (assetUrl.audio('NoblePhantasm_$svtId', name.substring(svtId.length + 1)), 'NoblePhantasm/$name}');
        }
        return (assetUrl.audio('Servants_$svtId', name.substring(svtId.length + 1)), 'Servants/$name}');
      }
      return (assetUrl.audio('ChrVoice_$svtId', name.substring(svtId.length + 1)), 'ChrVoice/$name');
    }
    return null;
  }

  List<InlineSpan> _buildImages(Iterable<String?> urls) {
    return [
      for (final url in urls)
        // black, white
        if (url != null &&
            const [
              '/Back/back10000.png',
              '/Back/back10001.png',
              '/Back/back10000_1344_626.png',
              '/Back/back10001_1344_626.png',
              '/Image/back10000/back10000.png',
              '/Image/back10001/back10001.png',
              '/Image/cut063_cinema/cut063_cinema.png',
              '/Image/cut063_cinema_fs/cut063_cinema_fs.png',
            ].every((e) => !url.endsWith(e)))
          WidgetSpan(child: CachedImage(imageUrl: url, showSaveOnLongPress: true, viewFullOnTap: true)),
    ];
  }
}

abstract class ScriptComponent {
  final kHeaderLeading = ' ꔷ ';
  final headerStyle = const TextStyle(fontWeight: FontWeight.bold, fontSize: 16);
  final bodyStyle = const TextStyle(fontSize: 15);
  String src;
  ScriptComponent(this.src);

  List<InlineSpan> catchError(List<InlineSpan> Function() builder) {
    try {
      return builder();
    } catch (e) {
      if (kDebugMode) rethrow;
      return [
        const TextSpan(
          text: ' [Render Error!] ',
          style: TextStyle(color: Colors.red, fontWeight: .bold),
        ),
      ];
    }
  }

  @nonVirtual
  List<InlineSpan> build(BuildContext context, ScriptState state) {
    return catchError(() => buildContent(context, state));
  }

  // must catch error if directly called
  List<InlineSpan> buildContent(BuildContext context, ScriptState state);
}

List<String> _kSkipCommands000 = [
  //
  "advActorHide", "advActorShow", "advPlayAnimator", "advPrepare", "advRelease", "advSet", "autoAndBackLog",
  "backCameraColor", "backEffectStart", "backlogEnd", "backlogStart", "blur", "blurOff", "cameraFilter",
  "cameraHome", "cameraMove", "cameraMoveEase", "cameraMove～", "cameraRoll", "cameraRollMove", "capture",
  "captureRelease", "charaAttack", "charaClear", "charaCutStop", "charaCutin", "charaCutinPause", "charaCutinStart",
  "charaCutout", "charaDepth", "charaEffectEdgeBlur", "charaEffectEdgeBlurDestroy", "charaEffectEdgeBlurPause",
  "charaEffectEdgeBlurStart", "charaEffectEdgeBlurStop", "charaFace", "charaFaceFade", "charaFaceIcon", "charaFadeTime",
  "charaFadein", "charaFadeinFSL", "charaFadeinFSLNotNotch", "charaFadeinFSR", "charaFadeinFSRNotNotch",
  "charaFadeinFSSideL", "charaFadeinFSSideR", "charaFadeout", "charaFilter", "charaLayer", "charaMask", "charaMove",
  "charaMoveEase", "charaMoveEaseFSL", "charaMoveEaseFSR", "charaMoveEaseFSSideL", "charaMoveEaseFSSideR",
  "charaMoveFSL", "charaMoveFSR", "charaMoveFSSideL", "charaMoveFSSideR", "charaMoveReturn", "charaMoveReturnEase",
  "charaMoveReturnEaseFSL", "charaMoveReturnEaseFSR", "charaMoveReturnEaseFSSideL", "charaMoveReturnEaseFSSideR",
  "charaMoveReturnFSL", "charaMoveReturnFSR", "charaMoveReturnFSSideL", "charaMoveReturnFSSideR", "charaMoveScale",
  "charaMoveScaleEase", "charaPut", "charaPutFSL", "charaPutFSR", "charaPutFSSideL", "charaPutFSSideR",
  "charaRelativeLoopMove", "charaRelativeLoopMoveEase", "charaRelativeLoopMoveStop", "charaReturn", "charaRoll",
  "charaRollAxis", "charaRollAxisLoopStop", "charaRollMove", "charaRollMoveEx", "charaScale", "charaShadow",
  "charaShake", "charaShakeStop", "charaSpecialEffect", "charaSpecialEffectStop", "charaTalk", "clear",
  "communicationCharaClear", "communicationCharaFace", "communicationCharaStop", "delay", "delayStop",
  "distortionstart", "distortionstop", "enableFullScreen", "enableWaitLoadAssetWhenResume", "end",
  "endFade", "faceTalkScreen", "fadeMove", "fadein", "fadeout", "fadeout～", "flashOff", "flashin",
  "flashin～", "flashout", "fowardEffect～", "fsmObjDestroy", "fsmObjLayer", "fsmObjSet", "fsmObjSetFloat",
  "fsmObjSetState", "fsmObjSetString", "insertionAnimationEnd", "insertionAnimationSet",
  "insertionAnimationSetFSSideL", "insertionAnimationSetFSSideR", "insertionAnimationStart", "interruption",
  "jump", "k", "maskin", "maskout", "masterNameWidth", "messageAlign", "messageChange", "messageOff", "messageOn",
  "messageShake", "messageShakeStop", "messageSpeedForcedNormal", "notification", "overlayFadein", "overwrite",
  "page", "q", "questMessageOverwrite", "r", "rewardSwitch", "s", "scrollStop", "shake", "shakeStop", "skip",
  "soundStopAll", "soundStopAllEnd", "soundStopAllFade", "specialEffect", "speed", "spriteMaskOff", "spriteMaskSet",
  "stretchin", "stretchout", "subBlur", "subBlur2", "subBlur2Off", "subBlurOff", "subCameraHome", "subCameraMove",
  "subCameraMoveEase", "subCameraOff", "subCameraOn", "subCameraRoll", "subCameraRollMove", "subRenderDepth",
  "subRenderFadein", "subRenderFadeinFSL", "subRenderFadeinFSR", "subRenderFadeinFSSideL", "subRenderFadeinFSSideR",
  "subRenderFadeout", "subRenderMove", "subRenderMoveEase", "subRenderMoveEaseFSL", "subRenderMoveEaseFSR",
  "subRenderMoveEaseFSSideL", "subRenderMoveEaseFSSideR", "subRenderMoveFSL", "subRenderMoveFSR",
  "subRenderMoveFSSideL", "subRenderMoveFSSideR", "subRenderMoveScale", "subRenderMoveScaleEase", "subRenderScale",
  "subRenderShake", "subRenderShakeStop", "subStretch", "subStretchout", "tRaidShortName", "tapSkip", "tdelay",
  "turnPageOff", "turnPageOn", "twt", "wait", "warBoardTalkScreen", "warCharaFadein", "warEffectOff", "warEffectPiece",
  "warMoveCameraPiece", "warMoveCameraPos", "wipeFilter", "wipeOff", "wipein", "wipeout", "wt",
];
