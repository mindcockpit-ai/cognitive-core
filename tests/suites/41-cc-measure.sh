#!/bin/bash
# Test suite 41 - step MEASURE of the cc- agents (#460)
#   - runs lint and only the tests that belong to the change, in throwaway copies
#   - a check that did not run, or only a weaker one, never looks clean
#   - a failed test is compared with main: new, old or unsteady
# The projects are invented. No AI is called.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "41 - Measure Step of cc- Agents"

STEPS="${ROOT_DIR}/core/skills/cc-review/steps/cc_steps.py"
T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T" LOGS="$T/logs"
mkdir -p "$LOGS" "$T/bin"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# A PATH without any linter, whatever this computer has installed
for tool in bash sh git python3 cat grep head sed seq sleep touch mkdir rm env dirname; do
    ln -s "$(command -v "$tool")" "$T/bin/$tool"
done

new_repo() { git init -q "$1"; git -C "$1" symbolic-ref HEAD refs/heads/main; mkdir -p "$1/src" "$1/tests/suites" "$1/tests/lib"; }
save() {
    git -C "$1" add -A -f
    git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "$2"
}
# The settings of a review come from the main branch: main_conf <repo> <text>, no text = no conf
main_conf() {
    git -C "$1" worktree add -q --force "$T/main-folder" main
    if [ -n "$2" ]; then printf '%s\n' "$2" > "$T/main-folder/cognitive-core.conf"; else rm "$T/main-folder/cognitive-core.conf"; fi
    save "$T/main-folder" "conf"
    git -C "$1" worktree remove --force "$T/main-folder"
}
profile() {
    python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["limits"].update(json.loads(sys.argv[2])); json.dump(d, open(sys.argv[3], "w"))' \
        "${ROOT_DIR}/core/skills/cc-review/steps/profiles/cc-reviewer.json" "$1" "$T/profile.json"
}
# collect <repo> <run folder> [PATH]: sets RC
collect() {
    RC=0
    PATH="${3:-$PATH}" python3 -I "$STEPS" collect --repo "$1" --profile "$T/profile.json" --out "$2" > /dev/null 2>&1 || RC=$?
}
q() {
    python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); r={x["tool"].split(" (")[0].split("/")[-1]: x for x in d["results"]}; print(eval(sys.argv[2]))' \
        "$1/measure.json" "$2" 2>&1
}

# ---- A project with a test runner in bash ----
P="$T/shop"
new_repo "$P"
cat > "$P/cognitive-core.conf" << 'EOF'
CC_LINT_EXTENSIONS=".sh .py"
CC_LINT_COMMAND="bash tools/lint.sh \$1"
CC_TEST_COMMAND="bash tests/run-all.sh"
EOF
mkdir -p "$P/tools"
printf '#!/bin/bash\nif command -v shellcheck >/dev/null; then shellcheck "$1"; fi\ngrep -n "BAD" "$1" || true\n' > "$P/tools/lint.sh"
printf '#!/bin/bash\nsource tests/lib/helper.sh\nfor t in "$(dirname "$0")/suites/"*.sh; do bash "$t"; done\n' > "$P/tests/run-all.sh"
echo 'touch "$LOGS/helper-ran"' > "$P/tests/lib/helper.sh"
echo 'touch "$LOGS/danger-ran"  # src/price.sh' > "$P/tests/danger.sh"
printf 'echo 1 # BAD old\n' > "$P/src/price.sh"
printf 'echo mail\n' > "$P/src/mail.sh"
s() { printf '%s\n' "$2" > "$P/tests/suites/$1.sh"; }
s 01-price 'echo "PASS price"; [ "$(bash src/price.sh | head -1)" = 1 ] && echo "Results: 1 passed, 0 failed" || { echo "FAIL price is wrong"; echo "Results: 0 passed, 1 failed"; exit 1; }'
s 02-old 'cat src/price.sh > /dev/null; echo "FAIL always at line $RANDOM"; exit 1'
s 03-worse 'echo "FAIL always"; grep -q NEWLINE src/price.sh && echo "FAIL because of the change"; exit 1'
s 04-unsteady '# src/price.sh
grep -q NEWLINE src/price.sh || exit 0
[ -e "$LOGS/second" ] && exit 0; touch "$LOGS/second"; echo "FAIL sometimes"; exit 1'
s 05-slow '# src/price.sh
( sleep 7; touch "$LOGS/survivor" ) & sleep 7'
s 06-tidy '# src/price.sh
echo changed > src/price.sh; echo x > new-file; echo "$TMPDIR" > "$LOGS/tmpdir"; echo "${MY_API_TOKEN:-none}" > "$LOGS/token"; echo "0 failed"'
s 07-unrelated 'touch "$LOGS/unrelated-ran"'
save "$P" before
git -C "$P" checkout -q -b change
printf 'echo 2 # BAD new NEWLINE\n# BAD second\n' > "$P/src/price.sh"
echo '{}' > "$P/src/data.json"
s 08-new 'echo "password=\"Tr0ub4dor""-9871\""; echo "error: $PWD/src"; exit 3'
save "$P" change

profile '{"test_seconds": 4}'
R="$T/run"
MY_API_TOKEN=abc collect "$P" "$R" "$T/bin"
assert_eq "collect: exit 0" "0" "$RC"
assert_eq "measure: what did not run makes the step PARTIAL" "PARTIAL" "$(q "$R" "d['status']")"

# Lint
assert_eq "lint: a missing linter never looks clean" "PARTIAL" "$(q "$R" "r['lint']['status']")"
assert_contains "lint: and is named" "$(q "$R" "r['lint']['reason']")" "shellcheck not installed, only a weaker check ran"
assert_contains "lint: only new lines are shown" "$(q "$R" "r['lint']['output']")" "BAD second"
assert_contains "lint: a changed file type without lint is said" "$(q "$R" "r['lint']['reason']")" "src/data.json"

# Tests: which
assert_eq "tests: only those that belong to the change" \
    "['01-price.sh', '02-old.sh', '03-worse.sh', '04-unsteady.sh', '05-slow.sh', '06-tidy.sh', '08-new.sh']" \
    "$(q "$R" "sorted(k for k in r if k[0] == '0')")"
assert_eq "tests: a script that the project's test command does not run is never run" "" \
    "$(find "$LOGS" -name '*danger*' -o -name '*helper*' -o -name '*unrelated*')"
assert_contains "tests: the others are counted as not run" "$(q "$R" "r['other tests']['reason']")" "1 without a visible link"

# Tests: results
assert_eq "tests: new failure" "1 NEW failure: passes on main" "$(q "$R" "str(r['01-price.sh']['exit']) + ' ' + r['01-price.sh']['reason']")"
assert_eq "tests: only the failing lines are shown" "FAIL price is wrong|Results: 0 passed, 1 failed" \
    "$(q "$R" "r['01-price.sh']['output'].replace(chr(10), '|')")"
assert_eq "tests: old failure" "fails on main too, with the same lines" "$(q "$R" "r['02-old.sh']['reason']")"
assert_eq "tests: old failure with something new" "fails on main too, but these lines are new: FAIL because of the change" \
    "$(q "$R" "r['03-worse.sh']['reason'] + ': ' + r['03-worse.sh']['output']")"
assert_eq "tests: failure that comes and goes" "UNSTEADY: failed once, passed when repeated" "$(q "$R" "r['04-unsteady.sh']['reason']")"
assert_eq "tests: time limit is NOT_RUN" "NOT_RUN None stopped after 4 seconds" \
    "$(q "$R" "'%s %s %s' % (r['05-slow.sh']['status'], r['05-slow.sh']['exit'], r['05-slow.sh']['reason'])")"
assert_eq "tests: one without a result leaves the decision open" "['test tests/suites/05-slow.sh: stopped after 4 seconds']" \
    "$(python3 -I -B -c 'import json,sys; sys.path.insert(0, sys.argv[1]); from cc_verify import undecided_tests; print(undecided_tests(json.load(open(sys.argv[2]))))' \
        "${STEPS%/*}" "$R/measure.json")"
assert_eq "tests: new test that fails" "3 new test, not on main" "$(q "$R" "str(r['08-new.sh']['exit']) + ' ' + r['08-new.sh']['reason']")"
assert_not_contains "tests: a password in the output is hidden" "$(cat "$R/measure.json")" "Tr0ub4dor"
assert_not_contains "tests: the path of the copy is not shown" "$(cat "$R/measure.json")" "cc-measure."
assert_contains "package: shows the result" "$(cat "$R/package-P1.json")" "NEW failure: passes on main"

# Throwaway copies
assert_eq "copies: the project is untouched" "" "$(git -C "$P" status --porcelain; git -C "$P" remote)"
assert_eq "copies: private variables are not passed on" "none" "$(cat "$LOGS/token")"
assert_eq "copies: own temporary folder, removed afterwards" "gone" "$([ -e "$(cat "$LOGS/tmpdir")" ] && echo there || echo gone)"

# Limits
s 09-more '# src/price.sh'
printf '\n' >> "$P/tests/suites/03-worse.sh"
save "$P" more
profile '{"measure_seconds": 0}'
collect "$P" "$T/run-late"
assert_eq "limit: without time nothing runs" "NOT_RUN []" "$(q "$T/run-late" "r['other tests']['status'] + ' ' + str([k for k in r if k[0] == '0'])")"
LATE="$(q "$T/run-late" "r['other tests']['reason']")"
assert_eq "limit: every linked test is named, the changed ones first" "8 True" \
    "$(python3 -I -c 'import re,sys; n=re.findall(r"suites/(\d\d)", sys.argv[1]); print(len(n), set(n[:3]) == {"03", "08", "09"})' "$LATE")"
assert_contains "limit: the others are counted" "$LATE" "1 without a visible link to the change"

# ---- Many failing tests must not push code out of the package ----
M="$T/loud"
new_repo "$M"
echo 'CC_TEST_COMMAND="bash tests/run-all.sh"' > "$M/cognitive-core.conf"
cp "$P/tests/run-all.sh" "$M/tests/run-all.sh"
for i in $(seq 10 39); do
    # shellcheck disable=SC2016  # the text goes into the test as it is
    printf '# src/price.sh\ngrep -q ok src/price.sh && exit 0\nfor i in $(seq 1 80); do echo "FAIL case $i of a long list in this suite"; done; exit 1\n' > "$M/tests/suites/$i-loud.sh"
done
echo '# src/price.sh' > "$M/tests/suites/40-calm.sh"
{ echo '# ok'; for i in $(seq 1 100); do echo "echo line $i"; done; } > "$M/src/price.sh"
save "$M" before
git -C "$M" checkout -q -b change
{ echo '# no'; for i in $(seq 1 100); do echo "echo changed $i"; done; } > "$M/src/price.sh"
save "$M" change
profile '{"tests_parallel": 8}'
collect "$M" "$T/run-loud"
assert_eq "many tests: more than 6 run" "30" "$(q "$T/run-loud" "sum(x.get('reason', '').startswith('NEW failure') for x in d['results'])")"
python3 -I -c 'import json,re,sys
d = json.load(open(sys.argv[1])); t = d["text"]; tools = t.split("# Tool results\n")[1].split("\n# The change")[0]
print(all(f"changed {i}\n" in t for i in range(1, 101)), d["status"], len(tools.encode()) < 9500, len(re.findall(r"loud.sh: exit 1 \(NEW failure", tools)),
      "more lines of output left out for size" in tools, "Passed (exit 0): " in tools and "40-calm.sh" in tools)' "$T/run-loud/package-P1.json" > "$T/loud.txt" 2>&1
assert_eq "many tests: all code, every failure, bounded output" "True OK True 30 True True" "$(cat "$T/loud.txt")"
assert_eq "background processes of a test do not survive" "no" "$([ -e "$LOGS/survivor" ] && echo yes || echo no)"

# ---- How a single test is started ----
python3 -I -B - "${ROOT_DIR}/core/skills/cc-review/steps" > "$T/plans" << 'EOF'
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from cc_measure import plan
tree = dict.fromkeys(["tests/test_a.py", "tests/helper.py", "src/a.test.ts", "t/a.t", "run.sh", "x/all.sh"])
texts = {"run.sh": "#!/bin/bash\nmake test\n"}
for command in ("pytest -x --tb=short", "python3 -m pytest", "npx vitest run", "prove -l t/", "go test ./...",
                "bash run.sh"):
    print(command, "->", *plan(command, tree, texts))
EOF
assert_eq "plan: pytest, vitest and prove run single files, the rest runs completely" \
"pytest -x --tb=short -> ['pytest'] ['tests/test_a.py']
python3 -m pytest -> ['python3', '-m', 'pytest'] ['tests/test_a.py']
npx vitest run -> ['npx', 'vitest', 'run'] ['src/a.test.ts']
prove -l t/ -> ['prove', '-l'] ['t/a.t']
go test ./... -> ['bash', '-e', '-o', 'pipefail', '-c', 'go test ./...'] []
bash run.sh -> ['bash', '-e', '-o', 'pipefail', '-c', 'bash run.sh'] []" "$(cat "$T/plans")"

# ---- Nothing configured, or nothing that can be read ----
git -C "$P" checkout -q change
main_conf "$P" ""
profile '{}'
collect "$P" "$T/run-none"
assert_eq "no commands: NOT_RUN with a reason" "[('NOT_RUN', 'no lint command is configured'), ('NOT_RUN', 'no test command is configured')]" \
    "$(q "$T/run-none" "[(x['status'], x['reason'].split('. ')[0]) for x in d['results']]")"
assert_contains "no commands: the files are named" "$(q "$T/run-none" "d['results'][0]['reason']")" "src/price.sh"
main_conf "$P" "CC_LINT_COMMAND=\"\$(touch $T/conf-was-run) lint\"
CC_TEST_COMMAND=\"no-such-program\""
collect "$P" "$T/run-strange"
assert_contains "strange lint command: NOT_RUN" "$(q "$T/run-strange" "d['results'][0]['status'] + d['results'][0]['reason']")" "NOT_RUNCC_LINT_COMMAND in cognitive-core.conf cannot be read safely"
assert_eq "strange lint command: never run" "no" "$([ -e "$T/conf-was-run" ] && echo yes || echo no)"
assert_eq "missing test program: NOT_RUN" "('NOT_RUN', 'no-such-program is not installed')" "$(q "$T/run-strange" "(d['results'][1]['status'], d['results'][1]['reason'])")"

suite_end
