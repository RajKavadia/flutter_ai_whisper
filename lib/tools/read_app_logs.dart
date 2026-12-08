/// The `read_app_logs` MCP tool.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:mcp_server/mcp_server.dart';

/// Returns the app log lines captured since connect.
///
/// [args] may carry `app`, `limit` (default 100), `stream`
/// (`stdout`, `stderr`, or `logging`), and a case-insensitive `filter`
/// substring.
///
/// The same lines are also forwarded live to the MCP logging channel, so
/// this tool is mainly for catching up on what was printed before.
Future<CallToolResult> readAppLogs(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final bridge = await registry.resolve(args);
    final limit = intArg(args, 'limit', fallback: 100);
    if (limit == null || limit < 1) {
      return toolError('`limit` must be a positive number of lines.');
    }
    final stream = args['stream'] as String?;
    if (stream != null && stream.isNotEmpty) {
      const valid = {'stdout', 'stderr', 'logging'};
      if (!valid.contains(stream)) {
        return toolError(
          '`stream` must be one of ${valid.join(", ")}, or omitted for all.',
        );
      }
    }
    final filter = args['filter'] as String?;

    final entries = bridge.logBuffer.recent(
      limit: limit,
      stream: stream,
      filter: filter,
    );
    if (entries.isEmpty) {
      return toolText(
        'No captured log lines'
        '${filter == null ? "" : " matching \"$filter\""}'
        '${stream == null ? "" : " on $stream"}. The buffer starts filling '
        'when connect_to_app succeeds; framework errors land on stdout in '
        'debug builds.',
      );
    }
    return toolText(entries.map((entry) => entry.display).join('\n'));
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error reading app logs: $e');
  }
}
