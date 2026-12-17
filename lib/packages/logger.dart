/// Since most messages of flutter console are helpless,
/// Wrap our logs inside a drawn box to make it easy to identify.

// ignore_for_file: unused_element

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:dio/dio.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:logger/logger.dart';

class _LoggerWrap {
  final _output = _AppLogOutput();
  late final Logger _l;

  _LoggerWrap() {
    DioException.readableStringBuilder = (DioException e) {
      final buffer = StringBuffer(
        'DioException [${e.response?.statusCode ?? ""} ${e.type.name}]: '
        '${e.requestOptions.method} ${e.requestOptions.uri}; ',
      );
      if (e.error != null) {
        buffer.write('Error: ${e.error}');
      }
      return buffer.toString();
    };
    _l = Logger(filter: ProductionFilter(), level: Level.trace, printer: _CustomPrettyPrinter(), output: _output);
  }

  void t(dynamic message, [dynamic error, StackTrace? stackTrace]) => log(Level.trace, message, error, stackTrace);

  void d(dynamic message, [dynamic error, StackTrace? stackTrace]) => log(Level.debug, message, error, stackTrace);

  void i(dynamic message, [dynamic error, StackTrace? stackTrace]) => log(Level.info, message, error, stackTrace);

  void w(dynamic message, [dynamic error, StackTrace? stackTrace]) => log(Level.warning, message, error, stackTrace);

  void e(dynamic message, [dynamic error, StackTrace? stackTrace]) => log(Level.error, message, error, stackTrace);

  void fetal(dynamic message, [dynamic error, StackTrace? stackTrace]) => log(Level.fatal, message, error, stackTrace);

  void log(Level level, dynamic message, [dynamic error, StackTrace? stackTrace]) =>
      _l.log(level, message, error: error, stackTrace: stackTrace);

  /// Console-only log, never written to the log file. Use it for expected and
  /// self-healing failures (e.g. image download retries), which would only
  /// pollute the log files that get attached to feedback reports.
  void console(dynamic message) {
    print(message);
  }

  bool isClosed() => _l.isClosed();

  Future<void> close() => _l.close();
}

/// default logger
final _LoggerWrap _logger = _LoggerWrap();

_LoggerWrap get logger => _logger;

extension LoggerUtils on Logger {
  static Future<void> initiateLoggerPath([String? fp]) => _logger._output.openFile(fp);

  /// fp, fp.1,...,fp.[maxCount], [maxSize] in bytes
  static void rollLogFiles(String fp, int maxBackup, int maxSize) {
    if (kIsWeb) {
      // debugPrint('ignore rolling log on web');
      return;
    }
    final stat = FileStat.statSync(fp);
    if (stat.type == FileSystemEntityType.notFound) return;
    if (stat.type != FileSystemEntityType.file) {
      throw FileSystemException('Log path is not a regular file', fp);
    }
    String _fpAt(int index) {
      return index == 0 ? fp : '$fp.$index';
    }

    if (stat.size >= maxSize) {
      for (int i = maxBackup - 1; i >= 0; i--) {
        var _f = File(_fpAt(i));
        if (_f.existsSync()) _f.renameSync(_fpAt(i + 1));
      }
    }
  }
}

class _AppLogOutput extends LogOutput {
  static const _startupLogLimit = 256;

  final _console = ConsoleOutput();
  ListQueue<String>? _startupLogs = kIsWeb ? null : ListQueue<String>();
  IOSink? _sink;
  bool _fileFailed = false;

  Future<void> openFile(String? path) async {
    if (kIsWeb || path == null) {
      _startupLogs = null;
      return;
    }
    if (_startupLogs == null || _sink != null) return;
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      if (_startupLogs == null || _sink != null) return;
      LoggerUtils.rollLogFiles(path, 5, 10 * 1024 * 1024);
      final sink = _sink = file.openWrite(mode: FileMode.writeOnlyAppend);
      unawaited(sink.done.then<void>((_) {}, onError: _disableFile));
      // Start the stream so flush waits for the actual open, even without a log entry.
      sink.add(const <int>[]);
      await sink.flush();

      final startupLogs = _startupLogs;
      _startupLogs = null;
      if (startupLogs != null) {
        for (final text in startupLogs) {
          sink.writeln(text);
        }
      }
    } catch (e) {
      _disableFile(e);
    }
  }

  @override
  void output(OutputEvent event) {
    _console.output(event);
    final startupLogs = _startupLogs;
    if (startupLogs != null) {
      if (startupLogs.length == _startupLogLimit) startupLogs.removeFirst();
      startupLogs.addLast(event.lines.join('\n'));
      return;
    }
    try {
      _sink?.writeln(event.lines.join('\n'));
    } catch (e) {
      _disableFile(e);
    }
  }

  void _disableFile(Object error) {
    if (_fileFailed) return;
    _fileFailed = true;
    print('Application file logging disabled: $error');
    unawaited(destroy());
  }

  @override
  Future<void> destroy() async {
    final sink = _sink;
    _sink = null;
    _startupLogs = null;
    try {
      await sink?.close();
    } catch (e) {
      _disableFile(e);
    }
  }
}

class _CustomPrettyPrinter extends PrettyPrinter {
  _CustomPrettyPrinter() : super(methodCount: 2, errorMethodCount: 8, colors: false, printEmojis: false);

  final _ignoredErrors = <String>{};

  bool _tryIgnore(Object? exception) {
    if (exception is DioException) {
      final dioError = exception.error;
      if (dioError is! Exception) return false;
      exception = dioError;
    }
    if (exception is SocketException) {
      exception = SocketException(exception.message, osError: exception.osError, address: exception.address);
    }
    if (exception is IOException) {
      return !_ignoredErrors.add(exception.toString());
    }
    return false;
  }

  @override
  List<String> log(LogEvent event) {
    final messageStr = stringifyMessage(event.message);
    StackTrace _fmtStackTrace(Object? s) {
      final lines = (s ?? StackTrace.current).toString().split('\n');
      lines.removeWhere((line) => line.contains('chaldea/packages/logger.dart') || line == '<asynchronous suspension>');
      if (kIsWeb && lines.isNotEmpty && lines.first.trim() == "Error") {
        lines.removeAt(0);
      }
      return StackTrace.fromString(lines.join('\n'));
    }

    if (_tryIgnore(event.error)) {
      return [];
    }

    dynamic error = event.error;
    StackTrace stackTrace = (error is DioException ? error.stackTrace : event.stackTrace) ?? StackTrace.current;
    String? stackTraceStr;

    if (event.level == Level.trace) {
      stackTraceStr = null;
    } else {
      stackTraceStr = formatStackTrace(
        _fmtStackTrace(stackTrace),
        error != null || event.level > Level.error ? errorMethodCount : methodCount,
      );
    }
    if ((error is DioException && kReleaseMode) || (error is SilentException && error.silent)) {
      stackTraceStr = null;
    }
    if (error is DioException) {
      final respData = error.response?.data;
      String? detail;
      if (respData is List<int>) {
        try {
          detail = utf8.decode(respData);
        } catch (e) {
          //
        }
      }
      detail ??= respData?.toString() ?? "";

      if (detail.length > 1000) detail = "\n${detail.substring(0, 1000)}";

      List<String> lines = error.stackTrace.toString().split('\n');
      while (lines.isNotEmpty && (lines.last.contains('package:flutter/src') || lines.last.contains('(dart:'))) {
        lines.removeLast();
      }
      lines.insertAll(0, {
        error.requestOptions.uri.toString(),
        if (error.response != null) error.response!.realUri.toString(),
      });
      error = error.copyWith(
        error: '${error.error}$detail',
        stackTrace: StackTrace.fromString(lines.take(10).join('\n')),
        message: error.response?.statusCode == 404 ? "" : null,
      );
    }
    String? errorStr = error?.toString();
    if (error is CheckedFromJsonException && error.innerStack != null) {
      errorStr = '$errorStr\nInnerStack:\n${error.innerStack}';
    }
    if (printEmojis && errorStr != null) {
      errorStr = (PrettyPrinter.defaultLevelEmojis[event.level] ?? '') + errorStr;
    }
    String timeStr = DateTime.fromMillisecondsSinceEpoch(event.time.millisecondsSinceEpoch).toString();

    String levelStr = event.level.toString().split('.').last.toUpperCase();

    final fullMessageStr = '[$timeStr][$levelStr] $messageStr';

    const addBottom = kDebugMode;

    final lines = <String>[
      if (stackTraceStr != null)
        ...stackTraceStr.split('\n').where((line) => line != '<asynchronous suspension>').take(20),
      ?errorStr,
      fullMessageStr,
    ];
    if (lines.length > 1) {
      for (int index = 0; index < lines.length - 1; index++) {
        lines[index] = '├ ${lines[index]}';
      }
      lines[lines.length - 1] = (addBottom ? '├ ' : '└-') + lines[lines.length - 1];
      if (addBottom) {
        lines.add('└---------');
      }
    }
    return lines;
  }
}

class SilentException implements Exception {
  final dynamic message;
  final bool silent;

  SilentException(this.message, {this.silent = true});

  @override
  String toString() {
    return "SilentException: $message";
  }
}
