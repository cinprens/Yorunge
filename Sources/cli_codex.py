"""Isolated Codex exec over Responses, optionally with Yörünge's HTTP MCP tools."""
import json
import os
from pathlib import Path
import re
import secrets
import stat

import evren_mcp as mcp
from evren_probe import _POLICY


def find():
    # Prefer the native app binary. A Node launcher is not a Codex binary and
    # won't be able to exec its subprocess in the isolated CLI sandbox.
    bundled = ("ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
               "Codex.app/Contents/Resources/codex")
    paths = [apps / name for apps in (Path("/Applications"), Path.home() / "Applications")
             for name in bundled]
    for folder in (Path.home() / ".local/bin", Path("/opt/homebrew/bin"), Path("/usr/local/bin")):
        paths.append(folder / "codex")
        vendor = "vendor/aarch64-apple-darwin/codex/codex"
        package = folder.parent / "lib/node_modules/@openai/codex"
        paths.extend([package / vendor, package / "node_modules/@openai/codex-darwin-arm64" / vendor])
    for candidate in paths:
        try:
            binary = candidate.resolve(strict=True)
            info = binary.stat()
            if (not stat.S_ISREG(info.st_mode) or info.st_uid not in (0, os.getuid())
                    or info.st_mode & 0o022 or not os.access(binary, os.X_OK)):
                continue
            with binary.open("rb") as stream:
                if stream.read(4).hex() in ("cffaedfe", "cafebabe", "cafebabf"):
                    return str(binary)
        except (OSError, RuntimeError):
            continue
    return None


def _command(path, root, port=None):
    # Reuse the tested EVREN profile. No shell, project, user home or external
    # network. Even the version probe must not start an update or login.
    policy = _POLICY % port if port else "\n".join(
        line for line in _POLICY.splitlines() if "network-outbound" not in line)
    return ["/usr/bin/sandbox-exec", "-D", "BIN=" + path,
            "-D", "TEST=" + str(root.resolve(strict=True)), "-p", policy, path]


def _environment(root):
    here = str(root.resolve(strict=True))
    return dict(CODEX_HOME=here, HOME=here, TMPDIR=here, PATH="/usr/bin:/bin",
                LANG="en_US.UTF-8", NO_PROXY="127.0.0.1", NO_COLOR="1")


def version(path, root):
    return _command(path, root) + ["--version"], _environment(root)


def launch(path, root, url, secret, model):
    match = re.fullmatch(r"http://127\.0\.0\.1:([1-9][0-9]{0,4})/v1", url)
    if not match or int(match[1]) > 65535 or not secret:
        raise ValueError("Codex bağlantısı yerel olmalı.")
    config = root / ".codex"
    config.mkdir(mode=0o700)
    # Only a random loopback ticket is available via the child's environment.
    # This never writes to the user's Codex configuration or credentials.
    (config / "config.toml").write_text(f"""model_provider = "yorunge"
approval_policy = "never"
sandbox_mode = "read-only"
web_search = "disabled"
check_for_update_on_startup = false
project_doc_max_bytes = 0
cli_auth_credentials_store = "file"
[features]
shell_tool = false
unified_exec = false
[analytics]
enabled = false
[feedback]
enabled = false
[history]
persistence = "none"
[model_providers.yorunge]
name = "Yorunge"
base_url = "{url}"
env_key = "YORUNGE_LOCAL_TOKEN"
wire_api = "responses"
request_max_retries = 0
stream_max_retries = 0
stream_idle_timeout_ms = 86400000
supports_websockets = false
""", encoding="utf-8")
    env = _environment(root)
    env.update(CODEX_HOME=str(config.resolve()), YORUNGE_LOCAL_TOKEN=secret)
    cmd = _command(path, root, int(match[1])) + [
        "exec", "--json", "--ephemeral", "--sandbox", "read-only", "--skip-git-repo-check",
        "--ignore-rules", "--no-read-memories", "--no-subagents", "--web-search", "disabled",
        "--model", model, "-"]
    return cmd, env


_TOOL = re.compile(r"[a-z][a-z0-9_]{0,48}")
_CALL = re.compile(r"[A-Za-z0-9_-]{1,128}")
_NAMESPACE = "mcp__yorunge"


def launch_agent(path, root, url, secret, model, mcp_ticket, names):
    """Authorize calls to the relay only. Yörünge still owns every decision."""
    _require(isinstance(names, list) and len(names) <= 64 and
             all(isinstance(name, str) and _TOOL.fullmatch(name) for name in names)
             and len(set(names)) == len(names))
    if names:
        _require(isinstance(mcp_ticket, str) and re.fullmatch(r"[A-Za-z0-9_-]{32,128}", mcp_ticket)
                 and mcp_ticket != secret)
    argv, env = launch(path, root, url, secret, model)
    if names:
        # Both services share a loopback port but use different capabilities.
        # The MCP credential stays out of argv, config.toml and model requests.
        env["YORUNGE_MCP_TICKET"] = mcp_ticket
        with (Path(env["CODEX_HOME"]) / "config.toml").open("a", encoding="utf-8") as config:
            config.write(f"""
[mcp_servers.yorunge]
url = "{url[:-3]}/mcp"
env_http_headers = {{ X-Yorunge-MCP = "YORUNGE_MCP_TICKET" }}
tool_timeout_sec = 86400
required = true
enabled_tools = {json.dumps(names)}
default_tools_approval_mode = "approve"
""")
    return argv, env


def _require(ok):
    if not ok:
        raise ValueError("Codex mesajı doğrulanamadı.")


def _text(item):
    _require(isinstance(item, dict) and item.get("type", "message") == "message")
    content = item.get("content")
    if isinstance(content, str):
        return content
    _require(isinstance(content, list) and content)
    _require(all(isinstance(part, dict) and part.get("type") == "input_text"
                 and isinstance(part.get("text"), str) for part in content))
    return "\n".join(part["text"] for part in content)


def parse(path, body):
    """Only the generic Codex instructions and the explicit final user message.

    Never relay tool schemas, session metadata, generated environment context,
    skill inventories, permissions, working paths, or previous conversations.
    """
    _require(path == "/v1/responses" and isinstance(body, dict) and body.get("stream") is True)
    items = body.get("input")
    _require(isinstance(items, list) and 1 <= len(items) <= 16)
    system = body.get("instructions") or ""
    _require(isinstance(system, str))
    for item in items[:-1]:
        text = _text(item)
        if item.get("role") in ("developer", "system"):
            if not system and not text.lstrip().startswith("<"):
                system = text
        else:
            _require(item.get("role") == "user" and text.strip().startswith("<environment_context>")
                     and text.strip().endswith("</environment_context>"))
    prompt = _text(items[-1])
    _require(items[-1].get("role") == "user" and prompt.strip())
    messages = []
    if system.strip():
        # Fail closed if a future release merges local state into the preamble.
        _require(len(system) <= 131072 and not re.search(
            r"/(?:Users|Volumes|private|var|tmp|Applications|opt|usr|home)/|"
            r"<(?:environment_context|skills_instructions|permissions instructions|cwd)>", system))
        messages.append({"role": "system", "content": system})
    messages.append({"role": "user", "content": prompt})
    return messages


def _catalog(body):
    # Native Codex builds use namespaces or the older flattened MCP name.
    # Do not forward any other namespace or built-in command, even if offered.
    tools = body.get("tools", [])
    _require(isinstance(tools, list))
    catalog = {}
    for tool in tools:
        _require(isinstance(tool, dict))
        if tool.get("type") == "namespace" and tool.get("name") == _NAMESPACE:
            members = tool.get("tools")
            _require(isinstance(members, list))
            for member in members:
                _require(isinstance(member, dict) and member.get("type") == "function")
                name = member.get("name")
                _require(isinstance(name, str) and _TOOL.fullmatch(name) and name not in catalog)
                catalog[name] = {"namespace": _NAMESPACE, "name": name}
        elif (tool.get("type") == "function" and not tool.get("namespace")
              and isinstance(tool.get("name"), str) and tool["name"].startswith(mcp.PREFIX)):
            name = tool["name"][len(mcp.PREFIX):]
            _require(_TOOL.fullmatch(name) and name not in catalog)
            catalog[name] = {"name": tool["name"]}
    return catalog


def _tool_output(output):
    if isinstance(output, str):
        return output
    _require(isinstance(output, list) and output)
    _require(all(isinstance(part, dict) and part.get("type") == "input_text"
                 and isinstance(part.get("text"), str) for part in output))
    # Codex prepends a separate timing block to MCP text. Never strip a
    # similar-looking line from inside a tool's actual result.
    if len(output) > 1 and re.fullmatch(r"Wall time: \d+(?:\.\d+)? seconds\nOutput:", output[0]["text"]):
        output = output[1:]
    return "\n".join(part["text"] for part in output)


def parse_agent(path, body):
    """Extract initial instructions, user prompt, accumulated results and offered MCP names."""
    _require(path == "/v1/responses" and isinstance(body, dict) and body.get("stream") is True)
    items = body.get("input")
    # The bridge already bounds request bytes. A separate item limit would
    # reject valid histories after a few hundred small tool calls.
    _require(isinstance(items, list) and items and
             all(isinstance(i, dict) for i in items))
    catalog = _catalog(body)
    pos = next((i for i, item in enumerate(items)
                if item.get("type", "message") != "message" or item.get("role") == "assistant"), len(items))
    system = prompt = ""
    if pos:
        messages = parse(path, dict(body, input=items[:pos]))
        prompt = messages[-1]["content"]
        system = messages[0]["content"] if len(messages) == 2 else ""
    outputs, observed = {}, set()
    permitted = {(wire.get("namespace"), wire["name"]) for wire in catalog.values()}
    for item in items[pos:]:
        kind, call_id = item.get("type"), item.get("call_id")
        _require(isinstance(call_id, str) and _CALL.fullmatch(call_id))
        if kind == "function_call":
            _require(call_id not in observed and (item.get("namespace"), item.get("name")) in permitted)
            observed.add(call_id)
        elif kind == "function_call_output":
            _require(call_id not in outputs and (not pos or call_id in observed))
            outputs[call_id] = _tool_output(item.get("output"))
        else:
            raise ValueError("Codex araç yanıtı geçersiz.")
    _require(observed.issubset(outputs) and (prompt or outputs))
    return system, prompt, outputs, set(catalog)


def reply(handler, body, model, answer, input_tokens, output_tokens, *, started=False):
    # Send a text item only. Even a model response that looks like JSON or a
    # tool invocation cannot become a function call.
    return reply_agent(handler, body, model, answer, [], input_tokens, output_tokens, started=started)


def reply_agent(handler, body, model, answer, calls, input_tokens, output_tokens, *, started=False):
    # Validate the entire batch before sending even one proposed action.
    _require(isinstance(calls, list) and len(calls) <= 64)
    items, seen = [], set()
    catalog = _catalog(body) if calls else {}
    for call in calls:
        _require(isinstance(call, dict) and call.get("type") == "function")
        func, call_id = call.get("function"), call.get("id")
        _require(isinstance(func, dict) and isinstance(call_id, str)
                 and _CALL.fullmatch(call_id) and call_id not in seen)
        seen.add(call_id)
        name, args = func.get("name"), func.get("arguments")
        _require(isinstance(name, str) and name in catalog and isinstance(args, str))
        parsed = json.loads(args, object_pairs_hook=mcp._object)
        _require(isinstance(parsed, dict) and
                 len(json.dumps(parsed, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()) <= 32768)
        items.append(dict(id="fc_" + secrets.token_hex(12), type="function_call", status="completed",
                          call_id=call_id, arguments=args, **catalog[name]))
    if not items:
        _require(isinstance(answer, str) and answer.strip())
        items.append(dict(id="msg_" + secrets.token_hex(12), type="message", role="assistant",
                          status="completed", content=[dict(type="output_text", text=answer, annotations=[])]))
    initial = dict(id="resp_" + secrets.token_hex(12), object="response",
                   status="in_progress", output=[], model=model)
    usage = dict(input_tokens=input_tokens, output_tokens=output_tokens,
                 total_tokens=input_tokens + output_tokens)
    events = [dict(type="response.created", response=initial)]
    for index, item in enumerate(items):
        if item["type"] == "function_call":
            added = dict(item, status="in_progress", arguments="")
            delta = dict(type="response.function_call_arguments.delta", delta=item["arguments"])
        else:
            added = dict(item, status="in_progress", content=[])
            delta = dict(type="response.output_text.delta", content_index=0, delta=answer)
        events.extend([dict(type="response.output_item.added", item=added, output_index=index),
                       dict(delta, output_index=index, item_id=item["id"]),
                       dict(type="response.output_item.done", item=item, output_index=index)])
    events.append(dict(type="response.completed", response=dict(initial, status="completed", output=items, usage=usage)))
    payload = "".join("event: %s\ndata: %s\n\n" % (event["type"], json.dumps(
        dict(event, sequence_number=i), ensure_ascii=False)) for i, event in enumerate(events)).encode()
    # The relay may have opened the stream to send keepalives during approvals.
    if not started:
        handler.send_response(200)
        handler.send_header("Content-Type", "text/event-stream")
        handler.send_header("Content-Length", str(len(payload)))
        handler.send_header("Connection", "close")
        handler.end_headers()
    handler.wfile.write(payload)
    handler.wfile.flush()


def result(stdout):
    """Accept exactly one agent message from a successfully completed turn."""
    return _result(stdout, allow_mcp=False)


def result_agent(stdout):
    return _result(stdout, allow_mcp=True)


def _result(stdout, allow_mcp):
    started = finished = False
    pending = {}
    answer = None
    for line in stdout.splitlines():
        event = json.loads(line)
        _require(isinstance(event, dict) and not finished)
        kind = event.get("type")
        if kind == "thread.started":
            _require(not started)
        elif kind == "turn.started":
            _require(not started)
            started = True
        elif kind in ("item.started", "item.completed"):
            item = event.get("item")
            _require(isinstance(item, dict))
            if allow_mcp and item.get("type") == "mcp_tool_call":
                name, uid = item.get("tool"), item.get("id")
                _require(started and answer is None and item.get("server") == "yorunge"
                         and isinstance(name, str) and _TOOL.fullmatch(name) and isinstance(uid, str))
                if kind == "item.started":
                    _require(uid not in pending and item.get("status") == "in_progress")
                    pending[uid] = name
                else:
                    _require(pending.pop(uid, None) == name and item.get("status") in ("completed", "failed"))
                continue
            _require(kind == "item.completed")
            if item.get("type") == "error" and item.get("severity") == "warning":
                continue  # Unknown model metadata is expected for a custom provider.
            _require(started and not pending and item.get("type") == "agent_message" and answer is None)
            answer = item.get("text")
            _require(isinstance(answer, str) and answer.strip())
        elif kind == "turn.completed":
            _require(started and answer is not None)
            finished = True
        else:
            _require(False)
    _require(finished)
    return answer
