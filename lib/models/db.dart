import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:hive/hive.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chaldea/app/tools/item_center.dart';
import 'package:chaldea/models/runtime_data.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/image/image_viewer.dart';

import '../packages/app_info.dart';
import '../packages/language.dart';
import '../packages/method_channel/method_channel_chaldea.dart';
import '../packages/packages.dart';
import '../packages/split_route/split_route.dart';
import '../utils/task_observer.dart';
import 'gamedata/gamedata.dart';
import 'paths.dart';
import 'userdata/local_settings.dart';
import 'userdata/userdata.dart';

void _emptyCallback() {}

class _Database {
  // members
  final paths = PathManager();
  LocalSettings settings = LocalSettings();
  UserData _userData = UserData();

  UserData get userData => _userData;

  set userData(UserData userData) {
    _userData = userData;
    _userData.validate();
    itemCenter.init();
  }

  GameData _gameData = GameData();

  GameData get gameData => _gameData;

  set gameData(GameData gameData) {
    _gameData = gameData;
    if (settings.gameplay.normalizePinnedIds(gameData)) unawaited(saveSettings());
    _userData.validate();
    itemCenter.init();
  }

  RuntimeData runtimeData = RuntimeData();
  AppBundleConfig appBundleConfig = const AppBundleConfig();

  ItemCenter itemCenter = ItemCenter();

  // shortcut
  User get curUser => userData.curUser;

  UserPlan get curPlan_ => curUser.curPlan_;
  Map<int, SvtPlan> get curSvtPlan => curUser.curSvtPlan;
  VoidCallback notifyAppUpdate = _emptyCallback;

  // singleton
  static final _instance = _Database._internal();

  factory _Database() => _instance;

  _Database._internal() {
    _userNotifier = StreamController.broadcast();
    _settingNotifier = StreamController.broadcast();
    // _gameNotifier = ValueNotifier(gameData);
  }

  void dispose() {
    _userNotifier.close();
    _settingNotifier.close();
  }

  // listenable
  late final StreamController<UserData> _userNotifier;
  late final StreamController<LocalSettings> _settingNotifier;

  // late final ValueNotifier<GameData> _gameNotifier;

  // Set by notifyUserdata/notifySettings at mutation entry points; cleared
  // when the corresponding object is saved. The saving loop persists only
  // dirty data, plus a low-frequency full-hash fallback for unmarked changes.
  bool _userdataDirty = false;
  bool _settingsDirty = false;

  void notifyUserdata() {
    _userdataDirty = true;
    _userNotifier.sink.add(userData);
    EasyDebounce.debounce('save_userdata', const Duration(seconds: 10), () {
      saveUserData();
      saveSettings();
    });
  }

  void notifySettings() {
    _settingsDirty = true;
    _settingNotifier.sink.add(settings);
  }

  Widget onUserData(AsyncWidgetBuilder<UserData> builder) {
    return StreamBuilder(initialData: userData, stream: _userNotifier.stream, builder: builder);
  }

  Widget onSettings(AsyncWidgetBuilder<LocalSettings> builder) {
    return StreamBuilder(initialData: settings, stream: _settingNotifier.stream, builder: builder);
  }

  Future<void> initiateForTest({required String testAppPath}) async {
    await paths.initRootPath(testAppPath: testAppPath);
    Hive.init(paths.hiveDir);
    await loadSettings();
    settings.network.forceOnline = true;
    AppInfo.initiateForTest();
  }

  // methods
  Future<void> initiate() async {
    itemCenter.init();
    appBundleConfig = await AppBundleConfig.load();

    // init hive web fs first
    if (kIsWeb) {
      Hive.init(null);
      await FilePlus.initiate();
    } else {
      Hive.init(paths.hiveDir);
    }

    final loadedUserData = await loadUserData();
    await loadSettings(null, loadedUserData?.users.firstOrNull?.battleSim);
    if (loadedUserData != null) {
      userData = loadedUserData;
      _migrateLegacyEventItemCalc();
      // Persist collection numbers before removing their legacy persistence source.
      await saveSettings();
      await saveUserData();
    }

    SplitRoute.enableSplitView = settings.display.enableSplitView;
    if (settings.display.splitMasterRatio != null) {
      SplitRoute.defaultMasterRatio = settings.display.splitMasterRatio!;
    }

    await AppInfo.resolve(paths.appPath);
    MethodChannelChaldea.configMethodChannel();

    if (kIsWeb) usePathUrlStrategy();
    _startSavingLoop();
  }

  void _migrateLegacyEventItemCalc() {
    final legacy = settings.gameplay.legacyEventItemCalc;
    if (legacy == null || legacy.isEmpty) return;
    final user = userData.users.first;
    for (final entry in legacy.entries) {
      user.eventItemCalc.putIfAbsent(entry.key, () => entry.value);
    }
    settings.gameplay.legacyEventItemCalc = null;
  }

  /// return the [UserData] instance, don't assign to [userData]
  Future<UserData?> loadUserData([String? fp]) {
    return _loadWithBak<UserData?>(
      fp: fp ?? paths.userDataPath,
      task: 'db.userdata',
      fromJson: (data) => UserData.fromJson(data),
      onError: () => null,
    );
  }

  Future<LocalSettings> loadSettings([String? fp, BattleSimUserData? legacyPins]) async {
    return settings = await _loadWithBak<LocalSettings>(
      fp: fp ?? paths.settingsPath,
      task: 'db.settings',
      fromJson: (data) => LocalSettings.fromJson(data, legacyPins: legacyPins),
      onError: () => legacyPins == null ? LocalSettings() : LocalSettings.fromJson({}, legacyPins: legacyPins),
    );
  }

  static const _backSuffix = '.bak';

  Future<T> _loadWithBak<T>({
    required String fp,
    required String task,
    required T Function(dynamic) fromJson,
    T Function()? onError,
  }) async {
    Future<T> load(String _fp) async {
      return TaskObserver.wall(
        '$task.load',
        () async {
          final f = FilePlus(_fp);
          if (!f.existsSync()) {
            throw OSError('File not found: $fp');
          }
          final text = await TaskObserver.wall('$task.read', f.readAsString);
          final data = TaskObserver.sync('$task.decode', () => jsonDecode(text));
          return TaskObserver.sync('$task.objectify', () => fromJson(data));
        },
        phase: true,
        detail: 'backup=${_fp != fp}',
      );
    }

    final bakFp = fp + _backSuffix;

    if (!FilePlus(fp).existsSync() && !FilePlus(bakFp).existsSync() && onError != null) {
      return onError();
    }

    try {
      return await load(fp);
    } catch (e, s) {
      logger.e('Failed to load $fp', e, s);
      try {
        final f = FilePlus(fp);
        if (f.existsSync()) {
          final t = DateTime.now();
          FilePlus('$fp.${t.toSafeFileName()}.back').writeAsBytes(await f.readAsBytes());
        }
      } catch (e, s) {
        logger.e('Failed to dump bak for $fp', e, s);
      }
      try {
        return await load(bakFp);
      } catch (e, s) {
        logger.e('Failed to load $bakFp', e, s);
        if (onError != null) {
          return onError();
        }
        rethrow;
      }
    }
  }

  Future<void> saveAll() async {
    await saveUserData();
    await saveSettings();
  }

  Future<void> saveUserData() {
    _userdataDirty = false;
    return _saveWithBak(paths.userDataPath, userData, 'db.userdata');
  }

  Future<void> saveSettings() {
    _settingsDirty = false;
    return _saveWithBak(paths.settingsPath, settings, 'db.settings');
  }

  Future<void> _saveWithBak(String fp, Object obj, String task) async {
    final span = TaskObserver.start('$task.save');
    var failed = true;
    try {
      String content = TaskObserver.sync('$task.encode', () => jsonEncode(obj));
      await TaskObserver.wall('$task.write', () async {
        await FilePlus(fp).writeAsString(content, flush: true);
        await FilePlus(fp + _backSuffix).writeAsString(content, flush: true);
      });
      failed = false;
    } catch (e, s) {
      if (kAppKey.currentContext != null) {
        EasyLoading.showError(e.toString());
      }
      logger.e('saving file failed', e, s);
    } finally {
      span.finish(failed: failed);
    }
  }

  void _startSavingLoop() {
    const tickInterval = Duration(seconds: 10);
    // Dirty-flag ticks save promptly; every [hashFallbackTicks] ticks run a
    // full hash compare as the safety net for changes that missed the notify
    // calls. Normal exits are covered by saveAll() on background/close.
    const hashFallbackTicks = 60; // 10 minutes
    var tick = 0;
    String? _lastUserHash;
    String? _lastSettingHash;
    String _getHash(Object obj) {
      return TaskObserver.sync('db.fallback.hash', () => md5.convert(utf8.encode(jsonEncode(obj))).toString());
    }

    Timer.periodic(tickInterval, (timer) {
      TaskObserver.sync('db.heartbeat', () {
        try {
          if (_userdataDirty) {
            saveUserData();
          }
          if (_settingsDirty) {
            saveSettings();
          }
          tick += 1;
          if (_lastUserHash == null || tick % hashFallbackTicks == 0) {
            final _userHash = _getHash(userData);
            final _settingHash = _getHash(settings);
            if (_lastUserHash != null && _userHash != _lastUserHash) {
              saveUserData();
            }
            if (_lastSettingHash != null && _settingHash != _lastSettingHash) {
              saveSettings();
            }
            _lastUserHash = _userHash;
            _lastSettingHash = _settingHash;
          }
        } catch (e, s) {
          logger.e('save loop failed', e, s);
        }
      });
      TaskObserver.summaryIfDue();
    });
  }

  Future<List<String>> backupUserdata({bool disk = false, bool memory = true}) async {
    String timeStamp = DateFormat('yyyyMMddTHHmmss').format(DateTime.now());

    List<String> _saved = [];
    Future<void> _saveBytes(List<int> bytes, String fn) async {
      final fp = joinPaths(paths.backupDirUser, fn);
      try {
        await FilePlus(fp).create(recursive: true);
        await FilePlus(fp).writeAsBytes(bytes);
        _saved.add(fp);
      } catch (e, s) {
        logger.e('backup userdata failed', e, s);
      }
    }

    final _lastSavedFile = FilePlus(paths.userDataPath);
    if (memory) {
      await _saveBytes(utf8.encode(jsonEncode(userData)), '${timeStamp}m-${userData.appVer}.json');
    }
    if (disk && _lastSavedFile.existsSync()) {
      await _saveBytes(await _lastSavedFile.readAsBytes(), '${timeStamp}d.json');
    }
    if (_saved.isNotEmpty) {
      db.settings.misc.lastBackup = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    }
    return _saved;
  }

  Future<void> backupSettings() async {
    String timeStamp = DateFormat('yyyyMMddTHHmmss').format(DateTime.now());

    List<String> _saved = [];
    Future<void> _saveBytes(List<int> bytes, String fn) async {
      final fp = joinPaths(paths.backupDirSettings, fn);
      try {
        await FilePlus(fp).create(recursive: true);
        await FilePlus(fp).writeAsBytes(bytes);
        _saved.add(fp);
      } catch (e, s) {
        logger.e('backup settings failed', e, s);
      }
    }

    final _lastSavedFile = FilePlus(paths.settingsPath);
    await _saveBytes(utf8.encode(jsonEncode(settings)), 'settings-${timeStamp}m-${userData.appVer}.json');
    if (_lastSavedFile.existsSync()) {
      await _saveBytes(await _lastSavedFile.readAsBytes(), 'settings-${timeStamp}d.json');
    }
  }

  final AssetImage errorImage = const AssetImage('res/img/gudako.png');

  /// Only call this when [iconKey] SHOULD be saved to icon dir.
  /// If just want to use network image, use [CachedImage] instead.
  ///
  /// size of [Image] widget is zero before file is loaded to memory.
  /// wrap Container to ensure the placeholder size
  Widget getIconImage(
    String? iconUrl, {
    double? width,
    double? height,
    double? aspectRatio,
    BoxFit? fit,
    bool? preferPng,
    bool withBorder = true,
    EdgeInsetsGeometry? padding,
    WidgetBuilder? placeholder,
    LoadingErrorWidgetBuilder? errorWidget,
    VoidCallback? onTap,
  }) {
    Widget image;
    if (iconUrl == null || iconUrl.isEmpty) {
      image = Image(image: errorImage, width: width, height: height, fit: fit);
    } else {
      image = CachedImage(
        imageUrl: iconUrl,
        // cacheDir: paths.gameIconDir,
        width: width,
        height: height,
        aspectRatio: aspectRatio,
        cachedOption: CachedImageOption(
          fit: fit,
          errorWidget:
              errorWidget ??
              (context, url, e) => SizedBox(width: width, height: height, child: placeholder?.call(context)),
        ),
        placeholder: (context, _) => SizedBox(width: width, height: height, child: placeholder?.call(context)),
      );
    }
    if (padding != null) {
      image = Padding(padding: padding, child: image);
    }
    if (onTap != null) {
      image = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: image);
    }
    return image;
  }

  Dio get apiWorkerDio => DioE(
    BaseOptions(
      baseUrl: HostsX.workerHost,
      // baseUrl: kDebugMode ? 'http://localhost:8183' : ,
      headers: {
        'x-chaldea-ver': AppInfo.versionString,
        'x-chaldea-build': AppInfo.buildNumber,
        'x-chaldea-uuid': AppInfo.uuid,
        'x-chaldea-lang': Language.current.code,
        'x-chaldea-platform': PlatformU.operatingSystem,
        'x-chaldea-client': 'app',
      },
    ),
  );

  // @Deprecated('Use ChaldeaServerApi — see chaldea_server.dart')
  Dio get apiServerDio => DioE(
    BaseOptions(
      baseUrl: HostsX.apiHost,
      // baseUrl: kDebugMode ? 'http://localhost:8000/' : Hosts.apiHost,
      queryParameters: <String, String>{
        'key': AppInfo.uuid,
        'ver': AppInfo.versionString,
        'build': AppInfo.buildNumber.toString(),
        'lang': Language.current.code,
        'os': PlatformU.operatingSystem,
      },
      // validateStatus: _defaultValidateStat,
    ),
  );
}

final db = _Database();
// ignore: non_constant_identifier_names
ConstGameData get ConstData => db.gameData.constData;
