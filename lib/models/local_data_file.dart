import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../packages/file_plus/file_plus.dart';
import '../packages/file_plus/file_plus_web.dart';
import '../packages/logger.dart';
import '../utils/task_observer.dart';

/// A primary JSON file and its synchronous mirror. History is only ever
/// inspected for evidence of a previous install, never loaded here.
class LocalDataFile {
  final String path;
  final String task;
  final String? historyDir;
  final _damaged = <String>{};
  Future<void> _tail = Future.value();
  bool _marked = false;

  LocalDataFile(this.path, this.task, {this.historyDir});

  String get _mirror => '$path.bak';
  String get _marker => '$path.saved';

  Future<T?> read<T>(T Function(Map<String, dynamic>) decode) async {
    _damaged.clear();
    _marked = false;
    T? result;
    for (final fp in [path, _mirror]) {
      try {
        final file = FilePlus(fp);
        if (!file.existsSync()) continue;
        final value = await TaskObserver.wall(
          '$task.load',
          () async {
            final text = await TaskObserver.wall('$task.read', file.readAsString);
            final data = TaskObserver.sync('$task.decode', () => jsonDecode(text));
            if (data is! Map<String, dynamic> || data.isEmpty) throw const FormatException('Empty or invalid data');
            return TaskObserver.sync('$task.objectify', () => decode(data));
          },
          phase: true,
          detail: 'backup=${fp != path}',
        );
        // Validate the mirror too so a damaged one is quarantined before
        // the next write replaces it.
        if (result == null) {
          result = value;
          if (fp != path) logger.i('Loaded $path from backup $fp');
        }
      } catch (e, s) {
        _damaged.add(fp);
        logger.e('Failed to load $fp', e, s);
      }
    }
    return result;
  }

  Future<bool> hasPreviousData() async {
    if (_damaged.isNotEmpty) return true;
    try {
      if (FilePlus(_marker).existsSync()) return true;
      bool isOriginal(String fp) => fp == path || fp == _mirror || (fp.startsWith('$path.') && fp.endsWith('.back'));
      final history = historyDir;
      if (kIsWeb) {
        final prefix = history == null ? null : '${FilePlusWeb.normalizePath(history)}/';
        return FilePlusWeb.list().any(
          (fp) => isOriginal(fp) || (prefix != null && fp.startsWith(prefix) && fp.toLowerCase().endsWith('.json')),
        );
      }
      final parent = File(path).parent;
      if (await parent.exists() && await parent.list().any((entry) => isOriginal(entry.path))) return true;
      if (history != null && await Directory(history).exists()) {
        return await Directory(history).list().any((entry) => entry.path.toLowerCase().endsWith('.json'));
      }
      return false;
    } catch (e, s) {
      logger.e('Cannot check for previous data at $path', e, s);
      return true;
    }
  }

  // Take the snapshot inside the queue so pending autosaves cannot replay
  // an old object after a manual restore. One failure must not poison the queue.
  Future<T> serialized<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> write(Object value, {void Function()? onCommitted}) async {
    final bytes = TaskObserver.sync('$task.encode', () => utf8.encode(jsonEncode(value)));
    await TaskObserver.wall('$task.write', () async {
      // Preserve both failed inputs before replacing either, including when
      // the user explicitly elects to start with an empty account.
      for (final fp in _damaged.toList()) {
        final source = FilePlus(fp);
        if (!source.existsSync()) {
          _damaged.remove(fp);
          continue;
        }
        final List<int> original;
        try {
          original = await source.readAsBytes();
        } catch (e, s) {
          // An unreadable input cannot be copied aside; do not block recovery.
          logger.w('Failed to read damaged file $fp', e, s);
          _damaged.remove(fp);
          continue;
        }
        await replace('$fp.${DateTime.now().microsecondsSinceEpoch}.back', original);
        _damaged.remove(fp);
      }
      await replace(path, bytes);
      onCommitted?.call();
      await replace(_mirror, bytes);
      if (historyDir != null && !_marked) {
        if (!FilePlus(_marker).existsSync()) await replace(_marker, [1]);
        _marked = true;
      }
    });
  }

  static Future<void> replace(String path, List<int> bytes) async {
    if (kIsWeb) {
      // A single IndexedDB put replaces the entire value.
      await FilePlus(path).writeAsBytes(bytes);
      return;
    }
    final target = File(path);
    await target.parent.create(recursive: true);
    final temp = File('$path.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(path);
  }
}
