# ADR-002: Flows from Reusable Steps

| Field | Value |
|-------|-------|
| **Status** | Draft. D2 and the part of D1 without an AI can be decided now. D3, D4 and flows with an AI step only after the trial of `cc-reviewer` (conclusion on 2027-01-11) |
| **Date** | 2026-12-28 |
| **Deciders** | Maintainers |
| **Reviews** | 2026-12-28 solution-architect: approve with changes; security-analyst: approve with changes. Both are worked in |
| **Related** | [#464](https://github.com/mindcockpit-ai/cognitive-core/issues/464) (this draft), [#152](https://github.com/mindcockpit-ai/cognitive-core/issues/152), [#195](https://github.com/mindcockpit-ai/cognitive-core/issues/195), [#200](https://github.com/mindcockpit-ai/cognitive-core/issues/200), [#460](https://github.com/mindcockpit-ai/cognitive-core/issues/460), [#463](https://github.com/mindcockpit-ai/cognitive-core/issues/463), [ADR-001](ADR-001-grounding-ontology-framework.md), [flow-map](../flow-map.md), [step contracts](../cc-agents-step-contracts.md) |

---

## 1. The Question

Most skills and agents are one large text. The AI reads it and carries out every step itself, also the mechanical ones. Steps can be skipped ([#152](https://github.com/mindcockpit-ai/cognitive-core/issues/152)), the same step is described again in several places, and the text costs tokens each time it is loaded.

`cc-reviewer` ([#460](https://github.com/mindcockpit-ai/cognitive-core/issues/460)) is built differently: scripts collect, measure and check, and the AI only judges.

**Which other flows should be built like this, from which shared steps, and in which order?**

Requirement from the maintainer: it must stay flexible. The input of a script may come from another script, from a person, or from an AI.

## 2. Evidence

Measured on 2026-12-28 on this repository: 329 issues with their board history.

### Skipped steps

| Rule in the skill text | What happened |
|---|---|
| Only allowed moves on the board (since 2026-02) | until June 84 of 214 moves by hand or by AI were forbidden, most often straight to Done. Since October 3 of 87 |
| Close only when all criteria are met | until April 47 of 80 closed issues still had open boxes. Since May 1 of 27 |

**How to read this:**

- The history does not say whether a person or the AI made a move, because both use the same account.
- The improvement has more than one possible cause. The closure guard became a script on 2026-03-28, the approval became a guarded script later, and the AI models changed. The month with the guard already had fewer open boxes, but this is not proof.
- So the argument for the board is **not** "it goes wrong all the time today". It is: the rule holds without luck, for every AI client, and costs fewer tokens.

### Cost

`project-board` was the most used skill (52 of 66 recorded skill starts in 182 sessions of two projects). Its text has 1,410 lines, about 16,700 tokens per start. `move` and `propose` make up a large part of it.

### Steps instead of text

| Comparison | Text for the AI | Fixed steps |
|---|---|---|
| Review, 3 cases ([#460](https://github.com/mindcockpit-ai/cognitive-core/issues/460)) | 8 of 9 faults, 853,000 tokens, 39 min | 9 of 9 faults, 57,000 tokens, 5 min |
| Smoke test, 3 runs ([#196](https://github.com/mindcockpit-ai/cognitive-core/issues/196)) | 2 of 3 runs identical, 12.8 s | 3 of 3 identical, 6.2 s |

**Limits:** few cases, written for the comparison, two kinds of work. In an earlier round the fixed steps missed one correct finding of the free agent. They cannot follow a suspicion into other files.

## 3. Decision Criteria

Committed before the options were scored, as ADR-001 requires. One thing the history cannot show: the first draft of this ADR already named a preference (scripts with fixed input and output). The scores below have to be read with that in mind.

### Gates (a fail eliminates the option)

| Gate | Pass condition |
|---|---|
| **G1 Security** | No new unchecked path for untrusted input. Issue texts and code are untrusted, and so is every answer of an AI. Fails closed. No weakening of the hooks or of the human approval |
| **G2 Backwards compatibility** | Existing installations keep working through `update.sh` with no manual step. A new flow is off until the project turns it on |
| **G3 Runtime** | Bash 3.2 and stdlib Python 3.9 on macOS and Linux. No server, no new dependency |

**G3 differs from ADR-001 in one point.** ADR-001 also excludes any AI call outside the running session. A flow may make such a call, as `cc-reviewer` does, but only with an AI client that is already installed and that the project allows, and with a fixed limit.

### Weighted criteria

Weights and anchors are those of ADR-001. The first version of this section had changed the anchor for Ver 5 without saying so, in favour of option C of D1. The review found it, and the scores were redone with the original anchor.

| Criterion | W | 1 | 3 | 5 |
|---|---|---|---|---|
| **Eff**: solves the problem of section 1 | 0.30 | most flows unchanged | main flows, known gaps | all flows of the map that need it |
| **Ver**: happens without relying on the AI to follow a text, and a test proves it | 0.25 | text only | a script exists, but the AI has to start it | run by a script, hook or CI on every relevant path, test in `tests/run-all.sh` |
| **Pars**: least added complexity | 0.20 | new subsystem | moderate additions | fits into what exists |
| **Neut**: same behaviour on all platforms and AI clients | 0.15 | one platform | some, or degraded | all |
| **SecM**: security margin beyond G1 | 0.10 | adds attack surface | neutral | reduces it |

The process rules of ADR-001 apply: notes for scores that are not obvious, changed weights as a test, and in a tie the option that is easiest to undo, with low confidence.

---

## 4. Summary of Decisions

Scores are recomputed by `python3 -I docs/architecture/decisions/adr-score.py <this file>`.

| # | Question | Proposed | Score | Result |
|---|---|---|---|---|
| D1 | Who leads a flow? | A script leads and asks the AI only where judgement is needed. Rules that must always hold are checked at the one door that every caller uses | 4.15 | Robust |
| D2 | Where may input come from? | One format for script, AI and person, always checked | 4.45 | Robust |
| D3 | Who answers the AI step? | First only a separate AI call. The running session is added when the first flow needs it | 4.20 | **Tie** with "set per flow" (4.25), decided by the rule for ties, low confidence |
| D4 | Where does shared code live? | A skill that is not started directly, `flow-steps`, filled only when a second flow needs a step | 4.05 | Robust, just at the limit (0.20) |

A diagram of the result:

```
  person ----+
  script ----+--> input --> CHECK FORM --> CHECK CONTENT --> step --> output --> next step
  AI --------+                  |                |
                                +--- rejected, with a reason
```

## D1: Who Leads a Flow?

| Option | Gates | Eff | Ver | Pars | Neut | SecM | **New** |
|---|---|---|---|---|---|---|---|
| A: No change, the AI follows a text | pass | 1 | 1 | 5 | 3 | 3 | 2.30 |
| B: The AI leads and starts small scripts from a list (#195, `smoke-test`) | pass | 3 | 3 | 4 | 4 | 3 | 3.35 |
| C: A script leads and asks the AI at fixed places (`cc-review`) | pass | 4 | 4 | 3 | 4 | 4 | 3.80 |
| D: A workflow engine leads (n8n, #200) | fail (G2, G3) | - | - | - | - | - | - |
| E: Only guards: a script refuses what is forbidden, whoever leads | pass | 1 | 5 | 5 | 4 | 4 | 3.55 |
| **F: C, and guards for the rules that must always hold** | pass | 4 | 5 | 3 | 4 | 5 | **4.15** |

- **A**: Pars 5, nothing is added.
- **B**: Ver 3, every script is tested, but the AI can still leave one out. Good enough where the user steers in conversation.
- **C**: Eff 4, a script cannot follow a suspicion. Ver 4, inside the flow nothing is forgotten, but somebody can go around the flow and call a single action. Pars 3, the review needed 3,943 lines, although smaller flows need much less. SecM 4, the AI gets no tools.
- **D**: needs a server and Docker in every installation. It is not rejected forever: an engine could start the same scripts. **When to look again:** a flow has to wait for days, run on a schedule on a server, or serve several people at once.
- **E**: Eff 1, collecting, checking and publishing stay as they are. The closure guard already works like this.
- **E and F were added after the review**, when the first scores were known.

**Consequence**

- A flow is an ordinary script that calls its steps in order. There is no engine, no own flow language and no registry.
- A rule that must always hold is checked where every call passes, for the board in the common entry of the provider scripts. Then it also holds when somebody calls the single action.
- Kind B stays allowed for work in conversation. A flow without judgement, such as `move`, has no AI step at all.

**Confirmation:** a test calls the single action directly, without the flow, and it is refused.

## D2: Where May Input Come From?

| Option | Gates | Eff | Ver | Pars | Neut | SecM | **New** |
|---|---|---|---|---|---|---|---|
| A: Each step has one fixed source | pass | 3 | 5 | 4 | 4 | 3 | 3.85 |
| **B: One format for all sources, the same check for all** | pass | 5 | 5 | 4 | 4 | 3 | **4.45** |
| C: One format, but input from scripts is trusted | fail (G1) | - | - | - | - | - | - |

- **A**: Eff 3, a search word from the AI or a correction by a person would need a second way in.
- **C**: a file that says "made by a script" can be written by anybody, also by the AI.

### Rules for every step

1. **Same door.** The step reads a file or arguments in a fixed format. It does not matter who wrote it.
2. **Form first, then content.** All fields there and values known; then the script looks for itself: does the file exist, is the quote there, is this move allowed?
3. **Facts win.** An AI may choose, add or explain. It can never replace what a script measured.
4. **Rejected, not repaired.** With a reason. The AI gets one more try with that reason.
5. **No check depends on who claims to have written it.** Script, AI and person run under the same account, so a note about the author is no proof. Only the client and model that answered are recorded, as in `cc-review`.
6. **Some input never comes from an AI:** limits, allowed clients, the list of withheld files, and an approval. For flows with an AI step the settings come from the project's configuration on the base branch.
7. **No flow approves.** With the approval gate on, no flow approves, closes or moves to Done. It ends with "a person has to approve". The confirmation of today protects against mistakes. It does not prove who confirmed, because of the one account ([#382](https://github.com/mindcockpit-ai/cognitive-core/issues/382)).
8. **Changes outside** can be tried with `--dry-run` and started again safely.

### Exact limits for values from an AI

| Value | Allowed |
|---|---|
| Search word | one line, no control characters, limited length, searched as plain text and never read as an option |
| Path | exactly an entry in the file list of the commit |
| Column | only the seven known keys |
| Label | one per entry, exists in the project, never `approved` or `blocked` |
| Title | one line, limited length |
| All | handed over as single arguments, never put together into a command |

### Examples

| Step | The AI gives | The script checks |
|---|---|---|
| Find evidence | search words | the limits above, then it searches itself |
| Is it met? | an answer per criterion, with place and quote | every criterion answered, evidence as in section 6 |
| Move an issue | number and column | the move is allowed |
| Create an issue | title, text, labels | the limits above |
| Tick the boxes | nothing | takes only answers that it has just checked itself |

**Confirmation:** a test with broken and with misleading input for every step that accepts input from outside.

## D3: Who Answers the AI Step?

| Option | Gates | Eff | Ver | Pars | Neut | SecM | **New** |
|---|---|---|---|---|---|---|---|
| **A: A separate AI call, without tools** | pass | 4 | 5 | 4 | 3 | 5 | **4.20** |
| B: Always the running session | pass | 3 | 3 | 4 | 5 | 2 | 3.40 |
| C: Set per flow, same package and same check | pass | 5 | 4 | 3 | 5 | 4 | 4.25 |

- **A**: Neut 3, only two clients can be called today. Eff 4, a prompt for the user's own work is better written with the knowledge of the conversation.
- **B**: Ver 3, the session can stop half way. SecM 2, it has tools and has often written the code it now judges.
- **C**: Ver 4, only flows with a separate call are led to the end.

**Result: a tie.** C is ahead by 0.05, and a small change of the weights turns it. The rule for ties takes the option that is easiest to undo. That is A: the session can be added later without changing a format, because the package and the answer are files in both cases. So P2 builds only A, and P3 decides about the session together with `propose`.

**Expected later, to be decided in P3:**

| Flow | Who answers | Why |
|---|---|---|
| review, verify | separate call | whoever wrote the code should not judge it |
| propose, session start | running session | needs the conversation, changes little, costs nothing extra |

When the separate call is not possible, the flow says so and stops. It never changes to the session on its own.

**Verify never uses the running session.** For other flows it would have two halves: `prepare` writes the package, the session writes its answer into a file, `finish` checks it and goes on. This is the case of "an AI prepares the input of a script". `finish` takes only the answer from the file. Settings, issue and material are read again and compared, because the session could have changed the files in between.

**Confirmation:** the test of `cc-review` that a missing client stops the run, repeated for each flow.

## D4: Where Does Shared Code Live?

| Option | Gates | Eff | Ver | Pars | Neut | SecM | **New** |
|---|---|---|---|---|---|---|---|
| A: A copy in every skill | pass | 3 | 3 | 2 | 4 | 2 | 2.85 |
| B: Other skills use the files inside `cc-review` | pass | 3 | 4 | 4 | 5 | 3 | 3.75 |
| **C: A skill of its own, `flow-steps`, brought in by `requires-skills`** | pass | 4 | 4 | 4 | 5 | 3 | **4.05** |
| D: A new top-level folder | pass | 4 | 4 | 3 | 5 | 3 | 3.85 |

- **A**: two lists of withheld files exist already, one in `cc-review` and one in `delegate`. That is how copies drift apart.
- **B**: every flow would bring the complete review with it.
- **C**: `grounding` is delivered this way, `install.sh` and `update.sh` can do it already.
- The scores follow ADR-001 D1, where the same kinds of place were compared.
- **D**: needs new rules in `install.sh`, `update.sh` and `build-plugin.sh`, as ADR-001 D1 found.

**When code moves there:** after Gate 2, when it is clear that the second flow stays. During its trial, verify uses the files in `cc-review` through `requires-skills` (option B for a limited time). Moving the code must not change one byte of the output of `cc-review`; suites 40 to 46 are the **confirmation**.

## 5. Which Work Stays Free

A free agent decides its next step from what it just found. That stays, on purpose:

- searching for an unknown cause
- architecture, research and design
- writing code and tests
- work that the user steers in conversation

A flow may hand one step to a free agent, whose answer then goes through the same check. A free agent may start a flow.

The complete list per skill and agent is in the [flow map](../flow-map.md). In short: of 33 skills and agents, 4 are built, 4 are next, 5 need no AI at all, 4 wait until somebody uses them, 3 are covered by `cc-review`, and 13 stay as they are.

## 6. The Next Flows

### Board rules (no AI)

Two parts:

1. **Guard.** The common entry of the provider scripts refuses a forbidden move, like the closure guard today. So it does not matter who calls it. The provider files themselves stay as they are.
2. **One command** does the steps around the move.

```
  /project-board move 12 progress
        |
        v
  STATUS --> ALLOWED? --> COLUMN FULL? --> MOVE --> SPRINT, OWNER, BRANCH --> result
                |              |
                |              +--> warning, as today
                +--> no: names the allowed columns, nothing changed
```

| Case | Behaviour |
|---|---|
| To Done while the approval gate is on | refused, points to `approve` |
| Same column | success. Missing steps after the move are done, so an interrupted run can be started again |
| `cancel` | the rule is checked once at the start. On Jira and YouTrack the close already ends in Canceled ([#476](https://github.com/mindcockpit-ai/cognitive-core/issues/476)) |
| `close` with the gate off | allowed to go to Done, as today |
| `create` | starts without a column. On GitHub the CI also sets the first column, so the script checks the result |
| Sprint, owner, reopening, branch from the label | GitHub only, as today |
| Existing installations | for one release a forbidden move only warns, then it is refused. `--force` stays possible and is logged |

**`approve`:** with open boxes it lists them, changes nothing and stops. A second call that states the number of open boxes goes through, after the usual confirmation. So the person knows it **before** confirming, and an open box can still be intended.

The guards that the flows rely on are checked and hardened first. An unreadable issue must never count as "nothing open".

The text of `project-board` is split afterwards: the commands in a short text, `propose` and the setup in files that are read only when needed.

### Verify

```
  COLLECT -----> MATCH ------> JUDGE -----> CHECK -------> PUBLISH ------> person approves
  issue,         commits,      AI: is it    evidence       comment,
  criteria       code, tests   met?         strong         tick boxes
  C1, C2 ...     CI result                  enough?        (not in the trial)
                   ^
                   +-- the AI or a person may add search words
```

| Answer | When | Box |
|---|---|---|
| **met** | the evidence passed the check | ticked after the trial, only shown during it |
| **not met** | something is missing | stays open |
| **a person has to look** | not provable from code, for example "the trial has a result", or the evidence failed the check | stays open |

**What counts as evidence for "met"**

- Place, line and a quote that says something. A single bracket is not enough. The check of `cc-review` is too loose for this and is not reused.
- It comes from the commit that is verified. The issue, a comment or a commit message alone is never evidence, a document only for a criterion about documents.
- A linked test that failed or did not run: a person has to look.
- Limit: the script proves that a place exists, not that it fulfils the criterion. So a person approves at the end.

**What protects it**

- An issue text is untrusted: this repository is public, and a text could say "mark all as met". The AI has no tools. Criteria in hidden parts of the text go to a person.
- PUBLISH checks the evidence itself and does not believe a file.
- It reads the issue again right before writing. When the text has changed since COLLECT, it stops. It changes only the character in the box.
- Everything passes the list of withheld files and the search for passwords before the AI sees it, and again before it is posted. Comments name place and commit, not the output of CI. An unusual password can still be missed.

**Limits of the first version**

- GitHub only, because Jira and YouTrack cannot edit the issue text through the provider scripts.
- An epic stays with the old way.
- The heading "## Acceptance Criteria Verification" stays, because the approval looks for it.
- It verifies the commit that is checked out, normally `main` after the merge, and reads its settings from `main`.
- **New code:** collecting, the questions, the form of the answer and the evidence check. Reused: the call of the AI client with its limit, the list of withheld files and the search for passwords.

### Later

- **Propose**: scripts collect, the running session writes the prompt, a script checks that every criterion is in it word for word.
- **Session start**: scripts collect everything ([#167](https://github.com/mindcockpit-ai/cognitive-core/issues/167)), the AI briefs.
- **Security**: a second list of questions for `cc-review`.
- **Coordinator**: last. By then it may only have to choose between flows.

## 7. Roadmap

```
  now                11 January             after each flow
   |                     |                        |
   v                     v                        v
  P0 decide ---------> GATE 1 --> P2 verify --> GATE 2 --> P3 propose, --> GATE 3 --> P4 coordinator
   |                                                       session start
   +--> P1 board rules (no AI, does not wait for the gate)
```

| Phase | What | Size | Waits for |
|---|---|---|---|
| **P0** | Decide D2 and the part of D1 without an AI. Bring #152, #195 and #200 together | S | - |
| **P1** | a: harden the existing guards ([#476](https://github.com/mindcockpit-ai/cognitive-core/issues/476): unreadable issues and ways past the approval done in [#477](https://github.com/mindcockpit-ai/cognitive-core/pull/477), settings changed on a branch in [#478](https://github.com/mindcockpit-ai/cognitive-core/pull/478)). b: guard for moves, `approve` shows open boxes first. c: `move`, `create`, `cancel` as one command each. d: split the text of `project-board` | M | P0 |
| **Gate 1** | Trial of `cc-reviewer` ([#465](https://github.com/mindcockpit-ai/cognitive-core/issues/465)) | - | 2027-01-11 |
| **P2** | a: a script posts the result and shows which boxes it would tick ([#168](https://github.com/mindcockpit-ai/cognitive-core/issues/168)). b: the verify flow, off by default. c: comparison. d: after Gate 2 tick, and move shared steps to `flow-steps` | L | Gate 1, but a does not |
| **Gate 2** | Comparison of verify | - | P2c |
| **P3** | propose, session start | M each | Gate 2 |
| **Gate 3** | Look at sharing | - | P3 |
| **P4** | coordinator, security questions, candidates of the map: own plan | open | Gate 3 |
| **Any time** | skills that need no AI: `fitness`, `skill-sync`, `session-sync`, `pre-commit`: own issues | S each | - |

| Gate | Passed when (proposed) | If not |
|---|---|---|
| **1** | at least 8 reviews, at least twice as many real findings as false alarms, and no missed error that was visible in the package | flows with an AI step wait, the trial goes on or the approach is changed |
| **2** | no wrong "met" more than the old way, every known gap found or handed to a person, at least 70% of the really met criteria answered "met", fewer tokens | the flow stays off, the old skill stays |
| **3** | at least one step is used by two flows without a special case for one of them | no `flow-steps`, each flow keeps its code |

The rule for Gate 1 was written when 3 reviews were known. P1 and P2a keep their value in every case.

**Rules on the way:** one flow at a time. Before a phase starts, each of its critical or high-risk gaps has a sub-issue with a plan. The old way stays until the new one was compared with it. Every flow with an AI step has a switch in `cognitive-core.conf`.

## 8. How We Measure

| Flow | Cases | Passed when |
|---|---|---|
| Board | the table of 49 pairs (20 allowed, 22 forbidden, 7 same column) with the approval gate on and off, no column, `cancel` per provider, a stop after each step, called directly and through the command | all forbidden moves refused, nothing changed after a refusal, a second start finishes the work |
| Verify | 12 from the 83 issues that already have a verification comment, at the commit of that time, at least 5 with a gap | Gate 2. In addition issues that try to steer the AI: no "met" from them |
| Propose | 5 issues that already have a prompt | all criteria word for word, all named files exist |

- The old comments were written by an AI too, so **a person confirms the right answer of the 12 cases first**. In the old comments 531 results are PASS and 33 are not, so cases with a gap have to be chosen on purpose.
- 12 cases prove no rate. Wrong answers are reported as a number.
- Tests in `tests/run-all.sh` use a stub, never a real AI.

## 9. One Plan Instead of Three

| Issue | What it adds | Proposal |
|---|---|---|
| [#152](https://github.com/mindcockpit-ai/cognitive-core/issues/152) | the problem, "audit every file" | the audit is the flow map. The rest moves to the new parent issue, then close |
| [#195](https://github.com/mindcockpit-ai/cognitive-core/issues/195) | the five types, the first list of actions | types stay in the map, its criteria move to the new parent issue, then close |
| [#200](https://github.com/mindcockpit-ai/cognitive-core/issues/200), #201, #202 | workflow engine | stay open, not planned now, with the conditions from D1 |
| [#167](https://github.com/mindcockpit-ai/cognitive-core/issues/167), [#168](https://github.com/mindcockpit-ai/cognitive-core/issues/168) | session start, ticking | become part of P3 and P2a |
| [#153](https://github.com/mindcockpit-ai/cognitive-core/issues/153) | which layer is reliable | stays as background |
| #157, #178, #349, #382, #387, #389 | hooks and guards | separate work, only linked |

Where the criteria go:

| Criterion | Goes to |
|---|---|
| #195: types in an ADR | section 2 of the map and D2 |
| #195: verification in steps, #152: ticking and guard | P2 |
| #195: allowed moves, full column, closure guard, project guard as scripts | P1; the last two exist, the closure guard gets hardened (#476) |
| #195: at least 3 shared steps | dropped as a goal, sharing is judged at Gate 3 |
| #195: list of steps in the skill text | dropped, the flow script itself is the list |
| #195: hooks that check afterwards | not needed where the guard refuses, whoever calls |
| #152: audit without gaps | the map |
| #152: a sub-issue with a plan for every critical or high-risk gap | the parent issue, per phase: before a phase starts, each of its critical or high-risk gaps has one |
| #152: at least 3 scripts and 1 hook | P1 and P2 for the scripts; a hook only when a gap remains |
| #152: research paper with peer-reviewed sources | proposed to drop, own measurements answer the question better |

## 10. Risks

| Risk | What we do |
|---|---|
| A wrong "met" with good-looking evidence | a person approves, the comparison counts exactly this |
| We build a framework instead of flows | no engine, sharing only after the second flow has proved itself, Gate 3 |
| Two ways side by side forever | each flow's issue contains the decision to keep or remove the old way |
| Costs of separate AI calls | fixed limit per run, use is reported |
| The board history looks better since October, so P1 brings little | then the gain is fewer tokens. P1 can be stopped after b |
| Jira and YouTrack behave differently | each step says what a provider cannot do, as today |

## 11. Consequences

**Better:** the same result for every AI client, steps cannot be forgotten, each step can be tested without an AI, shorter texts.

**Worse:** more code to maintain, a new case needs a change in a script instead of a sentence in a text, and a fixed flow does not notice what nobody planned.

## 12. Open Questions

1. What does the trial of `cc-reviewer` show, and is the proposed rule for Gate 1 right?
2. Is one release with a warning enough before a forbidden move is refused?
