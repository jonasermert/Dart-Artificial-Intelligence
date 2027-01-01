# From single tasks to repeatable workflows

These milestones describe private builds. A version number identifies a development target. Publication and real-host acceptance are separate decisions.

| Phase | User outcome | Acceptance |
|---|---|---|
| 8.0.4 | Resume interrupted work | Persist only on request. Check the definition, model, endpoint and input before reusing answers. |
| 8.0.5 | Run a workflow on Flutter desktop | Preview steps and input, confirm the destination and cancel active requests. |
| 8.0.6 | Qualify the 8.0 candidate | Test 7.0 migration and rollback, cancellation, Docker and live inference. |
| 9.0 | Require structured answers | Validate required JSON keys and value types before forwarding or saving results. |
| 10.0 | Run independent tasks concurrently | Bound concurrency, respect dependencies and cancel sibling requests on failure. |
| 11.0 | Process many inputs | Validate a JSON Lines batch before execution, preserve IDs and isolate failures. |
| 12.0 | Evaluate workflow quality | Run repeatable cases and report per-case checks, totals and a failing exit status without exposing answers. |

Use the [workflow guide](versions/v8.md) for examples. Existing definitions remain sequential and text-based unless they opt in. Keep sensitive input, checkpoints and reports outside source control. The [release checklist](versions/v7.md) still requires native AMD64 and ARM64 Docker runs and a real model before stable distribution.

## 9.0 · Structured answers

```bash
printf '%s\n' 'The committee approved Friday.' | dai workflow run examples/decision.json --stdin --json
```

Add an optional `output` object to a step. The [decision example](../examples/decision.json) requires a string and a boolean. Up to 32 fields are supported with types `string`, `integer`, `number` and `boolean`. The client sends an object schema to Ollama and independently rejects missing, additional or mistyped fields before saving or forwarding the response. A downstream step receives the validated JSON text. The final `--json` envelope contains a nested object. Type checking cannot establish factual accuracy.

## 10.0 · Parallel steps

```bash
printf '%s\n' 'Offer a four-day work week.' | dai workflow run examples/parallel.json --stdin
```

Set top-level `parallelism` to an integer from 1 to 4. The default is 1. Each round runs the first eligible steps in file order up to the limit. The next round waits for them all. The [example](../examples/parallel.json) runs two independent reviews, then compares them. The last declared step supplies the final result regardless of completion order. If a request fails, in-flight connections in that round close and no subsequent round starts. Already saved answers remain available for resume. Higher limits can increase model memory use.

## 11.0 · Batch processing

```bash
dai workflow batch examples/notes.json examples/notes.jsonl
```

Supply one JSON object per line with a unique `id` and an `input` string. IDs accept 1 to 60 ASCII letters, digits, underscores or hyphens. The command checks all records before contacting the model. The file limit is 1 MiB and 100 records. Each input must contain nonblank text up to 64 KiB. Choose a workflow that accepts stdin. Rows run in file order with separate contexts. Each output line contains the ID, success flag and, on success, the final answer. Failed rows do not stop the rest. The process exits nonzero if any row fails. Keep redirected output private.

## 12.0 · Workflow evaluations

Use [two sample cases](../examples/decisions.jsonl) to check whether the [decision workflow](../examples/decision.json) distinguishes an approved decision from a proposal.

```bash
dai workflow eval examples/decision.json examples/decisions.jsonl --check
dai workflow eval examples/decision.json examples/decisions.jsonl
```

The first command validates every case offline and prints the maximum number of model requests. The second runs the workflow for each case. Add one `expect` object to each batch row. Choose one assertion per row.

| Expected value | Example | Comparison |
|---|---|---|
| Part of a text answer | `{"contains":"Friday"}` | Case-sensitive substring |
| Entire text answer | `{"equals":"Yes"}` | Exact match, including whitespace |
| Selected JSON fields | `{"fields":{"confirmed":true}}` | Every listed field must match the declared type and expected value |

The JSON report lists case IDs, statuses and totals. Choose nonsensitive IDs. A valid response with the wrong value counts as a mismatch. A request failure or malformed answer counts as an error. Either produces a nonzero exit code. The report omits prompts, inputs and model replies. The model server still receives the tasks and declared inputs. Results can vary between runs. Keep the model tag and workflow revision with the report.

For Docker with the local model profile running, use the same examples through a read-only mount.

```bash
docker compose --profile local run --rm -T -v "$PWD/examples:/input:ro" dai \
  workflow eval /input/decision.json /input/decisions.jsonl
```

## Development plan through 20.0

| Version | Goal | Acceptance |
|---|---|---|
| 13 | Workflow starter kits | Generate an editable workflow and paired evaluation cases without overwriting files. |
| 14 | Offline inspection | Show input exposure, unused work and a Mermaid dependency graph without prompt text. |
| 15 | Targeted runs | Execute only the selected step and its transitive dependencies. |
| 16 | Request budgets | Reject over-budget runs, batches and evaluations before contacting the model. |
| 17 | Run events | Stream step state and timing on stderr without prompts or results. |
| 18 | Regression checks | Compare compatible evaluation reports by case ID and signal regressions. |
| 19 | Desktop controls | Choose targets, set limits and see live status for each step. |
| 20 | Portable evaluation suites | Check and run multiple workflow and case pairs under one request limit. Verify migration from 12. |

## 13 · Create a starter kit

```bash
dai workflow init decision .
dai workflow init summary .
```

Each command prints a new directory under the selected parent. It contains `workflow.json` and `cases.jsonl`. Each kit is self-contained and works without a checkout. Edit its prompts and cases before using real inputs. No request is made during creation.

## 14 · Inspect data flow

```bash
dai workflow inspect examples/parallel.json
dai workflow inspect examples/parallel.json --mermaid
```

`directInput` lists steps that receive stdin. `indirectInput` identifies steps that may see it through an upstream reply. `unused` steps still execute in a full run but cannot affect its final answer. The Mermaid output uses step IDs only. Choose nonsensitive names.

## 15 · Run a single branch

```bash
dai workflow plan examples/parallel.json --target risks
printf '%s\n' 'Offer flexible hours.' | dai workflow run examples/parallel.json --target risks --stdin
```

Both commands select the requested step and every dependency it needs. The selected step supplies the final answer. Input requirements and checkpoint matching apply to the selected subgraph. Without a target all steps execute.

## 16 · Cap requests

```bash
dai workflow eval examples/decision.json examples/decisions.jsonl --check --max-requests 2
```

`run`, `batch` and `eval` accept `--max-requests N`. A positive limit applies to the whole command. The conservative estimate counts every selected step for every record, even on resume. Rejection precedes model calls. This controls request count only. It does not bound tokens, cost or server processing time.

## 17 · Follow a run

```bash
dai workflow run examples/brief.json --events --json 2>progress.jsonl
```

Step events on stderr include the step ID, state and milliseconds since execution began. States include `started`, `completed`, `reused`, `failed` and `cancelled`. The final answer stays on stdout. Prompts and answers are excluded from events. A new checkpoint also reports its directory. Treat that path as private. On failure the CLI can append a human-readable error to stderr.

## 18 · Compare evaluation results

```bash
dai workflow eval examples/decision.json examples/decisions.jsonl > baseline.json
# After changing a prompt or model, repeat the evaluation.
dai workflow eval examples/decision.json examples/decisions.jsonl > current.json
dai workflow compare baseline.json current.json
```

Reports from version 18 onward carry a digest of sorted case IDs, inputs and expectations. Retain the same cases when comparing prompts or models. Case order may change. The offline comparison rejects inconsistent totals or different case sets. It ranks a pass above a mismatch and a mismatch above an execution error. Any regression returns a nonzero exit even when another case improves. Protect the reports because IDs and digests can reveal information about predictable inputs.

## 19 · Control desktop execution

Select **Workflows**, preview a file and choose **All steps** or a specific target. The cards show only selected dependencies. Lower **Request limit** to prevent an unexpectedly large run. The confirmation shows the destination and request count. Each card displays its latest state while running. Changing the definition, target or text clears previous results.

## 20 · Portable evaluation suites

Start with a new directory. The starter kits include synthetic test inputs and expected values. Check the directory before running a suite received from another person. The last command sends tasks and case input to the configured Ollama server.

```bash
suite=$(mktemp -d)
dai workflow init decision "$suite"
dai workflow init summary "$suite"
dai workflow suite "$suite" --check --max-requests 4
dai workflow suite "$suite" --max-requests 4
```

Each immediate child must be a real directory with a unique, nonsensitive name using 1 to 60 ASCII letters, digits, underscores or hyphens. Keep other files, hidden metadata and symlinks out of the suite root. Each child contains `workflow.json` and `cases.jsonl`. Other files inside a child are ignored. Keep directory names stable when comparing results across machines.

Up to 16 workflows and 100 total cases are supported. The runner reads all definitions and cases before the first model call, validates typed expectations and checks the combined budget. It runs the in-memory plans in directory name order. `--check` reports workflow names, total cases and maximum requests offline. A normal run returns total counts and a separate evaluation report under each workflow name. A mismatch or technical failure produces a nonzero exit code. Use the individual reports for `workflow compare`.

```bash
docker compose run --rm -T -v "$suite:/input:ro" dai workflow suite /input --check
```

A suite contains prompts and inputs in plaintext. Share only synthetic or explicitly approved examples. No checkpoint, credential or local database is required. Run `sh test/packaging/test_upgrade.sh /path/to/12.0-checkout` to test an isolated migration and rollback.

## Knowledge tools through version 30

| Phase | Deliverable | Acceptance |
|---|---|---|
| 21 | Explicit source list | Ignore unlisted files and reject unsafe paths. |
| 22 | Ranked local search | Return stable file and line references. |
| 23 | Change detection | Report added, changed and removed sources. |
| 24 | Context preview | Bound the exact excerpts selected for a question. |
| 25 | Cited answers | Require an exact quote from a selected passage. |
| 26 | Citation verification | Detect stale or altered evidence offline. |
| 27 | Workflow integration | Use reviewed excerpts as explicit workflow input. |
| 28 | Retrieval tests | Measure expected sources without a live model. |
| 29 | Desktop research | Preview excerpts and confirm before sending. |
| 30 | Portable collections | Export approved documents, verify contents and test upgrades from 20. |

## 21 · Declare sources

```bash
dai kb list examples/knowledge
```

Start with [sources.json](../examples/knowledge/sources.json). Use a trusted directory containing 1 to 64 regular UTF-8 Markdown, text or reStructuredText files. The manifest accepts simple ASCII filenames directly under the directory. Subfolders and hidden source names are rejected. Symbolic links in the final directory entry, manifest or listed files are rejected, including a directory link with trailing separators or dot components. Use trusted ancestor directories and do not modify the collection concurrently; these checks are not a filesystem sandbox. Each document may use up to 256 KiB and the collection up to 4 MiB. Review contents yourself. Filename checks cannot detect secrets in prose. Listing returns filenames and SHA-256 digests only. On invalid input, the reader reports actionable errors using the manifest or one-based source index without echoing absolute paths, filenames or source content.

## 22 · Search offline

```bash
dai kb search examples/knowledge "greenhouse sunrise"
```

The search ranks up to ten passages by distinct matching words, with a bonus for the exact phrase. Ties use filename, one-based line and zero-based UTF-16 offset. Long lines are split into passages of at most 600 UTF-16 units without splitting surrogate pairs. Boundaries move to preserve words that fit; fragments of longer words do not count as term matches. Literal phrases spanning multiple passages can still be missed. Search results contain document text.

## 23 · Track source changes

```bash
dai kb list examples/knowledge > baseline.json
dai kb diff examples/knowledge baseline.json
```

Compare current source bytes against a saved listing. The result groups added, changed and removed filenames. A rename appears as removal and addition. Protect the baseline from modification. Digests do not authenticate a publisher.

## 24 · Preview selected evidence

```bash
dai kb preview examples/knowledge "When does the greenhouse open?"
```

The request contains the question and at most five matching passages with file fingerprints and locations. Its serialized data is capped at 8192 UTF-8 bytes. The cap excludes model instructions and protocol overhead. Inspect the request before sharing it. Its digest changes with the question, selected passages or corresponding document bytes.

## 25 · Ask with a citation

```bash
dai kb ask examples/knowledge "When does the greenhouse open?" --approve DIGEST
```

Replace `DIGEST` with the value from the reviewed preview. The CLI recomputes the selection and refuses changed or empty evidence before contacting Ollama. Review the trusted destination in `DAI_OLLAMA_URL` and the selected `OLLAMA_MODEL` separately. The model receives no tool access. Invalid passage IDs, empty answers and invented quotations fail. A matching quotation alone does not establish that an answer is correct.

## 26 · Recheck evidence offline

```bash
dai kb ask examples/knowledge "When does the greenhouse open?" --approve DIGEST > answer.json
dai kb verify examples/knowledge answer.json
```

Verification recomputes the selection using the saved question and checks the source hash, file, line, offset, passage ID and exact quote. A mismatch returns a nonzero exit. This checks evidence consistency only. It cannot authenticate the record or verify model reasoning. The saved answer contains private text.

## 27 · Send evidence through a workflow

```bash
dai kb plan examples/knowledge "greenhouse" examples/notes.json
dai kb run examples/knowledge "greenhouse" examples/notes.json --approve DIGEST
```

Review the prompts, dependencies and passages together. Use the combined `approval` value from `kb plan`. An evidence-only digest cannot authorize a workflow run. Only steps declaring `stdin` receive the original payload directly. Downstream results can repeat that text. Workflow output follows the selected definition and does not automatically include a verified quote.

## 28 · Measure retrieval quality offline

```bash
dai kb eval examples/knowledge examples/retrieval.json
```

Supply up to 50 cases with unique IDs, a query and a source filename. Optionally require a line number. Use a null source when no passage should match. Tests use the bounded preview selection, including its byte limit. The report shows the one-based rank, totals and first-place hits. A mismatch exits nonzero. No input text or answer is printed. The tests measure retrieval only.

## 29 · Use the desktop knowledge view

From the start screen select **Knowledge**, enter the folder containing `sources.json` and a question, then choose **Preview offline**. Inspect the excerpts and filenames. **Review and ask** opens the destination and model confirmation. Editing the question or folder clears the preview. The app rereads the selection before sending, rejects a changed digest and lets you cancel. If you receive an answer, check its quoted evidence before relying on it.

## 30 · Export a portable knowledge directory

```bash
copy=$(dai kb export examples/knowledge .)
dai kb check "$copy"
dai kb search "$copy" "greenhouse"
```

The export creates a fresh directory with only approved source bytes, a regenerated manifest and SHA-256 checksums. No database, environment files, model settings or answer history are copied. Source documents may contain sensitive material. Check the contents before sharing. The offline check rejects altered document bytes, missing files, unexpected entries and links. Keep a trusted reference outside the directory because anyone who can change the files can replace the checksums too.

To check a 20.0 upgrade and rollback on a synthetic database, run `sh test/packaging/test_upgrade.sh /path/to/20.0-checkout`.

## Offline research roadmap · 31–40

| Version | Goal | Acceptance |
|---|---|---|
| 31 | Reduce noise | Ignore common English and German question words when other terms exist |
| 32 | Match phrases | Offer exact substring matching without case sensitivity |
| 33 | Narrow results | Select a listed source and cap results before ranking |
| 34 | Read context | Show neighboring lines with bounded output |
| 35 | Gather evidence | Return the strongest passage per distinct document |
| 36 | Draft a brief | Render attributed extracts as inert Markdown code |
| 37 | Check relevance | Compare retrieval across two collections without printing queries |
| 38 | Audit sources | Identify duplicates, blank files and split lines |
| 39 | Explore on desktop | Keep local briefs separate from model approval |
| 40 | Package the preview | Test migration from 30 and run offline CLI scenarios |

### 31.0 · reduce noise in bilingual questions

Search and approval previews prefer specific query terms. Common words remain searchable on their own.

### 32.0 · find exact phrases offline

`dai kb phrase examples/knowledge "GREENHOUSE opens"` matches a case-insensitive substring within one passage of at most 600 UTF-16 units. Spaces and punctuation matter.

### 33.0 · scope ranked results to one listed file

`dai kb scope examples/knowledge workshop.txt 1 opens` filters before ranking. All manifest entries are still validated. Limits outside 1–10 fail.

### 34.0 · read neighboring lines around each match

`dai kb context examples/knowledge greenhouse` returns up to five hits with the preceding and following line. Each neighbor is clipped to 300 Unicode code points and marked when truncated.

### 35.0 · select one top extract per source

`dai kb extracts examples/knowledge opens` ranks the best passage of each file and returns up to five distinct sources with SHA-256 fingerprints. No model is involved.

### 36.0 · render attributed extracts as a Markdown brief

`dai kb brief examples/knowledge opens > brief.md` emits a local report without the query. Quotes use indented Markdown code blocks. Control characters are replaced. Treat output as private.

### 37.0 · detect regressions across document collections

`dai kb compare OLD NEW examples/retrieval.json` evaluates both folders with the same cases. A lost pass or worse successful rank exits 1. Only case IDs and metrics appear.

### 38.0 · diagnose blank and duplicate documents offline

`dai kb audit examples/knowledge` reports byte-identical groups, whitespace-only files and the number of lines per file exceeding the 600 UTF-16 unit passage size. No document text is included.

### 39.0 · add selectable offline briefs to Flutter desktop

Choose Offline brief in Knowledge to gather excerpts in a background isolate. This clears prior approval candidates. Preview again before using Review and ask.

### 40.0 · Private research preview

See [upgrade notes](versions/v40.md). Run `sh test/packaging/test_upgrade.sh /path/to/30-checkout` to check session and schedule recovery. Run `dart test/cli/test_knowledge_cli.dart ./dai` against a compiled CLI to exercise all new offline commands before the mock model request.

## Reusable prompts · 41–50

| Version | Capability | Acceptance |
|---|---|---|
| 41 | Inspect a template | Reject malformed placeholders and unknown keys |
| 42 | Render values | Reject missing and extra fields and never expand values twice |
| 43 | Start a collection | Generate editable examples in a fresh folder |
| 44 | Browse a catalog | List template metadata without printing bodies |
| 45 | Export a workflow | Produce a valid one-step workflow offline |
| 46 | Review a request | Bind the task, destination and model to a digest |
| 47 | Run a prompt | Send one tool-free request only after a matching review |
| 48 | Regression tests | Compare rendered text against expected output offline |
| 49 | Flutter editor | Generate fields and invalidate stale previews |
| 50 | Private preview | Check migration, both Linux architectures and CLI integration |

### 41.0 · inspect reusable prompt templates

`dai prompt inspect examples/prompts/lesson.prompt.json` returns ordered field names. Schema 1 accepts a name and a template with 1–16 distinct placeholders.

### 42.0 · render placeholders once with strict field checks

`dai prompt render TEMPLATE VALUES` returns the rendered task as JSON. Values must be nonblank strings. Inserted placeholders remain literal.

### 43.0 · generate editable starter prompts without overwriting files

`dai prompt init PARENT` creates a unique folder with lesson and rewrite templates and matching values. It never writes to the model endpoint.

### 44.0 · browse local prompt catalogs without disclosing bodies

`dai prompt list DIRECTORY` scans up to 256 immediate entries for up to 64 visible .prompt.json files. Duplicate names and linked templates fail.

### 45.0 · export rendered tasks to the workflow engine

`dai prompt workflow TEMPLATE VALUES` prints a validated single-step workflow. Redirect it to a new private file and use `dai workflow plan` to inspect it.

### 46.0 · bind prompt previews to the destination and model

`dai prompt preview TEMPLATE VALUES` returns the complete task, model, Ollama origin, request count and SHA-256 digest. The preview makes no network request.

### 47.0 · run an approved prompt once without tools

`dai prompt run TEMPLATE VALUES --approve DIGEST` recomputes the plan, rejects stale input and sends a single task through the existing workflow client. Model output is returned as JSON.

### 48.0 · check prompt regressions without logging task content

`dai prompt check TEMPLATE CASES` compares up to 50 exact rendered outputs. A mismatch exits 1. The report contains only case IDs, counts and outcomes.

### 49.0 · build and preview prompt fields in Flutter desktop

Open Prompt templates from the home screen. Edit the text, choose Build fields, enter values and preview plain text or workflow JSON. Changing input clears old output. The editor makes no requests.

### 50.0 · package reusable prompts and verify upgrades from 40

The [prompt guide](versions/v50.md) covers private workflows, review limits and local upgrades. The native CLI fixture verifies model selection, rejects stale input and counts outbound requests.

## Prompt batches · 51–60

| Version | Capability | Acceptance |
|---|---|---|
| 51 | Validate a batch | Reject malformed rows, duplicate IDs and oversized input before any request |
| 52 | Select rows | Produce a reusable subset in source order |
| 53 | Detect duplicate tasks | Identify identical rendered instructions without disclosing their text |
| 54 | Compare templates | Show which rows change before adopting a revision |
| 55 | Review a batch | Bind the ordered tasks, model, origin and request limit to a digest |
| 56 | Execute sequentially | Reject stale approval and isolate failures |
| 57 | Recover failures | Build new input only for failed rows after validating the report |
| 58 | Review outputs | Export a readable Markdown report with inert answer text |
| 59 | Flutter preview | Inspect several rendered tasks without contacting a model |
| 60 | Private distribution | Exercise the packaged CLI and migration from version 50 |

### 51.0 · validate complete prompt batches offline

`dai prompt batch inspect TEMPLATE INPUT` checks every row before returning IDs, sizes and request count. Inputs and combined task text are each capped at 256 KiB.

### 52.0 · select prompt rows in source order

`dai prompt batch select TEMPLATE INPUT ID [ID ...]` returns a fresh input document. Unknown, empty and repeated selections fail.

### 53.0 · identify redundant prompts without printing values

`dai prompt batch duplicates TEMPLATE INPUT` groups identical rendered tasks by ID. Use select to keep one representative before reviewing the batch.

### 54.0 · compare template revisions across real inputs

`dai prompt batch compare BEFORE AFTER INPUT` validates both templates on the same input snapshot. It reports changed IDs and byte differences without task bodies.

### 55.0 · bind batch approval to ordered tasks and a request limit

`dai prompt batch preview TEMPLATE INPUT --max-requests N` shows every task and its destination. Limits must cover all rows and cannot exceed 20.

### 56.0 · run approved tasks sequentially and isolate model errors

`dai prompt batch run TEMPLATE INPUT --max-requests N --approve DIGEST` sends one tool-free request per row. Failures produce a report and exit code 1 without automatic retries.

### 57.0 · rebuild input from failed rows after validating the report

`dai prompt batch retry TEMPLATE INPUT REPORT` returns failed inputs for a new review. Reports must match the rendered tasks and their order. No request is sent.

### 58.0 · render validated batch results as Markdown

`dai prompt batch markdown TEMPLATE INPUT REPORT` groups answers under row IDs. It indents model text as code and omits the original prompts. Answers may still contain private input.

### 59.0 · preview prompt batches on Flutter desktop

Choose Build fields and Preview batch to open a JSON form generated from the template. Check batch shows rendered tasks and duplicate counts. Editing the input clears earlier results.

### 60.0 · package prompt batches and verify upgrades from 50

The batch guide covers request limits, offline review and recovery. The compiled CLI fixture checks approval failures, error isolation, retry selection and report export.

## Offline agenda · 61–70

| Version | Capability | Acceptance |
|---|---|---|
| 61 | Collect checkboxes | Keep source file and line numbers and skip fenced examples |
| 62 | Track deadlines | Reject invalid dates and show open tasks through a cutoff |
| 63 | Filter by tag | Match whole tags regardless of letter case |
| 64 | Plan work | Sort open items by priority and date with stable tie breakers |
| 65 | Report progress | Count overdue, current, upcoming, undated and completed items |
| 66 | Export Markdown | Show source references and quote untrusted task text |
| 67 | Export a calendar | Emit dated open tasks as all-day iCalendar events |
| 68 | Prepare prompt batches | Convert selected tasks into reviewable input without sending requests |
| 69 | Browse on desktop | View open tasks offline and clear the display on folder changes |
| 70 | Package the preview | Test migration from 60 and exercise the Linux binaries |

### 61.0 · collect checkboxes from explicitly listed sources

`dai agenda list examples/agenda` returns checkbox state, text, file and line. The parser accepts up to 1000 tasks and skips fenced code blocks.

### 62.0 · validate dates and find tasks due through a cutoff

`dai agenda due examples/agenda 2027-01-08` includes open tasks due on or before that date. Use a single due:YYYY-MM-DD token per task.

### 63.0 · filter open tasks by whole tags

`dai agenda tag examples/agenda STUDY` matches a standalone #study token. Use letters, numbers, underscores or hyphens.

### 64.0 · order open tasks by priority and deadline

`dai agenda plan examples/agenda` puts !high items first and !low items last. Within each group, dates precede undated tasks. File and line break ties.

### 65.0 · summarize progress without disclosing task text

`dai agenda stats examples/agenda 2027-01-09` counts overdue, current, upcoming, undated and completed items against an explicit calendar day.

### 66.0 · write an offline Markdown agenda with source references

`dai agenda markdown examples/agenda` prints a priority-ordered report. Task text is indented as code. Redirect it to a new private file.

### 67.0 · export dated open tasks as all-day iCalendar events

`dai agenda calendar examples/agenda > tasks.ics` emits one-day events, escapes text and folds lines by UTF-8 byte length. It never writes to a calendar account.

### 68.0 · prepare a bounded prompt batch from the agenda

`dai agenda batch examples/agenda 2` converts the first two planned tasks to input for the next-step template. It neither contacts a model nor executes a task.

### 69.0 · browse open tasks from Flutter desktop

Open Knowledge, enter a collection folder and choose Open agenda. Results keep their source references, clear on input changes and cannot be sent through Review and ask.

### 70.0 · package the offline agenda and test upgrades from 60

The agenda guide covers task syntax, private exports and model review. The compiled CLI fixture checks source preservation, date validation, calendar output and interoperability with prompt batches.

## Offline time planning · 71–80

| Version | Capability | Acceptance |
|---|---|---|
| 71 | Estimate effort | Count open minutes and disclose defaults |
| 72 | Define availability | Reject invalid or overlapping windows |
| 73 | Allocate tasks | Preserve priority and keep each task inside one window |
| 74 | Check deadlines | Separate late assignments from unscheduled tasks |
| 75 | Compare scenarios | Report which tasks move, gain or lose a slot |
| 76 | Export Markdown | Include times and references for assigned and remaining work |
| 77 | Export iCalendar | Emit timed events with local wall-clock times |
| 78 | Prepare a daily batch | Select only assigned tasks for a chosen date |
| 79 | Flutter preview | Build a local plan from a folder and availability file |
| 80 | Package the preview | Test migration from 70 and run both Linux executables |

### 71.0 · estimate open task effort from Markdown

`dai schedule effort examples/agenda` counts open tasks and total minutes. A missing minutes:N token uses 30 minutes. Explicit estimates must be whole minutes from 1 to 720.

### 72.0 · validate availability windows

`dai schedule windows FILE` checks up to 64 same-day windows and reports total capacity. Adjacent windows stay separate.

### 73.0 · assign whole tasks to the earliest available window

`dai schedule plan DIRECTORY FILE` visits open tasks in agenda order. Shorter tasks can use gaps. JSON includes every unassigned task.

### 74.0 · distinguish late bookings from unassigned tasks

`dai schedule risks DIRECTORY FILE` compares local dates with task deadlines. Assignments on the due date count as on time.

### 75.0 · compare two availability scenarios

`dai schedule compare DIRECTORY BEFORE AFTER` uses one agenda snapshot and identifies changed assignments by file and line without copying task text.

### 76.0 · export a readable timetable with source references

`dai schedule markdown DIRECTORY FILE` marks late work and lists outstanding estimates. Task lines are indented as code for safer reading.

### 77.0 · export scheduled tasks as floating calendar events

`dai schedule calendar DIRECTORY FILE` emits one timed event per slot in local wall time. Review before importing. No calendar service is contacted.

### 78.0 · prepare a prompt batch for one scheduled day

`dai schedule batch DIRECTORY FILE YYYY-MM-DD` selects 1–20 assigned tasks in time order. Inspect the JSON before sending it to a model.

### 79.0 · preview a local time plan in Flutter

In Knowledge, enter an agenda directory with `windows.json` and choose **Time plan**. Editing the input clears the preview. No question or network is required.

### 80.0 · package the offline planner and test upgrades from 70

Run `dart test/planning/test_planner.dart` and `dart test/cli/test_planner_cli.dart dart agent.dart` to verify planning, exports and prompt compatibility. The extension smoke test checks effort totals.

## Offline session journal · 81–90

| Version | Capability | Acceptance |
|---|---|---|
| 81 | Session index | Validate dated Markdown files from an explicit manifest |
| 82 | Read one entry | Retrieve structured sections by exact filename |
| 83 | Search evidence | Return literal matches with file and line numbers |
| 84 | Decision history | Filter dated decisions by inclusive date range |
| 85 | Follow-up queue | Reuse agenda priorities for open action items |
| 86 | Coverage review | Flag missing sections and count unfinished work |
| 87 | Handoff | Combine the latest decisions, checks, limits and open queue |
| 88 | Prompt preparation | Convert selected open work into a local prompt batch |
| 89 | Desktop | Preview a handoff locally and clear stale output |
| 90 | Release | Check the CLI, migration, packaging and session record |

### 81.0 · index dated Markdown session logs

`dai journal list examples/journal` reads only manifest entries. The index orders records by date and filename. The sample notes describe a fictional text export feature.

### 82.0 · read a single session with source lines

`dai journal show DIRECTORY FILE` returns structured notes from one indexed filename. File selection never opens an arbitrary path.

### 83.0 · search session notes with exact source references

`dai journal find DIRECTORY TEXT` matches literal text in bullets without case sensitivity. The response includes at most 50 hits and a total count.

### 84.0 · trace decisions across an inclusive date range

`dai journal decisions DIRECTORY FROM TO` filters only decision bullets by ISO date. Results preserve chronological order.

### 85.0 · collect open follow-ups in agenda order

`dai journal actions DIRECTORY` reads checkboxes only from Actions sections. Source references retain the original line numbers.

### 86.0 · report gaps in journal coverage

`dai journal audit DIRECTORY` counts entries, open and completed actions and reports missing or empty sections without printing note content.

### 87.0 · prepare a local Markdown handoff

`dai journal handoff DIRECTORY` combines the latest session with outstanding actions from all entries, including source lines.

### 88.0 · prepare prompt batches from open journal actions

`dai journal batch DIRECTORY LIMIT` emits at most 20 open tasks for the next-step template. It makes no model request.

### 89.0 · preview a session handoff in Flutter

Open Knowledge and choose **Session handoff** for a journal directory. Editing either field clears the local preview. The model action remains disabled.

### 90.0 · package the session journal and verify v80 upgrades

Use `dart test/planning/test_journal.dart` and `dart test/cli/test_journal_cli.dart dart agent.dart` to check session parsing and boundaries. The English session log records the merge, implementation decisions, verification and outstanding native checks.

## Journal authoring and portable copies · 91–100

| Version | Capability | Acceptance |
|---|---|---|
| 91 | Markdown template | Generate dated sections without reading chats |
| 92 | Draft validation | Reject unfinished entries and malformed tasks |
| 93 | Privacy review | Flag common sensitive patterns without echoing matches |
| 94 | Masked preview | Replace flagged lines and preserve valid Markdown structure |
| 95 | Export plan | Bind a review digest to the selected content |
| 96 | Create a journal | Write a fresh verified directory only after approval |
| 97 | Extend a journal | Preserve the original and detect changed sources |
| 98 | Verify a copy | Check files, journal structure and expected digest |
| 99 | Desktop review | Show finding locations locally without exposing note text |
| 100 | Package | Verify upgrade, CLI, release archives and logs |

### 91.0 · start a dated journal draft from the CLI

`dai capture template YYYY-MM-DD TITLE` prints five editable sections. It reads no session database and creates no files.

### 92.0 · validate complete journal drafts and action estimates

`dai capture validate FILE` requires one or more records in each section, validates task dates, priorities and durations and rejects template markers.

### 93.0 · locate common sensitive values without echoing them

`dai capture scan FILE` returns only line numbers and categories. Heuristics cover common credential assignments, email addresses, home paths and access tokens. Review manually as well.

### 94.0 · preview a copy with flagged lines replaced

`dai capture mask FILE` replaces entire flagged bullets or the title, preserving checkbox status. Inspect the result before using it as a new draft.

### 95.0 · bind a journal export plan to reviewed content

`dai capture plan FILE` reports a generated filename, finding count and SHA-256 approval digest. A flagged draft cannot be saved through capture.

### 96.0 · save approved drafts in a fresh journal directory

`dai capture save FILE PARENT --approve DIGEST` verifies approval, creates a new directory and checks its contents. Errors remove only the newly created copy.

### 97.0 · extend an existing journal without overwriting sources

`dai capture plan FILE BASE` reviews a combined copy. `dai capture extend FILE BASE PARENT --approve DIGEST` checks all listed sources again and leaves BASE intact.

### 98.0 · verify journal copies against a retained digest

`dai capture verify DIRECTORY DIGEST` checks the manifest, exact file set, source hashes and journal syntax. Keep the approved digest separately.

### 99.0 · review journal privacy findings in Flutter and the CLI

Use **Privacy review** in Knowledge or `dai capture review DIRECTORY`. Results identify manifest position, line and category without displaying filenames or matching text.

### 100.0 · package journal capture and verify the v90 migration

Run `dart test/planning/test_capture.dart` and `dart test/cli/test_capture_cli.dart dart agent.dart` to check draft handling and verified exports. The updated project journal records local checks, outstanding limitations and the v90 merge.

## Document comparisons · 101–110

| Version | Capability | Acceptance |
|---|---|---|
| 101 | Compare manifests | Identify additions, removals and changed files offline |
| 102 | Compare lines | Report insertions and deletions with original line numbers |
| 103 | Context | Show nearby unchanged lines within a chosen radius |
| 104 | Statistics | Count edits without printing document text |
| 105 | Privacy review | Flag sensitive patterns on both sides without echoing text |
| 106 | Markdown | Render a review report with source locations |
| 107 | Model preview | Show the exact proposed task, model and destination |
| 108 | Approved review | Rebuild the request and reject stale approvals |
| 109 | Flutter | Compare two local folders without contacting a model |
| 110 | Release | Check migration, packages, documentation and session logs |

### 101.0 · compare explicit document collections offline

`dai changes summary BEFORE AFTER` classifies listed files by name and content hash. Only sources listed in each manifest participate.

### 102.0 · locate inserted and removed lines

`dai changes lines BEFORE AFTER FILE` compares up to 2,000 lines per side. Line positions start at one. End-of-line conventions are ignored in the line view.

### 103.0 · include adjacent lines around each edit

`dai changes context BEFORE AFTER FILE RADIUS` includes zero to five neighboring lines, with overlapping ranges shown once.

### 104.0 · summarize the editing volume by document

`dai changes stats BEFORE AFTER` counts inserted and deleted lines without printing text. Byte-only differences remain visible.

### 105.0 · flag possible sensitive data on both sides of edits

`dai changes scan BEFORE AFTER` reports file positions, sides and categories for changed lines. Review manually for missed patterns.

### 106.0 · export an offline Markdown change report

`dai changes markdown BEFORE AFTER` includes source line numbers and masks flagged edits. The report still requires human review.

### 107.0 · preview a single document review request

`dai changes preview BEFORE AFTER FILE` exposes the exact task, model and Ollama origin before sending. Flagged, empty and oversized requests are rejected.

### 108.0 · require explicit approval for one model review

`dai changes run BEFORE AFTER FILE --approve DIGEST` recreates the preview from disk before sending one tool-free request. A mismatch fails locally.

### 109.0 · compare two local folders in Flutter

Knowledge now accepts an earlier directory for **Compare offline**. Changing either directory clears the report. Model submission remains disabled for this view.

### 110.0 · package document comparison and verify v100 upgrades

Run `dart test/knowledge/test_changes.dart` and `dart test/cli/test_changes_cli.dart dart agent.dart` to exercise line comparisons and approval checks. The project journal includes local verification and outstanding limitations.

## 111–120 · Offline Markdown navigation

Index local links (111), detect missing destinations (112), validate headings (113), trace backlinks (114), find unreachable files (115) and show shortest routes (116). Compare findings between revisions (117), provide a command with an exit status (118), surface the audit in Flutter (119) and verify upgrades and distribution (120). Every lookup uses only the manifest. No link triggers a file read or a network request.

### 111.0 · index local Markdown links

Use `dai links index DIRECTORY` to show source locations and decoded destinations. Only listed Markdown files are parsed. External schemes, images and fenced examples are skipped.

### 112.0 · locate unlisted link targets

Run `dai links missing DIRECTORY` to find links outside the manifest. File matching is case sensitive. Paths are treated as data.

### 113.0 · check local heading fragments

Use `dai links audit DIRECTORY` for missing files and missing heading fragments. Duplicate titles receive numeric suffixes starting at 1.

### 114.0 · list incoming references by source line

Use `dai links incoming DIRECTORY FILE` before renaming a page. Incoming references include links to missing headings and exclude self-links.

### 115.0 · find documents unreachable from an entry page

Follow valid local links from an explicit start with `dai links unreachable DIRECTORY START`. Each document is visited once, even in a cycle.

### 116.0 · show the shortest valid reading path

Run `dai links route DIRECTORY START END` to find a shortest path using document order to break ties. An empty list means no path exists.

### 117.0 · compare broken references across revisions

Use `dai links delta BEFORE AFTER` to separate new, persistent and resolved findings. Match by source, target, fragment and reason with duplicate counts, ignoring line shifts.

### 118.0 · return a failing status for broken links

Run `dai links check DIRECTORY` in local scripts. Exit 1 indicates findings. The summary contains only counts and line numbers so destinations stay out of terminal logs.

### 119.0 · audit links offline in Flutter

Choose Knowledge → Audit links to list up to 100 source locations without showing destinations. Editing the directory clears the findings.

### 120.0 · package offline navigation and test the v110 upgrade

Use the `docs/versions/v120.md` to reproduce and repair two broken links. Run `dart test/cli/test_links_cli.dart dart agent.dart` to exercise all eight subcommands. The session journal records the upgrade, recovery and local package checks.

## 121–130 · Repair links in a reviewed copy

List destinations (121), number broken references (122), suggest alternatives (123), preview one replacement (124), and validate a batch (125). Bind approval to the plan and parent directory (126), write an isolated copy (127), verify the result independently against the approval (128), add desktop guidance (129), and document and package the workflow (130). Never edit the original collection.

### 121.0 · enumerate valid Markdown destinations

Use `dai repair targets DIRECTORY FILE` to list encoded destinations for a manifest entry and its headings.

### 122.0 · identify individual broken references

Use `dai repair list DIRECTORY` for one-based issue IDs and UTF-16 columns. Identical destinations on one line remain distinct.

### 123.0 · rank possible replacement targets

Run `dai repair suggest DIRECTORY ID` for up to five candidates ranked by text similarity. Check the meaning before choosing a destination.

### 124.0 · preview a single explicit link replacement

Use `dai repair preview DIRECTORY ID TARGET` to inspect the exact old and new destinations. Only destinations from the collection are accepted.

### 125.0 · validate a set of edits in memory

Run `dai repair plan DIRECTORY PLAN.json` to simulate up to 32 distinct edits. Re-index the proposed collection and reject unexpected changes to other findings.

### 126.0 · bind approval to sources, edits and destination

Use `dai repair review DIRECTORY PLAN.json PARENT` to inspect the proposed edits, output hashes, resolved parent directory and approval digest. UTF-8 byte order marks are rejected to avoid silent normalization.

### 127.0 · write an approved copy without overwriting sources

Run `dai repair save DIRECTORY PLAN.json PARENT --approve DIGEST` after review. Each run creates a fresh directory, includes only listed files and manifests, verifies checksums and removes incomplete output on error.

### 128.0 · verify the copy against the reviewed result

Use `dai repair verify DIRECTORY PLAN.json COPY --approve DIGEST` to compare the copy with the original approval, including the parent, filenames, order and content. Replacing checksums alone cannot authorize an edit.

### 129.0 · show local repair suggestions in Flutter

In Knowledge choose Suggest link fixes for up to three candidate destinations per issue. The first ten broken links are shown with their IDs. Desktop remains read-only.

### 130.0 · preserve inline code in headings and package reviewed repairs

The guide at `docs/versions/v130.md` covers the release workflow. The regression test exercises 800 links to formatted headings. The upgrade harness now accepts v120 and the journal records local verification.

## Collection quality

### 131.0 · Find overlapping documents locally

Use `dai kb overlap DIRECTORY MIN_PERCENT` to compare distinct word triples and distinguish byte-identical copies from matching text. Include a reproducible fixture and threshold tests.

### 132.0 · Desktop review and release

Expose the same read-only report in Knowledge. Document limitations, test the v130 upgrade and verify the private packages.

### Shared phrase locations · Development after v132

Use [the location command](knowledge/phrase-locations.md) to find the first shared three-word phrase by line number in a selected pair without printing document text.

### Directional coverage · Development after v132

Use [kb coverage](knowledge/coverage.md) to find short notes embedded in longer documents.

### Document groups · Development after v132

Use [kb groups](knowledge/groups.md) to review connected documents and trace indirect matches through the shortest chain of direct overlaps.

### Overlap changes · Development after v132

Use [kb overlap-diff](knowledge/overlap-diff.md) to compare new, persistent and resolved pairs across two manifests at a common threshold.

### Shareable overlap report · Development after v132

Use [kb overlap-report](knowledge/overlap-report.md) for a Markdown summary with manifest indexes and no filenames or source text.

### Desktop overlap threshold · Development after v132

Use [the desktop threshold control](knowledge/desktop-overlap.md) in Knowledge to adjust the overlap analysis and clear stale reports.

### Collection verification · Development after v132

The [collection verification guide](knowledge/collection-verification.md) records the compiled CLI workflow, boundary checks and measurements. The planned collection quality features are implemented. The desktop threshold and other widget tests passed after restoring the desktop dependency sources. Continue by testing realistic edge cases and fixing any defects found.

### Unicode word boundaries · Development after v132

The common scanner retains combining marks and Unicode join controls within words to avoid false triple matches in multilingual collections. Local search and evidence previews now share the same token policy, while literal phrase search retains substring matching. See [word boundaries](knowledge/word-boundaries.md) for the token contract and remaining limitations.

### Repeated document indexes · Development after v132

Collection comparisons reuse triple indexes for exactly repeated document text while counting every manifest entry toward the word limit. See [paired measurements](knowledge/collection-verification.md#paired-measurements-identical-text-index-reuse) for the observed duplicate-heavy improvement and disjoint-input cost.

### Threshold-aware collection comparisons · Development after v132

Coverage and overlap stop checking a pair once the remaining triples cannot meet the threshold. Accepted pairs keep their exact counts and scores. The [paired measurements](knowledge/collection-verification.md#paired-measurements-for-threshold-filtering) cover disjoint and near-duplicate inputs at 1 and 99 percent.

### Repeated collection pair comparisons · Development after v132

Coverage and overlap reuse exact shared counts and threshold rejections across repeated index pairs. The [paired measurements](knowledge/collection-verification.md#paired-measurements-for-repeated-pair-comparisons) include mixed variants near the overlap and coverage thresholds.

### Dense document groups · Development after v132

Group reports avoid unnecessary path searches for direct pairs and stop when all required indirect paths have been found. The [group guide](knowledge/groups.md) preserves the shortest-path and filename tie-break contract. See the [grouping measurements](knowledge/collection-verification.md#paired-measurements-for-dense-document-groups) for dense and sparse graphs.

### Equivalent triple indexes · Development after v132

Collection comparisons share an index when distinct document text produces exactly the same set of word triples. The [verification guide](knowledge/collection-verification.md#paired-measurements-for-equivalent-triple-indexes) describes the reuse rules, byte identity and measured costs.
