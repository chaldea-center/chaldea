abstract class JsEngineInterface {
  void init();

  /// JSON.stringify returned object
  Future<String?> eval(String command, {String? name});

  void dispose();
}

class JsEngineLoadException implements Exception {
  final Object cause;
  final StackTrace stackTrace;
  final String? script;

  const JsEngineLoadException({required this.cause, required this.stackTrace, required this.script});

  @override
  String toString() => '${script ?? 'JavaScript runtime'}\n$cause';
}
