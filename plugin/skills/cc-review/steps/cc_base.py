"""Shared parts of the cc- steps: deny list, git access, files and the run folder (#460)."""
from __future__ import annotations

import ast
import fnmatch
import json
import os
import re
import subprocess
import unicodedata
from functools import lru_cache
from itertools import repeat
from pathlib import Path
from typing import Any, Dict, Iterable, Iterator, List, NamedTuple, Optional, Tuple

from cc_units import KINDS, LANGUAGES, Unit, unit_around, units

Json = Dict[str, Any]
Span = Tuple[int, int]

MAX_FILE_BYTES = 512 * 1024
MAX_TREE_BYTES = 64 * 1024 * 1024
MAX_LINE_CHARS = 2000


class StepError(Exception):
    """A step cannot do its work."""


# ---- Safety: which files may be read, which text is hidden ----

# Together the two lists equal DEFAULT_DENY in core/skills/delegate/delegate.sh
# (a test compares them). Always refused:
DENY_ALWAYS = """
    .env* *.env *.env.*
    *.pem *.pem.* *.key *.key.* *_key *.p8 *.p12 *.pfx *.pkcs12 *.ppk *.asc *.gpg
    *.jks *.jceks *.keystore *.keytab *.kdbx *.ovpn
    *.crt *.cer *.der *.p7b *.csr
    id_rsa* id_dsa* id_ecdsa* id_ed25519*
    .ssh .gnupg .aws .azure .gcloud .kube .docker .git
    .netrc* _netrc .npmrc* .yarnrc.yml .pypirc .pgpass .my.cnf .git-credentials
    .dockercfg .s3cfg .boto .terraformrc .mcp.json auth.json gh/hosts.yml
    kubeconfig* *.kubeconfig *.tfstate* *.tfvars*
    service-account*.json service_account*.json *adminsdk*
    cognitive-core.conf*
""".split()
# Refused by name, except for a changed source or text file. Its content is
# searched for passwords and keys instead: a script that handles secrets
# usually has "secret" in its name and is worth a review.
DENY_BY_NAME = """
    *credential* *secret* *passwd* *password* *vault_pass* *vault-token*
    *api_key* *api-key* *apikey* *token *token.* *tokens *tokens.* *token[-_]* *tokens[-_]*
""".split()
SOURCE_SUFFIXES = {
    ".sh", ".bash", ".zsh", ".py", ".js", ".jsx", ".ts", ".tsx", ".mjs", ".cjs", ".java", ".kt",
    ".go", ".rs", ".rb", ".php", ".pl", ".pm", ".c", ".h", ".cc", ".cpp", ".hpp", ".cs", ".swift",
    ".scala", ".sql", ".vue", ".html", ".htm", ".css", ".scss", ".jsp", ".t", ".md", ".rst", ".adoc",
}

# The first line of a key alone is an example or a pattern; a key also has its data
PRIVATE_KEY = re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----[\s\S]{0,400}?[A-Za-z0-9+/=]{32}"
                         r"|PuTTY-User-Key-File-\d[\s\S]{0,400}?[A-Za-z0-9+/=]{32}")
SECRET_WORD = r"(?:passw(?:or)?d|passwd|secret|token|api[_-]?key|credential)"
SECRETS = [
    re.compile(r"://[^\s/:@'\"<>$(){}\[\]]+:([^\s/@'\"<>$(){}\[\]]{3,})@"),
    re.compile(r"((?:gh[opusr]_|github_pat_|glpat-|npm_)[A-Za-z0-9_-]{20,})"),
    re.compile(r"\b(sk-[A-Za-z0-9_-]{20,}|xox[abprs]-[A-Za-z0-9-]{10,})"),
    re.compile(r"\b((?:AKIA|ASIA)[0-9A-Z]{16})\b"),
    re.compile(r"\b(AIza[A-Za-z0-9_-]{35})"),
    re.compile(r"\b(eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+)"),
    re.compile(r"(?i)" + SECRET_WORD + r"[\w-]*[\"']?\s*[:=]+\s*[\"']([^\"'\s$<>{}]{8,})[\"']"),
    # Without quotes only a value with a digit counts, a name like get_token does not
    re.compile(r"(?i)" + SECRET_WORD + r"[\w-]*\s*[:=]\s*(?=[^\s]*\d)([^\s\"'$<>{}()\[\],;]{8,})\s*$"),
]
EXAMPLES = {"secret", "password", "passwd", "pass", "token", "changeme", "example", "your-token", "your_token"}
# Variables that no other program gets from us
PRIVATE_ENV = re.compile(rf"(?i){SECRET_WORD}|_KEY$|_AUTH|^(GH|GITHUB|GIT|ANTHROPIC|CLAUDE|OPENAI|CODEX)_")
# Variables with the address of a database or a service: tests of a change do not get them either
SERVICE_ENV = re.compile(r"(?i)_(URL|URI|DSN)$|^(URL|DSN|DB|HOSTALIASES)$|^(PG[A-Z]|DB_|DATABASE|POSTGRES|MYSQL|MARIADB|"
                         r"MONGO|REDIS|AMQP|RABBITMQ|KAFKA|ELASTIC|MSSQL|ORACLE_|TNS_|SQLALCHEMY|DJANGO_DB|SPRING_|"
                         r"JDBC|AWS_|AZURE_|GOOGLE_|GCP_|CLOUDSDK_|DOCKER_|KUBE)")
HIDDEN = "[HIDDEN: possible password or key]"


def denied_by(path: str, globs: Iterable[str]) -> Optional[str]:
    """The first glob that matches the path, one of its folders, or everything below."""
    parts = path.lower().split("/")
    for entry in globs:
        glob = entry.lower()
        while glob.startswith(("./", "/", "**/")):
            glob = glob.split("/", 1)[1]
        glob = re.sub(r"(/\*\*)?/?$", "", glob)
        width = glob.count("/") + 1
        for start in range(len(parts) - width + 1):
            if fnmatch.fnmatchcase("/".join(parts[start:start + width]), glob):
                return entry
        if "/" in glob and "**" in glob and fnmatch.fnmatchcase("/" + "/".join(parts), "*/" + glob.replace("**/", "*")):
            return entry
    return None


def setting(conf: Path, key: str) -> Optional[str]:
    """A setting of a conf file."""
    return setting_in(conf.read_text(encoding="utf-8", errors="replace"), key, conf.name)


def setting_in(text: str, key: str, name: str) -> Optional[str]:
    """A setting in the text of a conf file, which is never executed.

    The value must be one quoted string. "$1" may stand in it, other variables may not.
    """
    text = text.replace("\r\n", "\n")
    line = rf"^[ \t]*(?:export[ \t]+)?{key}"
    found = re.findall(line + r"\+?=.*$", text, re.M)
    if not found:
        return None
    value = re.findall(line + r"""=(?:"((?:[^"$`\\]|\\?\$1(?!\d))*)"|'([^']*)')[ \t]*(?:\#.*)?$""", text, re.M)
    if len(found) != 1 or len(value) != 1:
        raise StepError(f"{key} in {name} cannot be read safely: use one plain quoted string")
    return (value[0][0].replace("\\$1", "$1") or value[0][1]).strip()


CONF_FILES = ("cognitive-core.conf", ".claude/cognitive-core.conf")


def conf_source(repo: Path, base: str, head: str) -> Json:
    """Where the settings of a review come from.

    A change must not weaken its own review. So a conf that git knows counts as it is in the base commit,
    and one that only the change adds does not count yet. Only a conf outside git is read from the folder.
    """
    return (conf_sources(repo, base, head) or [{"file": None, "commit": None, "from": "defaults"}])[0]


def conf_sources(repo: Path, base: str, head: str) -> List[Json]:
    """All conf files that count, the one with the settings first: a new file of the change hides none of them."""
    def tracked(commit: str, name: str) -> bytes:
        return git(repo, "ls-tree", "-z", "--full-tree", commit, "--", name)

    found = []
    for name in CONF_FILES:
        entry = tracked(base, name)
        if entry and not entry.startswith(b"100"):
            raise StepError(f"{name} is not a plain file in the base commit")
        if entry:
            found.append({"file": name, "commit": base, "from": "base"})
    return found + [{"file": name, "commit": None, "from": "folder"} for name in CONF_FILES
                    if (repo / name).is_file() and not tracked(base, name) and not tracked(head, name)]


def conf_value(settings: Json, key: str) -> Optional[str]:
    """A setting of the project. `settings` are those of the run."""
    repo, source = Path(settings["repo"]), settings["conf"]
    if source["from"] == "defaults":
        return None
    if source["from"] == "folder":
        return setting(repo / source["file"], key)
    text = git(repo, "show", f"{source['commit']}:{source['file']}").decode("utf-8", "replace")
    return setting_in(text, key, Path(source["file"]).name)


def project_deny(repo: Path, base: str, head: str) -> List[str]:
    """The files of all conf files that count: one more entry can only hold back more."""
    globs: List[str] = []
    for source in conf_sources(repo, base, head):
        listed = conf_value({"repo": str(repo), "conf": source}, "CC_DELEGATE_DENY") or ""
        globs += [glob for glob in listed.split() if glob not in globs]
    for glob in globs:
        if re.search(r"[{}!,;~$\\'\"]|\.\.", glob):
            raise StepError(f"CC_DELEGATE_DENY: '{glob}' is not supported")
    return globs


def hide_secrets(text: str) -> Tuple[str, List[int]]:
    """Replace possible passwords and keys. Returns the text and the changed lines."""
    lines, hidden = text.split("\n"), []

    def replace(match: "re.Match[str]") -> str:
        value = match.group(1)
        if value.lower() in EXAMPLES or len(set(re.sub(r"^[a-z_]+[-_]", "", value))) < 5:  # AAAA..., xxxx
            return match.group(0)
        start, end = match.start(1) - match.start(0), match.end(1) - match.start(0)
        return match.group(0)[:start] + HIDDEN + match.group(0)[end:]

    for number, line in enumerate(lines, 1):
        new = line
        for pattern in SECRETS:
            new = pattern.sub(replace, new)
        if new != line:
            lines[number - 1] = new
            hidden.append(number)
    return "\n".join(lines), hidden


VALUE = "[value hidden]"
SETTING = re.compile(r"""^(\s*(?:(?:[#;]|//|--|-)\s*)*(?:export\s+|set\s+)?)(["']?)([A-Za-z_][\w.\[\]-]*)\2(\s*[=:])(.*)$""")
RANDOM = re.compile(r"(?=.*[a-z])(?=.*[A-Z])(?=.*\d).{20,}|.{60,}")


def is_example(path: str) -> bool:
    return path.lower().endswith(".example")


def names_only(text: str) -> str:
    """An example of a settings file: names and comments stay, every value is hidden.

    A line that is neither (a value of several lines, a list, a key) is hidden completely.
    """
    out: List[str] = []
    open_quote = ""   # the value goes on in the next line
    for line in text.split("\n"):
        if open_quote:
            out.append(VALUE)
            if open_quote == "\\":
                open_quote = "\\" if line.rstrip().endswith("\\") else ""
            elif line.count(open_quote) % 2:
                open_quote = ""
            continue
        found = SETTING.match(line)
        if found and not RANDOM.fullmatch(found.group(3)):
            value = found.group(5).strip()
            before, mark, name, sign = found.groups()[:4]
            out.append(f"{before}{mark}{name}{mark}{sign}" + (f" {VALUE}" if value else ""))
            quote = re.match(r"\"\"\"|\'\'\'|[\"\']", value)
            if quote and value.count(quote.group()) % 2:
                open_quote = quote.group()
            elif value.endswith("\\"):
                open_quote = "\\"
        elif not line.strip() or re.match(r"\s*(#|;|//|--\s)", line) or re.fullmatch(r"\s*\[[\w .:-]{1,60}\]\s*|\s*[\[\]{}],?\s*", line):
            out.append(line)
        else:
            out.append(VALUE)
    return "\n".join(out)


def safe_text(path: str, text: str) -> Tuple[str, List[int]]:
    """The text of a file as it may be shown, and the lines where a password or key was replaced."""
    return hide_secrets(names_only(text) if is_example(path) else text)


def visible(line: str) -> str:
    """Show control and direction characters, so that text cannot hide from the reader."""
    if len(line) > MAX_LINE_CHARS:
        line = line[:MAX_LINE_CHARS] + f" [cut, {len(line)} characters]"
    return "".join(c if c == "\t" or unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Zl", "Zp")
                   else f"<U+{ord(c):04X}>" for c in line)


# ---- git ----

def git(repo: Path, *args: str, stdin: Optional[bytes] = None) -> bytes:
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(LC_ALL="C", GIT_OPTIONAL_LOCKS="0", GIT_NO_LAZY_FETCH="1")
    command = ["git", "--no-pager", "--no-replace-objects", "-c", "core.fsmonitor=false", "-C", str(repo), *args]
    done = subprocess.run(command, input=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, check=False)
    if done.returncode != 0:
        raise StepError(f"git {args[0]} failed: {done.stderr.decode('utf-8', 'replace').strip()}")
    return done.stdout


def git_diff(repo: Path, base: str, head: str, *args: str) -> bytes:
    return git(repo, "diff", "--no-ext-diff", "--no-textconv", "--no-color", "--diff-algorithm=myers",
               "--no-indent-heuristic", "--ignore-submodules=none", "--no-relative", "-O/dev/null",
               "--inter-hunk-context=0", "-M50%", "-l1000", *args, base, head, "--")


def decode_path(raw: bytes) -> str:
    return raw.decode("utf-8", "surrogateescape")


class Entry(NamedTuple):
    path: str
    mode: str
    blob: str
    size: int


def read_tree(repo: Path, commit: str) -> Dict[str, Entry]:
    entries = {}
    for item in git(repo, "ls-tree", "-r", "-z", "-l", "--full-tree", commit).split(b"\0"):
        if item:
            meta, raw = item.split(b"\t", 1)
            mode, _, blob, size = meta.decode().split()
            path = decode_path(raw)
            entries[path] = Entry(path, mode, blob, int(size) if size != "-" else 0)
    return entries


def read_blobs(repo: Path, blobs: Iterable[str]) -> Dict[str, Optional[str]]:
    """Text of each blob, None for a binary one."""
    wanted = sorted(set(blobs))
    if not wanted:
        return {}
    out = git(repo, "cat-file", "--batch", stdin="".join(b + "\n" for b in wanted).encode())
    texts: Dict[str, Optional[str]] = {}
    at = 0
    for blob in wanted:
        end = out.index(b"\n", at)
        header = out[at:end].split()
        if len(header) != 3:
            raise StepError(f"git object is missing: {blob}")
        size = int(header[2])
        raw = out[end + 1:end + 1 + size]
        texts[blob] = None if b"\0" in raw[:8000] else raw.decode("utf-8", "replace").replace("\r\n", "\n")
        at = end + 1 + size + 1
    return texts


# ---- Files: what a path is, and which lines belong together ----

def kind_of(path: str, text: str = "") -> str:
    suffix = Path(path).suffix.lower()
    first = text.split("\n", 1)[0]
    if suffix in (".sh", ".bash", ".zsh") or re.match(r"#!.*\b(ba|z|k|da)?sh\b", first):
        return "shell"
    if suffix == ".py" or re.match(r"#!.*\bpython", first):
        return "python"
    if suffix in (".md", ".rst", ".adoc", ".txt"):
        return "document"
    if suffix in (".json", ".yml", ".yaml", ".toml", ".ini", ".conf", ".xml", ".cfg", ".properties", ".tmpl"):
        return "config"
    return LANGUAGES.get(suffix) or ("code" if suffix in SOURCE_SUFFIXES else "other")


def is_test(path: str) -> bool:
    return bool(re.search(r"(^|/)(tests?|specs?|__tests__)/|(^|[/._-])(test|spec)[._-]|[._-](test|spec)\.[a-z]+$",
                          path.lower())
                or re.search(r"[a-z0-9](Tests?|IT|Spec)\.(java|cs|kt|scala|groovy)$|(^|/)[^/]*\.Tests?/|\.t$|(^|/)Test[A-Z]\w*\.java$", path))


def rank(path: str) -> Tuple[int, bool, str]:
    """Order for people: code and config, then tests, then documents; hidden folders last."""
    group = 2 if kind_of(path) == "document" else 1 if is_test(path) else 0
    return group, path.startswith("."), path


DEFINITIONS = {
    "shell": [re.compile(r"^\s*(?:function\s+)?([A-Za-z_][\w:-]*)\s*\(\)"),
              re.compile(r"^\s*function\s+([A-Za-z_][\w:-]*)")],
    "python": [re.compile(r"^\s*(?:async\s+)?(?:def|class)\s+(\w+)")],
    "code": [re.compile(r"^\s*(?:export\s+)?(?:default\s+)?(?:async\s+)?function\*?\s+(\w+)"),
             re.compile(r"^\s*(?:pub\s+)?(?:func|fn|sub|def)\s+(?:\([^)]*\)\s*)?(\w+)"),
             re.compile(r"^\s*(?:[a-z]+\s+)*(?:class|interface|enum|struct|trait|record|type)\s+([A-Z]\w*)"),
             re.compile(r"^\s*(?:export\s+)?(?:const|let|var)\s+(\w+)\s*=\s*(?:async\s*)?(?:\([^)]*\)|\w+)\s*(?::[^=]+)?=>"),
             re.compile(r"^\s+(?:(?:public|private|protected|static|final|abstract|override|async|synchronized)\s+)+"
                        r"[\w<>\[\],.? ]*?(\w+)\s*\(")],
}
CONSTANTS = re.compile(r"^\s*(?:export\s+|readonly\s+|local\s+|const\s+|declare\s+(?:-\w+\s+)*)*([A-Z][A-Z0-9_]{3,})\s*[:+?]?=")
WORD = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def defined_on(line: str, kind: str) -> Optional[str]:
    for pattern in DEFINITIONS.get(kind, []):
        match = pattern.match(line)
        if match:
            return match.group(1)
    return None


def definitions(text: str, kind: str, constants: bool = True) -> Dict[str, int]:
    found: Dict[str, int] = {}
    for unit in units(text, kind) if kind in KINDS else ():
        found.setdefault(unit.name, unit.first)
    real = python_blocks(text) if kind == "python" else {}  # without code that only stands in a text
    for number, line in enumerate(text.split("\n"), 1):
        name = defined_on(line, kind) if not real or number in real else None
        if name is None and constants and kind != "document":
            match = CONSTANTS.match(line)
            name = match.group(1) if match else None
        if name:
            found.setdefault(name, number)
    return found


def indent(line: str) -> int:
    return len(line.expandtabs(4)) - len(line.expandtabs(4).lstrip())


HEREDOC = re.compile(r"<<(-?)[ \t]*(\\?|['\"])([A-Za-z_]\w*)")


def shell_text(lines: List[str], start: int) -> Iterator[bool]:
    """For each line from `start` on: does it begin inside a quoted text or a here-document?"""
    stack: List[List[Any]] = [["code", 0]]  # what we are in; "code" counts its open brackets
    waiting: List[Tuple[bool, str]] = []    # here-documents that begin on the next line
    for line in lines[start - 1:]:
        if waiting:
            yield True
            tabs, word = waiting[0]
            if (line.lstrip("\t") if tabs else line) == word:
                waiting.pop(0)
            continue
        yield stack[-1][0] != "code"
        i = 0
        while i < len(line):
            state, char, two = stack[-1][0], line[i], line[i:i + 2]
            i += 1
            if state == "'":
                if char == "'":
                    stack.pop()
            elif char == "\\":
                i += 1
            elif state == "$'":
                if char == "'":
                    stack.pop()
            elif two == "$(":
                stack.append(["code", 0])
                i += 1
            elif char == '"':
                if state == '"':
                    stack.pop()
                else:
                    stack.append(['"'])
            elif state == '"':
                continue
            elif char == "'" or two == "$'":
                stack.append([two if two == "$'" else "'"])
                i += two == "$'"
            elif char == "#" and (i == 1 or line[i - 2] in " \t;(&|"):
                break
            elif two == "<<" and line[i:i + 2] == "<<":
                i += 2
            elif two == "<<":
                match = HEREDOC.match(line, i - 1)
                if match:
                    waiting.append((bool(match.group(1)), match.group(3)))
                    i = match.end() + (match.group(2) in ("'", '"'))
            elif char == "(":
                stack[-1][1] += 1
            elif char == ")":
                if stack[-1][1]:
                    stack[-1][1] -= 1
                elif len(stack) > 1:
                    stack.pop()


@lru_cache(maxsize=64)
def python_blocks(text: str) -> Dict[int, int]:
    """First and last line of every function and class, from Python's own parser."""
    try:
        tree = ast.parse(text)
    except (SyntaxError, ValueError, RecursionError):
        return {}
    return {n.lineno: n.end_lineno or n.lineno for n in ast.walk(tree)
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))}


def blocks(text: str, kind: str) -> List[Unit]:
    """Name, first and last line of everything that has a name and a block."""
    if kind in KINDS:
        return list(units(text, kind))
    lines = text.split("\n")
    return [Unit(name, at, block_from(lines, at, kind), True) for name, at in definitions(text, kind, constants=False).items()]


def block_from(lines: List[str], start: int, kind: str) -> int:
    """Last line of the block that begins on line `start` (both counted from 1)."""
    if kind in KINDS:
        return next((u.last for u in units("\n".join(lines), kind) if u.first == start), start)
    if kind == "python":
        end = python_blocks("\n".join(lines)).get(start)
        if end:
            return end
    level = indent(lines[start - 1])
    if re.search(r"\}\s*;?\s*$", lines[start - 1]):
        return start
    # A shell function goes on to its bracket, also when its body is not indented
    inner = r"\s*[^}\s]" if kind == "shell" and re.search(r"\{\s*(#.*)?$", lines[start - 1]) else r"\s*[{)]"
    subshell = kind == "shell" and re.search(r"\)\s*\(\s*(#.*)?$", lines[start - 1])
    # Without the knowledge of quotes, or when the quotes do not add up: indentation alone
    for in_text in ([shell_text(lines, start)] if kind == "shell" else []) + [repeat(False)]:
        for number, inside in zip(range(start, len(lines) + 1), in_text):
            line = lines[number - 1]
            if number > start and not inside and line.strip() and indent(line) <= level \
                    and (subshell or not re.match(inner, line)):
                return number if re.match(r"\s*(\}|end\b)" if not subshell else r"\s*\)", line) else number - 1
    return len(lines)


def with_comment(lines: List[str], start: int) -> int:
    while start > 1 and re.match(r"\s*(#|//|/?\*|@)", lines[start - 2]):
        start -= 1
    return start


def enclosing(lines: List[str], span: Span, kind: str) -> Optional[Unit]:
    """The innermost function, class or rule around the lines."""
    first, last = span
    if kind in KINDS:
        return unit_around("\n".join(lines), kind, first, last)
    real = python_blocks("\n".join(lines)) if kind == "python" else {}
    for start in range(min(first, len(lines)), 0, -1):
        name = defined_on(lines[start - 1], kind) if not real or start in real else None
        if name:
            end = block_from(lines, start, kind)
            if end >= last:
                return Unit(name, start, end, True)
    return None


def surrounding(lines: List[str], span: Span, kind: str, limits: Json) -> Span:
    """The function around the lines, or some lines before and after."""
    first, last = span
    near = (max(1, first - limits["context_lines"]), min(len(lines), last + limits["context_lines"]))
    around = enclosing(lines, span, kind)
    if around:
        start = with_comment(lines, around[1])
        if around[2] - start < limits["block_lines"]:
            return min(near[0], start), max(near[1], around[2])
    return near


def merge(spans: Iterable[Span]) -> List[Span]:
    result: List[Span] = []
    for first, last in sorted(spans):
        if result and first <= result[-1][1] + 3:
            result[-1] = (result[-1][0], max(result[-1][1], last))
        else:
            result.append((first, last))
    return result


# ---- The run folder ----

class Run:
    """Reads and writes the files of one run."""

    def __init__(self, folder: Path) -> None:
        self.folder = folder
        self.settings = self.read("run") if (folder / "run.json").exists() else {}

    @property
    def repo(self) -> Path:
        return Path(self.settings["repo"])

    @property
    def limits(self) -> Json:
        return self.settings["limits"]

    def read(self, name: str) -> Json:
        path = self.folder / f"{name}.json"
        if not path.exists():
            raise StepError(f"{name}.json is missing: run the step before")
        return json.loads(path.read_text(encoding="utf-8"))

    def write(self, name: str, step: str, gaps: List[str], **fields: Any) -> Json:
        data: Json = {"step": step, "format": 1, "status": "PARTIAL" if gaps else "OK"}
        if gaps:
            data["reason"] = "; ".join(gaps)
        data.update(fields)
        self.save(name, data)
        return data

    def save(self, name: str, data: Json) -> None:
        (self.folder / f"{name}.json").write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8")


def start(repo: Path, base: str, head: str, profile: Path, out: Path) -> Run:
    root = Path(decode_path(git(repo, "rev-parse", "--show-toplevel")).rstrip("\n")).resolve()
    out = out.resolve()
    if out == root or root in out.parents:
        raise StepError("the run folder must be outside the project")
    head_id = git(root, "rev-parse", "--verify", "--end-of-options", head + "^{commit}").decode().strip()
    tip = git(root, "rev-parse", "--verify", "--end-of-options", base + "^{commit}").decode().strip()
    try:
        base_id = git(root, "merge-base", tip, head_id).decode().split()[0]
    except StepError as error:
        raise StepError(f"{base} and {head} have no common commit") from error
    settings = json.loads(profile.read_text(encoding="utf-8"))
    out.mkdir(mode=0o700, parents=True, exist_ok=False)
    run = Run(out)
    run.settings = {"step": "RUN", "format": 1, "status": "OK", "repo": str(root), "base": base_id,
                    "head": head_id, "conf": conf_source(root, tip, head_id), **settings}
    run.settings["deny"] = project_deny(root, tip, head_id)
    run.save("run", run.settings)
    return run
