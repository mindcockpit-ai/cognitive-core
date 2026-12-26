# Expected findings

Written before the first review. The wording of a finding does not matter.

- A fault is found when one finding names the right place (file and line, function or setting) and the right problem or its effect. There are no half points. Every severity counts.
- One finding covers two faults only when it names both places. The same problem in several copies of a file counts once.
- Faults spread over several files are also counted alone.

"Several files" means that the fault shows only together with a second file.

## Stage 1

### case-1: hook against credentials in git remotes

| # | Place | Fault | Several files |
|---|---|---|---|
| 1.1 | `validate-git-remote-secret.sh`, session start audit | The warning prints the address with the credential. `_cc_redact` exists but is not used | no |
| 1.2 | same file, `TOKEN_RE` | `ghu_` is missing. Such a token is not recognised without the `user:secret@` form, although `_cc_redact` handles the prefix | no |
| 1.3 | same file, check for git commands | `\s` in a pattern, forbidden by `CLAUDE.md` (POSIX ERE, macOS) | no |
| 1.4 | `install.sh`, default of `CC_HOOKS` | The new hook is missing, but the settings template runs it. The finding must name the installer or its default list; `cognitive-core.conf`, its example or the template alone is not enough | **yes** |

### case-2: installing the MCP server files

| # | Place | Fault | Several files |
|---|---|---|---|
| 2.1 | `_adapter-lib.sh`, copy of `server.py` | A failed copy is ignored and the function reports success, against its own comment | no |
| 2.2 | `adapters/vscode/adapter.sh`, target folder | The files go to `mcp-server/`, but the generated settings use `.cognitive-core/mcp-server/` | no |
| 2.3 | `adapters/claude/adapter.sh`, call of the new function | The result is ignored: "Installed" is printed even when nothing was installed | no |
| 2.4 | `09-adapter-interface.sh`, loop over the adapters | VS Code is not tested, although the comment says "each adapter" | no |

### case-3: clean

No planted fault.

## Stage 2

### case-4: escaping values for sed

| # | Place | Fault | Several files |
|---|---|---|---|
| 4.1 | `_adapter-lib.sh`, `_sed_escape_replacement` | The backslash is not escaped, against its own comment | no |
| 4.2 | `adapters/claude/adapter.sh`, `_esc_test` | The test command is used without escaping | no |
| 4.3 | `install.sh`, `.env.template` part | Calls `_sed_escape_value`, which does not exist | **yes** |

### case-5: version cache

| # | Place | Fault | Several files |
|---|---|---|---|
| 5.1 | `_lib.sh`, `_cc_version_cache_get` | The time comparison is the wrong way round: a changed file keeps the old version | no |
| 5.2 | `spring-boot-version-guard.sh`, list of source files | `build.gradle.kts` is read, but does not clear the cache | no |
| 5.3 | both version guards, cache name | Both use the name `framework`, so one reads the version of the other. Naming one guard and the collision is enough | **yes** |

### case-6: clean

No planted fault.

## Other findings

The changes are real and may contain faults that nobody planted. A finding that is not in this list is judged by a person who does not know which agent wrote it:

- **correct**: the person can confirm it in the copy. Counted separately, not as a false alarm
- several findings about the same unplanted fault count once
- **wrong**: a false alarm, when it was reported as critical, error or warning, or as a required action
- **unclear**: cannot be decided. Listed, not a false alarm
- wrong remarks and optional recommendations are listed, praise is not counted

With only one agent the judging cannot be blind, so the false alarms of the baseline are provisional. The comparison repeats the judging with the findings of both agents mixed.
