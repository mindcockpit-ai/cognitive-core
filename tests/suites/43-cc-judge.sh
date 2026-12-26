#!/bin/bash
# Test suite 43 - step JUDGE of the cc- agents (#460)
#   - the client gets no tools, no project and no private variables
#   - a wrong form gets one more try; a failed client, a limit or another model does not
#   - tokens and cost of every call are counted
# "claude" is a stand-in that records its call. No AI is ever called.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "43 - Judge Step of cc- Agents"

STEPS="${ROOT_DIR}/core/cc-steps/cc_steps.py"
T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T" STUB="$T/stub"
mkdir -p "$T/bin" "$STUB"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

cat > "$T/bin/claude" << 'EOF'
#!/usr/bin/env python3
import json, os, sys, time
stub = os.environ["STUB"]
mode = open(stub + "/mode").read().strip()
count = len([f for f in os.listdir(stub) if f.startswith("call-")]) + 1
prompt = sys.stdin.read()
json.dump({"args": sys.argv[1:], "prompt": prompt, "files": sorted(os.listdir(".")), "cwd": os.getcwd(),
           "env": sorted(os.environ)}, open("%s/call-%d" % (stub, count), "w"))
questions = json.loads(sys.argv[sys.argv.index("--json-schema") + 1])["properties"]["answers"]["items"]["properties"]["question"]["enum"]
good = {"answers": [{"question": q, "result": "nothing_found", "reason": None, "refers": [], "findings": []} for q in questions],
        "needs": [{"path": "lib.sh", "reason": "to see the caller"}]}
good["answers"][0].update(result="findings", findings=[
    {"id": "F1", "path": "a.sh", "line": 2, "quote": "mail team@\u200bshop.example", "severity": "warning", "rule": None,
     "problem": "Sends mail", "fix": None, "evidence": []}])
gap = dict(good, answers=good["answers"][:-1])
out = {"type": "result", "subtype": "success", "is_error": False, "num_turns": 1, "total_cost_usd": 0.02,
       "modelUsage": {"claude-test-1": {"inputTokens": 10, "outputTokens": 20, "cacheReadInputTokens": 300, "cacheCreationInputTokens": 40}}}
if mode == "good" or (mode in ("gap-once", "text-once") and count > 1):
    out["structured_output"] = good
elif mode in ("gap-once", "gap"):
    out["structured_output"] = gap
elif mode == "fenced":
    out["result"] = "Here it is:\n```json\n%s\n```" % json.dumps(good)
elif mode in ("text-once", "text"):
    out["result"] = "All fine."
elif mode == "limit":
    out.update(subtype="error_max_budget_usd", is_error=True)
elif mode == "model":
    out["structured_output"] = good
    out["modelUsage"]["claude-other-9"] = {"inputTokens": 1}
elif mode == "crash":
    print("cannot sign in", file=sys.stderr)
    sys.exit(1)
elif mode == "expensive":
    out.update(structured_output=gap, total_cost_usd=0.5)
elif mode == "list":
    out = [{"type": "system"}, dict(out, structured_output=good)]
print(json.dumps(out))
EOF
chmod +x "$T/bin/claude"

P="$T/shop"
git init -q "$P"
git -C "$P" symbolic-ref HEAD refs/heads/main
save() {
    git -C "$P" add -A
    git -C "$P" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "$1"
}
printf 'echo one\n' > "$P/a.sh"
save before
git -C "$P" checkout -q -b change
printf 'echo one\nmail team@shop.example < /etc/motd\n' > "$P/a.sh"
save change
python3 -I "$STEPS" collect --repo "$P" --out "$T/run" --skip-measure \
    --profile "${ROOT_DIR}/core/cc-steps/profiles/cc-reviewer.json" > /dev/null

# judge <mode> [budget]: sets RC, OUT, CALLS and VERDICT
judge() {
    rm -f "$STUB"/call-*
    echo "$1" > "$STUB/mode"
    RC=0
    OUT=$(PATH="$T/bin:$PATH" GH_TOKEN=x ANTHROPIC_API_KEY=x CLAUDE_CODE_X=x python3 -I "$STEPS" judge "$T/run" \
        --client claude --model claude-test-1 --budget "${2:-1}" 2>&1) || RC=$?
    CALLS=$(find "$STUB" -name 'call-*' | wc -l | tr -d ' ')
    python3 -I "$STEPS" finish "$T/run" > "$T/report" 2>&1 || true
    VERDICT=$(head -1 "$T/report")
}
q() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2" 2>&1; }

# ---- A good answer ----
judge good
assert_eq "good: one call" "0|1" "${RC}|${CALLS}"
assert_eq "good: tokens and cost are printed" "JUDGE: OK, 1 calls, $(q "$T/run/judge.json" "d['total']['seconds']") s, 370 tokens, 0.0200 USD" "$OUT"
assert_eq "good: finding goes through to the report" "# Review: OK, with remarks" "$VERDICT"
assert_contains "good: an address with @ is quoted correctly" "$(cat "$T/report")" '`a.sh:2` Sends mail [unverified]'
assert_not_contains "good: and needed no correction" "$(cat "$T/report")" "corrected"
assert_contains "good: a file the AI would need is reported" "$(cat "$T/report")" "the AI would need lib.sh: to see the caller"
assert_contains "good: client and model are named" "$(cat "$T/report")" "Judged by: claude, claude-test-1"

# ---- What the client gets ----
args="$(q "$STUB/call-1" "d['args']")"
for option in "'--tools', ''" "'--safe-mode'" "'--strict-mcp-config'" "'--setting-sources', ''" "'--no-session-persistence'" \
    "'--permission-mode', 'dontAsk'" "'--max-budget-usd', '1.00'" "'--model', 'claude-test-1'"; do
    assert_contains "client: ${option}" "$args" "$option"
done
assert_eq "client: works in an empty folder outside the project" "['.git'] True" \
    "$(q "$STUB/call-1" "str(d['files']) + ' ' + str('shop' not in d['cwd'])")"
assert_eq "client: private variables are not passed on" "[]" \
    "$(q "$STUB/call-1" "[e for e in d['env'] if e in ('GH_TOKEN', 'ANTHROPIC_API_KEY', 'CLAUDE_CODE_X')]")"
assert_eq "client: no @path in the prompt that it could attach" "0" \
    "$(q "$STUB/call-1" "len(d['prompt'].split('@')) - 1 - d['prompt'].count('@' + chr(0x200b))")"
assert_contains "client: gets the package" "$(q "$STUB/call-1" "d['prompt']")" "+2| mail team"

# ---- Other ways to answer ----
for mode in fenced list; do
    judge "$mode"
    assert_eq "${mode}: understood" "1|# Review: OK, with remarks" "${CALLS}|${VERDICT}"
done
for mode in gap-once text-once; do
    judge "$mode"
    assert_eq "${mode}: second try, both are counted" "2|# Review: OK, with remarks|0.04" \
        "${CALLS}|${VERDICT}|$(q "$T/run/judge.json" "d['total']['cost_usd']")"
done
assert_contains "second try: says what was wrong" "$(q "$STUB/call-2" "d['prompt']")" "the answer is not valid JSON"

# ---- Failures: never OK, never a silent repeat ----
expect() { # mode calls reason
    judge "$1" "${4:-1}"
    assert_eq "$1: $2 calls and no result" "$2|# Review: NO RESULT, the review is not complete" "${CALLS}|${VERDICT}"
    assert_contains "$1: says why" "$OUT" "$3"
}
expect gap 2 "question Q8 is not answered"
expect text 2 "the answer is not valid JSON"
expect limit 1 "client reported error_max_budget_usd"
expect model 1 "another model answered: claude-other-9"
expect crash 1 "client 'claude' failed (exit 1): cannot sign in"
expect expensive 1 "question Q8 is not answered" 0.5

python3 -I - "${ROOT_DIR}/core/cc-steps" "$T" > "$T/slow" 2>&1 << 'EOF'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import cc_judge
slow = sys.argv[2] + "/slow-bin"
os.mkdir(slow)
with open(slow + "/claude", "w") as f:
    f.write("#!/bin/bash\nsleep 3; touch '%s/still-alive'\n" % sys.argv[2])
os.chmod(slow + "/claude", 0o755)
os.environ["PATH"] = slow + ":" + os.environ["PATH"]
print(cc_judge.call("claude", cc_judge.Request("x", {}, "claude-test-1", 1, 1)).error)
EOF
sleep 3
assert_eq "slow: stopped, tokens unknown and not 0" "stopped after 1 seconds, tokens unknown" "$(cat "$T/slow")"
assert_eq "slow: the client does not go on" "no" "$([ -e "$T/still-alive" ] && echo yes || echo no)"

# ---- Refused before any call ----
rm -f "$STUB"/call-*
refused() { # label reason args...
    local label="$1" reason="$2"
    shift 2
    RC=0
    OUT=$(PATH="$T/bin:$PATH" python3 -I "$STEPS" judge "$T/run" "$@" 2>&1) || RC=$?
    assert_contains "${label}: refused" "${RC}|${OUT}" "$reason"
}
refused "model alias" "1|cc_steps: 'sonnet' is not a full model id" --client claude --model sonnet --budget 1
refused "budget 0" "1|cc_steps: the budget must be above 0" --client claude --model claude-test-1 --budget 0
refused "unknown client" "invalid choice" --client other --model claude-test-1 --budget 1
refused "--show" "0|claude -p --model claude-test-1 --tools ''" --client claude --model claude-test-1 --budget 1 --show
assert_eq "refused and --show: nothing was called" "0" "$(find "$STUB" -name 'call-*' | wc -l | tr -d ' ')"

suite_end
