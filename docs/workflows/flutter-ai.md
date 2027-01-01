# Flutter AI with dai

Follow [Flutter AI Get Started](https://docs.flutter.dev/ai/get-started) for the Dart MCP server and official skills. Use the standalone `dai` command or the [local GitHub CLI extension](../versions/v4.md).

## Discover project tools

Start in a trusted project containing `pubspec.yaml`. Put Dart and Flutter on your path. The SDK launcher may fetch packages from pub.dev on first use.

```sh
dai flutter tools .
dai --flutter "Analyze this project and report the problems you find."
```

Review the server launch prompt. dai advertises the chosen project through MCP roots. The agent can request tools exposed by the server. Review each tool name and its arguments before approving the call. Availability depends on your SDK, project and running app. Hot reload and widget inspection may require an active debug session.

## Add an optional skill

Installing skills requires Node.js and `npx`. Review the two installation commands separately. They fetch third-party code from `flutter/agent-plugins` and `dart-lang/skills` and may change existing project skills. Inspect the diff before committing.

```sh
dai flutter install .
dai flutter skills .
```

Replace `NAME` with a listed directory name. The first example uses MCP tools. The second loads the skill without starting the server.

```sh
dai --flutter --flutter-skill NAME "Plan a widget test."
dai --dir . --flutter-skill NAME "Explain the architecture."
```

The loader reads only the selected `.agents/skills/NAME/SKILL.md` inside the project. It rejects paths outside the project and does not automatically run scripts or load referenced files.

## Review permissions and run tests

MCP roots describe the workspace without enforcing isolation. Approved server tools can change files, execute code or use the network with your user permissions. `--write` controls only the built-in file writer. Remove sensitive environment variables and check the selected model before starting.

Run these checks from the dai repository root.

```sh
dart test/integrations/test_flutter_ai.dart
dart test/integrations/test_flutter_ai.dart mcp-server
```

The second command starts the real SDK server in a temporary project, lists tools and invokes `analyze_files`. If startup fails, check your stable Dart version and access to pub.dev.
