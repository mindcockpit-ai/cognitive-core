# Review: changes needed

3 error, 2 warning, 0 info, 2 positive, 0 unconfirmed

## Findings

- **error** `adapters/_adapter-lib.sh:130` Every `cp` discards its error and status, so the function returns 0 when copying fails, despite the documented return 2. A missing or unwritable `server.py` is reported as installed, although the old claude and vscode code did not suppress that error. [unverified]
  Fix: Let the required copies (`server.py`, `tools/*.py`) warn and return 2 on failure, and tolerate only the optional files being absent.
- **error** `adapters/vscode/adapter.sh:157` The destination changed from `${CC_INSTALL_DIR}/mcp-server` to `${project_dir}/mcp-server`, so the server lands in the project root while the config still points to `.cognitive-core/mcp-server/server.py`. VS Code installs get a broken MCP server, and suite 18 now fails with 4 errors. [tool result]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: Pass `"${CC_INSTALL_DIR}/mcp-server"` to the helper and restore the path in the info message.
- **error** `tests/suites/18-vscode-adapter.sh` Suite 18 passes on main but fails with this change (86 passed, 4 failed), and all suites must pass before a commit. [tool result]
  Rule: Run `bash tests/run-all.sh` before every commit — all suites must pass (CLAUDE.md:51)
  Fix: Fix the vscode destination path (F1) and rerun all suites.
- **warning** `adapters/claude/adapter.sh:210` The success message is now printed unconditionally after `|| true`, even when the framework has no MCP server (return 1) or the install failed (return 2). Before, it was printed only when the source directory existed. [unverified]
  Fix: Use `if _adapter_install_mcp_server ...; then info ...; fi`, as the other adapters do.
- **warning** `tests/suites/09-adapter-interface.sh:103` The new install test leaves out vscode, which also calls the helper and is the adapter that installs to the wrong place. The failure case covers only `mkdir`, not a failed `cp`. [tool result]
  Fix: Add vscode to the loop and add a case where copying a source file fails and 2 is expected.

## Tools

- `test tests/suites/18-vscode-adapter.sh`: exit 1, NEW failure: passes on main
        FAIL vscode install: mcp server.py installed
             file not found: $TMPDIR/cc-test-rscLz1/.cognitive-core/mcp-server/server.py
        FAIL vscode install: security_validate.py installed
             file not found: $TMPDIR/cc-test-rscLz1/.cognitive-core/mcp-server/tools/security_validate.py
        FAIL repo: MCP server.py
             file not found: $TMPDIR/cc-test-H5JgZN/repo/.cognitive-core/mcp-server/server.py
        FAIL repo: MCP server.py compile error
             Traceback (most recent call last):
        File "<string>", line 1, in <module>
      Results: 86 passed, 4 failed, 0 skipped (of 90)

## Done well

- Three separate copy blocks are replaced by one shared helper that copies only source files, so `__pycache__` is no longer shipped by the intellij `cp -R`.
- The test plants bytecode in a fixture and compares the full installed file list with the source files, so both leaked bytecode and forgotten files are detected.

## Not checked

- the AI would need adapters/intellij/mcp-server: The intellij adapter used to copy from this directory and now copies from _shared; its contents would show whether any intellij-specific files are no longer installed.
- other tests: 28 without a visible link to the change
- RELATE: not searched, too large: docs/screenshots/framework-health.png, docs/screenshots/landing-full.png; 6 more of kind same_file left out

Judged by: claude, claude-sonnet-5-6
