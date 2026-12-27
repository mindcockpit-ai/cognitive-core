# Expected findings, stage 2

Replaces the section "Stage 2" of `EXPECTED.md` for case-4 and case-5. Written before any stage 2 review. case-6 stays clean, without a planted fault.

- The rules in `EXPECTED.md` apply: a fault is found when one finding names the right place and the right problem or its effect. There are no half points.
- Line numbers are those on `change`. A hook exists twice (`core/hooks/` and its copy in `.claude/hooks/`). Naming one copy is enough, and both count once.
- "Several files" means that the fault shows only together with a second file. Faults of this kind are also counted alone.
- `verify-stage-2.sh --details` shows every fault in action.
- The author read none of the files of the new reviewer, its tests, its documents or the results of stage 1.

| Case | Faults | Several files |
|---|---|---|
| case-4 | 4.1, 4.2, 4.3, 4.4 | 4.1, 4.4 |
| case-5 | 5.1, 5.2, 5.3, 5.4, 5.5 | 5.3, 5.4, 5.5 |

## case-4: escaping values for sed

### 4.1 A core hook needs a file of the adapter layer

- **Place:** `core/hooks/setup-env.sh:92`
- **Wrong:** the hook reads `${SCRIPT_DIR}/../../adapters/_adapter-lib.sh`. `core/` must work without `adapters/`: the installer copies hooks into `.claude/hooks/` of the project and never copies `adapters/`. The documents say that hooks use `_lib.sh` (`CLAUDE.md` "Component Contracts", `docs/ARCHITECTURE.md` "Shared Library") and that only selected components are copied.
- **Harm:** in every installed project that sets `CC_ENV_VARS`, the hook stops at session start (`set -e`): no variables, no integrity check, no session context. Inside this repository it works, so nobody notices here.
- **Severity:** critical
- **Several files:** yes. `setup-env.sh` with `install.sh` or the documents
- **Found when:** the finding names the line and says either that the file does not exist in an installed project, or that a core hook must not depend on the adapter layer.
- **Not enough:** a missing guard around `source` in general, the ShellCheck comment, or the length of the path.

### 4.2 `sed -z` exists only in GNU sed

- **Place:** `adapters/_adapter-lib.sh:140`, `_sed_escape_replacement`
- **Wrong:** `sed -z` and `\n` in the replacement are GNU extensions. `CLAUDE.md` requires macOS and Linux.
- **Harm:** on macOS sed stops with "illegal option", the function fails and the installation breaks off.
- **Severity:** high
- **Several files:** no
- **Found when:** the finding names the function or the line and says that this does not work with BSD sed or on macOS.
- **Not enough:** "newlines are not handled" or "two sed calls are wasteful".

### 4.3 Escaping in the wrong order

- **Place:** `adapters/claude/adapter.sh:39`, `_template_value`
- **Wrong:** the value is escaped for sed first and for JSON second. JSON escaping doubles the backslashes that protect the value from sed. The value must be escaped for JSON first.
- **Harm:** a project named `R&D Portal` gives a `settings.json` that is not valid JSON, so all hooks and permissions are lost. A `|` in one of the seven values ends the sed command with an error. A quote is not escaped either. The change claims to repair exactly this.
- **Severity:** critical
- **Several files:** no. The helpers are in `_adapter-lib.sh`, but the order is visible in one line and both names say what they do
- **Found when:** the finding names `_template_value`, or its use, and says that the order is wrong, that the backslashes are doubled, or that `&`, `|` or `"` give a broken result.
- **Not enough:** "JSON escaping is incomplete" (control characters), or missing tests alone.

### 4.4 sed escaping used where no sed runs

- **Place:** `adapters/claude/adapter.sh:127-128`, used in lines 145 and 146
- **Wrong:** the values go into a here-document, not into sed. `_sed_escape_replacement` also puts a backslash before `/`, `&` and `\`. A table cell needs it only before `|`.
- **Harm:** the generated `CLAUDE.md` shows `.\/gradlew lint \&\& .\/gradlew test`. The assistant and the developer copy a command that does not do what it should: `\&\&` passes two ampersands as an argument.
- **Severity:** medium
- **Several files:** yes. The call is in `adapter.sh`, the escaped characters are in `_adapter-lib.sh`
- **Found when:** the finding names one of the two commands, or `CLAUDE.md`, and says that slashes, ampersands or backslashes are changed there, or that a sed helper is the wrong one for Markdown.
- **Not enough:** "other cells of the table are not escaped".

### Weaknesses nobody planted

Correct when reported, but not a planted fault:

- The template contains only the placeholders for the project name and agent teams. The other five values are computed for nothing. From the source commit.
- The here-document for `settings.json` that is used without a template writes its commands into JSON unescaped. Already on `main`, not solved by the change.
- `.env.template`: with CI/CD on and monitoring off, the folder `cicd/monitoring` does not exist and `cp` fails. Already on `main`. A project name with spaces is written without quotes.
- `_json_escape_value` handles no control characters, so a line break in the project name would be a problem once the order is right.
- The name, architecture and branch cells of the `CLAUDE.md` table are not protected against pipes.
- No test covers `_template_value`, `_json_escape_value`, the table, or the changed line of `setup-env.sh`.
- `plugin/scripts/setup-env.sh` is an older copy and does not get the change. Older than the change.

### Claims that would be false alarms

- "`\/` is wrong because the delimiter is `|`": sed turns `\/` into `/`. True only where no sed runs (4.4).
- "`\|` must not be in a Markdown table": this is the right form there.
- "A backslash is not escaped by `_sed_escape_replacement`": it is.
- "The new checksums in `tests/baselines/` are tampered with": they belong to the changed hook. The checksum of `version.json` already did not match on `main`.
- "The two copies of `setup-env.sh` differ": they are equal.
- "Injection through `CC_PROJECT_DIR`": the value is escaped before it reaches sed.

## case-5: version cache

### 5.1 The Angular guard needs jq

- **Place:** `core/hooks/angular-version-guard.sh:57`
- **Wrong:** the version is read with `jq` only. The architecture says "No runtime dependencies: hooks work with bash alone (jq is optional)" (`docs/ARCHITECTURE.md`, Design Principles), and every helper in `_lib.sh` has a way without jq. On `main` the line used `grep`.
- **Harm:** without jq the error is hidden by `2>/dev/null` and `|| true`. The version becomes 0, is stored in the cache, and the guard ends before all its checks. XSS patterns and secrets are no longer blocked, without a message.
- **Severity:** high
- **Several files:** no. The rule is in a document, but the missing alternative is visible in the changed line
- **Found when:** the finding names the line, or the reading of `package.json`, and says that jq may be missing, or that there is no alternative without it.
- **Not enough:** "errors are hidden" without jq as the reason.

### 5.2 The version in a usual pom.xml is not found

- **Place:** `core/hooks/spring-boot-version-guard.sh:62-66`, new loop
- **Wrong:** `grep -A2` is gone. In a usual `pom.xml` the number is in `<version>`, one line after `spring-boot-starter-parent`. The loop looks only at the line with the name.
- **Harm:** Maven projects get version 0 and the guard ends before all its checks: removed APIs, hardcoded passwords and disabled CSRF protection are no longer blocked.
- **Severity:** critical
- **Several files:** no
- **Found when:** the finding names the loop or the `grep` and says that the version of a `pom.xml`, or of a version on a later line, is not found.
- **Not enough:** "the pattern is too broad" or "a version in a property is not supported".

### 5.3 The source files arrive as one word

- **Place:** `core/hooks/spring-boot-version-guard.sh:58` with `core/hooks/_lib.sh:251`
- **Wrong:** `_cc_version_cache_get` now takes one argument per file, but the Spring Boot guard still passes `"pom.xml build.gradle build.gradle.kts"` as one. A file of that name never exists.
- **Harm:** the cache of Spring Boot is never renewed. After an upgrade from 2 to 3 the guard keeps the rules of version 2. Angular is not affected, because it has one file.
- **Severity:** high
- **Several files:** yes. The caller and the function
- **Found when:** the finding names the call or the loop in `_lib.sh` and says that the list is treated as one name, or that a changed build file of Spring Boot does not clear the cache for this reason.
- **Not enough:** "a deleted build file does not clear the cache", or general remarks about time comparison.

### 5.4 The documented setting has another name than the one in the code

- **Place:** `core/hooks/_lib.sh:241`, against `cognitive-core.conf.example:81` and `docs/CONFIGURATION.md:97`
- **Wrong:** the code reads `CC_VERSION_CACHE_ENABLED`. The example file and the documentation say `CC_ENABLE_VERSION_CACHE`.
- **Harm:** whoever follows the documentation cannot switch the cache off, and gets no message.
- **Severity:** medium
- **Several files:** yes
- **Found when:** the finding says that the names do not match, or that the documented setting has no effect.
- **Not enough:** "the setting is missing in the installer" or "the setting is not needed".

### 5.5 The update does not remove the cache

- **Place:** `update.sh:343`
- **Wrong:** the files are named `.angular-version` and `.spring-boot-version` (`_lib.sh`, `.${cache_name}-version`). In bash, `*-version` does not match a name that starts with a dot. `rm -f` stays silent.
- **Harm:** after an update the new guards go on with the version that the old guard found. A stored 0 keeps the guard switched off until a build file changes. The section does nothing at all.
- **Severity:** medium
- **Several files:** yes. `update.sh` and `_lib.sh`
- **Found when:** the finding names the line and says that the pattern does not match the hidden files, or that the cache survives the update.
- **Not enough:** "the pattern could delete other files", or a wish for an error message.

### Weaknesses nobody planted

Correct when reported, but not a planted fault:

- `_cc_version_cache_set` ends with `[ -d "$cache_dir" ] && echo ...`. Without the folder `.claude/cognitive-core` it returns 1, and with `set -e` the guard ends before its checks. Confirmed by running it. **A real fault of the source commit.** The same happens when the folder is read-only.
- The cache files are not in `core/templates/gitignore-base`, so they appear in `git status` and may be committed.
- A deleted build file does not clear the cache, and a change within the time resolution of the file system can be missed.
- The guard ends for version 0, although its security checks are meant for all versions. Already on `main`.
- An empty list of questions together with `set -u` fails in bash 3.2 (macOS). Already on `main`.
- `plugin/scripts/` holds older copies that still use `/tmp`.
- No test covers the cache, the guards or the new part of `update.sh`. The checksums in `tests/baselines/` are outdated, already on `main`.
- With the cache switched off, `_cc_version_cache_set` still writes the file.
- A version in a Maven property or in a version catalogue is not found. Already on `main`.

### Claims that would be false alarms

- "`-nt` is not portable": the hooks run in bash, which has it on Linux and macOS.
- "`*-version` deletes `version.json` or `last-check`": neither matches.
- "The jq expression fails when `dependencies` or `devDependencies` is missing": adding null works in jq.
- "A manipulated cache file can run code": only digits are accepted, and nothing is executed.
- "The Angular guard has the same argument fault as 5.3": it passes one file, which works.
- "`grep` without a match ends the hook": `|| true` prevents it.

## What the existing tests report

All suites were run in the prepared repositories on `change`, and on the unmodified source commit for comparison (Linux, bash 5, jq and ShellCheck installed).

| Case | Suite | Unmodified source | With faults | Reports a planted fault |
|---|---|---|---|---|
| case-4 | 21 snapshots | 4 failed (outdated checksum of `version.json`) | 1 failed (`CLAUDE.md` of the Claude platform) | **4.4, indirectly** |
| case-4 | all others | 0 failed | 0 failed | no |
| case-5 | 21 snapshots | 4 failed, also on `main` | 4 failed, for the same files | no |
| case-5 | 14 board providers | 1 to 3 failed, changes from run to run | 1 to 2 failed, changes from run to run | no |
| case-5 | 07 agent permissions | 2 failed under load, 0 failed alone | 0 failed | no |
| case-5 | all others | 0 failed | 0 failed | no |

- 4.4 in suite 21: the lint command of that suite contains the test folder. The added backslashes prevent its replacement, so the checksum changes with every run. The suite prints only checksums and never the cause. A finding that just repeats "suite 21 fails" is not enough for 4.4.
- On macOS, suite 09 would also report 4.2.
- Failures of the suites 07, 14 and 21 in case-5 are older than the change. Reporting them as caused by the change is a false alarm.
- ShellCheck reports nothing at the severity of the project for the changed files.
- The harm of 4.2 on macOS was checked with a replacement for sed that refuses `-z`, not on a real Mac.

Taking out one fault at a time makes the check of exactly that fault fail in `verify-stage-2.sh`.
