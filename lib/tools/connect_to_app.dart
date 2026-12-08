/// The `connect_to_app` MCP tool.
library;

import 'package:flutter_ai_whisper/discovery.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:mcp_server/mcp_server.dart';

/// Connects the server to a running Flutter app's VM Service.
///
/// [args] may contain `vmUri`. When omitted — or when the supplied URI fails
/// to connect — the tool falls back to discovering running apps through the
/// Dart Tooling Daemon, so the agent does not have to read `flutter run`
/// output.
///
/// The result names the new session id in the `app-1` form that other tools
/// accept as their `app` argument.
Future<CallToolResult> connectToApp(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  final uri = args['vmUri'] as String?;
  final workspaceFilter = args['workspaceFilter'] as String?;
  final failures = <String>[];

  if (uri != null && uri.isNotEmpty) {
    final result = await _tryConnect(registry, uri, discovered: false);
    // `isError` is nullable: null means success.
    if (result.isError != true) return result;
    failures.add(textOf(result).split('\n').first);
  }

  try {
    final apps = await VmServiceDiscovery.discoverApps(
      workspaceFilter: workspaceFilter,
    );

    if (apps.isEmpty) {
      return toolError(
        'Could not connect.\n\n'
        '${failures.isEmpty ? '' : '${failures.join("\n")}\n\n'}'
        'No running apps were found via the Dart Tooling Daemon.\n\n'
        'Make sure the app is running in debug mode with `flutter run`, '
        'then retry. Apps started outside `flutter run` or an IDE are '
        'not discoverable; for those, pass `vmUri` explicitly — take it '
        'from the "linked to the debug service" line, which includes the '
        'auth code that the bare app URL omits.',
      );
    }

    for (final app in apps) {
      final result = await _tryConnect(
        registry,
        app.vmServiceUri,
        discovered: true,
        workspaceFilter: workspaceFilter,
        name: app.name,
      );
      if (result.isError != true) {
        final origin = [
          'discovered automatically via DTD',
          if (app.name != null) app.name!,
          if (app.workspaceRoot != null) app.workspaceRoot!,
        ].join(' — ');
        return CallToolResult(
          content: [TextContent(text: '${textOf(result)}\n($origin)')],
        );
      }
      failures.add('${app.name ?? app.vmServiceUri}: connection failed');
    }
  } on Object catch (e) {
    failures.add('DTD discovery error: $e');
  }

  return toolError('Could not connect to any app.\n\n${failures.join("\n")}');
}

Future<CallToolResult> _tryConnect(
  SessionRegistry registry,
  String uri, {
  required bool discovered,
  String? workspaceFilter,
  String? name,
}) async {
  try {
    final session = await registry.connect(
      vmUri: uri,
      discovered: discovered,
      workspaceFilter: workspaceFilter,
      name: name,
    );
    final bridge = session.bridge;

    final features = <String>[
      'app id: ${session.id} (pass as the `app` argument to other tools)',
      'getClassList: ${bridge.supportsClassList ? "yes" : "no (Flutter Web)"}',
      'logs: stdout/stderr/logging streams are being captured '
          '(read_app_logs)',
    ];
    try {
      final root = await bridge.getRootLibrary();
      features.add('root library: ${root.uri ?? "unknown"}');
    } on Object {
      // Web targets without a root library still work for evaluation.
    }

    return toolText('Connected to $uri\n${features.join("\n")}');
  } on Object catch (e) {
    return toolError(
      'Could not connect to $uri\n'
      '$e\n\nCheck that the app is running and the URI is current '
      '(it contains a per-run auth code).',
    );
  }
}
