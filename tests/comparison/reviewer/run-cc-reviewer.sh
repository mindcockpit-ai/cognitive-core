#!/bin/bash
# Review one case with cc-reviewer and record the same numbers as run-baseline.sh (#460).
# THIS COSTS TOKENS. No run without the user's approval; one approval covers the named cases.
# Usage: run-cc-reviewer.sh [--show] --model <full model id> --budget <usd> <case> <result directory>
#   --show  run the steps without AI and print the AI command, call nothing
# Exit: 0 valid, 1 setup problem, 3 no result, 5 result not publishable
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
STEPS="${ROOT}/core/skills/cc-review/steps/cc_steps.py"
die() { echo "$1" >&2; exit 1; }
usage() { die "usage: run-cc-reviewer.sh [--show] --model <full model id> --budget <usd> <case> <result directory>"; }

SHOW=false MODEL="" BUDGET=""
while [ $# -gt 0 ]; do
    case "$1" in
        --show) SHOW=true; shift ;;
        --model) MODEL="${2:-}"; shift 2 || usage ;;
        --budget) BUDGET="${2:-}"; shift 2 || usage ;;
        -*) usage ;;
        *) break ;;
    esac
done
[ $# -eq 2 ] && [ -n "$MODEL" ] && [ -n "$BUDGET" ] || usage
CASE="$1" RESULTS="$2"
[ -f "${HERE}/cases/${CASE}/source" ] || die "unknown case: ${CASE}"
for tool in jq claude shellcheck python3; do command -v "$tool" >/dev/null || die "$tool is missing"; done
[ ! -e "${RESULTS}/${CASE}.json" ] || die "result exists already: ${RESULTS}/${CASE}.json"

umask 077
BOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-review.XXXXXX")" && pwd -P)"
bash "${HERE}/prepare.sh" "$CASE" "${BOX}/repo"
echo "Run folder: ${BOX}/run"
START="$(date +%s)"
python3 -I "$STEPS" collect --repo "${BOX}/repo" --base main --head change \
    --profile "${ROOT}/core/skills/cc-review/steps/profiles/cc-reviewer.json" --out "${BOX}/run"
JUDGE=(python3 -I "$STEPS" judge "${BOX}/run" --client claude --model "$MODEL" --budget "$BUDGET")
if [ "$SHOW" = true ]; then
    echo "steps without AI: $(($(date +%s) - START)) s"
    "${JUDGE[@]}" --show
    exit 0
fi
"${JUDGE[@]}" || true
RC=0
python3 -I "$STEPS" finish "${BOX}/run" > "${BOX}/report.txt" || RC=$?
SECONDS_USED=$(($(date +%s) - START))
[ -f "${BOX}/run/judge.json" ] || die "the AI step did not start, see above"

STATUS=valid REASON=""
[ "$RC" -eq 0 ] || { STATUS=no_result; REASON="$(jq -r '.incomplete | join("; ")' "${BOX}/run/report.json")"; }
jq --arg case "$CASE" --arg status "$STATUS" --arg reason "$REASON" --argjson seconds "$SECONDS_USED" \
    --arg version "$(claude --version 2>/dev/null | head -1)" --arg date "$(date -u +%Y-%m-%d)" \
    --arg commit "$(git -C "$ROOT" rev-parse HEAD:core/skills/cc-review/steps)" \
    --slurpfile report "${BOX}/run/report.json" '
    # A call without numbers means that the tokens are unknown, not 0
    (.calls | all(has("cost_usd"))) as $known |
    {case: $case, agent: "cc-reviewer", status: $status, reason: $reason, date: $date, model_requested: .model,
     models_used: ([.calls[].models[]?] | unique), client: $version, steps_tree: $commit,
     tokens: (if $known then .total | {input, output, cache_read, cache_creation} else null end),
     cost_usd: (if $known then .total.cost_usd else null end), budget_usd, seconds: $seconds,
     ai_seconds: .total.seconds, calls: (.calls | length), verdict: $report[0].verdict, counts: $report[0].counts}' \
    "${BOX}/run/judge.json" > "${BOX}/${CASE}.json"
cp "${BOX}/run/report.md" "${BOX}/${CASE}.md"

echo "${CASE}: ${STATUS}${REASON:+ (${REASON})}"
jq -r '"tokens \(if .tokens then (.tokens | add) else "unknown" end), cost \(.cost_usd // "unknown") USD, \(.seconds) s, of which AI \(.ai_seconds) s"' "${BOX}/${CASE}.json"
# The repository is public: a possible private detail is shown, not saved
FOUND="$(cd "$BOX" && for word in "$HOME" "$ROOT" "$BOX" "$(id -un)" "$(hostname)"; do
    grep -HniwF -e "$word" "${CASE}.json" "${CASE}.md" || true; done)"
if [ -n "$FOUND" ]; then
    { echo "Possible private data, result NOT saved:"; printf '%s\n' "$FOUND" | cut -c1-300; } >&2
    exit 5
fi
mkdir -p "$RESULTS"
install -m 644 "${BOX}/${CASE}.json" "${BOX}/${CASE}.md" "$RESULTS"
[ "$STATUS" = valid ] || exit 3
