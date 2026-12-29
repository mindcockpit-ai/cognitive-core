# cc- agents: input and output of each step

Status: SCOPE, RULES, GATHER, RELATE, MEASURE, SPLIT, JUDGE (one round), VERIFY and REPORT are built (`core/skills/cc-review/steps/`), the other steps are a draft. Tracked in #460. Belongs to [cc-reviewer-concept.md](cc-reviewer-concept.md).

## 1. Who prepares input for whom

```
  script ---> script    GATHER prepares the material for SPLIT
  script ---> AI        SPLIT prepares the package for JUDGE
  AI     ---> script    JUDGE prepares the test for PROBE, the findings for VERIFY
  human  ---> script    you approve, ACT does it (not in version 1)
```

**The rule for AI input:** a script never trusts it. It first checks the form (all fields there, known values) and then the content (does the file exist, is the command allowed). What does not pass is rejected with a reason and never repaired by guessing.

## 2. One folder per run

```
  run/
    run.json          settings of this run
    scope.json        1 SCOPE
    rules.json        2 RULES
    material.json     3 GATHER
    related.json      4 RELATE
    measure.json      5 MEASURE
    package-P1.json   6 SPLIT      one per package
    answer-P1-1.json  7 JUDGE      package P1, round 1
    probe-P1-1.json   8 PROBE      results of round 1
    answer-P1-2.json  7 JUDGE      round 2, complete answer again
    verified.json     9 VERIFY
    report.json      10 REPORT     for scripts
    report.md        10 REPORT     for people
```

The folder lies outside the project, because it holds copies of the code. It is deleted after the run unless you ask to keep it.

## 3. What every output has

| Field | Meaning |
|---|---|
| `step` | name of the step |
| `format` | version of the format, now `1` |
| `status` | `OK`, `PARTIAL` (something is missing), `NOT_RUN` or `FAILED` |
| `reason` | required unless the status is `OK` |

IDs connect the files: `T` target, `R` rule, `M` material, `L` link, `X` tool result, `P` package, `Q` question, `F` finding, `A` request of the AI.

## 4. The steps

The example: a change renames `MAX_TIME` to `MAX_SECS` in `settings.sh`.

### run.json (settings, made by the start script)

From the profile and the context. No AI output can change it.

```json
{"step": "RUN", "format": 1, "status": "OK",
 "profile": "cc-reviewer", "client": "claude", "model": "as configured",
 "base": "commit before", "head": "commit after",
 "questions": [{"id": "Q1", "text": "Can it fail, and is the failure handled?"},
               {"id": "Q2", "text": "Which numbered rule is broken?"}],
 "join_questions": ["Q4", "Q8"],
 "limits": {"package_bytes": 80000, "overview_bytes": 6000, "join_bytes": 150000, "links_per_rule": 10, "links_bytes": 15000},
 "deny": []}
```

The questions are asked in the order given. `deny` holds the project's own additions to the deny list.

**Where the settings come from:** `cognitive-core.conf` is read from the base commit, not from the change, so a change cannot weaken its own review. When git does not track the file, the one in the folder counts. When only the change adds it, the defaults count. A new file of the change never hides one that counts, and `CC_DELEGATE_DENY` is added up over all files that count. The file is read as text and never executed, and environment variables do not count. `run.json` records the file and the commit under `conf`.

**The start script of `/cc-review` (`cc_review.py`)** finds the base branch, runs all steps with one call per package and one that compares several, and says what the result means for the merge: `PASS`, `FAIL`, or a person decides. A person decides when something was not shown or not answered: withheld files, changed lines above 2000 characters (`too_long` in `material.json`), linked tests that ran out of time, changed rule files (`sources` in `rules.json`) and changes to the review itself. It prints the command that records the result and never runs it. Exit code 0: the review is complete, 1: no result, 2: refused before any AI call.

### 1 SCOPE (script)

- **Input:** `run.json`, the repository
- **Output:** the targets, with their kind and the changed lines

```json
{"step": "SCOPE", "format": 1, "status": "OK",
 "targets": [{"id": "T1", "path": "settings.sh", "kind": "shell",
              "change": "modified", "lines": [[3, 3]]}]}
```

- `change` is `added`, `modified`, `deleted` or `renamed` (then with `old_path`).
- `hunks` holds each changed place as old line, old count, new line, new count.
- An identical change in a copy of the file gets `same_as` with the first target and is shown once.
- Uncommitted changes are not reviewed; the status is then `PARTIAL`.
- No targets: the run ends with "nothing to review".

### 2 RULES (script)

- **Input:** `scope.json`, `CLAUDE.md` and the documents it refers to
- **Output:** numbered rules with their source, and the rest as plain text

```json
{"step": "RULES", "format": 1, "status": "OK",
 "rules": [{"id": "R1", "text": "set -euo pipefail at the top of every script",
            "source": {"path": "CLAUDE.md", "line": 62}}],
 "other_text": ""}
```

A rule is a list item below a heading with a word like "rules", "standards" or "conventions", and every list item of a file that `CLAUDE.md` imports. An imported file with `paths` counts only when a changed file matches.

### 3 GATHER (script)

- **Input:** `scope.json`, the repository, the deny list
- **Output:** changed code and the function around it, with line numbers. Refused files are named, never copied.
- A function longer than 150 lines (60 in tests) is shown in part, and the package says so (`part_of`). The end of a function is found with knowledge of quotes and here-documents in shell and with Python's own parser. All other supported languages use one scanner that knows texts and comments and pairs the brackets (`cc_units.py`). When something does not add up, the indentation decides, the package says "the end of ... is guessed" (`guessed`). For a file type without a scanner the lines around the change are shown, and the package says so.

```json
{"step": "GATHER", "format": 1, "status": "OK",
 "material": [{"id": "M1", "target": "T1", "path": "settings.sh", "side": "new",
               "from": 1, "to": 4,
               "text": "#!/bin/bash\n# limits\nMAX_SECS=60\nexport MAX_SECS\n"},
              {"id": "M2", "target": "T1", "path": "settings.sh", "side": "old",
               "from": 3, "to": 3, "at": 3, "text": "MAX_TIME=60\n"}],
 "withheld": [{"target": "T2", "path": ".env", "reason": "deny list (.env*)"}],
 "hidden": []}
```

`at` is the new line before which removed lines stood.

**What is kept away from the AI:**

| File | Rule |
|---|---|
| `.env`, key files and the like, and the project's own deny list | never copied, changed or not |
| a changed `*.example` file | names and comments; every value is replaced by `[value hidden]` |
| name contains "secret", "password", "token" and the like | not copied, except a changed source or text file: its content decides |
| contains a private key | never copied |
| any other text | possible passwords and keys are replaced by `[HIDDEN: possible password or key]`, and `hidden` lists the lines |

The exception exists because a script that handles secrets usually has "secret" in its name. The search by content knows common forms only. An unusual password can be missed.

### 4 RELATE (script)

- **Input:** `scope.json`, `material.json`, the repository, the deny list
- **Output:** places in the project that belong to the change

```json
{"step": "RELATE", "format": 1, "status": "OK",
 "links": [{"id": "L1", "target": "T1", "kind": "still_used", "name": "MAX_TIME",
            "path": "backup.sh", "line": 12, "text": "timeout \"$MAX_TIME\" tar cf \"$OUT\" data\n"}],
 "cut": [], "not_found": ["no test found that names settings.sh"], "withheld": [],
 "same_name": [{"target": "T1", "paths": ["old/settings.sh"], "left_out": 0}]}
```

| `kind` | What it finds |
|---|---|
| `undefined` | a function called in the change without a definition in the project (shell only) |
| `still_used` | a removed or renamed name or file that is still used |
| `not_listed` | a list that names three or more neighbours of a new file, but not the new file |
| `same_file` | unchanged lines of the same file with a path or constant from the change |
| `definition` | functions that the changed code calls, at most 40 lines; a cut is said (`ends_at`) |
| `caller` | other places that use a changed function |
| `test`, `document` | tests and documents that name the changed file |

Limits: 10 places per kind and 15 KB together. `cut` counts what was left out. Lines that are the same in several copies appear once, with `also_in`.

### 5 MEASURE (script)

- **Input:** `scope.json`, the commands from the context
- **Output:** one result per tool. A missing tool is `NOT_RUN`, never "clean". This includes a lint command that falls back to a weaker check.
- **Which commands (`cc_commands.py`):** those of the project's `cognitive-core.conf` for the file types in `CC_LINT_EXTENSIONS`. For other changed files the language pack, chosen by the file type and the nearest project file (`package.json`, `pom.xml`, `go.mod` ...); it runs in that folder. A file without a clear command is `NOT_RUN` with its name and the reason.
- **One command out of `a || b || echo ...`:** the first one whose program and project file exist, without `2>/dev/null` and without the `echo`. So a failure is seen.
- **Lint:** the changed files. Messages that are also on main are only counted. When a run fails and has no new line, this is said and the first known lines are shown.
- **Tests:** only the matching ones: changed, naming a changed file, or named like its folder. The closest first, 4 at a time, 5 minutes each and 6 minutes together (`measure_seconds`); there is no limit on their number. A linked test for which no time was left is named, the others are counted.
- **Only tests that the project's own test command would run** are started, never any other script in the test folder. When the command cannot run a single test, the complete command runs within the time limit.
- **Copies:** every test gets its own throwaway copy and temporary folder. Installed packages (`node_modules`, Python environments) are copied into it, never linked, up to 2 GB (`cc_copies.py`). Other files that git does not know are missing there. Nothing is installed, `npx` runs offline.
- **A Python environment that points back to the project folder** (an editable installation) is `NOT_RUN`: it would test the wrong code.
- **No test executed** is `NOT_RUN`, also with exit code 0. When the output does not say that a test ran, the result is `PARTIAL`.
- `exit` is the exit code, `reason` says what it means:

| After a failure | `reason` |
|---|---|
| passes on main, fails again when repeated | `NEW failure` |
| passes on main, passes when repeated | `UNSTEADY` |
| fails on main too | says whether there are new failing lines, and shows only those |

The result can differ between two runs, because tests can. All other script steps give the same output for the same input.

```json
{"step": "MEASURE", "format": 1, "status": "PARTIAL", "reason": "tests not run",
 "results": [{"id": "X1", "tool": "lint", "status": "OK", "exit": 0, "output": ""},
             {"id": "X2", "tool": "tests", "status": "NOT_RUN", "exit": null,
              "output": "", "reason": "no test found for settings.sh and backup.sh"}]}
```

### 6 SPLIT (script)

- **Input:** all outputs so far, the size limit
- **Output:** packages. Each one holds the full text the AI needs, because JUDGE sees nothing else.

```json
{"step": "SPLIT", "format": 1, "status": "OK",
 "id": "P1", "targets": ["T1"], "bytes": 2140,
 "contains": ["R1", "M1", "M2", "L1", "X1", "X2", "Q1", "Q2"],
 "text": "the questions, rules, code, links and tool results as text"}
```

Tool results have their own size limit (`tools_bytes`): every result keeps its line, passed tests share one, and the space for output is divided. So 30 failing tests do not push code out.

The package is split only when it is larger than the limit. A target that does not fit even alone: `PARTIAL`, and the report names what was left out. `split.json` lists it under `too_large` with the bytes it needs, so `/cc-review` can warn before the first call.

With several packages each one also lists the changed files of the others (package, kind, change, names of the functions), at most `overview_bytes` and never above the size limit. Files of the deny list are not in it.

**The comparing package.** After the answers of all packages a script builds one more, `"joins": true`, with no targets of its own. It holds the open questions, the findings so far, the list of all files, and the changed files that the answers asked for in `needs`, the most wanted first, as long as they fit into `join_bytes`. Files that are missing are named. It is asked only the questions that were left open and those in `join_questions`; its `questions` field lists them. One package needs no comparison, and its text has no list.

### 7 JUDGE (AI)

- **Input:** the text of one package, from round 2 also the probe results. Nothing else, no tools.
- **Output:** an answer to every question, and requests for the next round

```json
{"step": "JUDGE", "format": 1, "status": "OK", "package": "P1", "round": 1,
 "answers": [
   {"question": "Q1", "result": "findings", "findings": [
     {"id": "F1", "path": "backup.sh", "line": 12, "severity": "error", "rule": null,
      "problem": "backup.sh still uses MAX_TIME, which no longer exists",
      "fix": "use MAX_SECS", "quote": "timeout \"$MAX_TIME\"",
      "evidence": ["M2", "L1"], "tested_by": ["A1"]}]},
   {"question": "Q2", "result": "nothing_found", "findings": []}],
 "needs": [{"path": "restore.sh", "reason": "does it use the same limit?"}],
 "requests": [
   {"id": "A1", "type": "probe", "claim": "backup.sh stops with an unbound variable",
    "command": "bash backup.sh --dry-run", "expect": {"exit": 1, "output_contains": "MAX_TIME"}}]}
```

- The open question ("which problems do you see?") comes first, then the checklist.
- `line` may be `null` when something is missing and has no line, `path` when it concerns the whole change. Then `evidence` is needed.
- `quote` is the text of the line, or a part of it. A script compares it.
- A problem is written once. Later questions name it in `refers`, a list of finding IDs.
- `judged_by` names the client and the model.
- `result` is `findings`, `nothing_found` or `cannot_tell` (with a `reason`). A missing question makes the answer invalid.
- `severity` is `error`, `warning`, `info` or `positive`.
- `rule` is a rule ID, or `null` when no written rule applies.
- `type` is `probe`, or `file` with a `path` and a `reason` when something is missing in the package.
- `needs` names at most 5 files the AI would have to see. In version 1 they are only reported, to learn whether more rounds are worth it. `requests` belongs to PROBE and is not asked for yet.
- Invalid form: one more try with the error message. A failed client, a used-up limit or an answer from another model is not repeated and gives `FAILED`.
- The client runs in an empty folder, without variables that can hold keys. `judge.json` records tokens, cost and time of every call.
- **Limit:** above 0 and at most 20 USD or 5,000,000 tokens. When a call ends without a number for its use, the whole rest counts as spent.
- **Allowed clients:** `CC_REVIEW_CLIENTS="claude codex"` in the project's `cognitive-core.conf`. Without it only `claude` is allowed. No client ever replaces another one.

| | `claude` | `codex` |
|---|---|---|
| Tools | none | cannot all be switched off, so any use of one gives `FAILED` |
| Limit | `--budget` in USD | `--max-tokens` (new input and output); it reports no price |
| Version | any | only 0.180.0, the one that was checked |
| Added to the prompt | nothing | its own system text, and the user's personal `AGENTS.md` (named before the call and in `judge.json`) |

`codex` 0.180.0 still offers these tools, although everything that can be switched off is off: `exec` (runs JavaScript without files or network of its own; from it `apply_patch`, `list_mcp_resources`, `list_mcp_resource_templates` and `read_mcp_resource`), `wait`, `list_agent_models` and the tools for other agents. The read-only sandbox lets none of them write, and MCP servers of the user are not loaded. With `--json` it reports every call, also an interrupted one. Everything in this stream that is not text counts as the use of a tool, also items that are unknown. A new version must be checked again before it is allowed (`CLIENTS` in `cc_judge.py`).

The limit works between two answers of the client: a single answer can go over it.

### 8 PROBE (the AI writes the input, a script runs it)

- **Input:** the `requests` of one answer
- **Output:** what really happened

```json
{"step": "PROBE", "format": 1, "status": "OK", "package": "P1", "round": 1,
 "results": [{"request": "A1", "status": "OK", "exit": 1,
              "output": "backup.sh: line 12: MAX_TIME: unbound variable\n",
              "truncated": false, "as_expected": true}]}
```

- A script compares the result with `expect`. The AI does not decide whether its own test passed.
- `file` requests go through the same deny list as GATHER.
- A refused command is `NOT_RUN` with a reason, and the AI sees that in the next round.

### 9 VERIFY (script)

- **Input:** the last answer of each package, all outputs of the steps before
- **Output:** every finding: accepted, or unconfirmed with a reason. None is dropped silently. An answer with a gap makes the package incomplete, but its findings are still checked and shown.
- **Several packages:** a question left open in a package is `settled` only when the comparing package got it (`asks`), answers it, and was shown every changed file that this package asked for (`shows`). When that call failed, `not_joined` says why: the findings count, but the result is never `ok`.

```json
{"step": "VERIFY", "format": 1, "status": "OK",
 "accepted": [{"finding": "F1", "package": "P1", "label": "tested", "rule_label": "no written rule"}],
 "unconfirmed": []}
```

| Check | If not |
|---|---|
| The file exists, and the line too if one is given | unconfirmed |
| The line is part of the material, a link or a requested file | unconfirmed |
| The quote is on that line | corrected if exactly one other shown line has it, else unconfirmed |
| The rule ID exists | accepted without the rule |
| The evidence IDs exist | unconfirmed |
| A test ran and came out as expected | label `unverified`, also when it came out differently: the test may have been wrong |

Two findings on the same line stay two findings. Only the same problem in copies of a file is merged.

The other label is `tool result`: the evidence is the output of lint or a test. `tested` means that the command gave the expected output. It does not prove that the AI drew the right conclusion from it.

### 10 REPORT (script)

- **Input:** `verified.json`, the answers, all `status` fields
- **Output:** `report.json` and the same as text

```json
{"step": "REPORT", "format": 1, "status": "OK",
 "verdict": "changes_needed",
 "counts": {"error": 1, "warning": 0, "info": 0, "positive": 0, "unconfirmed": 0},
 "not_checked": ["tests: no test found for settings.sh and backup.sh"],
 "judged_by": {"client": "claude", "model": "as configured"}}
```

```
  Verdict: changes needed

  error  backup.sh:12  still uses MAX_TIME, which no longer exists   [tested]
         fix: use MAX_SECS

  Not checked: tests (no test found for settings.sh and backup.sh)
```

| Verdict | When |
|---|---|
| `no_result` | JUDGE failed for a package, a question has no answer, or a target was too large |
| `changes_needed` | at least one accepted `error`, or a test that fails only with the change |
| `ok_with_remarks` | warnings, infos, unconfirmed findings, a refused file, a question answered with `cannot_tell`, or packages that were not compared |
| `ok` | none of these |

`no_result` is checked first. A failed review never looks like a clean one. Unconfirmed findings stand in their own part of the report, with the reason.

### 11 ACT (human decides, script does it, not in version 1)

- **Input:** `report.json`, your approval
- **Output:** what was changed outside, for example the address of the posted review

## 5. When a step fails

| Step | Effect |
|---|---|
| SCOPE, GATHER, SPLIT | the run stops, verdict `no_result` |
| RULES, RELATE, MEASURE | the run goes on, the gap is in the package and in the report |
| JUDGE | the other packages go on, verdict `no_result` |
| JUDGE, comparing package | the findings stay, at best `ok_with_remarks`, a person decides |
| PROBE | the finding stays, label `unverified` |
| VERIFY, REPORT | the run stops, verdict `no_result` |

## 6. What a new agent has to bring

Only a profile: the steps, the questions, the limits, and what SCOPE and MEASURE should use. The formats above stay the same. If an agent needs another field, the field is added as optional for all, so older steps keep working.

## 7. How safe must PROBE be?

The AI chooses the command, and the reviewed code can contain text that tries to steer the AI. This risk is not new: the current agent runs its commands directly on the computer, in the real project, behind the safety hooks.

Decided for version 1: the same protection as today, plus two simple things.

| | current agent | PROBE |
|---|---|---|
| Safety hooks | yes | yes |
| Works in | the real project | a throwaway copy |
| Time limit per command | set by the client | fixed, 60 seconds |

The hooks watch the commands of the AI client, not those of a script. So the PROBE script has to call `validate-bash.sh` itself before it runs a command, and must not run it when the hook refuses or asks.

Not in version 1: a container without network. It would be safer than today, but it is a second change at the same time and needs a container engine on every computer. It can be added later inside PROBE, without a change to any format.
