/// The `suggest_state_holders` MCP tool.
library;

import 'package:flutter_ai_whisper/refresh/package_sources.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/state_candidates.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/vm_bridge.dart';
import 'package:mcp_server/mcp_server.dart';
import 'package:vm_service/vm_service.dart';

/// Scans a Flutter package's source for state-holder names and probes the
/// live ones.
///
/// This is the Flutter Web fallback for `list_active_state_holders`, which
/// cannot enumerate the heap there: the scanner derives candidate
/// top-level variables and classes from `lib/**.dart` (using the same
/// name heuristics as the heap search), then evaluates each variable in
/// its declaring library against the connected app to confirm it is live.
Future<CallToolResult> suggestStateHolders(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  try {
    final packageRoot = args['packageRoot'] as String?;
    if (packageRoot == null || packageRoot.isEmpty) {
      return toolError(
        'Provide `packageRoot`, the Flutter package to scan (the folder that '
        'contains lib/).',
      );
    }

    final sources = await PackageSources().read(packageRoot);
    final candidates = scanStateCandidates(
      sources.map(
        (source) => (libraryUri: source.libraryUri, contents: source.contents),
      ),
    );
    final variables = candidates.where((c) => c.kind == 'variable').toList();
    final classes = candidates.where((c) => c.kind == 'class').toList();

    final bridge = await _tryResolve(registry, args);
    final probed = bridge == null
        ? const <_Probe>[]
        : await _probe(bridge, variables);

    final buffer = StringBuffer(
      'State-holder candidates from $packageRoot '
      '(${sources.length} libraries scanned):\n',
    );

    if (variables.isEmpty) {
      buffer.write(
        '\nNo state-like top-level variables found. Check that packageRoot '
        'is the app package itself, not a parent folder.\n',
      );
    } else {
      buffer.write(
        '\nTop-level variables${bridge == null ? '' : ' (probed live)'}:\n',
      );
      for (final probe in probed) {
        buffer
          ..write('  ${probe.candidate.name}')
          ..write(
            probe.candidate.type == null ? '' : ' : ${probe.candidate.type}',
          )
          ..write('  (${probe.candidate.libraryUri})');
        if (bridge != null) {
          buffer
            ..write('  => ')
            ..write(probe.summary);
        }
        buffer.write('\n');
      }
    }

    if (classes.isNotEmpty) {
      buffer
        ..write('\nClasses with state-like names:\n')
        ..write(
          '  On native targets list_active_state_holders finds their live '
          'instances by itself. On Flutter Web, reach them through the '
          'globals that hold them, or pass `expressions` such as '
          '["${classes.first.name.toLowerCase()}State"].\n',
        );
      for (final candidate in classes.take(50)) {
        buffer.write('  ${candidate.name} (${candidate.libraryUri})\n');
      }
    }

    buffer
      ..write(
        '\nEvaluate candidates in their own library: pass the candidate\'s '
        '`libraryUri` as libraryUri to list_active_state_holders or '
        'inject_state_variable, because top-level variables are private '
        'to their declaring library\'s scope.\n',
      )
      ..write(
        bridge == null
            ? '\n(not connected: names were derived from source only. Call '
                  'connect_to_app, then rerun to probe live values.)'
            : '',
      );
    return toolText(buffer.toString());
  } on StateError catch (e) {
    return toolError('$e');
  } catch (e) {
    return toolError('Error suggesting state holders: $e');
  }
}

/// Resolves the session when one is connected, and null otherwise.
///
/// An explicit `app` argument must name a session, and resolve then throws
/// when it does not. Without one, a disconnected registry downgrades to a
/// source-only listing.
Future<VmBridge?> _tryResolve(
  SessionRegistry registry,
  Map<String, dynamic> args,
) async {
  if (args['app'] != null) {
    return registry.resolve(args);
  }
  if (registry.active == null) return null;
  try {
    return await registry.resolve(args);
  } on StateError {
    return null;
  }
}

class _Probe {
  const _Probe(this.candidate, this.summary);

  final StateCandidate candidate;
  final String summary;
}

Future<List<_Probe>> _probe(
  VmBridge bridge,
  List<StateCandidate> candidates,
) async {
  final probes = <_Probe>[];
  for (final candidate in candidates) {
    try {
      final response = await bridge.evaluate(
        candidate.name,
        libraryUri: candidate.libraryUri,
      );
      if (response is ErrorRef) {
        probes.add(
          _Probe(candidate, 'error: ${response.message ?? "unknown"}'),
        );
      } else {
        final ref = response as InstanceRef;
        final className = ref.classRef?.name;
        final value = ref.valueAsString;
        probes.add(
          _Probe(
            candidate,
            value == null
                ? 'live ${className ?? "instance"}'
                : '$className = $value',
          ),
        );
      }
    } on Object catch (e) {
      probes.add(_Probe(candidate, 'error: $e'));
    }
  }
  return probes;
}
