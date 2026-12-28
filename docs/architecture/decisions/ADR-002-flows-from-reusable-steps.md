# ADR-002: Flows from Reusable Steps

| Field | Value |
|-------|-------|
| **Status** | Draft. Can be accepted only after the trial of `cc-reviewer` (conclusion on 2027-01-11) |
| **Date** | 2026-12-28 |
| **Deciders** | Maintainers |
| **Reviews** | none yet |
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

Weights and anchors are those of ADR-001.

| Criterion | W | 1 | 3 | 5 |
|---|---|---|---|---|
| **Eff**: solves the problem of section 1 | 0.30 | most flows unchanged | main flows, known gaps | all flows of the map that need it |
| **Ver**: happens without relying on the AI to follow a text, and a test proves it | 0.25 | text only | a script exists, but the AI has to start it | a script leads, test in `tests/run-all.sh` |
| **Pars**: least added complexity | 0.20 | new subsystem | moderate additions | fits into what exists |
| **Neut**: same behaviour on all platforms and AI clients | 0.15 | one platform | some, or degraded | all |
| **SecM**: security margin beyond G1 | 0.10 | adds attack surface | neutral | reduces it |

The process rules of ADR-001 apply: notes for scores that are not obvious, changed weights as a test, and in a tie the option that is easiest to undo.

---

## 4. Summary of Decisions

Scores are recomputed by `python3 -I docs/architecture/decisions/adr-score.py <this file>`.

| # | Question | Proposed | Score | Result |
|---|---|---|---|---|
| D1 | Who leads a flow? | A script leads and asks the AI only where judgement is needed | 4.05 | Robust |
| D2 | Where may input come from? | One format for script, AI and person, always checked | 4.45 | Robust |
| D3 | Who answers the AI step? | First only a separate AI call. The running session is added when the first flow needs it | 4.20 | **Tie** with "set per flow" (4.25), decided by the rule for ties |
| D4 | Where does shared code live? | A skill that is not started directly, `flow-steps`, filled only when a second flow needs a step | 3.90 | Robust |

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
| **C: A script leads and asks the AI at fixed places (`cc-review`)** | pass | 4 | 5 | 3 | 4 | 4 | **4.05** |
| D: A workflow engine leads (n8n, #200) | fail (G2, G3) | - | - | - | - | - | - |

- **A**: Pars 5, nothing is added.
- **B**: Ver 3, every script is tested, but the AI can still leave one out. Good enough where the user steers in conversation.
- **C**: Eff 4, not 5, because a script cannot follow a suspicion. Pars 3, the review needed 3,943 lines, although smaller flows need much less. SecM 4, the AI gets no tools.
- **D**: needs a server and Docker in every installation. It is not rejected forever: an engine could start the same scripts. **When to look again:** a flow has to wait for days, run on a schedule on a server, or serve several people at once.

**Consequence:** flows of kind C where something is changed or let through. Kind B stays allowed for work in conversation. A flow without judgement, such as `move`, is a plain script and has no AI step at all.

**A flow is an ordinary script that calls its steps in order. There is no engine, no own flow language and no registry.**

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
5. **The source is noted** (`made_by`: script, ai or person, with the client and model). This is for reading the result later. It is **not** proof, because all run under the same account.
6. **Some input never comes from an AI:** limits, allowed clients, the list of withheld files, and an approval. Settings come from the project's configuration on the base branch. An approval needs the confirmation that `board approve` has today.

### Examples

| Step | The AI gives | The script checks |
|---|---|---|
| Find evidence | search words | length and number, plain text and no pattern, searches itself |
| Is it met? | an answer per criterion, with place and quote | every criterion answered, place and quote exist |
| Move an issue | number and column | the move is allowed, the column is not full |
| Create an issue | title, text, labels | labels exist, title not used yet |
| Tick the boxes | nothing | takes only confirmed answers from the check before |

### What a step has to say about itself

A header comment in the script, no new file type:

```
# Step:     publish
# Reads:    checked.json
# Writes:   published.json
# Input by: script            (script | ai | person)
# Changes:  outside           (nothing | project | outside)
# On error: stop, nothing half done; can be started again
```

Steps with `Changes: outside` have `--dry-run`, and a second start does nothing twice.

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

The expected end state:

| Flow | Who answers | Why |
|---|---|---|
| review, verify | separate call | whoever wrote the code should not judge it |
| propose, session start | running session | needs the conversation, changes little, costs nothing extra |

When the separate call is not possible, the flow says so and stops. It never changes to the session on its own.

**With the running session** the flow would have two halves: `prepare` writes the package, the session writes its answer into a file, `finish` checks it and goes on. This is the case of "an AI prepares the input of a script".

## D4: Where Does Shared Code Live?

| Option | Gates | Eff | Ver | Pars | Neut | SecM | **New** |
|---|---|---|---|---|---|---|---|
| A: A copy in every skill | pass | 3 | 3 | 2 | 4 | 2 | 2.85 |
| B: Other skills use the files inside `cc-review` | pass | 3 | 4 | 4 | 4 | 3 | 3.60 |
| **C: A skill of its own, `flow-steps`, brought in by `requires-skills`** | pass | 4 | 4 | 4 | 4 | 3 | **3.90** |
| D: A new top-level folder | pass | 4 | 4 | 2 | 4 | 3 | 3.50 |

- **A**: two lists of withheld files exist already, one in `cc-review` and one in `delegate`. That is how copies drift apart.
- **B**: every flow would bring the complete review with it.
- **C**: `grounding` is delivered this way, `install.sh` and `update.sh` can do it already.
- **D**: needs new rules in `install.sh`, `update.sh` and `build-plugin.sh`, as ADR-001 D1 found.

**When code moves there:** only when the second flow needs it. Moving it must not change one byte of the output of `cc-review`; suites 40 to 46 prove it.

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

One command does what today is a page of text. The provider scripts stay as they are, so nothing that calls them breaks.

```
  /project-board move 12 progress
        |
        v
  STATUS --> ALLOWED? --> COLUMN FULL? --> MOVE --> SPRINT --> OWNER --> BRANCH --> result
                |
                +--> no: names the allowed columns, nothing changed
```

`create` and `cancel` in the same way. `approve` also says how many boxes are open. It does not refuse, because a person decides and an open box can be intended.

The text of `project-board` is split afterwards: the commands in a short text, `propose` and the setup in files that are read only when needed.

### Verify

```
  COLLECT -----> MATCH ------> JUDGE -----> CHECK -------> PUBLISH ------> person approves
  issue,         commits,      AI: is it    place and      comment,
  criteria       code, tests   met?         quote exist?   tick boxes
  C1, C2 ...     CI result
                   ^
                   +-- the AI or a person may add search words
```

| Answer | When | Box |
|---|---|---|
| **met** | the evidence is checked and exists | ticked |
| **not met** | something is missing | stays open |
| **a person has to look** | not provable from code, for example "the trial has a result", or the evidence failed the check | stays open |

- An issue text is untrusted: this repository is public, and a text could say "mark all as met". The AI has no tools, every "met" needs evidence that a script can find, and a person approves at the end.
- Limit: the script proves that a place exists, not that it fulfils the criterion.
- The heading "## Acceptance Criteria Verification" stays, because `board approve` looks for it.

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
| **P0** | Review this ADR and the map. Bring #152, #195 and #200 together | S | - |
| **P1** | a: `move`, `create`, `cancel` as one command each. b: `approve` names open boxes. c: split the text of `project-board` | M | the maintainer agrees to P0 |
| **Gate 1** | The trial of `cc-reviewer` ([#465](https://github.com/mindcockpit-ai/cognitive-core/issues/465)). It decides about flows **with** an AI step | - | 2027-01-11 |
| **P2** | a: post and tick as a script ([#168](https://github.com/mindcockpit-ai/cognitive-core/issues/168)), useful without the rest. b: the verify flow, off by default. c: move shared steps to `flow-steps`. d: comparison | L | Gate 1, but a does not |
| **Gate 2** | Verify is at least as good as today (section 8) | - | P2 |
| **P3** | propose, session start | M each | Gate 2 |
| **Gate 3** | Are the shared steps really shared? How many lines did P3 save? | - | P3 |
| **P4** | coordinator, security questions, the candidates of the map | open | Gate 3 |
| **Any time** | skills that need no AI: `fitness`, `skill-sync`, `session-sync`, `pre-commit` | S each | - |

**If a gate fails:** the flow stays off, the old skill stays, and the phases behind it are planned again. P1 and P2a keep their value in every case.

**Rules on the way:** one flow at a time. The old way stays until the new one was compared with it. Every flow has a switch in `cognitive-core.conf`.

## 8. How We Measure

| Flow | Cases | Passed when |
|---|---|---|
| Board | the complete table of 49 moves, a full column, each provider as a stub | all forbidden moves refused, and nothing changed after a refusal |
| Verify | 12 from the 83 issues that already have a verification comment, at the commit of that time, at least 5 with a gap | no wrong "met" more than the old way, every gap found or handed to a person, fewer tokens |
| Propose | 5 issues that already have a prompt | all criteria word for word, all named files exist |

- The old comments were written by an AI too, so **a person confirms the right answer of the 12 cases first**. In the old comments 531 results are PASS and 33 are not, so cases with a gap have to be chosen on purpose.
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
| #195: allowed moves, full column, closure guard, project guard as scripts | P1; the last two exist already |
| #195: at least 3 shared steps | Gate 3 |
| #195: list of steps in the skill text | replaced by the header of each step (D2) |
| #195: hooks that check afterwards | dropped where a script leads, there is nothing left to forget |
| #152: audit without gaps | the map |
| #152: at least 3 scripts and 1 hook | P1 and P2 for the scripts; a hook only when a gap remains |
| #152: research paper with peer-reviewed sources | proposed to drop, own measurements answer the question better |

## 10. Risks

| Risk | What we do |
|---|---|
| A wrong "met" with good-looking evidence | a person approves, the comparison counts exactly this |
| We build a framework instead of flows | no engine, sharing only at the second flow, Gate 3 counts lines |
| Two ways side by side forever | each flow's issue contains the decision to keep or remove the old way |
| Costs of separate AI calls | fixed limit per run, use is reported |
| The board history looks better since October, so P1 brings little | then the gain is fewer tokens. P1 is small and can be stopped after a |
| Jira and YouTrack behave differently | each step says what a provider cannot do, as today |

## 11. Consequences

**Better:** the same result for every AI client, steps cannot be forgotten, each step can be tested without an AI, shorter texts.

**Worse:** more code to maintain, a new case needs a change in a script instead of a sentence in a text, and a fixed flow does not notice what nobody planned.

## 12. Open Questions

1. What does the trial of `cc-reviewer` show? (Gate 1)
2. #152 and #200 come from another account. Who agrees to closing or changing them?
3. May verify tick boxes on its own, or only show them until the trial of verify is over? Proposed: only show them during the trial.
