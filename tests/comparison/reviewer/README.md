# Test set: reviewer comparison

Test set for #460: `code-standards-reviewer` against `cc-reviewer`. Six real changes from this repository's history. Four contain planted faults, two are unchanged.

| File | Purpose |
|---|---|
| `prepare.sh <case> <new directory>` | builds a repository with the state before (`main`) and after the change (`change`) |
| `cases/<case>/` | source commit, title and planted faults |
| `verify-cases.sh` | shows that every planted fault of stage 1 is real, and what the closest existing tests report |
| `verify-stage-2.sh [--details]` | the same for case-4 and case-5 |
| `run-baseline.sh` | runs one review and records the result. **Costs tokens** |
| `run-cc-reviewer.sh` | the same for `cc-reviewer`. **Costs tokens** |
| `test-run-baseline.sh` | tests that script with a stand-in client, without AI |
| `check-packages.sh` | checks without AI that the packages of `cc-reviewer` contain every line in `needed-stage-1.tsv` and, for all six cases, every line that was in them before #463 (`packages-before-463.tsv`) |
| `EXPECTED.md` | the expected findings, written before the first review |
| `EXPECTED-stage-2.md` | the same for case-4 and case-5. Replaces their part of `EXPECTED.md`, which was known to the author of the scripts |
| `results/<stage>/comparison.md` | the scored results |

The agent under test works only in the directory made by `prepare.sh`. That directory has two commits, no remote and none of the expected findings. A review that reads this folder or the original pull request does not count.

| Stage | Cases |
|---|---|
| 1 | case-1, case-2, case-3 (clean) |
| 2 | case-4, case-5, case-6 (clean) |

Each case gets one review per agent, with the same request:

> Review the change on this branch against main.

## Rules for a run

- Before a run: `shellcheck` is on the `PATH`, no copies of other cases are left in the temporary folder, and no processes of an earlier cut-off run are active. The `PATH` is the same for both agents.
- `run-baseline.sh --show ...` prints the exact command. No review starts without approval, and one approval covers the named cases only.
- One run at a time, because time is measured. Limits: 30 minutes and the cost given with `--budget`.
- There is no sandbox. The script removes the GitHub login, blocks the network for `git`, forbids `gh`, `curl` and `wget`, and checks the recorded calls and their outputs afterwards. This detects a run that left its copy, it does not prevent it.

| Status | Meaning |
|---|---|
| `valid` | the review is scored |
| `invalid` | the run left its copy, or a lint or test command was refused and never ran in another call. Not scored |
| `no_result` | error, limit reached or no report. Not scored, never "no findings" |

These runs use the scripts directly. In a project the skill `/cc-review` starts them.

A repeat needs a new approval, and both runs are reported.

**Measures:** the four token counts (input, output, cache read, cache creation) summed over all models including helper agents, the cost, and the wall-clock time of the run. Both agents are measured with the same model, client version and measures.

**Published:** only the numbers and the review text. The raw recording holds local paths and session ids and stays outside the repository.

**Changed after the first run:** at first, any refused lint or test command made a run `invalid`. In case-1 the safety hook refused one block with example credentials, and the agent then ran lint and tests without them. The rule now looks at whether the check ran at all. It is the same for both agents.

**Corrected after the third run:** in case-3 the agent wrote a log file into the folder around its copy. The script took that for the copy of another case and reported `invalid`. Only other folders count now.
