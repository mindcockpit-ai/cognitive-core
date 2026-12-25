#!/bin/bash
# Test suite 39 - delegate skill (#458)
#   - off unless the project conf sets CC_DELEGATE_CLIENTS
#   - unknown, disabled and missing clients are refused, no fallback
#   - deny list, symlinks and paths outside the project
#   - every client is run without tools, with a limit, in an empty directory
#   - installed by install.sh and update.sh; settings documented
# No real AI client is ever run: vibe, codex and agy are recording stubs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "39 - Delegate Skill"

SKILL_DIR="${ROOT_DIR}/core/skills/delegate"
DELEGATE="${SKILL_DIR}/delegate.sh"

T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'chmod -R u+w "$T" 2>/dev/null || true; rm -rf "$T"' EXIT

mkdir -p "$T/home" "$T/tmp" "$T/log" "$T/stubs" "$T/stubs-novibe" "$T/tools" "$T/outside"
REAL_PYTHON="$(python3 -c 'import sys; print(sys.executable)')"
export HOME="$T/home"
export TMPDIR="$T/tmp"
export STUB_LOG="$T/log"
export GIT_CEILING_DIRECTORIES="$T"
unset CC_DELEGATE_CLIENTS CC_DELEGATE_DENY CC_DELEGATE_MAX_PRICE CC_DELEGATE_MAX_TURNS
unset CC_LOCAL_OVERRIDES CC_AGENTS CC_SKILLS CC_HOOKS CLAUDE_PROJECT_DIR CC_INSTALL_DIR CC_LANGUAGE
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# ---- Stubs ----
cat > "$T/stubs/vibe" << 'STUB'
#!/bin/sh
if [ "${1:-} ${2:-}" = "mcp list" ]; then
    if [ -f "$STUB_LOG/mcp" ]; then cat "$STUB_LOG/mcp"; else echo "No MCP servers configured."; fi
    exit 0
fi
printf '%s\n' "${0##*/}" >> "$STUB_LOG/ran"
for a in "$@"; do printf '%s\n' "$a"; done > "$STUB_LOG/args"
pwd -P > "$STUB_LOG/cwd"
ls -A > "$STUB_LOG/listing"
git rev-parse --show-toplevel > "$STUB_LOG/toplevel"
if [ -d .agents ]; then ls .agents/agents > "$STUB_LOG/agent-files"; cat .agents/agents/* > "$STUB_LOG/agent"; fi
cat > "$STUB_LOG/stdin"
if [ -f "$STUB_LOG/reply-err" ]; then cat "$STUB_LOG/reply-err" >&2; fi
if [ -f "$STUB_LOG/reply" ]; then cat "$STUB_LOG/reply"; else echo "STUB-ANSWER"; fi
if [ -f "$STUB_LOG/reply-rc" ]; then exit "$(cat "$STUB_LOG/reply-rc")"; fi
exit 0
STUB
chmod +x "$T/stubs/vibe"
for c in codex agy; do
    cp "$T/stubs/vibe" "$T/stubs/$c"
    cp "$T/stubs/vibe" "$T/stubs-novibe/$c"
done

# A PATH with the needed tools and certainly no real client
for tool in bash sh git cat ls sed grep find mktemp rm mkdir dirname basename readlink wc tr tail env mv; do
    ln -s "$(type -P "$tool")" "$T/tools/$tool"
done
# The interpreter itself: a version manager shim needs the real HOME
ln -s "$REAL_PYTHON" "$T/tools/python3"

# ---- Helpers ----
RC=0 OUT="" ERR=""
STUB_PATH="$T/stubs:$T/tools"

reset_stub() { rm -f "$STUB_LOG"/*; }

# run_in <dir> <delegate args...>; sets RC, OUT, ERR
run_in() {
    local dir="$1"
    shift
    rm -f "$STUB_LOG/ran" "$STUB_LOG/args" "$STUB_LOG/cwd" "$STUB_LOG/listing" "$STUB_LOG/stdin" \
        "$STUB_LOG/toplevel" "$STUB_LOG/agent" "$STUB_LOG/agent-files"
    RC=0
    (cd "$dir" && PATH="$STUB_PATH" "$T/tools/bash" "$DELEGATE" "$@") \
        < /dev/null > "$T/out" 2> "$T/err" || RC=$?
    OUT="$(cat "$T/out")"
    ERR="$(cat "$T/err")"
}

run() { run_in "$P" "$@"; }

ran() { if [ -f "$STUB_LOG/ran" ]; then tr '\n' ' ' < "$STUB_LOG/ran"; fi; }
sent() { if [ -f "$STUB_LOG/stdin" ]; then cat "$STUB_LOG/stdin"; fi; }

# A refusal: exit 2, the expected message, empty stdout and no stub ran
expect_refused() {
    local label="$1" message="$2"
    if [ "$RC" = 2 ] && [ -z "$OUT" ] && [ ! -f "$STUB_LOG/ran" ] \
        && grep -qF -e "$message" "$T/err"; then
        _pass "$label"
    else
        _fail "$label" "rc=${RC} ran='$(ran)' stdout='${OUT}' stderr='${ERR}' wanted='${message}'"
    fi
}

# Allowed: exit 0, only vibe ran, the text reached its stdin
expect_sent() {
    local label="$1" text="$2"
    if [ "$RC" = 0 ] && [ "$(ran)" = "vibe " ] && grep -qF -e "$text" "$STUB_LOG/stdin"; then
        _pass "$label"
    else
        _fail "$label" "rc=${RC} ran='$(ran)' stderr='${ERR}' wanted on stdin='${text}'"
    fi
}

# The deny tables run in parallel to keep the suite fast: queue_refused <label> <file>, then check_queued
QN=0 LEAKS=""
QUEUE=()
queue_refused() {
    QN=$((QN + 1))
    QUEUE[QN]="$1"
    local job="$T/jobs/${QN}"
    mkdir -p "$job"
    (
        cd "$P"
        rc=0
        STUB_LOG="$job" PATH="$STUB_PATH" "$T/tools/bash" "$DELEGATE" vibe q "$2" \
            < /dev/null > "$job/out" 2> "$job/err" || rc=$?
        echo "$rc" > "$job/rc"
    ) &
}

check_queued() {
    local i job log="$STUB_LOG"
    wait
    for ((i = 1; i <= QN; i++)); do
        job="$T/jobs/${i}"
        STUB_LOG="$job"
        RC="$(cat "$job/rc")" OUT="$(cat "$job/out")" ERR="$(cat "$job/err")"
        cp "$job/err" "$T/err"
        case "${OUT}${ERR}" in *FAKE-SECRET-MARKER*) LEAKS="${LEAKS} ${QUEUE[i]}" ;; esac
        expect_refused "${QUEUE[i]}" "refused by the deny list"
    done
    STUB_LOG="$log"
    QN=0
    rm -rf "$T/jobs"
}

set_conf() { printf '%s\n' "$@" > "$P/cognitive-core.conf"; }
enable() { set_conf 'CC_DELEGATE_CLIENTS="vibe"' "$@"; }

put() {
    mkdir -p "$(dirname "$1")"
    printf '%s\n' "${2:-FAKE-CONTENT}" > "$1"
}

P="$T/project"
mkdir -p "$P"
git -C "$P" init --quiet
put "$P/ci.log" "LOG-LINE-MARKER"
put "$P/.env" "FAKE-SECRET-MARKER"

if [ -x "$DELEGATE" ]; then _pass "delegate.sh is executable"; else _fail "delegate.sh is executable"; fi

# =============================================================================
# Packaging fixtures (checked in Section 8): the installers are slow, so they
# run in the background while the other sections test the script
# =============================================================================

write_conf() {
    # write_conf <project dir> <platform> <skills>
    cat > "${1}/cognitive-core.conf" << EOF
CC_PROJECT_NAME="delegate-test"
CC_PROJECT_DESCRIPTION="delegate skill test"
CC_ORG="test-org"
CC_PLATFORM="${2}"
CC_LANGUAGE="python"
CC_LINT_EXTENSIONS=".py"
CC_LINT_COMMAND="ruff check \\\$1"
CC_TEST_COMMAND="pytest"
CC_TEST_PATTERN="tests/**/*.py"
CC_DATABASE="none"
CC_ARCHITECTURE="ddd"
CC_SRC_ROOT="src"
CC_TEST_ROOT="tests"
CC_AGENTS="coordinator"
CC_SKILLS="${3}"
CC_HOOKS="setup-env validate-bash"
CC_MAIN_BRANCH="main"
CC_COMMIT_FORMAT="conventional"
CC_COMMIT_SCOPES="api core"
CC_ENABLE_CICD="false"
CC_MONITORING="false"
EOF
}

new_project() {
    # new_project <name> <platform> <skills>
    mkdir -p "$T/$1"
    git -C "$T/$1" init --quiet
    write_conf "$T/$1" "$2" "$3"
}

# installer <install.sh|update.sh> <project dir>; prints the exit code
installer() {
    local rc=0
    TMPDIR="$T/pack-tmp" STUB_LOG="$T/pack-log" PATH="$T/stubs:$PATH" \
        bash "${ROOT_DIR}/$1" "$2" < /dev/null > /dev/null 2>&1 || rc=$?
    echo "$rc"
}

mkdir -p "$T/pack-tmp" "$T/pack-log"
for platform in claude aider intellij vscode; do
    new_project "install-${platform}" "$platform" "delegate"
    installer install.sh "$T/install-${platform}" > "$T/install-${platform}.rc" &
done

# update.sh: installed without delegate, which is selected afterwards
new_project update claude "session-resume"
(
    rc="$(installer install.sh "$T/update")"
    [ ! -e "$T/update/.claude/skills/delegate" ] || rc="delegate installed although unselected"
    echo "$rc" > "$T/update.pre"
    chmod u+w "$T/update/cognitive-core.conf"
    write_conf "$T/update" claude "session-resume delegate"
    installer update.sh "$T/update" > "$T/update.rc"
) &

# =============================================================================
# Section 1: off by default
# =============================================================================

rm -f "$P/cognitive-core.conf"
run vibe "q" ci.log
expect_refused "off: no conf" "delegation is off"

set_conf 'CC_PROJECT_NAME="x"'
run vibe "q" ci.log
expect_refused "off: conf without CC_DELEGATE_CLIENTS" "delegation is off"

set_conf 'CC_DELEGATE_CLIENTS=""'
run vibe "q" ci.log
expect_refused "off: empty CC_DELEGATE_CLIENTS" "delegation is off"

export CC_DELEGATE_CLIENTS="vibe"
set_conf 'CC_PROJECT_NAME="x"'
run vibe "q" ci.log
expect_refused "off: the environment cannot enable it" "delegation is off"
rm -f "$P/cognitive-core.conf"
run vibe "q" ci.log
expect_refused "off: the environment cannot enable it without a conf" "delegation is off"
unset CC_DELEGATE_CLIENTS

put "$HOME/.cognitive-core/defaults.conf" 'CC_DELEGATE_CLIENTS="vibe"'
run vibe "q" ci.log
expect_refused "off: user defaults.conf cannot enable it" "delegation is off"
rm -rf "$HOME/.cognitive-core"

mkdir -p "$T/other"
git -C "$T/other" init --quiet
put "$T/other/cognitive-core.conf" 'CC_DELEGATE_CLIENTS="vibe"'
export GIT_DIR="$T/other/.git" GIT_WORK_TREE="$T/other"
run vibe "q" ci.log
expect_refused "off: GIT_DIR cannot borrow another project's conf" "delegation is off"
unset GIT_DIR GIT_WORK_TREE

enable 'CC_DELEGATE_DENY="licensed/**"'
put "$P/licensed/book.txt"
export CC_DELEGATE_DENY=""
run vibe "q" licensed/book.txt
expect_refused "env cannot shrink the project's deny list" "deny list"
export DEFAULT_DENY=""
run vibe "q" .env
expect_refused "env cannot remove the default deny list" "deny list"
unset CC_DELEGATE_DENY DEFAULT_DENY

enable
export CC_DELEGATE_MAX_PRICE="999" CC_DELEGATE_MAX_TURNS="999"
run vibe "q" ci.log
assert_contains "env cannot raise the price limit" \
    "$(tr '\n' ' ' < "$STUB_LOG/args")" "--max-price 0.25 --max-turns 3 "
unset CC_DELEGATE_MAX_PRICE CC_DELEGATE_MAX_TURNS

rm -f "$P/cognitive-core.conf"
put "$P/.claude/cognitive-core.conf" 'CC_DELEGATE_CLIENTS="vibe"'
run vibe "q" ci.log
expect_sent "conf in .claude/ is read" "LOG-LINE-MARKER"
set_conf 'CC_DELEGATE_CLIENTS=""'
run vibe "q" ci.log
expect_refused "root conf wins over .claude/ conf" "delegation is off"
rm -rf "$P/.claude"

# =============================================================================
# Section 2: clients
# =============================================================================

set_conf 'CC_DELEGATE_CLIENTS="codex agy vibe gemini"'
run gemini "q" ci.log
expect_refused "unknown client, even when listed" "unknown client 'gemini'"
run "vibe codex" "q" ci.log
expect_refused "two names as one client" "unknown client"

set_conf 'CC_DELEGATE_CLIENTS="codex agy"'
run vibe "q" ci.log
expect_refused "disabled client: no fallback to another" "client 'vibe' is disabled"
set_conf 'CC_DELEGATE_CLIENTS="vibex myvibe"'
run vibe "q" ci.log
expect_refused "disabled client: names are not substrings" "client 'vibe' is disabled"

set_conf 'CC_DELEGATE_CLIENTS="codex vibe agy"'
STUB_PATH="$T/stubs-novibe:$T/tools"
run vibe "q" ci.log
expect_refused "not installed client: no fallback to another" "client 'vibe' is not installed"
STUB_PATH="$T/stubs:$T/tools"

enable
run vibe
expect_refused "usage: question missing" "usage:"
run vibe ""
expect_refused "empty question" "question is empty"

# =============================================================================
# Section 3: deny list
# =============================================================================

n=0
for path in \
    .env .env.local .ENV prod.env config/deep/.env \
    server.pem tls/site.KEY cert.p12 app.keystore vault.kdbx backup.gpg site.crt \
    id_rsa keys/id_ed25519.pub .ssh/config .aws/config .git/config \
    .netrc .npmrc .git-credentials .mcp.json infra/terraform.tfstate.backup prod.tfvars \
    credentials.json config/Credentials/db.yml my-secrets.yaml api_token \
    auth/token.json service-account-ci.json sub/cognitive-core.conf \
    prod.env.local server.pem.bak passwords.txt api-keys.json deploy_key token_cache.json \
    auth.json .config/gh/hosts.yml prod.kubeconfig keys/app.jceks \
    ; do
    n=$((n + 1))
    put "$P/deny/${n}/${path}" "FAKE-SECRET-MARKER"
    queue_refused "default deny: ${path}" "deny/${n}/${path}"
done
check_queued
assert_eq "a refusal never prints file content" "" "$LEAKS"

# Ordinary names are not caught
allowed="src/tokenizer.py environment.md .github/x.yml ci.log"
for path in $allowed; do
    [ "$path" = "ci.log" ] || put "$P/$path" "ALLOWED:${path}"
done
# shellcheck disable=SC2086  # split into one argument per file
run vibe "q" $allowed
expect_sent "ordinary names are allowed" "LOG-LINE-MARKER"
missing=""
for path in $allowed; do
    grep -qF -e "===== FILE: ${path} =====" "$STUB_LOG/stdin" 2>/dev/null || missing="${missing} ${path}"
done
assert_eq "every allowed file is in the prompt" "" "$missing"

run vibe "q" ci.log environment.md .env src/tokenizer.py
expect_refused "one denied file among allowed ones stops the call" "refused by the deny list"

# Project globs
enable 'CC_DELEGATE_DENY="licensed/** *.csv data/**/raw ./private/ /**/vendor-x/**"'
n=0
for path in licensed/book.txt sub/licensed/a/b.txt \
    report.csv deep/dir/Report.CSV data/raw/x.txt data/a/b/raw/x.txt data/raw \
    private/a.txt vendor-x/a.txt; do
    n=$((n + 1))
    put "$P/g/${n}/${path}"
    queue_refused "project deny: ${path}" "g/${n}/${path}"
done
mkdir -p "$P/unrelated"
queue_refused "project deny: reached with .." "unrelated/../licensed/book.txt"
check_queued
rm -rf "$P/g"
put "$P/g/data/cooked/x.txt" "COOKED-MARKER"
put "$P/g/unlicensed.txt" "UNLICENSED-MARKER"
run vibe "q" g/data/cooked/x.txt g/unlicensed.txt
expect_sent "project deny: near misses are allowed" "UNLICENSED-MARKER"
run vibe "q" .env
expect_refused "defaults still apply when the project adds globs" "refused by the deny list"

# shellcheck disable=SC2088,SC2016  # the globs must stay literal
for glob in '*.{csv,xls}' '!keep.csv' 'a\b' '../x' '**/' '/' '.' '*.csv,*.pdf' '*.csv;*.pdf' '"*.csv"' \
    '~/x' '$HOME/x' 'data//raw' 'data/./raw' 'a/**/**/b' "$(cd "$P" && pwd -P)/licensed/**"; do
    printf 'CC_DELEGATE_CLIENTS="vibe"\nCC_DELEGATE_DENY='\''%s'\''\n' "$glob" > "$P/cognitive-core.conf"
    run vibe "q" ci.log
    expect_refused "unsupported glob is an error: ${glob}" "CC_DELEGATE_DENY"
done

set_conf 'CC_DELEGATE_CLIENTS="vibe"' 'CC_DELEGATE_DENY=(*.xls *.csv)'
run vibe "q" ci.log
expect_refused "deny list as an array is an error" "not an array"

put "$P/customer data/a.txt"
set_conf 'CC_DELEGATE_CLIENTS="vibe"' 'CC_DELEGATE_DENY="customer?data/**"'
run vibe "q" "customer data/a.txt"
expect_refused "? stands for a space in a project glob" "refused by the deny list"

set_conf 'CC_DELEGATE_CLIENTS="vibe"' 'DEFAULT_DENY=""'
run vibe "q" .env
expect_refused "conf cannot empty the built-in list" "cannot load"
set_conf 'CC_DELEGATE_CLIENTS="vibe"' 'IFS=,'
run vibe "q" .env
expect_refused "conf cannot break the built-in list with IFS" "refused by the deny list"

# =============================================================================
# Section 4: paths and symlinks
# =============================================================================

enable
put "$T/outside/notes.txt" "OUTSIDE-SECRET-MARKER"
put "$P/secrets/plain.txt" "FAKE-SECRET-MARKER"
put "$P/sub/inner.txt" "INNER-MARKER"
put "$P/harmless.txt" "HARMLESS-MARKER"

ln -s .env "$P/link-env"
run vibe "q" link-env
expect_refused "symlink to a denied file" "refused by the deny list"
ln -s "$T/outside/notes.txt" "$P/link-out"
run vibe "q" link-out
expect_refused "symlink to a file outside" "outside the project"
ln -s ../../outside/notes.txt "$P/sub/link-out-rel"
run vibe "q" sub/link-out-rel
expect_refused "relative symlink to a file outside" "outside the project"
ln -s "$T/outside" "$P/dir-out"
run vibe "q" dir-out/notes.txt
expect_refused "file behind a symlinked directory outside" "outside the project"
ln -s secrets "$P/innocent"
run vibe "q" innocent/plain.txt
expect_refused "file behind a symlinked denied directory" "refused by the deny list"
ln -s .env "$P/chain2"
ln -s chain2 "$P/chain1"
run vibe "q" chain1
expect_refused "symlink chain to a denied file" "refused by the deny list"
ln -s loop-b "$P/loop-a"
ln -s loop-a "$P/loop-b"
run vibe "q" loop-a
expect_refused "symlink loop" "cannot resolve file"
mkdir -p "$P/named"
ln -s ../harmless.txt "$P/named/.env"
run vibe "q" named/.env
expect_refused "link called .env to a harmless file" "refused by the deny list"
ln -s sub/inner.txt "$P/link-ok"
run vibe "q" link-ok
expect_sent "symlink to an allowed file inside" "INNER-MARKER"

run vibe "q" ../outside/notes.txt
expect_refused "relative path outside with .." "outside the project"
run vibe "q" sub/../../outside/notes.txt
expect_refused "path leaving the project through a subdirectory" "outside the project"
run vibe "q" "$T/outside/notes.txt"
expect_refused "absolute path outside" "outside the project"
put "$T/project-sibling/a.txt"
run vibe "q" "$T/project-sibling/a.txt"
expect_refused "sibling directory sharing the root's prefix" "outside the project"
run vibe "q" "$P/harmless.txt"
expect_sent "absolute path inside" "HARMLESS-MARKER"
ln -s "$P" "$T/project-link"
run_in "$T/project-link" vibe "q" "$T/project-link/harmless.txt"
expect_sent "project reached through a symlink" "HARMLESS-MARKER"

ln "$P/.env" "$P/hard.txt"
run vibe "q" hard.txt
expect_refused "hard link to a denied file" "several hard links"
rm -f "$P/hard.txt"

run vibe "q" sub
expect_refused "directory" "not a readable regular file"
run vibe "q" nope.txt
expect_refused "missing file" "not a readable regular file"

# The marker is assembled so that secret scanners ignore this file
K="PRIV"
put "$P/innocent.txt" "-----BEGIN RSA ${K}ATE KEY-----"
run vibe "q" innocent.txt
expect_refused "file containing a private key" "contains a private key"
printf 'text\n  -----BEGIN %sATE KEY----- FAKE\n' "$K" > "$P/innocent.txt"
run vibe "q" ci.log innocent.txt
expect_refused "private key in the second file, mid-line" "contains a private key"

put "$P/my notes/a file.txt" "SPACE-MARKER"
run vibe "q" "my notes/a file.txt"
expect_sent "names with spaces" "SPACE-MARKER"
put "$P/-n" "DASH-MARKER"
run vibe "q" -n
expect_sent "name with a leading dash" "DASH-MARKER"

# A trailing newline must not make the script check one path and read another
run vibe "q" "link-out"$'\n'
expect_refused "trailing newline: symlink outside stays refused" "delegate:"
run vibe "q" "link-env"$'\n'
expect_refused "trailing newline: symlink to .env stays refused" "delegate:"
run vibe "q" "sub"$'\n'"/link-out-rel"
expect_refused "newline in a directory name: symlink stays refused" "delegate:"

# A trailing slash makes the shell's symlink test miss the link
for arg in link-env/ link-env// link-out/ link-out// "$P/link-out/" ../project/link-env/; do
    run vibe "q" "$arg"
    expect_refused "trailing slash on a symlink: ${arg#"$P"}" "delegate:"
done

put "$P/putty.txt" "PuTTY-User-Key-File-3: ssh-rsa"
run vibe "q" putty.txt
expect_refused "PuTTY private key" "contains a private key"

# A check whose tool fails refuses the file
for tool in grep find; do
    mkdir -p "$T/broken-${tool}"
    printf '#!/bin/bash\nexit 2\n' > "$T/broken-${tool}/${tool}"
    chmod +x "$T/broken-${tool}/${tool}"
    saved_path="$STUB_PATH"
    STUB_PATH="$T/broken-${tool}:${STUB_PATH}"
    run vibe "q" harmless.txt
    expect_refused "failing ${tool} refuses the file" "delegate:"
    STUB_PATH="$saved_path"
done

# =============================================================================
# Section 5: the vibe call
# =============================================================================

enable
reset_stub
run vibe "Which test failed?" ci.log
assert_eq "exact vibe arguments, default limits" \
    "$(printf '%s\n' -p --agent plan --disabled-tools '*' --max-price 0.25 --max-turns 3 --output text)" \
    "$(cat "$STUB_LOG/args")"
assert_eq "never auto-approve, yolo, trust or add-dir" "" \
    "$(grep -E -e '^--(auto-approve|yolo|trust|add-dir)' "$STUB_LOG/args" || true)"
cwd="$(cat "$STUB_LOG/cwd")"
case "$cwd" in
    "$P"|"$P"/*) _fail "working directory is outside the project" "$cwd" ;;
    "$T/tmp"/*) _pass "working directory is outside the project" ;;
    *) _fail "working directory is outside the project" "$cwd" ;;
esac
assert_eq "working directory is an empty repository" ".git" "$(cat "$STUB_LOG/listing")"
assert_eq "it is its own git root, no outer repository is searched" "$cwd" "$(cat "$STUB_LOG/toplevel")"
assert_contains "question arrives on stdin" "$(sent)" "Question: Which test failed?"
assert_contains "file content arrives on stdin" "$(sent)" "LOG-LINE-MARKER"
assert_not_contains "question is not in the arguments" "$(cat "$STUB_LOG/args")" "Which test failed?"
assert_not_contains "content is not in the arguments" "$(cat "$STUB_LOG/args")" "LOG-LINE-MARKER"

enable 'CC_DELEGATE_MAX_PRICE="1.5"' 'CC_DELEGATE_MAX_TURNS="7"'
run vibe "q"
assert_contains "configured limits are passed" \
    "$(tr '\n' ' ' < "$STUB_LOG/args")" "--max-price 1.5 --max-turns 7 "

for bad in 0 0.00 -1 abc '1;id' '.5'; do
    enable "CC_DELEGATE_MAX_PRICE='${bad}'"
    run vibe "q" ci.log
    expect_refused "invalid price limit: ${bad}" "CC_DELEGATE_MAX_PRICE"
done
for bad in 0 -1 1.5 abc '3 --yolo'; do
    enable "CC_DELEGATE_MAX_TURNS='${bad}'"
    run vibe "q" ci.log
    expect_refused "invalid turn limit: ${bad}" "CC_DELEGATE_MAX_TURNS"
done

enable
# shellcheck disable=SC2016  # the metacharacters must stay literal
question='$(touch PWNED1) `touch PWNED2`; touch PWNED3 | "q" * --yolo'
run vibe "$question"
assert_contains "shell metacharacters stay literal" "$(sent)" "$question"
assert_eq "nothing in the question was executed" "" "$(find "$T" -name 'PWNED*')"
assert_not_contains "question text adds no argument" "$(cat "$STUB_LOG/args")" "yolo"

put "$P/mention.txt" "see @.env and @sub/inner.txt"
printf 'reply to @\xe2\x80\x8bsomeone\n' > "$STUB_LOG/reply"
run vibe "look at @.env" mention.txt
assert_eq "no @path mention survives in the prompt" "0" \
    "$(LC_ALL=C grep -c -e '@\.env' -e '@sub' "$STUB_LOG/stdin" || true)"
assert_contains "mentions keep their text" "$(sent)" "sub/inner.txt"
assert_eq "the marker is removed from the answer" "reply to @someone" "$OUT"
rm -f "$STUB_LOG/reply"

run_in "$P/sub" vibe "q" inner.txt
expect_sent "from a subdirectory: conf and relative path work" "===== FILE: sub/inner.txt ====="
run_in "$P/sub" vibe "q" ../.env
expect_refused "from a subdirectory: ../.env is refused" "refused by the deny list"

# Outside git the current directory is the project
mkdir -p "$T/plain"
put "$T/plain/cognitive-core.conf" 'CC_DELEGATE_CLIENTS="vibe"'
put "$T/plain/a.txt" "PLAIN-MARKER"
run_in "$T/plain" vibe "q" a.txt
expect_sent "works in a directory without git" "PLAIN-MARKER"

# =============================================================================
# Section 6: output, failures, size, cleanup
# =============================================================================

printf 'line one\nline two\n' > "$STUB_LOG/reply"
echo "CLIENT-NOISE" > "$STUB_LOG/reply-err"
run vibe "q" ci.log
assert_exit_code "success exits 0" "0" "$RC"
assert_eq "stdout is only the answer" "line one"$'\n'"line two" "$OUT"
assert_eq "client noise is not shown on success" "" "$ERR"

echo "partial answer" > "$STUB_LOG/reply"
echo "BOOM-REASON" > "$STUB_LOG/reply-err"
echo 3 > "$STUB_LOG/reply-rc"
run vibe "q" ci.log
assert_exit_code "client failure exits 1" "1" "$RC"
assert_eq "client failure: nothing on stdout" "" "$OUT"
assert_contains "client failure: its stderr is shown" "$ERR" "BOOM-REASON"
assert_contains "client failure: clear message" "$ERR" "client 'vibe' failed (exit 3)"
assert_eq "client failure: no other client is tried" "vibe " "$(ran)"
reset_stub

printf '  \n\n' > "$STUB_LOG/reply"
run vibe "q" ci.log
assert_exit_code "empty answer exits 1" "1" "$RC"
assert_eq "empty answer: nothing on stdout" "" "$OUT"
assert_contains "empty answer: clear message" "$ERR" "returned no answer"
reset_stub

head -c 1048576 /dev/zero | tr '\0' 'a' > "$P/big.txt"
run vibe "q" big.txt
expect_refused "input over 1 MiB" "larger than"
head -c 1000000 /dev/zero | tr '\0' 'a' > "$P/big.txt"
run vibe "q" big.txt
assert_exit_code "input just under 1 MiB is accepted" "0" "$RC"
rm -f "$P/big.txt"

assert_eq "no temporary directory is left behind" "" "$(ls -A "$T/tmp")"

# =============================================================================
# Section 6b: the codex and agy calls
# =============================================================================

# Exact arguments: an added option can switch a tool back on.
# The limits come from the defaults, not from the environment.
set_conf 'CC_DELEGATE_CLIENTS="codex agy"'
export CC_DELEGATE_MAX_TOKENS=999999 CC_DELEGATE_MAX_SECONDS=999999

run codex "Which test failed?" ci.log
assert_eq "codex: answer on stdout" "0 STUB-ANSWER codex " "$RC $OUT $(ran)"
want="$(
    printf '%s\n' exec --sandbox read-only --ephemeral --skip-git-repo-check \
        --ignore-user-config --ignore-rules --no-subagents
    for feature in shell_tool unified_exec view_image apps plugins browser_use computer_use \
        image_generation multi_agent goals hooks sleep_tool tool_suggest code_mode_host; do
        printf '%s\n' --disable "$feature"
    done
    printf '%s\n' --web-search disabled \
        -c 'features.rollout_budget={enabled=true,limit_tokens=200000,reminder_at_remaining_tokens=[]}' -
)"
assert_eq "codex: exact arguments, default limit" "$want" "$(cat "$STUB_LOG/args")"
assert_contains "codex: question and content arrive on stdin" "$(sent)" "LOG-LINE-MARKER"
assert_eq "codex: working directory is an empty repository" ".git" "$(cat "$STUB_LOG/listing")"

agy_reply() { printf '{"event":"init","init":{}}\n{"event":"result","result":%s}\n' "$1" > "$STUB_LOG/reply"; }
agy_reply '{"status":"SUCCESS","response":"line \"one\"\nna\u00efve"}'
run agy 'Say "hi"' ci.log
assert_eq "agy: answer is decoded" $'0 line "one"\nna\xc3\xafve agy ' "$RC $OUT $(ran)"
want="$(printf '%s\n' --no-server --disable-slash-commands --agent cc-delegate --settings \
    '{"permissions":{"allow":[],"ask":[],"deny":["read_file(*)","write_file(*)","read_url(*)","execute_url(*)","download_url(*)","command(*)","unsandboxed(*)","mcp(*)"]}}' \
    --input-format stream-json --output-format stream-json --print-timeout 120s)"
assert_eq "agy: exact arguments, default limit" "$want" "$(cat "$STUB_LOG/args")"
assert_eq "agy: one agent file" "cc-delegate.md" "$(cat "$STUB_LOG/agent-files")"
assert_eq "agy: exact agent: no tools, nothing from the user's setup" "$(printf '%s\n' '---' 'name: cc-delegate' \
    'description: Answers from the message only' 'tools: []' 'mainAgent: true' 'subagent: false' \
    'inheritCustomizations: false' '---' '' '# System Prompt' \
    'Answer the question from the text in the message only.')" "$(cat "$STUB_LOG/agent")"
assert_contains "agy: the prompt is one JSON message" "$(sent)" '{"event": "user", "message": {"content": "Answer the'
assert_contains "agy: quotes in the question are encoded" "$(sent)" 'Say \"hi\"'
assert_contains "agy: content arrives on stdin" "$(sent)" "LOG-LINE-MARKER"
unset CC_DELEGATE_MAX_TOKENS CC_DELEGATE_MAX_SECONDS

set_conf 'CC_DELEGATE_CLIENTS="codex agy"' 'CC_DELEGATE_MAX_TOKENS="777"' 'CC_DELEGATE_MAX_SECONDS="9"'
run codex "q" ci.log
assert_contains "codex: configured token limit is passed" "$(cat "$STUB_LOG/args")" "limit_tokens=777,"
run agy "q" ci.log
assert_contains "agy: configured time limit is passed" "$(tr '\n' ' ' < "$STUB_LOG/args")" "--print-timeout 9s "

# The model could read the resources of a configured MCP server
for list in "m  stdio  enabled  /bin/server" "" $'No MCP servers configured.\nm  stdio'; do
    printf '%s\n' "$list" > "$STUB_LOG/mcp"
    run agy "q" ci.log
    assert_eq "agy: not run when MCP servers are listed or unclear: '${list}'" "1  " "$RC $OUT $(ran)"
    assert_contains "agy: the reason is named: '${list}'" "$ERR" "MCP servers configured"
done
rm -f "$STUB_LOG/mcp"

# agy exits 0 in all of these cases
for reply in '{"status":"SUCCESS","response":"PARTIAL","finished_reason":"print_timeout"}' \
    '{"status":"ERROR","response":"X"}' '{"status":"SUCCESS","response":"X","error":"quota"}' \
    '{"response":"X"}'; do
    agy_reply "$reply"
    run agy "q" ci.log
    assert_eq "agy: not a success, nothing is printed: ${reply}" "1 " "$RC $OUT"
done
echo "not json" > "$STUB_LOG/reply"
run agy "q" ci.log
assert_eq "agy: unreadable output fails" "1 " "$RC $OUT"

agy_reply '{"status":"SUCCESS","response":"x"}'
echo 4 > "$STUB_LOG/reply-rc"
for client in codex agy; do
    run "$client" "q" ci.log
    assert_eq "${client}: a failing client fails the call" "1 " "$RC $OUT"
    assert_contains "${client}: the exit code is named" "$ERR" "client '${client}' failed (exit 4)"
done
rm -f "$STUB_LOG/reply-rc"

mkdir -p "$T/evil"
echo 'raise SystemExit(7)' > "$T/evil/json.py"
export PYTHONPATH="$T/evil"
run agy "q" ci.log
assert_eq "agy: PYTHONPATH modules are not imported" "0 x" "$RC $OUT"
unset PYTHONPATH

printf 'BAD-\377-BYTE\n' > "$P/bytes.log"
agy_reply '{"status":"SUCCESS","response":"a\ud800b"}'
run agy "q" bytes.log
assert_eq "agy: invalid UTF-8 in and a lone surrogate out do not fail" "0 a?b" "$RC $OUT"

# Size: agy cuts long prompts without an error, so what counts is what it receives
agy_reply '{"status":"SUCCESS","response":"x"}'
head -c 179000 /dev/zero | tr '\0' 'a' > "$P/big.txt"
run agy "q" big.txt
assert_eq "agy: 179000 bytes are accepted" "0 x" "$RC $OUT"
head -c 181000 /dev/zero | tr '\0' 'a' > "$P/big.txt"
run codex "q" big.txt
assert_exit_code "codex: the agy limit does not apply" "0" "$RC"
run agy "q" big.txt
expect_refused "agy: 181000 bytes are refused" "the limit for agy"
head -c 60000 /dev/zero | tr '\0' '@' > "$P/big.txt"
run agy "q" big.txt
expect_refused "agy: size is measured after @ grows" "the limit for agy"
head -c 70000 /dev/zero | LC_ALL=C tr '\0' '\351' > "$P/big.txt"
run agy "q" big.txt
expect_refused "agy: size is measured after invalid bytes grow" "the limit for agy"
rm -f "$P/big.txt" "$P/bytes.log"

mkdir -p "$P/reltmp"
export TMPDIR=reltmp
run agy "q" ci.log
assert_eq "agy: a relative TMPDIR works" "0 x" "$RC $OUT"
export TMPDIR="$T/tmp"
rm -rf "$P/reltmp"

mkdir -p "$T/tools-nopy"
for tool in "$T"/tools/*; do
    [ "${tool##*/}" = python3 ] || ln -s "$(readlink "$tool")" "$T/tools-nopy/${tool##*/}"
done
STUB_PATH="$T/stubs:$T/tools-nopy"
run agy "q" ci.log
expect_refused "agy: refused without python3" "needs python3"
STUB_PATH="$T/stubs:$T/tools"

run codex "q" .env
expect_refused "codex: the deny list applies" "refused by the deny list"
run agy "q" .env
expect_refused "agy: the deny list applies" "refused by the deny list"
for setting in MAX_TOKENS MAX_SECONDS; do
    set_conf 'CC_DELEGATE_CLIENTS="codex agy"' "CC_DELEGATE_${setting}='1};x'"
    run codex "q" ci.log
    expect_refused "invalid limit: ${setting}" "CC_DELEGATE_${setting}"
done
reset_stub
assert_eq "codex and agy leave no temporary directory" "" "$(ls -A "$T/tmp")"

# =============================================================================
# Section 7: settings documented
# =============================================================================

example="${ROOT_DIR}/cognitive-core.conf.example"
for setting in CLIENTS DENY MAX_PRICE MAX_TURNS MAX_TOKENS MAX_SECONDS; do
    assert_matches "conf example documents CC_DELEGATE_${setting}" \
        "$(cat "$example")" "^CC_DELEGATE_${setting}="
done
assert_eq "conf example leaves delegation off" 'CC_DELEGATE_CLIENTS=""' \
    "$(grep '^CC_DELEGATE_CLIENTS=' "$example")"

# =============================================================================
# Section 8: install.sh and update.sh
# =============================================================================

check_installed() {
    # check_installed <label> <installed skill dir>
    if cmp -s "$DELEGATE" "$2/delegate.sh" && cmp -s "${SKILL_DIR}/SKILL.md" "$2/SKILL.md" \
        && [ -x "$2/delegate.sh" ]; then
        _pass "$1"
    else
        _fail "$1" "missing, different or not executable: $2"
    fi
}

wait
for platform in claude aider intellij vscode; do
    case "$platform" in
        claude) idir=".claude" ;;
        *) idir=".cognitive-core" ;;
    esac
    proj="$T/install-${platform}"
    assert_exit_code "[${platform}] install exits 0" "0" "$(cat "${proj}.rc")"
    check_installed "[${platform}] install.sh installs both files, script executable" \
        "${proj}/${idir}/skills/delegate"
done

assert_exit_code "update fixture: install exits 0, delegate unselected" "0" "$(cat "$T/update.pre")"
if command -v python3 &>/dev/null; then
    assert_exit_code "update exits 0" "0" "$(cat "$T/update.rc")"
    check_installed "update.sh adds the newly selected skill" "$T/update/.claude/skills/delegate"
else
    _skip "python3 not available (needed for update.sh)"
fi
assert_eq "install and update never run a client" "" "$(find "$T/pack-log" -type f)"

suite_end
