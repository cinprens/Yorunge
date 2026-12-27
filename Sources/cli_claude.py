"""Isolated Claude Code Messages + HTTP MCP adapter for Yörünge."""
import json
import os
from pathlib import Path
import re
import secrets
import stat

from evren_probe import _POLICY
from evren_mcp import PREFIX, _object


def find():
    home = Path.home()
    for candidate in (home / "Library/Application Support/Yörünge/CLI/claude",
                      Path(__file__).resolve().parents[1] / "MacOS/claude",
                      home / ".local/bin/claude", Path("/opt/homebrew/bin/claude"),
                      Path("/usr/local/bin/claude")):
        try:
            path = candidate.resolve(strict=True)
            info = path.stat()
            if (stat.S_ISREG(info.st_mode) and info.st_uid in (0, os.getuid())
                    and not info.st_mode & 0o022 and os.access(path, os.X_OK)):
                # A shell or Node launcher cannot run in this restricted profile.
                with path.open("rb") as stream:
                    if stream.read(4).hex() in ("cffaedfe", "cafebabe", "cafebabf"):
                        return str(path)
        except (OSError, RuntimeError):
            continue
    return None


def _command(path, root, port=None):
    binary = str(Path(path).resolve(strict=True))
    root = str(root.resolve(strict=True))
    profile = _POLICY % port if port else "\n".join(
        line for line in _POLICY.splitlines() if not line.startswith("(allow network-outbound"))
    argv = ["/usr/bin/sandbox-exec", "-D", "BIN=" + binary, "-D", "TEST=" + root,
            "-p", profile, binary]
    # The parent starts from an allowlist, never the desktop app's own env.
    env = {"HOME": root, "PWD": root, "TMPDIR": root, "CLAUDE_CODE_TMPDIR": root,
           "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "NO_PROXY": "127.0.0.1",
           "CLAUDE_CONFIG_DIR": str(Path(root) / ".claude"),
           "CLAUDE_CODE_SIMPLE": "1", "CLAUDE_CODE_SKIP_PROMPT_HISTORY": "1",
           "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_TELEMETRY": "1"}
    return argv, env


def version(path, root):
    argv, env = _command(path, root)
    return argv + ["--version"], env


def _launch(path, root, url, secret, model):
    match = re.fullmatch(r"http://127\.0\.0\.1:([1-9][0-9]{0,4})/v1", url)
    if not match or int(match[1]) > 65535 or not secret:
        raise ValueError("Yerel Claude Code bağlantısı geçersiz.")
    argv, env = _command(path, root, int(match[1]))
    # The relay owns user approval and cancellation. While a manual approval
    # is pending it sends SSE pings even though the first text is not ready.
    env.update(ANTHROPIC_BASE_URL=url[:-3], ANTHROPIC_AUTH_TOKEN=secret,
               API_TIMEOUT_MS="0", CLAUDE_ENABLE_STREAM_WATCHDOG="0")
    return argv + ["--bare", "--print", "--output-format", "json", "--model", model,
                   "--no-session-persistence", "--strict-mcp-config", "--tools", "",
                   "--disable-slash-commands", "--permission-mode", "dontAsk"], env


def launch(path, root, url, secret, model):
    argv, env = _launch(path, root, url, secret, model)
    return argv + ["--disallowedTools", "mcp__*", "--max-turns", "1"], env


def _name(name):
    if not isinstance(name, str) or not re.fullmatch(r"[a-z][a-z0-9_]{0,48}", name):
        raise ValueError("Geçersiz Yörünge araç adı.")
    return name


def launch_agent(path, root, url, secret, model, mcp_ticket, names):
    """The only allowed calls propose an action to the existing approval bridge."""
    argv, env = _launch(path, root, url, secret, model)
    if (not isinstance(mcp_ticket, str) or not re.fullmatch(r"[A-Za-z0-9_-]{32,128}", mcp_ticket)
            or mcp_ticket == secret or not isinstance(names, list)):
        raise ValueError("Geçersiz Claude Code MCP oturumu.")
    allowed = [PREFIX + _name(name) for name in names]
    if len(allowed) != len(set(allowed)):
        raise ValueError("Tekrarlanan MCP araç adı.")
    if not allowed:
        return argv + ["--disallowedTools", "mcp__*", "--max-turns", "1"], env
    # Claude expands the ticket in memory; its value never goes on the command
    # line or into a config file. Both connections share one sandboxed port.
    config = {"mcpServers": {"yorunge": {
        "type": "http", "url": url[:-3] + "/mcp",
        "headers": {"X-Yorunge-MCP": "${YORUNGE_MCP_TICKET}"}}}}
    env.update(YORUNGE_MCP_TICKET=mcp_ticket, ENABLE_TOOL_SEARCH="false",
               MCP_TOOL_TIMEOUT="2147483647", CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT="0")
    return argv + ["--mcp-config", json.dumps(config), "--allowedTools", *allowed], env


def _text(content, system=False):
    if isinstance(content, str):
        content = [dict(type="text", text=content)]
    if not isinstance(content, list):
        raise ValueError("Claude Code ileti biçimi geçersiz.")
    parts = []
    for block in content:
        if not (isinstance(block, dict) and block.get("type") == "text"
                and isinstance(block.get("text"), str)):
            raise ValueError("Claude Code ile bu bağlantıda yalnızca metin kullanılabilir.")
        value = block["text"]
        # Bare mode supplies these in separate system blocks. Neither belongs
        # in the model request, even when running against a private network.
        if system and value.lstrip().lower().startswith(("x-anthropic-billing-header:", "cwd:")):
            continue
        parts.append(value)
    return "\n\n".join(parts)


def parse(path, body):
    if (path not in ("/v1/messages", "/v1/messages?beta=true") or not isinstance(body, dict)
            or body.get("tools") or body.get("tool_choice") or type(body.get("stream", False)) is not bool):
        raise ValueError("Claude Code isteği desteklenmiyor.")
    messages = body.get("messages")
    if (not isinstance(messages, list) or len(messages) != 1 or not isinstance(messages[0], dict)
            or messages[0].get("role") != "user"):
        raise ValueError("Claude Code tek bir kullanıcı iletisi bekliyor.")
    system = _text(body.get("system", ""), system=True)
    user = _text(messages[0].get("content"))
    if not user.strip():
        raise ValueError("Claude Code ileti metni boş.")
    return ([{"role": "system", "content": system}] if system else []) + [
        {"role": "user", "content": user}]


def _catalog(body):
    catalog = {}
    tools = body.get("tools", [])
    if not isinstance(tools, list):
        raise ValueError("Claude Code araçları doğrulanamadı.")
    for tool in tools:
        wire = tool.get("name") if isinstance(tool, dict) else None
        if not isinstance(wire, str) or not wire.startswith(PREFIX):
            raise ValueError("Claude Code yalnızca Yörünge araçlarını kullanabilir.")
        name = _name(wire[len(PREFIX):])
        if name in catalog:
            raise ValueError("Tekrarlanan MCP araç adı.")
        catalog[name] = wire
    return catalog


def _identity(value):
    if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{1,128}", value):
        raise ValueError("Claude Code araç çağrısı doğrulanamadı.")
    return value


def parse_agent(path, body):
    """Return only instructions, the original prompt and the latest tool outputs.

    The relay keeps its own history and validates these outputs against the
    actual MCP calls. Never forward a CLI-supplied tool schema or credentials.
    """
    if (path not in ("/v1/messages", "/v1/messages?beta=true") or not isinstance(body, dict)
            or body.get("stream") is not True or body.get("tool_choice")):
        raise ValueError("Claude Code istek biçimi geçersiz.")
    catalog = _catalog(body)
    messages = body.get("messages")
    if (not isinstance(messages, list) or not messages or not isinstance(messages[0], dict)
            or messages[0].get("role") != "user" or not isinstance(messages[-1], dict)
            or messages[-1].get("role") != "user"):
        raise ValueError("Claude Code iletisi doğrulanamadı.")
    prompt = _text(messages[0].get("content"))
    if not prompt.strip():
        raise ValueError("Claude Code ileti metni boş.")
    outputs = {}
    if len(messages) > 1:
        blocks = messages[-1].get("content")
        if not isinstance(blocks, list) or not blocks:
            raise ValueError("Claude Code araç sonucu eksik.")
        for block in blocks:
            if not isinstance(block, dict) or block.get("type") != "tool_result":
                raise ValueError("Claude Code araç sonucu doğrulanamadı.")
            call = _identity(block.get("tool_use_id"))
            if call in outputs:
                raise ValueError("Tekrarlanan Claude Code araç sonucu.")
            outputs[call] = _text(block.get("content"))
    return _text(body.get("system", ""), system=True), prompt, outputs, set(catalog)


def _encode(obj):
    return json.dumps(obj, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode("utf-8")


def reply_agent(handler, body, model, answer, calls, input_tokens, output_tokens, *, started=False):
    catalog = _catalog(body)
    blocks = [dict(type="text", text=answer)] if answer else []
    seen = set()
    for call in calls:
        function = call.get("function") if isinstance(call, dict) else None
        if (not isinstance(function, dict) or call.get("type") != "function"
                or not isinstance(function.get("arguments"), str)):
            raise ValueError("Claude Code araç çağrısı biçimi geçersiz.")
        name = _name(function.get("name"))
        uid = _identity(call.get("id"))
        args = json.loads(function["arguments"], object_pairs_hook=_object)
        if (name not in catalog or uid in seen or not isinstance(args, dict)
                or len(_encode(args)) > 32768):
            raise ValueError("Claude Code araç çağrısı doğrulanamadı.")
        seen.add(uid)
        blocks.append(dict(type="tool_use", id=uid, name=catalog[name], input=args))
    if not blocks:
        raise ValueError("Claude Code yanıtı boş.")
    _send(handler, body, model, blocks, "tool_use" if seen else "end_turn",
          input_tokens, output_tokens, started)


def reply(handler, body, model, answer, input_tokens, output_tokens, *, started=False):
    """Finish a fresh response or an SSE stream already carrying wait pings."""
    _send(handler, body, model, [dict(type="text", text=answer)], "end_turn",
          input_tokens, output_tokens, started)


def _send(handler, body, model, blocks, reason, input_tokens, output_tokens, started):
    if started and body.get("stream") is not True:
        raise ValueError("Claude Code yanıt akışı bekleniyor.")
    message = dict(type="message", id="msg_" + secrets.token_hex(12), model=model,
                   role="assistant", content=[], stop_reason=None, stop_sequence=None,
                   usage=dict(input_tokens=input_tokens, output_tokens=0))
    if body.get("stream"):
        mime = "text/event-stream"
        events = [dict(type="message_start", message=message)]
        for index, block in enumerate(blocks):
            if block["type"] == "text":
                start = dict(type="text", text="")
                delta = dict(type="text_delta", text=block["text"])
            else:
                start = dict(block, input={})
                delta = dict(type="input_json_delta", partial_json=_encode(block["input"]).decode())
            events.extend([
                dict(type="content_block_start", index=index, content_block=start),
                dict(type="content_block_delta", index=index, delta=delta),
                dict(type="content_block_stop", index=index)])
        events.extend([
            dict(type="message_delta", delta=dict(stop_reason=reason, stop_sequence=None),
                 usage=dict(output_tokens=output_tokens)),
            dict(type="message_stop")])
        payload = b"".join(b"event: " + event["type"].encode() + b"\ndata: " + _encode(event) +
                           b"\n\n" for event in events)
    else:
        mime = "application/json"
        message.update(content=blocks, stop_reason=reason)
        message["usage"]["output_tokens"] = output_tokens
        payload = _encode(message)
    if not started:
        handler.send_response(200)
        handler.send_header("Content-Type", mime)
        handler.send_header("Content-Length", str(len(payload)))
        handler.send_header("Connection", "close")
        handler.end_headers()
    handler.wfile.write(payload)
    handler.wfile.flush()


def result(stdout):
    return _result(stdout, single=True)


def result_agent(stdout):
    return _result(stdout, single=False)


def _result(stdout, *, single):
    item = json.loads(stdout.decode("utf-8"))
    if (not isinstance(item, dict) or item.get("type") != "result" or item.get("subtype") != "success"
            or item.get("is_error") is not False or type(item.get("num_turns")) is not int
            or item["num_turns"] < 1 or (single and item["num_turns"] != 1)
            or item.get("stop_reason") != "end_turn" or item.get("permission_denials")
            or not isinstance(item.get("result"), str)
            or not item["result"].strip()):
        raise ValueError("Claude Code yanıtı doğrulanamadı.")
    return item["result"]
