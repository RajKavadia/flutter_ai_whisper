# flutter_ai_whisper

An [MCP](https://modelcontextprotocol.io) server that lets an AI coding agent
**read, change, and navigate a running Flutter app** over the Dart VM Service.
No Flutter dependency, no test instrumentation, and no edits to the app.

Start the app with `flutter run`. Ask the agent to connect. The counter, the
route, and the widgets update live.

[![pub package](https://img.shields.io/pub/v/flutter_ai_whisper.svg)](https://pub.dev/packages/flutter_ai_whisper)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

## Demo

Developer promo: connect, read state, inject (GetX, Bloc, Riverpod), and navigate
over MCP — no sample app walkthrough.

pub.dev does not embed HTML video. Click the poster or the link below to open the
MP4 (hosted on GitHub).

[![Watch the developer demo](doc/demo-poster.png)](https://github.com/RajKavadia/flutter_ai_whisper/raw/main/flutter-ai-whisper-promo.mp4)

**[▶ Watch / download the demo video (MP4, ~5 MB)](https://github.com/RajKavadia/flutter_ai_whisper/raw/main/flutter-ai-whisper-promo.mp4)**

On the [GitHub repository](https://github.com/RajKavadia/flutter_ai_whisper) you
can also play it inline:

<video src="flutter-ai-whisper-promo.mp4" controls width="100%">
  <a href="https://github.com/RajKavadia/flutter_ai_whisper/raw/main/flutter-ai-whisper-promo.mp4">Watch the demo (MP4)</a>
</video>

```
MCP client ──stdio──> flutter_ai_whisper ──WebSocket──> Dart VM Service ──> app
```

## What it is for

Widget tests and integration tests drive the app through taps, or they require
you to add keys and test hooks first. This server uses the debug protocol the
Dart VM already exposes, so an agent can:

- list the apps that are running and connect without copying a URI
- read live state (cubits, notifiers, blocs, GetX controllers, plain objects)
- change that state by evaluating real Dart inside the app
- read the widget tree and the on-screen text, and confirm repaints
- tap buttons, fill text fields, and swipe — driving the UI like a user
- watch the app's logs and framework errors while it does all of that
- push a named route, with no `navigatorKey` added to the app

It is a **developer tool**, not a Flutter plugin. You do not add it to the
app's `pubspec.yaml`. You register it with the agent that is editing the app.

## Requirements

- Dart SDK `^3.8.0` for the server.
- A Flutter app running in **debug mode**. `flutter run` and
  `flutter run -d chrome` both qualify.
- Profile builds, release builds, and obfuscated builds
  (`--obfuscate --split-debug-info`) do not work. They hide the VM Service or
  the class names discovery needs.

## Install

```console
dart pub global activate flutter_ai_whisper
```

Confirm the executable is on your PATH:

```console
flutter_ai_whisper --help
```

The server speaks MCP on `stdio`. An agent launches it. Running it in a
terminal by itself produces no interactive session.

From a clone, skip activation and point the client at the entrypoint:

```console
dart run /absolute/path/to/flutter_ai_whisper/bin/main.dart
```

## Register it

### Cursor

`.cursor/mcp.json` in the app you are working on (or your user MCP config):

```json
{
  "mcpServers": {
    "flutter-ai-whisper": {
      "command": "flutter_ai_whisper"
    }
  }
}
```

### Claude Desktop

`claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "flutter-ai-whisper": {
      "command": "flutter_ai_whisper"
    }
  }
}
```

### VS Code

`.vscode/mcp.json`:

```json
{
  "servers": {
    "flutter-ai-whisper": {
      "type": "stdio",
      "command": "flutter_ai_whisper"
    }
  }
}
```

### Claude Code, or a project-local checkout

`.mcp.json`:

```json
{
  "mcpServers": {
    "flutter-ai-whisper": {
      "command": "dart",
      "args": ["run", "/absolute/path/to/flutter_ai_whisper/bin/main.dart"]
    }
  }
}
```

### opencode

`~/.config/opencode/opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "flutter-ai-whisper": {
      "type": "local",
      "command": ["flutter_ai_whisper"],
      "enabled": true
    }
  }
}
```

## Quick start

1. Run the app in debug mode.

   ```console
   flutter run
   ```

2. In the agent chat, paste:

   > Connect to the running Flutter app. Read the counter, set it to 42, and
   > tell me what the screen shows.

3. The agent calls `connect_to_app` with **no arguments**. Discovery goes
   through the Dart Tooling Daemon, the same way the official Dart MCP server
   finds a debug session.

Do not paste the `ws://127.0.0.1:PORT/AUTH=/ws` line from the `flutter run`
console. That path is a per-run auth code. It is stale the moment the app
restarts. Pass `vmUri` only when discovery finds nothing, which happens when
the app was not started by `flutter run` or an IDE.

The address printed as the app URL (`http://localhost:52362/`) is the static
web server. Connecting to it fails with `WebSocketException: HTTP status code:
200`.

## DevTools extension panel

Optional **Screen / Logic / Run** UI inside Dart DevTools lives in
[`devtools/`](devtools/README.md) (`flutter_ai_whisper_devtools`). Setup,
usage, platform limits, tests, and rebuild steps are documented there.

Quick enablement:

```yaml
dev_dependencies:
  flutter_ai_whisper_devtools:
    path: ../devtools
```

```yaml
# devtools_options.yaml (next to pubspec.yaml)
extensions:
  - flutter_ai_whisper_devtools: true
```

Run in debug, open DevTools → **Extensions → flutter_ai_whisper**. The
[`example/`](example/) app includes both files.

## Tools

| Tool | What the agent uses it for |
| --- | --- |
| `discover_running_apps` | List debug sessions and their VM Service URIs. |
| `connect_to_app` | Connect. Safe with no arguments. Returns the session id. |
| `list_active_state_holders` | Report live state, or probe expressions you name. |
| `suggest_state_holders` | Scan the app source for holder names and probe them — the Flutter Web fallback. |
| `inject_state_variable` | Evaluate Dart in the app to change state. |
| `trigger_route_navigation` | Push, replace, or clear-and-push a named route. |
| `pop_route` | Pop the top route (`maybePop`, so pop guards are respected). |
| `read_widget_tree` | Dump the live element tree with keys and text. |
| `find_widgets` | Match widgets by `type` / `key` / `text`. |
| `read_screen_text` | Every visible text string — the "did the screen change" check. |
| `tap_widget` | Tap a matched widget through real pointer events. |
| `enter_text` | Fill a text field, optionally invoking `onSubmitted`. |
| `swipe` | Drag left / right / up / down from a widget or the screen center. |
| `read_app_logs` | The app's stdout / stderr / `dart:developer` output since connect. |
| `start_state_watch` | Poll expressions; notify on change. |
| `stop_state_watch` | Stop the watch. |
| `start_change_refresh` | After analysis is clean, reload changed classes and call their methods. |
| `refresh_changed_members` | Run that refresh once and report the class and method names. |
| `stop_change_refresh` | Stop the refresh interval. |

Most tools take an optional `app` argument — the session id from
`connect_to_app`, for example `app-1`. Omit it to use the most recently
connected app. The server also registers prompts (`connect-and-list-state`,
`set-state-and-confirm`, `open-route-and-verify`, `drive-the-ui`) and resources
(`flutter-ai-whisper://sessions`, `flutter-ai-whisper://app-logs`).

### `discover_running_apps`

| Parameter | Required | Description |
| --- | --- | --- |
| `workspaceFilter` | no | Substring of the workspace root, for example `sample_app`, when several apps are running. |

### `connect_to_app`

| Parameter | Required | Description |
| --- | --- | --- |
| `vmUri` | no | WebSocket URI of one specific app. Omit it to auto-discover. |
| `workspaceFilter` | no | Substring of the workspace root used during auto-discovery. |

The result names the new session id and reports which VM features this target
implements. Flutter Web cannot enumerate the heap. Native debug builds can.

Sessions stay open in parallel: connect to the Android app and the Chrome app
in the same conversation, then pass `app` to each tool. Before every call the
server probes the socket — if the app was stopped or relaunched, a discovered
session reconnects through the Dart Tooling Daemon automatically (a notice
arrives in the MCP log) and the call proceeds. Sessions opened from a pasted
`vmUri` cannot reconnect this way, because the auth code is per-run; the error
then says to call `connect_to_app` with no arguments.

### `list_active_state_holders`

| Parameter | Required | Description |
| --- | --- | --- |
| `filter` | no | Case-insensitive substring match on the holder name. |
| `expressions` | no | Dart expressions to evaluate, such as `counterCubit.count`. Required on Flutter Web. |
| `libraryUri` | no | Library to evaluate in. Required for private names. |

### `suggest_state_holders`

| Parameter | Required | Description |
| --- | --- | --- |
| `packageRoot` | yes | Absolute path of the Flutter package that contains `lib/`. |

Scans `lib/**.dart` for top-level variables and classes with state-like names
(the same `Bloc` / `Cubit` / `Notifier` / `Controller` / `Store` / ... list the
heap search uses), then evaluates each variable in its own declaring library
against the connected app. On Flutter Web this replaces enumeration, which does
not exist there; unconnected, it still lists the candidates from source.

### `inject_state_variable`

| Parameter | Required | Description |
| --- | --- | --- |
| `expression` | one of | One Dart expression, such as `counterCubit.setValue(42)`. |
| `targetExpression` | with `newValueExpression` | Left-hand side of an assignment. |
| `newValueExpression` | with `targetExpression` | Right-hand side of an assignment. |
| `libraryUri` | no | Library to evaluate in. |

Prefer `expression`. The pair `targetExpression` / `newValueExpression` builds
`target = value`, and that fails on `final` globals with `Setter not found`.

`evaluate` accepts one expression, not a list of statements. Wrap several
statements in an immediately invoked function:

```dart
(() { obj.a = 1; obj.b = 2; return 'done'; })()
```

### `trigger_route_navigation`

| Parameter | Required | Description |
| --- | --- | --- |
| `routePath` | yes | Named route, for example `/profile`. |
| `mode` | no | `push` (default), `replace` (replace the top route), or `removeAll` (clear the stack, then push). |

The tool walks the element tree until it finds a context under a `Navigator`.
`Navigator.of` on `rootElement` throws, because that element sits above the
navigator. The route must already exist in the app's `routes` table (or an
equivalent `onGenerateRoute`). The tool cannot invent a page that was never
registered.

### `pop_route`

Pops the top route with `maybePop`, so `PopScope` / `WillPopScope` guards are
respected. Takes no parameters beyond `app`.

### `read_widget_tree`, `find_widgets`, `read_screen_text`

| Parameter | Required | Description |
| --- | --- | --- |
| `typeFilter` (`read_widget_tree`) | no | Substring of the widget class name to include. |
| `type` / `key` / `text` (`find_widgets`) | no | Match criteria, combined with AND. |
| `limit` (`find_widgets`) | no | Maximum matches. Defaults to 20. |
| `maxDepth` / `maxNodes` (`read_widget_tree`) | no | Tree walk bounds. Default 12 / 400. |

`read_widget_tree` dumps the element tree, one widget per line, with keys and
text contents. `find_widgets` matches by class-name substring, key substring,
or displayed-text substring, and reports the match number, its ancestors, and
the criteria to pass on to `tap_widget` / `enter_text` / `swipe` with an
`index`. `read_screen_text` returns every visible text string — it replaces
the "confirm the screen, not the variable" snippet below.

### `tap_widget`, `enter_text`, `swipe`

| Parameter | Required | Description |
| --- | --- | --- |
| `type` / `key` / `text` | see below | The same match criteria as `find_widgets`. |
| `index` | no | Which match to act on when several match. Defaults to 0. |
| `text` (`enter_text`) | yes | The text to put in the field. |
| `submit` (`enter_text`) | no | Also invoke the field's `onSubmitted`. |
| `direction` (`swipe`) | yes | `left`, `right`, `up`, or `down`. |
| `distance` (`swipe`) | no | Logical pixels. Defaults to 300. |

These tools locate a widget with the `find_widgets` criteria and act on it
through `WidgetsBinding.instance.handlePointerEvent` — real pointer events, so
the app's own gesture recognizers respond exactly as to a finger. `tap_widget`
and `enter_text` need at least one criterion; `swipe` starts from the screen
center when none is given.

`enter_text` writes the field's `TextEditingController`, which repaints on the
next frame but does **not** fire `onChanged`; pass `submit: true` to invoke the
field's `onSubmitted` handler instead. After each interaction, confirm with
`read_screen_text`, and check `read_app_logs` when nothing happens.

### `read_app_logs`

| Parameter | Required | Description |
| --- | --- | --- |
| `limit` | no | Maximum lines, newest kept. Defaults to 100. |
| `stream` | no | `stdout`, `stderr`, or `logging`. Omit for all. |
| `filter` | no | Case-insensitive substring filter on the message. |

The server subscribes to the app's `Stdout`, `Stderr`, and `Logging` VM streams
at connect: debug `print`s, Flutter framework errors (debug builds print them
on stdout), and `dart:developer.log` output. Lines are forwarded live to the
MCP logging channel under the `app` logger and kept in a 500-line ring buffer
that this tool reads back.

### `start_state_watch` / `stop_state_watch`

| Parameter | Required | Description |
| --- | --- | --- |
| `expressions` | yes | Dart expressions to poll, such as `["counterCubit.count"]`. |
| `intervalSeconds` | no | Seconds between polls. Defaults to 2. |
| `libraryUri` | no | Library to evaluate in. Needed for private names. |

The watch reports the baseline once, then sends an MCP log notification from
the `state_watch` logger whenever any value changes (`expr: 41 => 42`). It
survives an app restart because the session reconnects automatically.

### `start_change_refresh`

| Parameter | Required | Description |
| --- | --- | --- |
| `packageRoot` | yes | Absolute path of the Flutter package to analyze. |
| `intervalSeconds` | no | Seconds between passes. Defaults to 10. |

Call `connect_to_app` first. The first pass records the class and method bodies and does not call them. On a later edit, the server runs `dart analyze`. When that report has no errors, it calls Flutter's `reloadSources` service, then `ext.flutter.reassemble`, then each changed zero-argument method. `State` methods run inside `setState`. Methods with required parameters are named in the log and are not called. Results arrive as MCP log notifications.

### `refresh_changed_members`

| Parameter | Required | Description |
| --- | --- | --- |
| `packageRoot` | no | Required only when the watch is not already running. |

### `stop_change_refresh`

Stops the interval. Takes no parameters.

## Platform support

| Capability | Android, iOS, desktop | Flutter Web |
| --- | --- | --- |
| `evaluate` | yes | yes |
| `getClassList` and `getInstances` | yes | no |
| Root-library variables | yes | empty |
| `dart:mirrors` | yes | no |
| Named-route navigation | yes | yes |

On Flutter Web, `list_active_state_holders` cannot search the heap. Call
`suggest_state_holders` with the app's `packageRoot` — it derives the holder
names from `lib/**.dart` and probes them in their declaring libraries. Or read
the source and name the holders yourself:

```json
{
  "name": "list_active_state_holders",
  "arguments": {
    "expressions": ["counterCubit.count", "authNotifier.isLoggedIn"]
  }
}
```

On native targets, class-name discovery is a heuristic. It looks for names
containing `Bloc`, `Cubit`, `Notifier`, `Provider`, `Controller`, `Store`,
`State`, `Manager`, `Model`, or `ViewModel`. Holders outside that list need
`expressions`.

## Rules that save a failed call

**One expression, one library.** Visibility follows that library's imports and
exports. The wrong library yields `CompilationError: Undefined name` even when
the object exists. A barrel file that exports the holder is often why the root
library can see it.

**Private names need `libraryUri`.** `_field`, `_HomePageState`, and
`_increment` all fail to compile unless evaluation happens in the library that
declares them:

```json
{
  "libraryUri": "package:my_app/pages/home_page.dart",
  "expression": "_localCounter.toString()"
}
```

When the URI does not match, the error lists the app's libraries.

**You can only call what the object exposes.** A getter without a setter cannot
be assigned. Call the method the class already has:

```dart
s.setState(() { for (var i = 0; i < 12; i++) { appState.incrementCounter(); } });
```

**Changing a field does not repaint the screen.** GetX `Rx`, Riverpod, Bloc,
`ValueNotifier`, and `ChangeNotifier` notify themselves. Plain objects and
private `State` fields need `setState` around the write. `setState` runs on the
next frame. If another route is covering that page, the rebuild waits until the
page is visible again. Pop back first, then read the `Text` widgets in the tree
to confirm the screen changed. Re-reading the variable only proves the object
changed.

## Recipes

### Plain object

```json
{
  "name": "inject_state_variable",
  "arguments": { "expression": "counterCubit.setValue(42)" }
}
```

If the widget does not listen to that object, wrap the call in `setState` on
the `State` that builds the text. See the example below.

### Riverpod

`State` on a notifier is `@protected`, so assign through a method the notifier
exposes, reached from a `ProviderContainer` the agent can name:

```json
{
  "name": "inject_state_variable",
  "arguments": {
    "expression": "container.read(counterProvider.notifier).setValue(77)"
  }
}
```

Riverpod notifies listeners itself.

### Bloc

There is no global registry. Keep a handle when the provider is created, and
dispatch an event:

```dart
late final CounterBloc activeBloc;
// ...
BlocProvider(create: (_) => activeBloc = CounterBloc()),
```

```json
{
  "name": "inject_state_variable",
  "arguments": { "expression": "activeBloc.add(const CounterSet(55))" }
}
```

`BlocProvider(create:)` is lazy. Open that route before the first read, or the
handle is still null.

### GetX

```json
{
  "name": "inject_state_variable",
  "arguments": { "expression": "Get.find<CounterController>().count.value = 9" }
}
```

GetX navigation does not need a `BuildContext`:

```json
{
  "name": "inject_state_variable",
  "arguments": { "expression": "Get.toNamed('/profile')" }
}
```

### Private widget state

Match the widget in the element tree, cast its `State`, and write inside
`setState`. Pass `libraryUri` of the file that declares `_HomePageState`.

```dart
(() {
  Element? t;
  void walk(Element e) {
    if (t != null) return;
    if (e.widget is HomePage) { t = e; return; }
    e.visitChildren(walk);
  }
  walk(WidgetsBinding.instance.rootElement!);
  if (t == null) return 'not-found';
  final s = (t as StatefulElement).state as _HomePageState;
  s.setState(() { s._localCounter = 12; });
  return 'ok';
})()
```

### Confirm the screen, not the variable

The `read_screen_text` tool does this in one call:

```json
{ "name": "read_screen_text", "arguments": {} }
```

The equivalent hand-written walk, for when you want it inline in one
expression:

```dart
(() {
  final texts = <String>[];
  void walk(Element e) {
    final w = e.widget;
    if (w is Text && (w.data ?? '').trim().isNotEmpty) texts.add(w.data!);
    e.visitChildren(walk);
  }
  walk(WidgetsBinding.instance.rootElement!);
  return texts.join(' | ');
})()
```

## Prompts that work

The server registers these as MCP prompts (`connect-and-list-state`,
`set-state-and-confirm`, `open-route-and-verify`, `drive-the-ui`), so the
client can pick them from a list. After the server is registered and the app
is running:

> Connect to the running app and list the state you can see. On web, read the
> source and probe the top-level holders by name.

> Set the cart total to 19.99 by calling the method the store already exposes.
> If the page does not rebuild by itself, do it inside setState, then read the
> screen text to confirm.

> Open the `/profile` route, then come back and tell me whether the home page
> rebuilt.

> In the running app, accomplish: log in as test@example.com. Use
> find_widgets to locate the controls, tap_widget to tap them, enter_text to
> fill fields. After each step, read the screen text to confirm.

A worked counter app, including the private-state case, is in
[`example/README.md`](example/README.md).

## Troubleshooting

| What you see | What to do |
| --- | --- |
| `Not connected to a Flutter app` | Call `connect_to_app` with no arguments. |
| `WebSocketException` and HTTP 200 | You used the app URL. Use discovery, or the `debug service` WebSocket. |
| HTTP 403 | The auth code is missing or from a previous run. Reconnect with no URI. |
| `stopped or restarted` after an app relaunch | The session could not re-discover. Call `connect_to_app` with no arguments. |
| `Setter not found` | The target is `final`. Call a method via `expression`. |
| `Undefined name '_x'` | Pass `libraryUri` of the declaring library. |
| Empty state list on web | Call `suggest_state_holders`, or pass `expressions`. Heap enumeration does not exist on web. |
| Navigation says the route was rejected | Register that name in the app's route table. |
| Variable changed, screen did not | Wrap the write in `setState`, or pop back to that route first. |
| `tap_widget` says `no-matching-widget` | Loosen or change criteria; run `find_widgets` first and pass its match `index`. |
| `enter_text` filled the field but `onChanged` did not fire | Programmatic writes never do. Pass `submit: true` to invoke `onSubmitted`. |

Tool failures come back as `isError: true`. They do not drop the MCP session.
`isError` is nullable: `null` means success.

## Security

The server evaluates arbitrary Dart inside the app process, with that app's
privileges. Use it on a debug build you control, on localhost.

Do not point it at a production build, a release build, or an app you do not
trust. Do not expose the VM Service port beyond your machine. Anyone who can
open that socket can read and overwrite runtime state.

## Development

```console
dart pub get --no-example
dart analyze
dart test
```

The tests include a fake VM Service WebSocket server
([`test/fake_vm_service.dart`](test/fake_vm_service.dart)), so connection,
reconnect, log forwarding, and every emitted app-side snippet are covered
without a running Flutter app. The interaction snippets are also parsed with
the analyzer in [`test/snippets_test.dart`](test/snippets_test.dart), which
catches escaping bugs before they reach a real app.

CI runs these checks plus the example app and the DevTools extension with the
Flutter SDK (`.github/workflows/ci.yml`).

Agent-facing rules (connection, privacy, rebuilds, state-management recipes)
live in [`AGENTS.md`](AGENTS.md). [`llms.txt`](llms.txt) is the same guide for
other LLM tooling.

## License

MIT. See [LICENSE](LICENSE).
