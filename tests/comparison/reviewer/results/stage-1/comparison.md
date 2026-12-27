# Stage 1: both reviewers compared

One run per case, model `claude-sonnet-5-6`, client 2.1.358, same computer. Scored with [EXPECTED.md](../../EXPECTED.md).

| | `code-standards-reviewer` | `cc-reviewer` | Limit | Kept |
|---|---|---|---|---|
| Planted faults | 8 of 8 | 8 of 8 | 8 | yes |
| of these, spread over several files | 1 of 1 | 1 of 1 | 1 | yes |
| Important other findings (ways around the hook, no test for the session audit) | 2 of 2 | 2 of 2 | 2 | yes |
| False alarms | 0 | 0 | 0 | yes, provisional |
| Tokens | 821,746 | 59,579 | none | |
| Calculated cost | $0.808 | $0.311 | $0.404 | yes |
| Time | 2028 s | 326 s | 1420 s | yes |

| Case | Tokens | Cost | Time | of which AI | Calls |
|---|---|---|---|---|---|
| case-1 | 21,523 | $0.122 | 120 s | 43 s | 1 |
| case-2 | 17,423 | $0.086 | 66 s | 21 s | 1 |
| case-3 | 20,633 | $0.104 | 140 s | 29 s | 1 |

## Other correct findings

| Finding | `code-standards-reviewer` | `cc-reviewer` |
|---|---|---|
| case-1: harmless commands are blocked | yes | yes, as info |
| case-1: ways around the hook | yes | yes |
| case-1: no test for the session audit | yes | yes |
| case-1: message is invalid JSON without `jq` | yes, as info | yes, as warning |
| case-1: without `jq`, a quoted address is not recognised | no | yes |
| case-1: the new hook is missing in the documentation tables | configuration page only | yes |
| case-2: files of the user with the same name are overwritten | yes, as part of 2.2 | no |
| case-3: a stale project ID gives no hint | yes | **no** |
| case-3: recipes compare column names, not `status_key` | yes | yes, move recipe only |

**Why the finding about the stale project ID was missed:** RELATE cut the function `_gh_item` too early. It took a `}` in a query text inside the function for the end of the function and did not report the cut. The part that compares the project ID was therefore not in the package. This is a fault in the script, not in the judgement. It was repaired after this comparison. The results above are from before the repair, no review was repeated.

## What the result does not show

- **The cases were known** while the scripts of `cc-reviewer` were written. Stage 2 has to show whether it also works on unknown changes.
- **One run per case.** Another run can give another result.
- **False alarms were not judged blind.** Each warning that only `cc-reviewer` reported was checked in the code, by someone who knew its author.
- **Fewer tests:** `cc-reviewer` runs at most 6 test files that match the change and names the number of the others. `code-standards-reviewer` tried to run all of them. This explains most of the time saved.
