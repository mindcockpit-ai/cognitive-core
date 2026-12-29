"""Step JUDGE: hand each package to an AI client and store its answer (#460, #463).

The only step with an AI. The client gets text and returns text: it has no
tools, runs in an empty folder and never sees the project. One connector per
client; there is no fallback to another client or model. CC_REVIEW_CLIENTS in
the project's conf names the allowed clients, without it only "claude" is.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, NamedTuple, Optional, Tuple

from cc_base import PRIVATE_ENV, Json, Run, StepError, conf_value
from cc_collect import join
from cc_verify import RESULTS, SEVERITIES, answer_errors, clean

ZWSP = "\u200b"
MAX_USD, MAX_TOKENS = 20, 5_000_000  # a slip in a setting must not cost more
ROLE = "You review a software change. You have no tools: judge only the text in the message. Answer with one JSON object."
TASK = """

# Your answer

Judge the change above. Report real problems of this change, also when something is missing. Do not guess: \
if you cannot see something, use "cannot_tell" or name the file in "needs".

- Answer every question once, in the given order: {questions}.
- Write each problem once, at the first question it belongs to. Later questions name its ID in "refers".
- "result": "findings" when there are findings or refers, "nothing_found", or "cannot_tell" with a "reason".
- "severity": "error" = must be fixed before the merge; "warning" = should be fixed; "info" = minor; \
"positive" = done well, at most 3.
- "path" and "line": where the problem is, with the number that stands before the line. For something that is missing, \
name the file where it belongs or shows, and set "line" and "quote" to null.
- "quote": copied from that line, without its number, enough to recognise it.
- "problem": at most two sentences, what is wrong and what happens. "fix": one sentence, or null.
- "rule": the ID of a broken rule (R...), or null.
- "evidence": IDs in square brackets or of tool results that show the problem (M..., L..., X...).
- "needs": at most 5 files that you would have to see to answer better, or an empty list.

The form:
{{"answers": [{{"question": "{first}", "result": "findings", "reason": null, "refers": [], "findings": [
  {{"id": "F1", "path": "a.sh", "line": 12, "quote": "text of line 12", "severity": "warning", "rule": null,
   "problem": "...", "fix": "...", "evidence": ["M1"]}}]}}],
 "needs": [{{"path": "b.sh", "reason": "..."}}]}}
"""


class Reply(NamedTuple):
    answer: Any           # parsed object, or None
    error: Optional[str]  # why there is no answer
    usage: Json           # tokens, cost, models


class Request(NamedTuple):
    prompt: str
    schema: Json
    model: str
    budget: float         # what is left, in the unit of the client
    seconds: int
    schema_file: str = "schema.json"


# ---- Form ----

def schema(questions: List[str]) -> Json:
    text, optional = {"type": "string"}, {"type": ["string", "null"]}
    texts = {"type": "array", "items": text}

    def fixed(**properties: Json) -> Json:
        return {"type": "object", "properties": properties, "required": list(properties), "additionalProperties": False}

    finding = fixed(id=text, path=optional, line={"type": ["integer", "null"]}, quote=optional,
                    severity={"type": "string", "enum": SEVERITIES}, rule=optional, problem=text, fix=optional,
                    evidence=texts)
    answer = fixed(question={"type": "string", "enum": questions}, result={"type": "string", "enum": sorted(RESULTS)},
                   reason=optional, refers=texts, findings={"type": "array", "items": finding})
    return fixed(answers={"type": "array", "items": answer}, needs={"type": "array", "items": fixed(path=text, reason=text)})


def parse(text: str) -> Any:
    """The JSON object in a text answer, also inside a code fence."""
    first, last = text.find("{"), text.rfind("}")
    if first < 0 or last < first:
        raise ValueError("no JSON object")
    return json.loads(text[first:last + 1])


def without_marks(value: Any) -> Any:
    if isinstance(value, str):
        return value.replace("@" + ZWSP, "@")
    if isinstance(value, list):
        return [without_marks(v) for v in value]
    return {k: without_marks(v) for k, v in value.items()} if isinstance(value, dict) else value


# ---- Clients ----

def claude_command(request: Request) -> List[str]:
    """Checked with Claude Code 2.1.358. Uses the login of the user, no API key."""
    return ["claude", "-p", "--model", request.model, "--tools", "", "--safe-mode", "--setting-sources", "",
            "--strict-mcp-config", "--disable-slash-commands", "--no-chrome", "--no-session-persistence",
            "--permission-mode", "dontAsk", "--system-prompt", ROLE, "--max-budget-usd", f"{request.budget:.2f}",
            "--json-schema", json.dumps(request.schema, separators=(",", ":")), "--output-format", "json"]


def claude_reply(output: str) -> Reply:
    data = json.loads(output)
    if isinstance(data, list):  # some versions print all events
        data = next((e for e in reversed(data) if isinstance(e, dict) and e.get("type") == "result"), {})
    models = data.get("modelUsage") or {}

    def total(field: str) -> int:
        return sum(m.get(field) or 0 for m in models.values())

    usage = {"input": total("inputTokens"), "output": total("outputTokens"), "cache_read": total("cacheReadInputTokens"),
             "cache_creation": total("cacheCreationInputTokens"), "cost_usd": data.get("total_cost_usd"),
             "turns": data.get("num_turns"), "models": sorted(models)}
    if data.get("is_error") or data.get("subtype") != "success":
        return Reply(None, f"client reported {data.get('subtype') or 'no result'}", usage)
    if isinstance(data.get("structured_output"), dict):
        return Reply(data["structured_output"], None, usage)
    try:
        return Reply(parse(data.get("result") or ""), None, usage)
    except ValueError as error:
        return Reply(None, f"the answer is not valid JSON: {error}", usage)


# Switched off one by one: there is no option for "no tools"
CODEX_OFF = """shell_tool unified_exec view_image apps plugins browser_use computer_use image_generation multi_agent goals
    hooks sleep_tool tool_suggest code_mode_host""".split()
CODEX_TEXT = {"agent_message", "reasoning"}  # items of the event stream that are not the use of a tool


def codex_command(request: Request) -> List[str]:
    """Checked with codex 0.180.0, in its source and with `codex debug prompt-input`. Uses the login of the user.

    Some tools stay on offer: "exec" (JavaScript without files or network of its own; from it "apply_patch" and the
    lists of MCP resources), "wait", "list_agent_models" and those for other agents. The sandbox lets none of them
    write. With --json every call appears in the event stream, also one that was interrupted: see codex_reply.
    """
    off = [x for name in CODEX_OFF for x in ("--disable", name)]
    settings = {"developer_instructions": json.dumps(ROLE), "project_doc_max_bytes": "0",
                "include_permissions_instructions": "false", "include_environment_context": "false",
                "skills.include_instructions": "false",
                "features.rollout_budget": f"{{enabled=true,limit_tokens={int(request.budget)},reminder_at_remaining_tokens=[]}}"}
    return ["codex", "exec", "--json", "--model", request.model, "--sandbox", "read-only", "--ephemeral",
            "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules", "--no-subagents", "--web-search", "disabled",
            *off, *[x for k, v in settings.items() for x in ("-c", f"{k}={v}")], "--output-schema", request.schema_file, "-"]


def codex_reply(output: str) -> Reply:
    """Only text may come back. Any other item, also an unknown one, counts as the use of a tool."""
    tools: List[str] = []
    errors: List[str] = []
    text, usage, done = "", {}, False
    for line in output.splitlines():
        if not line.strip():
            continue
        event = json.loads(line)
        kind, item = event["type"], event.get("item") or {}
        if kind in ("item.started", "item.updated", "item.completed"):
            if item["type"] == "agent_message":
                text = item.get("text") or text
            elif item["type"] == "error":
                errors += [] if item.get("severity") == "warning" else [f"!{item.get('message')}"]
            elif item["type"] not in CODEX_TEXT:
                tools.append(str(item.get("tool") or item.get("name") or item["type"]))
        elif kind == "turn.completed":
            used, done = event["usage"], True
            cached = used.get("cached_input_tokens") or 0
            usage = {"input": max(0, (used.get("input_tokens") or 0) - cached), "output": used.get("output_tokens") or 0,
                     "cache_read": cached, "cache_creation": 0}
        elif kind in ("turn.failed", "error"):
            errors.append(str((event.get("error") or event).get("message")))
        elif kind not in ("thread.started", "turn.started"):
            tools.append(f"unknown event {kind}")
    if not output.strip():
        raise ValueError("no events")
    if tools:
        return Reply(None, f"the client used a tool: {', '.join(dict.fromkeys(tools))}", usage)
    final = [e[1:] for e in errors if e.startswith("!")]  # for example: another model took over
    if final or not done:  # an error before a completed turn was only a repeated connection
        return Reply(None, f"client reported: {(final or errors or ['no result'])[-1][:200]}", usage)
    try:
        return Reply(parse(text), None, usage)
    except ValueError as error:
        return Reply(None, f"the answer is not valid JSON: {error}", usage)


def codex_notes() -> List[str]:
    """codex adds the user's own instructions to every prompt, and no option stops it."""
    home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    for name in ("AGENTS.override.md", "AGENTS.md"):
        file = home / name
        if file.is_file() and file.read_bytes().strip():
            return [f"codex adds your personal {name} ({file.stat().st_size} bytes) to the prompt"]
    return []


class Client(NamedTuple):
    command: Callable[[Request], List[str]]
    reply: Callable[[str], Reply]
    model: "re.Pattern[str]"
    unit: str                               # of the budget: "usd" or "tokens"
    version: str = ""                       # the only one that is known to report every use of a tool
    keep: Tuple[str, ...] = ()              # variables it needs, although they look private
    notes: Callable[[], List[str]] = list   # what the user should know before a call


CLIENTS: Dict[str, Client] = {
    "claude": Client(claude_command, claude_reply, re.compile(r"claude-[a-z0-9-]+"), "usd"),
    "codex": Client(codex_command, codex_reply, re.compile(r"gpt-\d[a-z0-9.-]*"), "tokens", "0.180.0", ("CODEX_HOME",),
                    codex_notes),
}


def check_client(run: Run, name: str) -> None:
    """Is this client known, and does the project allow it?"""
    if name not in CLIENTS:
        raise StepError(f"unknown client '{name}' (known: {', '.join(CLIENTS)})")
    allowed = (conf_value(run.settings, "CC_REVIEW_CLIENTS") or "claude").split()
    if name not in allowed:
        raise StepError(f"client '{name}' is not allowed: CC_REVIEW_CLIENTS in cognitive-core.conf does not name it")


def check_version(name: str, program: str, env: Dict[str, str], folder: str) -> None:
    wanted = CLIENTS[name].version
    if not wanted:
        return
    try:
        answer = subprocess.run([program, "--version"], cwd=folder, env=env, stdin=subprocess.DEVNULL, capture_output=True,
                                text=True, timeout=20, check=False).stdout
    except (OSError, subprocess.SubprocessError) as error:
        raise StepError(f"client '{name}' does not tell its version: {error}") from error
    found = re.search(r"\d+\.\d+\.\d+\S*", answer)
    if not found or found.group() != wanted:
        raise StepError(f"client '{name}' has version {found.group() if found else 'unknown'}, but only {wanted} was checked: "
                        "another one may offer tools that nobody notices")


def call(name: str, request: Request) -> Reply:
    """One call in an empty folder. The prompt goes in on stdin."""
    client = CLIENTS[name]
    program = shutil.which(name)
    if not program:
        raise StepError(f"client '{name}' is not installed")
    env = {k: v for k, v in os.environ.items() if k in client.keep or not PRIVATE_ENV.search(k) and not k.startswith("CLAUDE")}
    env.update(CLAUDE_CODE_DISABLE_AUTO_MEMORY="1", CLAUDE_CODE_DISABLE_BACKGROUND_TASKS="1")
    with tempfile.TemporaryDirectory(prefix="cc-judge.") as outer:
        folder = str(Path(outer) / "empty")
        file = Path(outer) / "schema.json"
        file.write_text(json.dumps(request.schema), encoding="utf-8")
        request = request._replace(schema_file=str(file))
        check_version(name, program, env, outer)
        # An own empty repository stops the search for rules in the folders above
        subprocess.run(["git", "init", "-q", "--template=", folder], check=True, env=env, stdout=subprocess.DEVNULL)
        process = subprocess.Popen([program, *client.command(request)[1:]], cwd=folder, env=env, stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        try:
            output, errors = process.communicate(request.prompt.encode("utf-8", "replace"), timeout=request.seconds)
        except subprocess.TimeoutExpired:
            return Reply(None, f"stopped after {request.seconds} seconds, tokens unknown", {})
        finally:  # also after Ctrl-C: a client left behind would go on spending
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            process.wait()
    try:
        reply = client.reply(output.decode("utf-8", "replace"))
    except (ValueError, AttributeError, TypeError, KeyError):
        detail = errors.decode("utf-8", "replace").strip().split("\n")[-1][:200]
        return Reply(None, f"client '{name}' failed (exit {process.returncode}): {detail or 'no readable output'}", {})
    if process.returncode != 0 and not reply.error:
        return Reply(None, f"client '{name}' ended with exit {process.returncode}", reply.usage)
    return reply


# ---- 7 JUDGE ----

def prompt_for(package: Json, questions: List[str]) -> str:
    text = package["text"] + TASK.format(questions=", ".join(questions), first=questions[0])
    # Clients attach files named as @path, some without using a tool
    return text.replace("@", "@" + ZWSP)


def package_names(run: Run) -> List[str]:
    return sorted((p.stem for p in run.folder.glob("package-P*.json")), key=lambda n: int(n.rsplit("P", 1)[1]))


def compare(run: Run, answers: List[Json]) -> Json:
    """The package that compares the others, made from their answers."""
    def line(text: Any) -> str:
        return " ".join(clean(str(text)).split())

    found, unanswered, wanted = [], [], []
    for answer in answers:
        for part in answer["answers"]:
            if part["result"] == "cannot_tell":
                unanswered.append((answer["package"], part["question"], line(part["reason"])))
            found += [f"{answer['package']}, {f['severity']}, {line(f['path'] or 'whole change')}:{f['line'] or '-'}: {line(f['problem'])}"
                      for f in part.get("findings", []) if f["severity"] != "positive"]
        needs = answer.get("needs")
        wanted += list(dict.fromkeys(re.sub(r"^\./", "", str(n.get("path"))) for n in needs[:5] if isinstance(n, dict))) \
            if isinstance(needs, list) else []
    return join(run, found, unanswered, wanted)


def judge(run: Run, client: str, model: str, budget: float, seconds: int = 600) -> Json:
    """What is wrong or missing? One call per package, one more when the form is wrong.

    Several packages: one last call compares them.
    """
    check_client(run, client)
    in_tokens = CLIENTS[client].unit == "tokens"
    if not CLIENTS[client].model.fullmatch(model):
        raise StepError(f"'{model}' is not a full model id")
    most = MAX_TOKENS if in_tokens else MAX_USD
    if not 0 < budget <= most:  # false for "nan" too
        raise StepError(f"the budget must be above 0 and at most {most}")
    for name in package_names(run):
        if run.read(name).get("joins"):  # from an earlier start
            (run.folder / f"{name}.json").unlink()
    names = package_names(run)
    if not names:
        raise StepError("there is no package")
    for old in run.folder.glob("answer-P*.json"):
        old.unlink()
    calls: List[Json] = []
    spent = 0.0
    failed: List[str] = []

    def ask(package: Json) -> Optional[Json]:
        """The answer, or None when there is no complete one."""
        nonlocal spent
        questions = package.get("questions") or [q["id"] for q in run.settings["questions"]]
        first = prompt_for(package, questions)
        prompt, answer, problems = first, None, ["the budget is used up"]
        for attempt in (1, 2):
            left = budget - spent
            if left < (1 if in_tokens else 0.01):
                break
            begin = time.monotonic()
            reply = call(client, Request(prompt, schema(questions), model, left, seconds))
            cost = reply.usage.get("cost_usd") if not in_tokens else \
                reply.usage["input"] + reply.usage["output"] if reply.usage else None
            spent += left if cost is None else cost  # without a count the worst is assumed
            others = [m for m in reply.usage.get("models", []) if m != model]
            answer = None
            if reply.error:
                problems = [reply.error]
            elif others:
                problems = [f"another model answered: {', '.join(others)}"]
            else:
                answer = without_marks(reply.answer)
                answer = {"step": "JUDGE", "format": 1, "status": "OK", "package": package["id"], "round": 1,
                          "judged_by": {"client": client, "model": model},
                          **(answer if isinstance(answer, dict) else {"answers": answer})}
                problems = answer_errors(answer, package, questions)
            calls.append({"package": package["id"], "attempt": attempt, "seconds": round(time.monotonic() - begin),
                          "problems": problems, **reply.usage})
            # Only a wrong form is worth a second try, a failed client or a used-up limit is not
            if not problems or (answer is None and "not valid JSON" not in problems[0]):
                break
            prompt = (first + "\nYour last answer had the wrong form. Give the complete answer again. What was wrong:\n"
                      + "".join(f"- {p}\n" for p in problems[:20])).replace("@" + ZWSP, "@").replace("@", "@" + ZWSP)
        if problems:
            failed.append(f"{package['id']}: {'; '.join(problems)}")
        if answer is None:
            answer = {"step": "JUDGE", "format": 1, "status": "FAILED", "reason": problems[0], "package": package["id"],
                      "round": 1, "judged_by": {"client": client, "model": model}, "answers": []}
        run.save(f"answer-{package['id']}-1", answer)
        return None if problems else answer

    answers = [ask(run.read(name)) for name in names]
    complete = [a for a in answers if a is not None]
    if len(names) > 1 and len(complete) == len(names):  # without all answers there is no result anyway
        ask(compare(run, complete))
    totals = {k: sum(c.get(k) or 0 for c in calls) for k in ("input", "output", "cache_read", "cache_creation", "cost_usd", "seconds")}
    if in_tokens:
        totals["cost_usd"] = None  # the client does not report it
    return run.write("judge", "JUDGE", failed, client=client, model=model, total=totals, calls=calls,
                     notes=CLIENTS[client].notes(), **{"budget_tokens" if in_tokens else "budget_usd": budget})
