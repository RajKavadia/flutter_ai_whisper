/// The `list_active_state_holders` MCP tool.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/state_discoverer.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:mcp_server/mcp_server.dart';

/// Reports live state holders, or probes Dart expressions named in [args].
///
/// [args] may include `app`, `filter`, `expressions`, and `libraryUri`. On
/// Flutter Web, automatic enumeration is unavailable, so `expressions` is
/// required there — or call `suggest_state_holders` to derive the names from
/// the app's source.
Future<CallToolResult> listActiveStateHolders(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final bridge = await registry.resolve(args);
    final discoverer = StateDiscoverer(bridge);

    // `expressions` lets the agent name holders it found in the app's source.
    // This is required on Flutter Web, where enumeration is not possible.
    final expressions = (args['expressions'] as List?)?.cast<String>();

    final results = <Map<String, dynamic>>[];

    if (expressions != null && expressions.isNotEmpty) {
      results.addAll(
        await discoverer.probeExpressions(
          expressions,
          libraryUri: args['libraryUri'] as String?,
        ),
      );
    }

    results.addAll(await discoverer.discoverStateHolders());

    final filter = args['filter'] as String?;
    final filtered = filter == null || filter.isEmpty
        ? results
        : results
              .where(
                (h) => '${h['name'] ?? h['expression'] ?? ''}'
                    .toLowerCase()
                    .contains(filter.toLowerCase()),
              )
              .toList();

    if (filtered.isEmpty) {
      final hint = bridge.supportsClassList
          ? 'No state holders matched. Try a `filter`, pass `expressions` '
                'such as ["counterCubit.count"], or call suggest_state_holders '
                'to scan the app source for candidate names.'
          : 'Automatic enumeration is unavailable on Flutter Web, so nothing '
                'was found. Call suggest_state_holders to scan the app source '
                'for candidate names and probe them, or pass `expressions`, '
                'e.g. ["counterCubit.count", "authNotifier.isLoggedIn"].';
      return toolText(hint);
    }

    final json = StringBuffer();
    for (final h in filtered) {
      if (h.containsKey('expression')) {
        json.writeln('${h['expression']}  =>  ${h['value'] ?? h['error']}');
      } else {
        json.writeln(
          '${h['name']}  [${h['source']}]  '
          '${h['value'] == null ? '' : '=> ${h['value']}'}',
        );
      }
    }

    final footer = bridge.supportsClassList
        ? ''
        : '\n\n(note: Flutter Web — supply `expressions` or call '
              'suggest_state_holders to inspect named state)';

    return toolText('$json$footer');
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error listing state holders: $e');
  }
}
