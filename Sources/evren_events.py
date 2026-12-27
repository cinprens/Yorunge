"""Translate EVREN stream-json into display-only Yörünge events.

The CLI is not an approval channel. Build each outgoing event explicitly, never
merge fields from it, and never parse model text or tool output as events.
"""

from dataclasses import dataclass, field
import re
import secrets
import unicodedata


_READ = {"list_dir": "list_files", "read_file": "read_file",
         "glob": "search_text", "grep": "search_text"}
_ANSWER_LIMIT = 512_000
_SECRET = re.compile(r"(?i)(?:\bbearer\s+|\bsk-[\w-]+|\b(?:api[_ -]?key|token|password|authorization|secret)\s*[:=])")
_DENIED = "EVREN bu işleme izin vermedi."
_UNFINISHED = ("EVREN görevi tamamlayamadı. Kesin neden belirlenemedi. "
               "Devam etmeden önce son işlemleri ve dosyaları kontrol et.")
_STALL = ("EVREN yanıt akışını beklerken süre doldu. "
          "Dosyaları kontrol edip kalan işi daha küçük adımlarla sürdür.")
_OUTPUT = ("Model bu yanıt için ayrılan çıktı sınırına ulaştı. "
           "Önce dosyaları kontrol et, sonra kalan işi küçük parçalara böl.")
_TURNS = ("EVREN bu görev için ayrılan tur sayısına ulaştı. "
          "Son işlemleri kontrol edip kalan adımları yeni bir mesajla iste.")
_CONTEXT = ("Konuşma ve dosya içeriği modelin bağlam sınırını aştı. "
            "Aynı projede yeni bir sohbet açıp kalan işi kısaca anlat.")
_ARGUMENTS = ("Modelin gönderdiği araç bilgileri geçersiz. "
              "Dosyaları kontrol edip bu adımı tek başına yeniden iste.")
PLAN_LIMIT = 8
TITLE_LIMIT = 100


def _failure_message(event):
    """Only return fixed text. Errors can contain HTTP bodies and local paths."""
    error = event.get("error")
    fields = error if isinstance(error, dict) else {}
    for value in (event.get("outcome"), event.get("error_code"), fields.get("code"),
                  fields.get("type"), error):
        if not isinstance(value, str) or len(value) > 64:
            continue
        code = value.lower()
        if code in ("stalled", "timeout", "request_timeout", "stream_timeout"):
            return _STALL
        if code in ("outputbudgetexhausted", "output_budget_exhausted", "max_output_tokens"):
            return _OUTPUT
        if code in ("max_turns", "turn_limit", "max_turns_exceeded"):
            return _TURNS
        if code in ("contexttoolong", "context_too_long", "context_length_exceeded"):
            return _CONTEXT
        if code in ("invalid_tool_arguments", "invalid_tool_call_arguments"):
            return _ARGUMENTS
    if event.get("finish_reason") == "length":
        return _OUTPUT
    # EVREN also reports some failures in Turkish without a machine code.
    # Match anchored CLI phrases, not arbitrary words in a model's response.
    text = fields.get("message") if fields else error
    if not isinstance(text, str):
        return _UNFINISHED
    text = text[:512].strip()
    if re.match(r"Yanıt akışı [0-9]+ sn boyunca durdu\.", text):
        return _STALL
    if text.startswith(("Yanıt çıktı sınırında kesildi", "Yanıt bütçesi düşünmede tükendi.",
                        "yanıt kesildi: finish_reason=length")):
        return _OUTPUT
    if text.startswith("Tur sınırına ulaşıldı ("):
        return _TURNS
    if text.startswith(("Bağlam penceresi aşıldı.", "Bağlam sınırı aşıldı")):
        return _CONTEXT
    if text.startswith(("Argümanlar geçerli JSON nesnesi değil:", "bozuk araç argümanı:")):
        return _ARGUMENTS
    return _UNFINISHED


def plan_event(todos):
    """Only EVREN's typed, display-only todo snapshots can update the plan."""
    if not isinstance(todos, list) or not 1 <= len(todos) <= PLAN_LIMIT:
        return None
    steps, statuses = [], []
    for item in todos:
        if not isinstance(item, dict):
            return None
        title, status = item.get("content"), item.get("status")
        if (not isinstance(title, str) or not title.strip() or len(title) > TITLE_LIMIT or
                not title.isprintable() or status not in ("pending", "in_progress", "completed")):
            return None
        steps.append(_detail(title.strip(), TITLE_LIMIT))
        statuses.append(status)
    current = next((i for i, state in enumerate(statuses) if state == "in_progress"),
                   next((i for i, state in enumerate(statuses) if state == "pending"), len(steps)))
    return dict(type="plan", steps=steps, statuses=statuses, current=current)


def _text(value, limit):
    if not isinstance(value, str):
        return ""
    return value[:limit].encode("utf-8", "replace").decode("utf-8")


def _detail(value, limit):
    text = _text(value, limit)
    return "Hassas ayrıntı gizlendi." if _SECRET.search(text) else text


def _count(value):
    return value if type(value) is int and 0 <= value < 2 ** 31 else 0


# Display-only filter for helper activity. Never touch the project or send the
# original arguments, tool output, CLI summaries or model-selected IDs to the UI.
_OMIT_COMPONENTS = set(
    "node_modules vendor build dist target deriveddata coverage out venv __pycache__ pods carthage "
    "bower_components private keys env keystore auth auth.json kubeconfig netrc npmrc passwd shadow".split())
_OMIT_EXTENSIONS = set(
    "pem p12 pkcs12 pfx key p8 der jks cer crt asc gpg kdbx keychain mobileprovision env ovpn "
    "sqlite db log tfstate tfvars".split())
_PRIVATE = re.compile(
    r"credential|secret|passw|passphrase|privatekey|apikey|anahtar|token|cookie|bearer|authorization|"
    r"serviceaccount|idrsa|iddsa|idecdsa|ided25519|sifre|parola|githubpat|evrenllm|yorungewait")
_KEY = re.compile(r"(?:^|[^a-z0-9])(?:pwd\b|[sp]k[-_]|gh[pousr]_|glpat-|xox[baprs]-|(?:akia|asia)[a-z0-9]{16}|"
                  r"aiza[\w-]{20}|eyj[\w-]+\.)|[a-z0-9]{32}|[a-z0-9_+-]{36}|\d{9}|(?:\d{1,3}\.){3}\d{1,3}"
                  r"|\.env\b|[=@%]")


def _display_text(value, limit):
    if (not isinstance(value, str) or not 0 < len(value) <= limit or not value.isprintable()
            or not value.strip() or len(value.encode()) > limit):
        return ""
    folded = "".join(c for c in unicodedata.normalize("NFKD", value.casefold())
                     if not unicodedata.category(c).startswith("M")).replace("ı", "i")
    if _PRIVATE.search("".join(c for c in folded if c.isalnum())) or _KEY.search(folded):
        return ""
    return folded


def _display_path(value):
    # Mirror the relative path restrictions in ProjectTools. Do not repair
    # traversal, shorten a path or turn a hidden target into a root listing.
    folded = _display_text(value, 1024)
    if (not folded or folded.startswith("/") or folded.count("/") != value.count("/")
            or any(c in folded for c in "\\:")):
        return None
    parts = []
    for part, key in zip(value.split("/"), folded.split("/")):
        if part in ("", "."):
            continue
        if (not key or key != key.strip() or key.startswith((".", "~")) or key in _OMIT_COMPONENTS
                or key.startswith("env.") or _OMIT_EXTENSIONS.intersection(key.split(".")[1:])):
            return None
        parts.append(part)
    return ("/".join(parts) or ".") if len(parts) <= 32 else None


def helper_tool_start(identity, name, args, *, use_defaults=False):
    """Build a fresh event. Only the native worker has known path/line defaults."""
    item = dict(type="agent_tool", id=identity, name=name, toolID=secrets.token_hex(12))
    default_path = "." if use_defaults and name != "read_file" else None
    path = _display_path(args.get("path", default_path))
    if not path and "path" in args:
        return item
    if path and not (name == "read_file" and path == "."):
        item["path"] = path
    if name == "read_file" and "path" in item:
        line = args.get("start_line", 1 if use_defaults else args.get("line"))
        if type(line) is int and 1 <= line <= 262145:
            item["line"] = line
    if name == "search_text":
        query = args.get("query", None if use_defaults else args.get("pattern"))
        folded = _display_text(query, 160)
        allowed = r"[\w .()-]+" if use_defaults else r"[\w .+*?^$|()\[\]{}/-]+"
        if (folded and any(c.isalpha() for c in query) and re.fullmatch(allowed, folded)
                and not re.search(r"\.\.|(?:^|[\s(])/|\$\(", folded)):
            item["query"] = query
    return item


@dataclass
class _Task:
    description: str
    call: str = ""
    identity: str = ""
    status: str = "running"
    specialist: str = ""
    review_of: str = ""
    tools: dict = field(default_factory=dict)


class EventAdapter:
    def __init__(self, emit, *, planning=False, specialists=None, reviews=None):
        self.emit = emit
        self.planning = planning
        self.specialists = specialists
        self.reviews = reviews
        self._reads = []
        self._reported = set()
        self.finished = False
        self._remaining = _ANSWER_LIMIT
        self._activity = 0
        self._serial = 0
        self._tasks = []

    def _end(self, task, report=None):
        self._tasks.remove(task)
        if not task.identity:
            return
        # subagent_end carries status but no report. EVREN emits reports in
        # tool_end(task), in original call order, not completion order.
        if report is None:
            ok = task.status == "done"
            report = {}
        else:
            ok = task.status in ("running", "done") and report.get("is_error", False) is False
        if task.specialist:
            from evren_specialists import valid_report
            ok = ok and valid_report(_text(report.get("output"), 4000))
            if task.review_of:
                from evren_reviews import valid_review
                ok = ok and valid_review(_text(report.get("output"), 4000))
            elif ok:
                self._reported.add(task.specialist)
        summary = _detail(report.get("output"), 4000) if ok else "Yardımcı görev tamamlanamadı."
        self.emit(dict(type="agent_end", id=task.identity, ok=ok, summary=summary,
                       ms=_count(report.get("elapsed_ms"))))
        if self.reviews and task.specialist:
            # A redacted report must not be copied into a new prompt.
            safe = summary if ok and summary != "Hassas ayrıntı gizlendi." else ""
            self.reviews.record(task.specialist, task.review_of, safe)

    def _flush(self):
        for task in list(self._tasks):
            self._end(task)

    def _task(self, description):
        # Match a relay-issued tag before display truncation or redaction.
        # EVREN's raw event fields and model-authored titles cannot assign roles.
        if self.reviews:
            review = self.reviews.identify(_text(description, 350))
            if review:
                role, target, title = review
                return _Task(_detail(title, 300), specialist=role, review_of=target)
        if self.specialists:
            role, description = self.specialists.identify(_text(description, 350))
            if role:
                return _Task(_detail(description, 300), specialist=role)
        return _Task(_detail(description, 300))

    def _subagent(self, kind, event):
        call = event.get("call_id")
        if not isinstance(call, str) or not 0 < len(call) <= 256:
            return
        task = next((t for t in self._tasks if t.call == call), None)
        if kind == "subagent_start" and task is None:
            incoming = self._task(event.get("description"))
            if incoming.specialist:
                task = next((t for t in self._tasks if not t.call and t.specialist == incoming.specialist
                             and t.review_of == incoming.review_of), None)
            else:
                task = next((t for t in self._tasks if not t.call and t.description == incoming.description), None)
                if task is None:
                    task = next((t for t in self._tasks if not t.call), None)
            if task is None:
                task = incoming
                self._tasks.append(task)
            task.call = call
            # Keep model-selected IDs out of the GUI's action ID namespace.
            self._serial += 1
            task.identity = "evren-helper-" + str(self._serial)
            start = dict(type="agent_start", id=task.identity,
                         task=incoming.description or task.description or "Alt görev")
            if task.specialist:
                start["specialist"] = task.specialist
            if task.review_of:
                start["reviewOf"] = task.review_of
            self.emit(start)
        elif task is not None and kind in ("subagent_tool_start", "subagent_tool_end"):
            if task.status == "running":
                self._helper_tool(task, kind, event)
        elif task is not None and kind in ("subagent_status", "subagent_end"):
            status = event.get("status")
            if status not in ("running", "pending"):
                task.status = "done" if status == "done" else "failed"

    def _helper_tool(self, task, kind, event):
        name = event.get("name")
        if not isinstance(name, str) or name not in _READ:
            return
        # call_id identifies the helper. Only a separate tool ID can safely
        # match parallel reads. Reused IDs and timing-only ends stay unknown.
        key = event.get("tool_call_id", event.get("tool_id"))
        valid = (isinstance(key, str) and 0 < len(key) <= 256 and key.isprintable()
                 and key == key.strip() and key != task.call)
        if kind == "subagent_tool_start":
            args = event.get("arguments")
            start = helper_tool_start(task.identity, _READ[name], args if isinstance(args, dict) else event)
            if valid and key not in task.tools:
                task.tools[key] = (name, start["toolID"])
            else:
                del start["toolID"]
                if valid:
                    task.tools[key] = None
            self.emit(start)
            return
        pending = task.tools.get(key) if valid else None
        if not pending or pending[0] != name:
            return
        task.tools[key] = None
        status = event.get("status")
        if "is_error" in event:
            if type(event["is_error"]) is not bool:
                return
            result = "failed" if event["is_error"] else "done"
            if status is not None and status != result:
                return
            status = result
        if status in ("done", "failed"):
            self.emit(dict(type="agent_tool_end", id=task.identity, name=_READ[name],
                           toolID=pending[1], status=status))

    def _tool(self, kind, name, event):
        start = kind == "tool_start"
        if name == "task":
            if start:
                summary = _text(event.get("summary"), 350)
                self._tasks.append(self._task(summary.partition(": ")[2]))
            elif self._tasks:
                self._end(self._tasks[0], event)
        elif isinstance(name, str) and name in _READ:
            if start:
                summary = _detail(event.get("path") or event.get("summary"), 512)
                path = summary.removeprefix(name + ": ")
                self.emit(dict(type="tool_start", name=_READ[name], path=path))
                if self.reviews and name == "read_file":
                    self._reads.append(path.removeprefix("./"))
            else:
                # The full output can contain file contents or diagnostics.
                status = "done" if event.get("is_error", False) is False else "failed"
                self.emit(dict(type="tool_end", name=_READ[name], status=status,
                               ms=_count(event.get("elapsed_ms"))))
                if self.reviews and name == "read_file" and self._reads:
                    path = self._reads.pop(0)
                    if status == "done":
                        self.reviews.read(path)

    def _result(self, event):
        self.finished = True
        self._flush()
        usage = event.get("usage")
        tokens = _count(usage.get("completion_tokens")) if isinstance(usage, dict) else 0
        failed = (event.get("is_error", False) is not False or event.get("outcome", "done") != "done"
                  or bool(event.get("error")))
        result = dict(type="result", is_error=failed, outcome="error" if failed else "done",
                      usage={"completion_tokens": tokens})
        if failed:
            result["error"] = _failure_message(event)
        else:
            if self.specialists:
                warning = self.specialists.warning(self._reported)
                if warning:
                    self.emit(dict(type="cli_status", detail=warning, issue=True))
            result["result"] = _text(event.get("result"), _ANSWER_LIMIT)
        self.emit(result)

    def feed(self, event):
        if self.finished or not isinstance(event, dict):
            return
        kind = event.get("type")
        if kind == "result":
            self._result(event)
            return
        if kind == "text":
            text = _text(event.get("text") or event.get("delta") or event.get("content"), self._remaining)
            if text:
                self._remaining -= len(text)
                self.emit(dict(type="text", text=text))
            return
        name = event.get("name") or event.get("tool")
        if isinstance(name, str) and name.startswith("mcp__yorunge__"):
            return
        # Bound bursts within a single CLI request. A long task must not lose
        # its later plan, read and helper events after 512 earlier events.
        if kind == "request":
            self._activity = 0
        if self._activity >= 512:
            return
        self._activity += 1
        if kind == "request":
            self._flush()
            self._reads.clear()
            self.emit(dict(type="request", turn=_count(event.get("round"))))
        elif kind == "retry":
            self.emit(dict(type="retry"))
        elif kind == "thinking":
            self.emit(dict(type="thinking"))
        elif kind == "todos" and self.planning:
            plan = plan_event(event.get("todos"))
            if plan is not None:
                self.emit(plan)
        elif kind in ("subagent_start", "subagent_status", "subagent_tool_start",
                      "subagent_tool_end", "subagent_end"):
            self._subagent(kind, event)
        elif kind in ("tool_start", "tool_end"):
            self._tool(kind, name, event)
        elif kind == "permission_denied":
            if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", name):
                name = "araç"
            reason = _detail(event.get("reason"), 180)
            self.emit(dict(type="permission_denied", name=name,
                           reason=reason if reason and reason.isprintable() else _DENIED))
