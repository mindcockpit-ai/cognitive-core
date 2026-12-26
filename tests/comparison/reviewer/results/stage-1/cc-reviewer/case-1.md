# Review: changes needed

2 error, 7 warning, 1 info, 2 positive, 0 unconfirmed

## Findings

- **error** `core/hooks/validate-git-remote-secret.sh:64` The audit puts the raw remote URL, token included, into additionalContext, so the secret reaches the model context and transcript. `_cc_redact` is defined for this purpose but never called. [unverified]
  Fix: Append `$(printf '%s' "$url" | _cc_redact)` instead of `${url}`, also in the two identical copies.
- **error** `install.sh` The settings template now calls validate-git-remote-secret.sh, but the default CC_HOOKS list does not include it, and existing configs cannot list it yet. Unless the installer or updater adds it some other way (not visible here), installations get a hook entry pointing to a missing file on every startup and Bash call, or never get the guard. [unverified]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: Add the hook to the default CC_HOOKS, handle existing configurations in update.sh, and test that every hook wired in the generated settings is installed.
- **warning** `README.md` The new hook is not added to the hook tables and lists in README.md, core/templates/CLAUDE.md.tmpl or the security-baseline skill, so users are not told it exists. [unverified]
  Fix: Document the hook in these places and update the hook count in ROADMAP.md.
- **warning** `core/hooks/validate-git-remote-secret.sh:24` TOKEN_RE omits `ghu_` (which `_cc_redact` covers) and `ghr_`, so `https://ghu_...@github.com` without a colon is neither denied nor reported. [unverified]
  Fix: Use `gh[oprsu]_` in both the detection and the redaction patterns.
- **warning** `core/hooks/validate-git-remote-secret.sh:40` Without jq, the fallback parser cuts the command at the first escaped quote, so `git clone "https://user:secret@host/r"` is seen as `git clone \` and allowed. [unverified]
  Fix: Make the fallback handle escaped quotes, or check the raw input for credential patterns when jq is missing.
- **warning** `core/hooks/validate-git-remote-secret.sh:46` The pattern uses `\s`, which the project forbids for macOS and Linux compatibility, and the header on line 13 claims it is not used. [unverified]
  Rule: POSIX ERE for regex (no `\s`, `\b`, `\w`) — macOS + Linux compatibility (CLAUDE.md:59)
  Fix: Replace `\s+` with `[[:space:]]+`.
- **warning** `core/hooks/validate-git-remote-secret.sh:46` Commands that also store or use a credential URL pass unchecked, for example `git submodule add`, `git ls-remote`, `git config --add remote.origin.url ...` and `git config url.<credential-url>.insteadOf`. [unverified]
  Fix: Extend the subcommand pattern to these forms (allowing options between `config` and the key) and add deny tests.
- **warning** `core/hooks/validate-git-remote-secret.sh:71` The message is multi-line, and without jq the helper's `tr '\n' '\\n'` turns each newline into a lone backslash. The result is invalid JSON, so the warning is lost. [unverified]
  Fix: Fix newline escaping in `_cc_json_session_context`, or pass a single-line message.
- **warning** `tests/suites/06-security-hooks.sh` The SessionStart audit mode has no test, so the unredacted token output passes the green suite. The `config remote.` branch is also untested. [tool result]
  Fix: Add a test with a temporary repository holding a credential remote that asserts a warning is emitted without the secret, plus a `git config remote.` deny test.
- **info** `core/hooks/validate-git-remote-secret.sh:47` The whole command string is searched, so harmless commands are denied, such as a `git commit` whose message mentions `x-access-token:` and the word push, or a `git pull` chained with an unrelated authenticated curl. [unverified]
  Fix: Match the credential only in URL arguments of the relevant git subcommand.

## Done well

- The deny reason uses the shared helper, does not echo the secret, and tells the user what to do instead, including rotating the token.
- The PreToolUse tests cover both denial and allowed cases, including a non-git command containing a token.

## Not checked

- the AI would need install.sh: To see whether hooks are copied only according to CC_HOOKS.
- the AI would need adapters/claude/adapter.sh: To see whether settings generation drops entries for hooks that are not installed.
- the AI would need update.sh: To see whether existing installations receive the new hook.
- other tests: 21 without a visible link to the change
- RELATE: not searched, too large: docs/screenshots/framework-health.png, docs/screenshots/landing-full.png; 18 more of kind not_listed left out; 18 more of kind document left out

Judged by: claude, claude-sonnet-5-6
