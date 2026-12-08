/// A minimal Dart VM Service WebSocket server for tests.
///
/// Speaks just enough of the JSON-RPC protocol that [VmBridge] accepts it
/// as a real running app: VM and isolate discovery, root library lookup,
/// evaluate, heap enumeration (switchable off to model Flutter Web), and
/// stream subscriptions so log forwarding can be exercised.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Handler for an `evaluate` call: receives the expression and params,
/// returns the wire-format result map.
typedef FakeEvaluateHandler =
    Map<String, Object?> Function(
      String expression,
      Map<String, Object?> params,
    );

/// A fake Dart VM Service over a local WebSocket.
class FakeVmService {
  /// Creates a fake VM that reports one `main()` isolate.
  ///
  /// [supportsClassList] false models Flutter Web, where heap enumeration
  /// RPCs do not exist.
  FakeVmService({this.supportsClassList = true});

  /// Whether `getClassList` and `getInstances` succeed.
  final bool supportsClassList;

  HttpServer? _http;
  WebSocket? _socket;
  var _closed = false;

  /// Evaluation results by expression, for scripted probe responses.
  final Map<String, Object?> evaluateResults = {};

  /// Expressions evaluated so far, in order.
  final List<String> evaluatedExpressions = [];

  /// Expressions that should answer with an `@Error` ref.
  final Set<String> errorExpressions = {};

  /// The `Success`-answered streams.
  final List<String> listenedStreams = [];

  /// Wired as `ws://127.0.0.1:PORT/AUTHTOKEN=/ws`.
  Future<String> start() async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _http = http;
    http.listen(
      (request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        _socket = socket;
        socket.listen((data) => _handle(data as String));
      },
      onError: (Object error) {
        // The client closing the socket is expected at teardown.
      },
    );
    return 'ws://127.0.0.1:${http.port}/FakeAuthToken=/ws';
  }

  /// Closes the server and the client socket, if any.
  Future<void> close() async {
    _closed = true;
    await _socket?.close();
    await _http?.close(force: true);
  }

  /// Pushes a `streamNotify` notification, as the real VM does.
  void pushEvent(String streamId, Map<String, Object?> event) {
    _socket?.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'method': 'streamNotify',
        'params': {'streamId': streamId, 'event': event},
      }),
    );
  }

  /// A `Stdout`/`Stderr` write event carrying [text].
  void pushWrite(String streamId, String text) {
    pushEvent(streamId, {
      'type': 'Event',
      'kind': 'WriteEvent',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'bytes': base64Encode(utf8.encode(text)),
    });
  }

  /// A `dart:developer.log` event.
  void pushLog(String message, {int level = 800, String logger = 'dev.log'}) {
    pushEvent('Logging', {
      'type': 'Event',
      'kind': 'Logging',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'logRecord': {
        'type': 'LogRecord',
        'message': _stringInstance(message),
        'level': level,
        'loggerName': _stringInstance(logger),
      },
    });
  }

  static Map<String, Object?> _stringInstance(String text) => {
    'type': '@Instance',
    'kind': 'String',
    'valueAsString': text,
    'classRef': _stringClassRef,
  };

  static const _stringClassRef = {
    'type': '@Class',
    'id': 'classes/1',
    'name': 'String',
    'library': _libraryRefJson,
  };

  static const _libraryRefJson = {
    'type': '@Library',
    'id': 'libraries/1',
    'uri': 'package:fake_app/main.dart',
    'name': 'package:fake_app/main.dart',
  };

  Future<void> _handle(String data) async {
    if (_closed) return;
    final json = jsonDecode(data) as Map<String, dynamic>;
    if (!json.containsKey('method')) return; // responses go elsewhere
    final method = json['method'] as String;
    final id = json['id'];
    final params =
        (json['params'] ?? const <String, Object?>{}) as Map<String, Object?>;

    final Object? response;
    try {
      response = _route(method, params);
    } on Object catch (error) {
      _send({'id': id, 'jsonrpc': '2.0', 'result': errorResult('$error')});
      return;
    }
    if (response is Map<String, Object?> && response['type'] == '__error') {
      _send({
        'id': id,
        'jsonrpc': '2.0',
        'error': {
          'code': 100,
          'message': '${response['message'] ?? "unsupported"}',
        },
      });
      return;
    }
    _send({'id': id, 'jsonrpc': '2.0', 'result': response});
  }

  Object? _route(String method, Map<String, Object?> params) {
    switch (method) {
      case 'getVM':
        return {
          'type': 'VM',
          'name': 'vm',
          'architectureBits': 64,
          'hostCPU': 'test',
          'version': '3.0.0 (stable)',
          'pid': 1,
          'isolates': [
            {
              'type': '@Isolate',
              'id': 'isolates/1',
              'name': 'main()',
              'number': '1',
            },
          ],
        };
      case 'getIsolate':
        return {
          'type': 'Isolate',
          'id': 'isolates/1',
          'name': 'main()',
          'number': '1',
          'isSystemIsolate': false,
          'isolateFlags': const <Object?>[],
          'startTime': 0,
          'runnable': true,
          'livePorts': 1,
          'rootLib': _libraryRefJson,
          'libraries': [_libraryRefJson],
        };
      case 'getObject':
        return {
          'type': 'Library',
          'id': 'libraries/1',
          'uri': 'package:fake_app/main.dart',
          'name': 'package:fake_app/main.dart',
          // Library parsing null-checks `dependencies` in package:vm_service.
          'dependencies': const <Object?>[],
          'variables': [
            {
              'type': '@Field',
              'id': 'fields/1',
              'name': 'counterCubit',
              'declaredType': {
                'type': '@Instance',
                'kind': 'Type',
                'name': 'CounterCubit',
              },
              'const': false,
              'final': false,
              'static': true,
              'owner': _libraryRefJson,
              'library': _libraryRefJson,
            },
          ],
          'classes': const <Object?>[],
          'functions': const <Object?>[],
        };
      case 'getClassList':
        if (!supportsClassList) {
          return {
            'type': '__error',
            'message': 'getClassList is not supported on this target',
          };
        }
        return {
          'type': 'ClassList',
          'classes': [
            {
              'type': '@Class',
              'id': 'classes/2',
              'name': 'CounterCubit',
              'library': _libraryRefJson,
            },
          ],
        };
      case 'getInstances':
        if (!supportsClassList) {
          return {
            'type': '__error',
            'message': 'getInstances is not supported on this target',
          };
        }
        return {
          'type': 'InstanceSet',
          'totalCount': 1,
          'instances': [_stringInstance('3')],
        };
      case 'streamListen':
        final streamId = params['streamId'] as String;
        listenedStreams.add(streamId);
        return {'type': 'Success'};
      case 'evaluate':
        final expression = params['expression'] as String;
        evaluatedExpressions.add(expression);
        if (errorExpressions.contains(expression)) {
          return {
            'type': '@Error',
            'kind': 'CompilationError',
            'message': 'Undefined name "$expression"',
          };
        }
        final scripted = evaluateResults[expression];
        if (scripted != null) {
          return scripted;
        }
        return _stringInstance('ok');
      default:
        return {'type': 'Success'};
    }
  }

  static Map<String, Object?> errorResult(String message) => {
    'type': '__error',
    'message': message,
  };

  void _send(Map<String, Object?> message) {
    _socket?.add(jsonEncode(message));
  }
}
