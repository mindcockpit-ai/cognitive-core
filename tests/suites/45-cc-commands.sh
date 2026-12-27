#!/bin/bash
# Test suite 45 - lint and test commands of the cc- agents for every language (#463)
#   - a failure behind `|| echo` is seen, and "no test ran" is never a success
#   - every changed file gets the commands of its language, or is named
#   - installed packages work in the throwaway copies, and the project never changes
# The tools are stand-ins. No AI is called and nothing is installed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "45 - Commands of cc- Agents"

STEPS="${ROOT_DIR}/core/skills/cc-review/steps"
T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T" LOGS="$T/logs"
mkdir -p "$LOGS" "$T/bin"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE VIRTUAL_ENV PYTHONPATH

# A PATH without any real tool of a language
for tool in bash sh git cat grep head sed touch mkdir rm env dirname basename tr; do
    ln -s "$(command -v "$tool")" "$T/bin/$tool"
done
PYTHON="$(python3 -c 'import os, sys; print(os.path.realpath(sys.executable))')"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$PYTHON" > "$T/bin/python3"
# Like npx: runs a program of node_modules, here or above
cat > "$T/bin/npx" <<'EOS'
#!/bin/bash
echo "${npm_config_offline:-online}" > "$LOGS/npx-offline"
here="$PWD"; tool="$1"; shift
while [ ! -e "$here/node_modules/.bin/$tool" ] && [ "$here" != / ]; do here="$(dirname "$here")"; done
exec "$here/node_modules/.bin/$tool" "$@"
EOS
chmod +x "$T/bin/python3" "$T/bin/npx"

new_repo() { mkdir -p "$1"; git init -q "$1"; git -C "$1" symbolic-ref HEAD refs/heads/main; }
save() {
    git -C "$1" add -A
    git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "$2"
}
# collect <repo> <run folder> [PATH]
collect() {
    PATH="${3:-$T/bin}" python3 -I "$STEPS/cc_steps.py" collect --repo "$1" --base main \
        --profile "$STEPS/profiles/cc-reviewer.json" --out "$2" > "$2.log" 2>&1 || true
}
# result <run folder> <beginning of the tool name>: status, exit, reason, output
result() {
    python3 -I -c 'import json,sys
for x in json.load(open(sys.argv[1]))["results"]:
    if x["tool"].startswith(sys.argv[2]): print(x["tool"], x["status"], x["exit"], x.get("reason", "-"), x["output"].replace("\n", "|"), sep=" ; ")' \
        "$1/measure.json" "$2" 2>&1
}
# Every file of a project with its content, also the ignored ones; not the inside of git
state() { (cd "$1" && find . -path ./.git -prune -o \( -type f -exec cksum {} + \) -o \( -type l -exec ls -l {} + \) | sort); }

# ---- One command out of several ----
python3 -I -B - "$STEPS" > "$T/parts" <<'EOS'
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from cc_commands import alternatives
from cc_copies import Done
from cc_measure import ran_tests
for command in ("ruff check $1", "./a -q 2>/dev/null || ./b 2>/dev/null || echo 'No || lint'", "make test >/dev/null 2>&1 || true",
                "echo nothing", "(a || b) || exit 0", "cd x && a || printf no"):
    print(command, "->", *alternatives(command), sep=" | ")
for text in ("Tests run: 0, Failures: 0", "Tests run: 3, Failures: 0", "?  x [no test files]", "?  x [no test files]\nok  y 0.1s",
             "ok  y 0.1s [no tests to run]", "running 0 tests\nrunning 2 tests", "BUILD SUCCESS", "No tests found, exiting",
             "collected 0 items\nno tests ran in 0.01s", "> Task :test NO-SOURCE", "10 tests passed", "# tests 0\n# pass 0\n0 passing",
             "Passed!  - Failed: 0, Passed: 5", "Executed 0 of 0 SUCCESS"):
    print(repr(text), ran_tests(Done(0, text, 0)))
EOS
assert_eq "commands: what only hides a failure is taken away" \
"ruff check \$1 | -> | ruff check \$1
./a -q 2>/dev/null || ./b 2>/dev/null || echo 'No || lint' | -> | ./a -q | ./b
make test >/dev/null 2>&1 || true | -> | make test
echo nothing | ->
(a || b) || exit 0 | -> | (a || b)
cd x && a || printf no | -> | cd x && a" "$(head -6 "$T/parts")"
assert_eq "output of test tools: did a test run?" \
"False True False True False True None False False False True False True False" "$(sed 1,6d "$T/parts" | sed 's/.* //' | tr '\n' ' ' | sed 's/ $//')"

# ---- A project with many languages ----
P="$T/many"
new_repo "$P"
mkdir -p "$P/tools" "$P/web/src" "$P/web/node_modules/.bin" "$P/web/node_modules/dep" "$P/api/src/main" "$P/old" "$P/both" "$P/lonely" "$P/net/Api" "$P/db"
printf 'CC_LINT_EXTENSIONS=".sh"\nCC_LINT_COMMAND="bash tools/lint.sh $1 2>/dev/null || echo fine"\n' > "$P/cognitive-core.conf"
printf 'grep -n BAD "$1" && exit 1\nexit 0\n' > "$P/tools/lint.sh"
echo 'node_modules/' > "$P/.gitignore"
echo '{"devDependencies": {"eslint": "9", "vitest": "3"}, "dependencies": {"react": "19"}}' > "$P/web/package.json"
cat > "$P/web/node_modules/.bin/eslint" <<'EOS'
#!/bin/bash
grep -n BAD "$1" && exit 1
exit 0
EOS
# Reads its package, then does what tools do: a cache, and a changed file of a package
cat > "$P/web/node_modules/.bin/vitest" <<'EOS'
#!/bin/bash
cat node_modules/dep/index.js
echo changed >> node_modules/dep/index.js
mkdir -p node_modules/.cache && echo x > node_modules/.cache/x
echo "ran $*" >> "$LOGS/vitest"
grep -q BROKEN src/shop.ts && { echo "FAIL $2"; echo "1 failed"; exit 1; }
echo "1 passed"
EOS
chmod +x "$P/web/node_modules/.bin/"*
echo 'original package' > "$P/web/node_modules/dep/index.js"
ln -s "$P/web/src" "$P/web/node_modules/linked"
echo '<project>spring-boot</project>' > "$P/api/pom.xml"
printf '#!/bin/bash\necho "$PWD $*" >> "$LOGS/mvnw"\ncase "$*" in *checkstyle*) echo "[ERROR] BAD style"; exit 1 ;; esac\necho "Tests run: 0, Failures: 0"\n' > "$P/mvnw"
chmod +x "$P/mvnw"
echo '<project/>' > "$P/old/pom.xml"
echo '{"devDependencies": {"jest": "1", "vitest": "1"}}' > "$P/both/package.json"
: > "$P/net/Shop.sln"; : > "$P/net/Api/Api.csproj"
for file in tools/a.sh web/src/shop.ts web/src/shop.test.ts api/src/main/Shop.java old/Old.java both/b.js lonely/main.go net/Api/Api.cs db/x.sql notes.md; do
    echo "one" > "$P/$file"
done
save "$P" before
git -C "$P" checkout -q -b change
for file in tools/a.sh api/src/main/Shop.java old/Old.java both/b.js lonely/main.go net/Api/Api.cs db/x.sql notes.md; do echo "BAD $file" > "$P/$file"; done
echo "BROKEN BAD" > "$P/web/src/shop.ts"
save "$P" change
BEFORE="$(state "$P")"
collect "$P" "$T/run"
R="$T/run"

assert_contains "conf: a failure behind || echo is seen" "$(result "$R" "lint (bash tools")" "OK ; 1 ;"
assert_not_contains "conf: and is not called clean" "$(result "$R" "lint (bash tools")" "nothing new found"
assert_contains "web: eslint of the language pack runs in the folder of package.json" "$(result "$R" "lint (npx eslint")" "in web ; OK ; 1 ; - ; 1:BROKEN BAD"
assert_contains "web: only the linked test file runs, and its new failure is found" "$(result "$R" "test web/src/shop.test.ts")" "NEW failure: passes on main"
assert_contains "web: the test gets a path that fits its folder" "$(cat "$LOGS/vitest")" "ran run src/shop.test.ts"
assert_eq "web: npx never goes to the network" "true" "$(cat "$LOGS/npx-offline")"
assert_contains "java: the first alternative runs, its failure is seen" "$(result "$R" "lint (../mvnw checkstyle")" "in api ; OK ; 1 ;"
assert_contains "java: no test executed is NOT_RUN" "$(result "$R" "all (../mvnw test")" "NOT_RUN ; None ; no test was executed (exit 0)"
assert_contains "java: a missing program is named, with the file" "$(result "$R" "lint (mvn")" "NOT_RUN ; None ; mvn is not installed: old/Old.java"
assert_contains "csharp: the command runs beside the solution" "$(result "$R" "lint (dotnet format --verify-no-changes --include")" "in net ; NOT_RUN ; None ; dotnet is not installed: net/Api/Api.cs"
OTHERS="$(result "$R" "lint of other files")"
assert_contains "unclear: go without go.mod" "$OTHERS" "lonely/main.go: no go.mod above it"
assert_contains "unclear: no linter in package.json" "$OTHERS" "both/b.js: package.json names no eslint"
assert_contains "unclear: a type without a pack" "$OTHERS" "db/x.sql: no language pack checks this file type"
assert_contains "unclear: two test tools" "$(result "$R" "tests of other files")" "both/b.js: package.json names both vitest and jest"
assert_contains "documents are named as not checked" "$(result "$R" "lint (bash tools")" "notes.md"
assert_contains "the package tells the AI what was not checked" "$(cat "$R/package-P1.json")" "lonely/main.go: no go.mod above it"

# ---- The project stays as it is ----
assert_eq "copies: no file of the project changed, also no ignored one" "$BEFORE" "$(state "$P")"
assert_eq "copies: a change in a package does not reach the next test" "0" "$(python3 -I -c 'import json,sys; print(sum("changed" in x["output"] for x in json.load(open(sys.argv[1]))["results"]))' "$R/measure.json")"
assert_contains "copies: a link back into the project is left out and said" "$(result "$R" "installed packages")" "1 links that lead out"

rm "$P/web/node_modules/.bin/eslint"
collect "$P" "$T/run-missing"
assert_contains "packages: a missing program is NOT_RUN" "$(result "$T/run-missing" "lint (npx eslint")" "NOT_RUN ; None ; eslint is not in node_modules"

mv "$P/web/node_modules" "$T/elsewhere"
ln -s "$T/elsewhere" "$P/web/node_modules"
echo node_modules > "$P/.git/info/exclude"
collect "$P" "$T/run-link"
assert_contains "packages: a linked folder is not used and said" "$(result "$T/run-link" "installed packages")" "web/node_modules is a link and was not copied"

# ---- Exit codes without new lines ----
L="$T/lint"
new_repo "$L"
printf 'CC_LINT_COMMAND="bash l.sh $1"\nCC_TEST_COMMAND="bash all.sh; true"\n' > "$L/cognitive-core.conf"
printf 'case "$1" in quiet*) exit 3 ;; esac\necho "cannot read the settings"; exit 2\n' > "$L/l.sh"
echo 'exit 4' > "$L/all.sh"
echo 1 > "$L/a.sh"; echo 1 > "$L/quiet.sh"
save "$L" before
git -C "$L" checkout -q -b change
echo 2 > "$L/a.sh"
save "$L" change
collect "$L" "$T/run-old"
assert_contains "lint: a tool that fails everywhere is not clean" "$(result "$T/run-old" lint)" \
    "failed with exit 2, but every line is also on main; the first ones are shown; 1 lines left out that are also on main ; cannot read the settings"
assert_contains "tests: a failure in the middle of a command is seen" "$(result "$T/run-old" all)" "OK ; 4 ;"
git -C "$L" checkout -q main
printf 'CC_LINT_COMMAND="bash l.sh $1"\nCC_TEST_COMMAND="bash l.sh x; bash -c :"\n' > "$L/cognitive-core.conf"
save "$L" conf
git -C "$L" checkout -q change
echo 3 > "$L/quiet.sh"
echo 'case "$1" in quiet*) exit 3 ;; esac' > "$L/l.sh"
save "$L" quiet
collect "$L" "$T/run-quiet"
assert_contains "lint: a failure without a message is not clean" "$(result "$T/run-quiet" lint)" "PARTIAL ; 3 ; failed without any message for quiet.sh"
assert_contains "tests: a success that names no test is only PARTIAL" "$(result "$T/run-quiet" all)" "PARTIAL ; 0 ; passed, but the output does not say that any test ran"

# ---- Python environment in the project ----
E="$T/py"
new_repo "$E"
mkdir -p "$E/src" "$E/tests"
printf 'CC_TEST_COMMAND="pytest tests/"\nCC_LINT_EXTENSIONS=".py"\n' > "$E/cognitive-core.conf"
echo '.venv/' > "$E/.gitignore"
echo 'x = 1' > "$E/src/shop.py"
echo 'from src import shop' > "$E/tests/test_shop.py"
save "$E" before
git -C "$E" checkout -q -b change
echo 'x = 2' > "$E/src/shop.py"
save "$E" change
"$PYTHON" -m venv --without-pip "$E/.venv"
cat > "$E/.venv/bin/pytest" <<EOS
#!$E/.venv/bin/python3
import sys, os
open(os.path.join(sys.prefix, "written"), "w").close()
print("prefix", "in the project" if sys.prefix.startswith("$E" + "/") else "in the copy")
print("1 passed")
EOS
sed "s|\"$E\" + \"/\"|\"$T\" + \"/py/\"|" "$E/.venv/bin/pytest" > "$T/x" && cat "$T/x" > "$E/.venv/bin/pytest"
chmod +x "$E/.venv/bin/pytest"
BEFORE="$(state "$E")"
collect "$E" "$T/run-py" "$E/.venv/bin:$T/bin"
assert_contains "python: the environment of the project runs in the copy" "$(result "$T/run-py" "test tests/test_shop.py")" "OK ; 0 ; - ; 1 passed"
assert_eq "python: and the project stays as it is" "$BEFORE" "$(state "$E")"
SITE="$(find "$E/.venv/lib" -type d -name site-packages)"
echo "$E/src" > "$SITE/shop.pth"
collect "$E" "$T/run-back" "$E/.venv/bin:$T/bin"
assert_contains "python: an environment that points back is NOT_RUN" "$(result "$T/run-back" "tests (pytest")" "NOT_RUN ; None ; its Python environment points back to the project folder"
rm "$SITE/shop.pth"
echo "MAPPING = {'shop': '$E/src/shop'}" > "$SITE/__editable___shop_finder.py"
collect "$E" "$T/run-edit" "$E/.venv/bin:$T/bin"
assert_contains "python: also when the package is installed as editable" "$(result "$T/run-edit" "tests (pytest")" "points back to the project folder"

suite_end
