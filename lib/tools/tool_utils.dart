/// Shared helpers for tool implementations.
library;

import 'package:mcp_server/mcp_server.dart';

/// JSON schema fragment for the optional `app` session argument.
const Map<String, Object> appParamSchema = {
  'type': 'string',
  'description':
      'Optional connected app id from connect_to_app, e.g. "app-1". '
      'Defaults to the most recently connected app.',
};

/// A successful tool result carrying [text].
CallToolResult toolText(String text) =>
    CallToolResult(content: [TextContent(text: text)]);

/// A failed tool result (`isError: true`) carrying [text].
CallToolResult toolError(String text) =>
    CallToolResult(content: [TextContent(text: text)], isError: true);

/// Concatenates the text content of a tool result.
String textOf(CallToolResult result) => result.content
    .map((c) => c is TextContent ? c.text : c.toString())
    .join('\n');

/// Renders [value] as a single-quoted Dart string literal.
///
/// Used to inject caller-supplied strings into the Dart snippets the tools
/// evaluate inside the app, so quotes, dollar signs, and newlines in tool
/// arguments cannot break out of the string.
String dartStringLiteral(String? value) {
  final text = value ?? '';
  final escaped = text
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');
  return "'$escaped'";
}

/// Parses a non-negative integer argument, or returns [fallback].
int? intArg(Map<String, dynamic> args, String name, {int? fallback}) {
  final raw = args[name];
  if (raw == null) return fallback;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

/// App-side Dart code assigning `bool match` for a [Widget] held in `w`.
///
/// Shared by the tree walkers and interaction finders so every tool
/// matches widgets identically: `type` (class name substring), `key`
/// (key substring), `text` (displayed text substring), case-insensitive,
/// combined with AND. `Text.data` and `EditableText` controller text are
/// the visible text.
String widgetMatchPredicate(String? type, String? key, String? text) => '''
  final t = w.runtimeType.toString();
  final keyText = w.key == null ? '' : w.key.toString();
  String data = '';
  if (w is Text) { data = w.data ?? ''; }
  if (w is EditableText) { data = w.controller.text; }
  bool match = true;
  if (type != null && !t.toLowerCase().contains(type)) { match = false; }
  if (match && key != null && !keyText.toLowerCase().contains(key)) { match = false; }
  if (match && text != null && !data.toLowerCase().contains(text)) { match = false; }''';
