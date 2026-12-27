# ADR-002: Flows from Reusable Steps

| Field | Value |
|-------|-------|
| **Status** | Draft, on hold until the trial of `cc-reviewer` is finished |
| **Date** | 2026-12-27 |
| **Deciders** | Maintainers |
| **Reviews** | none yet |
| **Related** | [#464](https://github.com/mindcockpit-ai/cognitive-core/issues/464) (this draft), [#195](https://github.com/mindcockpit-ai/cognitive-core/issues/195), [#152](https://github.com/mindcockpit-ai/cognitive-core/issues/152), [#200](https://github.com/mindcockpit-ai/cognitive-core/issues/200), [#460](https://github.com/mindcockpit-ai/cognitive-core/issues/460), [#463](https://github.com/mindcockpit-ai/cognitive-core/issues/463) |

This is a sketch of an idea. Nothing is decided, and the options are not scored yet.

## 1. The question

Most skills and agents are one large text. The AI reads it and carries out every step itself, also the mechanical ones. Steps can be skipped (#152), and the same step is described again in several places.

`cc-reviewer` (#460) is built differently: scripts collect, measure and check, and the AI only judges. Can the other flows be built from the same small steps?

## 2. Who does a step

| Rule | Who | Type in #195 |
|---|---|---|
| The next step can be written down in advance | script | D |
| It depends on judgement | AI, with input from a script and a checked form of the answer | S/D |
| The AI chooses, a script carries it out | both | D/S |
| It has consequences: approve, merge, release | human | H |
| The next step depends on what was just found | a free agent | S |

## 3. Map of the current flows

Read from the skills and agents on 2026-12-27. "AI" means: a text tells the AI to do it, no script makes sure that it happens.

### Review (`code-standards-reviewer`, `code-review`)

| Step | Today | Possible |
|---|---|---|
| Find the change, load the rules | AI | script (built in #460) |
| Collect code, find who uses it | AI | script (built in #460) |
| Run lint and tests | AI | script (built in #460) |
| Judge | AI | AI |
| Check quotes and gaps, write the report | AI | script (built in #460) |
| Record the result for the pull request | AI starts `pr-guard.sh review-record` | script |

### Propose (`project-board propose`)

| Step | Today | Possible |
|---|---|---|
| Read the issue, count the criteria | AI runs given commands | script |
| Find affected files | AI chooses the words, then searches | AI proposes words, script searches |
| Select agents by label and file | AI follows a table | script |
| Load conventions, find earlier research | AI runs given commands | script |
| Write the prompt | AI | AI |
| Check the prompt | script `validate-prompt.sh`, started by the AI | script |
| Readiness score, post the comment | AI follows a table | script |

### Verify (`acceptance-verification`)

| Step | Today | Possible |
|---|---|---|
| Extract the criteria | AI | script |
| Gather evidence | AI | script collects, AI may ask for more |
| Is the criterion met? | AI | AI |
| Check that the evidence exists | nobody | script |
| Post the comment, tick the boxes | AI | script (#168) |
| Refuse to close with gaps | AI; the board script checks again when closing | script |

### Board (`project-board move`, `approve`, `close`)

| Step | Today | Possible |
|---|---|---|
| Is this move allowed, is the column full? | AI follows a table | script |
| Move, assign, create the branch | provider script, started by the AI step by step | one script |
| Approve | human, checked by a script | unchanged |

### Session start (`session-resume`)

| Step | Today | Possible |
|---|---|---|
| Collect branch, commits, open work | partly injected commands, partly AI | script (#167) |
| Brief the user | AI | AI |

### Coordinator (`project-coordinator`)

| Step | Today | Possible |
|---|---|---|
| Recognise the kind of request | AI | AI; a script for clear cases |
| Choose the specialist | AI follows a table | script |
| Plan, estimate, resolve conflicts | AI | free agent |
| Mandatory quality gate at the end | AI follows a checklist | script |

## 4. What repeats

```
            COLLECT       MEASURE       JUDGE (AI)       CHECK          PUBLISH
 review     the change    lint, tests   find faults      quotes, gaps   PR result
 propose    the issue     file search   write a prompt   prompt lint    comment
 verify     the criteria  tests         is it met?       evidence       comment, boxes
 session    git, board    -             brief the user   -              -
```

Three steps are candidates for sharing:

1. **Collect:** read an issue, its criteria and the project rules.
2. **Judge:** the connector that calls an AI client with a limit and checks the form of the answer.
3. **Publish:** post a comment or record a result, once, for every flow.

## 5. What stays with a free agent

- Searching for an unknown cause, where each finding decides the next step.
- Architecture and design discussions.
- Work that the user steers in conversation.

A flow may still use a free agent for one step. A free agent may also start a flow.

## 6. Options

| Option | For | Against |
|---|---|---|
| A: no change | no work | steps are still skipped, texts are repeated |
| B: scripts with fixed input and output, as in `cc-reviewer` | no new dependency, works locally and with several AI clients, first results exist | each flow has to be built and tested |
| C: a workflow engine (n8n, #200) | visual flows, waiting for people, schedules | a server for every installation, more to operate and secure |

Current preference: **B**. It is not a decision. C can come later, because an engine could call the same scripts.

## 7. Evidence so far

From the comparison in #460, three harder cases with planted faults:

| | One free agent | Fixed steps |
|---|---|---|
| Faults found | 8 of 9 | 9 of 9 |
| Tokens | 853,000 | 57,000 |
| Minutes | 39 | 5 |

Limits of this evidence: few cases, written for the comparison, one kind of work (review). In an earlier round the fixed steps missed one correct finding of the free agent. They cannot follow a suspicion into other files.

## 8. Proposed order

1. Finish `cc-reviewer` and its trial. Use it first only for the final review before a merge, with a setting that selects the reviewer.
2. Verify, as the second flow. It is the closest to the review and shows whether the steps can really be shared.
3. Propose.
4. Coordinator last, when there are flows for it to connect.

Rules on the way: one flow at a time, a step is shared only when a second flow needs it, no general engine in advance, and the old skill stays until the new flow was compared with it.

## 9. Open questions

- What did the trial of `cc-reviewer` show, and which of its gaps matter in practice?
- Is an AI step that may ask for more material enough, or are there reviews that need a free agent?
- Where does the list of steps of a flow live: in a profile file, as now, or in the skill?
- How do #195 and #200 continue, so that there is one plan?
