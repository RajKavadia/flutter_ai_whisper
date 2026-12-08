/// Periodically probes expressions and reports changes.
library;

import 'dart:async';

import 'package:flutter_ai_whisper/vm_bridge.dart';

/// Polls a set of Dart expressions in the running app and reports each
/// value change, so an agent can observe side effects without re-polling
/// by hand.
class StateWatch {
  /// Creates a watch on [bridge].
  ///
  /// [expressions] are evaluated in [libraryUri]'s scope. [onReport] is
  /// called once at [start] with the initial values, and then once per
  /// poll in which any value changed.
  StateWatch({
    required VmBridge bridge,
    required List<String> expressions,
    String? libraryUri,
    required void Function(String message, {required bool isError}) onReport,
  }) : _bridge = bridge,
       _expressions = List.unmodifiable(expressions),
       _libraryUri = libraryUri,
       _onReport = onReport {
    _last = {for (final expression in expressions) expression: null};
  }

  final VmBridge _bridge;
  final List<String> _expressions;
  final String? _libraryUri;
  final void Function(String message, {required bool isError}) _onReport;
  Timer? _timer;
  var _busy = false;
  Map<String, String?> _last = {};

  /// Whether the interval is armed.
  bool get isRunning => _timer != null;

  /// Arms the interval, records the baseline, and reports it.
  Future<String> start({required Duration interval}) async {
    await stop();
    _last = await _probeAll();
    final baseline = _baselineText();
    _onReport(baseline, isError: false);
    _timer = Timer.periodic(interval, (_) {
      unawaited(_tick());
    });
    return baseline;
  }

  /// Stops the interval.
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final values = await _probeAll();
      if (_changed(values)) {
        final report = _diff(_last, values);
        _last = values;
        _onReport(report, isError: false);
      }
    } on Object catch (error) {
      // Do not stop the watch on a transient evaluation failure: the
      // isolate may be paused. The next clean pass recovers.
      _onReport('state watch could not evaluate: $error', isError: true);
    } finally {
      _busy = false;
    }
  }

  Future<Map<String, String?>> _probeAll() async {
    final values = <String, String?>{};
    for (final expression in _expressions) {
      try {
        values[expression] = await _bridge.probe(
          expression,
          libraryUri: _libraryUri,
        );
      } on Object catch (error) {
        values[expression] = 'error: $error';
      }
    }
    return values;
  }

  bool _changed(Map<String, String?> values) {
    if (values.length != _last.length) return true;
    for (final entry in values.entries) {
      if (_last[entry.key] != entry.value) return true;
    }
    return false;
  }

  /// One line per expression: `expr: previous => current`.
  String _diff(Map<String, String?> previous, Map<String, String?> current) {
    final parts = [
      for (final entry in current.entries)
        '${entry.key}: ${previous[entry.key] ?? '—'} => '
            '${entry.value ?? '—'}',
    ];
    return 'state changed\n${parts.join('\n')}';
  }

  String _baselineText() {
    final parts = [
      for (final entry in _last.entries) '${entry.key}: ${entry.value ?? '—'}',
    ];
    return 'state watch started\n${parts.join('\n')}';
  }
}

/// Owns the single active [StateWatch].
///
/// The watch binds to the [VmBridge] it was started with; sessions keep
/// their bridge across automatic reconnections, so a watch survives an app
/// restart.
class StateWatchService {
  /// Creates the service reporting through [onReport].
  StateWatchService(this._onReport);

  final void Function(String message, {required bool isError}) _onReport;
  StateWatch? _watch;
  List<String> _expressions = const [];

  /// Whether a watch is armed.
  bool get isRunning => _watch?.isRunning ?? false;

  /// The expressions the active watch probes.
  List<String> get expressions => _expressions;

  /// Arms a watch on [bridge]; replaces any previous one.
  Future<String> start(
    VmBridge bridge, {
    required List<String> expressions,
    required Duration interval,
    String? libraryUri,
  }) async {
    await stop();
    _expressions = List.unmodifiable(expressions);
    _watch = StateWatch(
      bridge: bridge,
      expressions: expressions,
      libraryUri: libraryUri,
      onReport: _onReport,
    );
    return _watch!.start(interval: interval);
  }

  /// Stops the active watch.
  Future<void> stop() async {
    await _watch?.stop();
    _watch = null;
  }
}
