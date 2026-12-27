import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/tools/backup_backend/chaldea_backend.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/file_plus/file_plus_web.dart';
import 'package:chaldea/packages/packages.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/custom_dialogs.dart';
import 'package:chaldea/widgets/tile_items.dart';

import '../../auth/login_page.dart';
import '../../import_data/home_import_page.dart';
import 'github_backup_page.dart';

enum _RecoveryAction { history, other, file, server, github, startNew }

class UserDataPage extends StatefulWidget {
  UserDataPage({super.key});

  // Before Bootstrap there is no inner router. Keep all recovery routes on
  // the root navigator, including login when the local session is missing.
  static Future<void> showRecovery() async {
    final navigator = kAppKey.currentState!;
    Future<void> open(Widget page) => navigator.push<void>(MaterialPageRoute(builder: (_) => page));
    while (db.userDataRecoveryPending) {
      if (!navigator.mounted) return;
      _RecoveryAction? action = await showDialog<_RecoveryAction>(
        context: navigator.overlay!.context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            scrollable: true,
            title: Text(S.current.userdata_recovery_title),
            content: Text(S.current.userdata_recovery_message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, _RecoveryAction.startNew),
                child: Text(S.current.userdata_new_account),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, _RecoveryAction.other),
                child: Text(S.current.userdata_recovery_other),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, _RecoveryAction.history),
                child: Text(S.current.backup_history),
              ),
            ],
          ),
        ),
      );
      if (action == _RecoveryAction.other && navigator.mounted) {
        action = await showDialog<_RecoveryAction>(
          context: navigator.overlay!.context,
          builder: (context) => SimpleDialog(
            title: Text(S.current.restore),
            children: [
              for (final entry in {
                _RecoveryAction.file: S.current.import_backup,
                _RecoveryAction.server: '${S.current.userdata_download_backup} (Chaldea)',
                _RecoveryAction.github: 'GitHub',
              }.entries)
                SimpleDialogOption(onPressed: () => Navigator.pop(context, entry.key), child: Text(entry.value)),
              SimpleDialogOption(onPressed: () => Navigator.pop(context), child: Text(S.current.cancel)),
            ],
          ),
        );
      }
      if (!navigator.mounted) return;
      try {
        switch (action) {
          case _RecoveryAction.history:
            await open(_BackupHistoryPage());
          case _RecoveryAction.file:
            await _UserDataPageState.importUserData();
          case _RecoveryAction.server:
            if (!db.settings.secrets.isLoggedIn) await open(const LoginPage());
            if (db.settings.secrets.isLoggedIn) {
              final restored = await ChaldeaServerBackup().restore();
              if (restored != null) await applyRestored(restored);
            }
          case _RecoveryAction.github:
            await open(const GithubBackupPage());
          case _RecoveryAction.startNew:
            final confirmed = await SimpleConfirmDialog(
              title: Text(S.current.userdata_new_account),
              content: Text(S.current.userdata_new_account_confirm),
            ).showDialog(navigator.overlay!.context);
            if (confirmed == true) await db.restoreUserData(UserData());
          case _RecoveryAction.other:
          case null:
            break;
        }
      } catch (e, s) {
        logger.e('User data recovery failed', e, s);
        EasyLoading.showError(S.current.import_data_error(e));
      }
    }
  }

  // Commit restored data from any recovery or import entry: loading mask,
  // write with pre-restore backup, and success toast. Route pop and settings
  // persistence stay at the call sites.
  static Future<void> applyRestored(UserData data) async {
    await showEasyLoading(() => db.restoreUserData(data), mask: true);
    EasyLoading.showSuccess(S.current.import_data_success);
  }

  @override
  _UserDataPageState createState() => _UserDataPageState();
}

class _UserDataPageState extends State<UserDataPage> {
  Map<String, String> cachedFiles = {};
  List<String> onlineVersions = [];
  final _serverBackup = ChaldeaServerBackup();

  List<Directory> androidExternalDirs = [];

  @override
  void initState() {
    super.initState();
    if (PlatformU.isAndroid) {
      getExternalStorageDirectories().then((dirs) {
        if (dirs != null && mounted) {
          setState(() {
            androidExternalDirs = dirs;
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.current.userdata)),
      body: ListView(
        children: <Widget>[
          TileGroup(
            footer: ['All data saved here.', if (kIsWeb) 'Browser local data, may be cleared by browser!'].join('\n'),
            children: [
              // if (androidExternalDirs.length >= 2)
              //   SwitchListTile.adaptive(
              //     value: db.settings.useAndroidExternal,
              //     title: Text(S.current.app_data_use_external_storage),
              //     subtitle: Text(S.current.restart_to_apply_changes),
              //     onChanged: _migrateAndroidData,
              //   ),
              ListTile(
                title: Text(S.current.app_data_folder),
                subtitle: Text(db.paths.convertIosPath(db.paths.appPath)),
                onTap: () {
                  if (PlatformU.isWeb) {
                    EasyLoading.showInfo('Check it in IndexedDB');
                  } else if (PlatformU.isDesktop) {
                    openFile(db.paths.appPath);
                  } else {
                    EasyLoading.showInfo(S.current.open_in_file_manager);
                  }
                },
              ),
            ],
          ),
          TileGroup(
            header: S.current.userdata_sync_server,
            footer: S.current.userdata_sync_hint,
            children: [
              ListTile(title: Text(S.current.userdata_upload_backup), onTap: () => _serverBackup.backup()),
              ListTile(title: Text(S.current.userdata_download_backup), onTap: _restoreFromServer),
              if (PlatformU.isDesktop)
                SwitchListTile.adaptive(
                  title: Text(S.current.upload_before_close_app),
                  subtitle: Text('${S.current.disabled}/Removed'),
                  value: false,
                  onChanged: null,
                ),
            ],
          ),
          TileGroup(
            header: 'Github',
            children: [
              ListTile(
                title: const Text('Github Backup'),
                trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                onTap: () {
                  router.pushPage(const GithubBackupPage());
                },
              ),
            ],
          ),
          TileGroup(
            header: S.current.userdata_local,
            footer: S.current.settings_userdata_footer,
            children: <Widget>[
              if (kIsWeb || PlatformU.isMobile) ListTile(title: Text(S.current.save_as), onTap: saveAsUserData),
              ListTile(title: Text(S.current.backup), onTap: backupUserData),
              ListTile(
                title: Text(S.current.backup_history),
                trailing: const Icon(Icons.keyboard_arrow_right),
                onTap: () {
                  router.pushPage(_BackupHistoryPage());
                },
              ),
              ListTile(
                title: Text(S.current.import_backup),
                subtitle: const Text('userdata.json/*.json'),
                onTap: importUserData,
              ),
              ListTile(
                title: Text(S.current.clear_backup),
                onTap: () => showDialog(
                  context: context,
                  useRootNavigator: false,
                  builder: (context) => const _ClearBackupDialog(),
                ),
              ),
              ListTile(
                title: Text(S.current.import_userdata_more),
                subtitle: Text('${S.current.gallery_tab_name}-${S.current.general_import}'),
                trailing: const Icon(Icons.keyboard_arrow_right),
                enabled: db.gameData.isValid,
                onTap: () {
                  router.pushPage(ImportPageHome(), detail: false);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Future<void> importUserData() async {
    try {
      final file = await FilePickerU.pickFile(type: FileType.custom, allowedExtensions: ['json'], clearCache: true);
      final bytes = await file?.readAsBytes();
      if (bytes == null) return;
      final userdata = UserData.fromJson(jsonDecode(utf8.decode(bytes)));
      await UserDataPage.applyRestored(userdata);
    } catch (e, s) {
      logger.e('import user data failed', e, s);
      EasyLoading.showError(S.current.import_data_error(e));
    }
  }

  Future<void> _restoreFromServer() async {
    try {
      final restored = await _serverBackup.restore();
      if (restored != null) await UserDataPage.applyRestored(restored);
    } catch (e, s) {
      logger.e('restore server backup failed', e, s);
      EasyLoading.showError(S.current.import_data_error(e));
    }
  }

  Future saveAsUserData() async {
    final fn = 'chaldea-userdata-${DateFormat('yyyyMMddTHHmmss').format(DateTime.now())}.json';
    final content = jsonEncode(db.userData);
    if (kIsWeb) {
      kPlatformMethods.downloadString(content, fn);
    } else if (PlatformU.isMobile) {
      final fp = joinPaths(db.paths.tempDir, fn);
      await File(fp).writeAsString(content);
      if (mounted) return ShareX.shareFile(fp, context: context);
    }
  }

  Future backupUserData() async {
    return SimpleConfirmDialog(
      title: Text(S.current.backup),
      content: Text(db.paths.convertIosPath(db.paths.backupDir)),
      onTapOk: () async {
        final fps = await db.backupUserdata();
        String hint = '';
        if (fps.isEmpty) {
          hint += S.current.backup_failed;
        } else {
          hint += '${fps[0]}\n';
        }
        if (!mounted) return;
        showDialog(
          context: context,
          useRootNavigator: false,
          builder: (context) => SimpleConfirmDialog(
            title: Text(S.current.backup),
            content: Text(hint),
            showCancel: false,
            actions: [
              if (fps.isNotEmpty)
                PlatformU.isDesktop
                    ? TextButton(
                        child: Text(S.current.open),
                        onPressed: () {
                          openFile(db.paths.backupDir);
                        },
                      )
                    : TextButton(
                        child: Text(S.current.share),
                        onPressed: () {
                          Navigator.of(context).pop();
                          ShareX.shareFile(fps.first, context: context);
                        },
                      ),
            ],
          ),
        );
      },
    ).showDialog(context);
  }

  // ignore: unused_element
  Future<void> _migrateAndroidData(bool useExternal) async {
    Directory from, to;
    if (useExternal) {
      // from internal to external
      from = androidExternalDirs[0];
      to = androidExternalDirs[1];
    } else {
      // from external to internal
      from = androidExternalDirs[1];
      to = androidExternalDirs[0];
    }
    await showDialog(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(S.current.migrate_external_storage_title),
        content: Text('From:\n ${from.path}\nTo:\n${to.path}'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.current.cancel)),
          TextButton(
            onPressed: () async {
              db.paths.androidUseExternalStorage = useExternal;
              Navigator.of(context).pop();
              SimpleConfirmDialog(
                title: Text('⚠️ ${S.current.warning}'),
                content: Text(S.current.migrate_external_storage_manual_warning),
                showCancel: false,
              ).showDialog(context);
              final sp = await SharedPreferences.getInstance();
              sp.setBool('android_use_external', useExternal);
            },
            child: Text(S.current.migrate_external_storage_btn_no),
          ),
          TextButton(
            onPressed: () async {
              try {
                Navigator.of(context).pop();
                await showEasyLoading(() => _copyDirectory(from, to));
                final sp = await SharedPreferences.getInstance();
                sp.setBool('android_use_external', useExternal);
                if (context.mounted) {
                  SimpleConfirmDialog(
                    title: const Text('⚠️ Warning'),
                    content: Text(S.current.restart_to_apply_changes),
                    showCancel: false,
                  ).showDialog(context);
                }
                EasyLoading.dismiss();
              } catch (e, s) {
                logger.e('migrate android data to external failed', e, s);
                if (context.mounted) {
                  SimpleConfirmDialog(
                    title: const Text('⚠️ ERROR'),
                    content: Text(e.toString()),
                    showCancel: false,
                  ).showDialog(context);
                }
                EasyLoading.dismiss();
              }
            },
            child: Text(S.current.migrate_external_storage_btn_yes),
          ),
        ],
      ),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    await destination.create(recursive: true);
    await for (var entity in source.list(recursive: false)) {
      if (entity is Directory) {
        var newDirectory = Directory(p.join(destination.absolute.path, p.basename(entity.path)));
        await newDirectory.create(recursive: true);
        await _copyDirectory(entity.absolute, newDirectory);
      } else if (entity is File) {
        await entity.copy(p.join(destination.path, p.basename(entity.path)));
      }
      //  skip link
    }
  }
}

class _BackupHistoryPage extends StatefulWidget {
  _BackupHistoryPage();

  @override
  __BackupHistoryPageState createState() => __BackupHistoryPageState();
}

class __BackupHistoryPageState extends State<_BackupHistoryPage> {
  List<MapEntry<String, FileStat?>> validFiles = [];
  bool loading = true;
  Object? loadError;

  @override
  void initState() {
    super.initState();
    listBackups();
  }

  Future<void> listBackups() async {
    try {
      await _readBackups();
    } catch (e, s) {
      logger.e('Failed to list local backups', e, s);
      loadError = e;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _readBackups() async {
    final folder = db.paths.backupDirUser;
    if (PlatformU.isWeb) {
      for (final fp in FilePlusWeb.list()) {
        if (fp.startsWith('${FilePlusWeb.normalizePath(folder)}/') && fp.toLowerCase().endsWith('.json')) {
          validFiles.add(MapEntry(fp, null));
        }
      }
      validFiles.sort((a, b) => b.key.compareTo(a.key));
    } else {
      final dir = Directory(folder);
      if (await dir.exists()) {
        await for (var entry in dir.list()) {
          if (await FileSystemEntity.isFile(entry.path) && entry.path.toLowerCase().endsWith('.json')) {
            validFiles.add(MapEntry(entry.path, await entry.stat()));
          }
        }
      }
      validFiles.sort((a, b) => b.value!.modified.compareTo(a.value!.modified));
    }

    if (!db.userDataRecoveryPending) validFiles = validFiles.take(50).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.current.backup_history)),
      body: ListView.separated(
        itemBuilder: (context, index) {
          if (index == 0) {
            return Card(
              child: InkWell(
                onTap: PlatformU.isDesktop ? () => openFile(db.paths.backupDirUser) : null,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(db.paths.convertIosPath(db.paths.backupDirUser)),
                ),
              ),
            );
          }
          if (index > validFiles.length) {
            return ListTile(
              title: Text(loadError == null ? S.current.error_no_data_found : '${S.current.error}: $loadError'),
            );
          }
          final entry = validFiles[index - 1];
          return ListTile(
            title: Text(p.basenameWithoutExtension(entry.key)),
            subtitle: entry.value == null
                ? null
                : Text('${entry.value!.modified.toStringShort()}, ${(entry.value!.size ~/ 1000).format()}KB'),
            trailing: Wrap(
              children: [
                IconButton(
                  icon: const Icon(Icons.restore),
                  tooltip: S.current.import_data,
                  onPressed: () {
                    SimpleConfirmDialog(
                      title: Text(S.current.import_data),
                      content: Text(db.paths.convertIosPath(entry.key)),
                      onTapOk: () async {
                        try {
                          final jsonData = jsonDecode(await FilePlus(entry.key).readAsString());
                          final recovering = db.userDataRecoveryPending;
                          await UserDataPage.applyRestored(UserData.fromJson(jsonData));
                          if (recovering && context.mounted) Navigator.pop(context);
                        } catch (e) {
                          EasyLoading.showError(S.current.import_data_error(e));
                        }
                      },
                    ).showDialog(context);
                  },
                ),
                if (kIsWeb)
                  IconButton(
                    onPressed: () async {
                      try {
                        kPlatformMethods.downloadFile(await FilePlus(entry.key).readAsBytes(), p.basename(entry.key));
                      } catch (e) {
                        EasyLoading.showError(e.toString());
                      }
                    },
                    icon: const Icon(Icons.save),
                    tooltip: S.current.save,
                  ),
              ],
            ),
          );
        },
        separatorBuilder: (_, _) => kDefaultDivider,
        itemCount: validFiles.length + 1 + (!loading && (validFiles.isEmpty || loadError != null) ? 1 : 0),
      ),
    );
  }
}

class _ClearBackupDialog extends StatefulWidget {
  const _ClearBackupDialog();

  @override
  State<_ClearBackupDialog> createState() => _ClearBackupDialogState();
}

class _ClearBackupDialogState extends State<_ClearBackupDialog> {
  final Set<String> selectedFolders = {};

  @override
  Widget build(BuildContext context) {
    return SimpleConfirmDialog(
      title: Text(S.current.clear_backup),
      confirmText: S.current.clear,
      showOk: selectedFolders.isNotEmpty,
      scrollable: true,
      content: Column(
        children: [
          for (final folder in [db.paths.backupDirSettings, db.paths.backupDirUser])
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedFolders.contains(folder),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(folder == db.paths.backupDirSettings ? 'Settings Backup' : 'UserData Backup'),
              subtitle: Text(db.paths.convertIosPath(folder)),
              onChanged: (v) {
                setState(() {
                  if (v == true) {
                    selectedFolders.add(folder);
                  } else {
                    selectedFolders.remove(folder);
                  }
                });
              },
            ),
        ],
      ),
      onTapOk: () async {
        try {
          await showEasyLoading(() async {
            for (final folder in selectedFolders) {
              if (kIsWeb) {
                final prefix = '${FilePlusWeb.normalizePath(folder)}/';
                final files = FilePlusWeb.list().where((fp) => fp.startsWith(prefix)).toList();
                for (final fp in files) {
                  await FilePlus(fp).delete();
                }
              } else {
                final dir = Directory(folder);
                if (await dir.exists()) {
                  await dir.delete(recursive: true);
                  await dir.create(recursive: true);
                }
              }
            }
          }, mask: true);
          EasyLoading.showToast(S.current.done);
        } catch (e, s) {
          EasyLoading.showError(e.toString());
          logger.e('clear backups failed', e, s);
        }
      },
    );
  }
}
