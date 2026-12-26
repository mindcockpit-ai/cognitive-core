## Review: `feat(hooks)` guard against credentials in git remote URLs

**Verdict: request changes.** There are two blocking defects: the session audit prints the secret it finds, and new installs never receive the hook file.

### Critical

**1. The SessionStart audit leaks the credential** (`core/hooks/validate-git-remote-secret.sh:66`, verified by code inspection and ShellCheck SC2329)

`findings` includes the raw `${url}`, which goes into `additionalContext`. A token that was only in `.git/config` then reaches the model context and possibly the session transcripts. `_cc_redact` was written to prevent this (line 33), but nothing calls it.

```bash
findings="${findings}  - remote '${name}': $(printf '%s' "$url" | _cc_redact)"$'\n'
```

The same fix is needed in the `.claude/hooks/` and `plugin/scripts/` copies. Add a test asserting that the secret is absent from the output.

**2. The installer doesn't copy the hook** (`install.sh:273`, verified)

`settings.json.tmpl` now references the script unconditionally, but `install.sh` only copies hooks listed in `CC_HOOKS`, and this one isn't in the default. A default install therefore points at a missing file, so you get hook errors and no protection.

- Add it to the `install.sh` default, `cognitive-core.conf`, `cognitive-core.conf.example` and `docs/CONFIGURATION.md`.
- Existing installs won't get it through `update.sh`: their `CC_HOOKS` lacks it, and `settings.json` is user-managed. Document the opt-in steps.

### Warnings

**3. False positives** (line 46, observed)

The hook blocked my own command, which was writing a test script that contained example URLs. It checks for `git`, a verb and a credential anywhere in the command, not necessarily together. By the same logic, it should also deny a commit message that mentions `clone` and an example `user:pass@` URL. Match the verb and URL within one `git` command segment.

**4. Likely bypasses** (lines 24-25 and 46, inferred from the regexes, not run)

| Input | Why it gets through |
|---|---|
| `git config --add remote.origin.url …` | `config` must be directly followed by `remote.` |
| `git config url.<cred-url>.insteadOf …` | verb not listed |
| `git submodule add …`, `git ls-remote …` | verbs not listed |
| `https://<token>@host` with a non-GitHub token (e.g. `glpat-`) | there is no `:`, and no token pattern matches |
| `ghu_` and `ghr_` tokens without a `:` | `TOKEN_RE` only covers `gh[ops]_` |

`_cc_redact` covers `ghu_` but detection doesn't, so align the two.

**5. `\s` in a regex** (line 46, documented: CLAUDE.md POSIX ERE rule)

Change `config\s+remote\.` to `config[[:space:]]+remote\.`.

**6. Missing tests** (`tests/suites/06-security-hooks.sh`, verified)

All six new tests cover PreToolUse. Nothing covers the SessionStart audit, which is how finding 1 passed. Add cases for a dirty remote, a clean remote, redaction and the bypasses above.

### Info
- Without `jq`, `_cc_json_session_context` in `_lib.sh` appears to turn newlines into bare backslashes, which makes invalid JSON. The helper predates this branch, but this hook passes it multi-line text (inferred).

### What's good
- The script has `set -euo pipefail`, uses the `_lib.sh` helpers and has a clear header.
- The deny message tells the user how to fix the problem and to rotate the token.
- The three copies of the hook are identical.

### Checks run
- `bash -n` passed on the three hook copies and the test file.
- Suite 06 passed (99 of 99).
- ShellCheck on the core hook reported only the unused `_cc_redact`.
- I did **not** run the full `tests/run-all.sh`, which CLAUDE.md requires before commit.

### Action items
1. Redact the audit output and test it.
2. Register the hook in the installer, config files and docs.
3. Tighten command matching to fix the false positives and bypasses.
4. Replace `\s`, then run the full test suite.
