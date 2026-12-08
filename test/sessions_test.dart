import 'dart:async';

import 'package:flutter_ai_whisper/app_log.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:test/test.dart';

import 'fake_vm_service.dart';

void main() {
  late FakeVmService fake;
  late SessionRegistry registry;

  setUp(() async {
    fake = FakeVmService();
    registry = SessionRegistry();
  });

  tearDown(() async {
    await registry.dispose();
    await fake.close();
  });

  group('SessionRegistry.connect', () {
    test('opens a session and reports the fake root library', () async {
      final uri = await fake.start();
      final session = await registry.connect(vmUri: uri, discovered: false);
      addTearDown(() => registry.dispose());

      expect(session.id, 'app-1');
      expect(registry.active?.id, 'app-1');
      expect(session.bridge.isConnected, isTrue);
      expect(session.bridge.supportsClassList, isTrue);

      final root = await session.bridge.getRootLibrary();
      expect(root.uri, 'package:fake_app/main.dart');
    });

    test('reuses the session for the same URI', () async {
      final uri = await fake.start();
      final first = await registry.connect(vmUri: uri, discovered: false);
      final second = await registry.connect(vmUri: uri, discovered: false);

      expect(second.id, first.id);
      expect(registry.sessions, hasLength(1));
    });

    test('a second app becomes the active session', () async {
      final other = FakeVmService();
      addTearDown(other.close);
      final uriA = await fake.start();
      final uriB = await other.start();

      final a = await registry.connect(vmUri: uriA, discovered: false);
      final b = await registry.connect(vmUri: uriB, discovered: false);

      expect(a.id, 'app-1');
      expect(b.id, 'app-2');
      expect(registry.active?.id, 'app-2');
      expect(registry.sessions, hasLength(2));
    });
  });

  group('SessionRegistry.resolve', () {
    test('targets a specific session by id', () async {
      final other = FakeVmService();
      addTearDown(other.close);
      final uriA = await fake.start();
      final uriB = await other.start();
      await registry.connect(vmUri: uriA, discovered: false);
      final sessionB = await registry.connect(vmUri: uriB, discovered: false);

      final bridge = await registry.resolve(const {'app': 'app-1'});
      await bridge.evaluate('1 + 1');

      // Only the app-1 fake saw the evaluation.
      expect(fake.evaluatedExpressions, ['1 + 1']);
      expect(other.evaluatedExpressions, isEmpty);
      expect(sessionB.bridge.connectedUri, uriB);
    });

    test('falls back to the active session', () async {
      final uri = await fake.start();
      await registry.connect(vmUri: uri, discovered: false);
      final bridge = await registry.resolve(const {});
      await bridge.evaluate('hello()');
      expect(fake.evaluatedExpressions, ['hello()']);
    });

    test('drops a dead explicit-URI session with a clear error', () async {
      final uri = await fake.start();
      await registry.connect(vmUri: uri, discovered: false);

      await fake.close();
      await Future<void>.delayed(const Duration(milliseconds: 300));

      await expectLater(
        registry.resolve(const {}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('stopped or restarted'),
              contains('Automatic reconnection is unavailable'),
              contains('connect_to_app'),
            ),
          ),
        ),
      );
      expect(registry.sessions, isEmpty);
    });

    test(
      'drops a dead discovered session when DTD has no replacement',
      () async {
        final uri = await fake.start();
        await registry.connect(
          vmUri: uri,
          discovered: true,
          workspaceFilter: 'nonexistent-workspace',
        );

        await fake.close();
        await Future<void>.delayed(const Duration(milliseconds: 300));

        await expectLater(
          registry.resolve(const {}),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('Tooling Daemon no longer reports it'),
                contains('connect_to_app'),
              ),
            ),
          ),
        );
        expect(registry.sessions, isEmpty);
      },
    );
  });

  group('log forwarding', () {
    test('forwards stream events to onLog with the session', () async {
      final received = <(String, AppLogEntry)>[];
      final forwarding = SessionRegistry(
        onLog: (session, entry) => received.add((session.id, entry)),
      );
      addTearDown(forwarding.dispose);
      final uri = await fake.start();
      await forwarding.connect(vmUri: uri, discovered: false);

      // The bridge subscribes during connect; give the socket a beat.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      fake.pushWrite('Stdout', 'hello from the app\n');
      fake.pushWrite('Stderr', 'boom\n');
      fake.pushLog('a developer log', level: 1000, logger: 'app.logger');

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(received, hasLength(3));
      expect(received[0].$1, 'app-1');
      expect(received[0].$2.stream, 'stdout');
      expect(received[0].$2.message, 'hello from the app\n');
      expect(received[1].$2.stream, 'stderr');
      expect(received[2].$2.stream, 'logging');
      expect(received[2].$2.level, 'SEVERE');
      expect(received[2].$2.message, 'app.logger: a developer log');
    });
  });
}
