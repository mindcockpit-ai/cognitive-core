#!/bin/bash
# Test suite 44 - named units in every supported language (#463)
#   - the hand-written list tests/fixtures/cc-steps/units.tsv against the scanner
#   - an end that is guessed is said in the package, an unknown language still works
#   - connected places of HTML, CSS and components
#   - hostile input neither crashes nor hangs
# No AI is called.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/test-helpers.sh"
suite_start "44 - Languages of cc- Agents"

STEPS="${ROOT_DIR}/core/skills/cc-review/steps"
SAMPLES="${ROOT_DIR}/tests/fixtures/cc-steps"
T="$(create_test_dir)"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export HOME="$T"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# ---- The samples ----
# One line per sample: its name and what is wrong. "wrong and sure" is never allowed.
python3 -I -B - "$STEPS" "$SAMPLES" > "$T/samples" <<'PY'
import pathlib, sys
sys.path.insert(0, sys.argv[1])
import cc_base
folder, bad, rows = pathlib.Path(sys.argv[2]), {}, {}
for row in (folder / "units.tsv").read_text(encoding="utf-8").splitlines():
    if not row or row.startswith("#"):
        continue
    file, line, name, first, last, certainty = row.split("\t")
    text = (folder / file).read_text(encoding="utf-8").rstrip("\n")
    unit = cc_base.enclosing(text.split("\n"), (int(line), int(line)), cc_base.kind_of(file[:-len(".sample")], text))
    found = (unit.name, str(unit.first), str(unit.last)) if unit else ("-", "-", "-")
    rows[file] = rows.get(file, 0) + 1
    if found != (name, first, last) and not (certainty == "may_guess" and unit and not unit.sure):
        bad.setdefault(file, []).append(f"line {line}: wanted {name} {first}-{last}, got {' '.join(found)}")
for file in sorted(p.name for p in folder.glob("*.sample")):
    print(file, "; ".join(bad.get(file, [])) or ("ok" if rows.get(file, 0) > 5 else "too few rows"), sep="\t")
PY
while IFS=$'\t' read -r file result; do
    assert_eq "sample: ${file%.sample}" "ok" "$result"
done < "$T/samples"
assert_eq "samples: two for each of the 16 file types" "32" "$(wc -l < "$T/samples" | tr -d ' ')"

# ---- Packages ----
P="$T/web"
git init -q "$P"
git -C "$P" symbolic-ref HEAD refs/heads/main
mkdir -p "$P/src"
save() {
    git -C "$P" add -A
    git -C "$P" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null commit -q -m "$1"
}
cat > "$P/src/user.component.ts" <<'EOS'
@Component({
  selector: 'app-user',
  template: '<p>x</p>',
})
export class UserComponent {
  save(value: string): void {
    this.name = value;
  }
}
EOS
printf '.card {\n  color: red;\n}\n' > "$P/src/style.css"
printf '<main>\n  <p>x</p>\n</main>\n' > "$P/src/index.html"
{ printf 'class Shop {\n    int total() {\n'; for i in $(seq 1 12); do echo "        add($i);"; done
  printf '        return 1;\n    }\n    void open( {\n    }\n}\n'; } > "$P/src/Shop.java"
{ for i in $(seq 1 40); do echo "word $i"; done; } > "$P/src/tool.zig"
save start
git -C "$P" checkout -q -b change
sed 's|<p>x</p>|<app-user class="card big"></app-user>|' "$P/src/index.html" > "$T/x" && cp "$T/x" "$P/src/index.html"
sed 's/return 1/return 2/' "$P/src/Shop.java" > "$T/x" && cp "$T/x" "$P/src/Shop.java"
sed 's/word 20$/word twenty/' "$P/src/tool.zig" > "$T/x" && cp "$T/x" "$P/src/tool.zig"
save change
python3 -I "$STEPS/cc_steps.py" collect --repo "$P" --base main --profile "$STEPS/profiles/cc-reviewer.json" \
    --out "$T/run" --skip-measure > "$T/log" 2>&1 || true
PACKAGE="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["text"])' "$T/run/package-P1.json" 2>&1)"

assert_contains "html: the rule of a class is shown" "$PACKAGE" ".card: src/style.css"
assert_contains "html: the component of an element is shown" "$PACKAGE" "app-user: src/user.component.ts"
assert_contains "brackets that do not add up: the end is called guessed" "$PACKAGE" "the end of total is guessed"
assert_contains "brackets that do not add up: the start of the method is shown" "$PACKAGE" "int total() {"
assert_contains "unknown language: the lines around the change are shown" "$PACKAGE" "word 13"
assert_contains "unknown language: the package says that its units are not known" "$PACKAGE" \
    "src/tool.zig: functions of this file type are not recognised"

# ---- Hostile input ----
# Not inside $( ): Bash 3.2 (macOS) reads the backtick in it as the start of a command
python3 -I -B - "$STEPS" > "$T/hostile" 2>&1 << 'PY' || true
import sys, time
sys.path.insert(0, sys.argv[1])
import cc_units
start, bad = time.time(), []
for language, text in [("js", "`${" * 5000), ("csharp", '$"{' * 5000), ("java", "a(" * 20000 + "{"), ("css", "a" * 200000 + "{"),
                       ("rust", "/*" * 20000), ("html", "<script>" * 5000), ("perl", "sub a {\n" * 3000), ("js", "'" * 50000),
                       ("js", "(a)" * 8000 + " {"), ("java", "}" * 30000), ("sql", "CREATE " + "x " * 20000),
                       ("js", "a => " * 2000), ("js", "x = /" + "[" * 30000)]:
    try:
        cc_units.units(text, language)
    except Exception as error:
        bad.append(f"{language} {text[:8]!r}: {type(error).__name__}")
print("; ".join(bad) or ("ok" if time.time() - start < 60 else "too slow"))
PY
RESULT="$(cat "$T/hostile")"
assert_eq "hostile input: no crash, no endless search" "ok" "$RESULT"

suite_end
