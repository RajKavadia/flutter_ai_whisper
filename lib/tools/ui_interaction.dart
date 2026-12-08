/// The UI interaction MCP tools: `tap_widget`, `enter_text`, and `swipe`.
///
/// Each tool locates widgets in the live element tree with the same
/// criteria `find_widgets` uses, then synthesizes pointer events through
/// `WidgetsBinding.instance.handlePointerEvent`, so the app's own gesture
/// recognizers respond — no test bindings, no instrumentation, debug mode.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/vm_bridge.dart';
import 'package:mcp_server/mcp_server.dart';
import 'package:vm_service/vm_service.dart';

/// The `tap_widget` tool: taps the center of the first matching widget.
///
/// [args] criteria are the same as `find_widgets`: `type`, `key`, `text`,
/// plus `index` (which match to tap, 0 by default). At least one criterion
/// is required.
Future<CallToolResult> tapWidget(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final criteria = _criteria(args);
    if (criteria == null) {
      return toolError(
        'Give at least one of `type`, `key`, or `text` to locate the widget '
        'to tap (same criteria as find_widgets), optionally with `index` to '
        'pick among multiple matches.',
      );
    }
    final index = intArg(args, 'index', fallback: 0) ?? 0;
    if (index < 0) return toolError('`index` must be 0 or more.');

    final bridge = await registry.resolve(args);
    final out = await _run(
      bridge,
      _withFinder(criteria, index, _tapAction),
      libraryUri: args['libraryUri'] as String?,
    );
    return toolText(out);
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error tapping: $e');
  }
}

/// The `enter_text` tool: fills a text field by writing its controller.
///
/// Setting the controller updates the field on the next frame. `onChanged`
/// does not fire for programmatic writes; pass `submit: true` to invoke the
/// field's `onSubmitted` handler with the new text.
Future<CallToolResult> enterText(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final text = args['text'] as String?;
    if (text == null) {
      return toolError('`text` is required.');
    }
    final criteria = _criteria(args);
    if (criteria == null) {
      return toolError(
        'Give at least one of `type`, `key`, or `text` to locate the field '
        '(same criteria as find_widgets), optionally with `index`.',
      );
    }
    final index = intArg(args, 'index', fallback: 0) ?? 0;
    if (index < 0) return toolError('`index` must be 0 or more.');
    final submit = args['submit'] == true;

    final bridge = await registry.resolve(args);
    final out = await _run(
      bridge,
      _withFinder(
        criteria,
        index,
        _enterAction(dartStringLiteral(text), submit),
      ),
      libraryUri: args['libraryUri'] as String?,
    );
    if (out == 'ok') {
      return toolText(
        'Filled the matched text field${submit ? ' and submitted it' : ''}. '
        'The field rebuilds on the next frame; onChanged does not fire for '
        'programmatic writes.',
      );
    }
    return toolText(out);
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error entering text: $e');
  }
}

/// The `swipe` tool: drags from a widget (or the screen center) by
/// [args]`direction`, `left`/`right`/`up`/`down`.
Future<CallToolResult> swipe(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final direction = (args['direction'] as String?)?.toLowerCase();
    const deltas = {
      'left': (-1.0, 0.0),
      'right': (1.0, 0.0),
      'up': (0.0, -1.0),
      'down': (0.0, 1.0),
    };
    if (direction == null || !deltas.containsKey(direction)) {
      return toolError(
        '`direction` is required: one of "left", "right", "up", or "down".',
      );
    }
    final distance = intArg(args, 'distance', fallback: 300) ?? 300;
    if (distance < 1) return toolError('`distance` must be at least 1.');

    final criteria = _criteria(args);
    final bridge = await registry.resolve(args);
    final (dx, dy) = deltas[direction]!;
    final out = await _run(
      bridge,
      _withFinder(
        criteria,
        intArg(args, 'index', fallback: 0) ?? 0,
        _swipeAction(
          direction,
          dx * distance.toDouble(),
          dy * distance.toDouble(),
        ),
      ),
      libraryUri: args['libraryUri'] as String?,
    );
    return toolText(out);
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error swiping: $e');
  }
}

/// The locate criteria extracted from [args], or null when none was given.
_Criteria? _criteria(Map<String, dynamic> args) {
  final type = args['type'] as String?;
  final key = args['key'] as String?;
  final text = args['text'] as String?;
  if ((type ?? '').isEmpty && (key ?? '').isEmpty && (text ?? '').isEmpty) {
    return null;
  }
  return _Criteria(type: type, key: key, text: text);
}

class _Criteria {
  const _Criteria({this.type, this.key, this.text});

  final String? type;
  final String? key;
  final String? text;
}

Future<String> _run(
  VmBridge bridge,
  String snippet, {
  String? libraryUri,
}) async {
  final response = await bridge.evaluate(snippet, libraryUri: libraryUri);
  if (response is ErrorRef) {
    throw StateError(
      'The app rejected the interaction. If the target library does not '
      'import package:flutter/material.dart or widgets.dart, pass the '
      '`libraryUri` of one that does.\n\n${response.message ?? "unknown"}',
    );
  }
  return (response as InstanceRef).valueAsString ?? '';
}

/// Builds the snippet that finds match [want] and runs [action] on it.
///
/// [action] runs inside the IIFE after `found` holds the matched `Element`.
/// With null [criteria] the root element matches, which for swipe means the
/// whole screen.
String _withFinder(_Criteria? criteria, int want, String action) =>
    '''
(() {
  String? type = ${dartStringLiteral(criteria?.type)};
  String? key = ${dartStringLiteral(criteria?.key)};
  String? text = ${dartStringLiteral(criteria?.text)};
  int want = $want;
  Element? found; int seen = 0;
  void walk(Element e) {
    if (found != null) return;
    final w = e.widget;
  ${widgetMatchPredicate(criteria?.type, criteria?.key, criteria?.text)}
    if (match) {
      if (seen == want) { found = e; return; }
      seen++;
    }
    e.visitChildren(walk);
  }
  try { walk(WidgetsBinding.instance.rootElement!); } catch (err) {
    return 'walk-failed: ' + err.toString();
  }
  if (found == null) return 'no-matching-widget';
  $action
})()''';

const _tapAction = '''
  final ro = found.findRenderObject();
  if (ro is! RenderBox) return 'no-render-box';
  final pos = ro.localToGlobal(ro.size.center(Offset.zero));
  WidgetsBinding.instance.handlePointerEvent(PointerDownEvent(position: pos));
  WidgetsBinding.instance.handlePointerEvent(PointerUpEvent(position: pos));
  return 'tapped ' + found.widget.runtimeType.toString() + ' at ' + pos.toString();''';

String _enterAction(String quotedText, bool submit) =>
    '''
  Element? field;
  void findField(Element e) {
    if (field != null) return;
    if (e.widget is EditableText) { field = e; return; }
    e.visitChildren(findField);
  }
  findField(found);
  if (field == null) return 'no-text-field-under-match';
  final et = field.widget as EditableText;
  et.controller.text = $quotedText;
  ${submit ? 'et.onSubmitted?.call($quotedText);' : ''}
  return 'ok';''';

String _swipeAction(String direction, double dx, double dy) =>
    '''
  Offset origin;
  if (found != null) {
    final ro = found.findRenderObject();
    if (ro is! RenderBox) return 'no-render-box';
    origin = ro.localToGlobal(ro.size.center(Offset.zero));
  } else {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    origin = (view.physicalSize / view.devicePixelRatio).center(Offset.zero);
  }
  final end = origin + Offset($dx, $dy);
  const steps = 10;
  WidgetsBinding.instance.handlePointerEvent(PointerDownEvent(position: origin));
  for (var i = 1; i < steps; i++) {
    final pos = Offset(origin.dx + ${dx.toStringAsFixed(1)} * i / steps, origin.dy + ${dy.toStringAsFixed(1)} * i / steps);
    WidgetsBinding.instance.handlePointerEvent(PointerMoveEvent(
      position: pos,
      timeStamp: Duration(milliseconds: (300 * i / steps).round()),
    ));
  }
  WidgetsBinding.instance.handlePointerEvent(PointerUpEvent(
    position: end,
    timeStamp: const Duration(milliseconds: 300),
  ));
  return 'swiped $direction from ' + origin.toString() + ' to ' + end.toString();''';
