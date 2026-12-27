## Review: `change` vs `main` (commit 912ec57)

**Verdict: approve with comments.** I found nothing that blocks the merge. The change adds `status_key` to GitHub's `board status` and a stale-ID hint to failed `item-edit` calls. The two warnings below are gaps in what it covers.

**Checks**
- **Tests:** all suites passed with no failures. `run-all.sh` hit my time limit during suite 21, so I ran suites 21 onwards one by one. Some tests were skipped, including the bash 3.2 case in suite 31.
- **Lint:** ShellCheck and the project lint script are clean on `github.sh` and suite 31.
- **Copies:** `.claude/skills/project-board` matches `core/`.

### Findings

| # | Location | Severity | Issue | Source |
|---|---|---|---|---|
| 1 | `providers/github.sh:388-389` | warning | A stale `CC_PROJECT_ID` gets no hint | verified: code reading |
| 2 | `SKILL.md`, move, close and cancel recipes | warning (mostly pre-existing) | Recipes still compare column names, not `status_key` | verified: code reading |
| 3 | `providers/github.sh:392` | info | The hint is added to every `item-edit` failure | verified: code reading |
| 4 | `providers/github.sh:366-368` | info | `status_key` comes from the column name only | verified: ran the helper |

**1. A stale project ID gets no hint.** `_gh_item` picks the item by matching `project.id` against `CC_PROJECT_ID`. If that ID is stale, nothing matches and `board move` stops with `Issue #N not found on project board`, before it reaches `item-edit`. That is a failed move caused by a stale ID, which the commit sets out to explain.
- **Fix:** add the `setup.sh --check` hint to that message too. `board status` and `board approve` have similar "not found on board" messages.

**2. The recipes don't use the new field.** With `done=Released` in `CC_GITHUB_STATUS_MAP`, `.status` is `Released`:
- **Move:** `[ "$CURRENT" = "Done" ]` is false, so `issue reopen` is skipped. The issue stays closed while its card moves to an active column.
- **Cancel:** the recipe's own "already Done" check doesn't fire. The provider's closure guard should still refuse the close.
- **Fix:** compare `.status_key` with `done` or `canceled`. Jira and YouTrack don't return that field, so the cancel recipe, which all providers share, needs a fallback to `.status`.

**3. The hint can mislead.** A rate limit, 502 or auth error on `item-edit` will also ask about stale IDs. gh's own message comes first and the hint is phrased as a question, so this is acceptable. The new "no hint" test only covers a failed lookup, not a transient `item-edit` failure.

**4. Edge cases in `status_key`:**
- A column renamed without a map entry reports `null`, even if moves work through `CC_STATUS_<KEY>_ID`. This matches what `SKILL.md` says.
- With `done=Released`, a leftover column still named `Done` also reports `done`.
- `_pb_canonical_status` reads Jira and YouTrack maps before the GitHub one. A leftover `CC_JIRA_STATUS_MAP='done=QA'` makes `QA` report `done`, even with `testing=QA` set for GitHub. The helper already behaved this way, but its result now appears in the output.

### Done well
- An unmatched or empty status gives `null` instead of passing the column name through as a key.
- The hint is set per call, so unrelated `gh` errors stay unchanged.
- The new tests cover the default, renamed, unmatched and unset columns, and both hint messages.
- `SKILL.md` now also lists `url`, which the output already had.

### Action items
1. Add the hint to the "not found on board" messages (finding 1).
2. Switch the recipes to `status_key`, here or in a follow-up issue (finding 2).
3. Optionally, give the full script path in the hint (`.claude/skills/project-board/setup.sh`), since `setup.sh` alone is ambiguous in an installed project.
