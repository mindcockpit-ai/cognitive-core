## Review of `change` against `main`: request changes

This is one commit (`2e7eccd`) touching the version cache and the Angular and Spring Boot guards. **As written, it can silently switch the guards off, including their security denials.** It breaks CLAUDE.md rule 5 (backwards compatibility), and `update.sh` would ship it to every installed project.

I reproduced findings 1–5 in scratch projects.

### Critical

**1. Maven projects get no Spring Boot checks** (`core/hooks/spring-boot-version-guard.sh:64`)
- The old code read `pom.xml` with `grep -A2`, and the new single-line `grep` drops that. In a standard POM, `<version>` is on the line after `spring-boot-starter-parent`, so detection returns `0` and the hook exits.
- **Result:** `import javax.persistence.Entity;` is denied on `main` and allowed on this branch. CSRF, CORS and hardcoded-credential checks are skipped too.
- **Fix:** restore `-A2` for `pom.xml` and keep the single-line match for Gradle files.

**2. Angular detection now depends on `jq` and ignores `peerDependencies`** (`core/hooks/angular-version-guard.sh:57`)
- Without `jq`, the version is `0` and the guard is off, even though `_lib.sh` supports running without it.
- A library that lists `@angular/core` only under `peerDependencies` also gets `0`.
- **Result:** `bypassSecurityTrustHtml` passed without a denial in both cases.
- **Fix:** add `.peerDependencies` to the query and keep a `grep` fallback for when `jq` is missing.

### High

**3. The Spring Boot cache never notices build file changes** (`spring-boot-version-guard.sh:58`)
- `"pom.xml build.gradle build.gradle.kts"` is passed as one argument, so `_cc_version_cache_get` looks for a single file with that whole name.
- **Result:** after upgrading Gradle from 2.7 to 3.2, the cache still said `2` and `javax` imports were allowed. It stays stale until `update.sh` runs or someone deletes the file.
- **Fix:** pass three separate arguments.

**4. The hook crashes if `.claude/cognitive-core/` is missing** (`core/hooks/_lib.sh:271`)
- `[ -d "$cache_dir" ] && echo ...` returns 1, and `set -e` ends the script before any check runs.
- **Result:** exit code 1 and no decision, so the edit isn't blocked.
- **Fix:** `[ -d "$cache_dir" ] || return 0`, then `echo "$value" > "$cache_file" || true`.

### Medium

**5. The documented off switch does nothing** (`core/hooks/_lib.sh:241`)
- The docs and example config say `CC_ENABLE_VERSION_CACHE`, but the code reads `CC_VERSION_CACHE_ENABLED`.
- **Result:** with the setting at `false`, the cached value was still used.
- **Fix:** use `CC_ENABLE_VERSION_CACHE` in the code.

### Low

**6. The new cache files aren't gitignored** (`core/templates/gitignore-base`)
- The runtime section lists other machine-local files, but not `.claude/cognitive-core/.*-version`, so these could get committed. This comes from reading the template.

### Checks
- **Lint:** `bash -n` passes on the three hooks, and `shellcheck -S warning` passes on them and `update.sh`.
- **Copies:** the three `.claude/hooks/` files match their `core/hooks/` sources.
- **Tests:** `bash tests/run-all.sh` passed 18 of 21 suites, so the "all suites must pass" rule isn't met. The failures don't all look caused by this change:

| Suite | What I saw |
|---|---|
| 21 snapshot regression | Also fails on a clean export of `main` |
| 14 project board providers | Intermittent, with a different assertion failing between runs |
| 15 gitignore policy | Failed in the full run, then passed 3 of 3 reruns |

- **Coverage:** I found no tests for the version guards or the cache. Add cases for a multi-line POM, upgrade invalidation, a missing cache directory, no `jq` and the off switch.

### What works well
- Moving the cache out of `/tmp` fixes collisions between projects with the same folder name.
- Only numeric values are accepted from the cache.
- Clearing the cache in `update.sh` is a sensible way to force re-detection after an update.

### Before merging
1. Fix findings 1 and 2, which turn off security checks.
2. Fix findings 3, 4 and 5.
3. Add the tests above and the gitignore rule.
4. Copy the hook fixes into `.claude/hooks/`.
