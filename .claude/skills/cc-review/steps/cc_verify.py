"""Steps VERIFY and REPORT: check the findings of the AI and write the report (#460).

The answer of the AI is never trusted: first its form is checked, then every
finding against the material the AI has seen. Nothing is dropped silently and
nothing is repaired by guessing. An incomplete review never looks like a clean one.
"""
from __future__ import annotations

import json
import re
from typing import Any, Dict, List, Optional, Set, Tuple

from cc_base import MAX_LINE_CHARS, Json, Run, StepError, hide_secrets, read_tree, visible
from cc_collect import show_path

SEVERITIES = ["error", "warning", "info", "positive"]
RESULTS = {"findings", "nothing_found", "cannot_tell"}


# ---- The form of an answer ----

def is_text(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def texts(value: Any) -> bool:
    return isinstance(value, list) and all(isinstance(v, str) for v in value)


def finding_errors(finding: Any) -> List[str]:
    """What is wrong with the form of one finding."""
    if not isinstance(finding, dict):
        return ["is not an object"]
    line = finding.get("line")
    checks = [
        ("id", is_text(finding.get("id"))),
        ("path", finding.get("path") is None or is_text(finding["path"])),
        ("line", line is None or (type(line) is int and line > 0 and finding.get("path") is not None)),
        ("severity", finding.get("severity") in SEVERITIES),
        ("rule", finding.get("rule") is None or isinstance(finding["rule"], str)),
        ("problem", is_text(finding.get("problem"))),
        ("fix", finding.get("fix") is None or isinstance(finding["fix"], str)),
        ("quote", finding.get("quote") is None or isinstance(finding["quote"], str)),
        ("evidence", texts(finding.get("evidence", []))),
        ("tested_by", texts(finding.get("tested_by", []))),
    ]
    return [f"field '{name}' is missing or has a wrong value" for name, good in checks if not good]


def answer_errors(answer: Any, package: Json, questions: List[str]) -> List[str]:
    """What is wrong with the form of an answer. Empty: every question is answered."""
    if not isinstance(answer, dict):
        return ["the answer is not an object"]
    if answer.get("status") != "OK":
        return [f"no answer: {answer.get('reason') or 'status ' + str(answer.get('status'))}"]
    errors = []
    if answer.get("package") != package["id"]:
        errors.append(f"the answer is for package {answer.get('package')}")
    given = answer.get("answers")
    if not isinstance(given, list) or not all(isinstance(a, dict) for a in given):
        return errors + ["'answers' is not a list of objects"]
    asked = [a.get("question") for a in given]
    errors += [f"question {q} is not answered" for q in questions if q not in asked]
    errors += [f"question {q} is answered twice" for q in questions if asked.count(q) > 1]
    errors += [f"unknown question {a}" for a in asked if a not in questions]
    known = [f.get("id") for a in given if isinstance(a.get("findings"), list) for f in a["findings"] if isinstance(f, dict)]
    errors += [f"finding {i} exists twice" for i in dict.fromkeys(map(str, known)) if list(map(str, known)).count(i) > 1]
    for entry in given:
        name = entry.get("question")
        found, refers = entry.get("findings", []), entry.get("refers", [])
        if entry.get("result") not in RESULTS:
            errors.append(f"{name}: unknown result {entry.get('result')}")
        if not isinstance(found, list) or not texts(refers):
            errors.append(f"{name}: 'findings' or 'refers' is not a list")
            continue
        if (entry.get("result") == "findings") != bool(found or refers):
            errors.append(f"{name}: the result does not fit the findings")
        if entry.get("result") == "cannot_tell" and not is_text(entry.get("reason")):
            errors.append(f"{name}: cannot_tell without a reason")
        errors += [f"{name}: refers to unknown finding {r}" for r in refers if r not in known]
        for finding in found:
            label = finding.get("id") if isinstance(finding, dict) else "?"
            errors += [f"{name}, finding {label}: {e}" for e in finding_errors(finding)]
    return errors


def last_answer(run: Run, package: str) -> Tuple[Any, Optional[str]]:
    """The answer of the last round, or the reason why there is none."""
    rounds = {int(m.group(1)): p for p in run.folder.glob(f"answer-{package}-*.json")
              for m in [re.search(r"-(\d+)\.json$", p.name)] if m}
    if not rounds:
        return None, "no answer"
    try:
        return json.loads(rounds[max(rounds)].read_text(encoding="utf-8")), None
    except (ValueError, UnicodeDecodeError):
        return None, "the answer is not valid JSON"


# ---- 9 VERIFY ----

def squeeze(text: str) -> str:
    return " ".join(text.split())


class Shown:
    """What the AI has seen of the project in one package."""

    def __init__(self, run: Run, package: Json, targets: List[Json], material: List[Json], links: List[Json]) -> None:
        self.ids = {i for i in package["contains"] if not i.startswith("Q")}
        self.lines: Dict[str, Dict[int, List[str]]] = {}
        for part in material:
            if part["id"] in self.ids:
                self.add(part["path"], part["from"], part["text"])
        for link in links:
            if link["id"] in self.ids:
                self.add(link["path"], link["line"], link["text"])
        first = {t["id"]: show_path(t["path"]) for t in targets}
        self.copy_of = {show_path(t["path"]): first[t["same_as"]] for t in targets if t.get("same_as")}
        self.results = {x["id"]: x for x in run.read("measure")["results"]}

    def add(self, path: str, start: int, text: str) -> None:
        lines = self.lines.setdefault(show_path(path), {})
        for number, line in enumerate(text[:-1].split("\n"), start):
            lines.setdefault(number, []).append(squeeze(line))


def check(finding: Json, shown: Shown, files: Set[str], rules: Set[str], probes: Dict[str, Json]) -> Optional[str]:
    """Check one finding and label it. Returns the reason when it stays unconfirmed."""
    notes = finding.setdefault("notes", [])
    if finding.get("rule") and finding["rule"] not in rules:
        notes.append(f"rule {finding['rule']} does not exist")
        finding["rule"] = None
    evidence = finding.get("evidence", [])
    unknown = [e for e in evidence if e not in shown.ids]
    tested = [probes[a] for a in finding.get("tested_by", []) if a in probes]
    tool = any(shown.results[e]["status"] != "NOT_RUN" and shown.results[e]["output"] for e in evidence if e in shown.results)
    finding["label"] = "tested" if tested and all(p.get("as_expected") is True for p in tested) \
        else "tool result" if tool else "unverified"
    if finding["label"] != "tested" and any(p.get("status") == "OK" for p in tested):
        notes.append("its own test came out differently than expected")
    path = finding.get("path")
    if path is not None:
        path = finding["path"] = path[2:] if path.startswith("./") else path
        if path not in files:
            return "the file does not exist"
        finding["place"] = shown.copy_of.get(path, path)
    if unknown:
        return f"the evidence {', '.join(unknown)} does not exist"
    if finding.get("line") is None:
        return None if evidence or finding["severity"] == "positive" else "neither a line nor evidence"
    lines = shown.lines.get(finding["place"], {})
    quote = squeeze(finding.get("quote") or "")
    if quote and not any(quote in text for text in lines.get(finding["line"], [])):
        places = [n for n, found in lines.items() if any(quote in text for text in found)]
        if len(places) != 1:
            return "the quoted text is not on this line"
        notes.append(f"line corrected from {finding['line']} by the quoted text")
        finding["line"] = places[0]
    if finding["line"] not in lines:
        return "this line was not shown to the AI"
    if not quote:
        notes.append("no quote, so the line was not compared")
    return None


def verify(run: Run) -> Json:
    """Is the answer well-formed and backed up?"""
    targets = run.read("scope")["targets"]
    material, links = run.read("material")["material"], run.read("related")["links"]
    rules = {r["id"] for r in run.read("rules")["rules"]}
    questions = [q["id"] for q in run.settings["questions"]]
    files = {show_path(p) for side in ("base", "head") for p in read_tree(run.repo, run.settings[side])}
    accepted: List[Json] = []
    unconfirmed: List[Json] = []
    packages: List[Json] = []
    open_questions: List[Json] = []
    needs: List[Json] = []
    names = sorted((p.stem for p in run.folder.glob("package-P*.json")), key=lambda n: int(n.rsplit("P", 1)[1]))
    for name in names:
        package = run.read(name)
        answer, missing = last_answer(run, package["id"])
        errors = [missing] if missing else answer_errors(answer, package, package.get("questions") or questions)
        entry: Json = {"id": package["id"], "targets": package["targets"], "complete": not errors}
        if package.get("joins"):
            entry["joins"] = True
        if errors:
            entry["errors"] = [visible(str(e)) for e in errors]
        if isinstance(answer, dict) and isinstance(answer.get("judged_by"), dict):
            entry["judged_by"] = {k: visible(str(v)) for k, v in sorted(answer["judged_by"].items())}
        packages.append(entry)
        shown = Shown(run, package, targets, material, links)
        probes = {r["request"]: r for p in sorted(run.folder.glob(f"probe-{package['id']}-*.json"))
                  for r in json.loads(p.read_text(encoding="utf-8"))["results"]}
        answers = answer.get("answers") if isinstance(answer, dict) else None
        wanted = answer.get("needs") if isinstance(answer, dict) else None
        needs += [{"package": package["id"], "path": clean(str(n.get("path"))), "reason": clean(str(n.get("reason")))}
                  for n in (wanted if isinstance(wanted, list) else [])[:5] if isinstance(n, dict)]
        # An answer with a gap is not complete, but its findings are still worth a look
        for part in answers if isinstance(answers, list) else []:
            if not isinstance(part, dict):
                continue
            question = part.get("question") if part.get("question") in questions else "?"
            if part.get("result") == "cannot_tell":
                open_questions.append({"question": question, "package": package["id"],
                                       "reason": clean(str(part.get("reason") or "no reason given"))})
            found = part.get("findings")
            for raw in found if isinstance(found, list) else []:
                malformed = finding_errors(raw)
                if malformed:
                    unconfirmed.append({"package": package["id"], "question": question, "severity": "info",
                                        "problem": clean(json.dumps(raw))[:1000], "reason": "; ".join(malformed)})
                    continue
                finding = {k: raw.get(k) for k in ("id", "path", "line", "severity", "rule", "problem", "fix", "quote")}
                finding.update(package=package["id"], question=question, evidence=[e.strip("[] ") for e in raw.get("evidence", [])],
                               tested_by=raw.get("tested_by", []))
                reason = check(finding, shown, files, rules, probes)
                for field in ("path", "problem", "fix", "quote"):
                    finding[field] = clean(finding[field]) if finding[field] else None
                if reason:
                    unconfirmed.append({**finding, "reason": reason})
                else:
                    accepted.append(finding)
    accepted = merge_copies(accepted)
    settled, not_joined = [], None
    if len(packages) > 1:
        last = packages[-1]
        if last.get("joins") and last["complete"]:
            unclear = {q["question"] for q in open_questions if q["package"] == last["id"]}
            package = run.read(f"package-{last['id']}")
            seen = {show_path(t["path"]) for t in targets if t.get("same_as", t["id"]) in package["shows"]}
            needs = [n for n in needs if re.sub(r"^\./", "", n["path"]) not in seen]
            changed = {show_path(t["path"]) for t in targets}
            # Without a changed file that was asked for the comparison has a gap. Of other files the AI only knows the name.
            unseen = {n["package"] for n in needs if re.sub(r"^\./", "", n["path"]) in changed}
            settled = [q for q in open_questions if last["id"] not in unseen and [q["package"], q["question"]] in package["asks"]
                       and q["question"] not in unclear and q["package"] not in unseen]
            open_questions = [q for q in open_questions if q not in settled]
        else:
            not_joined = "; ".join(last["errors"]) if last.get("joins") else "there was no call for it"
    gaps = [f"{p['id']}: {'; '.join(p['errors'])}" for p in packages if not p["complete"]]
    if not packages:
        gaps.append("there is no package")
    return run.write("verified", "VERIFY", gaps, accepted=accepted, unconfirmed=unconfirmed, packages=packages,
                     open_questions=open_questions, needs=needs, settled=settled, not_joined=not_joined)


def clean(text: str) -> str:
    """Text of the AI for a report: no hidden characters, no passwords."""
    return "\n".join(visible(line) for line in hide_secrets(text)[0].split("\n")).strip()


def merge_copies(findings: List[Json]) -> List[Json]:
    """The same problem in identical copies of a file is one finding. Other findings stay as they are."""
    result: Dict[Tuple[Any, ...], Json] = {}
    for finding in findings:
        place = finding.pop("place", None)
        key = (place, finding["line"], squeeze(finding["problem"]).lower(), finding["severity"])
        first = result.setdefault(key, finding)
        if first is not finding and finding["path"] not in [first["path"], *first.get("also_in", [])]:
            first.setdefault("also_in", []).append(finding["path"])
    return list(result.values())


# ---- 10 REPORT ----

VERDICTS = {
    "no_result": "NO RESULT, the review is not complete",
    "changes_needed": "changes needed",
    "ok_with_remarks": "OK, with remarks",
    "ok": "OK",
}


def too_long_lines(gathered: Json) -> List[str]:
    """Changed lines of which the AI saw only the beginning."""
    return [f"{show_path(x['path'])}:{x['line']}" + (" before the change" if x["side"] == "old" else "")
            + f": only the first {MAX_LINE_CHARS} characters were shown" for x in gathered["too_long"]]


def undecided_tests(measured: Json) -> List[str]:
    """Tests that belong to the change and say neither yes nor no, because the time was over."""
    return [f"{x['tool']}: {x['reason']}" for x in measured["results"]
            if not x["tool"].startswith("lint") and re.search(r"^stopped after|no time left", x.get("reason") or "")]


def failed_tests(measured: Json) -> Tuple[List[Json], List[Json]]:
    """Tools that speak against the change without any AI, and those that only deserve a remark."""
    ran = [x for x in measured["results"] if x["status"] != "NOT_RUN"]
    tests = [x for x in ran if not x["tool"].startswith("lint") and x["exit"]]
    against = [x for x in tests if x.get("reason", "").startswith(("NEW", "new test"))]
    remarks = [x for x in tests if x not in against and not x.get("reason", "").endswith("with the same lines")]
    return against, remarks + [x for x in ran if x["tool"].startswith("lint") and x["output"]]


def report(run: Run) -> Json:
    """How do we tell it?"""
    verified = run.read("verified")
    if verified["status"] == "FAILED":
        return no_result(run, f"the check of the findings failed: {verified['reason']}")
    scope, gathered, measured = run.read("scope"), run.read("material"), run.read("measure")
    accepted, unconfirmed = verified["accepted"], verified["unconfirmed"]
    counts = {s: sum(f["severity"] == s for f in accepted) for s in SEVERITIES}
    counts["unconfirmed"] = len(unconfirmed)

    refused = {w["target"] for w in gathered["withheld"]}
    judged = {t for p in verified["packages"] for t in p["targets"]}
    missing = [show_path(t["path"]) for t in scope["targets"]
               if t["id"] not in judged | refused and not t.get("same_as")]
    incomplete = [f"package {p['id']}: {'; '.join(p['errors'])}" for p in verified["packages"]
                  if not p["complete"] and not p.get("joins")]  # without the comparison the findings still count
    if not verified["packages"]:
        incomplete.append("there was nothing to judge")
    incomplete += [f"too large for a package: {path}" for path in missing]

    not_checked = [f"{show_path(w['path'])}: {w['reason']}" for w in gathered["withheld"]]
    not_checked += too_long_lines(gathered)
    if verified["not_joined"]:
        not_checked.append(f"the packages were not compared with each other: {verified['not_joined']}")
    not_checked += [f"question {q['question']}: {q['reason']}" for q in verified["open_questions"]]
    not_checked += [f"the AI would need {n['path']}: {n['reason']}" for n in verified["needs"]]
    not_checked += [f"{x['tool']}: {x['reason']}" for x in measured["results"] if x["status"] != "OK"]
    not_checked += [f"{s['step']}: {show_path(s['reason'])}" for s in (scope, run.read("rules"), run.read("related"))
                    if s["status"] != "OK"]
    not_checked += sorted({visible(d["reason"]) for d in (run.read(f"package-{p['id']}") for p in verified["packages"])
                           if d.get("reason")})
    against, remarks = failed_tests(measured)
    if incomplete:
        verdict = "no_result"
    elif counts["error"] or against:
        verdict = "changes_needed"
    elif counts["warning"] or counts["info"] or unconfirmed or remarks or refused or verified["open_questions"] \
            or verified["not_joined"] \
            or gathered["too_long"]:
        verdict = "ok_with_remarks"
    else:
        verdict = "ok"
    judges = [p["judged_by"] for p in verified["packages"] if p.get("judged_by")]
    rules = {r["id"]: r for r in run.read("rules")["rules"]}
    order = sorted(accepted, key=lambda f: (SEVERITIES.index(f["severity"]), f["path"] or "", f["line"] or 0))
    data = run.write("report", "REPORT", [], verdict=verdict, counts=counts, incomplete=incomplete, findings=order,
                     unconfirmed=unconfirmed, tools=[{k: x.get(k) for k in ("id", "tool", "exit", "reason", "output")}
                                                     for x in against + remarks],
                     not_checked=[visible(n) for n in not_checked],
                     judged_by=[j for n, j in enumerate(judges) if j not in judges[:n]])
    (run.folder / "report.md").write_text(as_text(data, rules), encoding="utf-8", errors="backslashreplace")
    return data


def no_result(run: Run, reason: str) -> Json:
    """The report when a step before it failed."""
    data = run.write("report", "REPORT", [reason], verdict="no_result", incomplete=[reason], findings=[], unconfirmed=[],
                     counts={**dict.fromkeys(SEVERITIES, 0), "unconfirmed": 0}, tools=[], not_checked=[], judged_by=[])
    (run.folder / "report.md").write_text(as_text(data, {}), encoding="utf-8", errors="backslashreplace")
    return data


def indented(text: str, spaces: int) -> str:
    return text.replace("\n", "\n" + " " * spaces)


def as_text(data: Json, rules: Dict[str, Json]) -> str:
    out = [f"# Review: {VERDICTS[data['verdict']]}\n\n"]
    if data["incomplete"]:
        out += ["**This review is not complete:**\n", *(f"- {i}\n" for i in data["incomplete"]), "\n"]
    counts = data["counts"]
    out.append(", ".join(f"{n} {s}" for s, n in counts.items()) + "\n")

    def show(finding: Json, label: str) -> None:
        place = finding.get("path") or "whole change"
        place += f":{finding['line']}" if finding.get("line") else ""
        out.append(f"- **{finding['severity']}** `{place}` {indented(finding['problem'], 2)} [{label}]\n")
        if finding.get("also_in"):
            out.append(f"  Also in: {', '.join(finding['also_in'])}\n")
        if finding.get("rule"):
            rule = rules[finding["rule"]]
            out.append(f"  Rule: {rule['text']} ({show_path(rule['source']['path'])}:{rule['source']['line']})\n")
        if finding.get("fix"):
            out.append(f"  Fix: {indented(finding['fix'], 2)}\n")
        if finding.get("notes"):
            out.append(f"  Note: {'; '.join(finding['notes'])}\n")

    problems = [f for f in data["findings"] if f["severity"] != "positive"]
    out.append("\n## Findings\n\n")
    for finding in problems:
        show(finding, finding["label"])
    if not problems:
        out.append("None.\n")
    if data["unconfirmed"]:
        out.append("\n## Unconfirmed: a script could not confirm the place or the evidence\n\n")
        for finding in data["unconfirmed"]:
            show({**finding, "rule": None}, visible(finding["reason"]))
    if data["tools"]:
        out.append("\n## Tools\n\n")
        for tool in data["tools"]:
            out.append(f"- `{tool['tool']}`: exit {tool['exit']}" + (f", {tool['reason']}" if tool["reason"] else "") + "\n")
            out += [f"      {visible(line)}\n" for line in tool["output"].split("\n") if line]
    good = [f for f in data["findings"] if f["severity"] == "positive"]
    if good:
        out += ["\n## Done well\n\n", *(f"- {indented(f['problem'], 2)}\n" for f in good)]
    if data["not_checked"]:
        out += ["\n## Not checked\n\n", *(f"- {n}\n" for n in data["not_checked"])]
    judges = [", ".join(str(v) for v in j.values()) for j in data["judged_by"]]
    out.append(f"\nJudged by: {'; '.join(judges) or 'unknown'}\n")
    return "".join(out)


def finish(run: Run) -> Json:
    """VERIFY and REPORT. Any failure ends in the verdict no_result."""
    for old in ("verified.json", "report.json", "report.md"):
        if (run.folder / old).exists():
            (run.folder / old).unlink()
    try:
        verify(run)
        return report(run)
    except (StepError, OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        return no_result(run, f"a step failed: {visible(str(error) or type(error).__name__)}")
