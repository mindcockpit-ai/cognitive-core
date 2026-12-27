#!/bin/bash
# Build one review case for the reviewer comparison (#460).
# Usage: prepare.sh <case> <new directory>
#
# The result is a repository with two commits: "main" is the state before the
# change, "change" is the change with its planted faults. It has no other
# history, no remote and none of the expected findings.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
CASE="${1:?usage: prepare.sh <case> <new directory>}"
OUT="${2:?usage: prepare.sh <case> <new directory>}"
DIR="${HERE}/cases/${CASE}"

[ -f "${DIR}/source" ] || { echo "unknown case: ${CASE}" >&2; exit 1; }
[ ! -e "$OUT" ] || { echo "already exists: ${OUT}" >&2; exit 1; }
COMMIT="$(cat "${DIR}/source")"
git -C "$ROOT" cat-file -e "${COMMIT}^{commit}" 2>/dev/null \
    || { echo "commit ${COMMIT} is missing: a full clone is needed" >&2; exit 1; }

AGENT=".claude/agents/code-standards-reviewer.md"

# Replace the work tree with the state of a commit. The reviewer under test is
# today's agent in every case, not the one from the time of the change.
load() {
    git -C "$OUT" rm -rfq --ignore-unmatch . >/dev/null
    git -C "$ROOT" archive "$1" | tar -x -C "$OUT"
    mkdir -p "${OUT}/.claude/agents"
    cp "${ROOT}/core/agents/code-standards-reviewer.md" "${OUT}/${AGENT}"
}

commit() {
    git -C "$OUT" add -A -f
    GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z" \
        git -C "$OUT" -c user.name=test -c user.email=test@example.com \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "$1"
}

mkdir -p "$OUT"
git -C "$OUT" init -q
git -C "$OUT" symbolic-ref HEAD refs/heads/main
load "${COMMIT}^"
commit "state before the change"
git -C "$OUT" checkout -q -b change
load "$COMMIT"
if [ -f "${DIR}/faults.patch" ]; then
    git -C "$OUT" apply "${DIR}/faults.patch"
fi
commit "$(cat "${DIR}/title")"
