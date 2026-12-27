# Review: changes needed

4 error, 1 warning, 2 info, 2 positive, 0 unconfirmed

## Findings

- **error** `adapters/_adapter-lib.sh:140` `sed -z` is GNU-only and fails with the BSD sed on macOS. Direct assignments then abort install.sh, CLAUDE.md generation and the hook, while _template_value swallows the failure and writes empty values into settings.json. [unverified]
  Rule: POSIX ERE for regex (no `\s`, `\b`, `\w`) — macOS + Linux compatibility (CLAUDE.md:59)
  Fix: Replace newlines portably, for example with bash parameter expansion or awk.
- **error** `adapters/claude/adapter.sh:39` The order is reversed: JSON escaping doubles the sed backslashes, so `\|` becomes `\\|` and the bare pipe ends the s command (install fails), and `&` inserts the matched placeholder. A double quote becomes `\"`, which sed reduces to `"`, giving invalid settings.json. [unverified]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: JSON-escape first and sed-escape the result: _sed_escape_replacement "$(_json_escape_value "$1")".
- **error** `adapters/claude/adapter.sh:127` These values go into a heredoc, not into sed, so the sed backslashes stay in CLAUDE.md. A command such as `bash tests/run-all.sh` is shown as `bash tests\/run-all.sh` inside the code span, and `&` as `\&`. [unverified]
  Fix: Escape only the pipe for the table cell, for example ${CC_TEST_COMMAND//|/\\|}, and do the same for the lint command.
- **error** `core/hooks/setup-env.sh:92` In an installed project the hook lives in .claude/hooks or .cognitive-core/hooks, so this resolves to <project>/adapters/, which the installer does not provide. With CLAUDE_ENV_FILE and CC_ENV_VARS set, the SessionStart hook fails here, so the env vars and the later integrity check are lost, or it sources an unrelated project file of that name. [unverified]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: Put the escaping helper in core/hooks/_lib.sh (or escape inline in the hook) and apply the same change to .claude/hooks/setup-env.sh.
- **warning** `tests/suites/09-adapter-interface.sh` The new tests cover only _sed_escape_replacement on its own, not the generated settings.json or CLAUDE.md, nor setup-env.sh with CC_ENV_VARS in an installed layout. The suites that ran therefore pass despite these defects, and the snapshot regression suite was not run. [tool result]
  Fix: Add tests that generate settings.json and CLAUDE.md from values containing | & / " and check the parsed result, and run the installed hook with CLAUDE_ENV_FILE and CC_ENV_VARS set.
- **info** `adapters/_adapter-lib.sh:140` Escaping `/` is unnecessary because every caller uses `|` as the sed delimiter. It only adds stray backslashes wherever the output is not consumed directly by sed. [unverified]
  Rule: **Parsimony Principle** — prefer the simplest solution that meets requirements. Every agent, tool, hook response, and architectural choice must justify its complexity. Essential complexity is respected; accidental complexity is eliminated. Exception: security layers use defense-in-depth (parsimony within layers, not across). (CLAUDE.md:54)
  Fix: Remove `/` from the bracket expression and adjust the test expectation.
- **info** `adapters/claude/adapter.sh:72` The fallback branch used when the template is missing still writes the lint and test commands into JSON without escaping. A command containing a double quote or backslash yields invalid settings.json. [unverified]
  Fix: Pass these two values through _json_escape_value in the fallback too.

## Done well

- The project name is escaped once and reused in both the GNU and BSD `sed -i` variants, so characters such as & or | no longer corrupt the replacement where the helper runs.
- The test feeds the escaped value through a real sed substitution with a realistic command containing pipes and slashes, not just a string comparison.

## Not checked

- other tests: matching, but over the limit of 6: tests/suites/10-aider-adapter.sh, tests/suites/11-intellij-adapter.sh, tests/suites/18-vscode-adapter.sh, tests/suites/05-update-flow.sh, tests/suites/15-gitignore-policy.sh, tests/suites/21-snapshot-regression.sh, tests/suites/27-update-skill-files.sh, tests/suites/30-board-automation.sh, tests/suites/29-self-install-parity.sh; 17 without a visible link to the change
- RELATE: not searched, too large: docs/screenshots/framework-health.png, docs/screenshots/landing-full.png; 14 more of kind caller left out; 8 more of kind test left out; 38 more of kind document left out

Judged by: claude, claude-sonnet-5-6
