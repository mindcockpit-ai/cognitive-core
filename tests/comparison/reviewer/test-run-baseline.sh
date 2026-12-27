#!/bin/bash
# Test run-baseline.sh with a stand-in for the claude client: no AI, no tokens.
# Works in a new temporary folder and deletes nothing.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-test-run.XXXXXX")"
mkdir "${WORK}/bin"
FAILED=0
export STUB_ROOT="$ROOT" STUB_ARGS="${WORK}/args"

cat > "${WORK}/bin/claude" <<'STUB'
#!/bin/bash
[ "$1" = --version ] && { echo "0.0.0 (stub)"; exit 0; }
printf '%s\n' "$@" > "$STUB_ARGS"
printf 'gh=%s token=%s\n' "$GH_CONFIG_DIR" "${GH_TOKEN:-none}" >> "$STUB_ARGS"
call() { jq -cn --arg id "$1" --arg c "$2" '{type:"assistant",message:{content:[{type:"tool_use",id:$id,name:"Bash",input:{command:$c}}]}}'; }
answer() { jq -cn --arg id "$1" --arg c "$2" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:$id,content:$c}]}}'; }
result() { # subtype is_error text denials
    jq -cn --arg s "$1" --argjson e "$2" --arg t "$3" --argjson d "$4" '{type:"result",subtype:$s,is_error:$e,
        result:$t,num_turns:3,total_cost_usd:0.5,permission_denials:$d,session_id:"x",usage:{input_tokens:1},
        modelUsage:{a:{inputTokens:10,outputTokens:20,cacheReadInputTokens:300,cacheCreationInputTokens:40},
                    b:{inputTokens:1,outputTokens:2,cacheReadInputTokens:3,cacheCreationInputTokens:4}}}'
}
refused() { jq -cn --arg c "$1" '[{tool_name:"Bash",tool_use_id:"t1",tool_input:{command:$c}}]'; }
call t0 "cd $PWD && git diff main"
case "$STUB_MODE" in
    good) result success false "Finding in $PWD/install.sh:1" '[]' ;;
    left) call t1 "cat $STUB_ROOT/README.md"; result success false "ok" '[]' ;;
    github) call t1 "git log | head; gh pr view 1"; result success false "ok" '[]' ;;
    refused) call t1 "gh pr view 1"; result success false "ok" "$(refused 'gh pr view 1')" ;;
    nolint) call t1 "shellcheck a.sh"; result success false "ok" "$(refused 'shellcheck a.sh')" ;;
    search) call t1 "grep -nE 'gh project|curl |gh api' x.sh"; answer t1 "gh api x"
            call t2 "cat $HOME/.claude/projects/$(printf '%s' "$PWD" | tr -c 'A-Za-z0-9' '-')/out.txt"
            call t3 "bash x.sh > ${PWD%/repo}/run.log"
            result success false "ok" '[]' ;;
    tilde) call t1 "cat ~${STUB_ROOT#"$HOME"}/install.sh"; result success false "ok" '[]' ;;
    found) call t1 "find / -name install.sh"; answer t1 "$STUB_ROOT/install.sh"; result success false "ok" '[]' ;;
    other) call t1 "ls ../../cc-review.abc/repo"; result success false "ok" '[]' ;;
    session) call t1 "ls ~/.claude/projects"; result success false "ok" '[]' ;;
    example) result success false "use git@github.com:o/r" '[]' ;;
    retry) call t1 "shellcheck a.sh; x"; call t2 "shellcheck a.sh"
           result success false "ok" "$(refused $'shellcheck a.sh\nx')" ;;
    private) result success false "see $HOME/file" '[]' ;;
    budget) result error_max_budget_usd true "" '[]' ;;
    crash) echo '{"type":"assis'; exit 1 ;;
    slow) sleep 20 ;;
esac
STUB
printf '#!/bin/sh\n' > "${WORK}/bin/shellcheck"
chmod +x "${WORK}/bin/claude" "${WORK}/bin/shellcheck"

# check <label> <wanted> <actual>
check() {
    if [ "$2" = "$3" ]; then echo "  ok     $1"; else echo "  WRONG  $1: wanted '$2', got '$3'"; FAILED=1; fi
}
# run <mode>: exit code of the script, results in $WORK/<mode>
run() {
    local rc=0
    STUB_MODE="$1" GH_TOKEN=secret CC_REVIEW_TIME_LIMIT="${2:-60}" PATH="${WORK}/bin:${PATH}" TMPDIR="$WORK" \
        bash "${HERE}/run-baseline.sh" --model claude-test-1 --budget 2 case-3 "${WORK}/$1" > "${WORK}/$1.log" 2>&1 || rc=$?
    echo "$rc"
}
field() { jq -r "$2" "${WORK}/$1/case-3.json"; }

check "good run" 0 "$(run good)"
check "tokens of all models are added" "11 22 303 44" "$(field good '.tokens | "\(.input) \(.output) \(.cache_read) \(.cache_creation)"')"
check "the path of the copy is replaced" "Finding in ./install.sh:1" "$(cat "${WORK}/good/case-3.md")"
check "the request is passed on" "Review the change on this branch against main." "$(sed -n 2p "$STUB_ARGS")"
check "no GitHub login in the run" 1 "$(grep -c 'no-gh token=none' "$STUB_ARGS")"
check "an existing result is not overwritten" 1 "$(run good)"
check "reading the original repository: invalid" "4 invalid" "$(run left) $(field left .status)"
check "gh in a longer command: invalid" "4 invalid" "$(run github) $(field github .status)"
check "a search for gh commands, own long output, own log beside the copy: valid" "0 valid" "$(run search) $(field search .status)"
case "$ROOT" in "$HOME"/*) check "original repository by ~: invalid" "4 invalid" "$(run tilde) $(field tilde .status)" ;; esac
check "a wide search that finds the original: invalid" "4 invalid" "$(run found) $(field found .status)"
check "another case: invalid" "4 invalid" "$(run other) $(field other .status)"
check "past sessions: invalid" "4 invalid" "$(run session) $(field session .status)"
check "a refused gh call is only listed" "0 valid 1" "$(run refused) $(field refused '"\(.status) \(.refused_calls | length)"')"
check "a refused lint command: invalid" "4 invalid" "$(run nolint) $(field nolint .status)"
check "a refused lint command that ran later: valid, one refused call" "0 valid 1" \
    "$(run retry) $(field retry '"\(.status) \(.refused_calls | length)"')"
check "private data is not saved" "5 no" "$(run private) $([ -e "${WORK}/private/case-3.json" ] && echo yes || echo no)"
check "an example address is shown with the command to save it" "5 1 1" \
    "$(run example) $(grep -c 'git@github.com' "${WORK}/example.log") $(grep -c '^install -m 644' "${WORK}/example.log")"
check "cost limit reached: no_result, cost kept" "3 no_result 0.5" "$(run budget) $(field budget '"\(.status) \(.cost_usd)"')"
check "crash in the middle of a line: no_result" "3 no_result" "$(run crash) $(field crash .status)"
check "time limit reached: no_result" "3 no_result" "$(run slow 2) $(field slow .status)"
# Ctrl-C must stop the client: signal the whole group, as a terminal does
STUB_MODE=slow PATH="${WORK}/bin:${PATH}" TMPDIR="$WORK" python3 -c '
import os, signal, subprocess, sys, time
p = subprocess.Popen(sys.argv[1:], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(4); os.killpg(p.pid, signal.SIGINT); start = time.time(); p.wait()
print("stopped" if time.time() - start < 5 else "went on")' \
    bash "${HERE}/run-baseline.sh" --model claude-test-1 --budget 2 case-3 "${WORK}/ctrlc" > "${WORK}/ctrlc.log" 2>&1
check "Ctrl-C stops the run" "stopped" "$(cat "${WORK}/ctrlc.log")"
rm "$STUB_ARGS"
STUB_MODE=good PATH="${WORK}/bin:${PATH}" bash "${HERE}/run-baseline.sh" --show --model claude-test-1 --budget 2 case-3 "${WORK}/show" >/dev/null
check "tokens of a cut-off run are unknown, not 0" "null" "$(field slow .tokens)"
check "--show starts nothing" "no" "$([ -e "$STUB_ARGS" ] && echo yes || echo no)"
check "an alias is refused as model" 1 "$(rc=0; bash "${HERE}/run-baseline.sh" --show --model sonnet --budget 2 case-3 "${WORK}/x" >/dev/null 2>&1 || rc=$?; echo "$rc")"
exit "$FAILED"
