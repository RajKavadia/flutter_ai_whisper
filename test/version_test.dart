import 'dart:io';

import 'package:flutter_ai_whisper/version.dart';
import 'package:test/test.dart';

void main() {
  // `dart test` runs from the package root.
  final pubspec = File('pubspec.yaml');
  final changelog = File('CHANGELOG.md');

  test('packageVersion matches pubspec.yaml', () {
    final match = RegExp(
      '^version:\\s*(\\S+)',
      multiLine: true,
    ).firstMatch(pubspec.readAsStringSync());
    expect(match, isNotNull, reason: 'pubspec.yaml has no version line');
    expect(packageVersion, match!.group(1));
  });

  test('packageVersion matches the latest CHANGELOG heading', () {
    final heading = RegExp(
      r'^## (\S+)',
      multiLine: true,
    ).firstMatch(changelog.readAsStringSync());
    expect(heading, isNotNull, reason: 'CHANGELOG.md has no ## heading');
    expect(packageVersion, heading!.group(1));
  });
}
