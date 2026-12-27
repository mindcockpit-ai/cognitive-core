#!/bin/bash
# Check of the packages without AI (#460, #463).
# Stage 1: do they contain every line that is needed to see the planted faults?
# needed-stage-1.tsv lists them and was written before the scripts.
# All cases: is every line still there that was in the packages before #463?
# packages-before-463.tsv lists them.
# Usage: check-packages.sh [folder to keep the packages in]
# Exit 0: everything is there and a second run gives the same bytes. 1: not.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
STEPS="${ROOT}/core/skills/cc-review/steps/cc_steps.py"
PROFILE="${ROOT}/core/skills/cc-review/steps/profiles/cc-reviewer.json"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-packages.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
KEEP="${1:-}"
[ -z "$KEEP" ] || [ ! -e "$KEEP" ] || { echo "already exists: ${KEEP}" >&2; exit 1; }

check_case() {
    local n="$1" bad=0
    bash "${HERE}/prepare.sh" "case-${n}" "${WORK}/case-${n}"
    for run in a b; do
        python3 -I "$STEPS" collect --repo "${WORK}/case-${n}" --base main --head change \
            --profile "$PROFILE" --skip-measure --out "${WORK}/${run}-${n}" > "${WORK}/log-${run}-${n}"
    done
    echo "case-${n}: $(grep '^P[0-9]' "${WORK}/log-a-${n}" | tr '\n' ' ')"
    diff -r "${WORK}/a-${n}" "${WORK}/b-${n}" > /dev/null || { echo "  DIFFERENT on the second run"; bad=1; }
    python3 -I "${HERE}/package_lines.py" compare "case-${n}" "${WORK}/a-${n}" "${HERE}/packages-before-463.tsv" || bad=1
    [ "$n" -le 3 ] || return "$bad"
    python3 -I - "$n" "${WORK}/a-${n}" "${HERE}/needed-stage-1.tsv" <<'PY' || bad=1
import json, pathlib, sys
case, run, needed = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
load = lambda name: json.loads((run / name).read_text())
packages = [json.loads(p.read_text()) for p in sorted(run.glob("package-P*.json"))]
sent = {i for p in packages for i in p["contains"]}
everything = "".join(p["text"] for p in packages)
parts = [(m["path"], m["side"], m["text"]) for m in load("material.json")["material"] if m["id"] in sent]
parts += [(x["path"], "link", x["text"]) for x in load("related.json")["links"] if x["id"] in sent]
parts += [(r["source"]["path"], "rule", r["text"]) for r in load("rules.json")["rules"] if r["id"] in sent]
bad = 0
for line in open(needed, encoding="utf-8"):
    if line.startswith("#"):
        continue
    number, fault, path, side, text = line.rstrip("\n").split("\t")
    if number != case:
        continue
    found = any(p == path and side in (s, "any") and text in t for p, s, t in parts) and text in everything
    bad += not found
    print("  %s %s: %s (%s) %s" % ("ok     " if found else "MISSING", fault, path, side, text[:60]))
sys.exit(1 if bad else 0)
PY
    return "$bad"
}

rc=0
pids=()
for n in 1 2 3 4 5 6; do
    check_case "$n" > "${WORK}/out-${n}" 2>&1 & pids+=("$!")
done
for n in 1 2 3 4 5 6; do
    wait "${pids[$((n - 1))]}" || rc=1
    cat "${WORK}/out-${n}"
done
if [ -n "$KEEP" ]; then
    mkdir -p "$KEEP"
    cp -R "${WORK}"/a-* "$KEEP/"
fi
[ "$rc" -eq 0 ] && echo "RESULT: everything needed is in the packages" || echo "RESULT: something is missing"
exit "$rc"
