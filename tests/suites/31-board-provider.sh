#!/bin/bash
# Test suite: project-board GitHub provider against a strict gh stub (#363)
# Every case asserts the exact gh calls; any call the stub does not know fails the case.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"

suite_start "31 - Board Provider"

PB="${ROOT_DIR}/core/skills/project-board"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
STUB="${WORK}/bin"
FIX="${WORK}/fix"
PROJ="${WORK}/proj"
mkdir -p "$STUB" "$FIX" "$PROJ"
: > "${WORK}/all.log"

cat > "${STUB}/gh" << 'STUBEOF'
#!/bin/bash
# Answers only the calls the provider is expected to make
line="$*"
printf '%s\n' "${line//$'\n'/\\n}" | tee -a "${STUB_ALL}" >> "${STUB_LOG}"
fail() { [ -n "${1:-}" ] && { echo "$1" >&2; exit 1; }; return 0; }
case "$line" in
    "api graphql -f owner=acme -f repo=app -F n="*" -f query=query("*)
        fail "${STUB_FAIL_GQL:-}"; [ -n "${STUB_GQL_GARBAGE:-}" ] && { echo "<html>busy</html>"; exit 0; }
        [ -n "${STUB_GQL_RAW+x}" ] && { printf '%s' "$STUB_GQL_RAW"; exit 0; }
        n="${8#n=}"; f="${STUB_FIX}/item-$n.json"
        if [ -f "$f" ]; then cat "$f"; else echo '{"data":{"repository":{"issueOrPullRequest":null}}}'; fi ;;
    "project field-list 9 --owner acme --format json --limit 100") fail "${STUB_FAIL_FIELDS:-}"; cat "${STUB_FIX}/${STUB_FIELDS:-fields.json}" ;;
    "project item-edit --id ITEM_"[0-9]*" --project-id PROJ_1 --field-id FIELD_1 --single-select-option-id OPT_"[A-Z_]*) fail "${STUB_FAIL_EDIT:-}" ;;
    "project item-list 9 --owner acme --format json --limit 500") fail "${STUB_FAIL_ITEMS:-}"; cat "${STUB_FIX}/items.json" ;;
    "issue view "*" --repo acme/app --json state,assignees,comments,labels") cat "${STUB_FIX}/${STUB_ISSUE:-approve-ok.json}" ;;
    "api user --jq .login + \" \" + .type") fail "${STUB_FAIL_USER:-}"; echo "${STUB_USER-peter User}" ;;
    "issue view "*" --repo acme/app --json number,title,body,state,labels,assignees,url")
        fail "${STUB_FAIL_ISSUE_VIEW:-}"
        if [ -n "${STUB_VIEW_RAW+x}" ]; then printf '%s\n' "$STUB_VIEW_RAW"
        else printf '{"number":%s,"body":"no criteria","url":"u","labels":[%s]}\n' "$3" "${STUB_VIEW_LABELS:-}"; fi ;;
    "issue create --repo acme/app --title "*) echo "https://github.com/acme/app/issues/7" ;;
    "issue view "*" --repo acme/app --json id --jq .id") echo "I_7" ;;
    "api graphql -f query="*"addProjectV2ItemById"*) echo "ITEM_7" ;;
    "issue close "*" --repo acme/app --comment "*) fail "${STUB_FAIL_CLOSE:-}" ;;
    "issue edit "[0-9]*" --repo acme/app --add-label approved") fail "${STUB_FAIL_ADD_APPROVED:-}" ;;
    "issue comment "*" --repo acme/app --body "*) fail "${STUB_FAIL_COMMENT:-}" ;;
    "issue reopen "[0-9]*" --repo acme/app") fail "${STUB_FAIL_REOPEN:-}" ;;
    "issue edit "[0-9]*" --repo acme/app --add-label "*|"issue edit "[0-9]*" --repo acme/app --remove-label "*) fail "${STUB_FAIL_LABEL:-}" ;;
    "issue list --repo acme/app --state "*) echo '[]' ;;
    "project view 9 --owner acme --format json") fail "${STUB_FAIL_VIEW:-}"; echo '{"id":"PROJ_1","number":9,"title":"Board"}' ;;
    "label list --repo acme/app --json name --limit 1000")
        fail "${STUB_FAIL_LABELS:-}"; cat "${STUB_FIX}/${STUB_LABELS:-labels.txt}" "${STUB_FIX}/labels.created" 2>/dev/null \
            | awk 'BEGIN { printf "[" } NF { printf "%s{\"name\":\"%s\"}", (n++ ? "," : ""), $0 } END { print "]" }' ;;
    "workflow list --repo acme/app --all --limit 500 --json name,path,state")
        fail "${STUB_FAIL_WF:-}"; cat "${STUB_FIX}/${STUB_WF:-wf.json}" ;;
    "label create "*" --repo acme/app --color "*" --description "*) fail "${STUB_FAIL_LABEL_CREATE:-}"; echo "$3" >> "${STUB_FIX}/labels.created" ;;
    # Like gh: the 404 body goes to stdout, the message to stderr
    "api orgs/acme --jq .login"|"api users/acme --jq .type")
        if [ -n "${STUB_FAIL_OWNER:-}" ] || { [ "$2" = "orgs/acme" ] && [ "${STUB_OWNER:-User}" = "User" ]; }; then
            echo '{"message":"Not Found","status":"404"}'; echo "gh: Not Found (HTTP 404)" >&2; exit 1
        fi
        if [ "$2" = "orgs/acme" ]; then echo acme; else echo "${STUB_OWNER:-User}"; fi ;;
    "api graphql -f query="*"projectV2(number: 9)"*"field(name: \"Sprint\")"*)
        kind=user; [ "${STUB_OWNER:-User}" = "Organization" ] && kind=organization
        case "$line" in
            *" $kind(login: \"acme\")"*"--jq .data.$kind.projectV2.field.configuration.iterations") ;;
            *) echo "gh: Could not resolve to an account with the login of 'acme'." >&2; exit 1 ;;
        esac
        echo '[{"id":"IT_4","title":"Sprint 4","startDate":"2026-12-21","duration":14}]' ;;
    "api graphql -f query="*'itemId: "ITEM_7"'*'fieldId: "SPRINT_1"'*'iterationId: "IT_4"'*) echo "ITEM_7" ;;
    "issue develop 7 --repo acme/app --list") printf 'fix/7-old\thttps://github.com/acme/app/tree/fix/7-old\n' ;;
    "issue edit "[0-9]" --repo acme/app --body "*) fail "${STUB_FAIL_LABEL:-}" ;;
    *) echo "UNEXPECTED: $line" | tee -a "${STUB_ALL}" >> "${STUB_LOG}"; exit 99 ;;
esac
STUBEOF
chmod +x "${STUB}/gh"

cat > "${FIX}/fields.json" << 'EOF'
{"fields":[{"id":"FIELD_0","name":"Title"},
 {"id":"FIELD_1","name":"Status","options":[
  {"id":"OPT_ROADMAP","name":"Roadmap"},{"id":"OPT_BACKLOG","name":"Backlog"},{"id":"OPT_TODO","name":"Todo"},
  {"id":"OPT_PROGRESS","name":"In Progress"},{"id":"OPT_TESTING","name":"To Be Tested"},
  {"id":"OPT_DONE","name":"Done"},{"id":"OPT_CANCELED","name":"Canceled"}]},
 {"id":"FIELD_X","name":"Other","options":[{"id":"OPT_WRONG","name":"To Be Tested"}]}]}
EOF
# Renamed column: QA (OPT_QA) instead of To Be Tested
sed 's/{"id":"OPT_TESTING","name":"To Be Tested"}/{"id":"OPT_QA","name":"QA"}/' "${FIX}/fields.json" > "${FIX}/fields-renamed.json"

printf 'approved\nblocked\nbug\n' > "${FIX}/labels.txt"
printf 'approved\nbug\n' > "${FIX}/labels-noblocked.txt"
wf() { # <automation state|none> <reconcile state>
    python3 -c '
import json, sys
out = []
for name, state in (("project-board-automation.yml", sys.argv[1]), ("project-board-reconcile.yml", sys.argv[2])):
    if state != "none":
        out.append({"name": name, "path": ".github/workflows/" + name, "state": state})
print(json.dumps(out))' "$1" "$2"
}
wf active active > "${FIX}/wf.json"
wf disabled_inactivity active > "${FIX}/wf-disabled.json"
wf active disabled_manually > "${FIX}/wf-reconcile-disabled.json"
printf 'Approved\nBLOCKED\n' > "${FIX}/labels-case.txt"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d["fields"]=[f for f in d["fields"] if f["name"]!="Status"]; print(json.dumps(d))' "${FIX}/fields.json" > "${FIX}/fields-nostatus.json"
wf none active > "${FIX}/wf-missing.json"

# approve fixtures: issue state, assignees, comments
mk_issue() { # <file> <state> <assignee> <comments json> [labels json]
    printf '{"state":"%s","assignees":[{"login":"%s"}],"comments":%s,"labels":%s}\n' "$2" "$3" "$4" "${5:-[]}" > "${FIX}/$1"
}
VERIF='[{"author":{"login":"bob"},"body":"## Acceptance Criteria Verification\n\nPASS"},{"author":{"login":"carol"},"body":"looks good"}]'
mk_issue approve-ok.json OPEN ann "$VERIF"
mk_issue approve-closed.json CLOSED ann "$VERIF"
mk_issue approve-nocomments.json OPEN ann '[]'
mk_issue approve-noverif.json OPEN ann '[{"author":{"login":"bob"},"body":"done"}]'
printf 'bug\nblocked\n' > "${FIX}/labels-noapproved.txt"
printf '{"state":"OPEN","assignees":[],"comments":[{"author":{"login":"bob"},"body":"done"}],"labels":[]}\n' > "${FIX}/approve-bare.json"
mk_issue approve-labeled.json OPEN ann "$VERIF" '[{"name":"Approved"}]'
mk_issue approve-two-verif.json OPEN ann '[{"author":{"login":"bob"},"body":"## Acceptance Criteria Verification\nold"},{"author":{"login":"dave"},"body":"Re-run:\n\n  ## Acceptance Criteria Verification\nnew"}]'
printf '{"state":"OPEN","assignees":[{"login":"ann"},{"login":"eve"}],"comments":[{"author":{"login":"bob"},"body":"done"}],"labels":[]}\n' > "${FIX}/approve-two-assignees.json"
mk_issue approve-mention.json OPEN ann '[{"author":{"login":"bob"},"body":"see the ## Acceptance Criteria Verification above"}]'
printf '{"fields":[{"id":"FIELD_1","name":"Status","options":[{"id":"OPT_QA","name":"QA"},{"id":"OPT_DONE","name":"Done"}]}]}\n' > "${FIX}/fields-qa.json"

# mk_item <n> <project id> <status> : GraphQL answer for issue n with one board item
mk_item() {
    cat > "${FIX}/item-$1.json" << EOF
{"data":{"repository":{"issueOrPullRequest":{"assignees":{"nodes":[{"login":"ann"}]},"projectItems":{"nodes":[
 {"id":"ITEM_OTHER","project":{"id":"PROJ_OTHER"},"status":{"name":"Done","optionId":"o"},"sprint":null},
 {"id":"ITEM_$1","project":{"id":"$2"},"status":{"name":"$3","optionId":"OPT_X"},"sprint":{"title":"Sprint 4"}}]}}}}}
EOF
}
mk_item 7 PROJ_1 "In Progress"
mk_item 8 PROJ_OTHER "Todo"          # only on another board
mk_item 9 PROJ_1 "To Be Tested"
mk_item 10 PROJ_1 "QA"
mk_item 11 PROJ_1 ""                 # on the board without a status

cat > "${FIX}/items.json" << 'EOF'
{"items":[
 {"id":"ITEM_7","status":"In Progress","sprint":{"title":"Sprint 4"},"content":{"number":7,"title":"Seven"}},
 {"id":"ITEM_9","status":"To Be Tested","sprint":"","content":{"number":9,"title":"Nine"}}]}
EOF

BASE_CONF='CC_GITHUB_OWNER="acme"
CC_GITHUB_REPO="acme/app"
CC_PROJECT_NUMBER="9"
CC_PROJECT_ID="PROJ_1"
CC_STATUS_FIELD_ID="FIELD_1"'
conf() { printf '%s\n%s\n' "$BASE_CONF" "${1:-}" > "${PROJ}/cognitive-core.conf"; }

# run_pb [VAR=value ...] -- <provider args>
# Clean environment. Sets RC, OUT (stdout), ERR (stderr), CALLS (gh calls, query text shortened).
run_pb() {
    local -a envs=()
    while [ "$1" != "--" ]; do envs+=("$1"); shift; done
    shift
    : > "${WORK}/log"
    env -i PATH="${STUB}:${PATH}" HOME="$WORK" TMPDIR="${TMPDIR:-/tmp}" \
        STUB_LOG="${WORK}/log" STUB_ALL="${WORK}/all.log" STUB_FIX="$FIX" PROJECT_DIR="$PROJ" \
        ${envs[@]+"${envs[@]}"} "$SHELL_UNDER_TEST" "${PB}/providers/github.sh" "$@" \
        > "${WORK}/out" 2> "${WORK}/err" && RC=0 || RC=$?
    OUT=$(cat "${WORK}/out")
    ERR=$(cat "${WORK}/err")
    CALLS=$(sed -E 's/^api graphql -f owner=acme -f repo=app -F n=([0-9]+) -f query=query\(.*/graphql item \1/' "${WORK}/log")
}

# run_setup [VAR=value ...] -- <setup.sh args>: like run_pb, for setup.sh
run_setup() {
    local -a envs=()
    while [ "$1" != "--" ]; do envs+=("$1"); shift; done
    shift
    : > "${WORK}/log"
    (cd "$WORK" && env -i PATH="${STUB}:${PATH}" HOME="$WORK" TMPDIR="${TMPDIR:-/tmp}" \
        STUB_LOG="${WORK}/log" STUB_ALL="${WORK}/all.log" STUB_FIX="$FIX" PROJECT_DIR="$PROJ" \
        ${envs[@]+"${envs[@]}"} "$SHELL_UNDER_TEST" "${PB}/setup.sh" "$@") \
        > "${WORK}/out" 2> "${WORK}/err" && RC=0 || RC=$?
    OUT=$(cat "${WORK}/out")
    ERR=$(cat "${WORK}/err")
    CALLS=$(cat "${WORK}/log")
}

finding_keys() { python3 -c 'import json,sys; print(" ".join("%s:%s" % (f["level"], f["key"]) for f in json.loads(sys.argv[1])["findings"]))' "$1" 2>&1; }

json_get() { python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d[sys.argv[2]])' "$1" "$2" 2>/dev/null || echo "<not json>"; }

run_cases() {
local S="$1"
EDIT='project item-edit --id ITEM_7 --project-id PROJ_1 --field-id FIELD_1 --single-select-option-id'

# ---- Key -> option ID ----
conf 'CC_STATUS_TESTING_ID="OPT_FROM_CONF"'
run_pb -- board move 7 testing
assert_eq "${S}move by key, conf ID: exit 0" "0" "$RC"
assert_eq "${S}move by key, conf ID: exact calls" "graphql item 7
${EDIT} OPT_FROM_CONF" "$CALLS"
assert_eq "${S}move by key: message" "Issue #7 moved to To Be Tested" "$(json_get "$OUT" message)"

conf
run_pb -- board move 7 testing
assert_eq "${S}move by key, live: field-list, lookup, edit" "project field-list 9 --owner acme --format json --limit 100
graphql item 7
${EDIT} OPT_TESTING" "$CALLS"

conf
run_pb STUB_FIELDS=fields-renamed.json -- board move 7 testing
assert_eq "${S}renamed column without map: exit 1" "1" "$RC"
assert_contains "${S}renamed column without map: names the column" "$ERR" "No column 'To Be Tested'"
assert_not_contains "${S}renamed column without map: no edit" "$CALLS" "item-edit"

conf 'CC_GITHUB_STATUS_MAP="testing=QA"'
run_pb STUB_FIELDS=fields-renamed.json -- board move 7 testing
assert_eq "${S}renamed column with map: edit uses OPT_QA" "project field-list 9 --owner acme --format json --limit 100
graphql item 7
${EDIT} OPT_QA" "$CALLS"

conf
for k in done:OPT_DONE canceled:OPT_CANCELED roadmap:OPT_ROADMAP; do
    run_pb -- board move 7 "${k%%:*}"
    assert_eq "${S}move ${k%%:*}: option ${k#*:}" "0|${EDIT} ${k#*:}" "${RC}|$(grep item-edit <<< "$CALLS")"
done

conf 'CC_STATUS_TESTING_ID="OPT_FROM_CONF"'
run_pb -- board move 7 testing OPT_EXPLICIT
assert_eq "${S}3-argument move: explicit ID wins" "graphql item 7
${EDIT} OPT_EXPLICIT" "$CALLS"

run_pb -- board move 7 review
assert_eq "${S}unknown key: exit 1" "1" "$RC"
assert_contains "${S}unknown key: lists keys" "$ERR" "roadmap|backlog|todo|progress|testing|done|canceled"
assert_eq "${S}unknown key: no gh call" "" "$CALLS"

for bad in abc "7;x" "7 --x" "@/etc/passwd" ""; do
    run_pb -- board move "$bad" testing
    assert_eq "${S}invalid issue '${bad}': exit 1, no gh call" "1|" "${RC}|${CALLS}"
done
run_pb -- board move 7 testing --single
assert_eq "${S}option ID that looks like a flag: exit 1, no gh call" "1|" "${RC}|${CALLS}"

# ---- Lookup: not found vs backend failure ----
run_pb -- board move 8 testing
assert_eq "${S}item only on another board: exit 1" "1" "$RC"
assert_contains "${S}item only on another board: not found" "$ERR" "Issue #8 not found on project board"
assert_not_contains "${S}item only on another board: no edit" "$CALLS" "item-edit"

RL="GraphQL: API rate limit exceeded for user ID 1."
for cmd in "board move 7 testing" "board status 7"; do
    # shellcheck disable=SC2086
    run_pb STUB_FAIL_GQL="$RL" -- $cmd
    assert_eq "${S}${cmd}, rate limit: exit 2" "2" "$RC"
    assert_contains "${S}${cmd}, rate limit: gh message passed through" "$ERR" "$RL"
    assert_not_contains "${S}${cmd}, rate limit: not reported as not found" "$ERR" "not found"
    assert_eq "${S}${cmd}, rate limit: stderr is valid JSON" "ok" \
        "$(python3 -c 'import json,sys; json.loads(sys.argv[1]); print("ok")' "$ERR" 2>&1)"
done

NF="GraphQL: Could not resolve to an issue or pull request with the number of 99999. (repository.issueOrPullRequest)"
run_pb STUB_FAIL_GQL="$NF" -- board status 99999
assert_eq "${S}nonexistent issue: exit 1 (not a backend failure)" "1" "$RC"
assert_eq "${S}nonexistent issue: one error line" '{"error": "Issue #99999 not found on board"}' "$ERR"

run_pb STUB_GQL_GARBAGE=1 -- board status 7
assert_eq "${S}unparseable gh answer: exit 2" "2" "$RC"
assert_not_contains "${S}unparseable gh answer: not reported as not found" "$ERR" "not found"

conf
run_pb STUB_FAIL_FIELDS="HTTP 401: Bad credentials" -- board move 7 testing
assert_eq "${S}field-list failure: exit 2, no lookup" "2|project field-list 9 --owner acme --format json --limit 100" "${RC}|${CALLS}"

conf 'CC_STATUS_TESTING_ID="OPT_STALE"'
run_pb STUB_FAIL_EDIT='GraphQL: The single select option Id does not belong to the field' -- board move 7 testing
assert_eq "${S}edit failure: exit 2" "2" "$RC"
assert_contains "${S}edit failure: gh message" "$ERR" "does not belong to the field"
assert_contains "${S}edit failure: points to setup.sh --check" "$ERR" "Check with setup.sh --check, fix with setup.sh --sync"
run_pb STUB_FAIL_GQL="HTTP 502: Bad Gateway" -- board move 7 testing
assert_eq "${S}lookup failure: exit 2" "2" "$RC"
assert_not_contains "${S}lookup failure: no stale-ID hint" "$ERR" "stale board IDs"

# ---- Status ----
run_pb -- board status 7
assert_eq "${S}status: exit 0, one call" "0|graphql item 7" "${RC}|${CALLS}"
assert_eq "${S}status: this board's item" \
    "In Progress|ITEM_7|Sprint 4|['ann']|https://github.com/acme/app/issues/7" \
    "$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print("|".join(str(d[k]) for k in ("status","item_id","sprint","assignees","url")))' "$OUT" 2>&1)"
key_of() { python3 -c 'import json,sys; print(json.loads(sys.argv[1])["status_key"])' "$1" 2>&1; }
assert_eq "${S}status: status_key of the column" "progress" "$(key_of "$OUT")"
conf 'CC_GITHUB_STATUS_MAP="testing=QA"'
run_pb -- board status 10
assert_eq "${S}status, renamed column via map: status_key" "0|QA|testing" "${RC}|$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["status"])' "$OUT" 2>&1)|$(key_of "$OUT")"
conf
run_pb -- board status 10
assert_eq "${S}status, column without a key: status_key null" "0|None" "${RC}|$(key_of "$OUT")"
run_pb -- board status 11
assert_eq "${S}status, no status set: Unknown, status_key null" "0|None" "${RC}|$(key_of "$OUT")"
run_pb -- board status 8
assert_eq "${S}status, other board only: exit 1" "1" "$RC"
assert_contains "${S}status, other board only: not found" "$ERR" "not found on board"

# ---- Close ----
run_pb -- issue close 7 --comment "Canceled: duplicate"
assert_eq "${S}cancel: exit 0" "0" "$RC"
assert_eq "${S}cancel: guard lookup, closed as not planned" "graphql item 7
issue close 7 --repo acme/app --comment Canceled: duplicate --reason not planned" "$CALLS"
run_pb -- issue close 7 --comment "Shipped"
assert_eq "${S}close: guard lookup and criteria check, no reason" "graphql item 7
issue view 7 --repo acme/app --json number,title,body,state,labels,assignees,url
issue close 7 --repo acme/app --comment Shipped - Closed via /project-board" "$CALLS"
run_pb -- issue close 9 --comment "Shipped"
assert_eq "${S}close from To Be Tested: refused by the gate, no close" "1|graphql item 9" "${RC}|${CALLS}"
assert_contains "${S}close from To Be Tested: points to approve" "$ERR" "/project-board approve 9"
run_pb STUB_FAIL_GQL="$RL" -- issue close 9 --comment "Shipped"
assert_not_contains "${S}close, rate limit: no close call" "$CALLS" "issue close"
run_pb STUB_FAIL_CLOSE="HTTP 403" -- issue close 7 --comment "Canceled: x"
assert_eq "${S}close failure: exit 2, no success message" "2|" "${RC}|${OUT}"

# ---- Silent failures are gone ----
run_pb STUB_FAIL_COMMENT="HTTP 502" -- issue comment 7 "hello"
assert_eq "${S}comment failure: exit 2, no success message" "2|" "${RC}|${OUT}"

# ---- Labels, blocked ----
run_pb -- issue label 7 --add needs-info
assert_eq "${S}label add" "0|issue edit 7 --repo acme/app --add-label needs-info" "${RC}|${CALLS}"
run_pb -- issue label 7 --add 'say "hi"'
assert_eq "${S}success message with quotes is valid JSON" 'Label say "hi" added to #7' "$(json_get "$OUT" message)"
run_pb -- issue label 7 --add
assert_eq "${S}label add without label: exit 1, no gh call" "1|" "${RC}|${CALLS}"
run_pb -- issue label 7 --remove needs-info
assert_eq "${S}label remove" "0|issue edit 7 --repo acme/app --remove-label needs-info" "${RC}|${CALLS}"
run_pb -- issue label 7 needs-info
assert_eq "${S}label without --add/--remove: exit 1, no gh call" "1|" "${RC}|${CALLS}"
run_pb -- issue edit 7 --body "**Parent**: #100"
assert_eq "${S}edit body" "0|issue edit 7 --repo acme/app --body **Parent**: #100" "${RC}|${CALLS}"
run_pb STUB_FAIL_LABEL="HTTP 502" -- issue edit 7 --body "x"
assert_eq "${S}edit failure: exit 2, no success message" "2|" "${RC}|${OUT}"
run_pb -- issue edit 7 --title "new title"
assert_eq "${S}edit with another flag: exit 1, no gh call" "1|" "${RC}|${CALLS}"
run_pb -- board blocked 7
assert_eq "${S}blocked" "0|issue edit 7 --repo acme/app --add-label blocked" "${RC}|${CALLS}"
run_pb -- board unblock 7
assert_eq "${S}unblock" "0|issue edit 7 --repo acme/app --remove-label blocked" "${RC}|${CALLS}"

# ---- List ----
run_pb -- issue list
assert_eq "${S}issue list without filters (bash 3.2 empty arrays)" \
    "0|issue list --repo acme/app --state open --json number,title,labels,assignees" "${RC}|${CALLS}"
run_pb -- issue list --limit 200 --json number,labels
assert_eq "${S}issue list --limit" "0|issue list --repo acme/app --state open --limit 200 --json number,labels" "${RC}|${CALLS}"
run_pb -- issue list --state closed
assert_eq "${S}closed list keeps its default limit" "0|issue list --repo acme/app --state closed --limit 10 --json number,title,labels,assignees" "${RC}|${CALLS}"
run_pb -- issue list --limit 2x
assert_eq "${S}issue list --limit not a number: exit 1, no gh call" "1|" "${RC}|${CALLS}"
run_pb -- branch create 7 fix login-bug
assert_eq "${S}existing branch: name only, valid JSON" "fix/7-old|False|main" \
    "$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print("%s|%s|%s" % (d["branch"], d["created"], d["base"]))' "$OUT" 2>&1)"
run_pb -- board list --sprint "Sprint 4"
assert_eq "${S}board list --sprint: filtered" "0|[(7, 'In Progress', 'Sprint 4')]" \
    "${RC}|$(python3 -c 'import json,sys; print([(i["number"],i["status"],i["sprint"]) for i in json.loads(sys.argv[1])])' "$OUT" 2>&1)"
run_pb -- board list --sprint
assert_eq "${S}board list --sprint without title: exit 1, no gh call" "1|" "${RC}|${CALLS}"
# Sprints: the owner is a user or an organization (#472)
local kind
for kind in User Organization; do
    run_pb STUB_OWNER="$kind" -- sprint list
    assert_eq "${S}sprint list, owner is $kind" "0|Sprint 4" \
        "${RC}|$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])[0]["title"])' "$OUT" 2>&1)"
    conf 'CC_SPRINT_FIELD_ID="SPRINT_1"'
    run_pb STUB_OWNER="$kind" -- sprint assign "Sprint 4" 7
    assert_eq "${S}sprint assign, owner is $kind" "0|#7: assigned to Sprint 4" "${RC}|${OUT}"
    conf
done
run_pb STUB_FAIL_OWNER=1 -- sprint list
assert_eq "${S}sprint list, owner lookup fails: exit 2, no query" "2||api users/acme --jq .type" "${RC}|${OUT}|${CALLS}"
assert_contains "${S}sprint list, owner lookup fails: gh message shown" "$ERR" "Not Found (HTTP 404)"
run_pb -- board list
assert_eq "${S}board list: all items" "[7, 9]" \
    "$(python3 -c 'import json,sys; print([i["number"] for i in json.loads(sys.argv[1])])' "$OUT" 2>&1)"
}

run_check_cases() {
local S="$1"
CHECK_CALLS='project view 9 --owner acme --format json
project field-list 9 --owner acme --format json --limit 100
label list --repo acme/app --json name --limit 1000
workflow list --repo acme/app --all --limit 500 --json name,path,state'
IDS='CC_STATUS_ROADMAP_ID="OPT_ROADMAP"
CC_STATUS_BACKLOG_ID="OPT_BACKLOG"
CC_STATUS_TODO_ID="OPT_TODO"
CC_STATUS_PROGRESS_ID="OPT_PROGRESS"
CC_STATUS_TESTING_ID="OPT_TESTING"
CC_STATUS_DONE_ID="OPT_DONE"
CC_STATUS_CANCELED_ID="OPT_CANCELED"'
rm -f "${FIX}/labels.created"

# ---- provider check ----
conf "$IDS"
run_pb -- provider check
assert_eq "${S}check clean: exit 0, exact calls" "0|${CHECK_CALLS}" "${RC}|${CALLS}"
assert_eq "${S}check clean: no findings" "" "$(finding_keys "$OUT")"
assert_eq "${S}check clean: ok, live options" "True||7" \
    "$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["ok"], "", len(d["live"]["options"]), sep="|")' "$OUT" 2>&1)"

for c in 'CC_STATUS_DONE_ID="OPT_GONE"|error:CC_STATUS_DONE_ID|option ID not on the board' \
         'CC_STATUS_DONE_ID="OPT_TODO"|error:CC_STATUS_DONE_ID|points to column '"'"'Todo'"'"', expected '"'"'Done'"'" \
         'CC_STATUS_FIELD_ID="FIELD_X"|error:CC_STATUS_FIELD_ID|Status field ID does not match' \
         'CC_PROJECT_ID="PROJ_OLD"|error:CC_PROJECT_ID|project ID does not match'; do
    IFS='|' read -r line key msg <<< "$c"
    conf "$IDS
$line"
    run_pb -- provider check
    assert_eq "${S}drift ${line}: exit 1, one finding" "1|${key}" "${RC}|$(finding_keys "$OUT")"
    assert_contains "${S}drift ${line}: message" "$OUT" "$msg"
done

conf "$IDS"
run_pb STUB_LABELS=labels-noblocked.txt -- provider check
assert_eq "${S}missing label: exit 1, finding" "1|error:label:blocked" "${RC}|$(finding_keys "$OUT")"
run_pb STUB_WF=wf-disabled.json -- provider check
assert_eq "${S}disabled workflow: exit 1, finding" "1|error:workflow:project-board-automation.yml" "${RC}|$(finding_keys "$OUT")"
assert_contains "${S}disabled workflow: enable hint" "$OUT" "gh workflow enable project-board-automation.yml"
run_pb STUB_WF=wf-reconcile-disabled.json -- provider check
assert_eq "${S}disabled reconcile workflow: exit 1, finding" "1|error:workflow:project-board-reconcile.yml" "${RC}|$(finding_keys "$OUT")"
run_pb STUB_LABELS=labels-case.txt -- provider check
assert_eq "${S}labels in other case: no finding" "0|" "${RC}|$(finding_keys "$OUT")"
run_pb STUB_FAIL_LABELS="HTTP 502" -- provider check
assert_eq "${S}label list fails: exit 2, stops there" "2|label list --repo acme/app --json name --limit 1000" "${RC}|$(tail -1 <<< "$CALLS")"
run_pb STUB_FIELDS=fields-nostatus.json -- provider check
assert_eq "${S}no Status field: error" "1" "$RC"
assert_contains "${S}no Status field: message" "$OUT" "the board has no Status field"
run_pb STUB_WF=wf-missing.json -- provider check
assert_eq "${S}workflow not installed: info only, exit 0" "0|info:workflow:project-board-automation.yml" "${RC}|$(finding_keys "$OUT")"
run_pb STUB_FAIL_WF="HTTP 403: Resource not accessible" -- provider check
assert_eq "${S}workflow list fails: warning, exit 0" "0|warn:workflows" "${RC}|$(finding_keys "$OUT")"
conf
run_pb STUB_FIELDS=fields-renamed.json -- provider check
assert_eq "${S}renamed column, no map, no IDs: warning only" "0|warn:CC_STATUS_TESTING_ID" "${RC}|$(finding_keys "$OUT")"
conf 'CC_GITHUB_STATUS_MAP="testing=QA"'
run_pb STUB_FIELDS=fields-renamed.json -- provider check
assert_eq "${S}renamed column with map: live option" "0|OPT_QA" \
    "${RC}|$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["live"]["options"]["testing"])' "$OUT" 2>&1)"
conf 'CC_BOARD_PROVIDER="github"'
run_pb -- provider check
assert_eq "${S}old provider key: info finding" "0|info:CC_BOARD_PROVIDER" "${RC}|$(finding_keys "$OUT")"
run_pb STUB_FAIL_VIEW="GraphQL: API rate limit exceeded" -- provider check
assert_eq "${S}check, gh failure: exit 2, stops" "2|project view 9 --owner acme --format json" "${RC}|${CALLS}"
printf 'CC_GITHUB_OWNER="acme"\nCC_GITHUB_REPO="acme/app"\nCC_PROJECT_NUMBER="9"\n' > "${PROJ}/cognitive-core.conf"
run_pb -- provider check
assert_eq "${S}check without project and field IDs: runs, reports both" "1|error:CC_PROJECT_ID error:CC_STATUS_FIELD_ID" "${RC}|$(finding_keys "$OUT")"

printf 'CC_PROJECT_BOARD_PROVIDER="jira"\nCC_JIRA_URL="https://x"\nCC_JIRA_PROJECT="X"\nCC_JIRA_TOKEN="t"\n' > "${PROJ}/cognitive-core.conf"
RC=0; env -i PATH="${STUB}:${PATH}" HOME="$WORK" PROJECT_DIR="$PROJ" "$SHELL_UNDER_TEST" "${PB}/providers/jira.sh" provider check >/dev/null 2>&1 || RC=$?
assert_eq "${S}jira provider check: not supported (exit 3)" "3" "$RC"

# ---- setup.sh usage ----
run_setup -- -h
assert_eq "${S}setup -h: exit 0, usage" "0|3" "${RC}|$(grep -c 'setup.sh' <<< "$OUT")"
for a in "" "--chek x" "acme"; do
    # shellcheck disable=SC2086
    run_setup -- $a
    assert_eq "${S}setup '${a}': exit 1, no gh call" "1|" "${RC}|${CALLS}"
done
run_setup -- --sync acme app
assert_eq "${S}setup --sync with 2 args: exit 1, no gh call" "1|" "${RC}|${CALLS}"

# ---- setup.sh --check ----
conf "$IDS"
run_setup -- --check
assert_eq "${S}setup --check clean" "0|Board check: OK" "${RC}|${OUT}"
conf "$IDS
CC_STATUS_DONE_ID=\"OPT_GONE\""
run_setup -- --check
assert_eq "${S}setup --check drift: exit 1" "1" "$RC"
assert_contains "${S}setup --check drift: readable line" "$OUT" "[error] CC_STATUS_DONE_ID: option ID not on the board (conf: OPT_GONE, board: OPT_DONE)"
run_setup STUB_FAIL_VIEW="HTTP 401" -- --check
assert_eq "${S}setup --check gh failure: exit 2, no report" "2|" "${RC}|${OUT}"
printf 'CC_GITHUB_OWNER="acme"\nCC_GITHUB_REPO="acme/app"\n' > "${PROJ}/cognitive-core.conf"
run_setup -- --check
assert_eq "${S}setup --check config error: exit 1, no report" "1|" "${RC}|${OUT}"
assert_contains "${S}setup --check config error: provider message" "$ERR" "Missing GitHub config: CC_PROJECT_NUMBER"
assert_not_contains "${S}setup --check config error: no traceback" "$ERR" "Traceback"
printf 'CC_PROJECT_BOARD_PROVIDER="jira"\nCC_JIRA_URL="https://x"\nCC_JIRA_PROJECT="X"\nCC_JIRA_TOKEN="t"\n' > "${PROJ}/cognitive-core.conf"
run_setup -- --check
assert_eq "${S}setup --check, jira: not supported (exit 3)" "3|" "${RC}|${OUT}"
rm -f "${PROJ}/cognitive-core.conf"
run_setup -- --check
assert_eq "${S}setup --check without conf: exit 1, no gh call" "1|" "${RC}|${CALLS}"
assert_contains "${S}setup --check without conf: message" "$ERR" "cognitive-core.conf not found"
mkdir -p "${PROJ}/.claude"
printf '%s\n%s\n' "$BASE_CONF" "$IDS" > "${PROJ}/.claude/cognitive-core.conf"
run_setup -- --check
assert_eq "${S}setup --check, conf in .claude/" "0|Board check: OK" "${RC}|${OUT}"
rm -f "${PROJ}/.claude/cognitive-core.conf"

# ---- setup.sh --sync ----
printf '# my project\n%s\nCC_PROJECT_ID_OLD="x"\nCC_STATUS_DONE_ID="OPT_GONE"   \nCC_OTHER="keep me"\n  export CC_STATUS_DONE_ID="OPT_OLD"\n' "$BASE_CONF" > "${PROJ}/cognitive-core.conf"
cat > "${WORK}/expected.conf" << 'EOF'
# my project
CC_GITHUB_OWNER="acme"
CC_GITHUB_REPO="acme/app"
CC_PROJECT_NUMBER="9"
CC_PROJECT_ID="PROJ_1"
CC_STATUS_FIELD_ID="FIELD_1"
CC_PROJECT_ID_OLD="x"
CC_STATUS_DONE_ID="OPT_DONE"
CC_OTHER="keep me"

# project-board (setup.sh --sync)
CC_STATUS_ROADMAP_ID="OPT_ROADMAP"
CC_STATUS_BACKLOG_ID="OPT_BACKLOG"
CC_STATUS_TODO_ID="OPT_TODO"
CC_STATUS_PROGRESS_ID="OPT_PROGRESS"
CC_STATUS_TESTING_ID="OPT_TESTING"
CC_STATUS_CANCELED_ID="OPT_CANCELED"
EOF
chmod 664 "${PROJ}/cognitive-core.conf"   # 664: a plain cp under umask 022 would give 644
cp -p "${PROJ}/cognitive-core.conf" "${WORK}/before.conf"
rm -f "${PROJ}/cognitive-core.conf.bak" "${FIX}/labels.created"
run_setup STUB_LABELS=labels-noblocked.txt -- --sync
assert_eq "${S}sync: exit 0 after repair" "0" "$RC"
assert_eq "${S}sync: creates only the missing label" \
    "label create blocked --repo acme/app --color B60205 --description Blocked by impediment" "$(grep '^label create' <<< "$CALLS")"
assert_eq "${S}sync: conf is exactly the expected one (in place, duplicates and export line replaced, prefix key kept)" "same" \
    "$(cmp -s "${WORK}/expected.conf" "${PROJ}/cognitive-core.conf" && echo same || diff "${WORK}/expected.conf" "${PROJ}/cognitive-core.conf")"
assert_eq "${S}sync: backup is the old conf" "same" "$(cmp -s "${WORK}/before.conf" "${PROJ}/cognitive-core.conf.bak" && echo same || echo differs)"
assert_eq "${S}sync: permissions kept (conf, backup)" "-rw-rw-r--|-rw-rw-r--" \
    "$(ls -l "${PROJ}/cognitive-core.conf" | cut -c1-10)|$(ls -l "${PROJ}/cognitive-core.conf.bak" | cut -c1-10)"
assert_contains "${S}sync: final check report" "$OUT" "Board check: OK"
assert_eq "${S}sync: no temp file left" "" "$(find "$PROJ" -name '*.sync.*')"

cp "${PROJ}/cognitive-core.conf.bak" "${WORK}/bak1"
run_setup STUB_LABELS=labels-noblocked.txt -- --sync
assert_eq "${S}sync again: exit 0, no label create, no write" "0||" \
    "${RC}|$(grep '^label create' <<< "$CALLS" || true)|$(grep 'Updated' <<< "$OUT" || true)"
assert_eq "${S}sync again: conf and backup untouched" "same|same" \
    "$(cmp -s "${WORK}/expected.conf" "${PROJ}/cognitive-core.conf" && echo same)|$(cmp -s "${WORK}/bak1" "${PROJ}/cognitive-core.conf.bak" && echo same)"

printf '%s\n%s' "$BASE_CONF" "$IDS" > "${PROJ}/cognitive-core.conf"
rm -f "${PROJ}/cognitive-core.conf.bak"
run_setup -- --sync
assert_eq "${S}sync, conf without final newline: no write, no backup" "0||no" \
    "${RC}|$(grep 'Updated' <<< "$OUT" || true)|$([ -e "${PROJ}/cognitive-core.conf.bak" ] && echo yes || echo no)"

conf
cp "${PROJ}/cognitive-core.conf" "${WORK}/before.conf"
rm -f "${WORK}/marker"
sed "s|\"OPT_DONE\"|\"OPT\$(touch ${WORK}/marker)\"|" "${FIX}/fields.json" > "${FIX}/fields-unsafe.json"
run_setup STUB_FIELDS=fields-unsafe.json -- --sync
assert_eq "${S}sync, unsafe live ID: refused, exit 1" "1" "$RC"
assert_contains "${S}sync, unsafe live ID: message" "$ERR" "Refusing to write CC_STATUS_DONE_ID"
assert_eq "${S}sync, unsafe live ID: conf unchanged, nothing executed" "same|no" \
    "$(cmp -s "${WORK}/before.conf" "${PROJ}/cognitive-core.conf" && echo same)|$([ -e "${WORK}/marker" ] && echo yes || echo no)"

conf
cp "${PROJ}/cognitive-core.conf" "${WORK}/before.conf"
rm -f "${FIX}/labels.created"
run_setup STUB_LABELS=labels-noblocked.txt STUB_FAIL_LABEL_CREATE="HTTP 403" -- --sync
assert_eq "${S}sync, label create fails: exit 2, conf unchanged" "2|same" \
    "${RC}|$(cmp -s "${WORK}/before.conf" "${PROJ}/cognitive-core.conf" && echo same)"

printf 'CC_PROJECT_BOARD_PROVIDER="github"\nCC_GITHUB_OWNER="other"\nCC_GITHUB_REPO="other/web"\nCC_PROJECT_NUMBER="3"\n' > "${PROJ}/cognitive-core.conf"
run_setup -- --sync acme app 9
assert_eq "${S}sync owner repo number over another board: exit 0, reads the new board" "0" "$RC"
assert_eq "${S}sync owner repo number: address and its IDs written" 'CC_GITHUB_OWNER="acme"|CC_GITHUB_REPO="acme/app"|CC_PROJECT_NUMBER="9"|CC_PROJECT_ID="PROJ_1"' \
    "$(grep -E '^CC_(GITHUB_OWNER|GITHUB_REPO|PROJECT_NUMBER|PROJECT_ID)=' "${PROJ}/cognitive-core.conf" | tr '\n' '|' | sed 's/|$//')"

mkdir -p "${PROJ}/real"
printf '%s\n' "$BASE_CONF" > "${PROJ}/real/cc.conf"
rm -f "${PROJ}/cognitive-core.conf"
ln -s real/cc.conf "${PROJ}/cognitive-core.conf"
run_setup -- --sync
assert_eq "${S}sync, symlinked conf: link kept, target updated, backup next to target" "0|link|7|yes" \
    "${RC}|$([ -L "${PROJ}/cognitive-core.conf" ] && echo link)|$(grep -cE '^CC_STATUS_[A-Z]+_ID="OPT_' "${PROJ}/real/cc.conf")|$([ -e "${PROJ}/real/cc.conf.bak" ] && echo yes)"
rm -f "${PROJ}/cognitive-core.conf"

if [ "$(id -u)" != "0" ]; then
    conf
    cp "${PROJ}/cognitive-core.conf" "${WORK}/before.conf"
    chmod 555 "$PROJ"
    run_setup -- --sync
    chmod 755 "$PROJ"
    assert_eq "${S}sync, conf directory read-only: exit 1, conf unchanged" "1|same" \
        "${RC}|$(cmp -s "${WORK}/before.conf" "${PROJ}/cognitive-core.conf" && echo same)"
fi

conf
run_setup STUB_FAIL_VIEW="HTTP 502" -- --sync
assert_eq "${S}sync, gh failure: exit 2, no label create" "2|" "${RC}|$(grep '^label create' <<< "$CALLS" || true)"
rm -f "${FIX}/labels.created"
}

run_approve_cases() {
local S="$1"
EDIT9='project item-edit --id ITEM_9 --project-id PROJ_1 --field-id FIELD_1 --single-select-option-id OPT_DONE'
PRE='graphql item 9
issue view 9 --repo acme/app --json state,assignees,comments,labels
api user --jq .login + " " + .type
label list --repo acme/app --json name --limit 1000'
conf 'CC_STATUS_DONE_ID="OPT_DONE"'
rm -f "${FIX}/labels.created"

run_pb -- board approve 9 --comment "verified on staging"
assert_eq "${S}approve: exit 0, label -> close -> Done in this order" "0|${PRE}
issue edit 9 --repo acme/app --add-label approved
issue close 9 --repo acme/app --comment Approved by @peter: verified on staging
${EDIT9}" "${RC}|${CALLS}"
assert_eq "${S}approve: message" "Issue #9 approved by @peter, closed and moved to Done" "$(json_get "$OUT" message)"

run_pb -- board approve 7
assert_eq "${S}approve outside To Be Tested: refused, one lookup only" "1|graphql item 7" "${RC}|${CALLS}"
assert_contains "${S}approve outside To Be Tested: message" "$ERR" "status is 'In Progress', expected 'To Be Tested'"

for u in "ci-bot[bot] Bot" "renovate Bot" "github-actions[bot] User"; do
    run_pb STUB_USER="$u" -- board approve 9
    assert_eq "${S}approve by bot '${u%% *}': refused before any change" "1|" "${RC}|$(grep -E '^(issue (edit|close|comment)|project item-edit|label create)' <<< "$CALLS" || true)"
    assert_contains "${S}approve by bot '${u%% *}': message" "$ERR" "is a bot"
done
run_pb STUB_USER="" -- board approve 9
assert_eq "${S}approver lookup empty: exit 2, no change" "2|" "${RC}|$(grep -E '^(issue (edit|close)|project item-edit)' <<< "$CALLS" || true)"
run_pb -- board approve 8
assert_eq "${S}approve, not on this board: refused, one lookup" "1|graphql item 8" "${RC}|${CALLS}"
run_pb -- board approve "9;x"
assert_eq "${S}approve, invalid number: refused, no gh call" "1|" "${RC}|${CALLS}"
run_pb -- board approve 9 --comment 'checked "staging" ok'
assert_contains "${S}approve comment with quotes passed intact" "$CALLS" 'Approved by @peter: checked "staging" ok'
run_pb STUB_LABELS=labels-case.txt -- board approve 9
assert_eq "${S}label in other case: not created again" "0|" "${RC}|$(grep '^label create' <<< "$CALLS" || true)"

run_pb STUB_ISSUE=approve-nocomments.json -- board approve 9
assert_eq "${S}approve without comments: refused, no change" "1|" "${RC}|$(grep -E '^(issue (edit|close)|project item-edit)' <<< "$CALLS" || true)"
assert_contains "${S}approve without comments: message" "$ERR" "no verification evidence found"
run_pb STUB_ISSUE=approve-noverif.json -- board approve 9
assert_eq "${S}approve without verification comment: warns, proceeds" "0" "$RC"
assert_eq "${S}approve without verification comment: warning" \
    'No "## Acceptance Criteria Verification" comment found; approving on the existing comments' "$(json_get "$ERR" warning)"

run_pb STUB_ISSUE=approve-bare.json -- board approve 9
assert_eq "${S}approve, no assignee and no verification comment: proceeds" "0" "$RC"

# Different approver (SOX)
conf 'CC_STATUS_DONE_ID="OPT_DONE"
CC_REQUIRE_DIFFERENT_APPROVER="true"'
run_pb STUB_USER="ann User" -- board approve 9
assert_eq "${S}SOX: assignee refused" "1|" "${RC}|$(grep -E '^issue (edit|close)' <<< "$CALLS" || true)"
assert_contains "${S}SOX: assignee message" "$ERR" "@ann is the assignee"
run_pb STUB_USER="bob User" -- board approve 9
assert_eq "${S}SOX: verifier refused" "1|" "${RC}|$(grep -E '^issue (edit|close)' <<< "$CALLS" || true)"
assert_contains "${S}SOX: verifier message" "$ERR" "@bob posted the verification"
run_pb STUB_USER="carol User" -- board approve 9
assert_eq "${S}SOX: another person approves" "0" "$RC"
run_pb STUB_ISSUE=approve-two-verif.json STUB_USER="dave User" -- board approve 9
assert_eq "${S}SOX: latest verifier (heading not on the first line) refused" "1" "$RC"
run_pb STUB_ISSUE=approve-two-verif.json STUB_USER="bob User" -- board approve 9
assert_eq "${S}SOX: earlier verifier may approve" "0" "$RC"
run_pb STUB_ISSUE=approve-two-assignees.json STUB_USER="eve User" -- board approve 9
assert_eq "${S}SOX: second assignee refused" "1" "$RC"
run_pb STUB_ISSUE=approve-mention.json STUB_USER="bob User" -- board approve 9
assert_eq "${S}SOX: a mention of the heading is no verification" "0" "$RC"
conf 'CC_STATUS_DONE_ID="OPT_DONE"'
run_pb STUB_USER="ann User" -- board approve 9
assert_eq "${S}no SOX: the assignee may approve" "0" "$RC"

# Label
rm -f "${FIX}/labels.created"
run_pb STUB_LABELS=labels-noapproved.txt -- board approve 9
assert_eq "${S}missing label: created before it is added" "0|label create approved --repo acme/app --color 0075CA --description Closure approved by reviewer
issue edit 9 --repo acme/app --add-label approved" "${RC}|$(grep -E '^(label create|issue edit)' <<< "$CALLS")"
rm -f "${FIX}/labels.created"
run_pb STUB_LABELS=labels-noapproved.txt STUB_FAIL_LABEL_CREATE="HTTP 403" -- board approve 9
assert_eq "${S}label cannot be created: exit 2, never closes" "2|" "${RC}|$(grep -E '^(issue (edit|close)|project item-edit)' <<< "$CALLS" || true)"
run_pb STUB_FAIL_ADD_APPROVED="HTTP 422" -- board approve 9
assert_eq "${S}label cannot be added: exit 2, never closes" "2|" "${RC}|$(grep -E '^(issue close|project item-edit)' <<< "$CALLS" || true)"

# Close failure: label rolled back, no Done
run_pb STUB_FAIL_CLOSE="HTTP 502" -- board approve 9
assert_eq "${S}close fails: exit 2, label removed, no Done" "2|issue edit 9 --repo acme/app --add-label approved
issue close 9 --repo acme/app --comment Approved by @peter.
issue edit 9 --repo acme/app --remove-label approved" "${RC}|$(grep -E '^(issue (edit|close)|project item-edit)' <<< "$CALLS")"
run_pb STUB_FAIL_CLOSE="HTTP 502" STUB_FAIL_LABEL="HTTP 502" -- board approve 9
assert_eq "${S}close and rollback fail: still exit 2" "2" "$RC"
run_pb STUB_ISSUE=approve-labeled.json STUB_FAIL_CLOSE="HTTP 502" -- board approve 9
assert_eq "${S}close fails, label was already there: kept" "2|" "${RC}|$(grep -- '--remove-label' <<< "$CALLS" || true)"

# Already closed in To Be Tested: approval as a comment, then Done
run_pb STUB_ISSUE=approve-closed.json -- board approve 9
assert_eq "${S}already closed: comment instead of close, Done" "0|issue comment 9 --repo acme/app --body Approved by @peter.
${EDIT9}" "${RC}|$(grep -E '^(issue (close|comment)|project item-edit)' <<< "$CALLS")"

# Done without a conf ID: live option
conf
run_pb -- board approve 9
assert_eq "${S}Done from the live board" "0|project field-list 9 --owner acme --format json --limit 100|${EDIT9}" \
    "${RC}|$(grep '^project field-list' <<< "$CALLS")|$(grep item-edit <<< "$CALLS")"
conf 'CC_GITHUB_STATUS_MAP="testing=QA"'
run_pb STUB_FIELDS=fields-qa.json -- board approve 10
assert_eq "${S}renamed testing column (QA): approvable" "0" "$RC"
run_pb STUB_FIELDS=fields-qa.json -- board approve 7
assert_contains "${S}renamed testing column: message names it" "$ERR" "expected 'QA'"
conf 'CC_STATUS_DONE_ID="OPT_DONE"'
run_pb STUB_FAIL_EDIT="GraphQL: something" -- board approve 9
assert_eq "${S}Done fails: exit 2 after the close, label kept" "2|issue close 9 --repo acme/app --comment Approved by @peter.|" \
    "${RC}|$(grep '^issue close' <<< "$CALLS")|$(grep -- '--remove-label' <<< "$CALLS" || true)"
assert_contains "${S}Done fails: says the close succeeded" "$ERR" "approved and closed, but the move to Done failed"
assert_contains "${S}Done fails: points to setup.sh --check" "$ERR" "(if that fails too, check the board IDs with setup.sh --check)"
run_pb STUB_FAIL_USER="HTTP 401: Bad credentials" -- board approve 9
assert_eq "${S}approver lookup fails: exit 2, no change" "2|" "${RC}|$(grep -E '^(issue (edit|close)|project item-edit)' <<< "$CALLS" || true)"

# A labelled issue is closed by board approve only
run_pb STUB_VIEW_LABELS='{"name":"approved"}' -- issue close 7 --comment "done"
assert_eq "${S}close of an approved-labelled issue: refused, no close" "1|" "${RC}|$(grep '^issue close' <<< "$CALLS" || true)"
assert_contains "${S}close of an approved-labelled issue: message" "$ERR" "use board approve 7"
run_pb -- issue reopen 7
assert_eq "${S}reopen: removes the approved label" "0|issue reopen 7 --repo acme/app
issue edit 7 --repo acme/app --remove-label approved" "${RC}|${CALLS}"
run_pb STUB_FAIL_LABEL="label not on issue" -- issue reopen 7
assert_eq "${S}reopen: label removal failure is ignored" "0" "$RC"
run_pb STUB_VIEW_LABELS='{"name":"approved"}' -- issue close 7 --comment "Canceled: dup"
assert_eq "${S}cancel of an approved-labelled issue: allowed" "0" "$RC"
conf
}

# ---- curl stub for jira.sh and youtrack.sh (#476) ----
cat > "${STUB}/curl" << 'STUBEOF'
#!/bin/bash
# Answers only the calls the providers are expected to make; logs "METHOD URL DATA"
method="" url="" data="" fmt="" outfile=""
while [ $# -gt 0 ]; do
    case "$1" in
        -s|-S|-sS) shift ;;
        -X|--request) method="$2"; shift 2 ;;
        -H|--header|--max-time|--connect-timeout) shift 2 ;;
        -w|--write-out) fmt="$2"; shift 2 ;;
        -o|--output) outfile="$2"; shift 2 ;;
        -d|--data|--data-raw|--data-binary) data="$2"; method="${method:-POST}"; shift 2 ;;
        http://*|https://*) url="$1"; shift ;;
        *) echo "UNEXPECTED curl argument: $1" >> "${STUB_ALL}"; exit 99 ;;
    esac
done
method="${method:-GET}"
line="$method $url $data"
printf '%s\n' "${line//$'\n'/\\n}" | tee -a "${STUB_ALL}" >> "${STUB_LOG}"

reply() { # <http code> <body> [curl exit code]
    if [ -n "$outfile" ]; then printf '%s' "$2" > "$outfile"; else printf '%s' "$2"; fi
    [ -n "$fmt" ] && printf '%b' "${fmt//'%{http_code}'/$1}"
    exit "${3:-0}"
}
fault() { # <status|view>: the injected failure of an issue read, if it applies to this one
    echo x >> "${STUB_LOG}.reads"
    case "${STUB_FAULT_ON:-all}" in
        all) ;;
        second) [ "$(grep -c x "${STUB_LOG}.reads")" -ge 2 ] || return 0 ;;
        *) [ "${STUB_FAULT_ON}" = "$1" ] || return 0 ;;
    esac
    case "${STUB_FAULT:-}" in
        "") return 0 ;;
        503|401) reply "$STUB_FAULT" '{"errorMessages":["refused"]}' ;;
        302) reply 302 '<html>moved</html>' ;;
        exit7) reply 000 '' 7 ;;
        000) reply 000 '' ;;
        empty) reply 200 '' ;;
        notjson) reply 200 '<html>busy</html>' ;;
        list) reply 200 '[{"a":1}]' ;;
        nokeys) reply 200 '{"errorMessages":["x"]}' ;;
    esac
}
TR='{"transitions":[{"id":"11","to":{"name":"To Do"}},{"id":"31","to":{"name":"Done"}},{"id":"41","to":{"name":"Canceled"}},{"id":"51","to":{"name":"Abandoned"}}]}'
J="https://jira.test/rest/api/3"
Y="https://yt.test/api"
case "$method $url" in
    "GET $J/issue/X-"[0-9]"/transitions") reply 200 "${STUB_TRANSITIONS:-$TR}" ;;
    "GET $J/issue/X-"[0-9]"?fields="*)
        kind=status; case "$url" in *description*) kind=view ;; esac
        fault "$kind"
        reply 200 "{\"id\":\"1\",\"key\":\"X-7\",\"fields\":{\"status\":{\"name\":\"${STUB_STATE:-In Progress}\",\"statusCategory\":{\"name\":\"x\"}},\"assignee\":null,\"labels\":[${STUB_TAGS:-}],\"description\":${STUB_DESC:-null},\"comment\":{\"comments\":[${STUB_COMMENTS:-}]}}}" ;;
    "POST $J/issue/X-"[0-9]"/comment") reply 201 '{"id":"9"}' ;;
    "POST $J/issue/X-"[0-9]"/transitions"|"PUT $J/issue/X-"[0-9]|"PUT $J/issue/X-"[0-9]"/assignee") reply "${STUB_WRITE_CODE:-204}" '' ;;
    "POST $J/issue") reply 201 '{"key":"X-9","id":"1"}' ;;
    "GET $Y/issues/X-"[0-9]"?fields="*)
        fault view
        reply 200 "{\"idReadable\":\"X-7\",\"description\":${STUB_DESC:-null},\"tags\":[${STUB_TAGS:-}],\"customFields\":[{\"name\":\"State\",\"value\":{\"name\":\"${STUB_STATE:-In Progress}\"}},{\"name\":\"Assignee\",\"value\":null}]}" ;;
    "POST $Y/issues/X-"[0-9]|"POST $Y/issues/X-"[0-9]"/comments"|"POST $Y/issues/X-"[0-9]"/tags?"*) reply "${STUB_WRITE_CODE:-200}" '{}' ;;
    "POST $Y/issues?"*) reply 200 '{"idReadable":"X-9","id":"1"}' ;;
    *) echo "UNEXPECTED: $line" >> "${STUB_ALL}"; exit 99 ;;
esac
STUBEOF
chmod +x "${STUB}/curl"
mkdir -p "${WORK}/cwd"
mk_item 12 PROJ_1 "Weird Column"

# run_prov <github|jira|youtrack> [VAR=value ...] -- <provider args>
# Like run_pb; also sets WRITES (calls that change the backend). The cwd is not PROJECT_DIR.
run_prov() {
    local p="$1"; shift
    local -a envs=()
    while [ "$1" != "--" ]; do envs+=("$1"); shift; done
    shift
    : > "${WORK}/log"; rm -f "${WORK}/log.reads"
    (cd "${WORK}/cwd" && env -i PATH="${STUB}:${PATH}" HOME="$WORK" TMPDIR="${TMPDIR:-/tmp}" \
        STUB_LOG="${WORK}/log" STUB_ALL="${WORK}/all.log" STUB_FIX="$FIX" PROJECT_DIR="$PROJ" \
        ${envs[@]+"${envs[@]}"} "$SHELL_UNDER_TEST" "${PB}/providers/${p}.sh" "$@") \
        > "${WORK}/out" 2> "${WORK}/err" && RC=0 || RC=$?
    OUT=$(cat "${WORK}/out")
    ERR=$(cat "${WORK}/err")
    CALLS=$(cat "${WORK}/log")
    WRITES=$(grep -E '^(POST|PUT|PATCH|DELETE) |^issue (close|create|edit|comment|reopen) |^project item-edit |^label create |^api graphql .*mutation' "${WORK}/log" || true)
}
# pconf <provider> [extra conf lines]; sets N (an issue of that provider)
pconf() {
    case "$1" in
        github) conf "${2:-}"; N=7 ;;
        jira) printf 'CC_JIRA_URL="https://jira.test"\nCC_JIRA_PROJECT="X"\nCC_JIRA_TOKEN="t"\n%s\n' "${2:-}" > "${PROJ}/cognitive-core.conf"; N=X-7 ;;
        youtrack) printf 'CC_YOUTRACK_URL="https://yt.test"\nCC_YOUTRACK_PROJECT="X"\nCC_YOUTRACK_TOKEN="t"\n%s\n' "${2:-}" > "${PROJ}/cognitive-core.conf"; N=X-7 ;;
    esac
}
closed() { if [ -n "$WRITES" ]; then echo "${RC}|written"; else echo "${RC}|no write"; fi; }
hint() { case "$ERR" in *"$1"*) echo yes ;; *) echo no ;; esac; }

run_guard_cases() {
local S="$1" p mode on m L cmd col name fault reads nested

# ---- 1. A close that cannot check refuses (exit 2, nothing written) ----
for p in jira youtrack; do
    pconf "$p"
    run_prov "$p" -- issue close "$N" --comment "done"
    assert_eq "${S}${p}: readable open issue closes" "0|written" "$(closed)"
    reads=$(grep -cE '^GET [^ ]*/issues?/X-7\?' <<< "$CALLS" || true)
    assert_eq "${S}${p}: the guard reads the issue twice (status, content)" "2" "$reads"
    if [ "$p" = jira ]; then on="all status view"; else on="all second"; fi
    for m in $on; do
        for mode in 503 401 302 exit7 000 empty notjson list nokeys; do
            run_prov "$p" STUB_FAULT="$mode" STUB_FAULT_ON="$m" -- issue close "$N" --comment "done"
            assert_eq "${S}${p}: close, ${m} read ${mode}: exit 2, no write" "2|no write" "$(closed)"
        done
    done
done
pconf github
for fault in 'STUB_FAIL_GQL=HTTP 503' 'STUB_GQL_RAW=' 'STUB_GQL_RAW=<html>' 'STUB_GQL_RAW=[1]' \
             'STUB_GQL_RAW={}' 'STUB_GQL_RAW={"data":null}' 'STUB_GQL_RAW={"data":{"repository":null}}' \
             'STUB_GQL_RAW={"data":{"repository":{"issueOrPullRequest":{"projectItems":null}}}}' \
             'STUB_GQL_RAW={"data":{"repository":{"issueOrPullRequest":{"projectItems":{"nodes":[null]}}}}}' \
             'STUB_GQL_RAW={"data":{"repository":{"issueOrPullRequest":{"assignees":{"nodes":[]},"projectItems":{"nodes":[{"project":{"id":"PROJ_1"},"status":{"name":"To Be Tested"}}]}}}}}' \
             'STUB_VIEW_RAW={"body":["- [ ] a"]}' 'STUB_VIEW_RAW={"body":"x","labels":"approved"}' \
             'STUB_FAIL_ISSUE_VIEW=HTTP 503' 'STUB_VIEW_RAW=' 'STUB_VIEW_RAW=<html>' 'STUB_VIEW_RAW=[{"a":1}]' \
             'STUB_VIEW_RAW={"message":"x"}'; do
    run_prov github "$fault" -- issue close 7 --comment "done"
    assert_eq "${S}github: close, ${fault}: exit 2, no write" "2|no write" "$(closed)"
done

# ---- 2. GitHub issue that is not on the board ----
run_prov github -- issue close 8 --comment "done"
assert_eq "${S}github, not on board: closes" "0|written" "$(closed)"
assert_eq "${S}github, not on board: warns on stderr" "yes" "$(hint warning)"
run_prov github STUB_VIEW_RAW='{"body":"- [x] a\n- [ ] b"}' -- issue close 8 --comment "done"
assert_eq "${S}github, not on board, open box: refused" "1|no write" "$(closed)"
run_prov github STUB_VIEW_LABELS='{"name":"approved"}' -- issue close 8 --comment "done"
assert_eq "${S}github, not on board, approved label: refused" "1|no write" "$(closed)"
for m in '{"body":""}' '{"body":null}'; do
    run_prov github STUB_VIEW_RAW="$m" -- issue close 8 --comment "done"
    assert_eq "${S}github, body ${m}: closes" "0|written" "$(closed)"
done

# ---- 3. Testing column without a status map, custom columns, gate off ----
for c in 'jira|In Review|CC_JIRA_STATUS_MAP' 'youtrack|To Verify|CC_YOUTRACK_STATUS_MAP'; do
    IFS='|' read -r p col name <<< "$c"
    for m in '' 'CC_REQUIRE_HUMAN_APPROVAL="true"'; do
        pconf "$p" "$m"
        run_prov "$p" STUB_STATE="$col" -- issue close "$N" --comment "done"
        assert_eq "${S}${p}, '${col}', no map ${m:-(gate unset)}: refused, points to approve" "1|no write|yes" "$(closed)|$(hint approve)"
    done
    pconf "$p" "${name}=\"todo=To Do|testing=QA|done=Done|canceled=Canceled\""
    run_prov "$p" STUB_STATE="QA" -- issue close "$N" --comment "done"
    assert_eq "${S}${p}, mapped testing name: refused" "1|no write|yes" "$(closed)|$(hint approve)"
    run_prov "$p" STUB_STATE="$col" -- issue close "$N" --comment "done"
    assert_eq "${S}${p}, map set, default name '${col}': closes" "0|written" "$(closed)"
    pconf "$p"
    run_prov "$p" STUB_STATE="Weird Column" -- issue close "$N" --comment "done"
    assert_eq "${S}${p}, unknown column: closes with a warning" "0|written|yes" "$(closed)|$(hint warning)"
    pconf "$p" 'CC_REQUIRE_HUMAN_APPROVAL="false"'
    run_prov "$p" STUB_STATE="$col" -- issue close "$N" --comment "done"
    assert_eq "${S}${p}, gate off, '${col}': closes" "0|written" "$(closed)"
done
pconf github
run_prov github -- issue close 12 --comment "done"
assert_eq "${S}github, unknown column: closes with a warning" "0|written|yes" "$(closed)|$(hint warning)"

# ---- 4. Acceptance criteria in a Jira ADF description ----
task() { printf '{"type":"taskItem","attrs":{"state":"%s"},"content":[{"type":"text","text":"a"}]}' "$1"; }
adf() { printf '{"type":"doc","version":1,"content":[{"type":"taskList","content":[%s]}]}' "$1"; }
pconf jira
run_prov jira STUB_DESC="$(adf "$(task DONE),$(task TODO)")" -- issue close X-7 --comment "done"
assert_eq "${S}jira ADF, one TODO: refused" "1|no write|yes" "$(closed)|$(hint '1 of 2 acceptance criteria unchecked')"
# In a variable: bash 3.2 expands the braces inside the nested quotes
nested="$(task DONE),{\"type\":\"taskList\",\"content\":[$(task TODO)]}"
run_prov jira STUB_DESC="$(adf "$nested")" -- issue close X-7 --comment "done"
assert_eq "${S}jira ADF, nested TODO: refused" "1|no write|yes" "$(closed)|$(hint '1 of 2 acceptance criteria unchecked')"
run_prov jira STUB_DESC="$(adf "$(task DONE),$(task DONE)")" -- issue close X-7 --comment "done"
assert_eq "${S}jira ADF, all DONE: closes" "0|written" "$(closed)"
run_prov jira STUB_DESC=null -- issue close X-7 --comment "done"
assert_eq "${S}jira, description null: closes" "0|written" "$(closed)"
run_prov jira STUB_DESC='"- [ ] a\n- [x] b"' -- issue close X-7 --comment "done"
assert_eq "${S}jira, plain string description with open box: refused" "1|no write|yes" "$(closed)|$(hint '1 of 2')"
pconf youtrack
run_prov youtrack STUB_DESC=null -- issue close X-7 --comment "done"
assert_eq "${S}youtrack, description null: closes" "0|written" "$(closed)"

# ---- 5. Cancellation goes to Canceled, never Done ----
local moved
pconf jira
run_prov jira STUB_STATE="In Review" STUB_DESC='"- [ ] a"' -- issue close X-7 --comment "Canceled: x"
moved=$(grep -E '^POST [^ ]*/transitions ' <<< "$CALLS" | grep -oE '"id": *"[0-9]+"' | grep -oE '[0-9]+' || true)
assert_eq "${S}jira cancel (testing, open box): exit 0, only the Canceled transition" "0|41" "${RC}|${moved}"
run_prov jira STUB_STATE="Canceled" STUB_TRANSITIONS='{"transitions":[{"id":"11","to":{"name":"To Do"}}]}' -- board move X-7 canceled
assert_eq "${S}jira: move canceled after cancel is ok" "0|yes|" \
    "${RC}|$(python3 -c 'import json,sys; print("yes" if json.loads(sys.argv[1])["ok"] is True else "no")' "$OUT" 2>/dev/null || echo "<not json>")|${WRITES}"
pconf jira 'CC_JIRA_STATUS_MAP="testing=In Review|done=Done|canceled=Abandoned"'
run_prov jira -- issue close X-7 --comment "Canceled: x"
assert_eq "${S}jira cancel, mapped Canceled name" "0|51" \
    "${RC}|$(grep -E '^POST [^ ]*/transitions ' <<< "$CALLS" | grep -oE '"id": *"[0-9]+"' | grep -oE '[0-9]+' || true)"
pconf youtrack
run_prov youtrack STUB_STATE="To Verify" STUB_DESC='"- [ ] a"' STUB_TAGS='{"name":"approved"}' -- issue close X-7 --comment "Canceled: x"
assert_eq "${S}youtrack cancel: State Canceled, never Done" "0|yes|no" \
    "${RC}|$(grep -qE '^POST .*"name": *"Canceled"' <<< "$CALLS" && echo yes || echo no)|$(grep -qE '^POST .*"name": *"Done"' <<< "$CALLS" && echo yes || echo no)"
run_prov youtrack STUB_STATE="Canceled" -- board move X-7 canceled
assert_eq "${S}youtrack: move canceled after cancel is ok" "0" "$RC"
pconf github
run_prov github STUB_VIEW_RAW='{"body":"- [ ] a"}' -- issue close 9 --comment "Canceled: x"
assert_eq "${S}github cancel from testing: not planned, unchanged" "0|issue close 9 --repo acme/app --comment Canceled: x --reason not planned" "${RC}|${WRITES}"
pconf jira
run_prov jira -- board status X-7
assert_eq "${S}jira status, unassigned" "0|Unassigned" "${RC}|$(json_get "$OUT" assignee)"

# A cancellation that cannot be done leaves nothing behind, no comment either
pconf jira
run_prov jira STUB_TRANSITIONS='{"transitions":[{"id":"31","to":{"name":"Done"}}]}' -- issue close X-7 --comment "Canceled: x"
assert_eq "${S}jira cancel, no way to Canceled: refused, names the setting" "1|no write|yes" "$(closed)|$(hint CC_JIRA_STATUS_MAP)"
for m in '<html>' '[]' '{"transitions":[{"id":"1"}]}'; do
    run_prov jira STUB_TRANSITIONS="$m" -- issue close X-7 --comment "done"
    assert_eq "${S}jira close, transitions ${m}: exit 2, no write" "2|no write" "$(closed)"
done
pconf youtrack
run_prov youtrack STUB_WRITE_CODE=400 -- issue close X-7 --comment "Canceled: x"
assert_eq "${S}youtrack cancel, state refused: exit 1, no comment, names the setting" "1|no|yes" \
    "${RC}|$(grep -q '/comments' <<< "$CALLS" && echo yes || echo no)|$(hint CC_YOUTRACK_STATUS_MAP)"
run_prov youtrack STUB_WRITE_CODE=503 -- issue close X-7 --comment "done"
assert_eq "${S}youtrack close, server error on the write: exit 2" "2" "$RC"

# The guard and board approve agree on what the test column is
pconf jira
run_prov jira STUB_STATE="in review" STUB_COMMENTS='{"id":"1"}' -- board approve X-7
assert_eq "${S}jira approve: column in other upper or lower case" "0|written" "$(closed)"
run_prov jira STUB_FAULT=notjson -- board approve X-7
assert_eq "${S}jira approve, unreadable: exit 2, no write" "2|no write" "$(closed)"
pconf jira 'CC_JIRA_STATUS_MAP="progress=Aktiv|testing=Aktiv|done=Fertig"'
run_prov jira STUB_STATE="Aktiv" -- issue close X-7 --comment "done"
assert_eq "${S}jira, one column for progress and testing: refused" "1|no write|yes" "$(closed)|$(hint approve)"
run_prov jira -- board move X-7 Fertig
assert_eq "${S}jira, gate on, move to Done by its own name: refused" "1|no write|yes" "$(closed)|$(hint 'board approve')"
pconf jira
run_prov jira STUB_WRITE_CODE=503 -- issue assign X-7 ann
assert_eq "${S}jira assign, server error: exit 2, one try" "2|1" "${RC}|$(grep -c '^PUT' <<< "$CALLS" || true)"

run_prov jira STUB_WRITE_CODE=400 -- issue assign X-7 ann
assert_eq "${S}jira assign, refused: tries the name too, exit 1" "1|2" "${RC}|$(grep -c '^PUT' <<< "$CALLS" || true)"
run_prov jira STUB_STATE="In Review" STUB_COMMENTS='{"id":"1"}' STUB_TRANSITIONS='{"transitions":[]}' -- board approve X-7
assert_eq "${S}jira approve, no way to Done: refused, no label" "1|no write" "$(closed)"
run_prov jira STUB_TRANSITIONS='{"transitions":[]}' STUB_FAULT=503 -- board move X-7 todo
assert_eq "${S}jira move, Jira fails on the second look: exit 2" "2|no write" "$(closed)"
# Modules in the project folder are never imported
printf 'raise SystemExit(0)\n' > "${WORK}/cwd/json.py"
for p in github jira youtrack; do
    pconf "$p"
    run_prov "$p" STUB_DESC='"- [ ] a"' STUB_VIEW_RAW='{"body":"- [ ] a"}' -- issue close "$N" --comment "done"
    assert_eq "${S}${p}: a json.py in the project does not weaken the guard" "1|no write|yes" "$(closed)|$(hint '1 of 1')"
done
rm -f "${WORK}/cwd/json.py"

# ---- 6. The approved label is set by board approve only ----
for p in github jira youtrack; do
    pconf "$p"
    for L in approved Approved "bug, approved" '"approved"' 'bug,APPROVED ,x'; do
        run_prov "$p" -- issue label "$N" --add "$L"
        assert_eq "${S}${p}: label --add ${L}: refused" "1|no write|yes" "$(closed)|$(hint 'board approve')"
        run_prov "$p" -- issue create "T" --labels "$L"
        assert_eq "${S}${p}: create --labels ${L}: refused" "1|no write|yes" "$(closed)|$(hint 'board approve')"
    done
    run_prov "$p" -- issue create "T" --labels bug --labels approved
    assert_eq "${S}${p}: create, approved in a second --labels: refused" "1|no write|yes" "$(closed)|$(hint 'board approve')"
    for L in approved-design not-approved bug; do
        run_prov "$p" -- issue label "$N" --add "$L"
        assert_eq "${S}${p}: label --add ${L}: not refused by this rule" "no" "$(hint 'board approve')"
        [ "$p" = github ] && assert_eq "${S}${p}: label --add ${L}: added" "0|written" "$(closed)"
        run_prov "$p" -- issue create "T" --labels "$L"
        assert_eq "${S}${p}: create --labels ${L}: created" "0|written|no" "$(closed)|$(hint 'board approve')"
    done
    run_prov "$p" -- issue create "the approved plan" --body "approved by the team" --labels bug
    assert_eq "${S}${p}: 'approved' in title and body: created" "0|written|no" "$(closed)|$(hint 'board approve')"
    run_prov "$p" -- issue label "$N" --remove approved
    assert_eq "${S}${p}: label --remove approved: not refused by this rule" "no" "$(hint 'board approve')"
    [ "$p" = github ] && assert_eq "${S}${p}: label --remove approved: removed" "0|written" "$(closed)"
    pconf "$p" 'CC_REQUIRE_HUMAN_APPROVAL="false"'
    run_prov "$p" -- issue label "$N" --add approved
    assert_eq "${S}${p}: gate off, label --add approved: not refused" "no" "$(hint 'board approve')"
    run_prov "$p" -- issue create "T" --labels approved
    assert_eq "${S}${p}: gate off, create --labels approved: created" "0|written" "$(closed)"
done

# ---- 7. --force closes and is logged ----
local log other="${WORK}/proj-cc"
mkdir -p "${other}/.cognitive-core"
for p in github jira youtrack; do
    for m in .claude .cognitive-core; do
        rm -rf "${PROJ}/.claude/cognitive-core" "${other}/.claude" "${other}/.cognitive-core/cognitive-core"
        pconf "$p"
        if [ "$m" = .claude ]; then
            mkdir -p "${PROJ}/.claude"; log="${PROJ}/.claude/cognitive-core/security.log"; name="$PROJ"
        else
            cp "${PROJ}/cognitive-core.conf" "${other}/cognitive-core.conf"
            log="${other}/.cognitive-core/cognitive-core/security.log"; name="$other"
        fi
        run_prov "$p" PROJECT_DIR="$name" STUB_FAIL_GQL="HTTP 503" STUB_FAIL_ISSUE_VIEW="HTTP 503" STUB_FAULT=503 -- issue close "$N" --comment "done" --force
        assert_eq "${S}${p}: --force closes although reads fail" "0|written" "$(closed)"
        assert_eq "${S}${p}: --force, one log line in ${m}/" "1" "$(grep -c "closure-guard-force.*${N}" "$log" 2>/dev/null || true)"
    done
    assert_eq "${S}${p}: --force with only .cognitive-core/ creates no .claude/" "no" "$([ -e "${other}/.claude" ] && echo yes || echo no)"
done
rm -rf "${PROJ}/.claude/cognitive-core"
conf
}

# ---- Effective gates: the default branch counts too (#476) ----
# Throwaway repositories: refs/remotes/origin/* are set locally, nothing is fetched
GR="${WORK}/gates"
GHOME="${GR}/home"             # no defaults.conf
DHOME="${GR}/home-defaults"    # a defaults.conf that switches off
HOOK="${ROOT_DIR}/core/hooks/validate-bash.sh"
ON='CC_REQUIRE_HUMAN_APPROVAL="true"'
OFF='CC_REQUIRE_HUMAN_APPROVAL="false"'
mkdir -p "$GHOME" "${DHOME}/.cognitive-core" "${GR}/tmpl"

g() { # <repo> <git args>
    env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE HOME="$GHOME" GIT_CONFIG_NOSYSTEM=1 \
        git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "${@:2}" >/dev/null
}
cf() { mkdir -p "$(dirname "$1")"; printf '%s\n%s\n' "$BASE_CONF" "${2:-}" > "$1"; } # <file> <gate line>
commit_default() { g "$1" add -A; g "$1" commit -qm c; g "$1" update-ref refs/remotes/origin/main HEAD; }
# repo <name> <gate line of the default branch, - = no conf there> [conf path] -> R, on branch feat
repo() {
    R="${GR}/$1"
    cp -R "${GR}/tmpl" "$R"
    if [ "$2" != "-" ]; then cf "${R}/${3:-cognitive-core.conf}" "$2"; commit_default "$R"; fi
    g "$R" checkout -qb feat
}
# rename_default <repo> <branch>: the default branch of origin has another name, origin/HEAD names it
rename_default() {
    g "$1" update-ref "refs/remotes/origin/$2" refs/remotes/origin/main
    g "$1" symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/$2"
    g "$1" update-ref -d refs/remotes/origin/main
}
no_head() { g "$1" symbolic-ref --delete refs/remotes/origin/HEAD; }

printf '%s\n%s\n' "$BASE_CONF" "$OFF" > "${DHOME}/.cognitive-core/defaults.conf"
g "${GR}/tmpl" init -q
g "${GR}/tmpl" symbolic-ref HEAD refs/heads/main
echo x > "${GR}/tmpl/README"
g "${GR}/tmpl" add -A
g "${GR}/tmpl" commit -qm init
g "${GR}/tmpl" clone -q --bare . "${GR}/origin.git"
g "${GR}/tmpl" remote add origin "${GR}/origin.git"
g "${GR}/tmpl" update-ref refs/remotes/origin/main HEAD
g "${GR}/tmpl" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

repo b-off-d-on "$ON";      cf "$R/cognitive-core.conf" "$OFF"
repo b-off-d-unset "";      cf "$R/cognitive-core.conf" "$OFF"
repo b-on-d-off "$OFF";     cf "$R/cognitive-core.conf" "$ON"
repo both-off "$OFF"
repo committed -;           cf "$R/cognitive-core.conf" "$OFF"; g "$R" add -A; g "$R" commit -qm c
repo staged -;              cf "$R/cognitive-core.conf" "$OFF"; g "$R" add -A
repo cached -;              cf "$R/cognitive-core.conf" "$OFF"; g "$R" add -A; g "$R" commit -qm c
g "$R" rm -q --cached cognitive-core.conf
repo untracked -;           cf "$R/cognitive-core.conf" "$OFF"
repo dot-on "$ON" .claude/cognitive-core.conf;     cf "$R/.claude/cognitive-core.conf" "$OFF"
repo dot-off "$OFF" .claude/cognitive-core.conf
repo dot-hidden "$ON" .claude/cognitive-core.conf; cf "$R/cognitive-core.conf" "$OFF"
# Two conf files on the default branch: the one in the project folder counts, as for the loader
repo two-on "$ON";          cf "$R/.claude/cognitive-core.conf" "$OFF"; commit_default "$R"; cf "$R/cognitive-core.conf" "$OFF"
repo two-off "$OFF";        cf "$R/.claude/cognitive-core.conf" "$ON"; commit_default "$R"
repo sub-on "$ON" app/cognitive-core.conf;         cf "$R/app/cognitive-core.conf" "$OFF"
repo sub-off "$OFF" app/cognitive-core.conf
repo sub-other "$ON";       cf "$R/app/cognitive-core.conf" "$OFF"
repo wt-main-on "$ON";      g "$R" worktree add -q -b wt "${GR}/wt-on"; cf "${GR}/wt-on/cognitive-core.conf" "$OFF"
repo wt-main-off "$OFF";    g "$R" worktree add -q -b wt "${GR}/wt-off"
repo deleted-on "$ON";      g "$R" rm -q cognitive-core.conf; g "$R" commit -qm del
repo deleted-off "$OFF";    g "$R" rm -q cognitive-core.conf; g "$R" commit -qm del
repo no-origin -;           cf "$R/cognitive-core.conf" "$OFF"; g "$R" add -A; g "$R" commit -qm c
g "$R" remote remove origin
repo empty-origin -;        cf "$R/cognitive-core.conf" "$OFF"; g "$R" add -A; g "$R" commit -qm c
no_head "$R"; g "$R" update-ref -d refs/remotes/origin/main
repo trunk-on "$ON";        cf "$R/cognitive-core.conf" "$OFF"; rename_default "$R" trunk
repo trunk-off "$OFF";      rename_default "$R" trunk
repo trunk-nohead "$OFF";   rename_default "$R" trunk; no_head "$R"
repo master-nohead "$OFF";  rename_default "$R" master; no_head "$R"
repo main-nohead "$OFF";    no_head "$R"
# origin/HEAD names trunk (off), origin/main says on
repo head-wins "$OFF";      g "$R" update-ref refs/remotes/origin/trunk HEAD
g "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
cf "$R/cognitive-core.conf" "$ON"; g "$R" commit -qam on; g "$R" update-ref refs/remotes/origin/main HEAD
cf "$R/cognitive-core.conf" "$OFF"
repo dangling-on "$ON";     cf "$R/cognitive-core.conf" "$OFF"
g "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/gone
repo dangling-off "$OFF";   g "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/gone
# A local branch that only carries the name of the remote one
repo decoy-off "$ON";       cf "$R/cognitive-core.conf" "$OFF"; g "$R" commit -qam c; g "$R" branch origin/main
repo decoy-on "$OFF";       cf "$R/cognitive-core.conf" "$ON"; g "$R" commit -qam c; g "$R" branch origin/main
cf "$R/cognitive-core.conf" "$OFF"
repo link -;                cf "$R/other.conf" "$OFF"; ln -s other.conf "$R/cognitive-core.conf"; commit_default "$R"
rm "$R/cognitive-core.conf"; cf "$R/cognitive-core.conf" "$OFF"
repo noblob "$OFF"
blob=$(env -u GIT_DIR git -C "$R" rev-parse refs/remotes/origin/main:cognitive-core.conf)
rm -f "$R/.git/objects/${blob:0:2}/${blob:2}"
cf "${GR}/broken/cognitive-core.conf" "$OFF"; echo "gitdir: ${GR}/nowhere" > "${GR}/broken/.git"
cf "${GR}/plain-off/cognitive-core.conf" "$OFF"
cf "${GR}/plain-on/cognitive-core.conf" "$ON"
# Provider refusals: the folder says off, the default branch decides
repo gh-on "$ON";           cf "$R/cognitive-core.conf" "$OFF"
repo gh-off "$OFF"
# A conf that renames the folder variables must not move the check elsewhere
repo moved "$ON";           cf "$R/cognitive-core.conf" "$OFF"$'\nPROJECT_DIR=/tmp\nCC_PROJECT_DIR=/tmp'
# .claude is a link on the default branch: git shows no conf behind it
repo claude-link -;         cf "$R/shared/cognitive-core.conf" "$OFF"; ln -s shared "$R/.claude"; commit_default "$R"
JIRA_CONF='CC_JIRA_URL="https://jira.test"
CC_JIRA_PROJECT="X"
CC_JIRA_TOKEN="t"
CC_JIRA_STATUS_MAP="testing=In Review|done=Done|canceled=Canceled"'
for m in "jira-on|$ON" "jira-off|$OFF"; do
    repo "${m%|*}" -
    printf '%s\n' "${m#*|}" > "$R/cognitive-core.conf"
    commit_default "$R"
    printf '%s\n%s\n' "$JIRA_CONF" "$OFF" > "$R/cognitive-core.conf"
done

# Matrix approval x closure: one folder of the default branch for each pair
repo matrix -
for a in true false -; do
    for c in true false -; do
        mkdir -p "$R/m${a}${c}"
        {
            [ "$a" = "-" ] || echo "CC_REQUIRE_HUMAN_APPROVAL=$a"
            [ "$c" = "-" ] || echo "CC_REQUIRE_CLOSURE_VERIFICATION=$c"
            echo 'CC_OTHER=1'
        } > "$R/m${a}${c}/cognitive-core.conf"
    done
done
commit_default "$R"

# Text rules of the default branch conf: <approval>|<closure>|<text for printf %b>
A=CC_REQUIRE_HUMAN_APPROVAL
C=CC_REQUIRE_CLOSURE_VERIFICATION
TEXTS=(
    "off|off|$A=false"
    "off|off|$A=\"false\""
    "off|off|$A='false'"
    "off|off|export $A=false"
    "off|off|export $A=\"false\""
    "off|off|$A=\"false\"\r\nCC_OTHER=1\r"
    "off|off|$A=false\r"
    "off|off|$A=false # why"
    "off|off|$A=\"false\"   # why"
    "off|off|# $A=true\n$A=false"
    "off|off|  # $A=true\n$A=false"
    "off|on|$A=false\n$C=true"
    "on|off|$C=false"
    "on|off|export $C='false' # why\r"
    "on|on|"
    "on|on|# $A=false"
    "on|on|MY_$A=false"
    "on|on|$A=true"
    "on|on|$A=False"
    "on|on|$A=0"
    "on|on|$A=yes"
    "on|on|$A="
    "on|on|$A=\"\""
    "on|on|$A=falsely"
    "on|on|$A=false#x"
    "on|on|  $A=false"
    "on|on|if false; then\n  $A=false\nfi"
    "on|on|true && $A=false"
    "on|on|$A=false\n$A=false"
    "on|on|$A=true\n$A=false"
    "on|on|$A=false; $A=true"
    "on|on|$A=false\n$A+=x"
    "on|on|$A=false\nif true; then\n  $A=true\nfi"
    "on|on|V=false\n$A=\"\$V\""
    "on|on|$A=\${V:-false}"
)
repo texts -
i=0
for m in "${TEXTS[@]}"; do
    i=$((i + 1)); mkdir -p "$R/t$i"
    printf '%b\n' "${m#*|*|}" > "$R/t$i/cognitive-core.conf"
done
commit_default "$R"

# Both copies of the function, and a caller that reads "<dir> <approval> <closure>" lines
gate_block() { sed -n '/^# >>> effective gates/,/^# <<< effective gates/p' "$1"; }
gate_block "$HOOK" > "${GR}/copy-hook.sh"
gate_block "${PB}/_provider-lib.sh" > "${GR}/copy-lib.sh"
cat > "${GR}/call.sh" << 'CALLEOF'
set -euo pipefail
source "$1"
while read -r -u 3 dir a c; do
    unset CC_REQUIRE_HUMAN_APPROVAL CC_REQUIRE_CLOSURE_VERIFICATION
    [ "$a" = "-" ] || CC_REQUIRE_HUMAN_APPROVAL="$a"
    [ "$c" = "-" ] || CC_REQUIRE_CLOSURE_VERIFICATION="$c"
    _cc_gates "$dir"
    echo "${dir##*/} $a $c $_GATE_APPROVAL|$_GATE_CLOSURE"
done 3< "$2"
CALLEOF

eff() { # <approval> <closure> of one conf -> EA, EC (1 = on)
    EA=1; [ "$1" != false ] || EA=0
    EC=$EA; [ "$2" = "-" ] || { EC=1; [ "$2" != false ] || EC=0; }
}
word() { if [ "$1" -gt 0 ]; then echo on; else echo off; fi; }
: > "${GR}/matrix.in"; : > "${GR}/matrix.want"
for fa in true false -; do
    for fc in true false -; do
        eff "$fa" "$fc"; a1=$EA; c1=$EC
        for da in true false -; do
            for dc in true false -; do
                eff "$da" "$dc"
                echo "${GR}/matrix/m${da}${dc} $fa $fc" >> "${GR}/matrix.in"
                echo "m${da}${dc} $fa $fc $(word $((a1 + EA)))|$(word $((c1 + EC)))" >> "${GR}/matrix.want"
            done
        done
    done
done
: > "${GR}/texts.in"
i=0
for m in "${TEXTS[@]}"; do i=$((i + 1)); echo "${GR}/texts/t$i false -" >> "${GR}/texts.in"; done

# git with a trace
mkdir -p "${GR}/trace"
printf '#!/bin/sh\necho "$*" >> "%s"\nexec "%s" "$@"\n' "${GR}/git.log" "$(command -v git)" > "${GR}/trace/git"
chmod +x "${GR}/trace/git"
# and an awk that is not there
mkdir -p "${GR}/noawk"
printf '#!/bin/sh\nexit 127\n' > "${GR}/noawk/awk"
chmod +x "${GR}/noawk/awk"

note_kind() { # <note or reason>
    case "$1" in
        "") echo none ;;
        *"git remote set-head origin -a"*) echo sethead ;;
        *"git fetch"*) echo fetch ;;
        *) echo other ;;
    esac
}
# gate_hook <project> <command> [VAR=value ...] -> H_DEC (deny|ask|silent), H_WHY (the reason)
gate_hook() {
    local d="$1" c="$2" out rc=0
    shift 2
    out=$(mock_bash_json "$c" | env -i PATH="$PATH" HOME="$GHOME" TMPDIR="${TMPDIR:-/tmp}" CLAUDE_PROJECT_DIR="$d" \
        "$@" "$SHELL_UNDER_TEST" "$HOOK" 2>/dev/null) || rc=$?
    case "$out" in
        *'"deny"'*) H_DEC=deny ;;
        *'"ask"'*) H_DEC=ask ;;
        "") H_DEC=silent ;;
        *) H_DEC=odd ;;
    esac
    [ "$rc" -eq 0 ] || H_DEC="exit$rc"
    H_WHY=$(grep -oE '"permissionDecisionReason": *"([^"\\]|\\.)*"' <<< "$out" | sed 's/^[^:]*: *//') || H_WHY=""
}
hook_says() { # <reason without a note> -> "<decision>:<note kind>"
    local k=none
    [ "$H_DEC" = silent ] || [ "$H_WHY" = "$1" ] || k=$(note_kind "$H_WHY")
    echo "${H_DEC}:${k}"
}
gate_json() { # <provider gate output> -> "approval|closure|note"
    python3 -I -c 'import json,sys; d=json.loads(sys.argv[1]); print("%s|%s|%s" % (d["approval"], d["closure"], d["note"]))' "$1" 2>/dev/null \
        || echo "<not json>||"
}
warned() { if grep '"warning"' <<< "$ERR" | grep -q 'git fetch'; then echo warned; else echo quiet; fi; }

run_gate_cases() {
local S="$1" m i got why_close why_ask a c n want
local -a args

# ---- the function: text rules on both copies, matrix on one (identity is asserted above) ----
for m in texts:hook texts:lib matrix:hook; do
    env -i PATH="$PATH" HOME="$GHOME" "$SHELL_UNDER_TEST" "${GR}/call.sh" "${GR}/copy-${m#*:}.sh" "${GR}/${m%:*}.in" \
        > "${GR}/${m%:*}.${m#*:}" 2>&1 &
done
wait
for m in hook lib; do
    got=$(cat "${GR}/texts.${m}")
    i=0
    for want in "${TEXTS[@]}"; do
        i=$((i + 1))
        a=${want%%|*}; c=${want#*|}; c=${c%%|*}
        assert_eq "${S}${m} copy, default text '${want#*|*|}'" "${a}|${c}" "$(awk -v d="t$i" '$1 == d { print $4 }' <<< "$got")"
    done
done
assert_eq "${S}matrix approval x closure, 81 pairs (folder, default)" "" \
    "$(diff "${GR}/matrix.want" "${GR}/matrix.hook" | head -12 || true)"

# ---- every row of the decision table, through the provider and through the hook ----
gate_hook "${GR}/plain-on" 'gh issue close 5'; why_close="$H_WHY"
gate_hook "${GR}/plain-on" 'x.sh board approve 5'; why_ask="$H_WHY"
# row <label> <on|off> <note: none|fetch|sethead|some> <project> [VAR=value ...]
# The hook gets one probe: a direct close when on, board approve when off (silent: both are off).
# Four rows run side by side; each leaves its answers in a file, rows_check asserts them
row() {
    n_rows=$((n_rows + 1))
    row_run "${GR}/rows/${n_rows}" "$@" &
    [ $((n_rows % 4)) -ne 0 ] || wait
}
row_run() {
    local f="$1" label="$2" state="$3" note="$4" d="$5" got n cmd base want rc=0 out
    shift 5
    out=$(cd "${WORK}/cwd" && env -i PATH="${STUB}:${PATH}" HOME="$GHOME" TMPDIR="${TMPDIR:-/tmp}" \
        STUB_LOG="${f}.log" STUB_ALL="${WORK}/all.log" STUB_FIX="$FIX" PROJECT_DIR="$d" \
        "$@" "$SHELL_UNDER_TEST" "${PB}/providers/github.sh" provider gate 2>/dev/null) || rc=$?
    got=$(gate_json "$out"); n=$(note_kind "${got#*|*|}")
    [ "$note" != some ] || [ "$n" = none ] || n=some
    printf '%s\n' "$label" "0|${state}|${state}|${note}" "${rc}|${got%|*}|${n}" > "$f"
    cmd='gh issue close 5'; base="$why_close"; want="deny:${note}"
    [ "$state" = on ] || { cmd='x.sh board approve 5'; base="$why_ask"; want="silent:none"; }
    gate_hook "$d" "$cmd" "$@"
    got=$(hook_says "$base")
    [ "$note" != some ] || got=$(sed -E 's/:(fetch|sethead|other)/:some/' <<< "$got")
    printf '%s\n' "$want" "$got" >> "$f"
}
rows_check() {
    local i=0 label want_p got_p want_h got_h
    wait
    while [ "$i" -lt "$n_rows" ]; do
        i=$((i + 1))
        label="row ${i}"; want_p=""; want_h=""
        { read -r label; read -r want_p; read -r got_p; read -r want_h; read -r got_h; } < "${GR}/rows/${i}" || true
        # A row that stopped half-way must not pass
        : "${want_p:=a result}" "${want_h:=a result}"
        assert_eq "${S}provider gate, ${label}" "$want_p" "$got_p"
        assert_eq "${S}hook, ${label}" "$want_h" "$got_h"
    done
}
n_rows=0
rm -rf "${GR}/rows"; mkdir -p "${GR}/rows"
row "branch off, default on"                   on  fetch   "${GR}/b-off-d-on"
row "branch off, default unset"                on  fetch   "${GR}/b-off-d-unset"
row "branch on, default off"                   on  none    "${GR}/b-on-d-off"
row "both off"                                 off none    "${GR}/both-off"
row "default without conf, conf committed"     on  fetch   "${GR}/committed"
row "default without conf, conf staged"        on  fetch   "${GR}/staged"
row "default without conf, rm --cached"        on  fetch   "${GR}/cached"
row "staged, GIT_INDEX_FILE elsewhere"         on  fetch   "${GR}/staged" GIT_INDEX_FILE="${GR}/no-index"
row "default without conf, conf untracked"     off none    "${GR}/untracked"
row ".claude/ conf, default on"                on  fetch   "${GR}/dot-on"
row ".claude/ conf, default off"               off none    "${GR}/dot-off"
row "untracked conf hides tracked .claude/"    on  fetch   "${GR}/dot-hidden"
row "two confs, the first says on"              on  fetch   "${GR}/two-on"
row "two confs, the first says off"             off none    "${GR}/two-off"
row "subfolder, default on"                    on  fetch   "${GR}/sub-on/app"
row "subfolder, default off"                   off none    "${GR}/sub-off/app"
row "subfolder, only the root conf is tracked" off none    "${GR}/sub-other/app"
row "linked worktree, default on"              on  fetch   "${GR}/wt-on"
row "linked worktree, default off"             off none    "${GR}/wt-off"
row "conf deleted on the branch, default on"   on  fetch   "${GR}/deleted-on" HOME="$DHOME"
row "conf deleted on the branch, default off"  off none    "${GR}/deleted-off" HOME="$DHOME"
row "no origin"                                off none    "${GR}/no-origin"
row "origin without branches"                  off none    "${GR}/empty-origin"
row "trunk with origin/HEAD, on"               on  fetch   "${GR}/trunk-on"
row "trunk with origin/HEAD, off"              off none    "${GR}/trunk-off"
row "trunk without origin/HEAD"                on  sethead "${GR}/trunk-nohead"
row "master without origin/HEAD"               off none    "${GR}/master-nohead"
row "main without origin/HEAD"                 off none    "${GR}/main-nohead"
row "origin/HEAD wins over origin/main"        off none    "${GR}/head-wins"
row "dangling origin/HEAD, main on"            on  fetch   "${GR}/dangling-on"
row "dangling origin/HEAD, main off"           off none    "${GR}/dangling-off"
row "local branch 'origin/main' says off"      on  fetch   "${GR}/decoy-off"
row "local branch 'origin/main' says on"       off none    "${GR}/decoy-on"
row "GIT_DIR points to a repo that says off"   on  fetch   "${GR}/b-off-d-on" GIT_DIR="${GR}/both-off/.git" GIT_WORK_TREE="${GR}/both-off"
row "GIT_DIR points to a repo that says on"    off none    "${GR}/both-off" GIT_DIR="${GR}/b-off-d-on/.git"
row "conf on the default branch is a symlink"  on  some    "${GR}/link"
row "conf blob of the default branch missing"  on  some    "${GR}/noblob"
row "broken .git file"                         on  some    "${GR}/broken"
row "no git"                                   off none    "${GR}/plain-off"
row "conf renames PROJECT_DIR, default on"     on  fetch   "${GR}/moved"
row ".claude is a link on the default branch"  on  some    "${GR}/claude-link"
rows_check
gate_hook "${GR}/deleted-off" 'x.sh board approve 5'
assert_eq "${S}hook, conf deleted on the branch and no defaults.conf: asks" "ask" "$H_DEC"
# Every other question names the reason too
for m in 'ask|x.sh board approve 5' 'ask|gh issue close 5 --comment "Canceled: x"' 'ask|x.sh issue close 5 --force' \
         'deny|gh api repos/o/r/issues/5 -X PATCH -f state=closed'; do
    gate_hook "${GR}/b-off-d-on" "${m#*|}"
    assert_eq "${S}hook, note in the answer to: ${m#*|}" "${m%%|*}:fetch" "${H_DEC}:$(note_kind "$H_WHY")"
done

# ---- provider gate: matrix of one conf, every provider, the environment ----
for a in true false -; do
    for c in true false -; do
        m=""; [ "$a" = "-" ] || m="CC_REQUIRE_HUMAN_APPROVAL=$a"
        [ "$c" = "-" ] || m="${m}"$'\n'"CC_REQUIRE_CLOSURE_VERIFICATION=$c"
        pconf github "$m"
        run_prov github -- provider gate
        eff "$a" "$c"
        assert_eq "${S}provider gate, approval ${a} closure ${c}" "0|$(word "$EA")|$(word "$EC")|" "${RC}|$(gate_json "$OUT")"
    done
done
for m in jira youtrack; do
    pconf "$m" 'CC_REQUIRE_HUMAN_APPROVAL="false"'
    run_prov "$m" -- provider gate
    assert_eq "${S}${m}: provider gate" "0|off|off|" "${RC}|$(gate_json "$OUT")"
done
pconf github
run_prov github CC_REQUIRE_HUMAN_APPROVAL=false CC_REQUIRE_CLOSURE_VERIFICATION=false -- provider gate
assert_eq "${S}provider gate: the environment does not switch off" "on|on|" "$(gate_json "$OUT")"
run_prov github CC_REQUIRE_HUMAN_APPROVAL=false -- issue close 9 --comment "done"
assert_eq "${S}provider: environment false, close from testing still refused" "1|no write|yes" "$(closed)|$(hint approve)"
pconf github 'CC_REQUIRE_CLOSURE_VERIFICATION="false"'
run_prov github -- issue close 9 --comment "done"
assert_eq "${S}provider: closure off, approval on: close from testing refused" "1|no write|yes" "$(closed)|$(hint approve)"
pconf github $'CC_REQUIRE_HUMAN_APPROVAL="false"\nCC_REQUIRE_CLOSURE_VERIFICATION="true"'
run_prov github -- issue close 9 --comment "done"
assert_eq "${S}provider: approval off, closure on: close from testing allowed" "0|written" "$(closed)"

# ---- provider refusals follow the default branch, and say why ----
for m in 'jira|issue close X-7 --comment done' 'jira|board move X-7 Done' 'jira|issue create T --labels approved' \
         'github|issue close 9 --comment done' 'github|issue label 7 --add approved'; do
    read -r -a args <<< "${m#*|}"
    a=jira; [ "${m%%|*}" = jira ] || a=gh
    run_prov "${m%%|*}" PROJECT_DIR="${GR}/${a}-on" HOME="$GHOME" STUB_STATE="In Review" -- "${args[@]}"
    assert_eq "${S}${m%%|*} ${m#*|}, default on, folder off: refused with a warning" "1|no write|warned" "$(closed)|$(warned)"
    run_prov "${m%%|*}" PROJECT_DIR="${GR}/${a}-off" HOME="$GHOME" STUB_STATE="In Review" -- "${args[@]}"
    assert_eq "${S}${m%%|*} ${m#*|}, default off, folder off: done, no warning" "0|written|quiet" "$(closed)|$(warned)"
done

# ---- awk is missing: the text cannot be read, so the protection stays on ----
run_prov github PROJECT_DIR="${GR}/both-off" HOME="$GHOME" PATH="${GR}/noawk:${STUB}:${PATH}" -- provider gate
got=$(gate_json "$OUT")
assert_eq "${S}provider gate without awk: on" "0|on|on" "${RC}|${got%|*}"
gate_hook "${GR}/both-off" 'gh issue close 5' PATH="${GR}/noawk:${PATH}"
assert_eq "${S}hook without awk: direct close denied" "deny" "$H_DEC"
gate_hook "${GR}/both-off" 'x.sh board approve 5' PATH="${GR}/noawk:${PATH}"
assert_eq "${S}hook without awk: board approve asks" "ask" "$H_DEC"
for m in 'x.sh issue close 5 --force' 'x.sh board move 5 done'; do
    gate_hook "${GR}/plain-on" "$m" PATH="${GR}/noawk:${PATH}"
    case "$H_DEC" in ask|deny) got=answered ;; *) got="$H_DEC" ;; esac
    assert_eq "${S}hook without awk: ${m} gets an answer" "answered" "$got"
done

# ---- git is asked only when the folder switches something off ----
for m in plain-on:none plain-off:git; do
    : > "${GR}/git.log"
    run_prov github PROJECT_DIR="${GR}/${m%:*}" HOME="$GHOME" PATH="${GR}/trace:${STUB}:${PATH}" -- provider gate
    got=none; [ ! -s "${GR}/git.log" ] || got=git
    assert_eq "${S}provider gate, ${m%:*}: git started" "0|${m#*:}" "${RC}|${got}"
done
conf
}

for m in hook lib; do
    assert_eq "${m}: the effective gates block is there once" "1|1" \
        "$(grep -c '^_cc_gates()' "${GR}/copy-${m}.sh" || true)|$(grep -c '^# <<< effective gates' "${GR}/copy-${m}.sh" || true)"
done
assert_eq "both copies of _cc_gates are identical" "same" \
    "$([ -s "${GR}/copy-hook.sh" ] && cmp -s "${GR}/copy-hook.sh" "${GR}/copy-lib.sh" && echo same || echo different)"

SHELL_UNDER_TEST="$BASH"
run_cases ""
run_check_cases ""
run_approve_cases ""
run_guard_cases ""
run_gate_cases ""
if [ -x /bin/bash ] && [ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" = "3" ]; then
    SHELL_UNDER_TEST=/bin/bash
    run_cases "bash 3.2: "
    run_check_cases "bash 3.2: "
    run_approve_cases "bash 3.2: "
    run_guard_cases "bash 3.2: "
    run_gate_cases "bash 3.2: "
else
    _skip "bash 3.2 not available (/bin/bash is not 3.x)"
fi

# ---- Library: config alias, JSON escaping ----
alias_of() { # <conf lines>
    printf '%s\n' "$1" > "${PROJ}/cognitive-core.conf"
    env -i PATH="$PATH" HOME="$WORK" PROJECT_DIR="$PROJ" "$BASH" -c \
        'set -euo pipefail; source "$1/_provider-lib.sh"; _pb_load_config; echo "$CC_PROJECT_BOARD_PROVIDER"' -- "$PB"
}
assert_eq "alias: CC_BOARD_PROVIDER alone" "jira" "$(alias_of 'CC_BOARD_PROVIDER="jira"')"
assert_eq "alias: canonical key wins" "youtrack" "$(alias_of 'CC_BOARD_PROVIDER="jira"
CC_PROJECT_BOARD_PROVIDER="youtrack"')"
assert_eq "alias: neither set" "" "$(alias_of 'CC_GITHUB_OWNER="acme"')"

# Closure guard: an approved-labelled issue, in each provider's issue view shape
guard_with() { # <issue view json> -> exit code of _pb_closure_guard
    env -i PATH="$PATH" HOME="$WORK" VIEW="$1" "$BASH" -c '
        source "$1/_provider-lib.sh"
        pb_board_status() { echo "{\"status\":\"In Progress\"}"; }
        pb_issue_view() { printf "%s" "$VIEW"; }
        _pb_closure_guard 7 --comment done' -- "$PB" >/dev/null 2>&1 && echo 0 || echo $?
}
assert_eq "guard: GitHub labels" "1" "$(guard_with '{"labels":[{"name":"approved"}],"body":""}')"
assert_eq "guard: YouTrack tags" "1" "$(guard_with '{"tags":[{"name":"Approved"}],"description":""}')"
assert_eq "guard: Jira fields.labels" "1" "$(guard_with '{"fields":{"labels":["approved"]}}')"
assert_eq "guard: no approved label" "0" "$(guard_with '{"labels":[{"name":"bug"}],"tags":[],"fields":{"labels":["x"]}}')"

escaped=$(env -i PATH="$PATH" "$BASH" -c 'source "$1/_provider-lib.sh"; _pb_error "say \"hi\" \\ now
next	tab"$'"'"'\r'"'"'end' -- "$PB" 2>&1)
assert_eq "error JSON: quotes, backslash, newline, tab, CR escaped" 'say "hi" \ now next tab end' \
    "$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["error"])' "$escaped" 2>&1)"

# ---- SKILL.md: every board operation is a provider call (#363 part b) ----
SKILL="${PB}/SKILL.md"
assert_eq "SKILL.md: no gh api command" "" "$(grep -nE 'gh +api' "$SKILL" || true)"
assert_eq "SKILL.md: no gh project command" "" "$(grep -nE 'gh +project +[a-z]' "$SKILL" || true)"
assert_eq "SKILL.md: no curl, gh pr or gh issue develop command" "" \
    "$(grep -nE '(^|[$( ])curl +-|gh +pr +[a-z]|gh +issue +develop' "$SKILL" || true)"
assert_eq "SKILL.md: no raw gh issue board operation" "" \
    "$(grep -nE 'gh +issue +(edit|close|comment|create|list|view|reopen)' "$SKILL" || true)"
assert_eq "SKILL.md: no inline GraphQL or ID placeholders" "" \
    "$(grep -nE 'updateProjectV2ItemFieldValue|addProjectV2ItemById|\{\{STATUS_|\{\{AREA_' "$SKILL" || true)"
assert_eq "SKILL.md: metrics no longer offered" "" "$(grep -niE 'board metrics|^argument-hint:.*metrics' "$SKILL" || true)"

# Every $PB_SCRIPT <group> <command> names a command the router accepts (help text = router table)
routes=$("$BASH" -c 'source "$1/_provider-lib.sh"; _pb_route help' -- "$PB" \
    | awk '$1 ~ /^(issue|board|sprint|branch|provider)$/ { n = split($2, c, "|"); for (i = 1; i <= n; i++) print $1 " " c[i] }')
used=$(grep -oE '("?\$\{?PB_SCRIPT\}?"?) +[a-z]+ +[a-z]+' "$SKILL" | awk '{print $2 " " $3}' | sort -u)
n_used=$(grep -c . <<< "$used" || true)
if [ "$n_used" -ge 15 ]; then _pass "SKILL.md: uses ${n_used} distinct provider commands"; else _fail "SKILL.md: only ${n_used} provider commands found"; fi
unknown=$(comm -23 <(printf '%s\n' "$used") <(printf '%s\n' "$routes" | sort -u))
assert_eq "SKILL.md: every provider call is a routed command" "" "$unknown"

# The discovery block runs: missing provider -> error with hint; present -> no error
block=$(awk '/^```bash$/ { inb = 1; buf = ""; next }
    inb && /^```$/ { if (buf ~ /^source \.\/cognitive-core\.conf/) { printf "%s", buf; exit } inb = 0; next }
    inb { buf = buf $0 "\n" }' "$SKILL")
assert_contains "SKILL.md: discovery block found" "$block" 'PB_SCRIPT='
disc() { # <conf line> <provider: yes|no|plain (not executable)> [provider name] [conf path]
    local d f
    d=$(mktemp -d "${WORK}/disc.XXXX")
    mkdir -p "${d}/.claude"
    printf '%s\n' "$1" > "${d}/${4:-cognitive-core.conf}"
    if [ "$2" != no ]; then
        mkdir -p "${d}/.claude/skills/project-board/providers"
        f="${d}/.claude/skills/project-board/providers/${3:-github}.sh"
        : > "$f"
        [ "$2" = plain ] || chmod +x "$f"
    fi
    DISC_RC=0
    (cd "$d" && env -i PATH="$PATH" HOME="$WORK" "$BASH" -c "${block}"$'\n''echo "PB_SCRIPT=$PB_SCRIPT"' 2>&1) || DISC_RC=$?
}
disc 'CC_PROJECT_BOARD_PROVIDER="github"' no > "${WORK}/disc.out"; out=$(cat "${WORK}/disc.out")
assert_eq "discovery, provider missing: stops with exit 1, nothing after it runs" "1|" "${DISC_RC}|$(grep -o 'PB_SCRIPT=.*' <<< "$out" | grep -v ERROR || true)"
assert_contains "discovery, provider missing: error" "$out" "ERROR: project-board provider missing"
assert_contains "discovery, provider missing: hint" "$out" "update.sh"
out=$(disc 'CC_PROJECT_BOARD_PROVIDER="github"' yes)
assert_eq "discovery, provider present: no error, path" "PB_SCRIPT=.claude/skills/project-board/providers/github.sh" "$out"
out=$(disc 'CC_BOARD_PROVIDER="jira"' yes jira)
assert_eq "discovery, old key: jira provider" "PB_SCRIPT=.claude/skills/project-board/providers/jira.sh" "$out"
out=$(disc 'CC_BOARD_PROVIDER="jira"
CC_PROJECT_BOARD_PROVIDER="youtrack"' yes youtrack)
assert_eq "discovery, both keys: canonical wins" "PB_SCRIPT=.claude/skills/project-board/providers/youtrack.sh" "$out"
out=$(disc 'CC_PROJECT_BOARD_PROVIDER="jira"' yes jira .claude/cognitive-core.conf)
assert_eq "discovery, conf in .claude/" "PB_SCRIPT=.claude/skills/project-board/providers/jira.sh" "$out"
disc 'CC_PROJECT_BOARD_PROVIDER="github"' plain > "${WORK}/disc.out"; out=$(cat "${WORK}/disc.out")
assert_eq "discovery, provider not executable: exit 1" "1" "$DISC_RC"
assert_contains "discovery, provider not executable: error" "$out" "ERROR: project-board provider missing"

assert_eq "no unexpected gh or curl call in any case" "0" "$(grep -c '^UNEXPECTED' "${WORK}/all.log" || true)"

suite_end
