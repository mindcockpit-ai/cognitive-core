"""Step JUDGE: hand each package to an AI client and store its answer (#460).

The only step with an AI. The client gets text and returns text: it has no
tools, runs in an empty folder and never sees the project. One connector per
client; there is no fallback to another client or model.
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
from typing import Any, Callable, Dict, List, NamedTuple, Optional

from cc_base import PRIVATE_ENV, Json, Run, StepError
from cc_verify import RESULTS, SEVERITIES, answer_errors

ZWSP = "\u200b"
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
    budget: float
    seconds: int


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
             "cache_creation": total("cacheCreationInputTokens"), "cost_usd": data.get("total_cost_usd") or 0,
             "turns": data.get("num_turns"), "models": sorted(models)}
    if data.get("is_error") or data.get("subtype") != "success":
        return Reply(None, f"client reported {data.get('subtype') or 'no result'}", usage)
    if isinstance(data.get("structured_output"), dict):
        return Reply(data["structured_output"], None, usage)
    try:
        return Reply(parse(data.get("result") or ""), None, usage)
    except ValueError as error:
        return Reply(None, f"the answer is not valid JSON: {error}", usage)


class Client(NamedTuple):
    command: Callable[[Request], List[str]]
    reply: Callable[[str], Reply]
    model: "re.Pattern[str]"


CLIENTS: Dict[str, Client] = {
    "claude": Client(claude_command, claude_reply, re.compile(r"claude-[a-z0-9-]+")),
}


def call(name: str, request: Request) -> Reply:
    """One call in an empty folder. The prompt goes in on stdin."""
    client = CLIENTS[name]
    program = shutil.which(name)
    if not program:
        raise StepError(f"client '{name}' is not installed")
    env = {k: v for k, v in os.environ.items() if not PRIVATE_ENV.search(k) and not k.startswith("CLAUDE")}
    env.update(CLAUDE_CODE_DISABLE_AUTO_MEMORY="1", CLAUDE_CODE_DISABLE_BACKGROUND_TASKS="1")
    with tempfile.TemporaryDirectory(prefix="cc-judge.") as folder:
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
    except (ValueError, AttributeError, TypeError):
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


def judge(run: Run, client: str, model: str, budget: float, seconds: int = 600) -> Json:
    """What is wrong or missing? One call per package, one more when the form is wrong."""
    if client not in CLIENTS:
        raise StepError(f"unknown client '{client}' (known: {', '.join(CLIENTS)})")
    if not CLIENTS[client].model.fullmatch(model):
        raise StepError(f"'{model}' is not a full model id")
    if budget <= 0:
        raise StepError("the budget must be above 0")
    questions = [q["id"] for q in run.settings["questions"]]
    names = sorted((p.stem for p in run.folder.glob("package-P*.json")), key=lambda n: int(n.rsplit("P", 1)[1]))
    if not names:
        raise StepError("there is no package")
    for old in run.folder.glob("answer-P*.json"):
        old.unlink()
    calls: List[Json] = []
    spent = 0.0
    failed: List[str] = []
    for name in names:
        package = run.read(name)
        first = prompt_for(package, questions)
        prompt, answer, problems = first, None, ["the budget is used up"]
        for attempt in (1, 2):
            left = budget - spent
            if left < 0.01:
                break
            begin = time.monotonic()
            reply = call(client, Request(prompt, schema(questions), model, left, seconds))
            spent += reply.usage.get("cost_usd", 0)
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
    totals = {k: sum(c.get(k) or 0 for c in calls) for k in ("input", "output", "cache_read", "cache_creation", "cost_usd", "seconds")}
    return run.write("judge", "JUDGE", failed, client=client, model=model, budget_usd=budget, total=totals, calls=calls)
