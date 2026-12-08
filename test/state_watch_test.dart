import 'package:flutter_ai_whisper/sessions.dart';
import 'package:flutter_ai_whisper/tools/watch_state.dart';
import 'package:flutter_ai_whisper/watch/state_watch.dart';
import 'package:mcp_server/mcp_server.dart';
import 'package:test/test.dart';

import 'fake_vm_service.dart';

void main() {
  late FakeVmService fake;
  late SessionRegistry registry;
  late List<(String, bool)> reports;

  setUp(() async {
    fake = FakeVmService();
    registry = SessionRegistry();
    reports = [];
    final uri = await fake.start();
    await registry.connect(vmUri: uri, discovered: false);
  });

  tearDown(() async {
    await registry.dispose();
    await fake.close();
  });

  StateWatchService service() => StateWatchService(
    (message, {required bool isError}) => reports.add((message, isError)),
  );

  test('reports the baseline once armed', () async {
    fake.evaluateResults['counterCubit.count'] = _instance('41');
    final watch = service();
    final bridge = await registry.resolve(const {});
    final baseline = await watch.start(
      bridge,
      expressions: ['counterCubit.count'],
      interval: const Duration(milliseconds: 100),
    );

    expect(baseline, contains('state watch started'));
    expect(baseline, contains('counterCubit.count: 41'));
    expect(watch.isRunning, isTrue);
    expect(reports, hasLength(1));

    await watch.stop();
    expect(watch.isRunning, isFalse);
  });

  test('reports a value change as previous => current', () async {
    fake.evaluateResults['counterCubit.count'] = _instance('41');
    final watch = service();
    final bridge = await registry.resolve(const {});
    await watch.start(
      bridge,
      expressions: ['counterCubit.count'],
      interval: const Duration(milliseconds: 50),
    );

    fake.evaluateResults['counterCubit.count'] = _instance('42');
    await _pumpUntil(
      () => reports.any((report) => report.$1.contains('state changed')),
    );

    final changed = reports
        .map((report) => report.$1)
        .firstWhere((message) => message.contains('state changed'));
    expect(changed, contains('counterCubit.count: 41 => 42'));
    await watch.stop();
  });

  test('stays quiet while values hold', () async {
    fake.evaluateResults['a.x'] = _instance('same');
    final watch = service();
    final bridge = await registry.resolve(const {});
    await watch.start(
      bridge,
      expressions: ['a.x'],
      interval: const Duration(milliseconds: 50),
    );
    final baselineReports = reports.length;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(reports.length, baselineReports);
    await watch.stop();
  });

  test('the tool wrapper requires expressions', () async {
    final result = await startStateWatch(service(), registry, const {});
    expect(result.isError, isTrue);
    final text = result.content
        .map((c) => c is TextContent ? c.text : c.toString())
        .join('\n');
    expect(text, contains('expressions'));
  });
}

Map<String, Object?> _instance(String text) => {
  'type': '@Instance',
  'kind': 'String',
  'valueAsString': text,
  'classRef': {'type': '@Class', 'id': 'classes/1', 'name': 'String'},
};

Future<void> _pumpUntil(bool Function() predicate) async {
  for (var i = 0; i < 100 && !predicate(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(predicate(), isTrue, reason: 'condition never became true');
}
