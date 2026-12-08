/// Buffered app logs captured from the VM Service streams.
library;

import 'dart:convert';

import 'package:vm_service/vm_service.dart';

/// One log line produced by the running app.
class AppLogEntry {
  /// Creates an entry.
  const AppLogEntry({
    required this.time,
    required this.stream,
    required this.message,
    this.level,
  });

  /// When the app produced the line.
  final DateTime time;

  /// VM Service stream the line came from: `stdout`, `stderr`, or `logging`.
  final String stream;

  /// The decoded text.
  final String message;

  /// Severity name for `logging` entries, for example `SEVERE` or `INFO`.
  final String? level;

  /// Human-readable form used in MCP logs and tool results.
  String get display =>
      '${time.toIso8601String()} [$stream${level == null ? '' : ':$level'}] '
      '$message';
}

/// Decodes VM Service stream events into [AppLogEntry] lines.
class AppLogDecoder {
  /// Decodes one event from [streamId] (`Stdout`, `Stderr`, or `Logging`).
  ///
  /// Returns `null` for events that carry no text.
  static AppLogEntry? decode(String streamId, Event event) {
    final now = DateTime.now();
    switch (streamId) {
      case 'Stdout':
      case 'Stderr':
        final bytes = event.bytes;
        if (bytes == null || bytes.isEmpty) return null;
        return AppLogEntry(
          time: now,
          stream: streamId == 'Stdout' ? 'stdout' : 'stderr',
          message: _decodeBase64(bytes),
        );
      case 'Logging':
        final record = event.logRecord;
        if (record == null) return null;
        final message = _instanceText(record.message) ?? '';
        final loggerName = _instanceText(record.loggerName);
        final level = _logLevelName(record.level ?? 0);
        if (message.isEmpty && loggerName == null) return null;
        return AppLogEntry(
          time: now,
          stream: 'logging',
          message: loggerName == null ? message : '$loggerName: $message',
          level: level,
        );
      default:
        return null;
    }
  }

  static String _decodeBase64(String text) {
    try {
      return utf8.decode(base64Decode(text));
    } on FormatException {
      return text;
    }
  }

  static String? _instanceText(InstanceRef? ref) => ref?.valueAsString;

  /// Maps `package:logging` style levels (0-2000) to a name.
  static String _logLevelName(int level) {
    if (level >= 1000) return 'SEVERE';
    if (level >= 900) return 'WARNING';
    if (level >= 800) return 'INFO';
    return 'FINE';
  }
}

/// A fixed-size in-memory ring buffer of [AppLogEntry].
class AppLogBuffer {
  /// Creates a buffer holding at most [capacity] entries.
  AppLogBuffer({this.capacity = 500}) {
    RangeError.checkNotNegative(capacity, 'capacity');
  }

  /// Maximum number of retained entries.
  final int capacity;

  final List<AppLogEntry> _entries = [];

  /// Whether any logs have been captured.
  bool get isEmpty => _entries.isEmpty;

  /// Appends [entry], dropping the oldest line when full.
  void add(AppLogEntry entry) {
    if (capacity == 0) return;
    _entries.add(entry);
    if (_entries.length > capacity) {
      _entries.removeRange(0, _entries.length - capacity);
    }
  }

  /// The newest entries, oldest first.
  List<AppLogEntry> recent({int? limit, String? stream, String? filter}) {
    var entries = List<AppLogEntry>.of(_entries);
    if (stream != null && stream.isNotEmpty) {
      entries = entries.where((e) => e.stream == stream).toList();
    }
    if (filter != null && filter.isNotEmpty) {
      final needle = filter.toLowerCase();
      entries = entries
          .where((e) => e.message.toLowerCase().contains(needle))
          .toList();
    }
    if (limit != null && entries.length > limit) {
      entries = entries.sublist(entries.length - limit);
    }
    return entries;
  }
}
