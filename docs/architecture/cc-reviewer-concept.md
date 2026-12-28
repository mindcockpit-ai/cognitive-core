# cc- agents: abstract steps, first used by cc-reviewer

Status: the steps SCOPE, RULES, GATHER, RELATE, MEASURE, SPLIT, JUDGE (one round), VERIFY and REPORT are built and tested without AI, the rest is planned. Tracked in #460. The skill `/cc-review` runs them (#465); it is the final reviewer of a project when `CC_REVIEWER` in its `cognitive-core.conf` says `cc-reviewer`. The current agents stay unchanged, so old and new can be compared.
Builds on the ability types of #195.

## 1. The idea

Today an agent is one long text, and the AI decides at each moment what to do next. A `cc-` agent is a fixed list of steps. Each step has an input, an output and one owner: a script or the AI.

```
  ABSTRACT STEP        +   CONTEXT                =   CONCRETE STEP
  what happens             where and for whom         what really runs

  MEASURE                  project: ruff, pytest      run ruff and pytest
  "run the tools"          files: a.py, b.py          on a.py and b.py
```

The step never contains anything about a project, a language or an agent. All of that comes from the context. So the same step can serve other agents later.

## 2. Three layers

```
  +----------------------------------------------------------+
  | AGENT PROFILE    which steps, which questions, limits    |   cc-reviewer
  +----------------------------------------------------------+
                            | uses
                            v
  +----------------------------------------------------------+
  | ABSTRACT STEPS   fixed input, fixed output, one owner    |   shared by all
  +----------------------------------------------------------+
                            | filled by
                            v
  +----------------------------------------------------------+
  | CONTEXT          cognitive-core.conf, CLAUDE.md,         |   per project
  |                  language pack                           |
  +----------------------------------------------------------+
```

## 3. The abstract steps

Type as in #195: **D** = script only, **S** = AI only, **D/S** = the AI gives the input, a script executes, **H** = a human decides.

| Step | Question it answers | Input | Output | Owner | Type |
|---|---|---|---|---|---|
| SCOPE | What is this about? | request (branch, PR, files) | list of targets with their kind | script | D |
| RULES | What applies here? | targets, context | numbered list of rules with their source | script | D |
| GATHER | What does it look like? | targets | the material: changed parts and the code around them | script | D |
| RELATE | What else is connected? | targets | places that use a changed name, lists without a new file, called functions, matching tests and docs | script | D |
| MEASURE | What do the tools say? | targets, configured commands | tool results | script | D |
| SPLIT | Is it too big for one go? | all of the above, size limit | one or more packages | script | D |
| JUDGE | What is wrong or missing? | one package, a list of questions | an answer to each question, as findings | **AI** | S |
| PROBE | Is this claim true? | claim and a command | command, output, exit code | AI asks, script runs | D/S |
| VERIFY | Is the answer well-formed and backed up? | findings, package, probes | accepted and unconfirmed findings | script | D |
| REPORT | How do we tell it? | accepted findings | report in a fixed layout | script | D |
| ACT | What happens next? | report, policy | a change outside, for example a PR review | script after a human decision | H, D |

10 of the 11 steps are executed by scripts. JUDGE is the only one done by the AI alone, and in PROBE the AI chooses what to test.

### Rules for every step

1. It reads only its input, and it writes only its output.
2. Every output is a file in one folder per run, so each step can be repeated and tested alone.
3. A step that cannot do its work says so (`NOT RUN` and the reason). It never stays silent.
4. A script step gives the same output for the same input. MEASURE is the exception, because it runs tests.

## 4. How the steps run

```
  request
     |
     v
   SCOPE ---> RULES ---> GATHER ---> RELATE ---> MEASURE
                                                    |
                                                    v
                                                  SPLIT
                                          +---------+---------+
                                          v         v         v
                                       package 1  package 2   ...
                                          |         |         |
                                          v         v         v
              +-------- PROBE <-------- JUDGE     JUDGE     JUDGE       <-- AI
              |  (starts with one round)  ^         |         |
              +---------------------------+         |         |
                                          +---------+---------+
                                                    |
                                        more than one package?
                                        JUDGE once more: how do
                                        the parts fit together?         <-- AI
                                                    |
                                                    v
                                                 VERIFY
                                                    |
                                                    v
                                                 REPORT ---> (ACT, not in version 1)
```

## 5. The profile of cc-reviewer

The profile is what makes the steps a reviewer. It is short:

```
  steps:      SCOPE RULES GATHER RELATE MEASURE SPLIT JUDGE PROBE VERIFY REPORT
  scope:      changes against the main branch
  measure:    lint, matching tests, layer check
  split:      one package, more only above 80 KB (then one more call compares them)
  probe:      one round of JUDGE first, more only if the comparison shows the need
  questions:  Q9 open         Which problems do you see? (asked first)
              Q1 errors       Can it fail, and is the failure handled?
              Q2 standards    Which numbered rule is broken?
              Q3 structure    Is code in the wrong layer?
              Q4 tests, docs  Are they there, and do they still fit?
              Q5 performance  Is something clearly slow?
              Q6 simplicity   What could be left out?
              Q7 positives    What was done well?
              Q8 correctness  Does it do what it says? Where too much, where too little?
  acts:       none
```

JUDGE gets all questions in one call and must answer each one, if only with "nothing found". VERIFY rejects an answer with a gap. So the AI can still judge wrongly, but it cannot silently skip a question.

Q8 and Q9 were added after the baseline: the current agent also found real problems that none of the first seven questions asks for.

**Missing files:** JUDGE sees only what the scripts collected. It may therefore name files it needs, and the script adds them in a PROBE round, under the same deny list and round limit.

### Where the duties of code-standards-reviewer go

| Duty today | Step | In version 1 |
|---|---|---|
| Find what changed and its kind | SCOPE, GATHER | yes |
| Read `CLAUDE.md` and the documents it refers to | RULES | yes |
| Run lint | MEASURE | yes |
| Indentation, naming | MEASURE where a tool exists, else JUDGE Q2 | yes |
| Error handling | JUDGE Q1 | yes |
| Architecture | MEASURE (imports), JUDGE Q3 | yes |
| Tests and documentation | RELATE (there?), JUDGE Q4 (good?) | yes |
| Performance | JUDGE Q5 | yes |
| Unneeded complexity | JUDGE Q6 | yes |
| Large changes: each file, then the whole | SPLIT, second JUDGE | yes |
| A source for each finding | JUDGE, VERIFY | yes |
| Structured report | REPORT | yes |
| Recognise a request that is not a review | current agent | no |
| Review plans before the implementation | needs its own profile | no |
| Post the review on GitHub | ACT | no |
| Pass systemic problems to the coordinator | ACT | no |

## 6. One finding on its way through the steps

A change renames the setting `MAX_TIME` to `MAX_SECS` in `settings.sh`.

```
  SCOPE     settings.sh (shell script, changed)
  RULES     R1 "set -euo pipefail at the top of every script"  (CLAUDE.md)
            ...
  GATHER    the changed lines and the function around them
  RELATE    backup.sh line 12 still uses MAX_TIME
  MEASURE   lint: clean     tests: NOT RUN, no test for backup.sh
  SPLIT     1 package
  JUDGE     Q1: backup.sh line 12 will stop, the variable no longer exists
            please run: bash backup.sh --dry-run
  PROBE     "MAX_TIME: unbound variable", exit code 1
  VERIFY    line exists: yes    output attached: yes    -> accepted, "tested"
  REPORT    1 error, tested. Lint clean. backup.sh has no test.
```

## 7. The same steps for other agents

A first guess, to check that the steps are general enough. Only the profile changes:

| Step | cc-reviewer | cc-tester | cc-security | cc-researcher |
|---|---|---|---|---|
| SCOPE | the change | code without tests | the change, entry points | the question |
| RULES | coding standards | test conventions | security baseline | source rules (T1 to T5) |
| GATHER | diff | code to test | diff, configuration | documents |
| RELATE | users of a name | existing tests | data flow by name | earlier research |
| MEASURE | lint, tests | coverage | secret and dependency scan | link check |
| JUDGE | what is wrong? | which cases are missing? | how could it be attacked? | what do the sources say? |
| PROBE | try it | run the new test, break the code | harmless proof | look it up again |
| VERIFY | line and rule exist | test fails when the code is broken | proof attached | source exists |
| REPORT | findings | tests and gaps | findings by severity | answer with sources |

A tester also writes files. That is probably a new step (WRITE), so the list will grow with real needs.

**Against building too much:** only the contracts (input and output) are general from the start. The scripts are written for `cc-reviewer` first, and are made general when a second agent really uses them. `cc-tester` would be the proof.

## 8. Independent of the AI client

Only JUDGE needs an AI, and it is text in, text out. The scripts collect everything before and run the PROBE commands after, so the AI client needs no tools and no access to the project.

```
   package + questions
          |
          v
   +--------------+      claude | codex | vibe | agy | ...
   |    JUDGE     | <--- one small connector per client
   +--------------+
          |
          v
   answers in the same fixed form ---> VERIFY (same checks for every client)
```

- The context names the client. Without a setting it is the one the project already uses.
- Connectors exist for `claude` and, off until `CC_REVIEW_CLIENTS` names it, `codex` (#463). `codex` cannot run without any tool, so an answer for which it used one is refused.
- `delegate.sh` calls `codex`, `vibe` and `agy` for other jobs, each with a limit.
- No silent switch to another client: if the chosen one fails, JUDGE reports `NOT RUN`.
- The report names the client and model that judged.
- GATHER and RELATE must apply the deny list before they copy text into a package. Afterwards the path is gone, and a check by path no longer works.
- SPLIT uses the input limit of the client (`agy`: 180 KB).
- Same format does not mean same quality. Each client has to pass the comparison before it is recommended for a profile.

## 9. What exists already

| Step | Existing part |
|---|---|
| SCOPE, GATHER | `git`; issue and PR lookup in the `project-board` providers |
| MEASURE | `CC_LINT_COMMAND`, `CC_TEST_COMMAND`, `fitness-checks.sh` of the language packs |
| VERIFY | planned in the `grounding` engine (#434): whether referenced paths exist. The engine has no checks yet |
| Pattern | `smoke-test/scripts/`, the first skill split into steps (#196) |

RULES, RELATE, SPLIT, VERIFY and the finding format are new.

## 10. How we compare

In two stages, to keep the token use low. Both agents review the same small past changes, once each, with the same model.

```
  Stage 1:  2 changes with 3 to 4 planted faults each + 1 clean
               |
               +-- clearly worse  -> stop, drop or rework
               v
  Stage 2:  3 more changes of the same kind
               |
               v
            decide
```

Some faults are spread over several files. Every step except JUDGE is tested without AI. The full plan is in #460.

**Baseline, stage 1** (`code-standards-reviewer`, one run per case): 8 of 8 planted faults, 822,000 tokens, calculated cost $0.81, 34 minutes, of which 29 for tests and other commands.

| Measure | cc-reviewer passes if, over the same cases |
|---|---|
| Planted faults | it finds as many (stage 1: all 8), also counted alone for faults spread over several files |
| Other findings | it also finds the important correct ones of the current agent |
| False alarms | it reports no more |
| Calculated cost | it needs at most half. The client calculates it at list prices, it is a measure and not a bill |
| Time | it is at least 30% faster |

Token counts are recorded beside the cost. If only the cost limit is missed, the result is discussed and `cc-reviewer` is not dropped automatically. Missing a real fault is worse than missing the cost limit.

**Check halfway, without AI:** when the script steps are built, the packages of the stage 1 cases must contain what is needed to see all 8 planted faults. Only then does the first AI call follow. `needed-stage-1.tsv` lists these lines and was written before the scripts, `check-packages.sh` compares.

**Result:** all 22 needed lines are in the packages, for the 8 planted faults and the 2 important other findings of the baseline. Each case fits into one package of 24 to 30 KB, and a second run gives the same bytes. This shows that the AI can see the faults, not that it will find them.

**Result of stage 1:** `cc-reviewer` found the same 8 of 8 planted faults with 60,000 tokens, calculated cost $0.31 and 5.4 minutes, without a false alarm. All limits are kept. It missed one correct finding of the current agent. The cases were known while the scripts were written, so stage 2 decides. Details: `tests/comparison/reviewer/results/stage-1/comparison.md`.

**Result of stage 2:** on two harder cases with unknown faults and one clean case, `cc-reviewer` found 9 of 9 planted faults, the current agent 8 of 9. It used 57,000 instead of 853,000 tokens, calculated cost $0.30 instead of $0.81, and 5 instead of 39 minutes, without a false alarm. All limits are kept. One run per case, all from this repository. Details: `tests/comparison/reviewer/results/stage-2/comparison.md`.

**Repeated runs:** the three cases of stage 1 were reviewed five times each, 15 runs with 308,000 tokens. All runs were valid, all 45 of 45 planted faults were found, the verdict of each case was always the same, and the clean case never got an error. Remarks nobody planted differ from run to run: one real gap was reported in 2 of 5 runs. So one review is steady for clear faults, but "nothing found" is no proof for small ones.

**Order of the build**, with a stop after each part: 1 collect (done), 2 MEASURE (done, without a layer check), 3 VERIFY and REPORT with handwritten answers (done), 4 one JUDGE round and the comparison (done), 5 PROBE and file requests (not needed so far), 6 stage 2 (done), then `codex`.

**Stage 2 stays independent:** cases 4 and 5 are made harder by someone who does not build the scripts, and stay unknown until the scripts are frozen.

## 11. Decisions

Decided:

1. **One script is in charge** and calls the AI for JUDGE. If the AI started the scripts, it could skip one again.
2. **PROBE runs in a throwaway copy** of the project, with the safety hooks and a time limit. No container in version 1. See the [step contracts](cc-agents-step-contracts.md), section 7.
3. **Claude first.** The format is independent of the client from the start. Version 1 is built and compared with Claude only, then `codex` as the proof.

Known limits of MEASURE, decided:

- **Matching tests only.** A fault that shows only in a test without a visible link is missed. This stays, the full test run before a commit covers it. In stage 2 one test that reports a planted fault was left out. The fault was found by reading.
- **Installed packages** in the project folder (`node_modules`, virtual environments) are missing in the throwaway copies. To be solved after the comparison and before any installation in another project.
- **No script for the layer check.** JUDGE looks at it (Q3). Stage 2 contained one such fault and JUDGE found it, so there is no need for a script so far.

Open:

4. **How are rules numbered?** `CLAUDE.md` is free text. Proposal: the script takes each list item under a rules heading as one rule, and passes the rest along as plain text.
5. **Issue criteria.** The current agent does not check them. Proposal: not in version 1, `acceptance-verification` does that.

The exact input and output of each step: [cc-agents-step-contracts.md](cc-agents-step-contracts.md).
