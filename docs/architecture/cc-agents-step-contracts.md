# cc- agents: input and output of each step

Status: draft, nothing is built. Tracked in #460. Belongs to [cc-reviewer-concept.md](cc-reviewer-concept.md).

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
 "limits": {"package_bytes": 180000, "probe_rounds": 3, "probe_seconds": 60}}
```

### 1 SCOPE (script)

- **Input:** `run.json`, the repository
- **Output:** the targets, with their kind and the changed lines

```json
{"step": "SCOPE", "format": 1, "status": "OK",
 "targets": [{"id": "T1", "path": "settings.sh", "kind": "shell",
              "change": "modified", "lines": [[3, 3]]}]}
```

No targets: the run ends with "nothing to review".

### 2 RULES (script)

- **Input:** `scope.json`, `CLAUDE.md` and the documents it refers to
- **Output:** numbered rules with their source, and the rest as plain text

```json
{"step": "RULES", "format": 1, "status": "OK",
 "rules": [{"id": "R1", "text": "set -euo pipefail at the top of every script",
            "source": {"path": "CLAUDE.md", "line": 62}}],
 "other_text": ""}
```

### 3 GATHER (script)

- **Input:** `scope.json`, the repository, the deny list
- **Output:** changed code and the code around it, with line numbers. Refused files are named, never copied.

```json
{"step": "GATHER", "format": 1, "status": "OK",
 "material": [{"id": "M1", "target": "T1", "path": "settings.sh", "side": "new",
               "from": 1, "to": 4,
               "text": "#!/bin/bash\n# limits\nMAX_SECS=60\nexport MAX_SECS\n"},
              {"id": "M2", "target": "T1", "path": "settings.sh", "side": "old",
               "from": 3, "to": 3, "text": "MAX_TIME=60\n"}],
 "withheld": [{"path": ".env", "reason": "deny list"}]}
```

### 4 RELATE (script)

- **Input:** `scope.json`, `material.json`, the repository, the deny list
- **Output:** places that use a changed or removed name, matching tests and documents

```json
{"step": "RELATE", "format": 1, "status": "OK",
 "links": [{"id": "L1", "target": "T1", "kind": "uses", "name": "MAX_TIME",
            "path": "backup.sh", "line": 12, "text": "timeout \"$MAX_TIME\" tar cf \"$OUT\" data\n"}],
 "withheld": []}
```

### 5 MEASURE (script)

- **Input:** `scope.json`, the commands from the context
- **Output:** one result per tool. A missing tool is `NOT_RUN`, never "clean".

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

A target that does not fit even alone: `PARTIAL`, and the report names what was left out.

### 7 JUDGE (AI)

- **Input:** the text of one package, from round 2 also the probe results. Nothing else, no tools.
- **Output:** an answer to every question, and requests for the next round

```json
{"step": "JUDGE", "format": 1, "status": "OK", "package": "P1", "round": 1,
 "answers": [
   {"question": "Q1", "result": "findings", "findings": [
     {"id": "F1", "path": "backup.sh", "line": 12, "severity": "error", "rule": null,
      "problem": "backup.sh still uses MAX_TIME, which no longer exists",
      "fix": "use MAX_SECS", "evidence": ["M2", "L1"], "tested_by": ["A1"]}]},
   {"question": "Q2", "result": "nothing_found", "findings": []}],
 "requests": [
   {"id": "A1", "type": "probe", "claim": "backup.sh stops with an unbound variable",
    "command": "bash backup.sh --dry-run", "expect": {"exit": 1, "output_contains": "MAX_TIME"}}]}
```

- `result` is `findings`, `nothing_found` or `cannot_tell` (with a `reason`). A missing question makes the answer invalid.
- `severity` is `error`, `warning`, `info` or `positive`.
- `rule` is a rule ID, or `null` when no written rule applies.
- `type` is `probe`, or `file` with a `path` and a `reason` when something is missing in the package.
- Invalid form: one more try with the error message, then `FAILED`.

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
- **Output:** every finding, either accepted with a label or rejected with a reason

```json
{"step": "VERIFY", "format": 1, "status": "OK",
 "accepted": [{"finding": "F1", "package": "P1", "label": "tested", "rule_label": "no written rule"}],
 "rejected": []}
```

| Check | If not |
|---|---|
| The file and line exist | rejected |
| The line is part of the material or a link | rejected |
| The rule ID exists | rejected |
| The evidence IDs exist | rejected |
| A test ran and came out as expected | label `unverified` when no test ran |
| The test did not contradict the claim | rejected, reason `refuted by test` |
| No other finding has the same file, line and question | merged with it |

`tested` means that the command gave the expected output. It does not prove that the AI drew the right conclusion from it.

### 10 REPORT (script)

- **Input:** `verified.json`, the answers, all `status` fields
- **Output:** `report.json` and the same as text

```json
{"step": "REPORT", "format": 1, "status": "OK",
 "verdict": "changes_needed",
 "counts": {"error": 1, "warning": 0, "info": 0, "positive": 0, "rejected": 0},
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
| `no_result` | JUDGE failed for a package, or a target was left out |
| `changes_needed` | at least one accepted `error` |
| `ok_with_remarks` | only warnings or infos |
| `ok` | nothing found, and every question answered |

`no_result` is checked first. A failed review never looks like a clean one.

### 11 ACT (human decides, script does it, not in version 1)

- **Input:** `report.json`, your approval
- **Output:** what was changed outside, for example the address of the posted review

## 5. When a step fails

| Step | Effect |
|---|---|
| SCOPE, GATHER, SPLIT | the run stops, verdict `no_result` |
| RULES, RELATE, MEASURE | the run goes on, the gap is in the package and in the report |
| JUDGE | the other packages go on, verdict `no_result` |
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
