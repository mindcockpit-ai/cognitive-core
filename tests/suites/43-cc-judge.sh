#!/bin/bash
# Test suite 43 - step JUDGE of the cc- agents (#460)
#   - the client gets no tools, no project and no private variables
#   - a wrong form gets one more try; a failed client, a limit or another model does not
#   - tokens and cost of every call are counted
#   - "codex" works only when the project names it, and any use of a tool is a failure
# "claude" and "codex" are stand-ins that record their calls. No AI is ever called.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "43 - Judge Step of cc- Agents"

STEPS="${ROOT_DIR}/core/skills/cc-review/steps/cc_steps.py"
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
# A conf that git does not know, so its text in the folder counts
echo cognitive-core.conf > "$P/.git/info/exclude"
: > "$P/cognitive-core.conf"
python3 -I "$STEPS" collect --repo "$P" --out "$T/run" --skip-measure \
    --profile "${ROOT_DIR}/core/skills/cc-review/steps/profiles/cc-reviewer.json" > /dev/null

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

python3 -I -B - "${ROOT_DIR}/core/skills/cc-review/steps" "$T" > "$T/slow" 2>&1 << 'EOF'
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
refused "budget 0" "1|cc_steps: the budget must be above 0 and at most 20" --client claude --model claude-test-1 --budget 0
for budget in nan inf 21; do
    refused "budget ${budget}" "1|cc_steps: the budget must be above 0 and at most 20" --client claude --model claude-test-1 --budget "$budget"
done
refused "unknown client" "invalid choice" --client other --model claude-test-1 --budget 1
refused "--show" "0|claude -p --model claude-test-1 --tools ''" --client claude --model claude-test-1 --budget 1 --show
assert_eq "refused and --show: nothing was called" "0" "$(find "$STUB" -name 'call-*' | wc -l | tr -d ' ')"

# ---- codex: a stand-in with the event stream of version 0.180.0 (#463) ----
cat > "$T/bin/codex" << 'EOF'
#!/usr/bin/env python3
import json, os, sys
stub = os.environ["STUB"]
mode = open(stub + "/mode").read().strip()
if sys.argv[1:] == ["--version"]:
    print("codex-cli " + ("0.999.0" if mode == "new" else "0.180.0"))
    sys.exit()
count = len([f for f in os.listdir(stub) if f.startswith("call-")]) + 1
schema = json.load(open(sys.argv[sys.argv.index("--output-schema") + 1]))
json.dump({"client": "codex", "args": sys.argv[1:], "prompt": sys.stdin.read(), "files": sorted(os.listdir(".")), "cwd": os.getcwd(),
           "env": sorted(os.environ)}, open("%s/call-%d" % (stub, count), "w"))
questions = schema["properties"]["answers"]["items"]["properties"]["question"]["enum"]
good = {"answers": [{"question": q, "result": "nothing_found", "reason": None, "refers": [], "findings": []} for q in questions], "needs": []}
def out(kind, **more): print(json.dumps(dict(more, type=kind)))
def item(kind, state="completed", **more): out("item." + state, item=dict(more, id="item_1", type=kind))
if mode == "signin":
    print("Not logged in. Run `codex login`", file=sys.stderr)
    sys.exit(1)
out("thread.started", thread_id="x")
out("turn.started")
item("reasoning", text="Let me see")
item("error", message="only a warning", severity="warning")
if mode == "exec": item("tool_call", tool="exec")
if mode == "started": item("tool_call", "started", tool="exec")
if mode == "patch": item("file_change", changes=[], status="failed")
if mode == "future": item("something_new")
if mode == "event": out("tool.used")
if mode == "reroute": item("error", message="model rerouted: gpt-0-test -> gpt-0-mini")
if mode == "reconnect": out("error", message="Reconnecting 1/5")
if mode == "failed":
    out("turn.failed", error={"message": "budget exhausted"})
    sys.exit(1)
if mode == "gap" or (mode == "gap-once" and count == 1): good["answers"].pop()
item("agent_message", text=json.dumps(good))
out("turn.completed", usage={"input_tokens": 1000, "cached_input_tokens": 400, "output_tokens": 50, "reasoning_output_tokens": 20})
EOF
chmod +x "$T/bin/codex"

# codex <mode> [tokens]: sets RC, OUT, CALLS and VERDICT
codex() {
    rm -f "$STUB"/call-*
    echo "$1" > "$STUB/mode"
    RC=0
    OUT=$(PATH="$T/bin:$PATH" OPENAI_API_KEY=x CODEX_HOME="$T/codex-home" python3 -I "$STEPS" judge "$T/run" \
        --client codex --model gpt-0-test --max-tokens "${2:-9000}" 2>&1) || RC=$?
    CALLS=$(find "$STUB" -name 'call-*' | wc -l | tr -d ' ')
    python3 -I "$STEPS" finish "$T/run" > "$T/report" 2>&1 || true
    VERDICT=$(head -1 "$T/report")
}
OFF="1|0|cc_steps: client 'codex' is not allowed: CC_REVIEW_CLIENTS in cognitive-core.conf does not name it"
codex good
assert_eq "codex: refused when nothing is configured" "$OFF" "${RC}|${CALLS}|${OUT}"
echo 'CC_REVIEW_CLIENTS="claude"' > "$P/cognitive-core.conf"
codex good
assert_eq "codex: refused when the list does not name it" "$OFF" "${RC}|${CALLS}|${OUT}"
echo 'CC_REVIEW_CLIENTS="codex"' > "$P/cognitive-core.conf"
judge good
assert_contains "claude: refused when only codex is named" "${CALLS}|${OUT}" "0|cc_steps: client 'claude' is not allowed"
echo 'CC_REVIEW_CLIENTS="claude codex"' > "$P/cognitive-core.conf"
judge crash
assert_eq "no fallback: a failed claude does not lead to codex" "1|[]" \
    "${CALLS}|$(q "$STUB/call-1" "[d['client']] if 'client' in d else []")"

codex good
assert_eq "codex: a good answer goes through to the report" "0|1|# Review: OK" "${RC}|${CALLS}|${VERDICT}"
assert_contains "codex: tokens are counted, no price is invented" "$OUT" "1050 tokens, price not reported"
assert_contains "codex: named in the report" "$(cat "$T/report")" "Judged by: codex, gpt-0-test"
args="$(q "$STUB/call-1" "' '.join(d['args'])")"
for option in "exec --json --model gpt-0-test" "--sandbox read-only" "--ephemeral" "--ignore-user-config" "--ignore-rules" "--no-subagents" \
    "--web-search disabled" "--disable shell_tool" "--disable unified_exec" "limit_tokens=9000"; do
    assert_contains "codex: ${option}" "$args" "$option"
done
assert_eq "codex: works in an empty folder" "['.git'] True" "$(q "$STUB/call-1" "str(d['files']) + ' ' + str('shop' not in d['cwd'])")"
assert_eq "codex: its login folder is passed on, no key" "['CODEX_HOME']" \
    "$(q "$STUB/call-1" "[e for e in d['env'] if e in ('CODEX_HOME', 'OPENAI_API_KEY')]")"
codex reconnect
assert_eq "codex: a repeated connection is no failure" "1|# Review: OK" "${CALLS}|${VERDICT}"

expect_codex() { # mode calls reason [tokens]
    codex "$1" "${4:-9000}"
    assert_eq "codex $1: $2 calls and no result" "$2|# Review: NO RESULT, the review is not complete" "${CALLS}|${VERDICT}"
    assert_contains "codex $1: says why" "$OUT" "$3"
}
expect_codex exec 1 "the client used a tool: exec"
expect_codex started 1 "the client used a tool: exec"
expect_codex patch 1 "the client used a tool: file_change"
expect_codex future 1 "the client used a tool: something_new"
expect_codex event 1 "the client used a tool: unknown event tool.used"
expect_codex reroute 1 "client reported: model rerouted: gpt-0-test -> gpt-0-mini"
expect_codex failed 1 "client reported: budget exhausted"
expect_codex signin 1 "client 'codex' failed (exit 1): Not logged in"
expect_codex gap 2 "question Q8 is not answered"
expect_codex gap 1 "question Q8 is not answered" 650
codex gap-once
assert_eq "codex: the second try gets only what is left of the tokens" "2|# Review: OK|True" \
    "${CALLS}|${VERDICT}|$(q "$STUB/call-2" "'limit_tokens=8350,' in ' '.join(d['args'])")"
codex new
assert_contains "codex: a version that nobody checked is refused" "${RC}|${CALLS}|${OUT}" \
    "1|0|cc_steps: client 'codex' has version 0.999.0, but only 0.180.0 was checked"

mkdir -p "$T/codex-home"
echo 'Always be kind.' > "$T/codex-home/AGENTS.md"
codex good
assert_contains "codex: says that personal instructions go into the prompt" "$OUT" "note: codex adds your personal AGENTS.md (16 bytes) to the prompt"
assert_contains "codex: and records it" "$(q "$T/run/judge.json" "d['notes']")" "AGENTS.md"

rm -f "$STUB"/call-*
refused "codex without a token limit" "1|cc_steps: client 'codex' needs --max-tokens as its only limit" --client codex --model gpt-0-test --budget 1
refused "claude without a price limit" "1|cc_steps: client 'claude' needs --budget as its only limit" --client claude --model claude-test-1 --max-tokens 5
refused "codex model alias" "is not a full model id" --client codex --model latest --max-tokens 5
assert_eq "refused: nothing was called" "0" "$(find "$STUB" -name 'call-*' | wc -l | tr -d ' ')"

suite_end
