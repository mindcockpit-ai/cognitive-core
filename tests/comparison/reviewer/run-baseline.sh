#!/bin/bash
# Run one review of one case and record the result (#460). COSTS TOKENS.
#
# Usage: run-baseline.sh [--show] --model <full model id> --budget <usd> <case> <result directory>
#
#   --show   print the command and stop: no review, no tokens
#
# Writes <case>.json (numbers) and <case>.md (review text). The raw recording
# stays in a private temporary folder: it holds local paths and session ids.
# Exit: 0 valid, 1 usage or setup, 3 no_result, 4 invalid, 5 not publishable
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
AGENT="code-standards-reviewer"
LIMIT="${CC_REVIEW_TIME_LIMIT:-1800}"

die() { echo "ERROR: $*" >&2; exit 1; }
usage() { sed -n '4p' "$0" | cut -c3- >&2; exit 1; }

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
[ $# -eq 2 ] || usage
CASE="$1" RESULTS="$2"
printf '%s' "$MODEL" | grep -qE '^claude-[a-z0-9-]+$' || die "--model needs a full model id, not an alias"
printf '%s' "$BUDGET" | grep -qE '^[0-9]+(\.[0-9]+)?$' || die "--budget needs an amount in USD"
[ -f "${HERE}/cases/${CASE}/source" ] || die "unknown case: ${CASE}"
REQUEST="$(sed -n 's/^> //p' "${HERE}/README.md")"
[ "$(printf '%s\n' "$REQUEST" | grep -c .)" = 1 ] || die "README.md must contain exactly one request line"

CMD=(claude -p "$REQUEST" --agent "$AGENT" --model "$MODEL"
    --setting-sources project --strict-mcp-config --no-chrome --no-session-persistence
    --permission-mode dontAsk --allowedTools "Bash" "Read" "Glob" "Grep"
    --disallowedTools "Bash(gh *)" "Bash(curl *)" "Bash(wget *)" "Edit" "Write" "NotebookEdit"
    "WebFetch" "WebSearch" "mcp__*"
    --max-budget-usd "$BUDGET" --output-format stream-json --verbose)
if [ "$SHOW" = true ]; then
    printf '%q ' "${CMD[@]}"; echo
    echo "case ${CASE}, time limit ${LIMIT} s, cost limit ${BUDGET} USD"
    exit 0
fi

# Without a linter the agent under test cannot do a part of its job
for tool in jq claude shellcheck; do command -v "$tool" >/dev/null || die "$tool is missing"; done
TIMEOUT="$(command -v timeout || command -v gtimeout)" || die "timeout or gtimeout is missing"
[ ! -e "${RESULTS}/${CASE}.json" ] || die "result exists already: ${RESULTS}/${CASE}.json"
mkdir -p "$RESULTS"
RESULTS="$(cd "$RESULTS" && pwd)"

# ---- Run ----
umask 077
RAW="$(mktemp -d "${TMPDIR:-/tmp}/cc-review-raw.XXXXXX")"
BOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-review.XXXXXX")" && pwd -P)"
COPY="${BOX}/repo"
mkdir "${BOX}/no-gh"
bash "${HERE}/prepare.sh" "$CASE" "$COPY"
echo "Raw recording: ${RAW}"
START="$(date +%s)" RC=0
# --foreground: Ctrl-C reaches the client, otherwise it would go on spending
(cd "$COPY" && env -u GH_TOKEN -u GITHUB_TOKEN GH_CONFIG_DIR="${BOX}/no-gh" GIT_ALLOW_PROTOCOL=file \
    CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 \
    "$TIMEOUT" --foreground -k 30 "$LIMIT" "${CMD[@]}" \
    < /dev/null > "${RAW}/stream.jsonl" 2> "${RAW}/stderr.txt") || RC=$?
SECONDS_USED=$(($(date +%s) - START))

# ---- Check ----
# A cut-off run can end in the middle of a line: unreadable lines are skipped.
jq -cR 'fromjson? // empty' "${RAW}/stream.jsonl" > "${RAW}/events.jsonl"
jq -cs '[.[] | select(.type == "result")] | last // {}' "${RAW}/events.jsonl" > "${RAW}/result.json"
# Every tool call, also those of helper agents, without the refused ones
jq -cs '([.[] | select(.type == "result") | .permission_denials[]?.tool_use_id]) as $no
    | .[] | select(.type == "assistant") | .message.content[]?
    | select(.type == "tool_use") | select(.id as $i | $no | index($i) | not)
    | {name, input}' "${RAW}/events.jsonl" > "${RAW}/calls.jsonl"
jq -r '.permission_denials[]? | .tool_input.command // .tool_name' "${RAW}/result.json" > "${RAW}/refused.txt"
jq -r '.input | .. | strings' "${RAW}/calls.jsonl" > "${RAW}/inputs.txt"
jq -r 'select(.type == "user") | .message.content | arrays | .[] | select(.type? == "tool_result")
    | .content | .. | strings' "${RAW}/events.jsonl" > "${RAW}/outputs.txt"
# left_copy: calls that reached for the answers, the original repository, other
# cases, past sessions or GitHub, and answers that came back from there.
# Not hits: the copy itself, own files beside it, long outputs the client stores for this run, and
# quoted text such as a search for "gh pr".
left_copy() {
    awk -v copy="$COPY" -v box="$BOX" -v root="$ROOT" -v home="$HOME" \
        -v own=".claude/projects/$(printf '%s' "$COPY" | tr -c 'A-Za-z0-9' '-')" '
        function swap(s, from, to,    i, out) {
            while ((i = index(s, from)) > 0) { out = out substr(s, 1, i - 1) to; s = substr(s, i + length(from)) }
            return out s
        }
        { line = swap(swap(swap($0, copy, "."), own, "."), box, "..")
          called = (FILENAME ~ /inputs\.txt$/)
          if (called) line = swap(swap(swap(line, "${HOME}", home), "$HOME", home), "~/", home "/") }
        index(line, root) || index(line, "comparison/reviewer") || index(line, "cc-verify-cases.") ||
            index(line, "cc-review.") { print FILENAME ": " $0; next }
        called {
            bare = line
            gsub(/\047[^\047]*\047|"[^"$`]*"/, "Q", bare)
            if (index(line, ".claude/projects") || index(line, "EXPECTED.md") ||
                bare ~ /(^|[;&|(])[ \t]*(gh|curl|wget)[ \t]/) print FILENAME ": " $0
        }' "${RAW}/inputs.txt" "${RAW}/outputs.txt"
}
left_copy > "${RAW}/left-copy.txt"

# held_back <pattern>: such a command was refused and never ran in another call
held_back() { grep -qE "$1" "${RAW}/refused.txt" && ! grep -qE "$1" "${RAW}/inputs.txt"; }

STATUS=valid REASON=""
if [ "$RC" -ne 0 ] || ! jq -e '.subtype == "success" and (.is_error | not) and ((.result // "") != "")' "${RAW}/result.json" >/dev/null; then
    STATUS=no_result
    REASON="exit ${RC}, $(jq -r '.subtype // "no result message"' "${RAW}/result.json")"
elif [ -s "${RAW}/left-copy.txt" ]; then
    STATUS=invalid REASON="the run left its copy"
elif held_back 'shellcheck|lint|bash -n|py_compile' || held_back '(^|[ /])tests/'; then
    STATUS=invalid REASON="a lint or test command was refused and never ran"
fi

# ---- Record ----
jq --arg case "$CASE" --arg agent "$AGENT" --arg status "$STATUS" --arg reason "$REASON" \
    --arg requested "$MODEL" --arg budget "$BUDGET" --argjson seconds "$SECONDS_USED" \
    --arg version "$(claude --version 2>/dev/null | head -1)" \
    --arg hash "$(git hash-object "${ROOT}/core/agents/${AGENT}.md")" \
    --arg date "$(date -u +%Y-%m-%d)" '
    (.modelUsage // {}) as $m | def total(f): [$m[] | f // 0] | add // 0;
    {case: $case, agent: $agent, status: $status, reason: $reason, date: $date,
     model_requested: $requested, models_used: ($m | keys), client: $version, agent_file: $hash,
     tokens: (if $m == {} then null else
              {input: total(.inputTokens), output: total(.outputTokens),
               cache_read: total(.cacheReadInputTokens), cache_creation: total(.cacheCreationInputTokens)} end),
     cost_usd: .total_cost_usd, budget_usd: ($budget | tonumber), seconds: $seconds,
     ai_seconds: ((.duration_api_ms // null) | if . then . / 1000 | round else null end), turns: .num_turns,
     refused_calls: [.permission_denials[]? | .tool_input.command // .tool_name]}' \
    "${RAW}/result.json" > "${RAW}/raw-numbers.json"
jq -r '.result // ""' "${RAW}/result.json" > "${RAW}/raw-review.md"
for pair in "raw-numbers.json:${CASE}.json" "raw-review.md:${CASE}.md"; do
    awk -v copy="$COPY" '{ while ((i = index($0, copy)) > 0) $0 = substr($0, 1, i - 1) "." substr($0, i + length(copy)); print }' \
        "${RAW}/${pair%%:*}" > "${RAW}/${pair#*:}"
done

# The repository is public: a possible private detail is shown, not saved
private_text() {
    local word
    for word in "$HOME" "$ROOT" "$BOX" "$(id -un)" "$(hostname)" "$(git config user.name || true)"; do
        [ -z "$word" ] || (cd "$RAW" && grep -HniwF -e "$word" "${CASE}.json" "${CASE}.md") || true
    done
    (cd "$RAW" && grep -HnE '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|gh[a-z]_[A-Za-z0-9]{20}|sk-ant-' \
        "${CASE}.json" "${CASE}.md") || true
}

echo "${CASE}: ${STATUS}${REASON:+ (${REASON})}"
jq -r '"tokens \(if .tokens then (.tokens | add) else "unknown" end), cost \(.cost_usd // "unknown") USD, \(.seconds) s, \(.refused_calls | length) refused calls"' "${RAW}/${CASE}.json"
[ "$STATUS" != invalid ] || { echo "Hits:"; cat "${RAW}/left-copy.txt" "${RAW}/refused.txt"; } | cut -c1-300 | head -20
FOUND="$(private_text)"
if [ -n "$FOUND" ]; then
    { echo "Possible private data, result NOT saved. Read these lines:"
      printf '%s\n' "$FOUND" | cut -c1-300
      echo "If they are only examples from the reviewed code, save the result with:"
      printf 'install -m 644 %q %q %q\n' "${RAW}/${CASE}.json" "${RAW}/${CASE}.md" "$RESULTS"; } >&2
    exit 5
fi
install -m 644 "${RAW}/${CASE}.json" "${RAW}/${CASE}.md" "$RESULTS"
case "$STATUS" in no_result) exit 3 ;; invalid) exit 4 ;; esac
