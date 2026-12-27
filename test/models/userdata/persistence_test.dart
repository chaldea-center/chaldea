import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:chaldea/models/local_data_file.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/file_plus/file_plus.dart';
import 'package:chaldea/utils/debounce.dart';

void main() {
  late Directory root;
  late File mainFile, mirror;
  late Directory history;

  UserData account(String name) => UserData(users: [User(name: name)]);
  String readName(File file) => UserData.fromJson(jsonDecode(file.readAsStringSync())).curUser.name;

  if (kIsWeb) {
    test('web mirrors recover silently and browser history stays manual', () async {
      Hive.init(null);
      await FilePlus.initiate();
      await db.paths.initRootPath(testAppPath: 'web-test');
      addTearDown(() => EasyDebounce.cancel('save_userdata'));
      final primary = FilePlus(db.paths.userDataPath);
      final copy = FilePlus('${primary.path}.bak');
      await db.loadLocalData();
      expect(db.userDataRecoveryPending, isFalse);
      await primary.writeAsString('{}');
      await copy.writeAsString(jsonEncode(account('web mirror')));
      await db.loadLocalData();
      expect(db.curUser.name, 'web mirror');
      expect(await primary.readAsBytes(), await copy.readAsBytes());
      final saved = FilePlus((await db.backupUserdata()).single);
      await primary.writeAsString('bad');
      await copy.writeAsString('bad');
      await db.loadLocalData();
      expect(db.userDataRecoveryPending, isTrue);
      await db.saveAll();
      expect(await primary.readAsString(), 'bad');
      expect(await copy.readAsString(), 'bad');
      await db.restoreUserData(UserData.fromJson(jsonDecode(await saved.readAsString())));
      expect(db.curUser.name, 'web mirror');
      expect(await primary.readAsBytes(), await saved.readAsBytes());
    });
    return;
  }

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('chaldea-persistence-');
    await db.paths.initRootPath(testAppPath: root.path);
    mainFile = File(db.paths.userDataPath);
    mirror = File('${mainFile.path}.bak');
    history = Directory(db.paths.backupDirUser);
  });
  setUp(() {
    mainFile.parent.createSync(recursive: true);
    history.createSync(recursive: true);
  });
  tearDown(() {
    EasyDebounce.cancel('save_userdata');
    for (final entry in root.listSync()) {
      entry.deleteSync(recursive: true);
    }
  });
  tearDownAll(() => root.deleteSync(recursive: true));

  test('fresh install and settings alone do not trigger recovery', () async {
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isFalse);
    await db.saveSettings();
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isFalse);
    await db.saveUserData();
    expect(readName(mainFile), 'Gudako');
    expect(mainFile.readAsBytesSync(), mirror.readAsBytesSync());
  });

  test('unusable account structures cannot synthesize a new user', () {
    for (final invalid in [
      '{}',
      '{"users":null}',
      '{"users":[]}',
      '{"users":[{}]}',
      '{"version":2,"users":[{"name":"legacy"}]}',
    ]) {
      expect(() => UserData.fromJson(jsonDecode(invalid)), throwsFormatException);
    }
    expect(UserData.fromJson(jsonDecode('{"version":3,"users":[{"name":"legacy"}]}')).curUser.name, 'legacy');
  });

  test('invalid primary is repaired from a legacy mirror, preserving the original', () async {
    mainFile.writeAsStringSync('{}');
    mirror.writeAsStringSync(jsonEncode(account('mirror')));
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isFalse);
    expect(db.curUser.name, 'mirror');
    expect(readName(mainFile), 'mirror');
    expect(mainFile.readAsBytesSync(), mirror.readAsBytesSync());
    final original = mainFile.parent.listSync().singleWhere((entry) => entry.path.endsWith('.back'));
    expect(File(original.path).readAsStringSync(), '{}');
  });

  test('a damaged mirror is quarantined before being replaced', () async {
    mainFile.writeAsStringSync(jsonEncode(account('current')));
    mirror.writeAsStringSync('bad');
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isFalse);
    expect(db.curUser.name, 'current');
    expect(readName(mirror), 'current');
    final originals = mainFile.parent.listSync().where((entry) => entry.path.endsWith('.back'));
    expect(originals.map((entry) => File(entry.path).readAsStringSync()), ['bad']);
  });

  test('a damaged input removed before reset does not block writing', () async {
    mainFile.writeAsStringSync('{}');
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isTrue);
    mainFile.deleteSync();
    await db.restoreUserData(account('fresh'));
    expect(readName(mainFile), 'fresh');
    expect(readName(mirror), 'fresh');
    expect(mainFile.parent.listSync().where((entry) => entry.path.endsWith('.back')), isEmpty);
  });

  test('valid primary wins over stale mirror and interrupted temporary write', () async {
    mainFile.writeAsStringSync(jsonEncode(account('current')));
    mirror.writeAsStringSync(jsonEncode(account('stale')));
    File('${mainFile.path}.tmp').writeAsStringSync('{"users":[');
    await db.loadLocalData();
    expect(db.curUser.name, 'current');
    expect(readName(mirror), 'current');
  });

  test('missing primary uses the mirror, missing both after a save requires recovery', () async {
    mirror.writeAsStringSync(jsonEncode(account('only copy')));
    await db.loadLocalData();
    expect(readName(mainFile), 'only copy');
    mainFile.deleteSync();
    mirror.deleteSync();
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isTrue);
    await db.saveAll();
    expect(mainFile.existsSync(), isFalse);
    expect(mirror.existsSync(), isFalse);
  });

  test('settings recover from their own mirror without triggering account recovery', () async {
    final settings = File(db.paths.settingsPath)..writeAsStringSync('{}');
    final old = LocalSettings()..misc.launchTimes = 37;
    final copy = File('${settings.path}.bak')..writeAsStringSync(jsonEncode(old));
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isFalse);
    expect(db.settings.misc.launchTimes, 37);
    await db.saveSettings();
    expect(settings.readAsBytesSync(), copy.readAsBytesSync());
  });

  test('a previously quarantined file triggers recovery even without history', () async {
    File('${mainFile.path}.123.back').writeAsStringSync('damaged');
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isTrue);
  });

  test('history is evidence, never an automatic recovery source', () async {
    final old = File('${history.path}/20261001T012345m-1.json')..writeAsStringSync(jsonEncode(account('history')));
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isTrue);
    expect(db.curUser.name, 'Gudako');
    expect(await db.backupUserdata(), isEmpty);
    await db.restoreUserData(UserData.fromJson(jsonDecode(old.readAsStringSync())));
    expect(db.userDataRecoveryPending, isFalse);
    expect(readName(mainFile), 'history');
    expect(history.listSync(), hasLength(1));
  });

  test('failed reads block autosave and preserve both originals on explicit reset', () async {
    mainFile.writeAsStringSync('{"users":');
    mirror.writeAsBytesSync([255, 0]);
    await db.loadLocalData();
    expect(db.userDataRecoveryPending, isTrue);
    db.notifyUserdata();
    expect(EasyDebounce.count(), 0);
    await db.saveAll();
    expect(await db.backupUserdata(disk: true), isEmpty);
    expect(mainFile.readAsStringSync(), '{"users":');
    expect(mirror.readAsBytesSync(), [255, 0]);
    await db.restoreUserData(UserData());
    expect(readName(mainFile), 'Gudako');
    expect(mainFile.readAsBytesSync(), mirror.readAsBytesSync());
    final originals = mainFile.parent.listSync().where((entry) => entry.path.endsWith('.back'));
    expect(
      originals.map((entry) => File(entry.path).readAsBytesSync()),
      unorderedEquals([
        utf8.encode('{"users":'),
        [255, 0],
      ]),
    );
    expect(history.listSync(), isEmpty);
  });

  test('a failed primary write does not replace memory or release recovery', () async {
    mainFile.writeAsStringSync('bad');
    await db.loadLocalData();
    final blocked = Directory('${mainFile.path}.tmp')..createSync();
    await expectLater(db.restoreUserData(account('retry')), throwsA(isA<FileSystemException>()));
    expect(db.userDataRecoveryPending, isTrue);
    expect(db.curUser.name, 'Gudako');
    expect(mainFile.readAsStringSync(), 'bad');
    blocked.deleteSync();
    await db.restoreUserData(account('retry'));
    expect(readName(mainFile), 'retry');
    expect(readName(mirror), 'retry');
  });

  test('a failed primary write rejects even when restoring the current instance', () async {
    mainFile.writeAsStringSync(jsonEncode(account('old')));
    await db.loadLocalData();
    final before = mainFile.readAsStringSync();
    final blocked = Directory('${mainFile.path}.tmp')..createSync();
    await expectLater(db.restoreUserData(db.userData), throwsA(isA<FileSystemException>()));
    expect(db.curUser.name, 'old');
    expect(mainFile.readAsStringSync(), before);
    blocked.deleteSync();
  });

  test('a failed mirror write keeps the committed account and retries it', () async {
    mainFile.writeAsStringSync(jsonEncode(account('old')));
    await db.loadLocalData();
    final blocked = Directory('${mirror.path}.tmp')..createSync();
    await db.restoreUserData(account('committed'));
    expect(db.userDataRecoveryPending, isFalse);
    expect(db.curUser.name, 'committed');
    expect(readName(mainFile), 'committed');
    expect(readName(mirror), 'old');
    blocked.deleteSync();
    EasyDebounce.fire('save_userdata');
    await Stream.periodic(
      const Duration(milliseconds: 10),
      (_) => readName(mirror),
    ).firstWhere((name) => name == 'committed').timeout(const Duration(seconds: 5));
  });

  test('queued saves use the restored account and preserve distinct history snapshots', () async {
    mainFile.writeAsStringSync(jsonEncode(account('old')));
    await db.loadLocalData();
    await Future.wait([db.saveUserData(), db.restoreUserData(account('new')), db.saveAll()]);
    expect(readName(mainFile), 'new');
    expect(readName(mirror), 'new');
    expect(readName(File(history.listSync().single.path)), 'old');
    final saves = await Future.wait([db.backupUserdata(), db.backupUserdata()]);
    expect(saves.first.single, isNot(saves.last.single));
    expect(history.listSync(), hasLength(3));
  });

  test('failed queue operations do not prevent later writes', () async {
    final storage = LocalDataFile(mainFile.path, 'test');
    final first = storage.serialized(() async => throw StateError('failure'));
    final next = storage.serialized(() => storage.write(account('later')));
    await expectLater(first, throwsStateError);
    await next;
    expect(readName(mainFile), 'later');
  });
}
