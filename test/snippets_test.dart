import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/tool_utils.dart';
import 'package:flutter_ai_whisper/tools/trigger_route_navigation.dart';
import 'package:flutter_ai_whisper/tools/ui_interaction.dart';
import 'package:flutter_ai_whisper/tools/widget_tree.dart';
import 'package:test/test.dart';

import 'fake_vm_service.dart';

/// Every snippet the tools evaluate inside the app must parse as valid
/// Dart, with the caller-supplied arguments escaped in place. This catches
/// template escaping bugs without a real Flutter app.
void main() {
  late FakeVmService fake;
  late SessionRegistry registry;

  setUp(() async {
    fake = FakeVmService();
    registry = SessionRegistry();
    final uri = await fake.start();
    await registry.connect(vmUri: uri, discovered: false);
  });

  tearDown(() async {
    await registry.dispose();
    await fake.close();
  });

  Future<void> expectAllSnippetsParse() async {
    final expressions = fake.evaluatedExpressions;
    expect(expressions, isNotEmpty);
    for (final expression in expressions) {
      // A snippet is one expression; embed it in a declaration so the
      // parser accepts it as a compilation unit.
      final unit = parseString(
        content: 'final __probe = $expression;',
        throwIfDiagnostics: false,
      );
      expect(
        unit.errors,
        isEmpty,
        reason: 'snippet did not parse:\n$expression',
      );
    }
  }

  test('read_widget_tree emits a parsable walk with filters', () async {
    final result = await readWidgetTree(registry, {
      'typeFilter': 'Text',
      'maxDepth': 7,
      'maxNodes': 99,
    });
    expect(result.isError, isNull);
    expect(fake.evaluatedExpressions.single, contains("'Text'"));
    expect(fake.evaluatedExpressions.single, contains('maxDepth = 7'));
    await expectAllSnippetsParse();
  });

  test('find_widgets emits a parsable finder with escaped criteria', () async {
    final result = await findWidgets(registry, {
      'type': "Elevated'Button",
      'key': 'login"Button',
      'text': 'Sign\nin',
    });
    expect(result.isError, isNull);
    final snippet = fake.evaluatedExpressions.single;
    expect(snippet, contains(r"'Elevated\'Button'"));
    expect(snippet, contains('ancestors'));
    await expectAllSnippetsParse();
  });

  test('read_screen_text emits a parsable text walk', () async {
    final result = await readScreenText(registry, const {});
    expect(result.isError, isNull);
    await expectAllSnippetsParse();
  });

  test('tap_widget emits a parsable pointer tap', () async {
    final result = await tapWidget(registry, {
      'type': 'ElevatedButton',
      'index': 2,
    });
    expect(result.isError, isNull);
    final snippet = fake.evaluatedExpressions.single;
    expect(snippet, contains('PointerDownEvent'));
    expect(snippet, contains('PointerUpEvent'));
    expect(snippet, contains('want = 2'));
    await expectAllSnippetsParse();
  });

  test('enter_text emits a parsable field write with escaping', () async {
    final result = await enterText(registry, {
      'text': "it's a \$test\nvalue",
      'key': 'email',
      'submit': true,
    });
    expect(result.isError, isNull);
    final snippet = fake.evaluatedExpressions.single;
    expect(snippet, contains(r"controller.text = 'it\'s a \$test\nvalue'"));
    expect(snippet, contains('onSubmitted?.call'));
    await expectAllSnippetsParse();
  });

  test('swipe emits a parsable drag in each direction', () async {
    const directions = ['left', 'right', 'up', 'down'];
    for (final direction in directions) {
      fake.evaluatedExpressions.clear();
      final result = await swipe(registry, {'direction': direction});
      expect(result.isError, isNull, reason: direction);
      final snippet = fake.evaluatedExpressions.single;
      expect(snippet, contains('PointerMoveEvent'), reason: direction);
      await expectAllSnippetsParse();
    }
  });

  test('trigger_route_navigation escapes route paths in every mode', () async {
    const modes = ['push', 'replace', 'removeAll'];
    for (final mode in modes) {
      fake.evaluatedExpressions.clear();
      final result = await triggerRouteNavigation(registry, {
        'routePath': "/pro'file",
        'mode': mode,
      });
      // The fake answers every evaluate with "ok", so the push reports
      // success; the assertions are about the emitted snippet.
      expect(result.isError, isNull, reason: mode);
      final snippet = fake.evaluatedExpressions.single;
      expect(snippet, contains(r"'/pro\'file'"), reason: mode);
      expect(
        snippet,
        contains(
          mode == 'push'
              ? 'pushNamed'
              : mode == 'replace'
              ? 'pushReplacementNamed'
              : 'pushNamedAndRemoveUntil',
        ),
        reason: mode,
      );
      await expectAllSnippetsParse();
    }
  });

  test('pop_route emits a parsable maybePop', () async {
    final result = await popRoute(registry, const {});
    expect(result.isError, isNull);
    expect(fake.evaluatedExpressions.first, contains('maybePop()'));
    await expectAllSnippetsParse();
  });

  test('widgetMatchPredicate injects lowercase matching', () {
    final snippet = widgetMatchPredicate("Text", null, null);
    final unit = parseString(
      content: 'void walk() { final w = 1; $snippet }',
      throwIfDiagnostics: false,
    );
    expect(unit.errors, isEmpty);
    expect(snippet, contains('t.toLowerCase().contains(type)'));
  });
}
