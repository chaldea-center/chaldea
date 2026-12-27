import 'dart:async';
import 'dart:convert';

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
import 'local_data_file.dart';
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

  late final _accounts = LocalDataFile(paths.userDataPath, 'db.userdata', historyDir: paths.backupDirUser);
  late final _preferences = LocalDataFile(paths.settingsPath, 'db.settings');
  bool _storageReady = false;
  bool _userDataRecoveryPending = false;
  bool get userDataRecoveryPending => _userDataRecoveryPending;
  bool get _canSaveUserData => _storageReady && !_userDataRecoveryPending;

  // Set by notifyUserdata/notifySettings at mutation entry points; cleared
  // when the corresponding object is saved. The saving loop persists only
  // dirty data, plus a low-frequency full-hash fallback for unmarked changes.
  bool _userdataDirty = false;
  bool _settingsDirty = false;

  void notifyUserdata() {
    _userNotifier.sink.add(userData);
    if (!_canSaveUserData) return;
    _userdataDirty = true;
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
    _storageReady = true;
    settings.network.forceOnline = true;
    AppInfo.initiateForTest();
  }

  // methods
  Future<void> initiate() async {
    appBundleConfig = await AppBundleConfig.load();

    // init hive web fs first
    if (kIsWeb) {
      Hive.init(null);
      await FilePlus.initiate();
    } else {
      Hive.init(paths.hiveDir);
    }

    await loadLocalData();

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

  Future<void> loadLocalData() async {
    _storageReady = false;
    final loaded = await _accounts.read(UserData.fromJson);
    _userDataRecoveryPending = loaded == null && await _accounts.hasPreviousData();
    await loadSettings(null, loaded?.users.firstOrNull?.battleSim);
    // ItemCenter.init notifies listeners and schedules a save. Only enable
    // it once missing files have been distinguished from a failed load.
    _storageReady = true;
    if (loaded == null) {
      userData = UserData();
      return;
    }
    userData = loaded;
    _migrateLegacyEventItemCalc();
    // Persist collection numbers before removing their legacy persistence source.
    await saveSettings();
    await saveUserData();
  }

  Future<LocalSettings> loadSettings([String? fp, BattleSimUserData? legacyPins]) async {
    final file = fp == null ? _preferences : LocalDataFile(fp, 'db.settings');
    return settings =
        await file.read((data) => LocalSettings.fromJson(data, legacyPins: legacyPins)) ??
        (legacyPins == null ? LocalSettings() : LocalSettings.fromJson({}, legacyPins: legacyPins));
  }

  Future<void> saveAll() async {
    await saveUserData();
    await saveSettings();
  }

  Future<void> saveUserData() async {
    if (!_canSaveUserData) return;
    await _accounts.serialized(() async {
      _userdataDirty = false;
      if (!await _save(_accounts, userData)) _userdataDirty = true;
    });
  }

  Future<void> saveSettings() async {
    if (!_storageReady) return;
    await _preferences.serialized(() async {
      _settingsDirty = false;
      if (!await _save(_preferences, settings)) _settingsDirty = true;
    });
  }

  Future<bool> _save(LocalDataFile file, Object obj) async {
    final span = TaskObserver.start('${file.task}.save');
    var failed = true;
    try {
      await file.write(obj);
      failed = false;
      return true;
    } catch (e, s) {
      if (kAppKey.currentContext != null) EasyLoading.showError(e.toString());
      logger.e('saving file failed', e, s);
      return false;
    } finally {
      span.finish(failed: failed);
    }
  }

  Future<void> restoreUserData(UserData replacement) {
    return _accounts.serialized(() async {
      if (!_userDataRecoveryPending && (await backupUserdata()).isEmpty) {
        throw StateError('Failed to back up current user data, restore cancelled');
      }
      // Publish only after the primary write. A mirror failure must retry
      // the new account, never write the previous in-memory account back.
      var committed = false;
      try {
        await _accounts.write(
          replacement,
          onCommitted: () {
            committed = true;
            _userDataRecoveryPending = false;
            userData = replacement;
            notifyAppUpdate();
          },
        );
      } catch (e, s) {
        if (!committed) rethrow;
        // The primary file is what loads next launch; treat the restore as
        // succeeded and let the saving loop rewrite the stale mirror.
        logger.w('Post-commit write failed after restoring user data', e, s);
        _userdataDirty = true;
      }
    });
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

  int _lastBackupMicros = 0;

  String _backupTimestamp() {
    final now = DateTime.now();
    final micros = now.microsecondsSinceEpoch;
    _lastBackupMicros = micros > _lastBackupMicros ? micros : _lastBackupMicros + 1;
    return "${DateFormat('yyyyMMddTHHmmss').format(now)}-${(_lastBackupMicros % 1000000).toString().padLeft(6, '0')}";
  }

  Future<List<String>> backupUserdata({bool disk = false, bool memory = true}) async {
    if (!_canSaveUserData) return [];
    String timeStamp = _backupTimestamp();

    List<String> _saved = [];
    Future<void> _saveBytes(List<int> bytes, String fn) async {
      final fp = joinPaths(paths.backupDirUser, fn);
      try {
        await LocalDataFile.replace(fp, bytes);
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
    final timeStamp = _backupTimestamp();
    try {
      final memory = joinPaths(paths.backupDirSettings, 'settings-${timeStamp}m-${userData.appVer}.json');
      await LocalDataFile.replace(memory, utf8.encode(jsonEncode(settings)));
      final file = FilePlus(paths.settingsPath);
      if (file.existsSync()) {
        final disk = joinPaths(paths.backupDirSettings, 'settings-${timeStamp}d.json');
        await LocalDataFile.replace(disk, await file.readAsBytes());
      }
    } catch (e, s) {
      logger.e('backup settings failed', e, s);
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
