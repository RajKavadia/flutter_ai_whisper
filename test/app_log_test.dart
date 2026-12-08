import 'dart:convert';

import 'package:flutter_ai_whisper/app_log.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

void main() {
  group('AppLogDecoder', () {
    test('decodes Stdout write events from base64 bytes', () {
      final entry = AppLogDecoder.decode(
        'Stdout',
        Event.parse(_writeEvent('hello\n'))!,
      )!;
      expect(entry.stream, 'stdout');
      expect(entry.message, 'hello\n');
      expect(entry.level, isNull);
      expect(entry.display, contains('[stdout] hello'));
    });

    test('decodes Stderr write events', () {
      final entry = AppLogDecoder.decode(
        'Stderr',
        Event.parse(_writeEvent('boom'))!,
      )!;
      expect(entry.stream, 'stderr');
      expect(entry.message, 'boom');
    });

    test('maps package:logging severity levels to names', () {
      String? level(int raw) => AppLogDecoder.decode(
        'Logging',
        Event.parse(_logEvent('m', level: raw, logger: 'app'))!,
      )?.level;

      expect(level(1000), 'SEVERE');
      expect(level(900), 'WARNING');
      expect(level(800), 'INFO');
      expect(level(300), 'FINE');
    });

    test('prefixes logging entries with the logger name', () {
      final entry = AppLogDecoder.decode(
        'Logging',
        Event.parse(_logEvent('the message', level: 800, logger: 'my.logger'))!,
      )!;
      expect(entry.message, 'my.logger: the message');
    });

    test('ignores unknown streams and empty events', () {
      expect(
        AppLogDecoder.decode('GC', Event.parse(_writeEvent('x'))!),
        isNull,
      );
      expect(
        AppLogDecoder.decode('Stdout', Event.parse(_emptyEvent())!),
        isNull,
      );
    });
  });

  group('AppLogBuffer', () {
    test('keeps only the newest capacity entries', () {
      final buffer = AppLogBuffer(capacity: 3);
      for (var i = 0; i < 5; i++) {
        buffer.add(_entry('line $i'));
      }
      final recent = buffer.recent();
      expect(recent.map((e) => e.message), ['line 2', 'line 3', 'line 4']);
    });

    test('filters by stream and message substring', () {
      final buffer = AppLogBuffer();
      buffer.add(_entry('one', stream: 'stdout'));
      buffer.add(_entry('two', stream: 'stderr'));
      buffer.add(_entry('exception!', stream: 'logging', level: 'SEVERE'));

      expect(buffer.recent(stream: 'stderr').map((e) => e.message), ['two']);
      expect(buffer.recent(filter: 'EXCEP').map((e) => e.message), [
        'exception!',
      ]);
    });

    test('limits and slices from the oldest kept', () {
      final buffer = AppLogBuffer();
      for (var i = 0; i < 10; i++) {
        buffer.add(_entry('line $i'));
      }
      final lastTwo = buffer.recent(limit: 2);
      expect(lastTwo.map((e) => e.message), ['line 8', 'line 9']);
    });
  });
}

AppLogEntry _entry(String message, {String stream = 'stdout', String? level}) =>
    AppLogEntry(
      time: DateTime.now(),
      stream: stream,
      message: message,
      level: level,
    );

Map<String, Object?> _writeEvent(String text) => {
  'type': 'Event',
  'kind': 'WriteEvent',
  'timestamp': DateTime.now().millisecondsSinceEpoch,
  'bytes': base64Encode(utf8.encode(text)),
};

Map<String, Object?> _logEvent(
  String message, {
  required int level,
  required String logger,
}) => {
  'type': 'Event',
  'kind': 'Logging',
  'timestamp': DateTime.now().millisecondsSinceEpoch,
  'logRecord': {
    'type': 'LogRecord',
    'message': {
      'type': '@Instance',
      'kind': 'String',
      'valueAsString': message,
    },
    'level': level,
    'loggerName': {
      'type': '@Instance',
      'kind': 'String',
      'valueAsString': logger,
    },
  },
};

Map<String, Object?> _emptyEvent() => {
  'type': 'Event',
  'kind': 'WriteEvent',
  'timestamp': DateTime.now().millisecondsSinceEpoch,
  'bytes': null,
};
