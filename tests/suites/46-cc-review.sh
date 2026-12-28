#!/bin/bash
# Test suite 46 - skill cc-review and the setting CC_REVIEWER (#465)
# Calls no AI and no GitHub: claude, codex and gh are stand-ins that record every call.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"

suite_start "46 - Skill cc-review"

if ! command -v python3 &>/dev/null; then
    _skip "python3 not available"
    suite_end || true
    exit 0
fi

SKILL_DIR="${ROOT_DIR}/core/skills/cc-review"
REVIEW="${SKILL_DIR}/cc-review.sh"
T="$(cd "$(mktemp -d)" && pwd -P)"
trap 'wait; rm -rf "$T"' EXIT
export HOME="$T/home" STUB="$T/stub" TMPDIR="$T/tmp"
mkdir -p "$HOME" "$STUB" "$TMPDIR" "$T/bin"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE CLAUDE_PROJECT_DIR CLAUDE_PLUGIN_ROOT CC_INSTALL_DIR
unset CC_LOCAL_OVERRIDES CC_AGENTS CC_SKILLS CC_HOOKS CC_LANGUAGE CC_REVIEWER CC_MAIN_BRANCH CC_BRANCH_BASE

for name in codex gh; do
    printf '#!/bin/bash\necho "%s $*" >> "$STUB/other-calls"\n' "$name" > "$T/bin/$name"
done
cat > "$T/bin/claude" << 'EOF'
#!/usr/bin/env python3
import json, os, sys, time
stub, mode = os.environ["STUB"], open(os.environ["STUB"] + "/mode").read().strip()
prompt = sys.stdin.read()
count = len([f for f in os.listdir(stub) if f.startswith("call-")]) + 1
json.dump({"args": sys.argv[1:], "prompt": prompt}, open("%s/call-%d" % (stub, count), "w"))
arg = lambda name: sys.argv[sys.argv.index(name) + 1]
names = json.loads(arg("--json-schema"))["properties"]["answers"]["items"]["properties"]["question"]["enum"]
answers = [{"question": q, "result": "nothing_found", "reason": None, "refers": [], "findings": []} for q in names]
finding = {"id": "F1", "path": "src/price.sh", "line": 2, "quote": "echo two", "severity": "warning", "rule": None,
           "problem": "Prints twice", "fix": None, "evidence": []}
finding.update({"error": {"severity": "error"}, "unconfirmed": {"severity": "error", "line": 99, "quote": "not there"},
                "hostile": {"problem": "See @boss <img src=x> [a](http://evil.example) in %s/shop/src and /home/ann/x and %s/y"
                            % (os.path.dirname(stub), os.path.dirname(stub)), "fix": "Ask <!-- cc-review:v1 --> @team"}}.get(mode, {}))
if mode in ("remarks", "error", "unconfirmed", "hostile"):
    answers[0].update(result="findings", findings=[finding])
elif mode == "names":
    answers[0].update(result="findings", findings=[dict(finding, problem="See private/notes.sh and notes.sh too")])
elif mode == "open":
    answers[1].update(result="cannot_tell", reason="the caller is missing")
elif mode.startswith("parts"):
    joins = "did not fit into one message" in prompt
    if joins and mode == "parts-crash":
        sys.exit("cannot sign in")
    if not joins or mode == "parts-open":
        next(a for a in answers if a["question"] == "Q4").update(result="cannot_tell", reason="tests not shown")
    if joins and mode == "parts-error":
        answers[0].update(result="findings", findings=[dict(finding, severity="error", path="src/long3.sh", line=5, quote="long file")])
elif mode == "crash":
    sys.exit("cannot sign in")
elif mode == "slow":
    time.sleep(3)
    open(stub + "/still-alive", "w").close()
model = arg("--model")
out = {"type": "result", "subtype": "success", "is_error": False, "num_turns": 1, "total_cost_usd": 0.02,
       "modelUsage": {model: {"inputTokens": 10, "outputTokens": 20}}}
joins = "did not fit into one message" in prompt
needs = [{"path": p, "reason": "to compare"} for p in ("src/long3.sh", *(["private/notes.sh", "gone.sh"] if mode == "parts-gone" or mode == "parts-late" and joins else []))] if mode.startswith("parts") else []
out.update({"result": "All fine."} if mode == "text" else {"structured_output": {"answers": answers, "needs": needs}})
print(json.dumps(out))
EOF
chmod +x "$T/bin/"*

# ---- Installation, in the background because it is slow ----
write_conf() { # write_conf <project dir> <platform> <skills>
    cat > "$1/cognitive-core.conf" << EOF
CC_PROJECT_NAME="review-test"
CC_PROJECT_DESCRIPTION="cc-review test"
CC_ORG="test-org"
CC_PLATFORM="$2"
CC_LANGUAGE="python"
CC_LINT_EXTENSIONS=".py"
CC_LINT_COMMAND="ruff check \\\$1"
CC_TEST_COMMAND="pytest"
CC_TEST_PATTERN="tests/**/*.py"
CC_DATABASE="none"
CC_ARCHITECTURE="ddd"
CC_SRC_ROOT="src"
CC_TEST_ROOT="tests"
CC_AGENTS="coordinator"
CC_SKILLS="$3"
CC_HOOKS="setup-env validate-bash"
CC_MAIN_BRANCH="main"
CC_COMMIT_FORMAT="conventional"
CC_COMMIT_SCOPES="api core"
CC_ENABLE_CICD="false"
CC_MONITORING="false"
EOF
}
# A copy of the framework with compiled files, as a used checkout has them
FW="$T/framework"
mkdir -p "$FW"
(cd "$ROOT_DIR" && tar cf - --exclude=.git --exclude=docs --exclude=tests --exclude=node_modules .) | tar xf - -C "$FW"
mkdir -p "$FW/core/skills/cc-review/steps/__pycache__"
echo compiled > "$FW/core/skills/cc-review/steps/__pycache__/cc_base.cpython-39.pyc"
step() { # step <install.sh|update.sh> <project> [option]: the exit code goes to <project>.rc
    local rc=0
    PATH="$T/bin:$PATH" bash "$FW/$1" "$2" ${3:+"$3"} < /dev/null > "$2.log" 2>&1 || rc=$?
    echo "$1 $rc" >> "$2.rc"
}
files_of() { (cd "$1" 2>/dev/null && find . -type f | sort | tr '\n' ' ') || true; }
for platform in claude aider intellij vscode; do
    (
        dir="$T/on-$platform" inner=".cognitive-core"
        [ "$platform" != claude ] || inner=".claude"
        mkdir -p "$dir"
        git -C "$dir" init -q
        if [ "$platform" = vscode ] || [ "$platform" = claude ]; then  # selected later, delivered by the update
            write_conf "$dir" "$platform" "session-resume"
            step install.sh "$dir"
            files_of "$dir/$inner/skills/cc-review" > "$dir.unselected"
            chmod u+w "$dir/cognitive-core.conf"
            write_conf "$dir" "$platform" "session-resume cc-review"
            step update.sh "$dir"
        else
            write_conf "$dir" "$platform" "session-resume cc-review"
            step install.sh "$dir"
        fi
        cp -R "$dir/$inner/skills/cc-review" "$dir.delivered" 2>/dev/null || true
        chmod u+w "$dir/cognitive-core.conf"
        write_conf "$dir" "$platform" "session-resume"
        step update.sh "$dir" --prune
        files_of "$dir/$inner/skills/cc-review" > "$dir.pruned"
        cp "$dir/$inner/AGENTS_README.md" "$dir.readme" 2>/dev/null || true
    ) &
done

# ---- A project; its folder has a space in the name ----
P="$T/my shop"
save() { # save <repo> <message>
    git -C "$1" add -A
    git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "$2"
}
mkdir -p "$P/src"
git init -q "$P"
git -C "$P" symbolic-ref HEAD refs/heads/main
printf 'CC_LINT_COMMAND="bash lint.sh $1"\nCC_REVIEW_MODEL="claude-test-1"\nCC_DELEGATE_DENY="private/"\n' > "$P/cognitive-core.conf"
echo 'touch "$STUB/tools-ran"; env > "$STUB/tools-env"' > "$P/lint.sh"
echo 'ignored.txt' > "$P/.gitignore"
printf 'echo one\n' > "$P/src/price.sh"
save "$P" before
git -C "$P" checkout -q -b change
printf 'echo one\necho two\n' > "$P/src/price.sh"
save "$P" change
CHANGE="$(git -C "$P" rev-parse HEAD)"

# review <mode> [options]: runs in $P, sets RC, OUT, CALLS and OTHER (calls of codex and gh)
review() {
    rm -f "$STUB"/call-* "$STUB"/other-calls "$STUB"/tools-*
    echo "$1" > "$STUB/mode"
    shift
    RC=0
    OUT="$(cd "${FROM:-$P}" && PATH="$T/bin:$PATH" bash "${SCRIPT:-$REVIEW}" "$@" 2>&1)" || RC=$?
    CALLS="$(find "$STUB" -name 'call-*' | wc -l | tr -d ' ')"
    OTHER="$(cat "$STUB/other-calls" 2>/dev/null || true)"
}
offered() { if grep -q review-record <<< "$OUT"; then echo yes; else echo no; fi; }  # the command to record
state() { (cd "$P" && git rev-parse HEAD && git status --porcelain && find . -path ./.git -prune -o -type f -exec cksum {} + | sort); }
comment() { cat "$(printf '%s\n' "$OUT" | sed -n 's/.*[ :]\(\/.*comment\.md\).*/\1/p' | head -1)"; }

# ---- A review ----
BEFORE="$(state)"
review ok
assert_eq "review: complete with one call" "0|1|" "${RC}|${CALLS}|${OTHER}"
assert_contains "review: says what is compared" "$OUT" "Reviewing ${CHANGE:0:12}: 1 changed file(s) since main ("
assert_contains "review: says where the settings come from" "$OUT" "cognitive-core.conf as in main; model claude-test-1, at most 2 USD"
assert_contains "review: the change is in the prompt" "$(cat "$STUB/call-1")" "echo two"
assert_eq "review: nothing changed in the project" "$BEFORE" "$(state)"
assert_eq "review: the working files are gone" "" "$(find "$TMPDIR" -maxdepth 1 -name 'cc-review.*')"
assert_contains "tools: off by default, and said" "$OUT" "Lint and tests: not run"
assert_contains "tools: said in the report" "$OUT" "lint and tests: switched off for this run"
assert_contains "tools: said in the text for the PR" "$(comment)" "Lint and tests did not run"
assert_eq "tools: not run" "no" "$([ -e "$STUB/tools-ran" ] && echo yes || echo no)"

# ---- The table of results ----
PASS_LINE="review-record PR_NUMBER --sha ${CHANGE} --result PASS --body-file"
assert_contains "result ok: command for PASS with the reviewed commit" "$OUT" "$PASS_LINE"
review remarks
assert_contains "result remarks: PASS" "${RC}|${OUT}" "$PASS_LINE"
review error
assert_contains "result error: FAIL" "${RC}|${OUT}" "review-record PR_NUMBER --sha ${CHANGE} --result FAIL --body-file"
no_command() { # label reason
    assert_eq "$1: no command, nothing recorded" "0||no" "${RC}|${OTHER}|$(offered)"
    assert_contains "$1: says why" "$OUT" "$2"
}
review unconfirmed
no_command "result unconfirmed error" "1 error(s) that a script could not confirm"
review open
no_command "result open question" "question Q1 has no answer"
for mode in text crash; do
    review "$mode"
    assert_contains "result ${mode}: no result, exit 1" "${RC}|${OUT}" "NO RESULT: nothing to record"
    assert_eq "result ${mode}: no other reviewer, no command" "1||no" \
        "${RC}|${OTHER}|$(offered)"
done

# ---- The text for the PR ----
review hostile
TEXT="$(comment)"
assert_contains "text: has the finding" "$TEXT" "src/price.sh:2"
for bad in "@boss" "@team" "<img" "<!--" "](http" "http://" "$T" "/home/ann"; do
    assert_not_contains "text: without ${bad}" "$TEXT" "$bad"
done

# ---- Settings of the change do not count ----
conf_of() { printf '%s\n' "$2" > "$1/cognitive-core.conf"; }
git -C "$P" checkout -q -b sly
conf_of "$P" 'CC_REVIEW_MODEL="claude-sly-9"
CC_REVIEW_RUN_TOOLS="true"
CC_REVIEW_BUDGET="19"
CC_DELEGATE_DENY="src/"
CC_LINT_COMMAND="bash lint.sh $1"'
save "$P" sly
review ok
assert_contains "own settings: those of main count" "$OUT" "model claude-test-1, at most 2 USD"
assert_eq "own settings: no tools were run" "no" "$([ -e "$STUB/tools-ran" ] && echo yes || echo no)"
assert_contains "own settings: the change is still shown" "$(cat "$STUB/call-1")" "echo two"
no_command "own settings" "the review depends on this file, and it is changed: cognitive-core.conf"
conf_of "$P" 'CC_MAIN_BRANCH="change"'
save "$P" "other main"
review ok
assert_contains "own settings: another main branch is refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: this branch changes the name of the main branch to 'change'"
git -C "$P" checkout -q change
mkdir -p "$P/.claude/skills/cc-review"
echo x > "$P/.claude/skills/cc-review/own.txt"
review ok
no_command "changed reviewer, not committed" "the review depends on this file, and it is changed: .claude/skills/cc-review/own.txt"
rm -r "$P/.claude"

# ---- A file that is not shown ----
git -C "$P" checkout -q -b hidden
mkdir "$P/private"; echo "customer list" > "$P/private/notes.sh"
save "$P" hidden
review ok
no_command "withheld file" "not shown to the AI: private/notes.sh"
assert_contains "withheld file: only its number is in the text for the PR" "$(comment)" "1 changed file(s) were not shown"
assert_not_contains "withheld file: not its name" "$(comment)" "notes.sh"
review names
assert_contains "withheld file: also not when a finding names it" "$(comment)" "See [a file that was not shown] and [a file that was not shown] too"
review error
assert_contains "withheld file: a confirmed error is still FAIL" "$OUT" "--result FAIL"
git -C "$P" checkout -q change

# ---- What the AI could not judge completely ----
git -C "$P" checkout -q -b long
python3 -c 'print("echo one; " + "x" * 2100 + "; rm important")' > "$P/src/price.sh"
save "$P" long
review ok
no_command "long line" "src/price.sh:1: only the first 2000 characters were shown"
git -C "$P" checkout -q change
git -C "$P" checkout -q -b rules
printf '# Rules\n- Never use eval\n' > "$P/CLAUDE.md"
save "$P" rules
review ok
no_command "changed rules" "the change edits rules it is judged by: CLAUDE.md"
git -C "$P" checkout -q change

# ---- What is not committed ----
echo "SECRET_DRAFT" > "$P/draft.sh"; echo "echo LATER" >> "$P/src/price.sh"
review ok
assert_contains "not committed: named" "$OUT" "NOT reviewed, because not committed: src/price.sh, draft.sh"
assert_not_contains "not committed: not sent" "$(cat "$STUB/call-1")" "LATER"
rm "$P/draft.sh"; git -C "$P" checkout -q -- src/price.sh

# ---- Which branch ----
git -C "$P" update-ref refs/remotes/origin/main change
review ok
assert_contains "base: origin counts before the local branch, nothing to review" "${RC}|${CALLS}|${OUT}" "2|0|"
assert_contains "base: empty change is said" "$OUT" "nothing to review"
assert_eq "base: empty change, no command" "no" "$(offered)"
OLD="$(git -C "$P" rev-parse main)"
review ok --base "$OLD"
assert_contains "base: named by hand" "${RC}|${OUT}" "0|Reviewing ${CHANGE:0:12}: 1 changed file(s) since ${OLD}"
git -C "$P" update-ref -d refs/remotes/origin/main
git -C "$P" checkout -q --detach change
review ok
assert_eq "base: works without a branch" "0|1" "${RC}|${CALLS}"
git -C "$P" checkout -q change
review ok --base nowhere
assert_contains "base: a missing branch is refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: there is no branch 'nowhere'"
git -C "$P" checkout -q --orphan alone
save "$P" alone
review ok
assert_contains "base: no common commit is refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: refs/heads/main and HEAD have no common commit"
git -C "$P" checkout -q change
git -C "$P" worktree add -q --detach "$T/second" change
FROM="$T/second/src" review ok
assert_eq "place: works in a subfolder of a second checkout" "0|1" "${RC}|${CALLS}"
FROM="$T" review ok
assert_contains "place: outside a project" "${RC}|${CALLS}" "2|0"

# ---- Refused before any call ----
main_conf() { # settings as they are on main
    git -C "$P" checkout -q main
    conf_of "$P" "$1"
    save "$P" conf
    git -C "$P" checkout -q change
}
review ok --show
assert_eq "show: no call" "0|0" "${RC}|${CALLS}"
review ok --show --keep "$T/kept"
assert_contains "show: --keep keeps the package" "$(cat "$T/kept/package-P1.json")" "echo two"
review ok --keep "$P/src/kept"
assert_contains "keep: not inside the project" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: --keep needs a folder outside the project"
for budget in 0 21 nan inf 1e1 "-1"; do
    review ok "--budget=$budget"
    assert_contains "budget ${budget}: refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: CC_REVIEW_BUDGET: '${budget}' is not a number above 0 and at most 20"
done
main_conf 'CC_REVIEW_MODEL="sonnet"'
review ok
assert_contains "model: a short name is refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: CC_REVIEW_MODEL: 'sonnet' is not a full model id"
main_conf 'CC_REVIEW_RUN_TOOLS="yes"'
review ok
assert_contains "tools: another word is refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: CC_REVIEW_RUN_TOOLS: 'yes' is not supported"
main_conf 'CC_REVIEW_CLIENTS="codex"'
review ok
assert_contains "client: claude not allowed, codex not used" "${RC}|${CALLS}|${OTHER}|${OUT}" "2|0||cc-review: client 'claude' is not allowed"
mkdir "$T/few"
for tool in bash dirname git python3; do ln -s "$(command -v "$tool")" "$T/few/$tool"; done
main_conf "$(printf 'CC_REVIEW_RUN_TOOLS="true"\r\nCC_LINT_COMMAND="bash lint.sh $1"\r')"
RC=0
OUT="$(cd "$P" && PATH="$T/few" bash "$REVIEW" 2>&1)" || RC=$?
assert_eq "client: missing claude is refused" "2|cc-review: client 'claude' is not installed" "${RC}|${OUT}"

# ---- Lint and tests when they are switched on ----
export DATABASE_URL=postgres://x PGHOST=db REDIS_URL=redis://x MY_TOKEN=x PLAIN_WORD=x
review ok
assert_contains "tools: run when main says so, also with Windows line ends" "${RC}|${OUT}" "Lint and tests: run in copies"
assert_eq "tools: ran, without addresses of services" "PLAIN_WORD " \
    "$(sed -nE 's/^(DATABASE_URL|PGHOST|REDIS_URL|MY_TOKEN|PLAIN_WORD)=.*/\1/p' "$STUB/tools-env" 2>/dev/null | tr '\n' ' ')"
unset DATABASE_URL PGHOST REDIS_URL MY_TOKEN PLAIN_WORD
assert_not_contains "tools: nothing said about a missing run" "$(comment)" "did not run"

git -C "$P" checkout -q -b slow
mkdir -p "$P/tests/suites"
echo 'touch "$STUB/slow-began"; sleep 4; touch "$STUB/slow-ended"' | tee "$P/slow.sh" > "$P/tests/suites/price.sh"
echo 'for t in "$(dirname "$0")/suites/"*.sh; do bash "$t"; done' > "$P/tests/run.sh"
save "$P" slow
git -C "$P" checkout -q change
for tool in 'CC_LINT_COMMAND="bash slow.sh $1"' 'CC_TEST_COMMAND="bash tests/run.sh"'; do
    main_conf "$(printf 'CC_REVIEW_RUN_TOOLS="true"\n%s' "$tool")"
    git -C "$P" checkout -q slow
    rm -f "$STUB"/slow-*
    (cd "$P" && PATH="$T/bin:$PATH" exec bash "$REVIEW" > "$T/slow-tool.log" 2>&1) & SLOW=$!
    for _ in $(seq 1 300); do [ ! -e "$STUB/slow-began" ] || break; sleep 0.1; done
    kill -TERM "$SLOW"
    RC=0
    wait "$SLOW" || RC=$?
    sleep 4
    assert_eq "tools: end with the review: ${tool%%=*}" "143|slow-began" "${RC}|$(cd "$STUB" && echo slow-*)"
    git -C "$P" checkout -q change
done

# ---- The limit counts when a call ends without a number; an ended review ends its client ----
main_conf 'CC_REVIEW_MODEL="claude-test-1"'
git -C "$P" checkout -q -b large
for i in 1 2 3 4; do
    python3 -c 'import sys; print("\n".join("echo line %s %d of a long file" % (sys.argv[1], n) for n in range(900)))' "$i" > "$P/src/long$i.sh"
done
save "$P" large
review ok
assert_eq "large: two packages and one call that compares them" "0|3" "${RC}|${CALLS}"
assert_contains "large: said before the calls" "$OUT" "P3: compares the packages, made from their answers"
assert_contains "large: nothing found is a PASS" "$OUT" "Result for the merge: PASS"
review parts
LAST="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["prompt"])' "$STUB/call-3")"
assert_contains "parts: an open question that the last call answers is settled" "${CALLS}|${OUT}" "Result for the merge: PASS"
assert_not_contains "parts: and is not reported" "$OUT" "tests not shown"
assert_contains "parts: the last call gets the open questions" "$LAST" "- P1, Q4: tests not shown"
assert_contains "parts: and the file that was asked for" "$LAST" "+900| echo line 3 899 of a long file"
assert_not_contains "parts: and no other file" "$LAST" "echo line 1 5 of"
assert_eq "parts: is asked only what needs all parts" "Q4 Q8" "$(grep -oE '^Q[0-9]' <<< "$LAST" | tr '\n' ' ' | sed 's/ $//')"
assert_not_contains "parts: the shown one is not named" "$OUT" "the AI would need src/long3.sh"
review parts-open
no_command "parts, still open" "question Q4 has no answer"
assert_eq "parts, still open: said once" "1" "$(grep -c '^- question Q4 has no answer' <<< "$OUT")"
review parts-crash
no_command "parts, last call failed" "the packages were not compared with each other"
assert_eq "parts, last call failed: the review still counts" "0|3" "${RC}|${CALLS}"
review parts-error
assert_contains "parts, error in the last call: FAIL" "$OUT" "--result FAIL"
review parts --budget 0.04
no_command "parts, budget used up before the last call" "the packages were not compared with each other: no answer: the budget is used up"
mkdir -p "$P/private"; echo "customer list" > "$P/private/notes.sh"
save "$P" hidden-in-large
main_conf "$(printf 'CC_REVIEW_MODEL="claude-test-1"\nCC_DELEGATE_DENY="private/"')"
git -C "$P" checkout -q large
review parts-gone
no_command "parts, a changed file that is withheld" "question Q4 has no answer"
assert_contains "parts, a file that was never shown: named" "$OUT" "the AI would need gone.sh"
assert_contains "parts, a file that was never shown: the last call knows it" "$(cat "$STUB/call-3")" "Asked for, but not shown: private/notes.sh, gone.sh"
review parts-late
no_command "parts, only the last call asks for a withheld file" "question Q4 has no answer"
review parts-gone
assert_not_contains "parts, a file that was never shown: the shown one is not" "$OUT" "the AI would need src/long3.sh"
assert_contains "parts: withheld is said" "$OUT" "not shown to the AI: private/notes.sh"
assert_not_contains "parts: a withheld file is not sent, also when the AI asks for it" "$(cat "$STUB"/call-*)" "customer list"
git -C "$P" reset -q --hard HEAD~1

# ---- Size of a package ----
review ok --package-kb 150
assert_eq "size: option, one package" "1" "$CALLS"
main_conf "$(printf 'CC_REVIEW_MODEL="claude-test-1"\nCC_REVIEW_PACKAGE_KB="150"')"
git -C "$P" checkout -q large
review ok
assert_contains "size: setting of the main branch" "${CALLS}|${OUT}" "packages up to 150 KB"
review ok --package-kb 80
assert_eq "size: the option counts before the setting" "3" "$CALLS"
for size in 39 151 80.5 x 0; do
    review ok "--package-kb=$size"
    assert_contains "size ${size}: refused" "${RC}|${CALLS}|${OUT}" "2|0|cc-review: CC_REVIEW_PACKAGE_KB: '${size}' is not a whole number from 40 to 150"
done
cat "$P/src/"long[12].sh > "$P/src/both.sh"
save "$P" both
review ok --show --package-kb 40
assert_contains "size: a file that is too large is named" "$OUT" "they are too large for a package: src/both.sh"
needed="$(sed -nE 's/.* ([0-9]+) KB are enough.*/\1/p' <<< "$OUT")"
review ok --show --package-kb "${needed:-40}"
assert_not_contains "size: the value of the advice is enough (${needed})" "$OUT" "WARNING"
cat "$P/src/"long*.sh "$P/src/"long*.sh > "$P/src/both.sh"
save "$P" both
review ok --show
assert_contains "size: no setting helps" "$OUT" "a person has to read them"
git -C "$P" reset -q --hard HEAD~2
main_conf 'CC_REVIEW_MODEL="claude-test-1"'
git -C "$P" checkout -q large
review crash
assert_eq "limit: a call without a number uses it up" "1|1" "${RC}|${CALLS}"
git -C "$P" checkout -q change
rm -f "$STUB"/call-*
echo slow > "$STUB/mode"
(cd "$P" && PATH="$T/bin:$PATH" exec bash "$REVIEW" > "$T/slow.log" 2>&1) & SLOW=$!
for _ in $(seq 1 300); do [ ! -e "$STUB/call-1" ] || break; sleep 0.1; done
kill -TERM "$SLOW"
RC=0
wait "$SLOW" || RC=$?
sleep 3
assert_eq "ended: the client ends too and the working files are gone" "143|no|" \
    "${RC}|$([ -e "$STUB/still-alive" ] && echo yes || echo no)|$(find "$TMPDIR" -maxdepth 1 \( -name 'cc-review.*' -o -name 'cc-judge.*' \))"

# ---- The workflow reads the setting ----
BOARD="${ROOT_DIR}/core/skills/project-board/SKILL.md"
awk '/^# Final reviewer: load the settings/ {on=1} on && /^```/ {exit} on' "$BOARD" > "$T/propose.sh"
mkdir -p "$T/propose"
propose() { # propose <value in the conf>: a wrong value in the environment must not count
    printf 'CC_PROJECT_NAME="x"\n%s\n' "${1:+CC_REVIEWER=\"$1\"}" > "$T/propose/cognitive-core.conf"
    (cd "$T/propose" && CC_REVIEWER=from-environment bash "$T/propose.sh" 2>&1) || echo "exit $?"
}
assert_eq "propose: default is the old reviewer" "@code-standards-reviewer: final review before the merge" "$(propose "")"
assert_eq "propose: old reviewer by name" "@code-standards-reviewer: final review before the merge" "$(propose code-standards-reviewer)"
assert_contains "propose: missing skill is said" "$(propose cc-reviewer)" "add cc-review to CC_SKILLS and run update.sh"
mkdir -p "$T/propose/.claude/skills/cc-review"
: > "$T/propose/.claude/skills/cc-review/SKILL.md"
assert_eq "propose: cc-reviewer" "/cc-review: final review before the merge" "$(propose cc-reviewer)"
assert_contains "propose: unknown value is refused" "$(propose both)" "(allowed: code-standards-reviewer, cc-reviewer)
exit 1"
rm "$T/propose/cognitive-core.conf"
assert_eq "propose: without a settings file the default counts, and that is said" \
    "NOTE: no cognitive-core.conf in this folder, the default reviewer counts
@code-standards-reviewer: final review before the merge" "$(cd "$T/propose" && bash "$T/propose.sh" 2>&1)"
for file in core/skills/project-board/SKILL.md core/agents/project-coordinator.md install.sh core/templates/CLAUDE.md.tmpl \
    core/templates/AGENTS_README.md.tmpl docs/CODE_CHECKLIST.md; do
    assert_contains "${file}: reads CC_REVIEWER" "$(cat "${ROOT_DIR}/${file}")" "CC_REVIEWER"
    assert_eq "${file}: no fixed final reviewer" "" "$(grep -nE 'code-standards-reviewer.*(MANDATORY|final review before merge)|MANDATORY.*via code-standards' "${ROOT_DIR}/${file}" || true)"
done

# Without _session-hygiene.sh: it looks at every process of the machine
mkdir -p "$T/hooks"
cp "${ROOT_DIR}/core/hooks/_lib.sh" "${ROOT_DIR}/core/hooks/setup-env.sh" "${ROOT_DIR}/core/hooks/compact-reminder.sh" "$T/hooks/"
hook() { # hook <name> <value of CC_REVIEWER>
    mkdir -p "$T/session/.claude"
    git -C "$T/session" init -q
    printf 'CC_PROJECT_NAME="x"\n%s\n' "${2:+CC_REVIEWER=\"$2\"}" > "$T/session/cognitive-core.conf"
    CLAUDE_PROJECT_DIR="$T/session" bash "$T/hooks/$1.sh" < /dev/null 2>/dev/null
}
for value in "" code-standards-reviewer; do
    assert_not_contains "session start '${value}': says nothing" "$(hook setup-env "$value")" "FINAL REVIEW"
    assert_not_contains "after a compaction '${value}': says nothing" "$(hook compact-reminder "$value")" "/cc-review"
done
TEXT="$(hook setup-env cc-reviewer)"
assert_contains "session start: names the reviewer" "$TEXT" "FINAL REVIEW before a merge: /cc-review"
assert_contains "session start: the skill is missing" "$TEXT" "NOT installed"
assert_contains "session start: unknown value" "$(hook setup-env both)" "is not supported (allowed: code-standards-reviewer, cc-reviewer)"
assert_contains "after a compaction: names the reviewer" "$(hook compact-reminder cc-reviewer)" "final review before a merge -> /cc-review"

# ---- Installation ----
wait
WANTED="$(cd "$SKILL_DIR" && find . -type f -not -path '*/__pycache__/*' | sort | tr '\n' ' ')"
for platform in claude aider intellij vscode; do
    dir="$T/on-$platform"
    assert_eq "[${platform}] install and update exit 0" "" "$(grep -v ' 0$' "$dir.rc" || true)"
    [ ! -f "$dir.unselected" ] || assert_eq "[${platform}] not installed when not selected" "" "$(cat "$dir.unselected")"
    assert_eq "[${platform}] all files, no compiled ones" "$WANTED" "$(files_of "$dir.delivered")"
    SCRIPT="$dir.delivered/cc-review.sh" review ok
    assert_eq "[${platform}] the installed script works" "0|1" "${RC}|${CALLS}"
    assert_eq "[${platform}] --prune removes it" "" "$(cat "$dir.pruned")"
done
assert_contains "[claude] AGENTS_README reads the setting" "$(cat "$T/on-claude.readme")" "reviewer from CC_REVIEWER"
assert_eq "installation: no AI client was called" "" "$(grep -h codex "$STUB/other-calls" 2>/dev/null || true)"

suite_end
