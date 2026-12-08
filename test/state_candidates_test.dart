import 'package:flutter_ai_whisper/state_candidates.dart';
import 'package:flutter_ai_whisper/state_discoverer.dart';
import 'package:test/test.dart';

void main() {
  group('scanStateCandidates', () {
    test('finds variables by name and by declared type', () {
      final candidates = scanStateCandidates([
        (
          libraryUri: 'package:fake_app/main.dart',
          contents: '''
final counterCubit = CounterCubit();
final ValueNotifier<int> settings = ValueNotifier<int>(0);
final plainValue = 3;
''',
        ),
      ]);
      final variables = candidates
          .where((candidate) => candidate.kind == 'variable')
          .toList();

      expect(variables, hasLength(2));
      expect(
        variables.map((variable) => variable.name),
        containsAll(['counterCubit', 'settings']),
      );
      // `plainValue` has neither a state-like name nor a state-like type.
      expect(variables.any((v) => v.name == 'plainValue'), isFalse);
      final settings = variables.firstWhere(
        (variable) => variable.name == 'settings',
      );
      expect(settings.type, contains('ValueNotifier'));
      expect(settings.probeExpression, 'settings');
      expect(settings.libraryUri, 'package:fake_app/main.dart');
    });

    test('finds classes with state-like names', () {
      final candidates = scanStateCandidates([
        (
          libraryUri: 'package:fake_app/state/auth.dart',
          contents: 'class AuthNotifier extends ChangeNotifier {}',
        ),
      ]);
      final classes = candidates.where((c) => c.kind == 'class').toList();
      expect(classes, hasLength(1));
      expect(classes.single.name, 'AuthNotifier');
      expect(classes.single.probeExpression, isNull);
    });

    test('ignores unrelated declarations and main()', () {
      final candidates = scanStateCandidates([
        (
          libraryUri: 'package:fake_app/main.dart',
          contents: '''
void main() {}
class HomePage extends StatelessWidget {}
int helper() => 1;
''',
        ),
      ]);
      expect(candidates, isEmpty);
    });

    test('uses the shared name patterns from StateDiscoverer', () {
      // Every pattern fragment qualifies a class name, so the scanner and
      // the heap search agree on what "looks like state".
      for (final pattern in StateDiscoverer.namePatterns) {
        final candidates = scanStateCandidates([
          (libraryUri: 'package:f/lib.dart', contents: 'class My$pattern {}'),
        ]);
        expect(candidates, hasLength(1), reason: 'pattern: $pattern');
      }
    });
  });
}
