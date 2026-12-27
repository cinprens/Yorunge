"""Loopback MCP bridge. The app controls test consent and all project changes."""
import hmac
import json
import os
import re
import unicodedata
from pathlib import Path


PREFIX = "mcp__yorunge__"
_HEADER = "X-Yorunge-MCP"
_ENV = "YORUNGE_MCP_TICKET"
_DENIED = ("bash", "bash_output", "kill_bash", "edit_file", "multi_edit", "write_file",
           "git_commit", "git_diff", "git_log", "git_status", "look", "todo_write",
           "web_fetch", "web_search")
PREVIEW = "test_preview"
GAME_KEYS = ("ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Space", "Enter", "a", "d", "w", "s")


def preview_schema(visual=False):
    step = dict(type="object", additionalProperties=False, required=["action"], properties={
        "action": {"type": "string", "enum": ["click", "expect", "wait"]},
        "text": {"type": "string", "minLength": 1, "maxLength": 100,
                 "description": "Required for click or expect only. Use visible text, not code."},
        "seconds": {"type": "integer", "minimum": 1, "maximum": 18,
                    "description": "Required for wait only. Total waits at most 18 seconds."}
    })
    description = ("Test a local HTML file in the user's offline preview panel after GUI approval. "
                   "Click visible buttons by label, expect visible text, optionally wait. "
                   "Never use selectors or scripts. ")
    properties = {
        "path": {"type": "string", "description": "Project-relative HTML file, e.g. index.html"},
        "steps": dict(type="array", minItems=1, maxItems=10, items=step)
    }
    if visual:
        fields = step["properties"]
        fields["action"]["enum"] += ["tap", "key", "observe"]
        fields["text"]["description"] = ("Label for click/expect. For key use exactly one of " +
                                         ", ".join(GAME_KEYS) + ". Omit otherwise.")
        for axis, origin in (("x", "left"), ("y", "top")):
            fields[axis] = dict(type="integer", minimum=0, maximum=1000,
                                description=f"Only for tap. Thousandths from the {origin} of the viewport.")
        properties["visual"] = dict(type="boolean", description=(
            "Use true for approved snapshots and independent review. Only then can steps include "
            "tap (x,y), key (text) or observe (no other fields). Otherwise include at least one expect."))
        description += "Each test starts afresh. Use visual=true to play a game. Wait for results before editing."
    else:
        description += "Include at least one expect. Returns step outcome only."
    return dict(type="function", function=dict(name=PREVIEW, description=description,
                parameters=dict(type="object", additionalProperties=False,
                                required=["path", "steps"], properties=properties)))


def _safe_label(value):
    # Match PreviewTest.safeLabel. Cc/Cf include control and bidi formatting
    # marks; Zl/Zp include line and paragraph breaks. Reject invalid scalars.
    return (isinstance(value, str) and bool(value) and value.strip() == value and
            all(unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Zl", "Zp") for c in value))


def valid_preview(args):
    # Syntax only. Swift validates the selected project, file and user decision
    # independently. No expression, selector, URL or script execution interface.
    if not isinstance(args, dict) or set(args) not in ({"path", "steps"}, {"path", "steps", "visual"}):
        return False
    visual = args.get("visual", False)
    if type(visual) is not bool:
        return False
    path, steps = args["path"], args["steps"]
    if (not _safe_label(path) or len(path.encode()) > 1024
            or not path.lower().endswith((".htm", ".html")) or any(c in path for c in "\\:?#")
            or any(not part or part.startswith((".", "~")) for part in path.split("/"))
            or len(path.split("/")) > 32 or not isinstance(steps, list) or not 1 <= len(steps) <= 10):
        return False
    seconds, assertion = 0, False
    for step in steps:
        if not isinstance(step, dict):
            return False
        action = step.get("action")
        if action in ("click", "expect"):
            text = step.get("text")
            if set(step) != {"action", "text"} or not _safe_label(text) or len(text) > 100:
                return False
            assertion |= action == "expect"
        elif action == "wait":
            duration = step.get("seconds")
            if set(step) != {"action", "seconds"} or type(duration) is not int or duration < 1:
                return False
            seconds += duration
        elif visual and action == "key":
            if set(step) != {"action", "text"} or step["text"] not in GAME_KEYS:
                return False
        elif visual and action == "tap":
            if set(step) != {"action", "x", "y"} or not all(
                    type(step[a]) is int and 0 <= step[a] <= 1000 for a in ("x", "y")):
                return False
        elif visual and action == "observe":
            if set(step) != {"action"}:
                return False
        else:
            return False
    return (assertion or visual) and seconds <= 18


def setup(profile: Path, env: dict, port: int, ticket: str, *, model_turn_seconds=None):
    # The caller owns this fresh, private temporary profile. Never overwrite a
    # user configuration. Only a reference to the environment is written.
    if (type(port) is not int or not 1 <= port <= 65535 or
            not re.fullmatch(r"[A-Za-z0-9_-]{32,128}", ticket) or
            ticket == env.get("EVREN_LLM_API_KEY")):
        raise ValueError("Geçersiz yerel MCP oturumu.")
    profile.mkdir(mode=0o700, exist_ok=True)
    config = ('[mcp_servers.yorunge]\ntransport = "http"\n'
              f'url = "http://127.0.0.1:{port}/mcp"\n'
              f'headers = {{ {_HEADER} = "${{{_ENV}}}" }}\n')
    if model_turn_seconds is not None:
        # The relay sees argument fragments that the CLI cannot see until the
        # whole call passes validation. Let the relay enforce idle/turn limits
        # first. These settings live only in this disposable agent profile.
        if type(model_turn_seconds) is not int or not 0 < model_turn_seconds <= 300:
            raise ValueError("Geçersiz model süresi.")
        config = (f"stall_timeout_secs = {model_turn_seconds + 15}\n"
                  f"request_timeout_secs = {model_turn_seconds + 30}\n\n" + config)
    fd = os.open(profile / "config.toml", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as file:
        file.write(config)
    env["EVREN_HOME"] = str(profile)
    env[_ENV] = ticket


def _catalog(schemas):
    tools = {}
    for schema in schemas:
        item = schema["function"]
        name = item["name"]
        if (schema["type"] != "function" or not re.fullmatch(r"[a-z][a-z0-9_]{0,48}", name)
                or name in tools or item["parameters"]["type"] != "object"):
            raise ValueError("Geçersiz MCP araç tanımı.")
        tools[name] = {"name": name, "description": item["description"], "inputSchema": item["parameters"]}
    return tools


def flags(schemas: list, *, planning=False) -> list:
    # The CLI may only forward a proposal to the bridge. This is never an
    # approval to apply changes, and no builtin mutation tool is allowed.
    args = [arg for name in _DENIED if name != "todo_write" or not planning for arg in ("--deny", name)]
    if planning:
        args.extend(("--allow", "todo_write"))
    for name in _catalog(schemas):
        args.extend(("--allow", PREFIX + name))
    return args


def _object(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError()
    return obj


def _reply(handler, request_id, result=None, error=None):
    message = {"jsonrpc": "2.0", "id": request_id}
    if error:
        message["error"] = {"code": error[0], "message": error[1]}
    else:
        message["result"] = result
    data = json.dumps(message, ensure_ascii=False, allow_nan=False).encode("utf-8")
    handler.send_response(200)
    handler.send_header("Content-Type", "application/json")
    handler.send_header("Content-Length", str(len(data)))
    handler.end_headers()
    handler.wfile.write(data)


def handle(handler):
    """Serve one authenticated HTTP POST, without logging bodies or headers."""
    handler.close_connection = True
    server = handler.server
    if (handler.command, handler.path) != ("POST", "/mcp"):
        return handler.error(404, "Bilinmeyen MCP yolu.")
    auth = handler.headers.get_all(_HEADER, [])
    if (len(auth) != 1 or not server.mcp_ticket or
            not hmac.compare_digest(auth[0].encode("latin-1"), server.mcp_ticket.encode("ascii"))):
        return handler.error(401, "Yerel MCP oturumu doğrulanamadı.")
    sizes = handler.headers.get_all("Content-Length", [])
    if ("Transfer-Encoding" in handler.headers or "Origin" in handler.headers or
            handler.headers.get_content_type() != "application/json" or
            len(sizes) != 1 or not re.fullmatch("[0-9]{1,5}", sizes[0])):
        return handler.error(400, "Desteklenmeyen MCP isteği.")
    size = int(sizes[0])
    if not 0 < size <= 65536:
        return handler.error(413, "MCP isteği boyut sınırı dışında.")
    try:
        raw = handler.rfile.read(size)
        if len(raw) != size:
            raise ValueError()
        req = json.loads(raw.decode("utf-8"), object_pairs_hook=_object)
        # Reject NaN, infinities and invalid Unicode before any dispatch.
        json.dumps(req, ensure_ascii=False, allow_nan=False).encode("utf-8")
    except (ValueError, RecursionError, OSError):
        return handler.error(400, "Geçersiz MCP isteği.")
    if not isinstance(req, dict) or req.get("jsonrpc") != "2.0":
        return _reply(handler, None, error=(-32600, "Geçersiz istek."))
    method, params = req.get("method"), req.get("params", {})
    if method == "notifications/initialized" and "id" not in req:
        handler.send_response(202)
        handler.send_header("Content-Length", "0")
        handler.end_headers()
        return
    uid = req.get("id")
    if type(uid) not in (str, int) or len(str(uid)) > 128 or not isinstance(params, dict):
        return _reply(handler, None, error=(-32600, "Geçersiz istek."))
    if method == "initialize":
        version = params.get("protocolVersion")
        if not isinstance(version, str) or not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", version):
            return _reply(handler, uid, error=(-32602, "Geçersiz MCP sürümü."))
        result = {"protocolVersion": version, "capabilities": {"tools": {}},
                  "serverInfo": {"name": "yorunge", "version": "0.32.0"}}
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": list(_catalog(server.schemas).values())}
    elif method == "tools/call":
        name, args = params.get("name"), params.get("arguments", {})
        if (not isinstance(name, str) or name not in _catalog(server.schemas) or
                not isinstance(args, dict) or
                len(json.dumps(args, ensure_ascii=False, separators=(",", ":")).encode()) > 32768):
            return _reply(handler, uid, error=(-32602, "Araç veya girdisi geçersiz."))
        try:
            text, failure = server.perform(name, args)
            if type(failure) is not bool or not isinstance(text, str) or len(text.encode()) > 131072:
                raise ValueError()
        except Exception:
            # Never expose internal errors or suggest retrying a mutation.
            text, failure = "Araç sonucu doğrulanamadı. İşlemi tekrarlama.", True
        result = {"content": [{"type": "text", "text": text}], "isError": failure}
    else:
        return _reply(handler, uid, error=(-32601, "Desteklenmeyen MCP yöntemi."))
    return _reply(handler, uid, result)
