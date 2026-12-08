/// The `start_state_watch` and `stop_state_watch` MCP tools.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/watch/state_watch.dart';
import 'package:mcp_server/mcp_server.dart';

/// Starts polling expressions and reporting value changes.
///
/// [args] must carry `expressions` (Dart expressions such as
/// `["counterCubit.count"]`), and may carry `app`, `libraryUri`, and
/// `intervalSeconds` (default 2). Changes arrive as MCP log
/// notifications from the `state_watch` logger.
Future<CallToolResult> startStateWatch(
  StateWatchService service,
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final expressions = (args['expressions'] as List?)?.cast<String>();
    if (expressions == null || expressions.isEmpty) {
      return toolError(
        'Provide `expressions`, the Dart expressions to poll, e.g. '
        '["counterCubit.count", "authNotifier.isLoggedIn"].',
      );
    }
    final seconds = intArg(args, 'intervalSeconds', fallback: 2) ?? 2;
    if (seconds < 1) {
      return toolError('`intervalSeconds` must be at least 1.');
    }

    final bridge = await registry.resolve(args);
    final report = await service.start(
      bridge,
      expressions: expressions,
      interval: Duration(seconds: seconds),
      libraryUri: args['libraryUri'] as String?,
    );
    return toolText(
      '$report\n\nWatching every $seconds second(s); changes are sent as '
      'log notifications from the "state_watch" logger.',
    );
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error starting state watch: $e');
  }
}

/// Stops the expression watch.
Future<CallToolResult> stopStateWatch(StateWatchService service) async {
  await service.stop();
  return toolText('State watch stopped.');
}
