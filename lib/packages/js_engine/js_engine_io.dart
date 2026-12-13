import 'package:flutter_js/flutter_js.dart';

import '../../utils/task_observer.dart';
import 'js_engine_interface.dart';

class JsEngine implements JsEngineInterface {
  JavascriptRuntime? _engine;

  @override
  void init() {
    _engine ??= TaskObserver.sync('solver.engine.create', () => getJavascriptRuntime(xhr: false));
  }

  @override
  Future<String?> eval(String command, {String? name}) async {
    final engine = _engine;
    if (engine == null) throw StateError('JavaScript engine is unavailable');
    final result = await TaskObserver.sync(
      name == 'solver_caller' ? 'solver.engine.solve' : 'solver.engine.script',
      () => engine.evaluateAsync(command),
    );
    if (result.isError) throw StateError(result.stringResult);
    return result.stringResult;
  }

  @override
  void dispose() {
    final engine = _engine;
    _engine = null;
    engine?.dispose();
  }
}
