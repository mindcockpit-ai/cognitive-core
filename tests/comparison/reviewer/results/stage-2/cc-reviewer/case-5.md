# Review: changes needed

6 error, 2 warning, 0 info, 2 positive, 0 unconfirmed

## Findings

- **error** `core/hooks/_lib.sh:271` If `.claude/cognitive-core` does not exist, or the write fails, the function returns non-zero. In a guard running under `set -e` (R11) the script then exits before any pattern check, on every edit. [unverified]
  Fix: Make the write best effort, for example `if [ -d "$cache_dir" ]; then echo "$value" > "$cache_file" 2>/dev/null || true; fi`.
- **error** `core/hooks/angular-version-guard.sh:57` Detection now requires jq; without it, `|| true` yields 0, which is cached, so the guard is silently off until package.json changes, even after jq is installed. The old grep worked without jq. [unverified]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: Keep a grep fallback when jq is unavailable, and do not cache a result from a failed detection.
- **error** `core/hooks/spring-boot-version-guard.sh:58` The three file names are passed as one quoted argument, so the loop over "$@" tests a single file with spaces in its name, which does not exist. The Spring Boot cache is never invalidated when a build file changes, so an upgrade goes unnoticed. [unverified]
  Fix: Pass three separate arguments: "pom.xml" "build.gradle" "build.gradle.kts".
- **error** `core/hooks/spring-boot-version-guard.sh:64` The old `grep -A2` for pom.xml was dropped, so only the matching lines are searched, and in a usual pom.xml the version is on the line after the artifactId. Maven projects get version 0, which is cached, and the guard silently checks nothing. [unverified]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: Keep the `-A2` context for spring-boot-starter-parent in pom.xml and use the plain grep only for the Gradle files.
- **error** `docs/CONFIGURATION.md:97` The documented variable is `CC_ENABLE_VERSION_CACHE`, but the code reads `CC_VERSION_CACHE_ENABLED`. Setting the documented one to "false" does not disable the cache. [unverified]
  Fix: Use one name in the code, this document and cognitive-core.conf.example.
- **error** `update.sh:343` The cache files start with a dot (`.angular-version`, `.spring-boot-version`), and `*` does not match dot files by default. The update removes nothing, so old cached versions survive the new detection logic. [unverified]
  Fix: Use `rm -f "${CLAUDE_DIR}/cognitive-core/".*-version`.
- **warning** `core/hooks/angular-version-guard.sh:57` Only dependencies and devDependencies are read, so a library that lists `@angular/core` only in peerDependencies now gets version 0. The old grep found it. [unverified]
  Rule: NEVER break backwards compatibility — existing installations must continue to work (CLAUDE.md:50)
  Fix: Fall back to `.peerDependencies["@angular/core"]`.
- **warning** `tests/suites/06-security-hooks.sh` No test names either version guard, and no test shown covers the new cache functions, mtime invalidation or the cleanup in update.sh. The passing suites therefore do not catch the defects above. [tool result]
  Fix: Add tests for Maven and Gradle detection, cache invalidation, the disable switch, a missing cache directory and the removal of cache files on update.

## Done well

- Moving the cache from /tmp, keyed only by the directory's base name, into the project avoids collisions between projects with the same name.
- The cached value is checked to be numeric and a bad cache file is discarded, so it cannot break the later integer comparison.

## Not checked

- cognitive-core.conf.example: deny list (cognitive-core.conf*)
- the AI would need core/hooks/spring-boot-version-guard.sh: To confirm `set -euo pipefail` and that the config is loaded before the cache is read.
- the AI would need cognitive-core.conf.example: To see which name of the cache switch it documents; it was withheld.
- the AI would need tests/baselines/claude.snapshot: It stores a checksum of _lib.sh; the suite that compares it would show whether the baselines must be regenerated.
- other tests: 16 without a visible link to the change
- RELATE: not searched, too large: docs/screenshots/framework-health.png, docs/screenshots/landing-full.png; 12 more of kind same_file left out; 10 more of kind document left out

Judged by: claude, claude-sonnet-5-6
