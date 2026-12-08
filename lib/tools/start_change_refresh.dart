/// The `start_change_refresh`, `refresh_changed_members`, and
/// `stop_change_refresh` MCP tools.
library;

import 'package:flutter_ai_whisper/refresh/analysis_gate.dart';
import 'package:flutter_ai_whisper/refresh/change_refresh.dart';
import 'package:flutter_ai_whisper/refresh/package_sources.dart';
import 'package:flutter_ai_whisper/refresh/refresh_client.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/vm_bridge.dart';
import 'package:mcp_server/mcp_server.dart';

/// Owns the single active change-refresh watch.
///
/// The watch binds to the [VmBridge] it was started with; sessions keep
/// their bridge across automatic reconnections, so the watch survives an
/// app restart.
class ChangeRefreshService {
  /// Creates a service that builds one [RefreshClient] per started watch.
  ChangeRefreshService({
    required RefreshClient Function(VmBridge bridge) createClient,
    required this.onReport,
  }) : _createClient = createClient;

  final RefreshClient Function(VmBridge bridge) _createClient;

  /// Reports every non-tick pass, as MCP log notifications.
  final void Function(String message, {required bool isError}) onReport;

  ChangeRefreshWatch? _watch;
  VmBridge? _bridge;

  /// Whether the interval is armed.
  bool get isRunning => _watch?.isRunning ?? false;

  /// The watched package, when a watch has been started or bound.
  String? get packageRoot => _watch?.packageRoot;

  /// Arms a fresh watch on [bridge], replacing any previous one.
  Future<String> start(
    VmBridge bridge, {
    required String packageRoot,
    required Duration interval,
  }) async {
    await stop();
    _bridge = bridge;
    _watch = ChangeRefreshWatch(
      controller: ChangeRefreshController(
        readSources: PackageSources().read,
        analyze: DartAnalyzeGate().analyze,
        client: _createClient(bridge),
      ),
      onReport: onReport,
    );
    return _watch!.start(packageRoot: packageRoot, interval: interval);
  }

  /// Runs one pass against the bound package.
  Future<RefreshReport> refreshNow() {
    final watch = _watch;
    if (watch == null) {
      throw StateError(
        'Change refresh has no package. Pass packageRoot or call '
        'start_change_refresh first.',
      );
    }
    return watch.refreshNow();
  }

  /// Whether the bound app connection is open.
  bool get isConnected => _bridge?.isConnected ?? false;

  /// Stops the interval and clears the watch.
  Future<void> stop() async {
    await _watch?.stop();
    _watch = null;
    _bridge = null;
  }
}

/// Starts the interval watch that refreshes the app after clean analysis.
Future<CallToolResult> startChangeRefresh(
  SessionRegistry registry,
  ChangeRefreshService service,
  Map<String, dynamic> args,
) async {
  final packageRoot = args['packageRoot'];
  if (packageRoot is! String || packageRoot.isEmpty) {
    return _error('Provide `packageRoot`, the Flutter package to analyze.');
  }
  final rawInterval = args['intervalSeconds'];
  final seconds = rawInterval == null
      ? 10
      : rawInterval is num
      ? rawInterval.toInt()
      : null;
  if (seconds == null || seconds < 1) {
    return _error('`intervalSeconds` must be a number of seconds, at least 1.');
  }

  try {
    final bridge = await registry.resolve(args);
    final message = await service.start(
      bridge,
      packageRoot: packageRoot,
      interval: Duration(seconds: seconds),
    );
    return CallToolResult(
      content: [
        TextContent(
          text:
              '$message\n'
              'Watching every $seconds seconds. When analysis reports no '
              'errors, the server loads the changed library and then '
              'evaluates only that class method. State methods run inside '
              'setState.',
        ),
      ],
    );
  } on StateError catch (error) {
    return _error('$error');
  } on Object catch (error) {
    return _error('Could not start change refresh: $error');
  }
}

/// Runs one refresh pass. Pass [args] `packageRoot` when the watch is
/// stopped.
Future<CallToolResult> refreshChangedMembers(
  SessionRegistry registry,
  ChangeRefreshService service,
  Map<String, dynamic> args,
) async {
  try {
    final packageRoot = args['packageRoot'];
    if (!service.isRunning && packageRoot is String && packageRoot.isNotEmpty) {
      final bridge = await registry.resolve(args);
      await service.start(
        bridge,
        packageRoot: packageRoot,
        interval: const Duration(seconds: 10),
      );
    }
    if (!service.isRunning) {
      return _error(
        'No change refresh is running. Call start_change_refresh first, or '
        'pass packageRoot.',
      );
    }

    final report = await service.refreshNow();
    final failed =
        !report.analysisClean || report.results.any((result) => !result.ok);
    return CallToolResult(
      content: [TextContent(text: report.summary)],
      isError: failed ? true : null,
    );
  } on StateError catch (error) {
    return _error('$error');
  } on Object catch (error) {
    return _error('Change refresh failed: $error');
  }
}

/// Stops the change-refresh interval.
Future<CallToolResult> stopChangeRefresh(ChangeRefreshService service) async {
  await service.stop();
  return const CallToolResult(
    content: [TextContent(text: 'Change refresh stopped.')],
  );
}

CallToolResult _error(String text) =>
    CallToolResult(content: [TextContent(text: text)], isError: true);
