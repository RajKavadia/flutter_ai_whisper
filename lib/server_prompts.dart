/// MCP prompts and resources the server registers.
///
/// The prompts package the recipes from the README's "Prompts that work"
/// section as ready-made conversation starters; the resources expose the
/// live session list and the captured app logs as MCP resources.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:mcp_server/mcp_server.dart';

/// Registers the server's prompts.
void registerPrompts(Server server) {
  server.addPrompt(
    name: 'connect-and-list-state',
    description:
        'Connect to the running Flutter app and list the state you can see. '
        'On Flutter Web, read the app source and probe the top-level holders '
        'by name.',
    arguments: [],
    handler: (arguments) async => _userPrompt(
      'Connect to the running app and list the state you can see. On web, '
      'automatic enumeration is unavailable: call suggest_state_holders to '
      'derive names from the app source and probe them. Report each holder '
      'with its current value.',
    ),
  );

  server.addPrompt(
    name: 'set-state-and-confirm',
    description:
        'Set a piece of app state by calling the method the store already '
        'exposes, then confirm the screen actually changed.',
    arguments: [
      PromptArgument(
        name: 'target',
        description:
            'What to set, e.g. "the cart total" or "the counter value".',
        required: true,
      ),
      PromptArgument(
        name: 'value',
        description: 'The value to set, e.g. "19.99" or "42".',
        required: true,
      ),
    ],
    handler: (arguments) async => _userPrompt(
      'Set ${arguments['target']} to ${arguments['value']} by calling the '
      'method the store already exposes. If the page does not rebuild by '
      'itself, do it inside setState, then read the Text widgets '
      '(read_screen_text) to confirm. If something looks wrong, check '
      'read_app_logs for framework errors.',
    ),
  );

  server.addPrompt(
    name: 'open-route-and-verify',
    description: 'Open a named route, then verify what happened on screen.',
    arguments: [
      PromptArgument(
        name: 'route',
        description: 'Named route, e.g. "/profile".',
        required: true,
      ),
    ],
    handler: (arguments) async => _userPrompt(
      'Open the "${arguments['route']}" route with trigger_route_navigation, '
      'then come back and tell me whether the home page rebuilt: read the '
      'screen text on both routes to confirm.',
    ),
  );

  server.addPrompt(
    name: 'drive-the-ui',
    description:
        'Drive the running app like a user: tap widgets, fill fields, and '
        'swipe, confirming the screen after each step.',
    arguments: [
      PromptArgument(
        name: 'goal',
        description: 'What to accomplish, e.g. "log in as test@example.com".',
        required: true,
      ),
    ],
    handler: (arguments) async => _userPrompt(
      'In the running app, accomplish: ${arguments['goal']}. Use '
      'read_widget_tree or find_widgets to locate the controls, tap_widget '
      'to tap them, enter_text to fill fields, and swipe to scroll or '
      'dismiss. After each interaction, read_screen_text to confirm what '
      'the screen shows; on failure, read_app_logs for exceptions.',
    ),
  );
}

GetPromptResult _userPrompt(String text) => GetPromptResult(
  description: 'A flutter_ai_whisper working session.',
  messages: [
    Message(
      role: 'user',
      content: TextContent(text: text),
    ),
  ],
);

/// Registers the server's resources.
void registerResources(Server server, SessionRegistry registry) {
  server.addResource(
    uri: 'flutter-ai-whisper://sessions',
    name: 'Connected app sessions',
    description:
        'The apps this server is connected to, with the session ids other '
        'tools accept as their `app` argument.',
    mimeType: 'text/plain',
    handler: (uri, params) async => _text(uri, registry.describe()),
  );

  server.addResource(
    uri: 'flutter-ai-whisper://app-logs',
    name: 'Captured app logs',
    description:
        'The most recent stdout, stderr, and logging lines captured from '
        'the active app session.',
    mimeType: 'text/plain',
    handler: (uri, params) async {
      final session = registry.active;
      if (session == null) {
        return _text(uri, 'No app connected.');
      }
      final entries = session.bridge.logBuffer.recent(limit: 100);
      return _text(
        uri,
        entries.isEmpty
            ? 'No captured log lines yet.'
            : entries.map((entry) => entry.display).join('\n'),
      );
    },
  );
}

ReadResourceResult _text(String uri, String text) => ReadResourceResult(
  contents: [ResourceContentInfo(uri: uri, mimeType: 'text/plain', text: text)],
);
