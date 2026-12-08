/// The `inject_state_variable` MCP tool.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:mcp_server/mcp_server.dart';
import 'package:vm_service/vm_service.dart';

/// Applies a state mutation by evaluating Dart code inside the app isolate.
///
/// Prefer `expression` — a single statement or expression, e.g.
/// `counterCubit.setValue(42)` or `authNotifier.login('tester', 'a@b.c')`.
///
/// `targetExpression` + `newValueExpression` builds `target = value`, which
/// only works for assignable (non-final) targets.
Future<CallToolResult> injectStateVariable(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final expression = args['expression'] as String?;
    final target = args['targetExpression'] as String?;
    final newValue = args['newValueExpression'] as String?;

    if (expression == null && (target == null || newValue == null)) {
      return toolError(
        'Provide either `expression`, or both `targetExpression` '
        'and `newValueExpression`.',
      );
    }

    final code = expression ?? '$target = $newValue';
    final libraryUri = args['libraryUri'] as String?;

    final bridge = await registry.resolve(args);
    final result = await bridge.evaluate(code, libraryUri: libraryUri);

    if (result is ErrorRef) {
      return toolError(
        'Injection failed.\n'
        'Expression: $code'
        '${libraryUri == null ? "" : "\nLibrary: $libraryUri"}\n'
        'Error: ${result.message ?? "unknown"}',
      );
    }

    final ref = result as InstanceRef;
    return toolText(
      'Applied `$code`\nReturned: ${ref.valueAsString ?? "<void>"}',
    );
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error injecting state: $e');
  }
}
