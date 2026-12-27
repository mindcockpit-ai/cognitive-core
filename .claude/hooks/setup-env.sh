#!/bin/bash
# cognitive-core hook: SessionStart (startup|resume)
# Sets project environment variables and prints status
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/_lib.sh"
_cc_load_config

# ---- TOFU migration: pin CC_FRAMEWORK_ROOT from version.json.source (#260) ----
# One-shot: existing pre-#260 installs get CC_FRAMEWORK_ROOT appended on first
# session after upgrade. Idempotent (second run sees line and skips).
_TOFU_CONF=""
if [ -f "${CC_PROJECT_DIR}/cognitive-core.conf" ]; then
    _TOFU_CONF="${CC_PROJECT_DIR}/cognitive-core.conf"
elif [ -f "${CC_PROJECT_DIR}/.claude/cognitive-core.conf" ]; then
    _TOFU_CONF="${CC_PROJECT_DIR}/.claude/cognitive-core.conf"
fi
if [ -n "$_TOFU_CONF" ] && ! grep -qE '^CC_FRAMEWORK_ROOT=' "$_TOFU_CONF" 2>/dev/null; then
    _ANCHOR_LOCKDIR="${CC_PROJECT_DIR}/.claude/cognitive-core/anchor.lock.d"
    mkdir -p "$(dirname "$_ANCHOR_LOCKDIR")" 2>/dev/null || true
    if mkdir "$_ANCHOR_LOCKDIR" 2>/dev/null; then
        # shellcheck disable=SC2064
        trap "rm -rf '${_ANCHOR_LOCKDIR}' 2>/dev/null || true" EXIT
        _TOFU_VERSION_JSON="${CC_PROJECT_DIR}/.claude/cognitive-core/version.json"
        if [ -f "$_TOFU_VERSION_JSON" ]; then
            if command -v jq &>/dev/null; then
                _TOFU_SOURCE=$(jq -r '.source // ""' "$_TOFU_VERSION_JSON" 2>/dev/null)
            else
                _TOFU_SOURCE=$(grep -o '"source"[[:space:]]*:[[:space:]]*"[^"]*"' "$_TOFU_VERSION_JSON" | head -1 | sed 's/.*"source"[[:space:]]*:[[:space:]]*"//;s/"$//')
            fi
            if [ -n "${_TOFU_SOURCE:-}" ] && [ -d "$_TOFU_SOURCE" ]; then
                # Pre-TOFU sanity checks on the untrusted source before pinning
                # it as the anchor (#256). Since CC_FRAMEWORK_ROOT is unset at
                # this point, we cannot call _cc_validate_framework_source -
                # apply a subset of its invariants inline: absolute path, no
                # control chars, no `..`, canonicalizable, update.sh is a
                # regular executable owned by the current user.
                _TOFU_OK=true
                case "$_TOFU_SOURCE" in
                    /*) ;;
                    *) _TOFU_OK=false ;;
                esac
                case "$_TOFU_SOURCE" in
                    */../*|*/..|../*|..) _TOFU_OK=false ;;
                esac
                if [ "$_TOFU_OK" = true ] \
                        && LC_ALL=C printf '%s' "$_TOFU_SOURCE" | LC_ALL=C grep -q '[[:cntrl:]]'; then
                    _TOFU_OK=false
                fi
                if [ "$_TOFU_OK" = true ]; then
                    _TOFU_RESOLVED="$(_cc_realpath "$_TOFU_SOURCE" 2>/dev/null)" || _TOFU_OK=false
                fi
                if [ "$_TOFU_OK" = true ] && [ -n "${_TOFU_RESOLVED:-}" ]; then
                    _TOFU_UP="${_TOFU_RESOLVED}/update.sh"
                    if [ -L "$_TOFU_UP" ] || [ ! -f "$_TOFU_UP" ] || [ ! -x "$_TOFU_UP" ]; then
                        _TOFU_OK=false
                    else
                        # GNU first: GNU `stat -f` means filesystem mode and prints even when it fails
                        _TOFU_OWNER=$(stat -c %u "$_TOFU_UP" 2>/dev/null || stat -f %u "$_TOFU_UP" 2>/dev/null || echo "")
                        if [ -n "$_TOFU_OWNER" ] && [ "$_TOFU_OWNER" != "$(id -u)" ]; then
                            _TOFU_OK=false
                        fi
                    fi
                fi

                if [ "$_TOFU_OK" = true ]; then
                    # Double-check absence under lock (another session may have raced)
                    if ! grep -qE '^CC_FRAMEWORK_ROOT=' "$_TOFU_CONF" 2>/dev/null; then
                        chmod 0644 "$_TOFU_CONF" 2>/dev/null || true
                        printf '\n# ===== FRAMEWORK ANCHOR (TOFU-migrated) =====\nCC_FRAMEWORK_ROOT="%s"\n' "$_TOFU_RESOLVED" >> "$_TOFU_CONF"
                        chmod 0444 "$_TOFU_CONF" 2>/dev/null || true
                        _cc_security_log "WARN" "tofu-migration" "Pinned CC_FRAMEWORK_ROOT=${_TOFU_RESOLVED} in ${_TOFU_CONF}"
                        # Re-load config to pick up the newly pinned variable
                        _cc_load_config
                    fi
                else
                    _cc_security_log "DENY" "tofu-migration" "Refused to pin anchor from untrusted source=${_TOFU_SOURCE}"
                fi
            fi
        fi
        rm -rf "$_ANCHOR_LOCKDIR" 2>/dev/null || true
        trap - EXIT
    fi
fi

# Set environment variables via CLAUDE_ENV_FILE (persists for session)
if [ -n "${CLAUDE_ENV_FILE:-}" ] && [ -n "${CC_ENV_VARS:-}" ]; then
    # Replace ${PROJECT_DIR} placeholder with actual path
    echo "${CC_ENV_VARS}" | sed "s|\${PROJECT_DIR}|${CC_PROJECT_DIR}|g" >> "$CLAUDE_ENV_FILE"
fi

# ---- Integrity verification ----
# Compare installed hook files against framework source directory (TOCTOU-safe)
_INTEGRITY_WARNINGS=""
_VERSION_FILE="${CC_PROJECT_DIR}/.claude/cognitive-core/version.json"
if [ -f "$_VERSION_FILE" ]; then
    _SOURCE_DIR=$(echo "$_VERSION_FILE" | xargs cat 2>/dev/null | _cc_json_get ".source")
    # Validate _SOURCE_DIR before walking it (#256). When CC_FRAMEWORK_ROOT is
    # unset (pre-#260 install pre-TOFU), allow the legacy behavior but log a
    # security warning - do not silently skip the integrity compare.
    if [ -n "$_SOURCE_DIR" ]; then
        if [ -z "${CC_FRAMEWORK_ROOT:-}" ]; then
            _cc_security_log "WARN" "source-validation" "CC_FRAMEWORK_ROOT unset; integrity check using unvalidated source=${_SOURCE_DIR}"
        elif _cc_validate_framework_source "$_SOURCE_DIR" 2>/dev/null; then
            _SOURCE_DIR="$CC_VALIDATED_SOURCE"
        else
            _SOURCE_DIR=""
        fi
    fi
    if [ -n "$_SOURCE_DIR" ] && [ -d "${_SOURCE_DIR}/core/hooks" ]; then
        for hook_file in "${CC_PROJECT_DIR}/.claude/hooks/"*.sh; do
            [ -f "$hook_file" ] || continue
            _basename=$(basename "$hook_file")
            # Project-owned overrides are intentional, not drift, but always
            # logged. Unpinned or stale overrides of security hooks fall
            # through to the normal drift check (#328).
            if type _cc_is_local_override &>/dev/null; then
                _override_rc=0
                _cc_is_local_override "hooks/${_basename}" "$hook_file" || _override_rc=$?
                if [ "$_override_rc" -eq 0 ]; then
                    _cc_security_log "INFO" "integrity-override" "Project-owned hook: ${_basename}"
                    continue
                elif [ "$_override_rc" -eq 2 ]; then
                    _cc_security_log "WARN" "integrity-override" "Override not honoured (security hook needs a matching sha256 pin): ${_basename}"
                fi
            fi
            _src_file="${_SOURCE_DIR}/core/hooks/${_basename}"
            if [ -f "$_src_file" ]; then
                _installed_sha=$(_cc_compute_sha256 "$hook_file")
                _source_sha=$(_cc_compute_sha256 "$_src_file")
                if [ "$_installed_sha" != "$_source_sha" ]; then
                    _INTEGRITY_WARNINGS="${_INTEGRITY_WARNINGS} ${_basename}"
                fi
            fi
        done
        if [ -n "$_INTEGRITY_WARNINGS" ]; then
            _cc_security_log "WARN" "integrity-mismatch" "Modified hooks:${_INTEGRITY_WARNINGS}"
        fi
    fi
fi

# Gather project status
BRANCH=$(git -C "$CC_PROJECT_DIR" branch --show-current 2>/dev/null || echo "unknown")
DIRTY_COUNT=$(git -C "$CC_PROJECT_DIR" status --porcelain 2>/dev/null | grep -c '.') || DIRTY_COUNT=0

STATUS="${CC_PROJECT_NAME:-Project} session initialized on branch '${BRANCH}'."
if [ "$DIRTY_COUNT" -gt 0 ]; then
    STATUS="${STATUS} ${DIRTY_COUNT} uncommitted file(s)."
fi

if [ -n "$_INTEGRITY_WARNINGS" ]; then
    STATUS="${STATUS} SECURITY: Hook files differ from framework source:${_INTEGRITY_WARNINGS}. Run update.sh or verify changes are intentional."
fi

# ---- Final reviewer ----
# Older CLAUDE.md files name code-standards-reviewer, and update.sh does not
# rewrite them. So the session hears it when another reviewer is configured.
case "${CC_REVIEWER:-code-standards-reviewer}" in
    code-standards-reviewer) ;;
    cc-reviewer)
        STATUS="${STATUS} FINAL REVIEW before a merge: /cc-review (CC_REVIEWER). It replaces code-standards-reviewer as the mandatory reviewer in CLAUDE.md and AGENTS_README.md."
        if [ ! -f "${CC_PROJECT_DIR}/.claude/skills/cc-review/SKILL.md" ] && [ -z "${CLAUDE_PLUGIN_ROOT:-}" ]; then
            STATUS="${STATUS} The skill cc-review is NOT installed: add cc-review to CC_SKILLS and run update.sh. Do not use another reviewer instead."
        fi
        ;;
    *)
        STATUS="${STATUS} CONFIG ERROR: CC_REVIEWER='${CC_REVIEWER}' is not supported (allowed: code-standards-reviewer, cc-reviewer). Tell the user before any final review."
        ;;
esac

# ---- Connected Projects: update check ----
_UPDATE_CHECK="${CC_PROJECT_DIR}/.claude/cognitive-core/check-update.sh"
if [ -f "$_UPDATE_CHECK" ] && [ -x "$_UPDATE_CHECK" ]; then
    _UPDATE_NOTICE=$("$_UPDATE_CHECK" 2>/dev/null) || true
    if [ -n "$_UPDATE_NOTICE" ]; then
        STATUS="${STATUS} ${_UPDATE_NOTICE}"
    fi
fi

# ---- Session hygiene (glymphatic cleanup) ----
if [ -f "${SCRIPT_DIR}/_session-hygiene.sh" ]; then
    # shellcheck source=_session-hygiene.sh
    source "${SCRIPT_DIR}/_session-hygiene.sh"
    _HYGIENE_NOTICE=$(_cc_session_hygiene "$CC_PROJECT_DIR") || true
    if [ -n "$_HYGIENE_NOTICE" ]; then
        STATUS="${STATUS} ${_HYGIENE_NOTICE}"
    fi
fi

# ---- First-session onboarding ----
_ONBOARD_MARKER="${CC_PROJECT_DIR}/.claude/cognitive-core/.session-started"
if [ ! -f "$_ONBOARD_MARKER" ]; then
    # Count installed agents
    _agent_count=0
    _agent_names=""
    for _af in "${CC_PROJECT_DIR}/.claude/agents/"*.md; do
        [ -f "$_af" ] || continue
        _agent_count=$((_agent_count + 1))
        _agent_names="${_agent_names} $(basename "$_af" .md)"
    done

    # Count installed skills
    _skill_count=0
    _skill_names=""
    for _sd in "${CC_PROJECT_DIR}/.claude/skills/"*/; do
        [ -d "$_sd" ] || continue
        _skill_count=$((_skill_count + 1))
        _skill_names="${_skill_names} $(basename "$_sd")"
    done

    STATUS="${STATUS} FIRST SESSION: Welcome to cognitive-core! Agents (${_agent_count}):${_agent_names}. Skills (${_skill_count}):${_skill_names}. Quick start: '@code-standards-reviewer review my code', '/code-review', '@test-specialist create tests'. Full guide: .claude/AGENTS_README.md"

    # Create marker directory and file
    mkdir -p "$(dirname "$_ONBOARD_MARKER")" 2>/dev/null || true
    date +%s > "$_ONBOARD_MARKER" 2>/dev/null || true
fi

_cc_json_session_context "$STATUS"
