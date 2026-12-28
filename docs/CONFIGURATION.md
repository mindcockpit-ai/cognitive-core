# Configuration Reference

All configuration lives in a single `cognitive-core.conf` file using shell syntax. Hooks source this file at runtime via `_cc_load_config`. The installer creates this file interactively if it does not exist.

## Config File Location

Resolution order (first match wins):

1. `$PROJECT_ROOT/cognitive-core.conf`
2. `$PROJECT_ROOT/.claude/cognitive-core.conf`
3. `$HOME/.cognitive-core/defaults.conf`

## Variable Reference

### Project Identity

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_PROJECT_NAME` | string | Directory basename | Project name used in metrics, manifests, and generated files |
| `CC_PROJECT_DESCRIPTION` | string | `"A software project"` | Brief project description |
| `CC_ORG` | string | Git user.name | Organization or owner name |

### Language & Stack

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_LANGUAGE` | enum | `"python"` | Primary language. Options: `perl`, `python`, `node`, `java`, `go`, `rust`, `csharp` |
| `CC_LINT_EXTENSIONS` | string | Varies by language | Space-separated file extensions to lint (include dots, e.g., `".py .pyi"`) |
| `CC_LINT_COMMAND` | string | Varies by language | Lint command template. `$1` is replaced with the file path |
| `CC_FORMAT_COMMAND` | string | `""` | Format check command template (optional). `$1` is replaced with the file path |
| `CC_TEST_COMMAND` | string | Varies by language | Test runner command (e.g., `"pytest"`, `"prove -l t/"`) |
| `CC_TEST_PATTERN` | string | Varies by language | Glob pattern for test files |

Language defaults set by `install.sh`:

| Language | Lint | Test | Extensions |
|----------|------|------|------------|
| perl | `perlcritic $1` | `prove -l t/` | `.pl .pm .t` |
| python | `ruff check $1` | `pytest` | `.py .pyi` |
| node | `eslint $1` | `npm test` | `.js .ts .tsx` |
| java | `checkstyle $1` | `mvn test` | `.java` |
| go | `golangci-lint run $1` | `go test ./...` | `.go` |
| rust | `cargo clippy -- -D warnings` | `cargo test` | `.rs` |
| csharp | `dotnet format --verify-no-changes` | `dotnet test` | `.cs` |

### Database

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_DATABASE` | enum | `"none"` | Database type. Options: `oracle`, `postgresql`, `mysql`, `sqlite`, `none` |

Database packs add additional variables when installed (e.g., `CC_DB_PORT`, `CC_DB_IN_CLAUSE_LIMIT`, `CC_DB_DATE_FORMAT`).

### Environment Setup

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_ENV_VARS` | multiline string | `""` | Newline-separated `KEY=VALUE` pairs set on session start. Use `${PROJECT_DIR}` for the project root path |

Example:
```bash
CC_ENV_VARS="
PYTHONPATH=${PROJECT_DIR}/src:${PYTHONPATH:-}
DATABASE_URL=sqlite:///dev.db
"
```

### Architecture

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_ARCHITECTURE` | enum | `"ddd"` | Architecture pattern. Options: `ddd`, `mvc`, `clean`, `hexagonal`, `layered`, `none` |
| `CC_SRC_ROOT` | string | `"src"` | Source code root directory (relative to project root) |
| `CC_TEST_ROOT` | string | `"tests"` | Test code root directory (relative to project root) |

### Agents

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_AGENTS` | string | `"coordinator reviewer architect tester researcher"` | Space-separated agent names to install. Options: `coordinator`, `reviewer`, `architect`, `tester`, `researcher`, `database`, `security`, `updater` |
| `CC_COORDINATOR_MODEL` | enum | `"opus"` | Model for the coordinator agent. Options: `opus`, `sonnet` |
| `CC_SPECIALIST_MODEL` | enum | `"sonnet"` | Model for specialist agents. Options: `opus`, `sonnet` |

### Skills

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_SKILLS` | string | `"session-resume code-review pre-commit fitness project-status"` | Space-separated skill names to install |

Available skills: `session-resume`, `session-sync`, `code-review`, `pre-commit`, `fitness`, `project-status`, `workflow-analysis`, `test-scaffold`, `tech-intel`, `security-baseline`, `secrets-setup`, `skill-sync`, `project-board`, `workspace-monitor`, `acceptance-verification`, `ctf-pentesting`, `delegate`, `cc-review`

### Final Review

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_REVIEWER` | enum | `"code-standards-reviewer"` | Final reviewer before a merge. Options: `code-standards-reviewer`, `cc-reviewer` (skill `/cc-review`, needs `cc-review` in `CC_SKILLS` and the client `claude`) |
| `CC_REVIEW_MODEL` | string | tested default | Full model id for `/cc-review` |
| `CC_REVIEW_BUDGET` | number | `"2"` | Limit per review in USD, at most 20 |
| `CC_REVIEW_PACKAGE_KB` | number | `"80"` | Size limit of a package for one AI call, 40 to 150. A file that does not fit is not reviewed; `/cc-review` names it before the first call, with the value that is enough. Above 150 a person has to read it |
| `CC_REVIEW_RUN_TOOLS` | bool | `"false"` | Let `/cc-review` run lint and tests of the branch. They run with your rights and network |

The four `CC_REVIEW_*` settings and `CC_DELEGATE_DENY` are read from the main branch, so a change cannot weaken its own review. Projects whose `CLAUDE.md` still names `code-standards-reviewer` as mandatory hear about another reviewer at session start (Claude Code only; on other platforms edit the line by hand).

### Hooks

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_HOOKS` | string | `"setup-env compact-reminder validate-bash validate-read validate-fetch validate-write post-edit-lint notify-complete"` | Space-separated hook names to enable |

Available hooks: `setup-env`, `compact-reminder`, `validate-bash`, `validate-git-remote-secret`, `validate-read`, `validate-write`, `validate-fetch`, `post-edit-lint`, `validate-reply-links`, `notify-complete`

`validate-reply-links` (Stop) blocks the end of a turn while the final reply contains a bare GitHub reference (`#123`, `Repo#123`, `owner/repo#123`) outside a Markdown link, and asks for fully qualified `[owner/repo#N](url)` links. A bare `#N` names no repo: the suggestion uses the project repo (`CC_GITHUB_REPO`, else the `origin` remote) and tells the model to use the owning repo if the issue belongs elsewhere. `Repo#N` of another repo gets an `<owner>/Repo#N` template to fill in. Code, URLs, colours and existing links are ignored; the second pass (`stop_hook_active`) never blocks. Hooks cannot rewrite displayed text, so the blocked reply stays visible and the corrected one follows. `settings.json` is user-managed after install: in existing projects add the hook to `CC_HOOKS`, run `update.sh`, then add `{"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/validate-reply-links.sh"}` to the `Stop` hooks in `.claude/settings.json` yourself.

`validate-git-remote-secret` blocks git commands that would store a token or `user:secret@` in a remote URL (`remote add/set-url`, `clone`, `push/fetch/pull`, `ls-remote`, `submodule add/set-url`, and `config` writes to `remote.*`, `url.*` (`insteadOf`), `submodule.*` or `branch.*`). It checks each command of a `&&`/`;`/`|` chain separately and fails closed, so a commit message that itself contains such a URL is refused too. At session start it warns, redacted, when a configured remote or `.gitmodules` of the project carries a credential. Both are logged to `security.log`. Writes to `.git/config` through file tools or `sed` are not covered; pair it with server-side secret scanning.

### Compact Rules

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_COMPACT_RULES` | multiline string | Generic rules | Critical rules re-injected after context compaction. These are your project's "golden rules" that must survive compaction |

Example:
```bash
CC_COMPACT_RULES="
1. Always use type hints in function signatures
2. Use parameterized queries for all database operations
3. Follow the architecture pattern defined in CLAUDE.md
4. Git commits: type(scope): subject format, no AI references
5. Run lint before every commit
"
```

### Safety Rules

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_BLOCKED_PATTERNS` | string | `""` | Space-separated regex patterns for additional bash commands to block (beyond built-in safety rules) |

### Git

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_MAIN_BRANCH` | string | `"main"` | Main branch name (used by safety guard to block force pushes) |
| `CC_COMMIT_FORMAT` | enum | `"conventional"` | Commit message format. Options: `conventional`, `freeform` |
| `CC_COMMIT_SCOPES` | string | `"api ui db auth core"` | Space-separated valid commit scopes (for documentation) |

### CI/CD

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_ENABLE_CICD` | bool | `"true"` | Install CI/CD pipeline files |
| `CC_RUNNER_TYPE` | enum | `"self-hosted"` | Runner type. Options: `self-hosted`, `github-hosted` |
| `CC_MONITORING` | bool | `"true"` | Install the monitoring stack (Prometheus, Grafana, Alertmanager) |
| `CC_FITNESS_LINT` | int | `60` | Minimum fitness score for the lint gate (percentage) |
| `CC_FITNESS_COMMIT` | int | `80` | Minimum fitness score for the commit gate |
| `CC_FITNESS_TEST` | int | `85` | Minimum fitness score for the test gate |
| `CC_FITNESS_MERGE` | int | `90` | Minimum fitness score for the merge gate |
| `CC_FITNESS_DEPLOY` | int | `95` | Minimum fitness score for the deploy gate |

### Horizontal Scaling

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_RUNNER_NODES` | int | `1` | Number of runner VPS nodes |
| `CC_RUNNER_LABELS` | string | `"self-hosted,linux,docker"` | Comma-separated runner labels for GitHub Actions |

### Experimental

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_AGENT_TEAMS` | bool | `"false"` | Enable agent team coordination features |
| `CC_MCP_SERVERS` | string | `"context7"` | Space-separated MCP servers to configure |

### Framework Synchronization

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_UPDATE_AUTO_CHECK` | bool | `"true"` | Enable automatic update checking at session start |
| `CC_UPDATE_CHECK_INTERVAL` | int | `7` | Days between automatic update checks |
| `CC_SKILL_AUTO_UPDATE` | bool | `"false"` | Auto-apply safe updates without prompting (only unmodified files) |
| `CC_SKILL_UPDATE_SOURCES` | string | `"core"` | Sources to check: `core`, `language-packs`, `database-packs` |
| `CC_LOCAL_OVERRIDES` | string | `""` | Framework files the project owns. Space separated paths relative to the install dir (`.claude/` or `.cognitive-core/`), a trailing `/` marks a directory, a file may carry a sha256 pin: `"skills/my-skill/ hooks/validate-write.sh@<sha256>"`. Listed files are not reported as drift at session start and are never overwritten or pruned by `update.sh`. Read from the conf only, never from the environment |

Security relevant hooks (`validate-*`, `setup-env.sh` and `_`-prefixed hook libraries) can only be
overridden with a pin, and the override holds only while the file matches it. If the file changes
again, drift is reported as usual. `update.sh` prints the pin for the current content when it finds
an unpinned entry. Every honoured hook override is logged to `security.log`.

`update.sh` also adds files the framework added to a selected, installed skill since it was
installed (for example `project-board/providers/`), with their mode. A file deleted from such a
skill comes back on the next update; list it, or its directory, in `CC_LOCAL_OVERRIDES` to keep it
deleted. Nothing is written when the skill directory, or `skills/` itself, is a symlink.

The managed workflows (marked `# cc-managed:`) are recorded in the manifest: the board workflows
`.github/workflows/project-board-automation.yml` and `project-board-reconcile.yml`, and the CI workflows
`lint.yml` and `evolutionary-cicd.yml`. `update.sh` replaces them while unchanged, keeps your edits, and
never touches one listed in `CC_LOCAL_OVERRIDES` (`.github/workflows/<file>`). A removed CI workflow is
not added back. Older copies without the marker:

- board workflow: replaced only while it is the unconfigured template (`PROJECT_ID: "PVT_xxx"`); a
  configured one is reported with the migration steps.
- CI workflow: replaced only when it is byte-identical to a shipped version
  (`cicd/legacy-workflows.sha256`), i.e. never edited. Any other copy is kept and reported as
  `LEGACY` with a `diff` and `cp` command; a copy that still uses the single `RUNNER_LABEL` form is
  flagged because it runs pull-request jobs on the trusted runner
  ([trust levels](CICD_GUIDE.md#trust-levels-pr-vs-trusted-runners)). List it in
  `CC_LOCAL_OVERRIDES` to keep it as your own.

`update.sh --prune` removes installed agents, skills and hooks that are no longer selected in
`CC_AGENTS`, `CC_SKILLS` and `CC_HOOKS`. Add `--dry-run` to list them without changing anything.
Prune refuses to run without a project conf that sets all three lists, and when the install dir or
its `agents/`, `skills/` or `hooks/` folder is a symlink. Only components with a framework source
are removed. These are kept:

- local components, listed overrides and skills with an overridden file
- `_` prefixed hook libraries and language or database pack skills
- components modified since install (reported as `KEPT (modified since install)`)
- hooks still wired in `.claude/settings.json` or `.claude/settings.local.json`

Adapters that list agents in generated files (`.aider.conf.yml`, `CONVENTIONS.md`,
`.devoxxgenie.yaml`, `DEVOXXGENIE.md`, `.github/copilot-instructions.md`) drop the pruned entries.

### Context Management

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `CC_ENABLE_CLEANUP_CRON` | bool | `"true"` | Enable weekly context cleanup cron job |
| `CC_SESSION_DOCS_DIR` | string | `"docs"` | Directory for session documentation (relative to project root) |
| `CC_SESSION_MAX_AGE_DAYS` | int | `30` | Maximum age in days before session docs are auto-archived |

## Usage in Hooks

All hooks source the config via the shared library:

```bash
source "${SCRIPT_DIR}/_lib.sh"
_cc_load_config

# Now all CC_* variables are available
echo "$CC_PROJECT_NAME"
echo "$CC_LANGUAGE"
```

## Overriding at Runtime

Since the config uses shell syntax, environment variables take precedence when exported before a session:

```bash
CC_MAIN_BRANCH=develop claude
```

However, because `_cc_load_config` sources the file (which uses assignment, not `export`), the file values will overwrite environment variables. To override reliably, set the variable after sourcing, or modify the config file.
