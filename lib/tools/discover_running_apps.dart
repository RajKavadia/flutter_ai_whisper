/// The `discover_running_apps` MCP tool.
library;

import 'package:flutter_ai_whisper/discovery.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:mcp_server/mcp_server.dart';

/// Lists running Flutter apps and their VM Service URIs, plus the sessions
/// this server already holds.
///
/// Uses the Dart Tooling Daemon, so the agent never has to read or copy the
/// URI that `flutter run` prints to its console.
Future<CallToolResult> discoverRunningApps(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final workspace = args['workspaceFilter'] as String?;

    final apps = await VmServiceDiscovery.discoverApps(
      workspaceFilter: workspace,
    );

    final body = StringBuffer(VmServiceDiscovery.describe(apps));
    if (registry.sessions.isNotEmpty) {
      body
        ..write('\n\n')
        ..write(registry.describe());
    }
    return toolText(body.toString());
  } on Object catch (e) {
    return toolError(
      'Discovery failed: $e\n\n'
      'Falling back: pass the URI from the `flutter run` console '
      '(the "This app is linked to the debug service: ws://..." line) '
      'to connect_to_app.',
    );
  }
}
