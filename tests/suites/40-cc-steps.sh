#!/bin/bash
# Test suite 40 - script steps of the cc- agents (#460)
#   - every step writes the documented format, also when it fails
#   - files on the deny list, passwords and keys never reach the run folder
#   - each rule of RELATE on an invented project
#   - size limits leave a visible gap; the same input gives the same bytes
# No AI is called and the reviewed project's code never runs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "40 - Script Steps of cc- Agents"

STEPS="${ROOT_DIR}/core/skills/cc-review/steps/cc_steps.py"
PROFILE="${ROOT_DIR}/core/skills/cc-review/steps/profiles/cc-reviewer.json"
T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

new_repo() { git init -q "$1"; git -C "$1" symbolic-ref HEAD refs/heads/main; }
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
# collect <repo> <run folder> [profile]: sets RC and OUT
collect() {
    RC=0
    OUT=$(python3 -I "$STEPS" collect --repo "$1" --base main --profile "${3:-$PROFILE}" --out "$2" --skip-measure 2>&1) || RC=$?
}
# q <run folder> <file> <python expression over d>
q() {
    python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1/$2.json" "$3" 2>&1
}
links() { q "$1" related "sorted((x['name'], x['path'], x['line']) for x in d['links'] if x['kind'] == '$2')"; }

# Built from parts, so that no scanner takes this file for a leak
KEY_HEAD="-----BEGIN RSA PRIVATE"" KEY-----"
KEY_DATA="MIIEowIBAAKCAQEAx7Zk3vN1q8Lw2sYtPzRbVdXc"
TOKEN="ghp_""a1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6"
PASSWORD="Tr0ub4dor""-9871"

# ---- The invented project ----
P="$T/shop"
new_repo "$P"
mkdir -p "$P/lib" "$P/jobs" "$P/tests" "$P/docs" "$P/src" "$P/rules" "$P/keys"
cat > "$P/CLAUDE.md" << 'EOF'
# Shop
Some words about the shop.
## Coding rules
- Quote every variable,
  also in tests
1. Exit with a code above 0 on errors
## Folders
- lib holds helpers
@import rules/python.md
@import rules/sql.md
@import rules/missing.md
EOF
printf -- '---\npaths: ["**/*.py"]\n---\n- Use type hints\n' > "$P/rules/python.md"
printf -- '---\npaths: ["**/*.sql"]\n---\n- No select star\n' > "$P/rules/sql.md"
cat > "$P/lib/common.sh" << 'EOF'
MAX_TIME=60
# Stops the program
stop_with() {
    echo "$1" >&2
    exit 1
}
old_helper() {
    echo old
}
price_of() {
    local item="$1"
    echo "${item}"
}
EOF
printf '#!/bin/bash\nsource lib/common.sh\ntimeout "$MAX_TIME" tar cf out.tar data\nold_helper\nprice_of book\n' > "$P/jobs/backup.sh"
printf '#!/bin/bash\nmkdir -p "out/reports-dir"\n\n\n\n\n\n\n\n\n\n\n\n\necho start\n' > "$P/jobs/report.sh"
for n in alpha bravo gamma; do echo "echo $n" > "$P/jobs/job-$n.sh"; done
printf 'JOBS="job-alpha job-bravo job-gamma"\nfor j in $JOBS; do bash "jobs/$j.sh"; done\n' > "$P/run-jobs.sh"
printf '# Writes one line\nlog_line() {\n    echo "$1"\n}\n' > "$P/lib/log.sh"
printf '# Test of common.sh\nbash lib/common.sh\n' > "$P/tests/test-common.sh"
printf 'See lib/common.sh for helpers.\n' > "$P/docs/guide.md"
printf 'def total(items):\n    return sum(items)\n\n\ndef tax(value):\n    return value * 2\n' > "$P/src/calc.py"
printf 'from calc import total\nprint(total([1]))\n' > "$P/src/shop.py"
echo "gone" > "$P/lib/legacy.sh"
echo "bash lib/legacy.sh" > "$P/jobs/uses-legacy.sh"
printf 'MAX_TIME password list\n' > "$P/keys/passwords.txt"
echo "A=1" > "$P/.env"
printf 'CC_DELEGATE_DENY="private/ *.dump"\ntouch "%s"\n' "$T/conf-was-run" > "$P/cognitive-core.conf"
mkdir -p "$P/private"
echo 'MAX_TIME is used here too' > "$P/private/notes.md"
save "$P" "before"

git -C "$P" checkout -q -b change
sed -i.bak -e 's/^MAX_TIME=60/MAX_SECS=60/' -e '/^old_helper/,/^}/d' -e 's/echo "${item}"/echo "${item}" EUR/' "$P/lib/common.sh"
rm "$P/lib/common.sh.bak"
{ echo 'price_of pen || stop_with "no price"'; echo 'send_mail_to boss'; echo 'cp a "tmp/reports-dir"'; echo 'log_line done'; } >> "$P/jobs/report.sh"
echo "echo delta" > "$P/jobs/job-delta.sh"
cp "$P/jobs/job-delta.sh" "$P/docs/job-delta.sh"
sed -i.bak 's/sum(items)/sum(items) + 1/' "$P/src/calc.py"
rm "$P/src/calc.py.bak" "$P/lib/legacy.sh"
echo "A=$PASSWORD" > "$P/.env"
printf 'API_TOKEN="%s"\ncurl https://ann:%s@example.com/\nTOKEN="AAAAAAAAAAAA"\nDB_PASSWORD=%s\n' \
    "$TOKEN" "$PASSWORD" "$PASSWORD" > "$P/lib/check-secret.sh"
printf 'grep -q "%s" file\n' "$KEY_HEAD" > "$P/lib/find-keys.sh"
printf '%s\n%s\n' "$KEY_HEAD" "$KEY_DATA" > "$P/lib/embedded.sh"
echo "password=$PASSWORD" > "$P/keys/passwords.txt"
echo "$PASSWORD" > "$P/private/new.md"
printf 'a\0b' > "$P/docs/logo.bin"
printf 'x = 1  # \342\200\256 hidden order\n' > "$P/src/odd name.py"
ln -s /etc/passwd "$P/docs/link.md"
save "$P" "change"

collect "$P" "$T/run"
R="$T/run"
assert_eq "collect: exit 0" "0" "$RC"

# ---- SCOPE ----
assert_eq "scope: format" "SCOPE 1 OK" "$(q "$R" scope "d['step'], d['format'], d['status']" | tr -d "(',)")"
assert_eq "scope: kind of change" "{'added': 9, 'deleted': 1, 'modified': 5}" \
    "$(q "$R" scope "dict((c, [t['change'] for t in d['targets']].count(c)) for c in ('added', 'deleted', 'modified'))")"
assert_eq "scope: changed lines" "[[1, 1], [9, 9]]" \
    "$(q "$R" scope "[t['lines'] for t in d['targets'] if t['path'] == 'lib/common.sh'][0]")"
assert_eq "scope: an identical copy is marked once" "1" "$(q "$R" scope "sum('same_as' in t for t in d['targets'])")"

# ---- RULES ----
assert_eq "rules: items below a rule heading and from matching imports" \
    "[('Quote every variable, also in tests', 4), ('Exit with a code above 0 on errors', 6), ('Use type hints', 4)]" \
    "$(q "$R" rules "[(r['text'], r['source']['line']) for r in d['rules']]")"
assert_contains "rules: other items stay as text" "$(q "$R" rules "d['other_text']")" "lib holds helpers"
assert_contains "rules: a missing import is a gap" "$(q "$R" rules "d['status'] + d['reason']")" "PARTIALrules/missing.md is not in the project"

# ---- GATHER: what never reaches the run folder ----
everything="$(cat "$R"/*.json)"
for secret in "$PASSWORD" "$TOKEN" "$KEY_DATA"; do
    assert_not_contains "gather: secret ${secret:0:4}... is nowhere in the run folder" "$everything" "$secret"
done
assert_eq "gather: refused files are named" \
    "['.env', 'docs/link.md', 'docs/logo.bin', 'keys/passwords.txt', 'lib/embedded.sh', 'private/new.md']" \
    "$(q "$R" material "sorted(w['path'] for w in d['withheld'])")"
assert_eq "gather: refused files make the step PARTIAL" "PARTIAL" "$(q "$R" material "d['status']")"
assert_contains "gather: a script with 'secret' in its name is reviewed" \
    "$(q "$R" material "[m['text'] for m in d['material'] if m['path'] == 'lib/check-secret.sh']")" "[HIDDEN: possible password or key]"
assert_eq "gather: hidden lines are listed, an example value is not hidden" "[[1, 2, 4]]" \
    "$(q "$R" material "[h['lines'] for h in d['hidden']]")"
assert_contains "gather: the first line of a key alone is no key" \
    "$(q "$R" material "[m['path'] for m in d['material']]")" "lib/find-keys.sh"
assert_contains "gather: characters that change the reading direction are shown" "$everything" "<U+202E>"
assert_eq "gather: the project's conf is read, never run" "not run" "$([ -e "$T/conf-was-run" ] && echo run || echo "not run")"
assert_contains "gather: the whole function around a change" \
    "$(q "$R" material "[m['text'] for m in d['material'] if m['path'] == 'lib/common.sh' and m['side'] == 'new']")" "price_of() {"

# ---- RELATE: one check per rule ----
assert_eq "relate: removed names still used, the deleted file too" \
    "[('MAX_TIME', 'jobs/backup.sh', 3), ('lib/legacy.sh', 'jobs/uses-legacy.sh', 1), ('old_helper', 'jobs/backup.sh', 4)]" \
    "$(links "$R" still_used)"
assert_eq "relate: list with the neighbours but not the new file" "[('job-delta', 'run-jobs.sh', 1)]" "$(links "$R" not_listed)"
assert_eq "relate: function without a definition" "[('send_mail_to', 'jobs/report.sh', 17)]" "$(links "$R" undefined)"
assert_eq "relate: definitions of called functions" "[('log_line', 'lib/log.sh', 1)]" \
    "$(links "$R" definition)"
assert_eq "relate: same path elsewhere in the file" "[('reports-dir', 'jobs/report.sh', 2)]" "$(links "$R" same_file)"
assert_eq "relate: callers of a changed function" \
    "[('price_of', 'jobs/backup.sh', 5), ('price_of', 'jobs/report.sh', 16), ('total', 'src/shop.py', 1), ('total', 'src/shop.py', 2)]" \
    "$(links "$R" caller)"
assert_eq "relate: tests and documents that name the file" "[('lib/common.sh', 'tests/test-common.sh', 1)] [('lib/common.sh', 'docs/guide.md', 1)]" \
    "$(links "$R" test) $(links "$R" document)"
assert_contains "relate: a missing test is said" "$(q "$R" related "d['not_found']")" "no test found that names src/calc.py"

# ---- SPLIT ----
text="$(q "$R" package-P1 "d['text']")"
assert_eq "split: one package with its real size" "True" "$(q "$R" package-P1 "d['bytes'] == len(d['text'].encode()) <= 80000")"
assert_contains "split: all questions" "$(q "$R" package-P1 "[c for c in d['contains'] if c[0] == 'Q']")" \
    "['Q9', 'Q1', 'Q2', 'Q3', 'Q4', 'Q5', 'Q6', 'Q7', 'Q8']"
assert_contains "split: lint and tests that did not run are said" "$text" "MEASURE: lint and tests not run"
assert_contains "split: withheld files are said" "$text" "keys/passwords.txt withheld"
assert_contains "split: added lines are marked" "$text" "+1| MAX_SECS=60"
assert_contains "split: removed lines are marked" "$text" "-1| MAX_TIME=60"
assert_contains "split: a copy is named, not repeated" "$text" "Identical change in: jobs/job-delta.sh"
assert_eq "split: a deleted file is shown" "1" "$(grep -c '^-1| gone' <<< "$text")"

# ---- Same input, same bytes ----
collect "$P" "$T/run2"
assert_eq "collect: second run gives the same bytes" "" "$(diff -r "$R" "$T/run2" 2>&1 || true)"
for step in scope rules gather relate split; do python3 -I "$STEPS" step "$step" "$T/run2"; done
assert_eq "step: each step can be repeated alone" "" "$(diff -r "$R" "$T/run2" 2>&1 || true)"

# ---- Size limits ----
limited() {
    python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["limits"].update(json.loads(sys.argv[2])); json.dump(d, open(sys.argv[3], "w"))' \
        "$PROFILE" "$1" "$T/profile.json"
}
limited '{"package_bytes": 4750}'
collect "$P" "$T/small" "$T/profile.json"
assert_eq "limit: several packages, none too large" "True" \
    "$(python3 -I -c 'import json,glob,sys; p=[json.load(open(f)) for f in glob.glob(sys.argv[1]+"/package-P*.json")]; print(len(p) > 1 and all(len(x["text"].encode()) <= 4750 for x in p))' "$T/small")"
assert_eq "limit: every reviewed file is in exactly one package" "True" \
    "$(python3 -I -c '
import json, glob, sys
load = lambda n: json.load(open(sys.argv[1] + "/" + n))
sent = sorted(t for f in glob.glob(sys.argv[1] + "/package-P*.json") for t in json.load(open(f))["targets"])
blocked = {w["target"] for w in load("material.json")["withheld"]}
print(sent == sorted(t["id"] for t in load("scope.json")["targets"] if "same_as" not in t and t["id"] not in blocked))' "$T/small")"
assert_eq "limit: each package names the reviewed files of the others and not its own" "True" \
    "$(python3 -I -c '
import json, glob, sys
load = lambda n: json.load(open(sys.argv[1] + "/" + n))
path = {t["id"]: t["path"] for t in load("scope.json")["targets"]}
packages = [json.load(open(f)) for f in glob.glob(sys.argv[1] + "/package-P*.json")]
good = []
for p in packages:
    listed = p["text"].split("# Other files of this change")[1].split("# The change")[0]
    for other in packages:
        for t in other["targets"]:
            named = ": " + path[t] + " (" in listed
            good.append(not named if other is p else named or "more files are not listed" in listed)
print(all(good) and len(good) > 4)' "$T/small")"
assert_not_contains "limit: one package has no list of others" "$text" "Other files of this change"
assert_not_contains "limit: withheld files are not in the list" \
    "$(q "$T/small" package-P1 "d['text'].split('Other files of this change')[1].split('# The change')[0]")" "passwords.txt"
B="$T/big"
new_repo "$B"
echo a > "$B/a.sh"
seq 1 20 > "$B/first.txt"
echo "cat first.txt" > "$B/reader.sh"
save "$B" before
git -C "$B" checkout -q -b change
python3 -I -c 'print("\n".join("echo line%d" % i for i in range(9000)))' > "$B/large.sh"
echo "echo b" > "$B/a.sh"
git -C "$B" mv first.txt second.txt
save "$B" change
collect "$B" "$T/run-big"
assert_contains "limit: a file that is too large is said" "$OUT" "WARNING: the AI will not see these files, they are too large for a package: large.sh"
assert_contains "limit: the package says so too" "$(q "$T/run-big" package-P1 "d['text']")" "- in no package, too large: large.sh"
assert_eq "limit: and makes the package PARTIAL" "PARTIAL ['T1', 'T3']" "$(q "$T/run-big" package-P1 "d['status'] + ' ' + str(d['targets'])")"
assert_eq "scope: a renamed file keeps its old name" "['first.txt']" \
    "$(q "$T/run-big" scope "[t['old_path'] for t in d['targets'] if t['change'] == 'renamed']")"
assert_eq "relate: the old file name is still used" "[('first.txt', 'reader.sh', 1)]" "$(links "$T/run-big" still_used)"
assert_contains "rules: no CLAUDE.md is a gap" "$(q "$T/run-big" rules "d['reason']")" "no CLAUDE.md"
limited '{"links_per_rule": 1}'
collect "$P" "$T/few" "$T/profile.json"
assert_contains "limit: links left out are counted" "$OUT" "2 more of kind still_used left out"

# ---- Where a function ends ----
E="$T/ends"
new_repo "$E"
cat > "$E/lib.sh" << 'EOF'
with_query() {
    data=$(run -f query='query($n: Int!) {
  item(number: $n) { id }
}') || return 1
    echo "END_QUERY $data"
}
with_heredoc() {
    cat << INNER
it's one "quote
}
INNER
    echo END_HEREDOC
}
with_nested() {
    echo "a $(printf '%s' "b" | sed 's/"//')
}
END_NESTED"
}
not_indented() {
echo one
echo END_FLAT
}
after_all() { echo AFTER; }
EOF
printf 'def with_text(x):\n    y = """\nnot indented\n"""\n    return y + "END_PYTHON"\n\n\nAFTER_PYTHON = 1\n' > "$E/text.py"
{ echo 'long_one() {'; seq -f '    echo %g' 1 60; echo '}'; } > "$E/long.sh"
{ echo 'huge_one() {'; seq -f '    echo %g' 1 200; echo '}'; } > "$E/huge.sh"
mkdir "$E/tests"
{ echo 'many_cases() {'; seq -f '    check %g' 1 100; echo '}'; } > "$E/tests/test-all.sh"
echo 'echo start' > "$E/use.sh"
echo 'print(1)' > "$E/use.py"
save "$E" before
git -C "$E" checkout -q -b change
printf 'with_query\nwith_heredoc\nwith_nested\nnot_indented\nlong_one\n' >> "$E/use.sh"
echo 'print(with_text(1))' >> "$E/use.py"
sed -i.bak 's/echo 100$/echo hundred/' "$E/huge.sh"
sed -i.bak 's/check 50$/check fifty/' "$E/tests/test-all.sh"
rm "$E/huge.sh.bak" "$E/tests/test-all.sh.bak"
save "$E" change
collect "$E" "$T/run-ends"
last_line() { q "$T/run-ends" related "[x['text'].rstrip().split(chr(10))[-2:] for x in d['links'] if x['kind'] == 'definition' and x['name'] == '$1']"; }
assert_eq "end: a bracket in a quoted query is not the end" "[['    echo \"END_QUERY \$data\"', '}']]" "$(last_line with_query)"
assert_eq "end: nor one in a here-document" "[['    echo END_HEREDOC', '}']]" "$(last_line with_heredoc)"
assert_eq "end: nor one after quotes inside quotes" "[['END_NESTED\"', '}']]" "$(last_line with_nested)"
assert_eq "end: a body without indentation" "[['echo END_FLAT', '}']]" "$(last_line not_indented)"
assert_eq "end: a Python text without indentation" "[['\"\"\"', '    return y + \"END_PYTHON\"']]" "$(last_line with_text)"
text="$(q "$T/run-ends" package-P1 "d['text']")"
assert_contains "end: a function that is cut says so" "$text" "long_one: long.sh, cut, goes on to line 62"
assert_contains "end: a change inside a function too long to show says so" "$text" "lines 93 to 109, only a part of huge_one (lines 1 to 202)"
assert_contains "end: a long test function is shown in part" "$text" "lines 43 to 59, only a part of many_cases (lines 1 to 102)"
assert_not_contains "end: complete functions are not called cut" "$(grep 'with_query: ' <<< "$text")" "cut"

# ---- Failures ----
collect "$P" "$P/run"
assert_eq "failure: run folder inside the project" "1|cc_steps: the run folder must be outside the project" "${RC}|${OUT}"
collect "$P" "$T/run"
assert_eq "failure: an existing run folder is never overwritten" "1" "$RC"
RC=0
OUT=$(python3 -I "$STEPS" collect --repo "$P" --base no-such-branch --profile "$PROFILE" --out "$T/no-base" 2>&1) || RC=$?
assert_eq "failure: unknown base" "1" "$RC"
rm "$T/run2/scope.json"
RC=0
OUT=$(python3 -I "$STEPS" step gather "$T/run2" 2>&1) || RC=$?
assert_eq "failure: a missing input is FAILED with a reason" "1|FAILED|scope.json is missing: run the step before" \
    "${RC}|$(q "$T/run2" material "d['status'] + '|' + d['reason']")"
git -C "$P" checkout -q main
collect "$P" "$T/none"
assert_eq "no change: nothing to review" "0|nothing to review" "${RC}|${OUT}"
git -C "$P" checkout -q change
echo "# new" >> "$P/run-jobs.sh"
collect "$P" "$T/dirty"
assert_contains "uncommitted changes are said" "$OUT" "SCOPE: PARTIAL, uncommitted changes"
# ---- A change must not weaken its own review ----
printf 'CC_DELEGATE_DENY=""\n' > "$P/cognitive-core.conf"
save "$P" "own settings"
collect "$P" "$T/own-conf"
assert_eq "settings: the conf of the change does not count" "0|['private/', '*.dump']|base" \
    "${RC}|$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["deny"], d["conf"]["from"], sep="|")' "$T/own-conf/run.json")"
main_conf "$P" ""
collect "$P" "$T/new-conf"
assert_eq "settings: a conf that only the change adds does not count yet" "0|[]|defaults" \
    "${RC}|$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["deny"], d["conf"]["from"], sep="|")' "$T/new-conf/run.json")"
main_conf "$P" "CC_DELEGATE_DENY=\"\$(cat list)\""
collect "$P" "$T/conf"
assert_eq "failure: a deny list that cannot be read stops the run" "1" "$RC"
assert_contains "failure: and says why" "$OUT" "CC_DELEGATE_DENY in cognitive-core.conf cannot be read safely"

# ---- One deny list for delegate and the steps ----
assert_eq "deny list: same entries as delegate.sh" "same" "$(python3 -I - "${ROOT_DIR}/core/skills/cc-review/steps/cc_base.py" "${ROOT_DIR}/core/skills/delegate/delegate.sh" << 'EOF'
import re, sys
steps, delegate = (open(p).read() for p in sys.argv[1:])
ours = " ".join(re.findall(r'^DENY_\w+ = """(.*?)"""', steps, re.S | re.M)).split()
theirs = re.search(r"DEFAULT_DENY='(.*?)'", delegate, re.S).group(1).split()
print("same" if sorted(ours) == sorted(theirs) else sorted(set(ours) ^ set(theirs)))
EOF
)"

# ---- Examples of settings files, and files with the same name (#463) ----
E="$T/examples"
new_repo "$E"
mkdir -p "$E/one" "$E/two" "$E/three"
printf '# Where the shop runs\nDB_HOST=old-host\n' > "$E/.env.example"
printf 'limit: 5\n' > "$E/plain.example"
echo 'real=hidden-by-name' > "$E/.env"
for d in one two three; do echo "echo $d" > "$E/$d/start.sh"; done
save "$E" before
git -C "$E" checkout -q -b change
cat > "$E/.env.example" << 'EOF'
# Where the shop runs
DB_HOST=new-host
# DB_USER=commented-value
export API_URL="https://first.example
second-line-value"
PRICE_TABLE=
  - item-value
EOF
printf 'limit: 77123\n' > "$E/plain.example"
echo 'echo changed' > "$E/one/start.sh"
save "$E" change
collect "$E" "$T/run-examples"
TEXT="$(q "$T/run-examples" package-P1 "d['text']")"
for name in "Where the shop runs" DB_HOST DB_USER API_URL PRICE_TABLE "limit:"; do
    assert_contains "example: shows ${name}" "$TEXT" "$name"
done
ALL="$(cat "$T/run-examples"/*.json)"
for value in new-host old-host commented-value first.example second-line-value item-value 77123 hidden-by-name; do
    assert_not_contains "example: hides ${value}" "$ALL" "$value"
done
assert_contains "example: says that a script hid the values" "$TEXT" "An example of a settings file"
assert_contains "same name: the unchanged files are named" "$TEXT" "Unchanged files with the same name: three/start.sh, two/start.sh"
printf -- '%s\n%s\n' "$KEY_HEAD" "$KEY_DATA" > "$E/.env.example"
save "$E" key
collect "$E" "$T/run-example-key"
assert_contains "example: a private key in it is refused" "$(q "$T/run-example-key" material "d['withheld']")" "contains a private key"

# ---- A new conf of the change hides no other one ----
conf_of_run() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["deny"], d["conf"]["from"], d["conf"]["file"], sep="|")' "$1/run.json"; }
C="$T/two-confs"
new_repo "$C"
mkdir -p "$C/.claude" "$C/private"
echo 'CC_DELEGATE_DENY="private/"' > "$C/.claude/cognitive-core.conf"
echo one > "$C/a.sh"
save "$C" before
git -C "$C" checkout -q -b change
echo 'CC_DELEGATE_DENY=""' > "$C/cognitive-core.conf"
echo "customer list" > "$C/private/notes.sh"
python3 -c 'print("echo " + "x" * 3000)' > "$C/a.sh"
save "$C" change
collect "$C" "$T/two-1"
assert_eq "settings: a new conf does not hide the one of the base" "['private/']|base|.claude/cognitive-core.conf" "$(conf_of_run "$T/two-1")"
assert_not_contains "settings: so the private file stays out" "$(cat "$T/two-1/"*)" "customer list"
assert_eq "gather: a changed line that is too long is recorded" "[('a.sh', 'new', 1)]" \
    "$(q "$T/two-1" material "[(x['path'], x['side'], x['line']) for x in d['too_long']]")"
git -C "$C" checkout -q -b local main
git -C "$C" rm -q --cached .claude/cognitive-core.conf
echo two > "$C/a.sh"
git -C "$C" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -a -m "conf not in git"
git -C "$C" branch -f main local
echo 'CC_DELEGATE_DENY=""' > "$C/cognitive-core.conf"
git -C "$C" add cognitive-core.conf
git -C "$C" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -m "new conf"
collect "$C" "$T/two-2"
assert_eq "settings: nor the one in the folder that git does not track" "['private/']|folder|.claude/cognitive-core.conf" "$(conf_of_run "$T/two-2")"

# ---- Which files a rule file is for ----
globs() {
    python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv[1]); from cc_collect import front_matter
print(*[t for t in ("src/a.ts", "src/b/c.tsx", "a.py") if front_matter("---\npaths: " + sys.argv[2] + "\n---\n- x\n", [t])[1]])' "${STEPS%/*}" "$1"
}
BRACES='["src/**/*.{ts,tsx}"]'  # Bash 3.2 would expand them inside of $( )
assert_eq "rules: braces in a glob" "src/a.ts src/b/c.tsx" "$(globs "$BRACES")"
assert_eq "rules: several globs" "src/a.ts a.py" "$(globs 'src/*.ts, "*.py"')"
assert_eq "rules: a sign that is not known applies to every file" "src/a.ts src/b/c.tsx a.py" "$(globs '"!*.md"')"

suite_end
