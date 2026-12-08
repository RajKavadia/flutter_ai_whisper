/// Static scan of app sources for state-holder candidates.
///
/// Flutter Web cannot enumerate the heap, so `list_active_state_holders`
/// reports nothing there unless the caller names expressions. This scanner
/// derives those names from the app's own source: top-level variables and
/// classes whose names (or declared types) look like state holders.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_ai_whisper/state_discoverer.dart';

/// One state-holder candidate found in source.
class StateCandidate {
  /// Creates a candidate.
  const StateCandidate({
    required this.libraryUri,
    required this.name,
    required this.kind,
    this.type,
  });

  /// `package:` URI of the declaring library.
  ///
  /// Probing must evaluate in this library's scope, because top-level
  /// variables are only visible there and in libraries that import it.
  final String libraryUri;

  /// Variable or class name.
  final String name;

  /// `variable` or `class`.
  final String kind;

  /// Declared type of a variable, when spelled out.
  final String? type;

  /// The expression to evaluate when probing: the variable's name, or a
  /// static getter-style lookup is impossible for classes, so the caller
  /// reads live instances another way.
  String? get probeExpression => kind == 'variable' ? name : null;
}

/// Scans [sources] for state-holder candidates.
///
/// A top-level variable qualifies when its name or its declared type
/// contains a [StateDiscoverer.namePatterns] fragment. A class qualifies
/// when its name does. `main()` itself never qualifies.
List<StateCandidate> scanStateCandidates(
  Iterable<({String libraryUri, String contents})> sources,
) {
  final variableCandidates = <StateCandidate>[];
  final classCandidates = <StateCandidate>[];
  final seen = <String>{};

  for (final source in sources) {
    final unit = parseString(
      content: source.contents,
      throwIfDiagnostics: false,
    ).unit;
    for (final declaration in unit.declarations) {
      switch (declaration) {
        case TopLevelVariableDeclaration(:final variables):
          final typeName = variables.type?.toSource();
          for (final variable in variables.variables) {
            final name = variable.name.lexeme;
            final looksState =
                StateDiscoverer.looksLikeStateHolder(name) ||
                (typeName != null &&
                    StateDiscoverer.looksLikeStateHolder(typeName));
            final fresh = seen.add('${source.libraryUri}:$name');
            if (looksState && fresh) {
              variableCandidates.add(
                StateCandidate(
                  libraryUri: source.libraryUri,
                  name: name,
                  kind: 'variable',
                  type: typeName,
                ),
              );
            }
          }
        case ClassDeclaration():
          final name = declaration.namePart.typeName.lexeme;
          if (StateDiscoverer.looksLikeStateHolder(name) &&
              seen.add('${source.libraryUri}:$name')) {
            classCandidates.add(
              StateCandidate(
                libraryUri: source.libraryUri,
                name: name,
                kind: 'class',
              ),
            );
          }
        default:
          break;
      }
    }
  }
  return [...variableCandidates, ...classCandidates];
}
