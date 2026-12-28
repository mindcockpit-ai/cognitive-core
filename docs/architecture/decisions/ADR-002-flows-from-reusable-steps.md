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
