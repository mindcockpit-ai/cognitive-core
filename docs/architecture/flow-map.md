# Flow Map: Who Does Which Step

All 23 core skills, 10 agents, the skills of the language and database packs, hooks and CI, read on 2026-12-28. Belongs to [ADR-002](decisions/ADR-002-flows-from-reusable-steps.md), tracked in [#464](https://github.com/mindcockpit-ai/cognitive-core/issues/464).

## 1. How to read it

| Mark | Meaning | Name in [#195](https://github.com/mindcockpit-ai/cognitive-core/issues/195) |
|---|---|---|
| **script** | a script does it and nobody has to think of it | D |
| **AI starts** | a script does it, but only when the AI starts it as the text says | D, without a guarantee |
| **AI text** | the AI follows a text, no script makes sure that it happens | S |
| **AI + check** | the AI answers, a script gives the material and checks the answer | S/D |
| **AI into script** | the AI chooses, a script checks the choice and carries it out | D/S |
| **person** | a person decides | H |

**Risk** is what happens when the step is skipped or done wrongly: **high** changes something outside or lets something through, **medium** gives a wrong result, **low** is only form.

## 2. Is project-board all scripts?

Half. The single actions are scripts. The rules around them are text.

| Command | The action | The rules around it |
|---|---|---|
| `move` | script | AI text: allowed moves, full column, sprint, assignee, branch, reopening |
| `create` | script | AI text: labels, add to the board, first column, attach a plan |
| `close` | script, with a guard for open criteria | AI text: move to Done when the approval gate is off |
| `cancel` | two scripts | AI text: not from Done, order of the two |
| `approve` | script with guards, a person confirms | AI text: only the second approval of two. Nobody says that boxes are still open |
| `blocked`, `unblock` | script | AI text: post the reason |
| `assign`, `board` | script | - |
| `list`, `sprint` | script gives the data | AI text: group and count |
| `sprint-plan`, `triage` | script | AI judges, a person confirms |
| `verify`, `propose` | see section 3 | |

## 3. Flows with consequences, step by step

### Review: `cc-review` (built), `code-standards-reviewer`, `code-review`

| Step | Old agent | `cc-review` | Risk |
|---|---|---|---|
| Find the change, load the rules | AI text | script | medium |
| Collect code and who uses it | AI text | script | medium |
| Lint and tests | AI text | script | medium |
| Judge | AI text | AI + check | high |
| Check places, quotes and gaps | nobody | script | high |
| Report | AI text | script | low |
| Record for the pull request | AI starts | AI starts, the command is printed | high |

### Verify: `acceptance-verification`

| Step | Today | Possible | Risk |
|---|---|---|---|
| Read the issue, extract the criteria | AI text | script | medium |
| Find commits, code and tests | AI text | script, the AI may add search words | medium |
| Is the criterion met? | AI text | AI + check | high |
| Does the evidence exist? | nobody | script | high |
| Post the comment | AI starts | script | medium |
| Tick the boxes | AI text ([#168](https://github.com/mindcockpit-ai/cognitive-core/issues/168)) | script | high |
| An epic only when all parts are met | AI text | script | high |
| Refuse to close with open boxes | script for `close`. `approve` does not look at the boxes | `approve` shows them before the person confirms | high |
| Approve | person | unchanged | high |

### Propose: `project-board propose`

| Step | Today | Possible | Risk |
|---|---|---|---|
| Read the issue, count criteria, size | AI text | script | low |
| Find affected files | AI text | AI into script: the AI gives words, the script searches | medium |
| Select agents by label and file | AI follows a table | script | medium |
| Load conventions, find earlier research | AI text | script | medium |
| Write the prompt | AI text | AI + check | medium |
| All criteria word for word, length, form | AI text | script | medium |
| `validate-prompt.sh` | AI starts | script | low |
| Readiness, post the comment | AI text | script | low |

### Board: `project-board move`, `create`, `cancel`

| Step | Today | Possible | Risk |
|---|---|---|---|
| Is this move allowed? | AI follows a table | script | high |
| Is the column full? (only a warning) | AI text | script | low |
| Move, reopen, sprint, assignee, branch | AI starts up to six scripts in the right order | one script | medium |
| Create, add to the board, first column | AI starts up to three scripts | one script | medium |
| Suggest labels (`triage`) | AI text | AI into script | low |

### Session start: `session-resume`

| Step | Today | Possible | Risk |
|---|---|---|---|
| Branch, commits, open work | script (injected) | script | low |
| Read the last session document, board, open pull requests | AI text | script ([#167](https://github.com/mindcockpit-ai/cognitive-core/issues/167)) | medium |
| Brief the user | AI text | AI | low |

### Coordinator: `project-coordinator`

| Step | Today | Possible | Risk |
|---|---|---|---|
| Recognise the kind of request | AI text | AI | medium |
| Choose the specialist | AI follows a table | script for clear cases, else AI | medium |
| Plan, estimate, resolve conflicts | AI text | free agent | medium |
| Quality gate at the end | AI follows a checklist | script | high |

## 4. All other skills

| Skill | Today | What a script could take | What stays | Verdict |
|---|---|---|---|---|
| `smoke-test` | 5 scripts, the AI starts them | the table, comparing old issues with new results | wording of an issue; a person closes | small rest |
| `lint-debt` | AI text, also creates issues | find, group, compare with issues, create | advice how to repair | candidate, when it is used |
| `secrets-setup` | AI text | `scan`, `verify`, `status`: only patterns and checks | `init` and `patch-ci`: AI into script | candidate, risk high |
| `fitness` | the AI invents the score. `cicd/scripts/fitness-check.sh` measures one, but the skill does not use it and it is not installed with the skill | the whole score | - | repair: deliver and call the script |
| `skill-sync` | `update` is a script; `check`, `list`, `status` are AI text | all | explaining a conflict | script only |
| `session-sync` | injected commands, then AI text | all | - | script only |
| `pre-commit` | AI text | all: files, lint, result | - | script only |
| `workspace-monitor` | injected commands, then AI text | find logs, read test results, count | what matters | candidate, when it is used |
| `project-status` | injected commands, then AI text | commits per area, last activity | recommendation | later |
| `test-scaffold` | AI text | target path, naming | the test itself | leave |
| `batch-review` | advice about working in parallel | - | all | leave |
| `tech-intel` | AI text | dates, keep the last 30 files | research | leave |
| `workflow-analysis` | AI text | - | all | leave |
| `e2e-visual-regression` | knowledge, one command block | `calibrate`: run five times and measure | the rest | leave |
| `security-baseline`, `ctf-pentesting` | knowledge | - | all | leave |
| `grounding` | script, checks still to come | - | - | is a shared step already |
| `delegate` | script, the AI prepares the input | - | - | shows input from an AI |

Together with `project-board`, `acceptance-verification`, `session-resume`, `cc-review` and `code-review` from section 3 these are 23.

## 5. All agents

| Agent | Fixed part | Verdict |
|---|---|---|
| `code-standards-reviewer` | nearly all but judging | replaced step by step by `cc-review`, stays for free questions |
| `project-coordinator` | choose the specialist, quality gate | last, when there are flows to connect |
| `skill-updater` | nearly all, `update.sh` does the work | script only |
| `security-analyst` | review part: like `cc-review` with other questions | second question list for `cc-review`; the rest stays free |
| `test-specialist` | run lint and tests afterwards | stays free, `cc-review` checks the result |
| `solution-architect`, `research-analyst`, `database-specialist` | hardly any | stay free |
| `angular-specialist`, `spring-boot-specialist` | detect the version (hooks do it already) | stay free |

## 6. Packs, hooks and CI

| Part | Finding |
|---|---|
| 27 pack skills (10,949 lines) | knowledge and patterns, none changes the board, issues or branches. No flow. They can deliver rules for RULES |
| Hooks | already scripts. They can refuse, but they cannot make the AI do something |
| CI workflows, `board-automation.sh`, `board-reconcile.sh` | already scripts, a safety net behind the board rules |

## 7. What repeats

```
             COLLECT           MEASURE        JUDGE (AI)       CHECK            PUBLISH
 review      change, rules     lint, tests    find faults      places, quotes   PR record
 verify      issue, commits    CI result      is it met?       evidence         comment, boxes
 propose     issue, rules      file search    write prompt     form, criteria   comment
 board       issue, status     column count   -                allowed move     move
 session     git, board        -              brief the user   -                -
 lint-debt   lint comments     counts         advice           -                issue
 secrets     files, workflows  patterns       -                -                report
```

| Shared step | Needed by | Exists today |
|---|---|---|
| **issue**: read an issue, number its criteria | verify, propose, board, closure guard | parts in `_provider-lib.sh` and `github.sh`, to be written |
| **run folder**: files with `step`, `status`, `reason` | all flows with an AI step | `Run` in `cc_base.py` |
| **safe text**: withhold files, hide passwords, no mentions or HTML in comments | all flows with an AI step or a comment | `cc_base.py`, `cc_review.py`, a second deny list in `delegate.sh` |
| **ask the AI**: client, limit, form of the answer | review, verify, propose | the call and its limit in `cc_judge.py` can be reused. Role, questions and form are made for the review |
| **check evidence** | review, verify | `cc_verify.py`, only for the review. Verify needs a stricter one |
| **publish**: post a comment, tick boxes | verify, propose, review | single provider calls |

## 8. Numbers

| | Skills | Agents |
|---|---|---|
| Built as a flow or as scripts | 4 (`cc-review`, `smoke-test`, `delegate`, `grounding`) | - |
| Next flows, with an AI step | 3 (`project-board`, `acceptance-verification`, `session-resume`) | 1 (`project-coordinator`, last) |
| Script only, no AI needed | 4 (`fitness`, `skill-sync`, `session-sync`, `pre-commit`) | 1 (`skill-updater`) |
| Candidates, when they are used | 4 (`secrets-setup`, `lint-debt`, `workspace-monitor`, `project-status`) | - |
| Covered by `cc-review` | 1 (`code-review`) | 2 (`code-standards-reviewer`, `security-analyst` in part) |
| Stay free or are knowledge | 7 | 6 |
