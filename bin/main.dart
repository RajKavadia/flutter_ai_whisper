import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_ai_whisper/refresh/refresh_client.dart';
import 'package:flutter_ai_whisper/server_prompts.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/connect_to_app.dart';
import 'package:flutter_ai_whisper/tools/discover_running_apps.dart';
import 'package:flutter_ai_whisper/tools/inject_state_variable.dart';
import 'package:flutter_ai_whisper/tools/list_active_state_holders.dart';
import 'package:flutter_ai_whisper/tools/read_app_logs.dart';
import 'package:flutter_ai_whisper/tools/start_change_refresh.dart';
import 'package:flutter_ai_whisper/tools/suggest_state_holders.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/tools/trigger_route_navigation.dart';
import 'package:flutter_ai_whisper/tools/ui_interaction.dart';
import 'package:flutter_ai_whisper/tools/watch_state.dart';
import 'package:flutter_ai_whisper/tools/widget_tree.dart';
import 'package:flutter_ai_whisper/version.dart';
import 'package:flutter_ai_whisper/watch/state_watch.dart';
import 'package:mcp_server/mcp_server.dart';

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'vm-uri',
      abbr: 'u',
      help:
          'Optional VM Service WebSocket URI, used to connect at startup. '
          'Prefer omitting it: the connect_to_app tool discovers running '
          'apps automatically via the Dart Tooling Daemon, which matters '
          'because the URI printed by `flutter run` embeds a per-run auth '
          'code that goes stale on every relaunch.',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show usage.');

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    stderr.writeln(parser.usage);
    exit(2);
  }

  if (args.flag('help')) {
    stdout.writeln(
      'flutter_ai_whisper — MCP server for Flutter runtime state.\n',
    );
    stdout.writeln(parser.usage);
    return;
  }

  // The registry forwards app logs and reconnection notices to MCP logging,
  // so it needs the server. The server needs the registry to register its
  // tools. A nullable late-binding variable closes the cycle.
  Server? server;
  void sendLog(McpLogLevel level, String message, String logger) {
    server?.sendLog(level, message, logger: logger);
  }

  final registry = SessionRegistry(
    onNotice: (message) => sendLog(McpLogLevel.info, message, 'sessions'),
    onLog: (session, entry) {
      final level = switch (entry.stream) {
        'stderr' => McpLogLevel.error,
        'logging' when entry.level == 'SEVERE' => McpLogLevel.error,
        'logging' when entry.level == 'WARNING' => McpLogLevel.warning,
        _ => McpLogLevel.info,
      };
      sendLog(level, '[${session.id}] ${entry.message}', 'app');
    },
  );

  final startupUri = args.option('vm-uri');
  if (startupUri != null) {
    try {
      final session = await registry.connect(
        vmUri: startupUri,
        discovered: false,
      );
      stderr.writeln('Connected as session ${session.id}.');
    } on Object catch (e) {
      stderr.writeln('Startup connect failed: $e');
    }
  }

  final serverResult = await McpServer.createAndStart(
    config: McpServerConfig(
      name: 'flutter_ai_whisper',
      version: packageVersion,
      capabilities: const ServerCapabilities(
        tools: ToolsCapability(),
        resources: ResourcesCapability(),
        prompts: PromptsCapability(),
        logging: LoggingCapability(),
      ),
    ),
    transportConfig: TransportConfig.stdio(),
  );

  await serverResult.fold(
    (s) async {
      server = s;

      void register(
        String name,
        String description,
        Map<String, dynamic> inputSchema,
        ToolHandler handler,
      ) {
        s.addTool(
          name: name,
          description: description,
          inputSchema: inputSchema,
          handler: handler,
        );
      }

      register(
        'discover_running_apps',
        'Lists running Flutter/Dart apps with their VM Service URIs, using '
            'the Dart Tooling Daemon, plus the sessions this server already '
            'holds. Prefer this over copying a URI out of the `flutter run` '
            'console: the URI contains a per-run auth code, so it goes stale '
            'on every relaunch. Returns nothing if the app was not started by '
            '`flutter run` or an IDE.',
        {
          'type': 'object',
          'properties': {
            'workspaceFilter': {
              'type': 'string',
              'description':
                  'Optional substring to match against the workspace root, '
                  'e.g. "sample_app". Use when several apps are running.',
            },
          },
          'required': [],
        },
        (a) => discoverRunningApps(registry, a),
      );

      register(
        'connect_to_app',
        'Connects to a running Flutter app via its VM Service. Call this '
            'before the other tools. Safe to call with no arguments: it '
            'discovers running apps automatically via the Dart Tooling Daemon. '
            'Pass `vmUri` to target one specific app. The result names a '
            'session id that other tools accept as their `app` argument.',
        {
          'type': 'object',
          'properties': {
            'vmUri': {
              'type': 'string',
              'description':
                  'Full WebSocket URI including the auth code, e.g. '
                  '"ws://127.0.0.1:56660/RsqcVzTFmw0=/ws". Optional.',
            },
            'workspaceFilter': {
              'type': 'string',
              'description':
                  'Optional substring to match the workspace root during '
                  'auto-discovery.',
            },
          },
          'required': [],
        },
        (a) => connectToApp(registry, a),
      );

      register(
        'list_active_state_holders',
        'Lists active state providers, blocs, notifiers and other '
            'stateful references in the running app. On Flutter Web, automatic '
            'enumeration is impossible: pass `expressions` (Dart expressions '
            'naming the state, e.g. ["counterCubit.count"]) or call '
            'suggest_state_holders to derive the names from the app source.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'filter': {
              'type': 'string',
              'description': 'Case-insensitive substring filter on names.',
            },
            'expressions': {
              'type': 'array',
              'items': {'type': 'string'},
              'description':
                  'Dart expressions to evaluate and report, e.g. '
                  '["counterCubit.count", "authNotifier.isLoggedIn"].',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Optional library to evaluate in, e.g. '
                  '"package:my_app/pages/home_page.dart". Required to reach '
                  'private (_underscore) members, which are only in scope in '
                  'their own library. Defaults to the app root library.',
            },
          },
          'required': [],
        },
        (a) => listActiveStateHolders(registry, a),
      );

      register(
        'suggest_state_holders',
        'Scans a Flutter package\'s source (lib/**.dart) for state-holder '
            'names — top-level variables and classes named like Bloc, Cubit, '
            'Notifier, Controller, Store, etc. — and probes the variables live '
            'in their declaring libraries. This is the Flutter Web fallback '
            'for list_active_state_holders, and works unconnected as a source '
            'listing.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'packageRoot': {
              'type': 'string',
              'description':
                  'Absolute path of the Flutter package that contains lib/. '
                  'Required.',
            },
          },
          'required': ['packageRoot'],
        },
        (a) => suggestStateHolders(registry, a),
      );

      register(
        'inject_state_variable',
        'Modifies runtime state or triggers a state update '
            'function in the running app. Prefer `expression`, a single Dart '
            'statement such as "counterCubit.setValue(42)" or '
            '"authNotifier.login(\'tester\', \'a@b.c\')". '
            'targetExpression + newValueExpression instead builds '
            '"target = value", which fails for final variables.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'expression': {
              'type': 'string',
              'description': 'Full Dart statement to evaluate.',
            },
            'targetExpression': {
              'type': 'string',
              'description':
                  'Assignable target, e.g. "settings.notifications".',
            },
            'newValueExpression': {
              'type': 'string',
              'description': 'Value expression, e.g. "false".',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Optional library to evaluate in, e.g. '
                  '"package:my_app/pages/home_page.dart". Required to reach '
                  'private (_underscore) members. Defaults to the app root '
                  'library.',
            },
          },
          'required': [],
        },
        (a) => injectStateVariable(registry, a),
      );

      register(
        'trigger_route_navigation',
        'Triggers immediate route navigation using the active '
            'Navigator, by locating a BuildContext below it in the element '
            'tree. No app-side instrumentation required. `mode` selects '
            'push (default), replace, or removeAll.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'routePath': {
              'type': 'string',
              'description': 'Named route, e.g. "/profile" or "/settings".',
            },
            'mode': {
              'type': 'string',
              'description':
                  '"push" (default), "replace" (replace the top route), or '
                  '"removeAll" (clear the stack, then push).',
            },
          },
          'required': ['routePath'],
        },
        (a) => triggerRouteNavigation(registry, a),
      );

      register(
        'pop_route',
        'Pops the top route off the Navigator with maybePop, so pop '
            'guards (PopScope/WillPopScope) are respected.',
        {'type': 'object', 'properties': appParamSchema, 'required': []},
        (a) => popRoute(registry, a),
      );

      register(
        'read_widget_tree',
        'Dumps the live element tree of the running app, one widget per '
            'line with indentation, keys, and text contents. Use it to see '
            'the current widget hierarchy; use find_widgets to locate '
            'specific widgets and read_screen_text to check what the screen '
            'shows.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'maxDepth': {
              'type': 'integer',
              'description': 'Maximum tree depth to walk. Defaults to 12.',
            },
            'maxNodes': {
              'type': 'integer',
              'description': 'Maximum widgets to list. Defaults to 400.',
            },
            'typeFilter': {
              'type': 'string',
              'description':
                  'Optional case-insensitive substring of the widget type '
                  'to include, e.g. "Text" or "ListTile".',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Library whose scope the tree walk runs in. Only needed '
                  'when the root library does not import Flutter.',
            },
          },
          'required': [],
        },
        (a) => readWidgetTree(registry, a),
      );

      register(
        'find_widgets',
        'Finds widgets in the live tree by criteria combined with AND: '
            '`type` (substring of the widget class name), `key` (substring of '
            'the key), `text` (substring of the displayed text of Text widgets '
            'and text fields). Reports the match index, key, text, and '
            'ancestors. Pass the same criteria with the chosen `index` to '
            'tap_widget, enter_text, or swipe.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'type': {
              'type': 'string',
              'description': 'Widget class name substring, e.g. "Elevated".',
            },
            'key': {
              'type': 'string',
              'description': 'Key substring, e.g. "loginButton".',
            },
            'text': {
              'type': 'string',
              'description': 'Displayed text substring, e.g. "Sign in".',
            },
            'limit': {
              'type': 'integer',
              'description': 'Maximum matches. Defaults to 20.',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Library whose scope the tree walk runs in. Only needed '
                  'when the root library does not import Flutter.',
            },
          },
          'required': [],
        },
        (a) => findWidgets(registry, a),
      );

      register(
        'read_screen_text',
        'Returns every visible text string on the current screen (Text '
            'widgets and text fields). This is the "confirm the screen, not '
            'the variable" check after injecting state: the variable can hold '
            'the new value while the screen still shows the old one.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'libraryUri': {
              'type': 'string',
              'description':
                  'Library whose scope the tree walk runs in. Only needed '
                  'when the root library does not import Flutter.',
            },
          },
          'required': [],
        },
        (a) => readScreenText(registry, a),
      );

      register(
        'tap_widget',
        'Taps the center of a widget found by the same criteria as '
            'find_widgets (type/key/text, plus `index` among matches). '
            'Pointer events go through WidgetsBinding, so the app\'s own '
            'gesture recognizers respond exactly as to a real tap.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'type': {
              'type': 'string',
              'description': 'Widget class name substring, e.g. "Elevated".',
            },
            'key': {
              'type': 'string',
              'description': 'Key substring, e.g. "loginButton".',
            },
            'text': {
              'type': 'string',
              'description': 'Displayed text substring, e.g. "Sign in".',
            },
            'index': {
              'type': 'integer',
              'description':
                  'Which match to tap when several match. Defaults to 0.',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Library whose scope the finder runs in. Only needed '
                  'when the root library does not import Flutter.',
            },
          },
          'required': [],
        },
        (a) => tapWidget(registry, a),
      );

      register(
        'enter_text',
        'Fills a text field (EditableText/TextField found by type, key, '
            'or current text, with optional `index`) by writing its '
            'controller, then optionally invoking onSubmitted. The field '
            'updates on the next frame. onChanged does not fire for '
            'programmatic writes.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'text': {
              'type': 'string',
              'description': 'The text to put in the field.',
            },
            'type': {
              'type': 'string',
              'description': 'Widget class name substring, e.g. "TextField".',
            },
            'key': {
              'type': 'string',
              'description': 'Key substring of the field.',
            },
            'index': {
              'type': 'integer',
              'description':
                  'Which matching field to fill when several match. '
                  'Defaults to 0.',
            },
            'submit': {
              'type': 'boolean',
              'description':
                  'Also invoke the field\'s onSubmitted with the new text.',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Library whose scope the finder runs in. Only needed '
                  'when the root library does not import Flutter.',
            },
          },
          'required': ['text'],
        },
        (a) => enterText(registry, a),
      );

      register(
        'swipe',
        'Swipes from the center of a widget (found by type/key/text, with '
            'optional `index`) or from the screen center, in a direction '
            '(left/right/up/down) by `distance` logical pixels. Uses pointer '
            'events, so page views, lists, and dismissibles respond as to a '
            'real drag.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'direction': {
              'type': 'string',
              'description': '"left", "right", "up", or "down". Required.',
            },
            'distance': {
              'type': 'integer',
              'description': 'Distance in logical pixels. Defaults to 300.',
            },
            'type': {
              'type': 'string',
              'description': 'Widget class name substring to start from.',
            },
            'key': {
              'type': 'string',
              'description': 'Key substring of the widget to start from.',
            },
            'text': {
              'type': 'string',
              'description': 'Displayed text substring to start from.',
            },
            'index': {
              'type': 'integer',
              'description':
                  'Which match to start from when several match. '
                  'Defaults to 0.',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Library whose scope the finder runs in. Only needed '
                  'when the root library does not import Flutter.',
            },
          },
          'required': ['direction'],
        },
        (a) => swipe(registry, a),
      );

      register(
        'read_app_logs',
        'Returns the app log lines captured since connect: stdout '
            '(debug prints, Flutter framework errors), stderr, and '
            'dart:developer logging. The same lines are forwarded live to '
            'the MCP logging channel; this tool catches up on history.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'limit': {
              'type': 'integer',
              'description': 'Maximum number of lines. Defaults to 100.',
            },
            'stream': {
              'type': 'string',
              'description': '"stdout", "stderr", or "logging". Omit for all.',
            },
            'filter': {
              'type': 'string',
              'description':
                  'Case-insensitive substring filter on the message.',
            },
          },
          'required': [],
        },
        (a) => readAppLogs(registry, a),
      );

      final stateWatch = StateWatchService(
        (message, {required bool isError}) => sendLog(
          isError ? McpLogLevel.error : McpLogLevel.info,
          message,
          'state_watch',
        ),
      );

      register(
        'start_state_watch',
        'Polls Dart expressions (e.g. ["counterCubit.count"]) every few '
            'seconds and sends an MCP log notification from the "state_watch" '
            'logger whenever any value changes. Use it to observe side '
            'effects instead of re-reading by hand.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'expressions': {
              'type': 'array',
              'items': {'type': 'string'},
              'description':
                  'Dart expressions to poll, e.g. '
                  '["counterCubit.count", "authNotifier.isLoggedIn"].',
            },
            'intervalSeconds': {
              'type': 'integer',
              'description': 'Seconds between polls. Defaults to 2.',
            },
            'libraryUri': {
              'type': 'string',
              'description':
                  'Optional library to evaluate in, needed for private '
                  '(_underscore) names.',
            },
          },
          'required': ['expressions'],
        },
        (a) => startStateWatch(stateWatch, registry, a),
      );

      register(
        'stop_state_watch',
        'Stops the expression watch started with start_state_watch.',
        {'type': 'object', 'properties': {}, 'required': []},
        (_) => stopStateWatch(stateWatch),
      );

      final changeRefresh = ChangeRefreshService(
        createClient: (bridge) => VmRefreshClient(bridge),
        onReport: (message, {required bool isError}) => sendLog(
          isError ? McpLogLevel.error : McpLogLevel.info,
          message,
          'change_refresh',
        ),
      );

      register(
        'start_change_refresh',
        'Watches a Flutter package. Every interval (default 10 seconds), '
            'if Dart analysis reports no errors and a class or method body '
            'changed, loads that library into the running app and then '
            'evaluates only the changed class method. State methods run '
            'inside setState. Connect with connect_to_app first. The first '
            'pass only records a baseline.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'packageRoot': {
              'type': 'string',
              'description':
                  'Absolute path of the Flutter package that contains lib/.',
            },
            'intervalSeconds': {
              'type': 'integer',
              'description': 'How often to analyze. Defaults to 10.',
            },
          },
          'required': ['packageRoot'],
        },
        (a) => startChangeRefresh(registry, changeRefresh, a),
      );

      register(
        'refresh_changed_members',
        'Runs one change-refresh pass now. Uses the watched package, or '
            'packageRoot when the watch is not running. Does nothing until '
            'analysis reports no errors. Returns the changed class and method '
            'names and the result of each call.',
        {
          'type': 'object',
          'properties': {
            ...appParamSchema,
            'packageRoot': {
              'type': 'string',
              'description':
                  'Absolute path of the Flutter package. Optional while '
                  'start_change_refresh is running.',
            },
          },
          'required': [],
        },
        (a) => refreshChangedMembers(registry, changeRefresh, a),
      );

      register(
        'stop_change_refresh',
        'Stops the change-refresh interval started earlier.',
        {'type': 'object', 'properties': {}, 'required': []},
        (_) => stopChangeRefresh(changeRefresh),
      );

      registerPrompts(s);
      registerResources(s, registry);

      s.onDisconnect.listen((_) {
        unawaited(changeRefresh.stop());
        unawaited(stateWatch.stop());
        unawaited(registry.dispose());
        exit(0);
      });

      // Keep the isolate alive until the client disconnects.
      await Completer<void>().future;
    },
    (error) {
      stderr.writeln('Server failed: $error');
      exit(1);
    },
  );
}
