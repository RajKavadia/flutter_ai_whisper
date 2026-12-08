/// Connected app sessions, with per-call targeting and auto-reconnect.
library;

import 'dart:async';

import 'package:flutter_ai_whisper/app_log.dart';
import 'package:flutter_ai_whisper/discovery.dart';
import 'package:flutter_ai_whisper/vm_bridge.dart';

/// One app connected over its VM Service.
class AppSession {
  /// Creates a session record.
  AppSession({
    required this.id,
    required this.bridge,
    required this.discovered,
    required this.connectedAt,
    this.workspaceFilter,
    this.name,
  });

  /// Registry id used by tools: `app-1`, `app-2`, ...
  final String id;

  /// Live connection. Survives reconnection, so watches stay bound to it.
  final VmBridge bridge;

  /// Whether the session came from DTD discovery.
  ///
  /// Only discovered sessions can be re-discovered automatically after the
  /// app restarts; a session opened from a pasted `vmUri` cannot, because
  /// the auth code in that URI is stale after every relaunch.
  final bool discovered;

  /// Workspace filter recorded at connect time, reused by re-discovery.
  final String? workspaceFilter;

  /// App name reported by discovery, for example `Flutter - Chrome`.
  final String? name;

  /// When the session was opened.
  final DateTime connectedAt;

  /// JSON map for tool results and MCP resources.
  Map<String, Object?> toJson() => {
    'id': id,
    'vmServiceUri': bridge.connectedUri,
    'name': name,
    'discovered': discovered,
    'workspaceFilter': workspaceFilter,
    'connectedAt': connectedAt.toIso8601String(),
  };
}

/// The message shown when no app is connected, mirroring [VmBridge].
const String notConnectedMessage =
    'Not connected to a Flutter app. Call the connect_to_app tool with no '
    'arguments: it discovers the running app automatically via the Dart '
    'Tooling Daemon. Do not copy the URI printed by `flutter run` — its '
    'path segment is a per-run auth code that goes stale on every '
    'relaunch.';

/// Owns one [VmBridge] per connected app and routes tool calls to one.
///
/// Every tool accepts an optional `app` argument naming a session id from
/// [AppSession.id]. Without it, the most recently connected session is
/// used.
///
/// Before a session is handed out, [resolve] checks that its socket is
/// still alive. When the app stopped or was relaunched, a discovered
/// session is re-discovered through the Dart Tooling Daemon and
/// reconnected transparently, so a hot restart or a new `flutter run` no
/// longer strands the agent.
class SessionRegistry {
  /// Creates a registry.
  ///
  /// [onNotice] receives reconnection messages for MCP logging.
  /// [onLog] receives app log lines live, once per session.
  SessionRegistry({this.onNotice, this.onLog});

  /// Reconnection notices for the MCP log.
  final void Function(String message)? onNotice;

  /// Live app log forwarding.
  final void Function(AppSession session, AppLogEntry entry)? onLog;

  final Map<String, AppSession> _sessions = {};
  final Map<String, StreamSubscription<AppLogEntry>> _logSubs = {};
  int _counter = 0;
  String? _activeId;

  /// Connected sessions, oldest first.
  List<AppSession> get sessions => List.unmodifiable(_sessions.values);

  /// The session tools use when no `app` argument is passed.
  AppSession? get active => _sessions[_activeId];

  /// Opens (or reuses) a session to [vmUri] and makes it the active one.
  ///
  /// Connecting to a URI this registry already holds returns the existing
  /// session instead of opening a second connection to the same app.
  Future<AppSession> connect({
    required String vmUri,
    required bool discovered,
    String? workspaceFilter,
    String? name,
  }) async {
    final existing = _firstOrNull(
      _sessions.values.where((session) => session.bridge.connectedUri == vmUri),
    );
    if (existing != null) {
      _activeId = existing.id;
      return existing;
    }

    final id = 'app-${++_counter}';
    final session = AppSession(
      id: id,
      bridge: VmBridge(),
      discovered: discovered,
      workspaceFilter: workspaceFilter,
      name: name,
      connectedAt: DateTime.now(),
    );
    await session.bridge.connect(vmUri);
    _sessions[id] = session;
    _activeId = id;
    _logSubs[id] = session.bridge.appLogs.listen((entry) {
      onLog?.call(session, entry);
    });
    return session;
  }

  /// Drops [session] and stops forwarding its logs.
  Future<void> _discard(AppSession session) async {
    await _logSubs.remove(session.id)?.cancel();
    _sessions.remove(session.id);
    if (_activeId == session.id) {
      _activeId = _sessions.isNotEmpty ? _sessions.values.last.id : null;
    }
    await session.bridge.disconnect();
  }

  /// Closes every session.
  Future<void> dispose() async {
    for (final session in List.of(_sessions.values)) {
      await _discard(session);
    }
  }

  /// Picks the bridge a tool call should run against.
  ///
  /// [args] may carry an `app` session id. Falls back to the active
  /// session. Throws the [notConnectedMessage] when nothing is connected.
  Future<VmBridge> resolve(Map<String, dynamic> args) async {
    final requested = args['app'] as String?;
    final AppSession session;
    if (requested != null && requested.isNotEmpty) {
      session =
          _sessions[requested] ??
          (throw StateError(
            'No connected app with id "$requested". Connected apps: '
            '${_sessionIds()}. Call connect_to_app first.',
          ));
    } else {
      session = active ?? (throw StateError(notConnectedMessage));
    }
    await _ensureAlive(session);
    return session.bridge;
  }

  String _sessionIds() =>
      _sessions.isEmpty ? '(none)' : _sessions.keys.join(', ');

  /// Verifies the socket still answers, and reconnects when it does not.
  Future<void> _ensureAlive(AppSession session) async {
    if (session.bridge.isConnected && await session.bridge.isAlive()) {
      return;
    }
    final previousUri = session.bridge.connectedUri ?? 'the app';
    await session.bridge.disconnect();

    if (!session.discovered) {
      await _discard(session);
      throw StateError(
        'The app behind $previousUri stopped or restarted. Automatic '
        'reconnection is unavailable because this session was opened from an '
        'explicit vmUri, whose auth code is per-run. Call connect_to_app '
        'with no arguments to rediscover the app.',
      );
    }

    final apps = await VmServiceDiscovery.discoverApps(
      workspaceFilter: session.workspaceFilter,
    );
    final match = _firstOrNull(
      apps.where((app) => session.name == null || app.name == session.name),
    );
    if (match == null) {
      await _discard(session);
      throw StateError(
        'The app behind $previousUri stopped or restarted, and the Dart '
        'Tooling Daemon no longer reports it. Start the app with '
        '`flutter run` and call connect_to_app with no arguments.',
      );
    }

    try {
      await session.bridge.connect(match.vmServiceUri);
    } on Object {
      await _discard(session);
      rethrow;
    }
    onNotice?.call(
      'Session ${session.id} (${session.name ?? 'app'}) was restarted; '
      'reconnected automatically to ${match.vmServiceUri}.',
    );
  }

  /// Text for tool results and the sessions resource.
  String describe() {
    if (_sessions.isEmpty) {
      return 'No apps connected. Call connect_to_app with no arguments.';
    }
    final buffer = StringBuffer('Connected apps (${_sessions.length}):');
    for (final session in _sessions.values) {
      buffer
        ..write('\n- ${session.id}')
        ..write(session.name == null ? '' : ' (${session.name})')
        ..write(' ${session.bridge.connectedUri}')
        ..write(session.id == _activeId ? '  [active]' : '');
    }
    buffer.write(
      '\n\nPass an id as the `app` argument to target that session, or '
      'omit it to use the active one.',
    );
    return buffer.toString();
  }
}

T? _firstOrNull<T>(Iterable<T> items) => items.isEmpty ? null : items.first;
