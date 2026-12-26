## Review: `fix(adapters): MCP server install ships source files only` (`main...HEAD`)

**Request changes.** The VS Code adapter now installs the MCP server into the wrong directory, and can overwrite files in the user's project.

### Findings

| File:Line | Severity | Issue | Source |
|---|---|---|---|
| `adapters/vscode/adapter.sh:157` | **critical** | Wrong install destination | verified: reproduced, suite 18; documented: CLAUDE.md rule 5 |
| `adapters/claude/adapter.sh:209-210` | **warning** | Reports success when the install failed | verified: reproduced |
| `adapters/_adapter-lib.sh:130-133` | **warning** | Failed copies return success | verified: reproduced |
| `tests/suites/09-adapter-interface.sh:105` | **warning** | The new test skips VS Code | verified: code inspection |

**1. VS Code installs to `<project>/mcp-server` (critical)**

The destination changed from `${CC_INSTALL_DIR}/mcp-server` to `${project_dir}/mcp-server`.
- The server is missing from `.cognitive-core/mcp-server/`, where the VS Code config and docs point. Only the empty directories are created there.
- A project with its own `mcp-server/server.py` has it **overwritten**. I put `USER CODE` in that file, ran the adapter's install functions, and it was replaced by the framework's server.

Fix:
```bash
if _adapter_install_mcp_server "${CC_INSTALL_DIR}/mcp-server"; then
    info "Installed MCP server to .cognitive-core/mcp-server/"
fi
```

**2. Claude adapter always says "Installed" (warning)**

`|| true` followed by an unconditional `info` prints success after both return 1 (no server) and return 2 (copy failed). In my run it printed `WARN MCP server not installed`, then `Installed cognitive-core MCP server.`, then registered the server in `.mcp.json` and exited 0. On `main`, a failed `mkdir` or `server.py` copy stopped the install.

Print the message only on success, and decide whether return 2 should stop the install, as it did before.

**3. The helper only detects `mkdir` failures (warning)**

Every `cp` ends in `2>/dev/null || true`, despite the comment saying "2 when the copy fails". I forced the `server.py` copy to fail and got `rc=0` with no warning.

Fix:
```bash
if ! { mkdir -p "${dst}/tools" \
    && cp "$src/server.py" "$src/requirements.txt" "$src/TOOLS.md" "${dst}/" \
    && cp "$src/tools/"*.py "${dst}/tools/"; }; then
    warn "MCP server not installed: copy to ${dst} failed"
    return 2
fi
```

**4. Test gap (warning)**

The loop covers only `claude` and `intellij`, so suite 09 passes despite finding 1. Add `vscode`. Also add a case where `cp` fails, since the current "failed copy" test only fails `mkdir`.

### Test results

| Suite | Branch | `main` |
|---|---|---|
| 09 adapter interface | 39/39 pass | not run |
| 11 IntelliJ, 12 MCP server | pass | not run |
| 18 VS Code | **4 failures** | 90/90 pass |
| 21 snapshot regression | 2 failures | 2 failures |

- **Suite 18:** the four failures come from finding 1.
- **Suite 21:** `mcp-config.json` differs from the baseline on both `main` and the branch, so that part predates this change. On the branch, the VS Code snapshot also shows the server files moved to `./mcp-server/`.
- **Full run:** `bash tests/run-all.sh` hit my 10-minute limit, so the other suites are unverified.
- **Lint:** `lint-file.sh` reported nothing on the five changed files.

CLAUDE.md requires all suites to pass before a commit, and suite 18 does not.

### What works well
- One shared helper replaces three copies of the install logic, without adding unnecessary abstraction.
- The explicit file list keeps `__pycache__` out, and the test compares it against every source file, so a newly added file that isn't copied gets caught.
- IntelliJ now prints "Installed" only when the helper succeeds.

### Action items
1. Fix the VS Code destination.
2. Make the helper return 2 on any failed copy.
3. Fix the Claude adapter's success message and failure handling.
4. Extend suite 09, then rerun suite 18 and the full test run.

I changed no files in the repository and posted nothing to GitHub.
