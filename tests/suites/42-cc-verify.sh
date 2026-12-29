#!/bin/bash
# Test suite 42 - steps VERIFY and REPORT of the cc- agents (#460)
#   - an incomplete, broken or missing answer gives no_result, never ok
#   - every finding is checked; none is dropped silently
#   - the verdict follows from the findings and the tools
# The answers are written by hand. No AI is called.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "42 - Verify and Report Steps of cc- Agents"

T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

P="$T/shop"
git init -q "$P"
git -C "$P" symbolic-ref HEAD refs/heads/main
save() {
    git -C "$P" add -A -f
    git -C "$P" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "$1"
}
mkdir -p "$P/lib" "$P/copy"
printf '# Shop\n## Rules\n- Quote every variable\n' > "$P/CLAUDE.md"
printf 'MAX_TIME=60\necho start\n' > "$P/settings.sh"
printf 'timeout "$MAX_TIME" ls\n' > "$P/backup.sh"
echo "not part of the change" > "$P/other.txt"
save before
git -C "$P" checkout -q -b change
printf 'MAX_SECS=60\necho start\necho   $1\n' > "$P/settings.sh"
printf 'echo twice\necho twice\nrm $2\n' > "$P/lib/new.sh"
cp "$P/lib/new.sh" "$P/copy/new.sh"
save change

RC=0
python3 -I "${ROOT_DIR}/core/skills/cc-review/steps/cc_steps.py" collect --repo "$P" --out "$T/run" --skip-measure \
    --profile "${ROOT_DIR}/core/skills/cc-review/steps/profiles/cc-reviewer.json" > /dev/null || RC=$?
assert_eq "collect: exit 0" "0" "$RC"

# The cases: each one changes a good answer, runs "finish" and prints one line
cat > "$T/cases.py" << 'EOF'
import json, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

steps, run = sys.argv[1], pathlib.Path(sys.argv[2])
package = json.loads((run / "package-P1.json").read_text())
link = next(x["id"] for x in json.loads((run / "related.json").read_text())["links"] if x["kind"] == "still_used")
material = next(i for i in package["contains"] if i.startswith("M"))
asked = [i for i in package["contains"] if i.startswith("Q")]
clean_tools = {"step": "MEASURE", "format": 1, "status": "OK",
               "results": [{"id": "X1", "tool": "lint", "status": "OK", "exit": 0, "output": ""}]}


def finding(**more):
    return {"id": "F1", "path": "backup.sh", "line": 1, "quote": 'timeout "$MAX_TIME"', "severity": "error",
            "rule": None, "problem": "MAX_TIME no longer exists", "fix": "use MAX_SECS", "evidence": [link], **more}


def answer(*findings, **more):
    first = {"question": asked[0], "result": "findings" if findings else "nothing_found", "findings": list(findings)}
    rest = [{"question": q, "result": "nothing_found", "findings": []} for q in asked[1:]]
    return {"step": "JUDGE", "format": 1, "status": "OK", "package": "P1", "round": 1, "answers": [first, *rest],
            "requests": [], "judged_by": {"client": "claude", "model": "test-model"}, **more}


def one(name, given, tools=clean_tools, files=None, show=lambda d, t: ""):
    work = run.parent / "cases" / name.replace(" ", "-")
    shutil.copytree(run, work)
    (work / "measure.json").write_text(json.dumps(tools))
    if given is not None:
        (work / "answer-P1-1.json").write_text(given if isinstance(given, str) else json.dumps(given))
    for file, content in (files or {}).items():
        (work / file).write_text(content if isinstance(content, str) else json.dumps(content))
    done = subprocess.run([sys.executable, "-I", steps, "finish", str(work)], stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, universal_newlines=True)
    data = json.loads((work / "report.json").read_text())
    counts = data["counts"]
    return ("%s: %d %s, %d confirmed, %d unconfirmed%s" % (
        name, done.returncode, data["verdict"], len(data["findings"]), counts["unconfirmed"],
        "".join(", " + str(s) for s in [show(data, done.stdout)] if s)))


pool, results = ThreadPoolExecutor(4), []


def go(*args, **more):
    results.append(pool.submit(one, *args, **more))


why = lambda d, t: d["unconfirmed"][0]["reason"]
gap = lambda d, t: d["incomplete"][0]
first = lambda key: (lambda d, t: d["findings"][0][key])
edit = lambda change: (lambda a: (change(a), a)[1])(answer(finding()))

# -- verdicts --
go("clean", answer())
go("error", answer(finding()), show=first("label"))
go("warning", answer(finding(severity="warning")))
go("positive only", answer(finding(severity="positive", line=None, evidence=[])))
go("only unconfirmed", answer(finding(line=99, quote=None)), show=why)
# -- no result --
go("no answer", None, show=gap)
go("no JSON", "I think it is fine", show=gap)
go("client failed", {"step": "JUDGE", "status": "FAILED", "reason": "limit reached"}, show=gap)
go("question missing", edit(lambda a: a["answers"].pop()), show=gap)
go("question twice", edit(lambda a: a["answers"].append(a["answers"][1])), show=gap)
go("other package", answer(package="P2"), show=gap)
go("empty findings", edit(lambda a: a["answers"][1].update(result="findings")), show=gap)
go("answer is a list", [], show=gap)
go("answers is text", answer(answers="none"), show=gap)
go("last round counts", answer(), files={"answer-P1-2.json": "broken", "answer-P1-10.json": answer(finding())})
go("step file broken", answer(), files={"rules.json": "{}"}, show=gap)
go("target in no package", answer(), files={"package-P1.json": {**package, "targets": ["T1"]}}, show=gap)
# -- checks of one finding --
go("file unknown", answer(finding(path="none.sh")), show=why)
go("line not shown", answer(finding(path="other.txt", quote=None)), show=why)
go("evidence in brackets", answer(finding(evidence=[f"[{link}]"])))
go("evidence unknown", answer(finding(evidence=["M99"])), show=why)
go("question is no evidence", answer(finding(evidence=[asked[0]])), show=why)
go("quote wrong", answer(finding(quote="no such text")), show=why)
go("quote on another line", answer(finding(path="lib/new.sh", line=1, quote="rm $2")), show=lambda d, t: (d["findings"][0]["line"], d["findings"][0]["notes"][0]))
go("quote on two other lines", answer(finding(path="lib/new.sh", line=3, quote="echo twice")), show=why)
go("quote with other spaces", answer(finding(path="settings.sh", line=3, quote="echo $1")))
go("removed line", answer(finding(path="settings.sh", line=1, quote="MAX_TIME=60")))
go("missing thing without a line", answer(finding(line=None, quote=None)))
go("missing thing without anything", answer(finding(line=None, quote=None, evidence=[])), show=why)
go("whole change", answer(finding(path=None, line=None, quote=None, evidence=[material])))
go("rule unknown", answer(finding(rule="R99")), show=lambda d, t: d["findings"][0]["notes"][0])
go("rule known", answer(finding(rule="R1")), show=lambda d, t: "Rule: Quote every variable (CLAUDE.md:3)" in t)
go("severity unknown", answer(finding(severity="blocker")), show=why)
go("line is text", answer(finding(line="1")), show=why)
go("finding is text", answer("look at backup.sh"), show=why)
# -- several findings --
go("two faults on one line", answer(finding(), finding(id="F2", problem="ls needs no limit")))
go("same fault in two copies", answer(finding(path="lib/new.sh", line=3, quote="rm $2"),
   finding(id="F2", path="copy/new.sh", line=3, quote="rm $2")), show=first("also_in"))
go("refers to a finding", edit(lambda a: a["answers"][2].update(result="findings", refers=["F1"])))
go("refers to nothing", edit(lambda a: a["answers"][2].update(result="findings", refers=["F7"])), show=gap)
go("cannot tell", edit(lambda a: a["answers"][0].update(result="cannot_tell", findings=[], reason="tests are missing")),
   show=lambda d, t: "question Q9: tests are missing" in d["not_checked"])
# -- tests of the AI --
probe = lambda **r: {"probe-P1-1.json": {"results": [{"request": "A1", "status": "OK", **r}]}}
go("tested", answer(finding(tested_by=["A1"])), files=probe(as_expected=True), show=first("label"))
go("test came out differently", answer(finding(tested_by=["A1"])), files=probe(as_expected=False),
   show=lambda d, t: (d["findings"][0]["label"], d["findings"][0]["notes"][0]))
go("test never ran", answer(finding(tested_by=["A1"])), show=first("label"))
# -- tools --
tool = lambda tool, reason, status="OK", out="FAIL x": {**clean_tools, "results": [
    {"id": "X1", "tool": tool, "status": status, "exit": None if status == "NOT_RUN" else 1, "output": out, "reason": reason}]}
go("new failing test", answer(), tools=tool("test a.sh", "NEW failure: passes on main"))
go("test fails on main too", answer(), tools=tool("test a.sh", "fails on main too, with the same lines"))
go("unsteady test", answer(), tools=tool("test a.sh", "UNSTEADY: failed once, passed when repeated"))
go("lint finding", answer(), tools=tool("lint (x)", None))
go("tests not run", answer(), tools=tool("tests", "no test command", "NOT_RUN"), show=lambda d, t: d["not_checked"])
go("tool result as evidence", answer(finding(evidence=["X1"])), tools=tool("test a.sh", "NEW failure: passes on main"), show=first("label"))
# -- text of the AI --
secret = "Tr0ub4dor" + "-9871"
go("password and hidden characters", answer(finding(problem='password="%s" \u202e turned' % secret)),
   show=lambda d, t: (secret in json.dumps(d) + t, "<U+202E>" in t))
go("report text", answer(finding()), show=lambda d, t: "- **error** `backup.sh:1` MAX_TIME no longer exists [unverified]\n  Fix: use MAX_SECS\n" in t
   and "Judged by: claude, test-model" in t and t.startswith("# Review: changes needed\n"))
for result in results:
    print(result.result())
EOF
python3 -I "$T/cases.py" "${ROOT_DIR}/core/skills/cc-review/steps/cc_steps.py" "$T/run" > "$T/result" 2>&1 || true

cat > "$T/expected" << 'EOF'
clean: 0 ok, 0 confirmed, 0 unconfirmed
error: 0 changes_needed, 1 confirmed, 0 unconfirmed, unverified
warning: 0 ok_with_remarks, 1 confirmed, 0 unconfirmed
positive only: 0 ok, 1 confirmed, 0 unconfirmed
only unconfirmed: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, this line was not shown to the AI
no answer: 3 no_result, 0 confirmed, 0 unconfirmed, package P1: no answer
no JSON: 3 no_result, 0 confirmed, 0 unconfirmed, package P1: the answer is not valid JSON
client failed: 3 no_result, 0 confirmed, 0 unconfirmed, package P1: no answer: limit reached
question missing: 3 no_result, 1 confirmed, 0 unconfirmed, package P1: question Q8 is not answered
question twice: 3 no_result, 1 confirmed, 0 unconfirmed, package P1: question Q1 is answered twice
other package: 3 no_result, 0 confirmed, 0 unconfirmed, package P1: the answer is for package P2
empty findings: 3 no_result, 1 confirmed, 0 unconfirmed, package P1: Q1: the result does not fit the findings
answer is a list: 3 no_result, 0 confirmed, 0 unconfirmed, package P1: the answer is not an object
answers is text: 3 no_result, 0 confirmed, 0 unconfirmed, package P1: 'answers' is not a list of objects
last round counts: 0 changes_needed, 1 confirmed, 0 unconfirmed
step file broken: 3 no_result, 0 confirmed, 0 unconfirmed, a step failed: 'rules'
target in no package: 3 no_result, 0 confirmed, 0 unconfirmed, too large for a package: settings.sh
file unknown: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, the file does not exist
line not shown: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, this line was not shown to the AI
evidence in brackets: 0 changes_needed, 1 confirmed, 0 unconfirmed
evidence unknown: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, the evidence M99 does not exist
question is no evidence: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, the evidence Q9 does not exist
quote wrong: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, the quoted text is not on this line
quote on another line: 0 changes_needed, 1 confirmed, 0 unconfirmed, (3, 'line corrected from 1 by the quoted text')
quote on two other lines: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, the quoted text is not on this line
quote with other spaces: 0 changes_needed, 1 confirmed, 0 unconfirmed
removed line: 0 changes_needed, 1 confirmed, 0 unconfirmed
missing thing without a line: 0 changes_needed, 1 confirmed, 0 unconfirmed
missing thing without anything: 0 ok_with_remarks, 0 confirmed, 1 unconfirmed, neither a line nor evidence
whole change: 0 changes_needed, 1 confirmed, 0 unconfirmed
rule unknown: 0 changes_needed, 1 confirmed, 0 unconfirmed, rule R99 does not exist
rule known: 0 changes_needed, 1 confirmed, 0 unconfirmed, True
severity unknown: 3 no_result, 0 confirmed, 1 unconfirmed, field 'severity' is missing or has a wrong value
line is text: 3 no_result, 0 confirmed, 1 unconfirmed, field 'line' is missing or has a wrong value
finding is text: 3 no_result, 0 confirmed, 1 unconfirmed, is not an object
two faults on one line: 0 changes_needed, 2 confirmed, 0 unconfirmed
same fault in two copies: 0 changes_needed, 1 confirmed, 0 unconfirmed, ['copy/new.sh']
refers to a finding: 0 changes_needed, 1 confirmed, 0 unconfirmed
refers to nothing: 3 no_result, 1 confirmed, 0 unconfirmed, package P1: Q2: refers to unknown finding F7
cannot tell: 0 ok_with_remarks, 0 confirmed, 0 unconfirmed, True
tested: 0 changes_needed, 1 confirmed, 0 unconfirmed, tested
test came out differently: 0 changes_needed, 1 confirmed, 0 unconfirmed, ('unverified', 'its own test came out differently than expected')
test never ran: 0 changes_needed, 1 confirmed, 0 unconfirmed, unverified
new failing test: 0 changes_needed, 0 confirmed, 0 unconfirmed
test fails on main too: 0 ok, 0 confirmed, 0 unconfirmed
unsteady test: 0 ok_with_remarks, 0 confirmed, 0 unconfirmed
lint finding: 0 ok_with_remarks, 0 confirmed, 0 unconfirmed
tests not run: 0 ok, 0 confirmed, 0 unconfirmed, ['tests: no test command']
tool result as evidence: 0 changes_needed, 1 confirmed, 0 unconfirmed, tool result
password and hidden characters: 0 changes_needed, 1 confirmed, 0 unconfirmed, (False, True)
report text: 0 changes_needed, 1 confirmed, 0 unconfirmed, True
EOF
while IFS= read -r line; do
    name="${line%%:*}"
    assert_eq "$name" "$line" "$(grep -F "${name}: " "$T/result" | head -1)"
done < "$T/expected"
assert_eq "every case ran" "$(wc -l < "$T/expected")" "$(wc -l < "$T/result")"

suite_end
