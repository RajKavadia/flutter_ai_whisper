// This is a widget test for the flutter_ai_whisper example app.
//
// The app is the walkthrough for the MCP tools: a top-level holder
// (`counterCubit`), a private field on a `State` object, and a named route.
// The test mirrors what an agent does over the MCP tools — read the screen,
// tap the button, confirm the screen changed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ai_whisper_example/main.dart';

void main() {
  testWidgets('tapping increment updates both counters on screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    // The screen shows the holder state and the private field.
    expect(find.text('count: ${counterCubit.count}'), findsOneWidget);
    expect(find.text('local: 0'), findsOneWidget);

    // Tap the button, like tap_widget does over MCP.
    await tester.tap(find.text('increment'));
    await tester.pump();

    expect(find.text('local: 1'), findsOneWidget);
    expect(find.text('count: ${counterCubit.count}'), findsOneWidget);
  });

  testWidgets('the profile route is registered and shows its label', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    // The context of a widget below the Navigator; MyApp itself sits
    // above it, which is why the MCP tool walks the element tree.
    final context = tester.element(find.byType(HomePage));
    Navigator.of(context, rootNavigator: true).pushNamed('/profile');
    await tester.pumpAndSettle();

    expect(find.text('Profile'), findsOneWidget);
  });
}
