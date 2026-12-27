## Code review: `change` vs `main` (57e0c41)

**Verdict: fix finding 1 before merging.** The `localId` fix is correct. The new ADF pass-through skips the existing link safety check.

### Findings

| # | File:Line | Severity | Issue | Source |
|---|-----------|----------|-------|--------|
| 1 | `core/skills/project-board/providers/jira.sh:176-183` | warning | ADF input skips the `javascript:`/`data:` link filter | verified: run; documented: defense-in-depth (CLAUDE.md rule 9) |
| 2 | same block | info | A document with no `version` is passed through | verified: run |
| 3 | same block | nit | Very deeply nested input now crashes the converter | verified: run |
| 4 | `jira.sh:90-98` | nit | The header comment doesn't mention that ADF input is accepted | verified: inspection |

The `.claude/` copy is identical, so each finding applies to both files.

**1. Unsafe links get through.** `parse_inline` rewrites unsafe URLs to `#`, but the pass-through exits before reaching it. An ADF body with a link to `javascript:alert(1)` came out unchanged. It matters if a comment or issue body can come from untrusted text. I didn't check whether Jira itself rejects such links.

Suggested fix, placed above the pass-through (it uses only single quotes, so it is safe inside `python3 -c "..."`):

```python
def safe_url(url):
    return url if url.strip().startswith(('http://', 'https://', 'mailto:', '#', '/')) else '#'

def sanitize(node):
    if isinstance(node, list):
        for child in node:
            sanitize(child)
    elif isinstance(node, dict):
        attrs = node.get('attrs')
        if isinstance(attrs, dict):
            for key in ('href', 'url'):
                if key in attrs:
                    attrs[key] = safe_url(str(attrs[key]))
        for child in node.values():
            sanitize(child)
```

Call `sanitize(parsed)` before printing, use `safe_url` in `parse_inline` too, and add a test with an unsafe link in ADF input.

**2. Missing `version`.** `{"type":"doc","content":[]}` is forwarded as is. I expect Jira to reject it, but didn't test that. Adding `parsed.get('version') == 1` to the condition would treat it as text, as before.

**3. Deep nesting.** An input of 100,000 `[` characters raises `RecursionError`, which `except ValueError` doesn't catch. This is unlikely in practice; `except (ValueError, RecursionError)` fixes it.

### What's done well
- Full UUIDs replace the truncated 12-character IDs.
- The pass-through only matches a top-level object with `type: doc` and a `content` list, so other JSON is still treated as text.
- Tests T26–T28 cover ID format and uniqueness, pass-through and non-ADF JSON.
- Both copies of `jira.sh` were updated together, and the commit message follows the convention.

### Checks
- **Lint:** passes on `jira.sh` and the test file.
- **Provider tests (suite 14):** 225 of 225 pass.
- **All suites:** `run-all.sh` hit my 10-minute limit, so I ran the last suites (29–33) separately. The only two failures are in `17-agent-health.sh`: "no agents: returns empty" and "auto_kill=false: no output without agents".
- **Those two failures:** they look unrelated to this change. The tests depend on which processes are running on this machine, and session start warned of two long-running Claude processes. I didn't run them on `main` to confirm it.

CLAUDE.md requires all suites to pass before a commit, so rerun suite 17 on a clean machine or in CI.
