---
inclusion: always
---

# Product Overview

## What this is

`flutter_ai_whisper` is an MCP (Model Context Protocol) server that lets an AI
coding agent inspect and mutate the runtime state of a **running** Flutter app,
and drive its navigation, without modifying that app.

It is a Dart CLI. It is **not** a Flutter package and has **no Flutter
dependency** — it is an external process that talks to an app over the Dart VM
Service WebSocket.

## Why it exists

Automated Flutter UI testing usually means either instrumenting the app under
test or driving it blind through taps. This takes a third route: it uses the
debug protocol the Dart VM already exposes in debug builds, so it works against
an unmodified app.

State injection is also genuinely useful outside testing — reproducing an edge
case, forcing an error state, or jumping to a screen during development.

## Users

An AI agent operating an app the developer is running locally in debug mode.

## Key features

Nineteen MCP tools, in six groups:

| Group | Tools |
| --- | --- |
| Connection | `discover_running_apps`, `connect_to_app` (returns the session id) |
| State | `list_active_state_holders`, `suggest_state_holders`, `inject_state_variable` |
| UI inspection | `read_widget_tree`, `find_widgets`, `read_screen_text` |
| UI interaction | `tap_widget`, `enter_text`, `swipe` |
| Observation | `read_app_logs`, `start_state_watch`, `stop_state_watch` |
| Navigation & refresh | `trigger_route_navigation`, `pop_route`, `start_change_refresh`, `refresh_changed_members`, `stop_change_refresh` |

Every tool takes an optional `app` session id, so several apps can be driven in
one conversation. Discovered sessions reconnect automatically through the Dart
Tooling Daemon after an app restart.

Works with any state management. Riverpod, Bloc, GetX, plain objects and
hand-rolled libraries differ only in how you obtain a reference and whether they
self-notify — nothing is special-cased.

## Constraints that shape the design

- **No app instrumentation.** The target app is unmodified, so discovery must
  work from outside the process.
- **Flutter Web cannot be enumerated.** `getClassList`, `rootLib.variables` and
  `dart:mirrors` are all unavailable there, so state is addressed by name —
  `suggest_state_holders` derives those names from the app's source.
- **The VM Service URI is per-run.** Its path segment is an auth code that
  changes on every relaunch, which is why connection is a tool call backed by
  Dart Tooling Daemon discovery rather than a configured constant.

## Non-goals

- Not a production or release-build tool; no VM Service is exposed then.
- Not a UI automation framework for CI: interactions drive a debug session
  over the VM Service, not headless test bindings.
- Not a debugger replacement.

## Security posture

The server executes arbitrary Dart inside the app process with the app's full
privileges. **Development only.** Never point it at a production build or an app
you do not control, and never expose the VM Service port beyond localhost.

## Deeper reference

`AGENTS.md` is the canonical agent guide: architecture, scope and reachability
rules, rebuild semantics, and state-management recipes. Read it for depth; this
file is the orientation.
