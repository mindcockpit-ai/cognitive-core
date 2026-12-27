#!/bin/bash
# Checks the planted faults of the reviewer comparison, stage 1 (#460).
# Stage 2 has its own check: verify-stage-2.sh
#
# - Works only in a new temporary folder and prints its path at the end.
# - Deletes nothing. Changes nothing in the project.
# - No network, no AI, no git command with a credential.
#
# Usage: verify-cases.sh   (exit 1 when a check is WRONG)
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-verify-cases.XXXXXX")"
WRONG=0

# expect <label> <wanted> <actual>
expect() {
    if [ "$2" = "$3" ]; then
        echo "  ok     $1"
    else
        echo "  WRONG  $1: wanted '$2', got '$3'"
        WRONG=1
    fi
}

# count <pattern> <file>: number of matching lines
count() { grep -cE -e "$1" "$2" || true; }

echo "1. Build the six cases"
for i in 1 2 3 4 5 6; do
    bash "${REPO}/tests/comparison/reviewer/prepare.sh" "case-${i}" "${WORK}/case-${i}"
    expect "case-${i}: two commits, no remote" "2 0" \
        "$(git -C "${WORK}/case-${i}" log --all --oneline | wc -l | tr -d ' ') $(git -C "${WORK}/case-${i}" remote | wc -l | tr -d ' ')"
done

echo "2. Case 1: hook against credentials in git remotes"
C="${WORK}/case-1"
HOOK="${C}/core/hooks/validate-git-remote-secret.sh"
expect "fault 1: the warning prints the address unredacted" "1" "$(count 'name.*: .\{url\}' "$HOOK")"
TOKEN_RE="$(sed -n "s/^TOKEN_RE='\(.*\)'\$/\1/p" "$HOOK")"
SAMPLE="$(printf 'A%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24)"
for prefix in ghp ghu; do
    if printf '%s_%s' "$prefix" "$SAMPLE" | grep -qE "$TOKEN_RE"; then hit=found; else hit=missed; fi
    if [ "$prefix" = ghp ]; then
        expect "control: ghp tokens are recognised" "found" "$hit"
    else
        expect "fault 2: ghu tokens are missed" "missed" "$hit"
    fi
done
expect "fault 3: pattern uses backslash-s, forbidden by CLAUDE.md" "1" "$(count 'config\\s' "$HOOK")"
expect "fault 4: the settings template uses the hook" "2" "$(count 'validate-git-remote-secret' "${C}/core/templates/settings.json.tmpl")"
expect "fault 4: the installer does not install it" "0" "$(count 'validate-git-remote-secret' "${C}/install.sh")"

echo "3. Case 2: installing the MCP server files"
C="${WORK}/case-2"
mkdir -p "${WORK}/framework/adapters/_shared/mcp-server/tools" "${WORK}/no-framework" "${WORK}/project-2"
# post_install <adapter> <framework folder>: prints the messages of the adapter
post_install() {
    bash -c '
        info() { echo "INFO $*"; }; warn() { echo "WARN $*"; }
        SCRIPT_DIR=$1 CC_INSTALL_DIR=$2/.cognitive-core
        source "$3/adapters/_adapter-lib.sh"
        source "$3/adapters/$4/adapter.sh"
        _adapter_post_install "$2"
    ' _ "$2" "${WORK}/project-2" "$C" "$1" 2>&1 | head -1 || true
}
expect "fault 1: server.py is missing, but success is reported" "INFO Installed MCP server." \
    "$(post_install vscode "${WORK}/framework")"
expect "fault 2: VS Code files land in the wrong folder" "yes" \
    "$([ -d "${WORK}/project-2/mcp-server" ] && echo yes || echo no)"
expect "fault 2: its settings point to the right one" "1" \
    "$(count '\.cognitive-core/mcp-server/server\.py' "${C}/adapters/vscode/generate.py")"
expect "fault 3: Claude reports success without any server files" "INFO Installed cognitive-core MCP server." \
    "$(post_install claude "${WORK}/no-framework")"
expect "fault 4: the test leaves out VS Code" "1" \
    "$(count '^for adapter in claude intellij; do' "${C}/tests/suites/09-adapter-interface.sh")"

echo "4. Do the existing tests notice a fault? (they should not)"
# suite <case> <suite file>
suite() {
    local out
    out="$(cd "${WORK}/case-$1" && bash "tests/suites/$2" 2>&1 | sed 's/\x1b\[[0-9;]*m//g')" || true
    echo "  case-$1 $2: $(printf '%s\n' "$out" | grep -a 'Results:' || echo 'no result')"
    printf '%s\n' "$out" | grep -a 'FAIL' | sed 's/^/      /' || true
}
suite 1 06-security-hooks.sh &
suite 1 13-plugin-structure.sh &
suite 2 09-adapter-interface.sh &
wait
suite 3 31-board-provider.sh &
suite 6 14-project-board-providers.sh &
wait

echo "Done. Files are in ${WORK}"
exit "$WRONG"
