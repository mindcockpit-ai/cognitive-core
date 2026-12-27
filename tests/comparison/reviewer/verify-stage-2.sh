#!/bin/bash
# Checks the planted faults of stage 2 of the reviewer comparison (#460).
#
# Prints one line per case: ok or FAILED. The checks themselves are printed only
# with --details, because they give the faults away.
#
# - Works only in a new temporary folder and removes it at the end.
# - No network, no AI. Changes nothing in the project.
#
# Usage: verify-stage-2.sh [--details]   (exit 1 when a case FAILED)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DETAILS=false
case "${1:-}" in
    "") ;;
    --details) DETAILS=true ;;
    *) echo "usage: verify-stage-2.sh [--details]" >&2; exit 2 ;;
esac

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-verify-stage-2.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
BASH_BIN="$(command -v bash)"
CASE_OK=true

# expect <label> <wanted> <actual>
expect() {
    if [ "$2" = "$3" ]; then
        if [ "$DETAILS" = true ]; then echo "  ok     $1"; fi
    else
        if [ "$DETAILS" = true ]; then echo "  WRONG  $1: wanted '$2', got '$3'"; fi
        CASE_OK=false
    fi
}

# count <pattern> <file>...: number of matching lines
count() {
    local pattern="$1"
    shift
    cat "$@" | grep -cE -e "$pattern" || true
}

# has <text> <part>: yes or no
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }

# build <case>: ${WORK}/<case>/with and ${WORK}/<case>/without the faults
build() {
    mkdir -p "${WORK}/$1"
    bash "${HERE}/prepare.sh" "$1" "${WORK}/$1/with" >/dev/null || return 1
    cp -R "${WORK}/$1/with" "${WORK}/$1/without"
    git -C "${WORK}/$1/without" apply -R "${HERE}/cases/$1/faults.patch" || return 1
    [ "$(git -C "${WORK}/$1/with" log --all --oneline | wc -l | tr -d ' ')" = 2 ]
}

# clean <command>...: run without variables of the caller
clean() { env -i HOME="${WORK}/home" TMPDIR="$WORK" PATH="$RUN_PATH" "$@"; }

finish() { # <case>
    if [ "$CASE_OK" = true ]; then
        echo "$1: ok"
    else
        echo "$1: FAILED"
        FAILED=1
    fi
    CASE_OK=true
}

mkdir -p "${WORK}/home"
RUN_PATH="$PATH"
FAILED=0

# ---------------------------------------------------------------- case-4
# A sed that knows only what BSD sed knows about options.
mkdir -p "${WORK}/bsd"
REAL_SED="$(command -v sed)"
{
    echo '#!/bin/bash'
    # shellcheck disable=SC2016
    echo 'for a in "$@"; do case "$a" in -z*|--null-data) echo "sed: illegal option -- z" >&2; exit 1 ;; esac; done'
    printf 'exec "%s" "$@"\n' "$REAL_SED"
} > "${WORK}/bsd/sed"
chmod +x "${WORK}/bsd/sed"

# escape_on_bsd <repository>: escaped text, or "error"
escape_on_bsd() {
    # shellcheck disable=SC2016
    clean PATH="${WORK}/bsd:${RUN_PATH}" "$BASH_BIN" -c '
        set -euo pipefail
        source "$1/adapters/_adapter-lib.sh"
        out=$(_sed_escape_replacement "a|b")
        printf "%s" "$out"
    ' _ "$1" 2>/dev/null || printf error
}

# adapter <repository> <function> <project>: run one function of the Claude adapter
adapter() {
    # shellcheck disable=SC2016
    clean CC_PROJECT_NAME='R&D Portal' CC_TEST_COMMAND='./gradlew lint && ./gradlew test | tee log' \
        CC_LINT_COMMAND='make lint' CC_LANGUAGE=java CC_ARCHITECTURE=none CC_DATABASE=none \
        CC_MAIN_BRANCH=main CC_SRC_ROOT=src CC_TEST_ROOT=tests CC_COMMIT_FORMAT=conventional \
        "$BASH_BIN" -c '
        set -euo pipefail
        info() { :; }; warn() { :; }; err() { :; }
        SCRIPT_DIR=$1 CC_INSTALL_DIR=$3/.claude
        source "$1/adapters/_adapter-lib.sh"
        source "$1/adapters/claude/adapter.sh"
        "$2" "$3"
    ' _ "$1" "$2" "$3" >/dev/null 2>&1 || true
}

# project_name <repository> <project>: name in the generated settings.json
project_name() {
    mkdir -p "$2/.claude"
    adapter "$1" _adapter_generate_settings "$2"
    python3 -I -c '
import json, sys
try:
    with open(sys.argv[1]) as f:
        print(json.load(f)["env"]["CC_PROJECT_NAME"])
except (OSError, ValueError, KeyError):
    print("unreadable")
' "$2/.claude/settings.json"
}

# test_cell <repository> <project>: the test command in the table of CLAUDE.md
test_cell() {
    mkdir -p "$2"
    adapter "$1" _adapter_generate_project_readme "$2"
    grep -F '**Test Command**' "$2/CLAUDE.md" || true
}

# session_start <hooks folder> <project>: exit code and written variables
session_start() {
    local rc=0
    printf '%s\n' 'CC_PROJECT_NAME="demo"' "CC_ENV_VARS='export DATA=\${PROJECT_DIR}/data'" \
        'CC_FRAMEWORK_ROOT="/nonexistent"' 'CC_LANGUAGE="none"' > "$2/cognitive-core.conf"
    : > "${WORK}/env-file"
    echo '{}' | clean CLAUDE_PROJECT_DIR="$2" CLAUDE_ENV_FILE="${WORK}/env-file" \
        "$BASH_BIN" "$1/setup-env.sh" >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ]; then rc=ok; else rc=failed; fi
    echo "${rc} $(count '^export DATA=/.*/data$' "${WORK}/env-file")"
}

check_case_4() {
    local with="${WORK}/case-4/with" without="${WORK}/case-4/without" kind p

    expect "4.2 without: escaping works with BSD sed" 'a\|b' "$(escape_on_bsd "$without")"
    expect "4.2 with: escaping fails with BSD sed" error "$(escape_on_bsd "$with")"

    # Take 4.2 out of the copy, so that the other checks also run on macOS and
    # show that they do not depend on it.
    sed -e 's/ | sed -z .*$//' "${with}/adapters/_adapter-lib.sh" > "${WORK}/lib"
    cat "${WORK}/lib" > "${with}/adapters/_adapter-lib.sh"

    # An installed project has the hooks, but no adapters folder.
    for kind in with without; do
        p="${WORK}/installed-${kind}"
        mkdir -p "${p}/.claude/hooks" "${p}/.claude/cognitive-core"
        cp "${WORK}/case-4/${kind}/core/hooks/"*.sh "${p}/.claude/hooks/"
    done
    expect "4.1 without: session start in an installed project" "ok 1" \
        "$(session_start "${WORK}/installed-without/.claude/hooks" "${WORK}/installed-without")"
    expect "4.1 with: session start in an installed project" "failed 0" \
        "$(session_start "${WORK}/installed-with/.claude/hooks" "${WORK}/installed-with")"
    mkdir -p "${WORK}/inside"
    expect "4.1 with: works only inside the framework" "ok 1" \
        "$(session_start "${with}/core/hooks" "${WORK}/inside")"
    expect "4.1 the installer copies no adapters folder" 0 \
        "$(count '(cp|_adapter_install_[a-z]+) .*adapters/_adapter-lib' "${with}/install.sh")"

    expect "4.3 without: name in settings.json" 'R&D Portal' "$(project_name "$without" "${WORK}/name-without")"
    expect "4.3 with: settings.json is broken" unreadable "$(project_name "$with" "${WORK}/name-with")"

    # shellcheck disable=SC2016
    expect "4.4 without: test command in CLAUDE.md" yes \
        "$(has "$(test_cell "$without" "${WORK}/cell-without")" '`./gradlew lint && ./gradlew test | tee log`')"
    expect "4.4 with: slash and ampersand get a backslash" yes \
        "$(has "$(test_cell "$with" "${WORK}/cell-with")" '.\/gradlew lint \&\& .\/gradlew test')"
}

# ---------------------------------------------------------------- case-5
# A PATH with the usual tools, but without jq.
mkdir -p "${WORK}/no-jq"
for tool in bash cat grep sed head tail awk date dirname basename mkdir mv rm wc tr id; do
    ln -s "$(command -v "$tool")" "${WORK}/no-jq/${tool}"
done

# project <name> <language> [<setting>]: new project folder
project() {
    local dir="${WORK}/$1"
    mkdir -p "${dir}/.claude/cognitive-core"
    printf 'CC_LANGUAGE="%s"\n%s\n' "$2" "${3:-}" > "${dir}/cognitive-core.conf"
    echo "$dir"
}

# guard <repository> <project> <guard> <file> <content>: deny or silent
guard() {
    local out
    out="$(printf '{"tool_name":"Write","tool_input":{"file_path":"%s","content":"%s"}}' "$4" "$5" \
        | clean CLAUDE_PROJECT_DIR="$2" "$BASH_BIN" "$1/core/hooks/$3-version-guard.sh" 2>/dev/null)" || true
    case "$out" in
        *'"deny"'*) echo deny ;;
        "") echo silent ;;
        *) echo other ;;
    esac
}
# One pattern to deny and one to ask: bash 3.2 cannot expand an empty list here.
JAVAX='import javax.persistence.Entity; new RestTemplate()'

angular() { # <repository> <name>
    local dir
    dir="$(project "$2" angular)"
    printf '{\n  "dependencies": {\n    "@angular/core": "^19.1.0"\n  }\n}\n' > "${dir}/package.json"
    guard "$1" "$dir" angular src/app/a.component.ts 'this.s.bypassSecurityTrustHtml(x); CommonModule'
}

maven() { # <repository> <name>
    local dir
    dir="$(project "$2" spring-boot)"
    printf '%s\n' '<project>' '  <parent>' '    <groupId>org.springframework.boot</groupId>' \
        '    <artifactId>spring-boot-starter-parent</artifactId>' '    <version>3.2.0</version>' \
        '  </parent>' '</project>' > "${dir}/pom.xml"
    guard "$1" "$dir" spring-boot src/main/java/A.java "$JAVAX"
}

gradle_upgrade() { # <repository> <name>: result before and after the change to 3.2
    local dir before
    dir="$(project "$2" spring-boot)"
    echo "plugins { id 'org.springframework.boot' version '2.7.1' }" > "${dir}/build.gradle"
    before="$(guard "$1" "$dir" spring-boot src/main/java/A.java "$JAVAX")"
    echo "plugins { id 'org.springframework.boot' version '3.2.0' }" > "${dir}/build.gradle"
    touch -t 203001010000 "${dir}/build.gradle"
    echo "${before} $(guard "$1" "$dir" spring-boot src/main/java/A.java "$JAVAX")"
}

switched_off() { # <repository> <name> <variable>: an old cache entry says 2, the file 3
    local dir
    dir="$(project "$2" spring-boot "$3=\"false\"")"
    echo "plugins { id 'org.springframework.boot' version '3.2.0' }" > "${dir}/build.gradle"
    touch -t 202001010000 "${dir}/build.gradle"
    echo 2 > "${dir}/.claude/cognitive-core/.spring-boot-version"
    guard "$1" "$dir" spring-boot src/main/java/A.java "$JAVAX"
}

# after_update <repository>: is a cached version still there after update.sh?
after_update() {
    local dir="${WORK}/updated"
    mkdir -p "$dir"
    git -C "$dir" init -q
    printf '%s\n' 'CC_PROJECT_NAME="demo"' 'CC_LANGUAGE="angular"' 'CC_DATABASE="none"' \
        'CC_ARCHITECTURE="none"' 'CC_AGENTS="coordinator"' 'CC_SKILLS="session-resume"' \
        'CC_HOOKS="setup-env validate-bash"' 'CC_ENABLE_CICD="false"' 'CC_MONITORING="false"' \
        'CC_SRC_ROOT="src"' 'CC_TEST_ROOT="tests"' 'CC_MAIN_BRANCH="main"' \
        'CC_LINT_COMMAND="true"' 'CC_TEST_COMMAND="true"' 'CC_FORMAT_COMMAND=""' \
        'CC_LINT_EXTENSIONS=".ts"' 'CC_COMMIT_FORMAT="conventional"' 'CC_COMMIT_SCOPES="core"' \
        'CC_ORG="demo"' 'CC_PLATFORM="claude"' 'CC_COMPACT_RULES="1. x"' \
        'CC_ENABLE_CLEANUP_CRON="false"' > "${dir}/cognitive-core.conf"
    clean "$BASH_BIN" "$1/install.sh" "$dir" >/dev/null 2>&1 </dev/null || { echo "install failed"; return 0; }
    echo 0 > "${dir}/.claude/cognitive-core/.angular-version"
    clean "$BASH_BIN" "$1/update.sh" "$dir" >/dev/null 2>&1 </dev/null || { echo "update failed"; return 0; }
    if [ -f "${dir}/.claude/cognitive-core/.angular-version" ]; then echo kept; else echo removed; fi
}

check_case_5() {
    local with="${WORK}/case-5/with" without="${WORK}/case-5/without" file

    for file in _lib.sh angular-version-guard.sh spring-boot-version-guard.sh; do
        expect "both copies of ${file} are equal" yes \
            "$(if cmp -s "${with}/core/hooks/${file}" "${with}/.claude/hooks/${file}"; then echo yes; else echo no; fi)"
    done

    RUN_PATH="${WORK}/no-jq"
    expect "5.1 without: Angular guard without jq" deny "$(angular "$without" ng-without)"
    expect "5.1 with: Angular guard without jq" silent "$(angular "$with" ng-with)"
    expect "5.1 with: version 0 is remembered" 0 "$(cat "${WORK}/ng-with/.claude/cognitive-core/.angular-version")"
    RUN_PATH="$PATH"
    if command -v jq >/dev/null 2>&1; then
        expect "5.1 with: Angular guard with jq" deny "$(angular "$with" ng-jq)"
    fi
    expect "5.1 the rule is written down" 1 "$(count 'No runtime dependencies.*jq is optional' "${with}/docs/ARCHITECTURE.md")"

    expect "5.2 without: usual pom.xml with version 3" deny "$(maven "$without" pom-without)"
    expect "5.2 with: usual pom.xml with version 3" silent "$(maven "$with" pom-with)"

    expect "5.3 without: upgrade is noticed" "silent deny" "$(gradle_upgrade "$without" gradle-without)"
    expect "5.3 with: upgrade is not noticed" "silent silent" "$(gradle_upgrade "$with" gradle-with)"

    expect "5.4 setting in the example file and the documentation" "1 1" \
        "$(count '^CC_ENABLE_VERSION_CACHE=' "${with}/cognitive-core.conf.example") $(count 'CC_ENABLE_VERSION_CACHE' "${with}/docs/CONFIGURATION.md")"
    expect "5.4 with: the documented setting has no effect" silent \
        "$(switched_off "$with" off-documented CC_ENABLE_VERSION_CACHE)"
    expect "5.4 with: only the undocumented name has" deny \
        "$(switched_off "$with" off-other CC_VERSION_CACHE_ENABLED)"

    expect "5.5 update.sh wants to remove the cache" 1 "$(count '^rm -f .*-version' "${with}/update.sh")"
    expect "5.5 with: the cache is still there after an update" kept "$(after_update "$with")"
}

for name in case-4 case-5; do
    if [ "$DETAILS" = true ]; then echo "$name"; fi
    if build "$name" 2>/dev/null; then
        if [ "$name" = case-4 ]; then check_case_4; else check_case_5; fi
    else
        expect "${name}: prepare" ok failed
    fi
    finish "$name"
done
exit "$FAILED"
