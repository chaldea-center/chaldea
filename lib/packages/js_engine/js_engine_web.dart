import 'dart:js_interop';

import 'js_engine_interface.dart';

class JsEngine implements JsEngineInterface {
  @override
  void init() {}

  @override
  Future<String?> eval(String command, {String? name}) async {
    return _eval(command);
  }

  @override
  void dispose() {}
}

@JS('eval')
external String? _eval(String script);
