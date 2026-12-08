/// The widget-tree inspection MCP tools.
///
/// `read_widget_tree`, `find_widgets`, and `read_screen_text` evaluate a tree
/// walk inside the running app, so they replace the hand-written
/// `walk(WidgetsBinding.instance.rootElement!)` snippets agents had to
/// compose before.
///
/// The snippets must compile in the target library's scope. They name only
/// `Widget`, `Element`, `Text`, `EditableText`, and `WidgetsBinding`, which
/// every library importing `package:flutter/material.dart` (or
/// `widgets.dart`) can see; the optional `libraryUri` argument selects such
/// a library when the root library does not import Flutter.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/vm_bridge.dart';
import 'package:mcp_server/mcp_server.dart';
import 'package:vm_service/vm_service.dart';

/// The `read_widget_tree` tool: an indented dump of the live element tree.
Future<CallToolResult> readWidgetTree(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final maxDepth = intArg(args, 'maxDepth', fallback: 12) ?? 12;
    final maxNodes = intArg(args, 'maxNodes', fallback: 400) ?? 400;
    if (maxDepth < 1 || maxNodes < 1) {
      return toolError('`maxDepth` and `maxNodes` must be at least 1.');
    }
    final typeFilter = args['typeFilter'] as String?;

    final bridge = await registry.resolve(args);
    final out = await _runSnippet(
      bridge,
      _treeWalk(maxDepth, maxNodes, typeFilter),
      libraryUri: args['libraryUri'] as String?,
    );
    return toolText(out);
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error reading the widget tree: $e');
  }
}

/// The `find_widgets` tool: matches widgets by type, key, or visible text.
///
/// [args] criteria combine with AND: `type` is a case-insensitive substring
/// of the widget class name, `key` of the key, `text` of the displayed
/// text of `Text` widgets and of `EditableText` controllers.
Future<CallToolResult> findWidgets(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final limit = intArg(args, 'limit', fallback: 20) ?? 20;
    if (limit < 1) return toolError('`limit` must be at least 1.');

    final bridge = await registry.resolve(args);
    final out = await _runSnippet(
      bridge,
      _findReport(
        limit,
        args['type'] as String?,
        args['key'] as String?,
        args['text'] as String?,
      ),
      libraryUri: args['libraryUri'] as String?,
    );
    return toolText(
      out == 'no-matching-widgets'
          ? 'No widgets matched. Combine `type` (substring of the widget '
                'class name), `key` (substring of the key), and `text` '
                '(substring of the displayed text) to narrow the search.'
          : out,
    );
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error finding widgets: $e');
  }
}

/// The `read_screen_text` tool: every visible text string on the screen.
///
/// This is the "confirm the screen, not the variable" check: after a state
/// injection, what is actually painted.
Future<CallToolResult> readScreenText(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final bridge = await registry.resolve(args);
    final out = await _runSnippet(
      bridge,
      _screenText(),
      libraryUri: args['libraryUri'] as String?,
    );
    return toolText(out);
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error reading screen text: $e');
  }
}

/// Runs [snippet] in the app and flattens the result to text.
Future<String> _runSnippet(
  VmBridge bridge,
  String snippet, {
  String? libraryUri,
}) async {
  final response = await bridge.evaluate(snippet, libraryUri: libraryUri);
  if (response is ErrorRef) {
    throw StateError(
      'The app rejected the tree walk. If the target library does not import '
      'package:flutter/material.dart or widgets.dart, pass the `libraryUri` '
      'of one that does.\n\n${response.message ?? "unknown"}',
    );
  }
  return (response as InstanceRef).valueAsString ?? '';
}

/// App-side text escaping, used by every snippet below.
const _esc =
    "String esc(String? s) { "
    "return (s ?? '').replaceAll('\\n', '\\\\n').replaceAll('\\r', ''); }";

String _treeWalk(int maxDepth, int maxNodes, String? typeFilter) =>
    '''
(() {
  int maxDepth = $maxDepth;
  int budget = $maxNodes;
  String? filter = ${dartStringLiteral(typeFilter)};
  final out = StringBuffer();
  String pad(int n) { final b = StringBuffer(); for (var i = 0; i < n; i++) { b.write('  '); } return b.toString(); }
  $_esc
  void walk(Element e, int depth) {
    if (budget <= 0) return;
    final w = e.widget;
    final t = w.runtimeType.toString();
    if (filter == null || t.toLowerCase().contains(filter)) {
      budget--;
      final key = w.key == null ? '' : ' ' + w.key.toString();
      String extra = '';
      if (w is Text) { extra = ' text=" \${esc(w.data)} "'; }
      if (w is EditableText) { extra = ' field=" \${esc(w.controller.text)} "'; }
      out.write(pad(depth));
      out.write(t);
      out.write(key);
      out.write(extra);
      out.write('\\n');
    }
    if (depth < maxDepth) { e.visitChildren((c) => walk(c, depth + 1)); }
  }
  try { walk(WidgetsBinding.instance.rootElement!, 0); } catch (err) {
    return 'walk-failed: ' + err.toString();
  }
  if (out.isEmpty) return '(no widgets matched typeFilter)';
  return out.toString();
})()''';

String _findReport(int limit, String? type, String? key, String? text) =>
    '''
(() {
  String? type = ${dartStringLiteral(type)};
  String? key = ${dartStringLiteral(key)};
  String? text = ${dartStringLiteral(text)};
  int limit = $limit;
  final out = StringBuffer();
  final path = <String>[];
  int index = 0;
  $_esc
  void walk(Element e) {
    if (index >= limit) return;
    final w = e.widget;
  ${widgetMatchPredicate(type, key, text)}
    if (match) {
      index++;
      out.write('#');
      out.write(index.toString());
      out.write(' ');
      out.write(t);
      if (keyText.isNotEmpty) { out.write(' key='); out.write(keyText); }
      if (data.trim().isNotEmpty) { out.write(' text="'); out.write(esc(data)); out.write('"'); }
      out.write('  [ancestors: ');
      out.write(path.join(' > '));
      out.write(']\\n');
    }
    path.add(t);
    e.visitChildren(walk);
    path.removeLast();
  }
  try { walk(WidgetsBinding.instance.rootElement!); } catch (err) {
    return 'walk-failed: ' + err.toString();
  }
  if (out.isEmpty) return 'no-matching-widgets';
  return out.toString();
})()''';

String _screenText() =>
    '''
(() {
  final texts = <String>[];
  $_esc
  void walk(Element e) {
    final w = e.widget;
    if (w is Text) {
      final d = (w.data ?? '').trim();
      if (d.isNotEmpty) { texts.add(esc(d)); }
    }
    if (w is EditableText) {
      final d = w.controller.text.trim();
      if (d.isNotEmpty) { texts.add('[field] ' + esc(d)); }
    }
    e.visitChildren(walk);
  }
  try { walk(WidgetsBinding.instance.rootElement!); } catch (err) {
    return 'walk-failed: ' + err.toString();
  }
  if (texts.isEmpty) return '(no text on screen)';
  return texts.join('\\n');
})()''';
