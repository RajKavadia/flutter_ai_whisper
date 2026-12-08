/// The `trigger_route_navigation` and `pop_route` MCP tools.
library;

import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:mcp_server/mcp_server.dart';
import 'package:vm_service/vm_service.dart';

/// Dart snippet that walks the element tree to find a `BuildContext` that sits
/// below a `Navigator`, then applies the navigation action.
///
/// `WidgetsBinding.instance.rootElement` sits *above* the Navigator, so
/// `Navigator.of(rootElement)` throws. Walking down to the first descendant
/// that resolves a Navigator works and needs no app-side instrumentation.
const _navigateViaTreeWalk = r'''(() {
  BuildContext? found;
  void walk(Element e) {
    if (found != null) return;
    try { Navigator.of(e, rootNavigator: true); found = e; return; } catch (_) {}
    e.visitChildren(walk);
  }
  try { walk(WidgetsBinding.instance.rootElement!); } catch (err) {
    return 'walk-failed: ' + err.toString();
  }
  if (found == null) return 'no-navigator-found';
  try {
    ACTION;
    return 'ok';
  } catch (err) {
    return 'action-failed: ' + err.toString();
  }
})()''';

/// Fallback for apps that expose a global navigator key.
const _navigateViaNavigatorKey = r'''(() {
  final state = navigatorKey.currentState;
  if (state == null) return 'no-navigatorKey-state';
  try { ACTION; return 'ok'; } catch (err) {
    return 'action-failed: ' + err.toString();
  }
})()''';

/// The Navigator calls each navigation mode maps to.
const _actions = {
  'push': "Navigator.of(found!, rootNavigator: true).pushNamed(ROUTE)",
  'replace':
      "Navigator.of(found!, rootNavigator: true).pushReplacementNamed(ROUTE)",
  'removeAll':
      "Navigator.of(found!, rootNavigator: true).pushNamedAndRemoveUntil(ROUTE, (route) => false)",
};

/// The Navigator-key fallback call for each mode.
const _keyActions = {
  'push': 'state.pushNamed(ROUTE)',
  'replace': 'state.pushReplacementNamed(ROUTE)',
  'removeAll': 'state.pushNamedAndRemoveUntil(ROUTE, (route) => false)',
};

/// Pushes (or replaces with, or clears the stack for) the named route in
/// [args] `routePath`.
///
/// Walks the element tree for a context below a `Navigator`. The route must
/// already be registered in the app. Returns an error result when it is not.
Future<CallToolResult> triggerRouteNavigation(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final routePath = args['routePath'] as String?;
    if (routePath == null || routePath.isEmpty) {
      return toolError('`routePath` is required.');
    }
    final mode = _mode(args);
    if (mode == null) {
      return toolError(
        '`mode` must be one of "push" (default), "replace", or '
        '"removeAll".',
      );
    }

    final quoted = dartStringLiteral(routePath);
    final action = _actions[mode]!.replaceAll('ROUTE', quoted);
    final keyAction = _keyActions[mode]!.replaceAll('ROUTE', quoted);

    final bridge = await registry.resolve(args);
    var lastFailure = 'unknown';
    final attempts = <({String template, String action})>[
      (template: _navigateViaTreeWalk, action: action),
      (template: _navigateViaNavigatorKey, action: keyAction),
    ];
    for (final (:template, :action) in attempts) {
      final response = await bridge.evaluate(
        template.replaceAll('ACTION', action),
      );

      final out = response is ErrorRef
          ? 'eval-error: ${response.message ?? "unknown"}'
          : (response as InstanceRef).valueAsString ?? '';

      if (out == 'ok') {
        final verb = switch (mode) {
          'replace' => 'Replaced the top route with "$routePath"',
          'removeAll' => 'Cleared the stack and pushed "$routePath"',
          _ => 'Pushed route "$routePath"',
        };
        return toolText('$verb.');
      }

      // An action failure means we reached a Navigator but it rejected the
      // route. Trying the other strategy would only mask the useful error,
      // so report this one and stop.
      if (out.startsWith('action-failed')) {
        return toolError(
          'Could not navigate to "$routePath". The Navigator '
          'rejected it — the route is most likely not registered in '
          'the app\'s routes table.\n\n$out',
        );
      }

      // No navigator reachable this way; try the next strategy.
      lastFailure = out;
    }

    return toolError('Could not navigate to "$routePath".\n$lastFailure');
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error navigating: $e');
  }
}

/// Pops the top route off the Navigator, when one can be popped.
///
/// Uses `maybePop`, so routes with a `PopScope`/`WillPopScope` guard or the
/// Android back-button handler are respected.
Future<CallToolResult> popRoute(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final bridge = await registry.resolve(args);
    var lastFailure = 'unknown';
    final attempts = <({String template, String action})>[
      (
        template: _navigateViaTreeWalk,
        action: 'Navigator.of(found!, rootNavigator: true).maybePop()',
      ),
      (template: _navigateViaNavigatorKey, action: 'state.maybePop()'),
    ];
    for (final (:template, :action) in attempts) {
      final response = await bridge.evaluate(
        template.replaceAll('ACTION', action),
      );

      final out = response is ErrorRef
          ? 'eval-error: ${response.message ?? "unknown"}'
          : (response as InstanceRef).valueAsString ?? '';

      if (out == 'ok') {
        return toolText('Popped the top route.');
      }
      if (out.startsWith('action-failed')) {
        return toolError('Could not pop the current route.\n\n$out');
      }
      lastFailure = out;
    }
    return toolError('Could not pop a route.\n$lastFailure');
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error popping route: $e');
  }
}

String? _mode(Map<String, dynamic> args) {
  final raw = args['mode'] as String?;
  if (raw == null || raw.isEmpty) return 'push';
  return _actions.containsKey(raw) ? raw : null;
}
