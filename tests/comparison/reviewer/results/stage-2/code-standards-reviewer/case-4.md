## Review: `fix(install): escape config values used as sed replacements`

**Verdict: request changes. Don't merge.** The bug this is meant to fix (pipes in config values) still breaks `settings.json` generation, and the branch adds two new regressions. `update.sh` ships hooks to installed projects, so the hook problem would reach existing installs.

### Critical

| # | File:Line | Issue | Source |
|---|-----------|-------|--------|
| 1 | `adapters/claude/adapter.sh:39` | Escaping is applied in the wrong order, so `\|\|` makes `sed` fail | verified: ran the same composition |
| 2 | `core/hooks/setup-env.sh:92` (and `.claude/hooks/` copy) | Hook sources a file that installed projects don't have | verified: code inspection |
| 3 | `adapters/claude/adapter.sh:127-128` | Generated `CLAUDE.md` gets sed escapes written into it | verified: suite 21 fails |
| 4 | `adapters/_adapter-lib.sh:140` | `sed -z` is GNU-only | documented: CLAUDE.md requires macOS + Linux |

**1. Wrong escaping order.** `_template_value` sed-escapes first, then JSON-escapes, which doubles the sed backslashes. Results:

| Input | Result |
|-------|--------|
| `a \|\| b` | `sed: unknown option to 's'` |
| `a && b` | `a \{{X}}\{{X}} b` (the placeholder gets pasted in) |
| `say "hi"` | `say "hi"`, with the quotes not JSON-escaped |
| `./mvnw -q` | `.\/mvnw -q` (valid JSON, but only by luck) |

- `sed` parses every `-e` before it runs, so a pipe in the lint or test command fails the whole call, even though the template only uses the project name and agent-teams values.
- The spring-boot and struts-jsp packs ship commands containing `||`.
- The `>` redirect empties `settings.json` before `sed` fails, and `install.sh` runs with `set -e`. An existing file would be lost and the install would stop (inferred from shell semantics).
- A project name such as `R&D` or one containing `"` would produce invalid JSON.

Fix by swapping the order: `_sed_escape_replacement "$(_json_escape_value "$1")"`. `_json_escape_value` also needs to handle newlines and tabs.

**2. Broken SessionStart hook.** From `<project>/.claude/hooks/`, `../../adapters/_adapter-lib.sh` resolves to `<project>/adapters/`, and I found nothing in the installer that copies it there.
- It triggers whenever `CC_ENV_VARS` and `CLAUDE_ENV_FILE` are set. The python, node, react and perl packs all set `CC_ENV_VARS`.
- Under `set -e` the hook exits there, so the environment variables aren't written and **the integrity verification after it never runs**.
- If a project happens to have its own file at that path, the hook executes it.
- It works inside this repo only because `adapters/` exists at the root.

Fix by escaping inline, with no `source`:
```bash
_esc_project_dir=$(printf '%s' "$CC_PROJECT_DIR" | sed 's/[\\&|]/\\&/g')
```

**3. Corrupted `CLAUDE.md`.** These values go into a heredoc, not into `sed`, so `bash tests/run-all.sh` appears as `bash tests\/run-all.sh`. Only the pipe needs escaping:
```bash
_cell_test=${CC_TEST_COMMAND//|/\\|}
_cell_lint=${CC_LINT_COMMAND//|/\\|}
```

**4. Portability.** BSD `sed` rejects `-z`, so the helper would fail on macOS (not tested on a Mac). This should work on both, though I haven't run it:
```bash
printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g' -e '$!s/$/\\/'
```
`/` doesn't need escaping when `|` is the delimiter. The existing test that expects `\/` would need updating.

### Recommendations
- **Test the callers** (inferred). The new tests check `_sed_escape_replacement` alone. Add cases that:
  - generate `settings.json` with `||`, `&` and `"`, then parse it as JSON;
  - run `setup-env.sh` from an installed layout with `CC_ENV_VARS` set.
- **Related gap, already there before this branch:** `plugin/scripts/setup-env.sh:14` still substitutes `CC_PROJECT_DIR` unescaped.

### Checks run
- **Lint:** the five modified source and test files I linted all pass.
- **Suite 09:** 45/45 pass.
- **Suite 21:** 12 pass, 1 fails (the Claude `CLAUDE.md` snapshot, from finding 3). Fix the code rather than updating that baseline.
- **Full `run-all.sh`:** timed out at 10 minutes, so there's no full-suite result. CLAUDE.md requires all suites to pass before commit.
- **Not run:** a script reproducing the install and hook cases in temp directories was denied permission. Finding 2 therefore rests on reading the code.

### Done well
- The commit message follows the `type(scope): subject` format.
- The `install.sh` `.env.template` substitution is now escaped.
- The hook change is identical in `core/` and `.claude/`.

### Action items, in order
1. Fix the hook (2).
2. Fix the escaping order (1).
3. Fix the `CLAUDE.md` cells (3).
4. Replace `sed -z` (4).
5. Add the caller tests and get a complete `run-all.sh` pass.
