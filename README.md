# dai

**A Dart assistant for the terminal, Flutter desktop and IntelliJ IDEA.** Ask a question, search a folder of notes, or prepare a pull request review. Start with a local Ollama model and enable the tools you need for each task.

![Word cloud showing dai surrounded by Dart, Flutter, GitHub, Ollama, MCP, SQLite, skills and review tools](docs/assets/word-cloud.svg)

**CLI and desktop 132.0.0-dev.1 · Public source preview**

[Roadmap through 132.0](docs/roadmap.md) · [Sample journal](examples/journal/README.md) · [Workflow basics](docs/v8.md) · [7.0 release checks](docs/v7.md) · [Session guide](docs/v6.md) · [Run with Docker](docs/docker.md) · [Try the CLI](#quick-start) · [Connect GitHub](#github-integration) · [Use Flutter AI](#flutter-ai) · [Run the tests](#testing-and-packaging)

> [!NOTE]
> This preview ships source code only. The Linux x64 desktop archive and web dashboard were built and checked locally. The full Docker image build, container tests and native macOS build, signing and notarization checks are still pending. See [release verification](docs/release-verification.md) before distributing binaries.

**[English guide](#table-of-contents) · [Deutsch](#deutsch) · [dart_evals EN / DE](packages/dart_evals/README.md) · [Evaluation walkthrough](docs/evals.md)**

## Table of contents

1. [Choose an interface](#choose-an-interface)
2. [Quick start](#quick-start)
3. [Everyday workflows](#everyday-workflows)
4. [Models and configuration](#models-and-configuration)
5. [Files, permissions and external tools](#files-permissions-and-external-tools)
6. [Flutter AI](#flutter-ai)
7. [GitHub integration](#github-integration)
8. [Automated reviews and issue triage](#automated-reviews-and-issue-triage)
9. [Desktop and IntelliJ IDEA](#desktop-and-intellij-idea)
10. [Architecture and UML](#architecture-and-uml)
11. [Dart examples](#dart-examples)
12. [Data and privacy](#data-and-privacy)
13. [Testing and packaging](#testing-and-packaging)
14. [Troubleshooting](#troubleshooting)
15. [Repository guide](#repository-guide)
16. [Model evaluation and SQLite history](#model-evaluation-and-sqlite-history)
   - [Calibration](#calibrate-the-judge)
   - [Publication gate](#mandatory-checks-before-a-draft-pr)
17. [Resumable delivery and adaptive code search](#resumable-delivery-and-adaptive-code-search)
18. [Deutsch](#deutsch)

## Choose an interface

| I want to… | Start here | What I need |
|---|---|---|
| Ask a question or work with local files | `dai` | Dart SDK to build, a running model for chat |
| Preview a multi-step task | [Workflow guide](docs/v8.md) | `dai workflow plan examples/brief.json` works offline |
| Run the CLI in a Linux container | [Docker guide](docs/docker.md) | Docker Engine or Docker Desktop with a host or containerized model for chat |
| Run the same assistant through GitHub CLI | `gh dai` | GitHub CLI and the local extension |
| Pick a GitHub repository and inspect open work | `dai app open` | A configured GitHub App and device authorization |
| Inspect a Flutter project | `dai --flutter` | Dart MCP server and a trusted project |
| Watch tool activity and approve edits in a window | [Desktop](#desktop-and-intellij-idea) | Flutter and a native desktop toolchain |
| Ask about a selection in the editor | [IntelliJ plugin](intellij/README.md) | IntelliJ Platform 251+ and the standalone CLI |
| Generate review drafts when events arrive | [Review worker](automation/README.md) | A private test installation, signed webhooks and Ollama |

## Quick start

Run commands from the repository root unless a section specifies another directory. Use **Dart 3.13 or later within Dart 3**. The CLI uses the system SQLite library for saved sessions and jobs. Flutter is only required for the desktop build and Flutter-specific features.

### 1. Check the CLI without a model

```bash
dart --version
dart pub get
dart agent.dart --version
dart agent.dart --demo
```

Expect `dai 132.0.0-dev.1` followed by your machine's date and time. The demo invokes the clock tool directly. It does not test a model connection.

**Docker alternative**  From the checkout, build the CLI or load a private archive and skip the build. The demo works offline once the image is available.

```bash
docker compose build dai
docker compose run --rm dai --demo
```

Follow the [Docker guide](docs/docker.md) to connect to an existing Ollama server or start a separate model container with the `local` profile. Both options keep session data in a named volume. The optional `jobs` profile runs scheduled tasks. Use `dai jobs health` to check the runner and `dai state backup` to save messages and schedules before a migration.

### 2. Install the standalone command

```bash
sh install.sh
export PATH="$HOME/.local/bin:$PATH"
dai --help
```

Add the export to your shell startup file once if needed. The installer writes `dai` to `$HOME/.local/bin`. Use `sh install.sh --update` to replace an existing build. To run from source, substitute `dart agent.dart` for `dai` throughout this guide.

### 3. Ask a first question

Start [Ollama](https://ollama.com/download), then download the default model and send a prompt.

```bash
ollama pull qwen3:4b
dai --stream "Explain what a pull request is in two sentences."
```

Run `dai` without a prompt for interactive chat. Type `/exit` to leave or `/reset` to clear the current conversation. Place options **before** the prompt.

> [!TIP]
> Some interface labels and confirmation prompts are in German. At `[j/N]`, type `j` to approve. Press Enter to decline. The review worker has its own confirmation phrase.

### 4. Optional GitHub CLI extension

```bash
sh tool/gh.sh install
gh dai --version
gh dai --demo
gh dai --session learning "Give me a short exercise on Dart streams."
```

Use `sh tool/gh.sh update` after pulling new source. The extension has its own executable and shares the CLI's local database. See [installation and removal](docs/v4.md) for paths and troubleshooting.

## Everyday workflows

Start with the [Matt Pocock workflow](docs/pocock.md) to clarify a feature, draft acceptance criteria, queue small issues and collect independent review evidence. Try `dai delivery next examples/pocock/queue.json` offline.

[Run autonomous delivery](docs/autonomous.md) to implement queued Dart tasks in disposable Docker containers and optionally open draft pull requests with `dai delivery auto STATE.json CONFIG.json --publish`.
Draft publication requires a [calibrated judge and evaluation baseline](docs/autonomous.md#mandatory-publication-evaluation). Previews need neither.
See [multi-file features](docs/features.md) for a worked example with a shared rule, two entry points and two tests.
Use [automatic discovery](docs/discovery.md) to choose files from the pinned Git tree and coordinate moves, deletions and Pub changes.
See [resumable delivery and adaptive code search](#resumable-delivery-and-adaptive-code-search) for checkpointing, project memory and paired benchmarks.

### Find similar documents offline

Run `dai kb overlap examples/overlap 70` to find two versions of the same note. Five of seven distinct three-word phrases match. The report lists filenames and counts without quoting the notes. In **Knowledge**, choose **Find similar documents**. See the [overlap guide](docs/v132.md) for the calculation and its limits.

### Repair a link in a new copy

```sh
src=examples/links/after
dai repair list "$src"
dai repair suggest "$src" 2
gh dai repair plan "$src" examples/links/repairs.json
```

Choose **Knowledge → Suggest link fixes** to inspect candidates offline. Check each destination before approving a copy. The [repair guide](docs/v130.md) covers review, saving and verification.

### Check a collection after moving a heading

```sh
old=examples/links/before
new=examples/links/after
dai links delta "$old" "$new"
gh dai links unreachable "$new" index.md
```

The example renames a heading and adds a link to a missing page. Select **Knowledge → Audit links** to see the locations offline. The [link guide](docs/v120.md) explains the supported Markdown subset and how to check routes and incoming links.

### Compare document versions

Use two directories with explicit source lists. This example shows a change in opening hours.

```sh
old=examples/changes/before
new=examples/changes/after
dai changes stats "$old" "$new"
gh dai changes markdown "$old" "$new"
```

In **Knowledge**, set the current and earlier directories and choose **Compare offline**. The [comparison guide](docs/v110.md) covers line references, privacy checks and optional model review.

### Create and review a session log

Generate a Markdown draft and replace each placeholder. Review potential privacy findings before saving a copy. Use an unused filename for shell redirection.

```sh
dai capture template 2027-01-08 "Import review" > draft.md
# Edit draft.md before continuing.
dai capture validate draft.md
dai capture scan draft.md
dai capture plan draft.md
```

See the [capture guide](docs/v100.md) for approval, extending a journal and verifying a copy. Choose **Knowledge → Privacy review** to check existing entries on desktop. Manual review remains necessary.

### Resume work from a session log

Read the [sample journal](examples/journal/README.md) to see what changed, why it changed and which checks remain. Use **Knowledge → Session handoff** in Flutter or run these commands from a checkout.

```sh
dai journal list examples/journal
dai journal find examples/journal "export"
gh dai journal actions examples/journal
dai journal handoff examples/journal
```

The journal reads only the notes listed in its manifest. It never imports saved conversations automatically. See the [journal guide](docs/v90.md) for the format, limits and batch workflow.

### Fit tasks into a day

Give a task a duration such as `minutes:45`. Without an estimate dai reserves 30 minutes. Try the [sample windows](examples/agenda/windows.json) and check what remains unscheduled.

```sh
dai schedule markdown examples/agenda examples/agenda/windows.json
gh dai schedule risks examples/agenda examples/agenda/windows.json
```

On Flutter desktop choose **Knowledge → Time plan**. The [planning guide](docs/v80.md) covers comparisons, calendar export and daily batches.

### Turn Markdown checkboxes into a local agenda

Use the [sample notes](examples/agenda/notes.md) or point dai at your own folder with a [source manifest](examples/agenda/sources.json). These commands read the listed files without changing them or contacting a model.

```sh
dai agenda plan examples/agenda
dai agenda due examples/agenda 2027-01-09
gh dai agenda tag examples/agenda study
```

On Flutter desktop, open **Knowledge**, set the directory and choose **Open agenda**. See the [agenda guide](docs/v70.md) for Markdown reports, calendar files and prompt batches.

### Review multiple tasks before sending them

Run a template against several inputs offline. The following example previews two lessons, one about rainbows and one about orbits.

```sh
p=examples/prompts/lesson.prompt.json
b=examples/prompts/batch.json
dai prompt batch inspect "$p" "$b"
dai prompt batch duplicates "$p" "$b"
dai prompt batch preview "$p" "$b" --max-requests 2
```

Open **Prompt templates → Build fields → Preview batch** in Flutter desktop to inspect the same inputs locally. The [batch guide](docs/v60.md) covers approved runs, partial failures and Markdown reports.

### Reuse a prompt across projects

A template is a JSON file with named fields. Keep your input values in a separate file so you can reuse the same instructions. Try this offline with the supplied lesson template.

```sh
p=examples/prompts/lesson.prompt.json
v=examples/prompts/values.json
dai prompt inspect "$p"
dai prompt render "$p" "$v"
dai prompt check "$p" examples/prompts/cases.json
dai prompt preview "$p" "$v"
```

The example asks for a beginner lesson about rainbows. Edit the values to change the audience or topic. On Flutter desktop, open **Prompt templates**, choose **Build fields**, fill the inputs and select **Render offline**. See the [prompt guide](docs/v50.md) for workflow export, local testing and approved model calls.

### Ask questions about a private collection

Start with the included garden and workshop notes. The following commands stay offline and require no model. The same commands work with `gh dai`.

```bash
dai kb list examples/knowledge
dai kb search examples/knowledge "greenhouse"
dai kb preview examples/knowledge "When does the greenhouse open?"
dai kb eval examples/knowledge examples/retrieval.json
```

Check the selected passages and your configured Ollama destination. To send a question, replace `DIGEST` with the preview digest for that exact question. The answer includes an excerpt from the selected text. Verify the saved evidence locally and check that the quotation supports the conclusion.

```bash
dai kb ask examples/knowledge "When does the greenhouse open?" --approve DIGEST > answer.json
dai kb verify examples/knowledge answer.json
```

### Research without sending a prompt

Find a phrase, read its surrounding lines, or collect one top passage per source. Only files listed in the manifest are searched. The report includes excerpts and filenames, so choose a private location before redirecting output.

```sh
dai kb audit examples/knowledge
dai kb phrase examples/knowledge "greenhouse opens"
dai kb scope examples/knowledge workshop.txt 1 opens
dai kb context examples/knowledge greenhouse
dai kb extracts examples/knowledge opens
dai kb brief examples/knowledge opens
```

Use **Offline brief** in the desktop Knowledge window to select and copy Markdown. To check a revised collection against the original, run `dai kb compare examples/knowledge UPDATED_DIRECTORY examples/retrieval.json`. A regression returns exit code 1. See the [40.0 preview notes](docs/v40.md) for search limits and upgrade guidance.

In Flutter desktop, select **Knowledge** and enter the directory containing [sources.json](examples/knowledge/sources.json). Choose **Preview offline** before sending any excerpts. For custom workflows and portable exports, see the [knowledge guide](docs/roadmap.md).

### Create and check a workflow suite

Create two editable starter kits without sending any model requests. These commands work in an empty directory with the installed CLI.

```bash
suite=$(mktemp -d)
dai workflow init summary "$suite"
dai workflow init decision "$suite"
dai workflow suite "$suite" --check --max-requests 4
```

Review the generated JSON files. Remove `--check` to run the four cases with Ollama. The report separates unexpected answers from model errors. See the [workflow guide for versions 13–20](docs/roadmap.md) for limits and privacy details.

| Task | Command |
|---|---|
| Inspect input paths offline | `dai workflow inspect examples/parallel.json` |
| Draw a dependency graph | `dai workflow inspect examples/parallel.json --mermaid` |
| Plan just one branch | `dai workflow plan examples/parallel.json --target risks` |
| Follow progress on stderr | `dai workflow run examples/brief.json --events --max-requests 3` |
| Compare evaluation reports | `dai workflow compare baseline.json current.json` |

Flutter desktop supports target selection, request limits and per-step status in **Workflows**. Use the CLI or GitHub CLI extension for suites.

### Test a workflow against examples

The decision workflow returns a summary and a boolean. Its two sample cases check whether the model distinguishes an approval from a suggestion. The first command works offline. The second sends the sample tasks to Ollama.

```bash
dai workflow eval examples/decision.json examples/decisions.jsonl --check
dai workflow eval examples/decision.json examples/decisions.jsonl
```

For file-based input, run `dai workflow batch examples/notes.json examples/notes.jsonl`. Each line starts an independent run. Read the [workflow reference](docs/roadmap.md) for output types, concurrency limits, batch processing and evaluation reports.

### Turn notes into a summary

Preview the steps offline. Then run the same file against your configured Ollama server. The first step extracts decisions and questions. The second receives those findings and writes the summary.

```bash
dai workflow plan examples/notes.json
printf '%s\n' 'Friday works. Who will book the room?' | \
  dai workflow run examples/notes.json --stdin
```

See the [workflow guide](docs/v8.md) for the JSON format, input limits and Docker commands.

### Preview access before chatting

```bash
dai --plan --read-only --dir .
dai --read-only --dir . "Summarize the README."
```

The first command returns JSON without contacting a model. The second allows the clock and text browsing, disables processes and rejects persistent sessions. Your model can still see file contents. See [preview limits](docs/v5.md).

### Reuse a review profile

```bash
dai --profile examples/review.json --dir . --plan
dai --profile examples/review.json --dir . "Review the setup instructions."
```

The [example](examples/review.json) enables read-only access, streaming and team review. Change the target folder with `--dir` or override the local model with `--model`. The [profile reference](docs/v5.md) lists all accepted settings.

### Continue a conversation

```bash
dai --session travel "Plan a three-day trip by train with one small backpack."
dai --session travel "Turn the plan into a packing list."
dai --search "backpack"
```

Named sessions persist across restarts. The model receives up to the last eight question-and-answer pairs. Choose fewer with `--context-turns 2` or omit previous messages with `--context-turns 0`. In interactive chat, `/context` previews the selection locally. Search returns up to 50 matching messages across saved sessions. Names accept 1–60 letters from the English alphabet, digits, underscores or hyphens.

Inspect saved chats without starting a model. Listing displays only names and counts. Use [the session guide](docs/v6.md) for output formats and limits.

```bash
dai sessions list
dai sessions show travel --limit 4
gh dai sessions list --json
```

To try a different direction, run `dai sessions fork travel travel-budget` and continue with `dai --session travel-budget`. This copies the entire saved conversation into a fresh name. Resetting a conversation leaves other copies intact.

To move one saved chat, run `dai sessions export travel .` in a private folder. The resulting archive is **unencrypted**. Follow [backup and restore](docs/v6.md) to preview the destination and import without overwriting existing sessions.

Use separate session names for unrelated repositories. A session follows its name across directories.

### Search local notes and save a draft

This example creates a disposable folder and a two-line source document.

```bash
notes="$(mktemp -d)"
printf '%s\n' 'Pilot starts on Monday.' 'Feedback is due on Friday.' > "$notes/plan.md"
dai --rag "$notes" "When is feedback due? Cite the source file."
dai --dir "$notes" --write "Read plan.md and draft a checklist in checklist.md."
```

The first answer should cite `plan.md` and mention Friday. The second command can request a write. Read the entire preview before approving.

| Option | How it works |
|---|---|
| `--rag PATH` | Searches text for words shared with the prompt and adds up to four matching excerpts. |
| `--dir PATH` | Lets the model list entries and request individual files under a root. |
| `--write` | Enables confirmed whole-file writes in an existing directory. |
| `--team` | Uses the same model for a planning pass, tool-enabled execution and a separate critique. |

Retrieval scans up to 2,000 entries and 200 matching files per question. It accepts Markdown, TXT, CSV, JSON, Dart and RST files up to 256,000 bytes each. It uses word overlap, so a question phrased with unrelated synonyms can miss the relevant document.

### Read a PDF or a pipe

```bash
# With Poppler's pdftotext on PATH
dai --dir . "Read pages 1 through 5 of report.pdf and list the deadlines."

# Send multiline input to a local model
printf '%s\n' 'First observation' 'Second observation' | dai --stdin
```

PDF extraction reads up to five pages per call, accepts files up to 30 MB and limits the returned text to about 16,000 characters. Scanned pages need separate OCR. Reserve `--stdin` for tasks that do not need interactive approval.

### Schedule a practice prompt

```bash
dai jobs add vocabulary 60 "Give me one new English word and a short exercise."
dai jobs tick
dai jobs list
```

The interval is in minutes. New jobs are due immediately. `tick` processes currently due jobs once. Use `dai jobs run` for a foreground worker that checks every 15 seconds. Stop it with Ctrl+C and remove the example with `dai jobs remove vocabulary`.

Jobs use the Ollama model selected when the job was created. They have no project folder or shell access. The database keeps the prompt, schedule and latest result. A job claims its next time before it runs, so a crash can delay another attempt until that time.

## Models and configuration

| Provider | CLI selection | Environment variable |
|---|---|---|
| Ollama | Default or `--provider ollama` | `OLLAMA_MODEL`, defaults to `qwen3:4b` |
| OpenAI | `--provider openai --model MODEL_ID` | `OPENAI_API_KEY` |
| Claude | `--provider claude --model MODEL_ID` | `ANTHROPIC_API_KEY` |
| Gemini | `--provider gemini --model MODEL_ID` | `GEMINI_API_KEY` |

Choose an available model with tool calling. Replace `MODEL_ID` with its actual identifier and inject the corresponding key through your environment. The cloud adapters use a Chat Completions-compatible interface. Model capabilities and costs vary.

```bash
dai --model qwen3:4b --stream "Write a concise meeting agenda."
dai --provider openai --model MODEL_ID "Explain this design pattern."
```

Ollama requests default to `http://127.0.0.1:11434/api/chat`. Set `DAI_OLLAMA_URL` to a trusted server origin and use `dai doctor` to check the selected model. A cloud-backed Ollama model may still forward data. Before a direct cloud request, dai asks for permission to send the prompt, history, excerpts and tool results.

## Files, permissions and external tools

A plain chat starts with the clock tool. Enabling a root allows reads without a separate prompt for each file. A write replaces the complete file and can change file permissions or metadata.

### Review and undo an edit

Start an interactive session with `dai --dir . --write`. Review the target and the complete old (`-`) and proposed (`+`) text before accepting. Each line is quoted, including empty lines. The built-in writer checks the last read and checks again after approval. If another editor changed the file, read it again before retrying.

Use `/undo` or the desktop undo arrow to review a reversal. Undo restores the previous text or removes a newly created file after confirmation. It refuses to overwrite a later edit. Only the last built-in write in this active chat can be undone. The in-memory copy disappears on reset or exit. External tools have their own behavior. These checks are optimistic and cannot lock out another process during the final filesystem operation.

| Capability | Enable with | Limits and approvals |
|---|---|---|
| File tools | `--dir PATH` | Up to 150 entries per listing and 32,000 bytes per UTF-8 file. Hidden paths, nested symlinks and some key formats are excluded. |
| Static analysis | `--dir PATH` | The built-in command tool accepts only `dart analyze`, after approval. |
| Git | `--dir PATH --git` | Confirm a new branch, a commit of staged changes, or a PR for an already pushed branch. |
| Web search | `--web` | Requires `BRAVE_SEARCH_API_KEY`. Confirm the search query to retrieve up to five snippets and URLs. |
| Remote status | `--ssh USER@HOST` | Confirm `uptime`, `df -h` or `free -h`. Requires a configured SSH key and known host. |
| Instructions | `--skill FILE.md` | Adds a trusted Markdown file to the system instructions. |
| MCP or Dart plugin | `--mcp FILE.json` or `--plugin FILE.dart` | Confirm process launch and each tool call. Choose one server per invocation. |

```bash
dai --mcp examples/mcp.json "Use the echo tool with the text hello."
dai --plugin examples/plugin.dart "Count the words in: test before release."
dai --web "Find the latest Flutter release notes and include source links."
dai --ssh user@server.example.org "Report available disk space."
```

The example MCP configuration uses a local process over standard input and output.

```json
{
  "command": "dart",
  "args": ["examples/echo.dart"]
}
```

> [!WARNING]
> Directory filters are not an operating-system sandbox. External programs can inherit your credentials, access files and run code as your user. Review their source and arguments. Only enable Git, MCP and analysis tools in trusted projects.

## Flutter AI

Use the [Flutter AI guide](docs/flutter-ai.md) to connect the Dart MCP server and install project skills. From a project with a `pubspec.yaml`, start with discovery.

```bash
dai flutter tools .
dai flutter skills .
dai --flutter "Run static analysis and explain the first warning."
```

The server determines which tools are available. Runtime inspection and hot reload may need an active Flutter debug session. The following optional installation uses Node.js and `npx` and can modify the project.

```bash
dai flutter install .
dai flutter skills .
dai --flutter --flutter-skill SKILL_NAME "Plan a widget test for the login form."
```

Replace `SKILL_NAME` with a listed directory name. A selected skill supplies instructions. The MCP server supplies callable tools. You can load the instructions alone using `--dir . --flutter-skill SKILL_NAME`.

## GitHub integration

Three separate components use GitHub. Installing one does not automatically configure the others.

| Component | Purpose | Authorization |
|---|---|---|
| `gh dai` | Run the agent as a local GitHub CLI extension | Local registration through `gh` |
| `dai --github OWNER/REPO` | Read issues, pull requests or commits on request | Existing GitHub CLI login and tool confirmation |
| `dai app` | Select projects exposed by a GitHub App installation | Device flow with the configured app |

### Connect a private installation

Follow the [private registration guide](docs/github-app.md) to enable device flow and read-only access. Replace both values with those of your test app.

```bash
export DAI_APP_CLIENT_ID="CLIENT_ID"
export DAI_APP_SLUG="APP_SLUG"
dai app install
dai app repos --json
dai app open
```

The first command after configuration prints an installation URL. Open it and choose test repositories. The next commands start separate device authorizations. Check the app name before entering a code at [GitHub device login](https://github.com/login/device).

```mermaid
sequenceDiagram
    actor User
    participant Client as dai client
    participant Auth as GitHub device flow
    participant API as GitHub REST API
    Client->>Auth: Request device code
    Auth-->>Client: User code and polling interval
    Client-->>User: Show verification instructions
    User->>Auth: Confirm the expected app
    loop Until authorized, denied or expired
        Client->>Auth: Poll after the required delay
        Auth-->>Client: Status or user token
    end
    opt Authorized
        Client->>API: List accessible installations and repositories
        API-->>Client: Repository names
        User->>Client: Choose an allowed repository
        Client->>API: Read open issues and pull requests
        API-->>Client: Titles, numbers and links
    end
```

Use `dai app open OWNER/REPO --summary` for an optional Ollama summary of titles, types and numbers. No model tools are enabled during this step. This view does not inspect changed code.

### Work with Git

```bash
dai --github OWNER/REPO "List the open pull requests."
dai --dir . --git "Create a branch named docs/getting-started."
git diff --cached
```

The agent does not stage or push files automatically. Inspect staged changes before approving a commit. Git hooks may run. To request a pull request, push the branch yourself and verify the destination shown before approving.

## Automated reviews and issue triage

The [optional review worker](automation/README.md) is a separate operator service. It verifies signed webhooks, checks a repository allowlist and queues eligible events. It uses a GitHub App installation token scoped to the target repository. The model sees excerpts and has no tools.

```mermaid
stateDiagram-v2
    [*] --> Queued: Accepted event
    Queued --> Running: Worker claims job
    Running --> Failed: Analysis failed
    Failed --> Queued: Operator retries
    Running --> Ready: Draft saved
    Ready --> Ready: Declined or revision changed
    Ready --> Sending: Confirmed and revision current
    Sending --> Sent: GitHub acknowledges
    Sent --> [*]
    note right of Sending
        Check GitHub manually if the result is uncertain.
    end note
```

After configuring the worker, inspect a draft in a separate terminal. Replace `1` with the actual job ID.

```bash
cd automation
dart worker.dart list
dart worker.dart show 1
```

Only `dart worker.dart publish 1` requests publication. It displays the destination and payload, requires the exact confirmation phrase and checks that the issue or PR revision is still current. The worker can post a comment or a review with a single-line suggestion. It never approves or merges a PR.

Reviews cover at most the first 30 files and 18,000 patch characters. A draft can miss important changes. If a job remains in `sending`, check the remote result before attempting recovery.

## Desktop and IntelliJ IDEA

For the Flutter client, use a configured macOS or Linux desktop toolchain. The development build uses Flutter 3.50.4.

```bash
cd desktop
flutter pub get
flutter test
flutter run -d macos
```

Use `flutter run -d linux` on Linux. For a macOS release build, use `flutter build macos`. The macOS sandbox has a separate session directory. Select folders with the native picker. The Mac app disables external tools such as `pdftotext` and `dart analyze`.

On the start screen, choose a model, optionally name a session and select a folder. You can also paste [a profile](examples/review.json) or supply its file path and select **Profil laden**. Check the effective tool list before opening chat. Choose **Sitzungen durchsuchen** to filter saved conversations and preview the last 16 messages locally. **Auswählen** fills the session field. **Chat öffnen** opens it. Read-only profiles hide the picker.

The **GitHub** button opens the repository picker. Selecting an issue or PR prepares an editable draft. You decide when to send it.

For IntelliJ IDEA, install the standalone CLI first. Follow the [plugin instructions](intellij/README.md) to build and install the ZIP. Select text, choose **Ask dai…**, review the prompt and submit it. The plugin passes the selection through standard input without granting directory access.

## Architecture and UML

### Core classes

The CLI and desktop client share the [Agent](desktop/lib/core.dart). A caller supplies the model, optional file root, write flag and confirmation callback. The same callback can read a terminal response or display a Flutter dialog.

```mermaid
classDiagram
    class Agent {
        +String model
        +String provider
        +bool writable
        +run(task)
        +ask(messages)
        +execute(name, args)
    }
    class Session {
        +String name
        +load()
        +save(entries)
    }
    class Store {
        +String home
        +use(work)
        +search(query)
    }
    class Jobs {
        +add(name, minutes, prompt, model)
        +tick()
    }
    class Mcp {
        +init()
        +send(method, params)
        +close()
    }
    Store <|-- Session
    Store <|-- Jobs
    Agent --> "0..1" Session : saves turns
    Agent --> "0..1" Mcp : calls tools
    Jobs ..> Agent : creates per run
```

### A tool-assisted turn

```mermaid
sequenceDiagram
    actor User
    participant Agent
    participant Model
    participant Tools
    User->>Agent: Summarize notes and save a draft
    loop Up to ten model rounds
        Agent->>Model: Messages and enabled tool definitions
        Model-->>Agent: Tool requests or final answer
        alt Tool requested
            Agent->>Tools: Check tool and arguments
            opt Write requires confirmation
                Tools->>User: Show destination and full content
                User-->>Tools: Allow or decline
            end
            Tools-->>Agent: Result, refusal or error
        else Final answer
            Agent-->>User: Return answer and end turn
        end
    end
```

The model can request up to five calls in one response. The agent processes them sequentially. In team mode, planning and critique use separate model calls without tools. The critique comes from the same model and can share its mistakes.

## Dart examples

Save either example as `try_dai.dart` at the repository root. Run `dart pub get` followed by `dart try_dai.dart`. These examples use the repository source directly.

### Make a tool call without a model

```dart
import 'agent.dart' show Agent;

Future<void> main() async {
  final agent = Agent(null, 'qwen3:4b', false);
  final time = await agent.execute('local_time', {});
  print(DateTime.parse(time).year);
}
```

### Test the agent loop with a fake model

The first response requests a tool. On the second call the fake model reads the result and returns a final answer. This is a useful pattern when testing your own tool integrations.

```dart
import 'agent.dart' show Agent, Json;

Future<Json> fakeModel(List<Json> messages) async {
  if (messages.last['role'] == 'tool') {
    return {
      'role': 'assistant',
      'content': 'Clock result: ${messages.last['content']}',
    };
  }
  return {
    'role': 'assistant',
    'content': '',
    'tool_calls': [
      {
        'function': {
          'name': 'local_time',
          'arguments': <String, dynamic>{},
        },
      },
    ],
  };
}

Future<void> main() async {
  final agent = Agent(null, 'offline-test', false);
  print(await agent.run('Read the clock.', backend: fakeModel));
}
```

For a real local request, remove `backend: fakeModel` and use an installed model name such as `qwen3:4b`. See [integration.dart](integration.dart) for a loopback HTTP test and a working MCP subprocess.

## Data and privacy

| Data | Location or recipient | How to manage it |
|---|---|---|
| Named chats | `$HOME/.dai/dai.sqlite` | Use `/reset` in the active session. Imported version 2 JSON files remain separate. |
| Scheduled jobs | Same SQLite database | `dai jobs remove NAME` removes the job and its last result. |
| Review drafts | `$HOME/.dai/review.sqlite` on the worker host | Use the worker's `purge` command for eligible records. |
| GitHub App user token | Process memory | Close the client and revoke authorization on GitHub if needed. |
| Model input | Selected model endpoint | Check your provider, session history, retrieved text and tool output before sharing. |

The SQLite files are **unencrypted**. Prefer a dedicated operating-system account and encrypted storage for sensitive work. See the [data inventory and deletion checklist](docs/privacy-review.md) before running a pilot.

## Testing and packaging

The standalone CLI scripts in [test/](test/) use the repository root as
their working directory. Run them with `dart test/<filename>.dart`.
The full verification script supplies a compiled CLI to the collection
workflow test. Tests for individual tools and Flutter packages stay with
their respective projects.

```bash
# Run the CLI checks from the repository root. Standalone scripts live in test/
dart pub get
dart analyze ./*.dart test/*.dart
dart check.dart
dart integration.dart
dart test/test_v3.dart
dart test/test_github_app.dart
dart test/test_flutter_ai.dart
```

| Command | What it covers |
|---|---|
| `sh tool/verify.sh --sdk-only` | Offline checks on macOS or Linux with a Dart SDK and system SQLite. Runs six overlap and word tests, profile validation, incremental indexing, process and HTTP fixtures, SQLite checks and the compiled SDK indexer. Skips Pub, Flutter, Docker and live models. |
| `sh tool/verify.sh --sdk-only --repository` | Also requires a Git checkout. Reuses the compiled indexer for a loopback test of retries and cache reuse, then compares standard and adaptive retrieval offline on the committed development and holdout corpus. Keep HEAD unchanged during the run. |
| `dart test/test_profiles.dart --sdk-only` | Check profile defaults, schema, file type, UTF-8 and the 16 KiB limit. Omit the flag to also exercise CLI previews after resolving dependencies. |
| `sh tool/verify.sh` | CLI tests, available worker checks, Flutter analysis and widget tests, Marketplace fixtures and image checks |
| `sh tool/test_gh.sh` | Local extension install, argument handling, update and removal in an isolated home |
| `dart test/test_flutter_ai.dart mcp-server` | Optional live Dart MCP server discovery and analysis of a temporary project |
| `sh tool/test_upgrade.sh /path/to/previous` | Install a trusted 4.7, 5.0, 6.0, 7.0, 12.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0 or 130.0 checkout in an isolated home, update the extension against a database copy and verify recovery |
| `sh tool/test_compose.sh` | Validate host, model and runner configurations without starting services |
| `sh tool/test_staged_runtime.sh` | Check the staged Linux libraries and run a native SQLite probe without Docker or Pub. See [Debian prerequisites](docs/docker.md#check-the-runtime-libraries-without-docker). |
| `sh tool/test_release_host.sh arm64 live` | Test a loaded image on a native Docker host, including migration, shutdown and chat. See the [7.0 release checks](docs/v7.md) for prerequisites. |
| `sh tool/package_desktop.sh` | Build and checksum a Linux x64 or Apple Silicon desktop archive after dependency setup |
| `sh tool/package.sh` | Native CLI build, version comparison and SHA-256 verification |

Follow the [release checklist](docs/v5.md) before distribution. The [manual private build workflow](.github/workflows/private-build.yml) targets Linux and macOS. Packages go under `build/private/`. The workflow does not publish releases or change repository visibility. Mock tests do not establish that a live provider, a real GitHub installation or a native IDE integration is working.

## Troubleshooting

| Symptom | First check |
|---|---|
| `dai` is missing after installation | Run `"$HOME/.local/bin/dai" --version`. If it works, fix your shell's `PATH`. |
| `gh dai` is unknown | Check `gh extension list`. Use [the local installation procedure](docs/v4.md) from this checkout. |
| The demo works but chat fails | Check `ollama list`, start Ollama and verify the selected model is available. |
| An approval keeps failing | Use `j` at a German yes/no prompt. Avoid `--stdin` when interactive confirmation is required. |
| SQLite cannot load | On Linux, check that `libsqlite3.so.0` is installed. On macOS, check the app's sandbox storage location. |
| No projects appear | Check the app client ID, installation scope, user access and whether the installation is suspended. |
| A skill is missing | Run `dai flutter skills .` in the project root and check `.agents/skills/NAME/SKILL.md`. |
| A review cannot be posted | Check the current revision, queue state, allowlist and write permission for the specific resource. |

## Repository guide

| Path | Responsibility |
|---|---|
| [agent.dart](agent.dart) · [jobs.dart](jobs.dart) | CLI argument handling, chat and scheduling |
| [desktop/lib](desktop/lib) | Shared agent, provider adapters, storage, tools and Flutter UI |
| [flutter_ai.dart](flutter_ai.dart) · [examples](examples) | Dart MCP startup, skill discovery and sample plugins |
| [github_app.dart](github_app.dart) · [GitHub client](desktop/lib/github_client.dart) | App commands, device authorization and repository selection |
| [automation](automation) | Signed webhook receiver, review queue and publication controls |
| [intellij](intellij) | Java source and plugin build guide |
| [site](site) | Static product preview. Open `site/index.html` locally. |
| [marketplace](marketplace) | Private listing draft, assets, event inbox and release checks |
| [tool](tool) · [docs](docs) | Setup scripts, verification, release planning and operator guides |

## Model evaluation and SQLite history

Start in the source checkout. The following checks use fixed answers, a local
HTTP server and temporary Git repositories. They need the Dart SDK and Git.
They do not require Pub downloads, a running model or GitHub credentials.

```sh
dart eval_check.dart
dart eval_transport_check.dart --sdk-only
dart tool/test_delivery_gate.dart
dart tool/test_worker_runtime.dart
dart tool/test_feature_runtime.dart
# Or run all SDK checks, including retries and retrieval
sh tool/verify.sh --sdk-only
```

With the host packages installed, run `dart eval_transport_check.dart` to test
dispatch through `agent.dart`. The standalone `dart eval_command.dart` and
`dai eval` entry points share the same commands and tool-free Ollama transport.

### Record a baseline and independent answers

Replace the three example tags with installed models. Keep the directory
private and outside the checkout. The recordings contain raw prompts,
references and answers. Use a fresh directory for each experiment. Shell
redirection truncates an existing destination before the command starts.

```sh
ollama list
umask 077
export DAI_EVAL_DIR="$(mktemp -d)"
export DAI_OLLAMA_URL=http://127.0.0.1:11434
export OLLAMA_MODEL=your-builder
export DAI_BUILDER_MODEL="$OLLAMA_MODEL"
export DAI_JUDGE_MODEL=your-judge
export DAI_MAX_CALLS=128
runs="$DAI_EVAL_DIR"
echo "$runs"
suite=packages/dart_evals/example/cases.json
held=packages/dart_evals/example/review-cases.json
OLLAMA_MODEL=your-baseline dart eval_command.dart run "$suite" --record > "$runs/baseline.json"
dart eval_command.dart run "$held" --record > "$runs/held.json"
dart eval_command.dart blind "$runs/held.json" > "$runs/human.json"
```

The [baseline suite](packages/dart_evals/example/cases.json) and the separate
[assertion review suite](packages/dart_evals/example/review-cases.json) each
make 30 generation requests by default. The latter is a teaching example.
Use representative patch reviews and real, sanitized failure cases before
trusting a judge with your code.

### Calibrate the judge

Open `human.json` in a trusted editor. Replace every `"human": null` with
`true` for an acceptable response or `false` for a defective response. For
example, if the proposed assertion fails and the model correctly says
`FAIL`, the human verdict is **true**. Keep the question, reference and output
unchanged. Judge agreement measures the quality of the evaluator. It does
not measure how often the builder solves the task.

```mermaid
flowchart TD
  R[Held-out answers] --> B[Blind worksheet]
  B --> H[Human decisions]
  H --> V{All rows match?}
  R --> V
  V -->|No| Fix[Correct the worksheet]
  V -->|Yes| J[Independent judge]
  J --> C[Compare decisions]
  C --> P{Coverage and agreement pass?}
  P -->|No| Stop[Inspect disagreements]
  P -->|Yes| Ready[Ready for live checks]
```

```sh
OLLAMA_MODEL="$DAI_JUDGE_MODEL" dart eval_command.dart review \
  "$runs/held.json" "$runs/human.json" > "$runs/reviewed.json"
dart eval_command.dart calibrate "$runs/reviewed.json"
dart eval_command.dart preflight
```

`review` validates all human decisions before contacting the judge.
`calibrate` and `preflight` run offline. Require 30 distinct calibration IDs,
both acceptable and defective answers, and at least 80% agreement. If every
answer is correct, collect more challenging examples. Never change a valid
human decision to meet the threshold. Inspect recall for missed defects and
specificity for false alarms. Model tags alone cannot prove independence.

### Compare runs and investigate regressions

```sh
dart eval_command.dart run "$suite" --record > "$runs/current.json"
dart eval_command.dart compare "$runs/baseline.json" "$runs/current.json"
dart eval_command.dart benchmark "$runs/baseline.json" "$runs/current.json" 0.002 0.003
dart eval_command.dart replay "$runs/current.json" > "$runs/replayed.json"
OLLAMA_MODEL="$DAI_JUDGE_MODEL" dart eval_command.dart gate \
  "$runs/baseline.json" "$runs/current.json" "$runs/reviewed.json"
```

| Command | How to interpret the result |
|---|---|
| `compare` | Lists changes in pass rate by ID. Keep IDs and repeat counts fixed. |
| `benchmark` | Reports mean and p95 generation time. The two example prices are estimates per attempt in one currency. Judge costs are excluded. |
| `replay` | Regrades recorded answers offline. It cannot measure a new model. |
| `gate` | Rechecks the original recordings and calibration. Only eligible candidates reach the judge. Rejection returns a nonzero exit code. |
| `promote` | Adds approved failures to a new suite. Only task definitions are exported. |

For a deliberate prompt experiment, append `--allow-prompt-change` to
`benchmark` or `gate`. Rules and references must still match. For
[regression cases](docs/evals.md#add-reviewed-failures-to-a-regression-suite),
use a separate discovery recording. Mark only verified defective answers
with `"human": false` and `"promote": true` in its review. Keep calibration
cases separate. Inspect the exported prompts and rerun both models.

```sh
dart eval_command.dart promote "$suite" "$runs/discovery.json" \
  "$runs/discovery-review.json" > "$runs/expanded.json"
```

### Mandatory checks before a draft PR

```mermaid
flowchart TD
  A[Ready tasks and pinned Git base] --> B{Local preflight}
  B -->|Pass| C[Fresh builder answers]
  C --> D{Rules and judge pass?}
  D -->|Yes| E[Sandbox tests and worker review]
  E --> F{Final patch accepted?}
  F -->|Yes| G[Recheck base and queue]
  G --> H[Create tree, commit, branch and draft]
  H --> I[Await human approval]
  B -->|Fail| X[Stop before writing this issue]
  D -->|No| X
  F -->|No| X
```

Each non-idle publication runs the baseline again with the configured builder.
An old successful gate report cannot authorize a draft. The judge must differ
from the builder, tester and refiner. It receives the issue, original files,
changes and test evidence. Lockfile contents stay out of these requests.
A veto leaves the current queue item unchanged. Earlier drafts remain intact.

**Budget example** — 30 trials require 30 builder calls and up to 30 judge
calls. With the default limit of 64, only four remain for workers, retries
and the final patch. A successful preflight only checks the minimum evaluation
budget. The example limit of 128 leaves 68 calls after the suite.

Run these from the dai checkout with Docker running. The last two commands
use the installed worker image. The final one sends data to the configured
models. All GitHub operations in this test are simulated.

```sh
docker image inspect dart:3.14.4-sdk
dart tool/test_worker_runtime.dart --docker
(unset DAI_MEMORY_DIR && dart tool/test_worker_runtime.dart --docker --live --gate)
```

For real delivery, first [prepare a trusted queue and configuration](docs/autonomous.md).
Run from the target Git root with the compiled CLI, authenticated GitHub CLI
and absolute paths to those private files. The last command **writes to GitHub**.

```sh
dai delivery ready "$state"
dai delivery auto "$state" "$config"
# Only after inspecting the preview and authorizing publication
dai delivery auto "$state" "$config" --publish
```

| Symptom | Next check |
|---|---|
| Pub TLS failure or missing SQLite package | Run SDK-only checks. Restore trusted network and certificate settings before retrying `dart pub get` for the full CLI. |
| Missing Docker CLI or image | Start the local daemon and install the pinned image with `docker pull dart:3.14.4-sdk`. |
| Ollama unreachable | Check `DAI_OLLAMA_URL`, start Ollama and verify model tags with `ollama list`. |
| `insufficientCoverage` or `lowAgreement` | Inspect independent labels and disagreements, then re-evaluate on separate examples. |
| Budget exhausted | Check trials, repeats and retries. Adjust `DAI_MAX_CALLS` up to 256 or reduce the batch. |

### SQLite history

Open the Flutter dashboard in a separate terminal. Setup downloads the pinned SQLite WebAssembly module and checks its SHA-256 digest. It requires curl. The dashboard reads pasted reports locally and needs no model credentials.

```sh
cd eval_dashboard
flutter pub get
dart tool/setup_sqlite.dart
flutter run -d chrome --web-port 7357
```

Choose **Import** after pasting a report. Select a dated row to inspect case scores and use **Failures only** to narrow the list. A regression means that an ID passed less often than in the previous comparable run. Comparing different questions with reused IDs produces misleading results.

SQLite stores summaries via IndexedDB. Use HTTPS or localhost, a stable port and the same browser profile. For a persistent everyday browser profile, use the web-server command in the [dashboard guide](eval_dashboard/README.md). Clearing site data removes history. Keep trusted source reports for recovery.

### Evaluation architecture

```mermaid
flowchart TD
  Suite[Case file] --> CLI[dai eval run]
  CLI --> Model[Ollama chat]
  Model --> Grade[Checks and spans]
  Grade --> Report[JSON report]
  Report --> UI[Flutter dashboard]
  UI --> DB[SQLite in IndexedDB]
  Report --> Compare[Compare versions]
  Report --> Replay[Recorded answers only]
  Report --> Judge[Blind review and calibration]
```

Use [the walkthrough](docs/evals.md) for recording, offline replay and reviewer calibration. Replays use the stored answer and run the grader again. A new model evaluation requires a fresh run.


## Resumable delivery and adaptive code search

Use this workflow for a change that spans several Dart files. The example asks for a regression test and an implementation for an expired session. It assumes a trusted Git checkout with a committed `check.dart` that runs without fetching packages. Adapt the issue, command and expected failure marker to the target project. Start in the **dart-agent checkout** with the updated CLI installed using [Quick start](#quick-start). Run delivery from the **target checkout**.

| Goal | Entry point | Default |
|---|---|---|
| Inspect local prerequisites | `dai doctor --delivery --json` | Read-only checks on request |
| Resume an interrupted preview | `--checkpoint DIR`, then `--resume DIR` | No response files |
| Control worker and sandbox costs | `DAI_MAX_CALLS`, `DAI_RETRIES` and Docker limits | 64 calls per run |
| Split at Dart declarations | Native SDK or package indexer | File excerpts without a native indexer |
| Search files and symbols with multiple clauses | `"rag": true, "adaptive": true` | Standard retrieval |
| Critique results and correct queries | Adaptive retrieval | Up to two follow-ups |
| Reuse project experience | `DAI_MEMORY_DIR` and `dai memory` | Disabled |
| Measure quality changes | `dart tool/compare_retrieval.dart` | Offline |

### 1. Diagnose the delivery environment

```bash
export OLLAMA_MODEL=qwen3:4b
export DAI_RETRIEVAL_MODEL=qwen3:4b
export DAI_DOCKER_IMAGE=dart:stable
dai doctor --delivery --json
```

The report contains `ready`, individual `checks` and effective `limits`. Exit code 1 means at least one prerequisite failed or the configuration is invalid. The original `dai doctor --json` still checks the selected chat model.

| Check | What to do if it fails |
|---|---|
| Git or Dart | Run from a checkout with a commit and put the Dart SDK on PATH. |
| Docker or Compose | Start the local daemon and check `docker compose version`. Compose is used by the local benchmark launcher. |
| Image | Inspect the trusted local image using `docker image inspect dart:stable`. Match the image in the task configuration. |
| Ollama, chat, retrieval or embeddings | Check the trusted origin and `ollama list`. The doctor reads the model inventory and sends no source files. |
| Indexer or cache | Check the absolute binary and cache paths. The indexer check verifies execute permission without launching the binary. The cache check validates the path format. |
| Reranker | If `DAI_RERANK_URL` is set, the doctor sends a GET request to `/health` on that origin. Check for HTTP 200 within five seconds. Redirects are rejected. No query or source is sent. |

The doctor does not pull images, install models, execute tests or prove that inference works. For an inference probe with synthetic data use `dart tool/check_rag_services.dart pipeline` after configuring the model endpoints.

### 2. Create and resume a preview

Create local files outside version control. The checkpoint directory must already exist, be empty for the first run and be private to the current account.

```bash
umask 077
work="$(mktemp -d "$HOME/dai-preview.XXXXXXXX")"
mkdir -m 700 "$work/checkpoint"
printf 'Save this path for resume: %s\n' "$work"
```

Save this queue as `$work/state.json`.

```json
{
  "schema": 1,
  "issues": [{
    "id": "session-refresh",
    "title": "Refresh an expired session and preserve the account ID",
    "acceptance": "Issue a new token once and keep the original account ID.",
    "priority": 1,
    "needs": []
  }],
  "events": []
}
```

Save the following trusted configuration as `$work/config.json`. Replace `example/project` and the base branch. The ID in `tasks` must match the issue ID. Use a command that the selected image can run offline. The test should emit the exact `redMarker` when it detects the original bug.

```json
{
  "repository": "example/project",
  "base": "main",
  "image": "dart:stable",
  "tasks": {
    "session-refresh": {
      "discover": true,
      "rag": true,
      "adaptive": true,
      "command": ["dart", "check.dart"],
      "redMarker": "expected one token refresh"
    }
  }
}
```

From the root of the target checkout, use the same shell or restore the saved `work` path. The delivery engine reads the Git commit at HEAD. Uncommitted edits are excluded.

```bash
dai delivery ready "$work/state.json"
dai delivery auto "$work/state.json" "$work/config.json" \
  --checkpoint "$work/checkpoint" > "$work/preview.json"
```

After an interruption, fix the unavailable service and resume with the same inputs.

```bash
dai delivery auto "$work/state.json" "$work/config.json" \
  --resume "$work/checkpoint" > "$work/resumed.json"
```

```mermaid
flowchart TD
    A[Read queue and pin Git HEAD] --> B{Resume requested?}
    B -->|Yes| C{Manifest matches?}
    C -->|No| D[Stop and start a fresh run]
    C -->|Yes| E[Reuse identical worker requests]
    B -->|No| F[Request new responses]
    E --> G[Run fresh sandbox checks]
    F --> G
    G --> H[Run reviews again]
    H --> I[Write preview to stdout]
```

The journal stores the queue, configuration, selected model settings, worker inputs and responses in plaintext. It can contain private code. Keep it on trusted storage. Each completed response is written through a temporary file. The lookup compares role and serialized input. A changed commit, state, task configuration or recorded model setting invalidates the run. Use a fresh directory after changing endpoints, model weights or the agent version.

Resume replays matching responses and rebuilds the sandbox. Review and integration calls run again. A hard process kill can leave a sibling `state.json.lock` file. Verify that no delivery process owns the queue before removing a stale lock. Use a separate fresh `--publish` run only when authorized to create draft PRs. Checkpoints cannot be combined with publication. Preview leaves the checkout and queue unchanged.

### 3. Bound model retries and Docker resources

```bash
export DAI_MAX_CALLS=48
export DAI_RETRIES=2
export DAI_CPUS=2
export DAI_MEMORY_MIB=1536
export DAI_DOCKER_SECONDS=240
```

| Variable | Default | Accepted values | Scope |
|---|---:|---:|---|
| `DAI_MAX_CALLS` | 64 | 1–256 | Worker attempts across all ready issues in one invocation |
| `DAI_RETRIES` | 2 | 0–4 | Extra attempts per transient worker failure |
| `DAI_CPUS` | 2 | 1–8 | CPUs per sandbox |
| `DAI_MEMORY_MIB` | 1024 | 256–8192 | Memory per sandbox in MiB |
| `DAI_DOCKER_SECONDS` | 180 | 10–900 | Timeout per delivery Docker command |

Socket failures, timeouts and HTTP 429, 502, 503 and 504 trigger exponential delays starting at 250 ms. A retry consumes another worker call. Replayed responses consume none. The counter resets on a new invocation. Embeddings, reranking and GitHub requests are outside this worker budget. Invalid model output, failed tests and rejected reviews are handled by their existing validation paths. The retry policy never repeats a GitHub write.

### 4. Index Dart declarations

Run the following from the dart-agent checkout. It requires the Dart SDK and system SQLite on macOS or Linux. Configure a trusted Ollama service with the embedding model installed.

```bash
mkdir -p "$HOME/.local/bin" "$HOME/.cache/dai-index"
chmod 700 "$HOME/.cache/dai-index"
export DAI_RAG_INDEXER="$HOME/.local/bin/dai-rag-index"
export DAI_RAG_CACHE="$HOME/.cache/dai-index"
export DAI_OLLAMA_URL=http://127.0.0.1:11434
export DAI_EMBED_MODEL=embeddinggemma
dart tool/build_sdk_index.dart "$DAI_RAG_INDEXER"
```

The SDK helper requests outlines from the Dart analysis server. The package helper walks analyzer declarations. Both return names and source offsets for up to 512 symbols per file. After at least 96 bytes of source in a chunk, a new declaration starts another chunk. Long declarations can split at Unicode boundaries. Each embedding input includes the path and fits 1,536 UTF-8 bytes. The source window remains the first 4,000 Unicode code points. A normalized, length-weighted mean supplies one vector per file. Version 3 cache scopes rebuild embeddings once.

The host searches files, then scores their declarations by symbol and body matches. A selected excerpt carries its original line number and symbol name. Files without outlines retain line-based excerpts. The [indexer guide](docs/discovery.md) explains the alternative package build and endpoint data exposure.

### 5. Decompose a task and search by hierarchy

```mermaid
flowchart TD
    A[Title and acceptance criteria] --> B[Full issue and up to three clauses]
    B --> C[Lexical and vector ranking]
    C --> D[Expand dependency graph]
    D --> E[Select files and matching declarations]
    E --> F[Optional cross-encoder]
    F --> G[Assess up to eight excerpts]
    G -->|Enough evidence| H[Plan eligible file changes]
    G -->|Gap and budget left| I[Exclude rejected hits and refine query]
    I --> C
```

Set `discover`, `rag` and `adaptive` to true as in the task above. The splitter recognizes selected English and German conjunctions, semicolons and line breaks. It keeps the complete query. The first candidate pool preserves its leading three files before adding matches from individual clauses. The optional reranker sees up to 24 candidates. A correction can change the ranking. The file inventory and edit permissions still constrain the plan.

### 6. Review evidence and correct retrieval

The retrieval worker receives the current snippets, missing terms and paths eligible for rejection. Its outer response contains a string field named `content`. For example, the worker can reject an unrelated candidate and request a more specific symbol.

```json
{"content":"{\"reject\":[\"lib/metrics.dart\"],\"query\":\"renewSession\"}"}
```

Only paths in the current evidence are valid rejections. An unknown path invalidates the critique and preserves the evidence. A plain query is supported for older workers. An empty query with relevant evidence ends the search. If there are no hits or the worker rejected paths without providing a fresh query, the agent tries an unused term, favoring rarer indexed words. At most two corrections follow the initial search. Self-assessment is a retrieval heuristic. Tests and independent review remain necessary.

### 7. Remember useful files across runs

```bash
export DAI_MEMORY_DIR="$HOME/.local/share/dai-memory"
mkdir -p "$DAI_MEMORY_DIR"
chmod 700 "$DAI_MEMORY_DIR"
dai memory list example/project
dai memory search example/project "token rotation"
dai memory forget example/project session-refresh
```

Only enable memory in a trusted, private directory. Successful previews and published tasks record the issue ID, up to 24 keywords, up to 16 changed Dart paths, base SHA, attempt count and timestamp. Preview success does not imply a merge or human approval. Keywords and paths can reveal sensitive information. The memory files omit source text and raw model responses.

Each repository has its own JSON file. A newer result replaces the same issue ID. Up to 100 records are kept. Entries aged 90 days or more are ignored and pruned on the next write. Discovery considers the three closest keyword matches and promotes up to six paths that are still eligible. Remembered paths never grant write access. Unset `DAI_MEMORY_DIR` to stop reading and writing memory. Existing files remain on disk.

### 8. Compare retrieval strategies

From the dart-agent checkout, first run the paired offline benchmark. The live variants send repository content to the configured endpoints. Use trusted services and set `DAI_RERANK_URL` only for a running cross-encoder.

```bash
dart tool/compare_retrieval.dart > "$HOME/dai-offline.json"

# Optional live runs with the indexer and model settings from section 4
export DAI_RERANK_URL=http://127.0.0.1:8080
dart tool/compare_retrieval.dart --live-sdk > "$HOME/dai-live.json"

# The delivery worker also needs the root Pub dependencies
dart pub get
dart tool/compare_retrieval.dart --live-worker > "$HOME/dai-worker.json"
```

The evaluator runs both strategies on 10 development tasks and 5 separate holdout tasks over 16 pinned files. It checks the commit, ordered tasks, mode, corpus size and model names before comparing. The labels stay outside the model input. Each report includes per-suite changes and `adaptiveMinusStandard` deltas.

| Metric | Interpretation |
|---|---|
| Recall@3 | Fraction of expected files found in the first three results, averaged over tasks |
| MRR@3 | Reciprocal rank of the first correct result, or zero on a miss |
| nDCG@3 | Rank-discounted relevance relative to the ideal ordering, including multi-file tasks |
| p95Ms | Nearest-rank 95th percentile of task retrieval time, excluding initial indexing |
| empty, corrections, rejected | Counts of empty results, extra queries and rejected paths |

Both strategies must reach recall of 0.80 and MRR of 0.60 on each suite. An adaptive loss greater than five percentage points in either measure also fails the comparison. A failed gate returns exit code 1. Check the task-level changes before interpreting aggregate scores. Timing is descriptive because sequential runs share machine load and caches. Offline evaluation uses no model critiques or live embeddings. Use the fixture and live runs to check those paths separately.

```bash
dart tool/test_delivery_support.dart
dart tool/test_discovery_runtime.dart
dart tool/test_outline.dart
dart tool/test_project_memory.dart
dart tool/verify_rag.dart --sdk
```

The standalone verifier returns 2 if only optional checks were skipped. Run `dart tool/verify_rag.dart --sdk --docker --live` for a configured integration environment. The [full verification guide](docs/discovery.md) explains package-backed runs, temporary Docker services and the separate comparison of indexer implementations.

#### One local run on Apple silicon

The optional `--require-apple-silicon` flag checks the macOS Dart process, the Docker daemon and the cached Dart image before starting services. It requests ARM64 service images and checks the Linux Dart ABI inside each sandbox run. A host Ollama process is outside these architecture checks. Omit the flag for other platforms.

To check the compiled CLI and compare standard and adaptive search with both indexers, start Docker Desktop and your local Ollama service. Install the two models once, ensure both Pub packages can resolve and run from a trusted dart-agent checkout.

```bash
ollama pull embeddinggemma
ollama pull qwen3:4b
dart tool/local_rag.dart --start --require-apple-silicon --host-ollama --with-packages --compare \
  > "$HOME/dai-live-comparison.json"
```

This sends selected source excerpts to the local services. It starts a temporary reranker and uses the existing Ollama process. The package profile also compiles `agent.dart` and runs the binary with a temporary home. Verify `abi` is `macos_arm64` in each profile, then check `compile CLI` and `compiled CLI commands` in the package results. The `comparison development` and `comparison holdout` rows show adaptive minus standard within each profile. The separate `packageMinusSdk` section compares the standard runs across indexers. A successful comparison requires both absolute and relative quality checks to pass. See [local verification](docs/discovery.md#compare-both-search-strategies-on-the-same-live-services) for alternatives.

## Deutsch

Diese Vorschau enthält nur den Quellcode. Das Linux-x64-Archiv und das Web-Dashboard wurden lokal gebaut und geprüft. Der vollständige Docker-Build mit Container-Tests sowie der native macOS-Build einschließlich Signaturprüfung und Notarisierung stehen noch aus. Siehe [Release-Prüfung](docs/release-verification.md).

### Aufgaben fortsetzen und Code gezielt durchsuchen

Die [ausführliche Anleitung mit Beispielen und Diagrammen](#resumable-delivery-and-adaptive-code-search) beschreibt alle acht Erweiterungen. Du kannst eine Aufgabe zuerst lokal vorbereiten und die Dateiauswahl vor dem Veröffentlichen prüfen.

1. **Systemdiagnose.** Führe `dai doctor --delivery --json` im Zielprojekt aus. Prüfe bei fehlender Bereitschaft die einzelnen Einträge für Git, Dart, Docker, das lokale Image und die Ollama-Modelle.
2. **Wiederaufnahme.** Starte eine Vorschau mit `--checkpoint DIR`. Das Verzeichnis muss leer und privat sein. Mit `--resume DIR` verwendet der Agent passende Antworten erneut. Tests und Reviews laufen noch einmal. Die Dateien können Quellcode enthalten.
3. **Ressourcen.** Begrenze Modellaufrufe und Wiederholungen mit `DAI_MAX_CALLS` und `DAI_RETRIES`. Für jeden Testcontainer gelten zusätzlich die CPU-, Speicher- und Zeitlimits.
4. **Dart-Symbole.** Der native Indexer liefert Deklarationsgrenzen für Klassen und Methoden. Die Suche kann dadurch einen gezielten Ausschnitt mit Symbol und ursprünglicher Zeilennummer zurückgeben.
5. **Mehrteilige Aufgaben.** Aktiviere im Task `discover`, `rag` und `adaptive`. Die Suche berücksichtigt die Gesamtfrage und bis zu drei Teilfragen.
6. **Korrektursuche.** Der Agent bewertet die Fundstellen, kann unpassende Pfade verwerfen und bis zu zweimal nachfragen. Die Berechtigungen für Dateiänderungen bleiben unverändert.
7. **Projektgedächtnis.** Aktiviere es mit einem privaten `DAI_MEMORY_DIR`. Auch erfolgreiche Vorschauen können Stichwörter und Pfade hinterlegen. Prüfe die Einträge mit `dai memory list example/project` und lösche sie gezielt mit `dai memory forget example/project session-refresh`.
8. **Qualitätsvergleich.** Starte `dart tool/compare_retrieval.dart` im dart-agent-Checkout. Vergleiche Recall, Rangfolge und Laufzeit getrennt für Entwicklung und Holdout. Ein positiver Zeitunterschied bedeutet, dass die adaptive Suche länger gebraucht hat.

Ein erfolgreicher Offline-Vergleich belegt die Qualität auf den enthaltenen Aufgaben. Aussagen zur Modellqualität erfordern einen separaten Live-Lauf.

### Was dai kann

Mit dai kannst du ein lokales Sprachmodell im Terminal nutzen, Projektunterlagen durchsuchen, Änderungen prüfen und die Qualität von Modellantworten vergleichen. Der Desktop-Client und das Web-Dashboard haben unterschiedliche Aufgaben. Der Desktop-Client dient der Arbeit mit dem Agenten. Im Dashboard vergleichst du gespeicherte Ergebnisse.

| Ziel | Einstieg |
|---|---|
| Erste lokale Anfrage | [Schnellstart](#schnellstart) |
| Berechtigungen verstehen | [Dateien und Werkzeuge](#files-permissions-and-external-tools) |
| Wissenssuche ausprobieren | [Alltagsbeispiele](#everyday-workflows) |
| Projekt in IntelliJ öffnen | [Desktop und IntelliJ](#desktop-and-intellij-idea) |
| Modelle systematisch vergleichen | [dart_evals](packages/dart_evals/README.md#deutsch) |
| Ergebnisse nach einem Neustart öffnen | [SQLite und Dashboard](eval_dashboard/README.md) |
| Docker verwenden | [Containerbetrieb](docs/docker.md) |

### Schnellstart

Für die Kommandozeile brauchst du Dart ab 3.13 und für den lokalen Chat einen laufenden Ollama-Dienst. Für die Beispiele wurde Dart 3.14.4 verwendet. Starte im Projektverzeichnis.

```sh
dart pub get
dart agent.dart --version
dart agent.dart --help
ollama pull qwen3:4b
dart agent.dart doctor --json
dart agent.dart "Erkläre einen Flutter Widget-Test in zwei Sätzen."
```

Der Modell-Download benötigt Speicherplatz. Für einen ersten Test ohne Modell reichen die beiden Befehle mit --version und --help. Wenn du das Programm dauerhaft installieren möchtest, verwende den [Installationsabschnitt](#quick-start).

### Erste Auswertung

Ein normaler Test prüft hier zum Beispiel, ob ein JSON-Feld tatsächlich einen booleschen Wert enthält. Eine Evaluation misst zusätzlich, wie oft das Modell diese Anforderung bei einer Reihe von Aufgaben erfüllt. Prüfe zuerst die lokale Testumgebung.

```sh
dart eval_check.dart
dart eval_transport_check.dart --sdk-only
dart eval_command.dart --help
```

Der zweite Test startet einen temporären HTTP-Server und kontrolliert, dass sich Anfragen keinen Chatverlauf teilen und keine Werkzeuge erhalten. Beide Tests verwenden vorgegebene Antworten.

Anschließend kannst du zwei installierte Modelle mit identischen Aufgaben vergleichen. Ersetze den zweiten Modellnamen durch einen Eintrag aus der Ausgabe von ollama list. Bei 30 Aufgaben und zwei Wiederholungen entstehen 60 Anfragen pro Modell.

```sh
ollama list
umask 077
reports=$(mktemp -d)
echo "$reports"
cases=packages/dart_evals/example/cases.json
dart eval_command.dart run "$cases" --repeat 2 > "$reports/a.json"
OLLAMA_MODEL=zweites-modell dart eval_command.dart run "$cases" --repeat 2 > "$reports/b.json"
dart eval_command.dart compare "$reports/a.json" "$reports/b.json"
```

Das Ergebnis nennt die IDs mit gesunkener oder gestiegener Erfolgsquote. Prüfe bei einer Verschlechterung zuerst die Fehlerzahl und danach die einzelnen Antworten. Eine nicht erreichbare Modellinstanz kann einen ganzen Durchlauf verfälschen.

### Unabhängige Bewertung und Freigabe

Mit dem Dart-SDK und Git kannst du die Evaluation und den Veröffentlichungsablauf lokal prüfen. Die folgenden Tests verwenden feste Antworten und simulieren GitHub. Eine erfolgreiche Simulation sagt noch nichts über die Qualität deines eigenen Modells aus.

```sh
dart eval_transport_check.dart --sdk-only
dart tool/test_delivery_gate.dart
dart tool/test_worker_runtime.dart
dart tool/test_feature_runtime.dart
```

Für den echten Vergleich brauchst du Ollama und installierte Modelle. Führe die Befehle im Quellverzeichnis von dai im selben Terminal aus. Ersetze die Modellnamen durch Einträge aus `ollama list`. Wähle für den Judge ein anderes Modell als für die Erstellung von Tests, Implementierung und Überarbeitung.

```sh
umask 077
export DAI_EVAL_DIR="$(mktemp -d)"
export OLLAMA_MODEL=dein-builder
export DAI_BUILDER_MODEL="$OLLAMA_MODEL"
export DAI_JUDGE_MODEL=dein-judge
export DAI_MAX_CALLS=128
echo "$DAI_EVAL_DIR"
daten=packages/dart_evals/example
dart eval_command.dart run "$daten/cases.json" --record > "$DAI_EVAL_DIR/baseline.json"
dart eval_command.dart run "$daten/review-cases.json" --record > "$DAI_EVAL_DIR/held.json"
dart eval_command.dart blind "$DAI_EVAL_DIR/held.json" > "$DAI_EVAL_DIR/human.json"
```

Öffne jetzt `human.json`. Ersetze jedes `"human": null` durch `"human": true` für eine korrekte Antwort oder `"human": false` für eine fehlerhafte. So bewertest du beispielsweise eine vorgeschlagene Dart-Prüfung.

```dart
assert([4].take(2).length == 2);
```

Die Liste enthält nur ein Element. Die Prüfung schlägt bei aktivierten Assertions fehl. Antwortet das Modell mit `FAIL`, ist seine Antwort korrekt und du trägst `true` ein. Bewerte alle Antworten vor dem nächsten Schritt. Die Referenzen im Beispiel sind überprüfbare Sollwerte. Sie ersetzen keine menschliche Bewertung.

```sh
auswertung="$DAI_EVAL_DIR"
OLLAMA_MODEL="$DAI_JUDGE_MODEL" dart eval_command.dart review \
  "$auswertung/held.json" "$auswertung/human.json" > "$auswertung/reviewed.json"
dart eval_command.dart calibrate "$auswertung/reviewed.json"
dart eval_command.dart preflight
```

Die Vorprüfung benötigt mindestens 30 verschiedene Fall-IDs, richtige und falsche Modellantworten sowie mindestens 80 Prozent Übereinstimmung zwischen Mensch und Judge. Sind alle Antworten korrekt, ergänze schwierigere Aufgaben. Für echte Projekte gehören auch repräsentative Codeänderungen in die Kalibrierung.

```mermaid
flowchart TD
  A[Lokale Vorprüfung] --> B[Builder löst die Aufgaben erneut]
  B --> C{Regeln und Judge bestanden?}
  C -->|Ja| D[Tests und Code Review]
  D --> E{Finaler Patch freigegeben?}
  E -->|Ja| F[GitHub-Entwurf erstellen]
  F --> G[Menschliche Freigabe abwarten]
  C -->|Nein| H[Aufgabe ohne GitHub-Schreibzugriff stoppen]
  E -->|Nein| H
```

Bei 30 Aufgaben ohne Wiederholungen bleiben von 128 Aufrufen nach erfolgreicher Evaluation 68 für Worker, Wiederholungsversuche und Patch-Prüfungen. `preflight` arbeitet offline. Die [verpflichtende Live-Prüfung](#mandatory-checks-before-a-draft-pr) wird bei jedem Veröffentlichungslauf mit anstehenden Aufgaben erneut ausgeführt.

Mit diesem Befehl prüfst du den Ablauf mit echtem Docker und Ollama. GitHub bleibt simuliert. Das lokale Docker-Image `dart:3.14.4-sdk` muss bereits vorhanden sein.

```sh
(unset DAI_MEMORY_DIR && dart tool/test_worker_runtime.dart --docker --live --gate)
```

Bewahre die Aufzeichnungen außerhalb des Repositorys auf. Sie enthalten Fragen, Antworten und Referenzdaten. Verwende für das Dashboard möglichst Berichte ohne `--record`. Weitere Beispiele findest du unter [Laufzeiten, Kosten und Regressionen](#compare-runs-and-investigate-regressions) und in der [Anleitung zur autonomen Bearbeitung](docs/autonomous.md).

### Dashboard und Datenhaltung

```sh
cd eval_dashboard
flutter pub get
dart tool/setup_sqlite.dart
flutter run -d web-server --web-hostname localhost --web-port 7357
```

Öffne [localhost auf Port 7357](http://localhost:7357) in deinem üblichen Browser. Auf dem Mac kopierst du eine nicht sensible Berichtsdatei im ersten Terminal mit dem folgenden Befehl.

```sh
pbcopy < "$reports/a.json"
```

Füge den Bericht in **Report JSON** ein und wähle **Import**. Wiederhole das mit der zweiten Datei. Wähle den neueren Lauf und aktiviere **Failures only**. Die Ansicht zeigt die betroffenen IDs und markiert Verschlechterungen.

Der Browser speichert die SQLite-Datenbank in IndexedDB. Ein Wechsel zwischen localhost und 127.0.0.1, ein anderer Port oder ein neues Profil führt zu einem separaten Datenbestand. Ein erneuter Import derselben Zusammenfassung erzeugt keinen zweiten Eintrag. **Clear history** fordert vor dem Löschen eine Bestätigung an.

### Betrieb und Datenschutz

- Die Evaluation verwendet OLLAMA_MODEL und DAI_OLLAMA_URL. Prüfe das Ziel vor dem Versand interner Inhalte.
- Die Standardberichte enthalten Kennzahlen, Modellbezeichnung und Fall-IDs. Verwende neutrale IDs ohne Kundennamen oder persönliche Angaben.
- Mit --record speicherst du auch Aufgaben, Referenzwerte und Antworten. Behandle diese Dateien vertraulich.
- Ein Judge sendet aufgezeichnete Inhalte an das ausgewählte Modell. Offline-Replay führt nur die Prüfregeln erneut aus.
- Bewahre die Originalberichte außerhalb des Repositorys auf. Der Browser kann lokale Daten entfernen.

### Tests und Fehlersuche

| Symptom | Prüfung |
|---|---|
| Der Befehl eval fehlt | Prüfe mit dart agent.dart eval --help den Quellstand und aktualisiere eine ältere Installation. |
| Alle Aufgaben schlagen fehl | Prüfe die Fehlerzahl, den Dienst mit doctor und die Modellnamen mit ollama list. |
| Die Antwort sieht korrekt aus | Vergleiche Großschreibung, zusätzliche Erklärungen und das geforderte JSON-Format. |
| Nach einem Neustart fehlen Berichte | Öffne dieselbe Adresse im selben Browserprofil und prüfe die Website-Daten. |
| Das Dashboard meldet einen SQLite-Fehler | Prüfe die WebAssembly-Datei, die Speicherfreigabe und den sicheren Browserkontext. |
| Ein Vergleich wird abgelehnt | Verwende dieselben IDs und dieselbe Anzahl von Wiederholungen. |
| Docker ist lokal verfügbar | Prüfe den Image-Build mit sh tool/check_eval_image.sh. Die beiden Testcontainer laufen ohne Netzwerk und werden automatisch entfernt. |

Die umfassende lokale Prüfung startet mit **sh tool/verify.sh**. Sie umfasst CLI, Bibliothek, Dashboard, Desktop und die vorhandenen Zusatzmodule. Der Docker-Test ist separat. Das [Testprotokoll](docs/eval-verification.md) unterscheidet durchgeführte Prüfungen und offene Nachweise.

## License and community

See [release verification](docs/release-verification.md) for native desktop,
macOS distribution and Docker source checks.

dart-agent is licensed under the [Apache License 2.0](LICENSE).
See [NOTICE](NOTICE) for attribution and [branding guidance](TRADEMARK.md)
for use of the project names. See the [dependency review](THIRD_PARTY_LICENSES.md) for third-party terms.

[Contributing](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md) ·
[Security reporting](SECURITY.md) · [Changelog](CHANGELOG.md)
