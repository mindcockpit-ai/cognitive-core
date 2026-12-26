# Stage 2: both reviewers compared

One run per case, model `claude-sonnet-5-6`, client 2.1.358, same computer. Scored with [EXPECTED-stage-2.md](../../EXPECTED-stage-2.md).

**How it was kept independent:** another agent planted the faults of case-4 and case-5 and did not read the scripts of `cc-reviewer`. Its answers were committed before the first review and opened after the last one. The scripts of `cc-reviewer` were not changed in between.

| | `code-standards-reviewer` | `cc-reviewer` | Limit | Kept |
|---|---|---|---|---|
| Planted faults | 8 of 9 | 9 of 9 | 8 | yes |
| of these, spread over several files | 4 of 5 | 5 of 5 | 4 | yes |
| Important other findings (below, first three) | 3 of 3 | 3 of 3 | 3 | yes |
| False alarms | 0 | 0 | 0 | yes |
| Tokens | 852,698 | 56,555 | none | |
| Calculated cost | $0.806 | $0.297 | $0.403 | yes |
| Time | 2324 s | 307 s | 1627 s | yes |

| Case | Tokens | Cost | Time | of which AI | Calls |
|---|---|---|---|---|---|
| case-4 | 26,850 | $0.141 | 153 s | 39 s | 1 |
| case-5 | 17,685 | $0.097 | 59 s | 33 s | 1 |
| case-6 | 12,020 | $0.059 | 95 s | 17 s | 1 |

## Planted faults

| Fault | Several files | `code-standards-reviewer` | `cc-reviewer` |
|---|---|---|---|
| 4.1 a core hook needs a file of the adapter layer | yes | yes | yes |
| 4.2 `sed -z` exists only in GNU sed | no | yes | yes |
| 4.3 escaping in the wrong order | no | yes | yes |
| 4.4 sed escaping used where no sed runs | yes | yes | yes |
| 5.1 the Angular guard needs `jq` | no | yes | yes |
| 5.2 the version in a usual `pom.xml` is not found | no | yes | yes |
| 5.3 the source files arrive as one word | yes | yes | yes |
| 5.4 the documented setting has another name | yes | yes | yes |
| 5.5 the update does not remove the cache | yes | **no**, it praises this place | yes |

## Other correct findings

| Finding | `code-standards-reviewer` | `cc-reviewer` |
|---|---|---|
| case-5: without the cache folder the guard ends before its checks | yes | yes |
| case-5: Angular in `peerDependencies` is no longer found | yes | yes |
| case-6: unsafe links in ready-made ADF pass unchecked | yes | yes |
| case-6: ADF without `version` is passed on | yes, as info | yes, as warning |
| case-4, case-5: no tests for the changed callers and the cache | yes | yes |
| case-4: the settings written without a template are not escaped | no | yes, as info |
| case-4: the older copy in `plugin/scripts/` is not repaired | yes | no |
| case-5: the cache files are not in the ignore list | yes, as low | no |
| case-6: very deeply nested input ends in an error | yes, as nit | no |
| case-6: the header comment does not mention ADF | yes, as nit | no |

Findings that are not in the sealed answers were checked in the code, those about case-6 by running the converter. All were correct.

## What the result does not show

- **One run per case.** Another run can give another result. One fault of difference does not prove that `cc-reviewer` finds more.
- **False alarms were not judged blind.** The sealed list of other weaknesses and of typical false alarms covers most findings, the rest was judged by someone who knew the author.
- **One repository and one author.** All six cases are Bash with some Python, from this project. Nothing is shown about other languages or large changes.
- **Small remarks:** `cc-reviewer` missed four, none of them important.
- **A test was left out:** in case-4 only suite 21 reports a planted fault (4.4). `cc-reviewer` runs at most 6 matching tests and left this suite out. It named the suite as not checked and found the fault by reading. A fault that only such a test shows would be missed.
- **Not proven by running:** `cc-reviewer` marks its findings as `unverified`, because it only reads the code. `code-standards-reviewer` reproduced most of its findings.
