import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/inject_state_variable.dart';
import 'package:flutter_ai_whisper/tools/list_active_state_holders.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/tools/trigger_route_navigation.dart';
import 'package:flutter_ai_whisper/vm_bridge.dart';
import 'package:test/test.dart';

void main() {
  // An empty registry, so we exercise argument validation and the
  // disconnected code paths without needing a live Flutter app.
  final sessions = SessionRegistry();

  group('tools when not connected', () {
    test('list_active_state_holders reports disconnection', () async {
      final result = await listActiveStateHolders(sessions, const {});
      expect(result.isError, isTrue);
      expect(textOf(result), contains('Not connected'));
    });

    test('inject_state_variable reports disconnection', () async {
      final result = await injectStateVariable(sessions, {
        'expression': 'x = 1',
      });
      expect(result.isError, isTrue);
      expect(textOf(result), contains('Not connected'));
    });

    test('trigger_route_navigation reports disconnection', () async {
      final result = await triggerRouteNavigation(sessions, {
        'routePath': '/profile',
      });
      expect(result.isError, isTrue);
      expect(textOf(result), contains('Not connected'));
    });

    test('pop_route reports disconnection', () async {
      final result = await popRoute(sessions, const {});
      expect(result.isError, isTrue);
      expect(textOf(result), contains('Not connected'));
    });
  });

  group('argument validation', () {
    test('inject_state_variable requires expression or target+value', () async {
      final result = await injectStateVariable(sessions, const {});
      expect(result.isError, isTrue);
      expect(textOf(result), contains('Provide either'));
    });

    test('trigger_route_navigation requires routePath', () async {
      final result = await triggerRouteNavigation(sessions, const {});
      expect(result.isError, isTrue);
      expect(textOf(result), contains('routePath'));
    });

    test('trigger_route_navigation rejects an unknown mode', () async {
      final result = await triggerRouteNavigation(sessions, {
        'routePath': '/profile',
        'mode': 'sideways',
      });
      expect(result.isError, isTrue);
      expect(textOf(result), contains('mode'));
    });
  });

  group('VmBridge', () {
    // Each test gets a fresh bridge: the tools above share one, and connect is
    // never called here, but isolation keeps the assertions honest.
    test('starts disconnected', () {
      final fresh = VmBridge();
      expect(fresh.isConnected, isFalse);
    });

    test('throws a helpful error when used while disconnected', () {
      final fresh = VmBridge();
      expect(
        () => fresh.evaluate('1 + 1'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('connect_to_app'),
              contains('Tooling Daemon'),
              // Must steer callers away from the pasted-URI anti-pattern.
              contains('goes stale'),
            ),
          ),
        ),
      );
    });
  });

  group('SessionRegistry', () {
    test('resolve throws the friendly not-connected message', () async {
      final registry = SessionRegistry();
      await expectLater(
        registry.resolve(const {}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('connect_to_app'), contains('Tooling Daemon')),
          ),
        ),
      );
    });

    test('resolve reports unknown session ids', () async {
      final registry = SessionRegistry();
      await expectLater(
        registry.resolve(const {'app': 'app-9'}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('No connected app with id "app-9"'),
          ),
        ),
      );
    });

    test('describe lists no apps before connect', () {
      final registry = SessionRegistry();
      expect(registry.describe(), contains('No apps connected'));
    });
  });

  group('dartStringLiteral', () {
    test('escapes quotes, dollars, backslashes, and newlines', () {
      expect(dartStringLiteral("it's"), r"'it\'s'");
      expect(dartStringLiteral(r'a\b'), r"'a\\b'");
      expect(dartStringLiteral(r'$x'), r"'\$x'");
      expect(dartStringLiteral('a\nb'), r"'a\nb'");
      expect(dartStringLiteral(null), "''");
    });
  });
}
