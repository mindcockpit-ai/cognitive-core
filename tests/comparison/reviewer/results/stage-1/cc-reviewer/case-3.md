# Review: OK, with remarks

0 error, 1 warning, 2 info, 3 positive, 0 unconfirmed

## Findings

- **warning** `core/skills/project-board/SKILL.md:635` The move recipe still checks the transition by column name against a matrix of default names, although `board status` now returns `status_key` for renamed columns. On a board renamed via `CC_GITHUB_STATUS_MAP` (e.g. `testing=QA`), the current column matches no entry in the matrix. [unverified]
  Fix: For GitHub, read `.status_key` and validate the transition by canonical keys against `TARGET_KEY`, keeping column names for providers that return no `status_key` (also in the `.claude/` copy).
- **info** `core/skills/project-board/providers/github.sh:392` The stale-ID hint is appended to every `item-edit` failure, including auth, network and rate-limit errors. The user is then pointed to `setup.sh --sync` for a problem it does not address. [unverified]
  Fix: Append the hint only when gh's message indicates an unknown ID, field or option.
- **info** `core/skills/project-board/providers/github.sh:572` When the Done move in `board approve` fails at `item-edit`, the inner `_gh` already prints the stale-ID hint with `setup.sh --check`. The outer message then repeats the same advice. [unverified]
  Rule: **Parsimony Principle** — prefer the simplest solution that meets requirements. Every agent, tool, hook response, and architectural choice must justify its complexity. Essential complexity is respected; accidental complexity is eliminated. Exception: security layers use defense-in-depth (parsimony within layers, not across). (CLAUDE.md:54)
  Fix: Keep one of the two hints for this path.

## Done well

- The key is derived with the existing shared helpers, and an unmapped column name becomes `null` instead of being passed through as a key.
- A negative test checks that a failed lookup does not show the stale-ID hint.
- The `status_key` tests cover a default column, a renamed column, a column without a key and an item without a status, and the suite passes.

## Not checked

- the AI would need core/skills/project-board/providers/github.sh: To check whether other board writes (sprint assign, board add) also use conf IDs and should carry the hint.
- the AI would need core/skills/project-board/setup.sh: To confirm that the `--check` and `--sync` options named in the new messages exist.
- other tests: 29 without a visible link to the change
- RELATE: not searched, too large: docs/screenshots/framework-health.png, docs/screenshots/landing-full.png; 7 more of kind definition left out; 11 more of kind caller left out

Judged by: claude, claude-sonnet-5-6
