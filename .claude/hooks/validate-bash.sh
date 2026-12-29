#!/bin/bash
# cognitive-core hook: PreToolUse (Bash)
# Universal safety guard blocking dangerous commands
# All patterns use POSIX ERE (no \s, \b, \w) for macOS + Linux compatibility
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/_lib.sh"
# Only the conf sets these two, never the environment (#476). The folder is noted before the conf
# runs, which may use the same variable names
unset CC_REQUIRE_HUMAN_APPROVAL CC_REQUIRE_CLOSURE_VERIFICATION
_GATE_PROJECT=$(CDPATH='' cd -- "$CC_PROJECT_DIR" 2>/dev/null && pwd) || _GATE_PROJECT="$CC_PROJECT_DIR"
# A conf that fails must not end the hook without an answer: then nothing would be checked
trap 'cat >/dev/null; _cc_json_pretool_ask "cognitive-core.conf ends while it is loaded, so this command was not checked. Repair the file, or confirm this one command."; exit 0' EXIT
_CONF_RC=0
set +eu
_cc_load_config || _CONF_RC=$?
set -euo pipefail
trap - EXIT
if [ "$_CONF_RC" -ne 0 ]; then
    for _CONF in "$_GATE_PROJECT/cognitive-core.conf" "$_GATE_PROJECT/.claude/cognitive-core.conf" "$HOME/.cognitive-core/defaults.conf"; do
        [ -f "$_CONF" ] || continue
        # The settings after a syntax error are lost, so nothing passes until it is repaired
        "${BASH:-bash}" -n "$_CONF" >/dev/null 2>&1 || {
            cat >/dev/null
            _cc_json_pretool_deny "Blocked: syntax error in ${_CONF}. No command is checked or allowed until it is repaired."
            exit 0
        }
        break
    done
fi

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

# Extract leading "cd <path>" from a bash command so branch-aware guards
# inspect the actual target repo, not Claude Code's harness cwd.
# Returns empty if no leading cd, or the path is not an existing directory.
_cc_target_dir_from_cmd() {
    local cmd="$1"
    local first_line raw
    first_line=$(printf '%s' "$cmd" | head -n 1)
    raw=$(printf '%s' "$first_line" \
        | grep -oE '^[[:space:]]*cd[[:space:]]+("[^"]+"|'"'"'[^'"'"']+'"'"'|[^[:space:];&|]+)' \
        | head -1 \
        | sed -E 's/^[[:space:]]*cd[[:space:]]+//' \
        | sed -E 's/^"(.*)"$/\1/' \
        | sed -E "s/^'(.*)'\$/\\1/")
    if [ -n "$raw" ] && [ -d "$raw" ]; then
        printf '%s' "$raw"
    fi
}

# Current branch lookup that respects a leading "cd <dir>" in the command.
# Falls back to harness-cwd lookup when the target is not a git repo, so a
# malicious "cd /tmp && cd /repo-on-main && git commit" cannot bypass the
# branch guard by parking the parser on a non-repo first cd.
_cc_branch_from_cmd() {
    local target branch
    target=$(_cc_target_dir_from_cmd "$1")
    if [ -n "$target" ]; then
        branch=$(git -C "$target" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
        if [ -n "$branch" ]; then
            printf '%s' "$branch"
            return
        fi
    fi
    git rev-parse --abbrev-ref HEAD 2>/dev/null || true
}

# The script on one line, for patterns that must not cross into the next command. Quotes and
# backslashes go. A line break becomes ";". Only separators outside quotes and outside "$(...)"
# stay; the others, and the "&" of a redirection, become a space.
_cc_flatten_cmd() {
    awk '
        { text = text (NR > 1 ? "\n" : "") $0 }
        END {
            open = ""   # one letter per open level: s and d for quotes, p for $( and (
            n = length(text)
            for (i = 1; i <= n; i++) {
                c = substr(text, i, 1); nxt = substr(text, i + 1, 1)
                top = substr(open, length(open), 1)
                escaped = 0
                if (top == "s") {
                    if (c == "\047") { open = substr(open, 1, length(open) - 1); continue }
                } else if (c == "\\") {
                    i++; c = nxt; escaped = 1
                    if (c == "\n" || c == "\"" || c == "\047") continue
                } else if (c == "\"") {
                    open = (top == "d") ? substr(open, 1, length(open) - 1) : open "d"; continue
                } else if (c == "\047" && top != "d") {
                    open = open "s"; continue
                } else if ((c == "$" && nxt == "(") || (c == "(" && top == "p")) {
                    open = open "p"
                    if (c == "$") i++
                    c = " "
                } else if (c == ")" && top == "p") {
                    open = substr(open, 1, length(open) - 1); c = " "
                }
                if (c == "\n") c = ";"
                if (c ~ /[;&|]/ && (open != "" || escaped)) c = " "
                if ((c == "&" && (prev == ">" || nxt == ">")) || (c == "|" && prev == ">")) c = " "
                printf "%s", c
                prev = c
            }
            print ""
        }'
}

# "issue" before the command word; gh takes the repository before and after it
_REPO_RE='((-r|--repo)[[:space:]=]*[^[:space:]]+[[:space:]]+)?'
_ISSUE_RE="issue[[:space:]]+${_REPO_RE}"

# The approved label as the whole value, or one part of a comma list, of --label(s), -l or --add
_APPROVED_LABEL_RE='(^|[[:space:]])(--labels?|-l|--add)[[:space:]=]*("([^"]*,)?[[:space:]]*approved[[:space:]]*[,"]|'"'"'([^'"'"']*,)?[[:space:]]*approved[[:space:]]*[,'"'"']|([^[:space:]]*,)?["'"'"']?approved([^a-z0-9_-]|$))'

# Read stdin JSON
INPUT=$(cat)

# Extract the command
CMD=$(echo "$INPUT" | _cc_json_get ".tool_input.command")

if [ -z "$CMD" ]; then
    exit 0
fi

CMD_LOWER=$(echo "$CMD" | tr '[:upper:]' '[:lower:]')

# Strip quoted strings so patterns don't false-positive on commit messages or echo content.
# E.g. git commit -m "fix chmod 777 message" should NOT trigger the chmod guard.
CMD_STRIPPED=$(echo "$CMD_LOWER" | sed \
    -e 's/"\$(cat <<[^)]*)"//g' \
    -e "s/\"[^\"]*\"//g" \
    -e "s/'[^']*'//g")

# Detect interpreter wrapping: bash -c "...", sh -c '...', eval "..."
# When the payload is inside quotes, CMD_STRIPPED loses it - fall back to CMD_LOWER.
_CMD_CHECK="$CMD_STRIPPED"
if echo "$_CMD_CHECK" | grep -qE '(^|[;&|])[[:space:]]*(bash|sh|zsh|dash|python[23]?|perl|ruby)[[:space:]]+-c[[:space:]]*$|(^|[;&|])[[:space:]]*eval[[:space:]]*$'; then
    _CMD_CHECK="$CMD_LOWER"
fi

REASON=""

# --- Built-in safety patterns (always active) ---

# rm targeting system-critical paths
if echo "$_CMD_CHECK" | grep -qE 'rm[[:space:]]+(-[a-z]*f[a-z]*[[:space:]]+)?(/|/etc|/usr|/var|/home|/System|/Library)([[:space:]]|$|["'"'"'])'; then
    REASON="Blocked: rm targeting system-critical path"
fi

# git push --force to main/master
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'git[[:space:]]+push[[:space:]]+.*--force.*[[:space:]]+(master|main)([[:space:]]|$)|git[[:space:]]+push[[:space:]]+.*-f[[:space:]]+.*(master|main)([[:space:]]|$)'; then
    REASON="Blocked: force push to ${CC_MAIN_BRANCH:-main}"
fi

# git reset --hard
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'git[[:space:]]+reset[[:space:]]+--hard'; then
    REASON="Blocked: git reset --hard (destructive, may lose work)"
fi

# DROP TABLE / TRUNCATE TABLE
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qiE '(drop|truncate)[[:space:]]+table'; then
    REASON="Blocked: DROP/TRUNCATE TABLE (destructive database operation)"
fi

# DELETE FROM without WHERE
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qiE 'delete[[:space:]]+from[[:space:]]+[a-zA-Z0-9_]+[[:space:]]*$|delete[[:space:]]+from[[:space:]]+[a-zA-Z0-9_]+[[:space:]]*;'; then
    REASON="Blocked: DELETE FROM without WHERE clause (would delete all rows). Add a WHERE clause to limit scope"
fi

# rm .git
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'rm[[:space:]]+(-[a-z]*[[:space:]]+)?\.git([[:space:]]|$|/)'; then
    REASON="Blocked: removing .git directory"
fi

# chmod 777
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'chmod[[:space:]]+777'; then
    REASON="Blocked: chmod 777 (world-writable is insecure). Use 755 for directories, 644 for files, or 700 for private"
fi

# git clean -f (without dry-run)
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'git[[:space:]]+clean[[:space:]]+-[a-z]*f' && ! echo "$_CMD_CHECK" | grep -qE 'git[[:space:]]+clean[[:space:]]+-[a-z]*n'; then
    REASON="Blocked: git clean -f (removes untracked files). Use 'git clean -n' to preview first, then 'git clean -fd' if confirmed"
fi

# --- Security level gated patterns ---
# CC_SECURITY_LEVEL: minimal|standard|strict (default: standard)
_SECURITY_LEVEL="${CC_SECURITY_LEVEL:-standard}"

if [ "$_SECURITY_LEVEL" != "minimal" ]; then
    # === Standard level: exfiltration, encoded commands, pipe-to-shell ===

    # Exfiltration patterns
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'curl[[:space:]]+.*-d[[:space:]]+.*@'; then
        REASON="Blocked: potential data exfiltration (curl -d @file)"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'cat[[:space:]]+.*\|.*curl'; then
        REASON="Blocked: potential data exfiltration (cat | curl)"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'cat[[:space:]]+.*\|.*([[:space:]]|^)nc([[:space:]]|$)'; then
        REASON="Blocked: potential data exfiltration (cat | nc)"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE '(^|[[:space:]])env[[:space:]]*\|'; then
        REASON="Blocked: environment variable leak (env |)"
    fi

    # Encoded command bypass
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'base64.*-d.*\|.*(ba)?sh'; then
        REASON="Blocked: encoded command execution (base64 -d | sh)"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'echo[[:space:]]+.*\|.*base64.*-d'; then
        REASON="Blocked: encoded command execution (echo | base64 -d)"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE '(^|[[:space:]])eval[[:space:]]+.*\$\('; then
        REASON="Blocked: eval with command substitution"
    fi

    # Pipe-to-shell (supply chain attack vector)
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'curl[[:space:]]+.*\|.*(ba)?sh'; then
        REASON="Blocked: pipe-to-shell (curl | sh) - supply chain risk"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'wget[[:space:]]+.*\|.*(ba)?sh'; then
        REASON="Blocked: pipe-to-shell (wget | sh) - supply chain risk"
    fi
    if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'wget[[:space:]]+.*-O-[[:space:]]*\|'; then
        REASON="Blocked: pipe-to-shell (wget -O- |) - supply chain risk"
    fi
fi

# --- Branch guard: prevent direct feature/fix commits to main ---
# Agents should work on feature branches, not commit directly to main.
# Allowed on main: chore(), docs(), revert, merge commits, and git push.
if [ -z "$REASON" ] && echo "$_CMD_CHECK" | grep -qE 'git[[:space:]]+commit'; then
    _CURRENT_BRANCH=$(_cc_branch_from_cmd "$CMD")
    _MAIN_BRANCH="${CC_MAIN_BRANCH:-main}"
    if [ -n "$_CURRENT_BRANCH" ] && [ "$_CURRENT_BRANCH" = "$_MAIN_BRANCH" ]; then
        # Extract commit message from -m flag (check CMD_LOWER for the type prefix)
        if echo "$CMD_LOWER" | grep -qE 'git[[:space:]]+commit.*-m'; then
            # Allow: chore(), docs(), revert, ci(), build(), style()
            if ! echo "$CMD_LOWER" | grep -qE '(chore|docs|revert|ci|build|style)[[:space:]]*(\(|:)'; then
                REASON="Blocked: direct feat/fix commit to ${_MAIN_BRANCH}. Create a feature branch first: git checkout -b feat/N-description"
                _cc_security_log "DENY" "branch-guard" "${REASON} | cmd=${CMD}"
                _cc_json_pretool_deny_structured "$REASON" "policy" "true" "Create a branch with 'git checkout -b feat/N-slug' or 'fix/N-slug', commit there, then open a PR"
                exit 0
            fi
        fi
    fi
fi

# --- Closure guard: prevent direct gh issue close (policy) ---
# Gate behind CC_REQUIRE_CLOSURE_VERIFICATION (default: follows CC_REQUIRE_HUMAN_APPROVAL)
_DIRECT_CANCEL="false"
# A copy without quotes, backslashes and line breaks, so "board" 'approve' or a continuation line still match
_APPROVE_CHECK=$(printf '%s' "$CMD_LOWER" | tr -d "\"'\\\\" | tr '\n' ' ')
_GATE_APPROVAL=off _GATE_CLOSURE=off _GATE_NOTE=""
if [ -z "$REASON" ] && grep -qE 'issue|board|label|gh[[:space:]]+api' <<< "$_APPROVE_CHECK"; then
    _cc_gates "$_GATE_PROJECT"
fi

if [ -z "$REASON" ] && [ "$_GATE_CLOSURE" = "on" ]; then
    # Here-strings: with pipefail, "echo | grep -q" on a long command can read as "no match"
    if grep -qE "gh[[:space:]]+${_REPO_RE}${_ISSUE_RE}close" <<< "$CMD_LOWER"; then
        _CLOSURE_EXEMPT="false"
        # "Approved by @" is no exemption: approvals go through the provider's board approve (#364)
        # A cancellation is not refused, but a person confirms it at the end of this hook (#476)
        if grep -qF "Canceled:" <<< "$CMD"; then
            _CLOSURE_EXEMPT="true"
            _DIRECT_CANCEL="true"
        fi
        if [ "$_CLOSURE_EXEMPT" = "false" ]; then
            REASON="Blocked: direct gh issue close bypasses closure guard${_GATE_NOTE:+. ${_GATE_NOTE}}"
            _cc_security_log "DENY" "closure-guard" "${REASON} | cmd=${CMD}"
            _cc_json_pretool_deny_structured "$REASON" "policy" "true" "Use the project-board provider: 'board approve N' for verified issues, 'issue close N' otherwise"
            exit 0
        fi
    fi

    # gh api state-change bypass: REST (state=closed) or GraphQL (CloseIssue mutation)
    # Uses CMD_LOWER (not _CMD_CHECK) because payloads are typically inside quotes
    # that CMD_STRIPPED removes - same rationale as gh issue close above.
    # gh api state-change: block, or ask for a cancellation - use the project-board provider
    if grep -qE 'gh[[:space:]]+api[[:space:]]' <<< "$CMD_LOWER" && \
       grep -qE 'state[^a-z]*closed|closeissue' <<< "$CMD_LOWER"; then
        _API_CLOSURE_EXEMPT="false"
        if grep -qF "Canceled:" <<< "$CMD"; then
            _API_CLOSURE_EXEMPT="true"
            _DIRECT_CANCEL="true"
        fi
        if [ "$_API_CLOSURE_EXEMPT" = "false" ]; then
            REASON="Blocked: gh api call attempts to close issue via REST/GraphQL, bypassing closure guard${_GATE_NOTE:+. ${_GATE_NOTE}}"
            _cc_security_log "DENY" "closure-guard-api" "${REASON} | cmd=${CMD}"
            _cc_json_pretool_deny_structured "$REASON" "policy" "true" "Use the project-board provider: 'board approve N' for verified issues, 'issue close N' otherwise"
            exit 0
        fi
    fi
fi

# --- Shared-state gate: merge/push to shared branches + Jira transitions ---
# These actions are visible to others and hard to reverse.
# Deterministic: cannot be bypassed by LLM prompt or memory drift.
# Gate: CC_REQUIRE_SHARED_STATE_APPROVAL (default: true)
_SHARED_GATE="${CC_REQUIRE_SHARED_STATE_APPROVAL:-true}"

if [ -z "$REASON" ] && [ "$_SHARED_GATE" = "true" ]; then
    # Block git push to develop or master (not feature branches)
    if echo "$CMD_LOWER" | grep -qE 'git[[:space:]]+push[[:space:]]+(origin[[:space:]]+)?(develop|master|main)([[:space:]]|$)'; then
        _PUSH_TARGET=$(echo "$CMD_LOWER" | grep -oE '(develop|master|main)' | head -1)
        REASON="Blocked: pushing to shared branch '${_PUSH_TARGET}' requires user approval"
        _cc_security_log "DENY" "shared-state-push" "${REASON} | cmd=${CMD}"
        _cc_json_pretool_deny_structured "$REASON" "policy" "true" "Ask the user to confirm before pushing to ${_PUSH_TARGET}"
        exit 0
    fi

    # Block git merge when on develop or master.
    # The trailing class excludes only what cannot be a merge invocation: the
    # hyphen of the merge-* subcommands, and any alphanumeric that would make it
    # a different word (merged, merges). Everything else still matches, including
    # a shell operator glued to the word - "git merge;true" and "git merge&&x"
    # are real merges and must stay gated.
    # merge-base/merge-tree/merge-file are excluded because none of them can move
    # a ref. They are not all read-only: merge-file rewrites its first argument in
    # place and merge-tree --write-tree writes loose objects, but neither advances
    # a branch, and merge-base is how containment is proven before deleting one.
    if echo "$CMD_LOWER" | grep -qE 'git[[:space:]]+merge([^-[:alnum:]]|$)'; then
        _CURRENT_BRANCH=$(_cc_branch_from_cmd "$CMD")
        if [ "$_CURRENT_BRANCH" = "develop" ] || [ "$_CURRENT_BRANCH" = "master" ] || [ "$_CURRENT_BRANCH" = "main" ]; then
            REASON="Blocked: merging into shared branch '${_CURRENT_BRANCH}' requires user approval"
            _cc_security_log "DENY" "shared-state-merge" "${REASON} | cmd=${CMD}"
            _cc_json_pretool_deny_structured "$REASON" "policy" "true" "Ask the user to confirm the merge into ${_CURRENT_BRANCH}"
            exit 0
        fi
    fi

    # Block Jira/issue-tracker transitions (ticket status changes are visible to team)
    # CC_JIRA_ALLOWED_TRANSITIONS: comma-separated IDs that pass without approval
    # Empty/unset = block all transitions (backward-compatible default)
    if echo "$CMD_LOWER" | grep -qE 'curl.*atlassian\.net.*/transitions'; then
        _TICKET=$(echo "$CMD" | grep -oE '[A-Z]+-[0-9]+' | head -1 || echo "unknown")
        _JIRA_ALLOWED="${CC_JIRA_ALLOWED_TRANSITIONS:-}"
        _TRANSITION_ID=""

        # Extract transition ID from curl body (-d, --data, --data-raw, --data-binary)
        # Body format: {"transition":{"id":"21"}}
        _CURL_BODY=$(echo "$CMD" | grep -oE '(-d|--data|--data-raw|--data-binary)[[:space:]]+'"'"'[^'"'"']*'"'"'' | head -1 || true)
        if [ -z "$_CURL_BODY" ]; then
            _CURL_BODY=$(echo "$CMD" | grep -oE '(-d|--data|--data-raw|--data-binary)[[:space:]]+"[^"]*"' | head -1 || true)
        fi
        if [ -n "$_CURL_BODY" ]; then
            _TRANSITION_ID=$(echo "$_CURL_BODY" | grep -oE '"id"[[:space:]]*:[[:space:]]*"[0-9]+"' | grep -oE '[0-9]+' | head -1 || true)
        fi

        # Check allowlist (exact match: "2" must not match "21")
        _JIRA_ALLOWED_MATCH="false"
        if [ -n "$_TRANSITION_ID" ] && [ -n "$_JIRA_ALLOWED" ]; then
            case ",${_JIRA_ALLOWED}," in
                *",${_TRANSITION_ID},"*)
                    _JIRA_ALLOWED_MATCH="true"
                    ;;
            esac
        fi

        if [ "$_JIRA_ALLOWED_MATCH" = "true" ]; then
            _cc_security_log "ALLOW" "shared-state-jira" "Allowed transition ${_TRANSITION_ID} for ${_TICKET} | cmd=${CMD}"
        else
            REASON="Blocked: Jira status transition for ${_TICKET} requires user approval"
            if [ -n "$_TRANSITION_ID" ]; then
                REASON="Blocked: Jira transition ${_TRANSITION_ID} for ${_TICKET} requires user approval"
            fi
            _cc_security_log "DENY" "shared-state-jira" "${REASON} | cmd=${CMD}"
            _cc_json_pretool_deny_structured "$REASON" "policy" "true" "Ask the user to confirm the Jira transition for ${_TICKET}"
            exit 0
        fi
    fi
fi

# --- Project-specific blocked patterns (from config) ---
if [ -z "$REASON" ] && [ -n "${CC_BLOCKED_PATTERNS:-}" ]; then
    for pattern in $CC_BLOCKED_PATTERNS; do
        if echo "$_CMD_CHECK" | grep -qE "$pattern"; then
            REASON="Blocked: matches project safety rule '${pattern}'. Check CC_BLOCKED_PATTERNS in cognitive-core.conf"
            break
        fi
    done
fi

# --- Approval needs a person (#364) ---
# board approve and adding the approved label ask, unless both settings are off.
# This also asks for quoted text such as a commit message mentioning "board approve".
if [ -z "$REASON" ] && [ "$_GATE_APPROVAL$_GATE_CLOSURE" != "offoff" ]; then
    if grep -qE '(board[[:space:]]+(--[[:space:]]+)?approve|pb_board_approve)([^a-z0-9_-]|$)' <<< "$_APPROVE_CHECK" || \
       { grep -qE "(${_ISSUE_RE}edit|/labels|gh[[:space:]]+api[[:space:]])" <<< "$_APPROVE_CHECK" && \
         grep -qE '(add-label|--label|labels)[^;&|]*approved' <<< "$_APPROVE_CHECK"; }; then
        _cc_security_log "ASK" "approve-confirm" "cmd=${CMD}"
        _cc_json_pretool_ask "This approves an issue (closes it into Done, or sets the approved label). Confirm that you, not the agent, approve it.${_GATE_NOTE:+ ${_GATE_NOTE}}"
        exit 0
    fi

    # Other ways past the guard ask too (#476)
    _ASK_REASON=""
    if [ "$_DIRECT_CANCEL" = "true" ]; then
        _ASK_REASON="This closes an issue directly, without the checks of project-board. Confirm that it should be canceled."
    elif grep -qE "${_ISSUE_RE}(create|new|label)" <<< "$_APPROVE_CHECK" && \
         grep -qE "$_APPROVED_LABEL_RE" <<< "$CMD_LOWER"; then
        _ASK_REASON="This sets the approved label. Confirm that you, not the agent, approve it."
    elif grep -qE 'issue[[:space:]]+close|board[[:space:]]+move' <<< "$_APPROVE_CHECK"; then
        # Without awk the plain copy has to do: it asks too often rather than not at all
        _FLAT=$(printf '%s\n' "$CMD_LOWER" | _cc_flatten_cmd 2>/dev/null) || _FLAT="$_APPROVE_CHECK"
        if grep -qE 'issue[[:space:]]+close[^;&|]*[[:space:]]--force([^a-z0-9_-]|$)' <<< "$_FLAT"; then
            _ASK_REASON="This closes an issue with --force: open criteria and the missing approval are ignored. Confirm it."
        # Also with an option ID as third value: it decides the column, whatever the key says
        elif grep -qE 'board[[:space:]]+move[[:space:]]([^;&|]*[[:space:]]done([^a-z0-9_-]|$)|[[:space:]]*[^[:space:];&|]+[[:space:]]+[a-z]+[[:space:]]+[a-z0-9_]+([[:space:];&|]|$))' <<< "$_FLAT"; then
            _ASK_REASON="This moves an issue to Done without an approval. Confirm it, or use board approve."
        fi
    fi
    if [ -n "$_ASK_REASON" ]; then
        _cc_security_log "ASK" "board-confirm" "cmd=${CMD}"
        _cc_json_pretool_ask "${_ASK_REASON}${_GATE_NOTE:+ ${_GATE_NOTE}}"
        exit 0
    fi
fi

# Output deny JSON if blocked, otherwise silent exit 0
if [ -n "$REASON" ]; then
    _cc_security_log "DENY" "bash-blocked" "${REASON} | cmd=${CMD}"
    _cc_json_pretool_deny_structured "$REASON" "security" "false"
fi

exit 0
