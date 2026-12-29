#!/bin/bash
# =============================================================================
# _provider-lib.sh - Shared library for project-board providers
#
# Provides: config loading, JSON output helpers, status key mapping,
#           provider validation, and common utilities.
#
# Sourced by each provider script. Never executed directly.
# =============================================================================

# ---- Config Loading ----

_pb_load_config() {
    local dir="${PROJECT_DIR:-.}"
    local conf
    # Only the conf sets these two, never the environment (#476). The folder is noted before the
    # conf runs, which may use the same variable names
    unset CC_REQUIRE_HUMAN_APPROVAL CC_REQUIRE_CLOSURE_VERIFICATION
    _PB_GATE_DIR=$(CDPATH='' cd -- "$dir" 2>/dev/null && pwd) || _PB_GATE_DIR="$dir"
    for conf in "$dir/cognitive-core.conf" "$dir/.claude/cognitive-core.conf" "$HOME/.cognitive-core/defaults.conf"; do
        if [[ -f "$conf" ]]; then
            # shellcheck source=/dev/null
            source "$conf"
            # CC_BOARD_PROVIDER is the old name of CC_PROJECT_BOARD_PROVIDER
            CC_PROJECT_BOARD_PROVIDER="${CC_PROJECT_BOARD_PROVIDER:-${CC_BOARD_PROVIDER:-}}"
            return 0
        fi
    done
    _pb_die "cognitive-core.conf not found in $dir or ~/.cognitive-core/"
}

# >>> effective gates (identical in validate-bash.sh and _provider-lib.sh)
# A branch must not switch the approval gate or the closure check off: when the conf of the folder
# does, the conf on the default branch of origin has to say so too (#476). Read as text, never run.
# This stops a changed setting, not a hostile branch: that one could change this script as well.

# git for the project folder, whatever repository the environment names; never fetches
_cc_gates_git() {
    env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY \
        -u GIT_NAMESPACE GIT_NO_LAZY_FETCH=1 git -C "$_GATE_DIR" "$@" 2>/dev/null
}

# Prints the conf of the default branch. Returns 1 when the folder decides alone, 2 when the
# protection has to stay on; then it prints the reason.
_cc_gates_default_conf() {
    local dir ref="" name entry list
    command -v git >/dev/null 2>&1 || return 1
    if ! _cc_gates_git rev-parse --git-dir >/dev/null; then
        # No repository at all, or one that git cannot or will not read
        dir=$(CDPATH='' cd -- "$_GATE_DIR" 2>/dev/null && pwd -P) || return 1
        while [ -n "$dir" ]; do
            [ -e "$dir/.git" ] && { echo "git cannot read this repository"; return 2; }
            dir="${dir%/*}"
        done
        return 1
    fi
    list=$(_cc_gates_git for-each-ref --format='%(refname)' refs/remotes/origin) \
        || { echo "git cannot read the branches of origin"; return 2; }
    [ -n "$list" ] || return 1
    for name in HEAD main master; do
        ref=$(_cc_gates_git rev-parse -q --verify "refs/remotes/origin/${name}^{commit}") && break
        ref=""
    done
    [ -n "$ref" ] || { echo "the default branch of origin is unknown, run: git remote set-head origin -a"; return 2; }

    # Paths are relative to the project folder, so a project in a subfolder works
    list=$(_cc_gates_git ls-tree "$ref" -- cognitive-core.conf .claude/cognitive-core.conf) \
        || { echo "git cannot read the default branch"; return 2; }
    if [ -z "$list" ]; then
        # Not there yet: a conf that only this branch adds does not count before the merge
        entry=$(_cc_gates_git ls-files -- cognitive-core.conf .claude/cognitive-core.conf) \
            || { echo "git cannot read this repository"; return 2; }
        if [ -z "$entry" ] && _cc_gates_git rev-parse -q --verify 'HEAD^{commit}' >/dev/null; then
            entry=$(_cc_gates_git ls-tree HEAD -- cognitive-core.conf .claude/cognitive-core.conf) \
                || { echo "git cannot read this repository"; return 2; }
        fi
        [ -z "$entry" ] || return 0
        # The conf may lie behind a tracked link or submodule, where git does not show it
        for name in "$ref" HEAD; do
            case "$(_cc_gates_git ls-tree "$name" -- .claude || true)" in
                120000*|160000*) echo "the folder .claude is a link or a submodule"; return 2 ;;
            esac
        done
        return 1
    fi
    # Same order as the loader: the project folder before .claude/
    entry=$(printf '%s\n' "$list" | grep -v '\.claude/' || true)
    [ -n "$entry" ] || entry="$list"
    case "$entry" in 100*) ;; *) echo "the conf on the default branch is no plain file"; return 2 ;; esac
    entry="${entry%%$'\t'*}"
    _cc_gates_git cat-file blob "${entry##* }" || { echo "git cannot read the conf on the default branch"; return 2; }
}

# Usage: _cc_gates_value KEY <<< TEXT -> false, unset or other. One plain assignment of false is off.
_cc_gates_value() {
    awk -v key="$1" '
        { sub(/\r$/, "") }
        /^[ \t]*#/ { next }
        {
            rest = $0
            while (match(rest, key "[+:]?=")) { hits++; rest = substr(rest, RSTART + RLENGTH) }
            if ($0 ~ "^(export[ \t]+)?" key "=(false|\"false\"|\047false\047)([ \t]+#.*|[ \t]*)$") off = 1
            if ($0 ~ "^(export[ \t]+)?" key "=(\"\"|\047\047)?([ \t]+#.*|[ \t]*)$") empty = 1
        }
        END { print (hits == 0 || (hits == 1 && empty)) ? "unset" : (hits == 1 && off) ? "false" : "other" }'
}

# Usage: _cc_gates PROJECT_DIR, after the conf of the folder was loaded
# Sets _GATE_APPROVAL and _GATE_CLOSURE (on|off), and _GATE_NOTE when something stays on that the
# folder switches off. An unset closure check follows the approval gate, per conf.
_cc_gates() {
    local text approval closure rc=0
    _GATE_DIR="$1" _GATE_APPROVAL=on _GATE_NOTE=""
    [ "${CC_REQUIRE_HUMAN_APPROVAL:-}" != "false" ] || _GATE_APPROVAL=off
    case "${CC_REQUIRE_CLOSURE_VERIFICATION:-}" in
        "") _GATE_CLOSURE=$_GATE_APPROVAL ;;
        false) _GATE_CLOSURE=off ;;
        *) _GATE_CLOSURE=on ;;
    esac
    # Nothing is stricter than both on
    [ "$_GATE_APPROVAL$_GATE_CLOSURE" != "onon" ] || return 0

    text=$(_cc_gates_default_conf) || rc=$?
    [ "$rc" -ne 1 ] || return 0
    if [ "$rc" -ne 0 ]; then
        _GATE_APPROVAL=on _GATE_CLOSURE=on
        _GATE_NOTE="The conf switches the protection off, but it stays on: ${text:-git failed}."
        return 0
    fi
    approval=$(_cc_gates_value CC_REQUIRE_HUMAN_APPROVAL <<< "$text") || approval=other
    closure=$(_cc_gates_value CC_REQUIRE_CLOSURE_VERIFICATION <<< "$text") || closure=other
    [ "$closure" != "unset" ] || closure=$approval
    if [ "$_GATE_APPROVAL" = "off" ] && [ "$approval" != "false" ]; then _GATE_APPROVAL=on rc=1; fi
    if [ "$_GATE_CLOSURE" = "off" ] && [ "$closure" != "false" ]; then _GATE_CLOSURE=on rc=1; fi
    [ "$rc" -eq 0 ] || _GATE_NOTE="The conf switches the protection off, but the default branch does not. It counts after the merge and a git fetch."
}
# <<< effective gates

# Usage: _pb_approval_on -> 0 when the approval gate is on
_pb_approval_on() {
    _cc_gates "${_PB_GATE_DIR:-${PROJECT_DIR:-.}}"
    [[ -z "$_GATE_NOTE" ]] || _pb_warn "$_GATE_NOTE"
    [[ "$_GATE_APPROVAL" == "on" ]]
}

# ---- Output Helpers ----

_pb_json_kv() {
    # Output a simple key-value JSON object
    # Usage: _pb_json_kv key1 val1 key2 val2 ...
    local out="{"
    local first=true
    while [[ $# -ge 2 ]]; do
        $first || out+=","
        first=false
        out+="\"$1\":\"$2\""
        shift 2
    done
    out+="}"
    echo "$out"
}

_pb_json_escape() {
    local s="${1//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\t'/ }"
    s="${s//$'\r'/ }"
    printf '%s' "${s//$'\n'/ }"
}

_pb_error() {
    echo "{\"error\": \"$(_pb_json_escape "$1")\"}" >&2
}

# Exit 1: usage error, not found, refused
_pb_die() {
    _pb_error "$1"
    exit 1
}

# Exit 2: the backend failed (network, auth, rate limit). Report it, never work around it.
_pb_fail() {
    _pb_error "$1"
    exit 2
}

_pb_success() {
    echo "{\"ok\":true,\"message\":\"$(_pb_json_escape "$1")\"}"
}

# ---- HTTP (Jira, YouTrack) ----
# Prints the body of a 2xx answer. Returns 2 when the backend failed (network, auth, rate limit,
# server error, redirect to a login page), 1 when it refused the request (400, 404, 409, ...).
# Usage: _pb_http NAME curl-args...
_pb_http() {
    local name="$1" response http_code body rc=0
    shift
    response=$(curl -s -w "\n%{http_code}" "$@") || rc=$?
    if [[ $rc -ne 0 ]]; then
        _pb_error "$name is not reachable (curl exit $rc)"
        return 2
    fi
    http_code=$(echo "$response" | tail -1)
    body=$(echo "$response" | sed '$d')
    case "$http_code" in
        2[0-9][0-9]) echo "$body"; return 0 ;;
    esac
    _pb_error "$name API error (${http_code:-no answer}): $body"
    case "$http_code" in
        401|403|407|408|429) return 2 ;;
        4[0-9][0-9]) return 1 ;;
    esac
    return 2
}

# ---- Status Key Mapping ----
# Canonical status keys used across all providers.
# Each provider maps these to its own status IDs/transitions.

PB_STATUS_DISPLAY_NAMES=(
    "roadmap:Roadmap"
    "backlog:Backlog"
    "todo:Todo"
    "progress:In Progress"
    "testing:To Be Tested"
    "done:Done"
    "canceled:Canceled"
)

_pb_status_display_name() {
    local key="$1"
    local entry
    for entry in "${PB_STATUS_DISPLAY_NAMES[@]}"; do
        if [[ "${entry%%:*}" == "$key" ]]; then
            echo "${entry#*:}"
            return 0
        fi
    done
    echo "$key"
}

# Usage: _pb_valid_status_key KEY -> exit 0 when KEY is a canonical status key
_pb_valid_status_key() {
    local entry
    for entry in "${PB_STATUS_DISPLAY_NAMES[@]}"; do
        [[ "${entry%%:*}" == "$1" ]] && return 0
    done
    return 1
}

_pb_status_keys() {
    local entry out=""
    for entry in "${PB_STATUS_DISPLAY_NAMES[@]}"; do
        out+="${out:+|}${entry%%:*}"
    done
    echo "$out"
}

# Column name for a status key: the CC_*_STATUS_MAP override (key=Name|...), else the display name
# Usage: _pb_status_name_for_key KEY "$CC_GITHUB_STATUS_MAP"
_pb_status_name_for_key() {
    local key="$1" map="${2:-}" name="" pair
    if [[ -n "$map" ]]; then
        local -a pairs
        IFS='|' read -ra pairs <<< "$map"
        for pair in "${pairs[@]}"; do
            [[ "${pair%%=*}" == "$key" ]] && name="${pair#*=}"
        done
    fi
    [[ -n "$name" ]] || name=$(_pb_status_display_name "$key")
    echo "$name"
}

# Reverse-map a provider-native status name to a canonical key.
# Checks the active provider's CC_*_STATUS_MAP; falls back to display name match.
# Usage: _pb_canonical_status "Zu erledigen" -> "todo"
_pb_canonical_status() {
    local native="$1"
    local native_lower
    native_lower=$(echo "$native" | tr '[:upper:]' '[:lower:]')

    # Try provider-specific status map (covers custom Jira/YouTrack names)
    local parts=() map
    if declare -F _pb_status_map >/dev/null 2>&1; then
        # The provider's own map, including its default column names (#476)
        map=$(_pb_status_map)
    else
        [[ -n "${CC_JIRA_STATUS_MAP:-}" ]]    && parts+=("$CC_JIRA_STATUS_MAP")
        [[ -n "${CC_YOUTRACK_STATUS_MAP:-}" ]] && parts+=("$CC_YOUTRACK_STATUS_MAP")
        [[ -n "${CC_GITHUB_STATUS_MAP:-}" ]]  && parts+=("$CC_GITHUB_STATUS_MAP")
        map=$(IFS='|'; echo "${parts[*]:-}")
    fi
    if [[ -n "$map" ]]; then
        local pair first=""
        IFS='|' read -ra pairs <<< "$map"
        for pair in "${pairs[@]}"; do
            local k="${pair%%=*}"
            local v="${pair#*=}"
            local v_lower
            v_lower=$(echo "$v" | tr '[:upper:]' '[:lower:]')
            if [[ "$v_lower" == "$native_lower" ]]; then
                [[ -n "$first" ]] || first="$k"
                # One column for two keys: the approval check must not get lost
                [[ "$k" == "testing" ]] && first="testing"
            fi
        done
        if [[ -n "$first" ]]; then
            echo "$first"
            return 0
        fi
    fi

    # Fall back to display name table
    local entry
    for entry in "${PB_STATUS_DISPLAY_NAMES[@]}"; do
        local dk="${entry%%:*}"
        local dv="${entry#*:}"
        local dv_lower
        dv_lower=$(echo "$dv" | tr '[:upper:]' '[:lower:]')
        if [[ "$dv_lower" == "$native_lower" ]]; then
            echo "$dk"
            return 0
        fi
    done

    echo "$native"
}

# ---- Closure Guard ----
# Deterministic pre-check for pb_issue_close. Invoked by the router before
# dispatching to the provider's close function. Ensures:
#   0. Status and issue can be read; an unreadable answer never counts as "nothing open" (#476)
#   1. Terminal states (Done/Canceled) cannot be re-closed
#   2. Approval gate enforced when CC_REQUIRE_HUMAN_APPROVAL=true
#   3. Acceptance criteria (checkboxes, Jira task items) are all checked before closure
# Exemptions: --force flag (logged), "Canceled:" comment prefix (still needs a readable status)

# Usage: _pb_read COMMAND [ARGS...] -> output in _PB_OUT, the error message in _PB_ERR
_pb_read() {
    local err rc=0
    err=$(mktemp)
    _PB_OUT=$("$@" 2>"$err") || rc=$?
    # The message of the last {"error": "..."} line, else the last line
    _PB_ERR=$(grep '^{"error": "' "$err" | tail -n 1) || true
    [[ -n "$_PB_ERR" ]] || _PB_ERR=$(tail -n 1 "$err")
    _PB_ERR=$(printf '%s' "$_PB_ERR" | sed -e 's/^{"error": "//' -e 's/"}$//' | cut -c1-300)
    rm -f "$err"
    return "$rc"
}

# One line per event in the security log of the install, next to the hooks' entries
# Usage: _pb_security_log EVENT DETAIL
_pb_security_log() {
    local root="${PROJECT_DIR:-.}" dir=".claude"
    [[ ! -d "$root/.claude" && -d "$root/.cognitive-core" ]] && dir=".cognitive-core"
    dir="$root/$dir/cognitive-core"
    { mkdir -p "$dir" && printf '%s [WARN] %s: %s\n' "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" "$1" \
        "$(printf '%s' "$2" | tr '\n\r' '  ')" >> "$dir/security.log"; } 2>/dev/null \
        || echo '{"warning":"The security log could not be written"}' >&2
}

_pb_warn() {
    echo "{\"warning\":\"$(_pb_json_escape "$1")\"}" >&2
}

_pb_closure_guard() {
    local number="${1:?Issue number required}"
    shift
    local comment="" force="false"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --comment) comment="${2:-}"; shift; [[ $# -gt 0 ]] && shift ;;
            --force)   force="true"; shift ;;
            *)         shift ;;
        esac
    done

    # Cancel path: exempt from approval gate (but not terminal state check)
    local is_cancel="false"
    if [[ "$comment" == Canceled:* ]]; then
        is_cancel="true"
    fi

    # Force flag: bypass all guards (audit logged)
    if [[ "$force" == "true" ]]; then
        _pb_security_log "closure-guard-force" "Issue #$number: close with --force, no checks. Comment: ${comment:-none}"
        _pb_warn "Closure guard bypassed with --force"
        return 0
    fi

    # Guard 0/1: board status. Fail closed: only "not on the board" (GitHub) goes on without one
    local current_status="" canonical_status=""
    if _pb_read pb_board_status "$number"; then
        current_status=$(python3 -I -c '
import json, sys
status = json.load(sys.stdin)["status"]
sys.exit(1) if not isinstance(status, str) or not status else print(status)
' <<< "$_PB_OUT" 2>/dev/null) || _pb_fail "Cannot close #$number - the board status is unreadable; retry later"
        canonical_status=$(_pb_canonical_status "$current_status")
    elif [[ $? -eq 1 && "$_PB_ERR" == *"not found on board"* ]]; then
        _pb_warn "Issue #$number is not on the board; the approval check does not apply"
    else
        _pb_fail "Cannot close #$number - board status unavailable (backend failure); retry later${_PB_ERR:+: $_PB_ERR}"
    fi

    if [[ "$canonical_status" == "done" ]]; then
        _pb_die "Cannot close #$number - already Done ($current_status)"
    fi
    if [[ "$canonical_status" == "canceled" ]]; then
        _pb_die "Cannot close #$number - already Canceled ($current_status)"
    fi
    [[ "$is_cancel" == "true" ]] && return 0

    # Guard 2: Approval gate - only enforced for "testing" (To Be Tested) status.
    # Issues in other statuses (todo, progress, backlog) can be closed without approval.
    # This is intentional: only code-complete items need human verification.
    if [[ -n "$current_status" ]] \
        && { [[ "$canonical_status" == "testing" ]] || ! _pb_valid_status_key "$canonical_status"; } \
        && _pb_approval_on; then
        if [[ "$canonical_status" == "testing" ]]; then
            _pb_die "Cannot close #$number - status is '$current_status' and CC_REQUIRE_HUMAN_APPROVAL=true. Use /project-board approve $number instead"
        else
            _pb_warn "Column '$current_status' is not in the status map; if it is the test column, map it, otherwise the approval check does not apply"
        fi
    fi

    # Guard 3: approved label and acceptance criteria
    _pb_read pb_issue_view "$number" \
        || _pb_fail "Cannot close #$number - the issue is unreadable (backend failure); retry later${_PB_ERR:+: $_PB_ERR}"
    local facts approved="" unchecked="" total=""
    facts=$(python3 -I -c '
import json, re, sys
issue = json.load(sys.stdin)
if not isinstance(issue, dict) or not any(k in issue for k in ("body", "description", "fields", "idReadable")):
    sys.exit(1)
fields = issue.get("fields", {})
if not isinstance(fields, dict) or ("fields" in issue and not fields):
    sys.exit(1)
# GitHub: labels; YouTrack: tags; Jira: fields.labels (strings)
labels = issue.get("labels") or issue.get("tags") or fields.get("labels") or []
if not isinstance(labels, list):
    sys.exit(1)
names = [(l.get("name") if isinstance(l, dict) else l) or "" for l in labels]

# GitHub: body; YouTrack: description; Jira: fields.description (Atlassian document or text)
boxes = []
def walk(node):
    if isinstance(node, list):
        for child in node:
            walk(child)
    elif isinstance(node, dict):
        if node.get("type") in ("taskItem", "blockTaskItem"):
            boxes.append((node.get("attrs") or {}).get("state") == "DONE")
        elif node.get("type") == "text":
            read(node.get("text") or "")
        walk(node.get("content") or [])
def read(text):
    boxes.extend(mark != " " for mark in re.findall(r"-\s*\[([ xX])\]", text))
for source in (issue.get("body"), issue.get("description"), fields.get("description")):
    if not isinstance(source, (str, dict, type(None))):
        sys.exit(1)
    read(source) if isinstance(source, str) else walk(source)
print("yes" if any(n.lower() == "approved" for n in names) else "no", boxes.count(False), len(boxes))
' <<< "$_PB_OUT" 2>/dev/null) || _pb_fail "Cannot close #$number - the issue is unreadable (unexpected answer); retry later"
    read -r approved unchecked total <<< "$facts"

    # An issue carrying the approved label is closed by board approve only (#364)
    if [[ "$approved" != "no" ]]; then
        _pb_die "Cannot close #$number - it carries the approved label; use board approve $number (from To Be Tested)"
    fi
    if [[ "$unchecked" != "0" ]]; then
        _pb_die "Cannot close #$number - $unchecked of $total acceptance criteria unchecked"
    fi

    return 0
}

# ---- Approved Label ----
# The label is the approval signal for the board workflow: only board approve sets it (#476).
# Refused here, so that it holds for every provider and every AI client.
# Usage: _pb_refuse_approved_label "label,label,..."
_pb_refuse_approved_label() {
    local label
    while IFS= read -r label; do
        if [[ "$label" == "approved" ]] && _pb_approval_on; then
            _pb_die "The label 'approved' is set by board approve only (CC_REQUIRE_HUMAN_APPROVAL=true)"
        fi
    done <<< "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr ',' '\n' | tr -d "\"'\\\\" \
        | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
}

# Jira and YouTrack also take the project's own column names. The hook knows only the key "done",
# so with the gate on that is the one way to name this column.
# Usage: _pb_check_move NUMBER STATUS
_pb_check_move() {
    [[ -n "${2:-}" && "$2" != "done" && "$(_pb_canonical_status "$2")" == "done" ]] || return 0
    _pb_approval_on || return 0
    _pb_die "Use the status key 'done' instead of '$2', or board approve ${1:-}"
}

# Usage: _pb_check_create_labels TITLE [--labels L] [--body B] [--assignee U]
_pb_check_create_labels() {
    shift || return 0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --labels) _pb_refuse_approved_label "${2:-}"; shift ;;
            --body|--assignee) shift ;;
        esac
        [[ $# -gt 0 ]] && shift
    done
    return 0
}

# ---- Provider Interface ----
# Each provider MUST implement these functions:
#
# Jira and YouTrack also define _pb_status_map (their column names with defaults).
#
# Exit codes: 2 for a backend that cannot be read (network, auth, broken answer), 1 for the rest.
# pb_board_status exits 1 with "not found on board" when the issue exists but has no board item.
#
# Required:
#   pb_issue_list [--priority P] [--area A] [--state S]
#   pb_issue_create TITLE [--labels L] [--body B]
#   pb_issue_close NUMBER [--comment C]
#   pb_issue_reopen NUMBER
#   pb_issue_view NUMBER [--json FIELDS]
#       -> JSON output MUST include a "url" field with the browse URL for the issue
#   pb_issue_comment NUMBER BODY
#   pb_issue_assign NUMBER USER
#   pb_board_summary
#   pb_board_status NUMBER
#       -> JSON output MUST include a "url" field with the browse URL for the issue
#   pb_board_move NUMBER STATUS_KEY
#   pb_board_add NUMBER [--area A]
#   pb_board_approve NUMBER [--comment C]
#   pb_provider_info
#
# Optional (providers may return "not supported"):
#   pb_sprint_list [--all]
#   pb_sprint_assign SPRINT_TITLE NUMBERS...
#   pb_branch_create NUMBER TYPE SLUG [--base B]
#   pb_branch_list NUMBER
#   pb_board_label_add NUMBER LABEL
#   pb_board_label_remove NUMBER LABEL
#   pb_issue_edit NUMBER --body BODY
#   pb_provider_check   (live config check: exit 0 clean, 1 findings, 2 backend failure, 3 not supported)
#   pb_board_list [--sprint S]
#   pb_board_metrics [--sprint S]
#   pb_issue_timeline NUMBER  (returns status change events for metrics)

_pb_validate_provider() {
    local required_fns=(
        pb_issue_list pb_issue_create pb_issue_close pb_issue_reopen
        pb_issue_view pb_issue_comment pb_issue_assign
        pb_board_summary pb_board_status pb_board_move pb_board_add
        pb_provider_info
    )
    local fn missing=()
    for fn in "${required_fns[@]}"; do
        if ! declare -F "$fn" >/dev/null 2>&1; then
            missing+=("$fn")
        fi
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        _pb_die "Provider missing required functions: ${missing[*]}"
    fi
}

# ---- Default Stubs for Optional Functions ----
# Providers may override these. Default stubs return "not supported" cleanly
# so the router never hits an undefined function error.

pb_board_label_add() {
    : "${1:?Issue identifier required}"
    : "${2:?Label required}"
    _pb_die "pb_board_label_add not supported by this provider"
}

pb_board_label_remove() {
    : "${1:?Issue identifier required}"
    : "${2:?Label required}"
    _pb_die "pb_board_label_remove not supported by this provider"
}

pb_board_list() {
    _pb_die "pb_board_list not supported by this provider"
}

pb_issue_edit() {
    _pb_die "pb_issue_edit not supported by this provider"
}

pb_provider_check() {
    _pb_error "pb_provider_check not supported by this provider"
    exit 3
}

pb_board_metrics() {
    _pb_die "pb_board_metrics not supported by this provider"
}

pb_issue_timeline() {
    : "${1:?Issue identifier required}"
    _pb_die "pb_issue_timeline not supported by this provider"
}

pb_sprint_list() {
    _pb_die "pb_sprint_list not supported by this provider (configure sprint settings)"
}

pb_sprint_assign() {
    _pb_die "pb_sprint_assign not supported by this provider (configure sprint settings)"
}

pb_branch_create() {
    _pb_die "pb_branch_create not supported by this provider"
}

pb_branch_list() {
    _pb_die "pb_branch_list not supported by this provider"
}

# ---- Command Router ----
# Routes CLI invocations to provider functions.
# Usage: _pb_route <group> <command> [args...]

_pb_route() {
    local group="${1:-help}"
    local cmd="${2:-}"
    shift 2 2>/dev/null || true

    case "$group" in
        issue)
            case "$cmd" in
                list)    pb_issue_list "$@" ;;
                create)  _pb_check_create_labels "$@"; pb_issue_create "$@" ;;
                close)   _pb_closure_guard "$@" && pb_issue_close "$@" ;;
                reopen)  pb_issue_reopen "$@" ;;
                view)    pb_issue_view "$@" ;;
                comment) pb_issue_comment "$@" ;;
                assign)  pb_issue_assign "$@" ;;
                edit)    pb_issue_edit "$@" ;;
                label)
                    case "${2:-}" in
                        --add)    _pb_refuse_approved_label "${3:-}"
                                  pb_board_label_add "${1:?Issue number required}" "${3:?Label required}" ;;
                        --remove) pb_board_label_remove "${1:?Issue number required}" "${3:?Label required}" ;;
                        *)        _pb_die "Usage: issue label NUMBER --add|--remove LABEL" ;;
                    esac
                    ;;
                *)       _pb_die "Unknown issue command: $cmd. Use: list|create|close|reopen|view|comment|assign|edit|label" ;;
            esac
            ;;
        board)
            case "$cmd" in
                summary) pb_board_summary "$@" ;;
                list)    pb_board_list "$@" ;;
                status)  pb_board_status "$@" ;;
                move)    _pb_check_move "$@"; pb_board_move "$@" ;;
                add)     pb_board_add "$@" ;;
                approve)      pb_board_approve "$@" ;;
                blocked)      pb_board_label_add "$1" "blocked" "${@:2}" ;;
                unblock)      pb_board_label_remove "$1" "blocked" "${@:2}" ;;
                metrics)      pb_board_metrics "$@" ;;
                *)            _pb_die "Unknown board command: $cmd. Use: summary|list|status|move|add|approve|blocked|unblock" ;;
            esac
            ;;
        sprint)
            case "$cmd" in
                list)    pb_sprint_list "$@" ;;
                assign)  pb_sprint_assign "$@" ;;
                *)       _pb_die "Unknown sprint command: $cmd. Use: list|assign" ;;
            esac
            ;;
        branch)
            case "$cmd" in
                create)  pb_branch_create "$@" ;;
                list)    pb_branch_list "$@" ;;
                *)       _pb_die "Unknown branch command: $cmd. Use: create|list" ;;
            esac
            ;;
        provider)
            case "$cmd" in
                info)    pb_provider_info "$@" ;;
                check)   pb_provider_check "$@" ;;
                gate)    _cc_gates "${_PB_GATE_DIR:-${PROJECT_DIR:-.}}"
                         _pb_json_kv approval "$_GATE_APPROVAL" closure "$_GATE_CLOSURE" note "$_GATE_NOTE" ;;
                *)       _pb_die "Unknown provider command: $cmd. Use: info|check|gate" ;;
            esac
            ;;
        help|--help|-h)
            cat <<'USAGE'
project-board provider CLI

Usage: <provider>.sh <group> <command> [args...]

Groups:
  issue     list|create|close|reopen|view|comment|assign|edit|label
  board     summary|list|status|move|add|approve|blocked|unblock
  sprint    list|assign
  branch    create|list
  provider  info|check|gate

Exit codes: 0 ok, 1 usage error, not found or check findings, 2 backend failure (report it,
do not work around it), 3 not supported (provider check)

Examples:
  ./github.sh issue list --priority p1-high
  ./github.sh issue create "Fix login bug" --labels "bug,priority:p1-high"
  ./github.sh board move 42 progress
  ./github.sh sprint list
  ./github.sh provider info
USAGE
            ;;
        *)
            _pb_die "Unknown command group: $group. Use: issue|board|sprint|branch|provider|help"
            ;;
    esac
}
