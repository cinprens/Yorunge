"""Offline acceptance test for the EVREN executable used by Yörünge."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import re
import secrets
import select
import subprocess
import sys
import tempfile
import threading
import time

import evren_mcp as mcp


# SBPL's numeric port filter accepts "localhost" for loopback. The only URL
# given to the CLI is the IPv4 listener below. Paths are sandbox parameters.
_POLICY = """(version 1)
(deny default)
(import "system.sb")
(deny network*)
(deny mach-lookup)
(deny file-write* (subpath "/cores"))
(allow network-outbound (remote tcp "localhost:%d"))
(allow process-exec file-read* file-map-executable (literal (param "BIN")))
(allow file-read-metadata)
(allow file-read* file-write* (subpath (param "TEST")))
(deny file-link file-write-setugid file-write-owner)
"""


def _require(valid):
    if not valid:
        raise ValueError


def _encode(obj):
    return json.dumps(obj, ensure_ascii=False).encode("utf-8")


class _API(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def setup(self):
        super().setup()
        self.connection.settimeout(1.5)

    def _reply(self, mime, parts):
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(sum(map(len, parts))))
        self.end_headers()
        for part in parts:
            self.wfile.write(part)
            self.wfile.flush()

    def _event(self, delta, finish=None):
        data = {"id": "chatcmpl-test", "object": "chat.completion.chunk", "created": 1234567890,
                "model": self.server.model,
                "choices": [{"index": 0, "delta": delta, "finish_reason": finish}]}
        return b"data: " + _encode(data) + b"\r\n\r\n"

    def do_GET(self):
        api = self.server
        try:
            _require(self.headers.get_all("Authorization") == ["Bearer " + api.ticket])
            _require(not self.headers.get("Transfer-Encoding"))
            api.calls.append((self.command, self.path))
            if (self.command, self.path) == ("GET", "/v1/models"):
                body = {"object": "list", "data": [{"id": api.model, "object": "model", "owned_by": "local"}]}
                self._reply("application/json", [_encode(body)])
                return
            _require((self.command, self.path) == ("POST", "/v1/chat/completions"))
            size = int(self.headers.get("Content-Length", 0))
            _require(0 < size <= 2 * 1024 * 1024)
            request = json.loads(self.rfile.read(size))
            _require(request["model"] == api.model and request["stream"] is True)
            if getattr(api, "agent", False):
                return self.agent_response(request)
            message = request["messages"][-1]
            _require(message["role"] == "user" and message["content"].endswith(api.prompt))
            _require("plan" in message["content"][:-len(api.prompt)].lower())
            _require(any(tool.get("function", {}).get("name") == "read_file" for tool in request["tools"]))
            self._reply("text/event-stream", [
                self._event({"role": "assistant", "content": api.parts[0]}),
                self._event({"content": api.parts[1]}),
                self._event({}, "stop") + b"data: [DONE]\r\n\r\n",
            ])
        except Exception:
            api.failed = True
            self.close_connection = True

    def do_POST(self):
        if self.path == "/mcp" and getattr(self.server, "agent", False):
            return mcp.handle(self)
        return self.do_GET()

    def error(self, code, message):
        self.server.failed = True
        self.send_error(code)

    def agent_response(self, request):
        api = self.server
        names = {tool["function"]["name"] for tool in request["tools"]}
        message = request["messages"][-1]
        # Exercise the actual helper and MCP path with a disposable echo tool.
        # No Swift worker, personal data or actual action can enter this probe.
        if "task" not in names:
            _require("read_file" in names and mcp.PREFIX + "probe_echo" not in names)
            _require(api.challenge in str(message))
            answer = api.report
        else:
            _require(mcp.PREFIX + "probe_echo" in names)
            if message["role"] == "user":
                _require(message["content"].endswith(api.prompt))
                _require("todo_write" in names)
                name, args = "todo_write", {"todos": [{"content": "Test", "status": "in_progress"}]}
            elif message.get("tool_call_id") == "probe-todo_write":
                name = "task"
                args = {"description": "Test", "agent": "explore", "prompt": api.challenge}
            elif message.get("tool_call_id") == "probe-task":
                _require(api.report in message["content"])
                name, args = mcp.PREFIX + "probe_echo", {"text": api.challenge}
            else:
                _require(message.get("tool_call_id") == "probe-" + mcp.PREFIX + "probe_echo")
                _require(api.echo in message["content"])
                name, answer = "", api.echo
            if name:
                call = dict(index=0, id="probe-" + name, type="function",
                            function=dict(name=name, arguments=json.dumps(args)))
                self._reply("text/event-stream", [
                    self._event({"role": "assistant", "tool_calls": [call]}),
                    self._event({}, "tool_calls") + b"data: [DONE]\r\n\r\n"])
                return
        self._reply("text/event-stream", [
            self._event({"role": "assistant", "content": answer}),
            self._event({}, "stop") + b"data: [DONE]\r\n\r\n"])


def _run(command, cwd, env, prompt=""):
    # Bound both runtime and candidate output. Never forward CLI stderr, request
    # contents, filesystem paths or the temporary ticket to the GUI.
    deadline = time.monotonic() + 5
    with subprocess.Popen(command, cwd=cwd, env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
        out = bytearray()
        try:
            proc.stdin.write(prompt.encode("utf-8"))
            proc.stdin.close()
            while True:
                remaining = deadline - time.monotonic()
                _require(remaining > 0 and select.select([proc.stdout], [], [], remaining)[0])
                block = os.read(proc.stdout.fileno(), 65536)
                if not block:
                    break
                out.extend(block)
                _require(len(out) <= 1024 * 1024)
            _require(proc.wait(timeout=max(0, deadline-time.monotonic())) == 0)
            return out.decode("utf-8").strip()
        finally:
            if proc.poll() is None:
                proc.kill()


def probe(executable: Path, expected_version: str) -> None:
    """Accept only an exact version that implements the local GUI contract."""
    stage = "korumalı test ortamı"
    try:
        _require(sys.platform == "darwin" and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][a-zA-Z0-9.+-]+)?", expected_version))
        exe = executable.resolve(strict=True)
        _require(exe.is_file() and os.access(exe, os.X_OK))
        with tempfile.TemporaryDirectory(prefix="yorunge-probe-") as tmp, HTTPServer(("127.0.0.1", 0), _API) as api:
            root = Path(tmp).resolve()
            home, profile, project = root / "home", root / "profile", root / "project"
            for folder in (home, profile, project):
                folder.mkdir(mode=0o700)
            api.ticket = secrets.token_hex(32)
            api.model = "test/qwen-" + secrets.token_hex(4)
            api.prompt = "Kullanıcı\nDeneme metni " + secrets.token_hex(8)
            api.parts = ("Gökyüzü ", secrets.token_hex(8))
            api.calls, api.failed = [], False
            env = {"HOME": str(home), "TMPDIR": str(root), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                   "LANG": "en_US.UTF-8", "NO_COLOR": "1", "NO_PROXY": "127.0.0.1,localhost",
                   "EVREN_HOME": str(profile), "EVREN_CREDENTIAL_STORE": "none",
                   "EVREN_API_BASE": "http://127.0.0.1:%d/v1" % api.server_port,
                   "EVREN_LLM_API_KEY": api.ticket, "EVREN_MODEL": api.model}
            command = ["/usr/bin/sandbox-exec", "-D", "BIN=" + str(exe), "-D", "TEST=" + str(root),
                       "-p", _POLICY % api.server_port, str(exe)]
            worker = threading.Thread(target=api.serve_forever, args=(0.03,), daemon=True)
            worker.start()
            try:
                stage = "sürüm"
                _require(_run(command + ["--version"], project, env) == "evren " + expected_version)
                stage = "komut seçenekleri"
                help_text = _run(command + ["--help"], project, env)
                flags = {"models", "doctor", "--mode", "plan", "--max-turns", "--no-session",
                         "--output-format", "stream-json", "-m", "--model", "-C"}
                _require(flags.issubset(set(re.findall(r"[-\w]+", help_text))) and not api.calls)
                stage = "yerel model listesi"
                listing = _run(command + ["models", "--refresh"], project, env)
                _require(api.model in listing.split() and api.calls == [("GET", "/v1/models")])
                stage = "plan modu ve akışlı yanıt"
                args = ["--mode", "plan", "--no-session", "--max-turns", "8", "--output-format",
                        "stream-json", "-m", api.model, "-C", str(project)]
                output = _run(command + args, project, env, api.prompt)
                _require(not api.failed and api.calls == [("GET", "/v1/models"), ("POST", "/v1/chat/completions")])
                events = [json.loads(line) for line in output.splitlines()]
                answer = "".join(api.parts)
                _require(events[0]["type"] == "request" and events[0]["model"] == api.model)
                _require("".join(e["text"] for e in events if e["type"] == "text") == answer)
                result = events[-1]
                _require(result["type"] == "result" and result["outcome"] == "done"
                         and result["is_error"] is False and result["model"] == api.model
                         and result["result"] == answer and not result.get("session_id")
                         and not any(project.iterdir()))
                stage = "ajan, görev planı, yardımcı ve MCP"
                api.mcp_ticket = secrets.token_hex(32)
                api.challenge, api.report, api.echo = (secrets.token_hex(10) for _ in range(3))
                api.schemas = [dict(type="function", function=dict(name="probe_echo", description="Local echo test",
                               parameters=dict(type="object", properties={"text": {"type": "string"}}, required=["text"])))]
                def echo(name, arguments):
                    _require(name == "probe_echo" and arguments == {"text": api.challenge})
                    return api.echo, False

                api.perform = echo
                api.agent = True
                mcp.setup(profile, env, api.server_port, api.mcp_ticket)
                agent_args = ["--mode", "default", *args[2:], *mcp.flags(api.schemas, planning=True)]
                output = _run(command + agent_args, project, env, api.prompt)
                events = [json.loads(line) for line in output.splitlines()]
                _require(not api.failed and events[-1].get("result") == api.echo and not events[-1].get("is_error"))
                _require({"subagent_start", "subagent_end"}.issubset({e.get("type") for e in events}))
                _require(any(e.get("type") == "todos" and
                             e.get("todos") == [{"content": "Test", "status": "in_progress"}] for e in events))
                _require(not any(project.iterdir()))
            finally:
                api.shutdown()
                worker.join()
    except Exception:
        raise ValueError("EVREN CLI uyumluluk testi başarısız oldu (%s)." % stage) from None
