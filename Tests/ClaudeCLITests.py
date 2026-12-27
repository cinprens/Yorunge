"""No live model or credentials. Pass a native binary path to test the CLI, too."""
import io
import json
from http.server import BaseHTTPRequestHandler, HTTPServer, ThreadingHTTPServer
from pathlib import Path
import re
import secrets
import subprocess
import sys
from tempfile import TemporaryDirectory
import threading
import time

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
import cli_claude as adapter
import evren_mcp as mcp


MODEL = "unsloth/Qwen4-35B-A3B-GGUF"
PROMPT = "Örnek görev.\nİkinci satır."
ANSWER = "Yanıt ⭐\nİkinci satır."


def reject(function, *args):
    try:
        function(*args)
    except ValueError:
        return
    raise AssertionError("invalid input was accepted")


class Buffer:
    def __init__(self):
        self.headers = {}
        self.wfile = io.BytesIO()

    def send_response(self, code):
        assert code == 200

    def send_header(self, key, value):
        self.headers[key] = value

    def end_headers(self):
        pass


def contract():
    path = "/v1/messages?beta=true"
    blocks = [dict(type="text", text=text) for text in
              ["x-anthropic-billing-header: private_data", "Generic", "CWD: /private_data"]]
    user = dict(role="user", content=[dict(type="text", text=PROMPT)])
    data = dict(system=blocks, messages=[user], tools=[], stream=True, metadata={"id": "private_data"})
    assert adapter.parse(path, data) == [dict(role="system", content="Generic"), dict(role="user", content=PROMPT)]
    raw = dict(messages=[dict(role="user", content="CWD: my literal text")])
    assert adapter.parse("/v1/messages", raw) == raw["messages"]
    reject(adapter.parse, "/v1/messages/count_tokens", data)
    reject(adapter.parse, path, dict(data, tools=[dict(name="Bash")]))
    reject(adapter.parse, path, dict(data, messages=[user, user]))
    reject(adapter.parse, path, dict(data, messages=[dict(role="assistant", content="x")]))
    reject(adapter.parse, path, dict(data, messages=[dict(role="user", content=[dict(type="image")])]))
    reject(adapter.parse, path, dict(data, messages=[dict(role="user", content=[dict(type="tool_result")])]))
    for address in ("https://example.test/v1", "http://127.0.0.1:0/v1", "http://127.0.0.1:8080/?/v1"):
        reject(adapter.launch, "/usr/bin/false", Path.cwd(), address, "fake", MODEL)
    for stream in (True, False):
        target = Buffer()
        adapter.reply(target, {"stream": stream}, MODEL, ANSWER, 9, 4)
        payload = target.wfile.getvalue()
        assert int(target.headers["Content-Length"]) == len(payload)
        if stream:
            events = [json.loads(x[6:]) for x in payload.splitlines() if x.startswith(b"data: ")]
            assert [e["type"] for e in events] == [
                "message_start", "content_block_start", "content_block_delta",
                "content_block_stop", "message_delta", "message_stop"]
            assert events[2]["delta"]["text"] == ANSWER and events[4]["usage"]["output_tokens"] == 4
            waiting = Buffer()
            adapter.reply(waiting, {"stream": True}, MODEL, ANSWER, 9, 4, started=True)
            assert not waiting.headers and waiting.wfile.getvalue().startswith(b"event: message_start")
        else:
            message = json.loads(payload)
            assert message["content"][0]["text"] == ANSWER and message["usage"]["input_tokens"] == 9
    ok = dict(type="result", subtype="success", is_error=False, num_turns=1, stop_reason="end_turn", result=ANSWER)
    assert adapter.result(json.dumps(ok).encode()) == ANSWER
    for bad in (dict(is_error=True), dict(num_turns=2), dict(result=""), dict(stop_reason="max_tokens"),
                dict(permission_denials=["blocked"]), dict(subtype="error")):
        reject(adapter.result, json.dumps(dict(ok, **bad)).encode())
    reject(adapter.result, b"{}{}")
    print("OK Claude Code text-only conversion, private metadata removal, SSE, strict result and tool rejection")


def native(path):
    ticket = secrets.token_hex(32)
    calls = []

    class Relay(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            calls.append(False)
            self.send_error(404)

        def do_POST(self):
            calls.append(False)
            try:
                assert self.headers.get_all("Authorization") == ["Bearer " + ticket]
                assert not self.headers.get("x-api-key")
                length = int(self.headers.get("Content-Length", 0))
                assert 0 < length <= 128 * 1024
                body = json.loads(self.rfile.read(length))
                assert body["model"] == MODEL and body["stream"] is True
                messages = adapter.parse(self.path, body)
                assert messages[-1] == dict(role="user", content=PROMPT)
                assert not any(x in str(messages) for x in (ticket, "/Users/", "CWD:", "/private/", "billing-header:"))
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                for _ in range(2):
                    self.wfile.write(b'event: ping\ndata: {"type":"ping"}\n\n')
                    self.wfile.flush()
                    time.sleep(.2)
                adapter.reply(self, body, MODEL, ANSWER, 19, 12, started=True)
                calls[-1] = True
            except Exception:
                self.send_error(400)

    with TemporaryDirectory() as folder, HTTPServer(("127.0.0.1", 0), Relay) as server:
        root = Path(folder).resolve()
        argv, env = adapter.version(path, root)
        probe = subprocess.run(argv, cwd=root, env=env, capture_output=True, timeout=15)
        assert probe.returncode == 0 and re.fullmatch(rb"[\d.]+ \(Claude Code\)\s*", probe.stdout)
        worker = threading.Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        worker.start()
        try:
            argv, env = adapter.launch(path, root, "http://127.0.0.1:%d/v1" % server.server_port, ticket, MODEL)
            assert ticket not in str(argv) and "--no-session-persistence" in argv
            assert env["API_TIMEOUT_MS"] == "0" and env["CLAUDE_ENABLE_STREAM_WATCHDOG"] == "0"
            run = subprocess.run(argv, cwd=root, env=env, input=PROMPT.encode(), capture_output=True, timeout=20)
            assert run.returncode == 0 and adapter.result(run.stdout) == ANSWER
            assert calls == [True]
        finally:
            server.shutdown()
            worker.join()
    print("OK sandboxed Claude Code", probe.stdout.decode().split()[0], "one loopback request, SSE wait pings, exact model and text")


def call(uid, name, args):
    return dict(id=uid, type="function", function=dict(name=name, arguments=json.dumps(args)))


def agent_contract():
    path = "/v1/messages?beta=true"
    data = dict(stream=True, system=[dict(type="text", text="CWD: /fake")],
                messages=[dict(role="user", content=PROMPT)],
                tools=[dict(name=mcp.PREFIX + "read_file")])
    assert adapter.parse_agent(path, data) == ("", PROMPT, {}, {"read_file"})
    reject(adapter.parse_agent, path, dict(data, tools=[dict(name="Bash")]))
    reject(adapter.parse_agent, path, dict(data, tools=[dict(name="mcp__another__read_file")]))
    reject(adapter.parse_agent, path, dict(data, tools=data["tools"] * 2))
    reject(adapter.parse_agent, "/v1/messages/count_tokens", data)
    reject(adapter.parse_agent, path, dict(data, messages=data["messages"] * 2))
    result = dict(type="tool_result", tool_use_id="call_1", content="OK")
    multi = lambda blocks: dict(data, messages=data["messages"] + [dict(role="user", content=blocks)])
    assert adapter.parse_agent(path, multi([result]))[2] == {"call_1": "OK"}
    reject(adapter.parse_agent, path, multi([result, result]))
    reject(adapter.parse_agent, path, multi([dict(result, content=[dict(type="image")])]))
    reject(adapter.parse_agent, path, multi([dict(result, tool_use_id="invalid\n")]))
    good = call("call_1", "read_file", {"path": "örnek.txt"})
    duplicate_key = dict(good, function=dict(good["function"], arguments='{"path":"A","path":"B"}'))
    for invalid in ([good, good], [call("x", "Bash", {})], [call("x", "run_command", {})],
                    [call("x", "read_file", [])], [duplicate_key],
                    [call("x", "read_file", {"path": "a" * 32769})]):
        target = Buffer()
        reject(adapter.reply_agent, target, data, MODEL, "text", invalid, 1, 1)
        assert not target.headers and not target.wfile.getvalue()
    target = Buffer()
    adapter.reply_agent(target, data, MODEL, "text", [good], 12, 5, started=True)
    events = [json.loads(x[6:]) for x in target.wfile.getvalue().splitlines() if x.startswith(b"data: ")]
    assert events[4]["content_block"]["name"] == "mcp__yorunge__read_file"
    assert events[4]["content_block"]["id"] == "call_1"
    assert json.loads(events[5]["delta"]["partial_json"]) == {"path": "örnek.txt"}
    assert events[7]["delta"]["stop_reason"] == "tool_use"
    fake = dict(type="result", subtype="success", is_error=False, num_turns=4,
                stop_reason="end_turn", result=ANSWER)
    assert adapter.result_agent(json.dumps(fake).encode()) == ANSWER
    reject(adapter.result_agent, json.dumps(dict(fake, permission_denials=[{}])).encode())
    reject(adapter.result_agent, json.dumps(dict(fake, num_turns=0)).encode())
    ticket = secrets.token_hex(32)
    params = ("/usr/bin/false", Path.cwd(), "http://127.0.0.1:4556/v1", ticket, MODEL)
    reject(adapter.launch_agent, *params, ticket, ["read_file"])
    reject(adapter.launch_agent, *params, secrets.token_hex(32), ["*"])
    print("OK Claude agent catalog isolation, duplicate/unknown calls, arguments, results and separate tickets")


def native_agent(path, cancel=False):
    ticket, mcp_ticket = secrets.token_hex(32), secrets.token_hex(32)
    names = ["read_file", "task", "todo_write", "test_preview"]
    performed, rounds, failed = [], [], []
    waiting, finish = threading.Event(), threading.Event()
    schemas = [dict(type="function", function=dict(name=name, description="Synthetic test only",
                 parameters=dict(type="object", properties={"value": {"type": "integer"}}, required=["value"])))
               for name in names]

    def perform(name, args):
        performed.append((name, args["value"]))
        if cancel:
            waiting.set()
            finish.wait(8)
        return ("Örnek ret", True) if name == "task" else ("değer " + str(args["value"]), False)

    class Relay(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def error(self, code, text):
            failed.append(code)
            self.send_error(code)

        def do_GET(self):
            # This ephemeral server does not provide push notifications.
            if self.path != "/mcp":
                failed.append("path")
            self.send_error(405)

        def do_POST(self):
            if self.path == "/mcp":
                try:
                    return mcp.handle(self)
                except (BrokenPipeError, ConnectionResetError):
                    if not cancel:
                        failed.append("disconnected")
                    return
            try:
                assert self.headers.get_all("Authorization") == ["Bearer " + ticket]
                size = int(self.headers["Content-Length"])
                assert 0 < size < 128 * 1024
                body = json.loads(self.rfile.read(size))
                assert body["model"] == MODEL and body["stream"] is True
                system, prompt, outputs, offered = adapter.parse_agent(self.path, body)
                assert prompt == PROMPT and offered == set(names)
                assert not any(v in system for v in (ticket, mcp_ticket, "CWD:", "billing-header:", "/Users/"))
                rounds.append(outputs)
                if len(rounds) == 1:
                    assert not outputs
                    text = "Kontrol ediyorum."
                    calls = [call("call_a", "read_file", {"value": 1})]
                    if not cancel:
                        calls.append(call("call_b", "task", {"value": 2}))
                elif len(rounds) == 2:
                    assert outputs == {"call_a": "değer 1", "call_b": "Örnek ret"}
                    text = ""
                    calls = [call("call_c", "test_preview", {"value": 3})]
                else:
                    assert len(rounds) == 3 and outputs == {"call_c": "değer 3"}
                    text, calls = ANSWER, []
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(b'event: ping\ndata: {"type":"ping"}\n\n')
                adapter.reply_agent(self, body, MODEL, text, calls, 90, 20, started=True)
            except Exception:
                failed.append("round " + str(len(rounds)))
                self.send_error(400)

    with TemporaryDirectory() as folder, ThreadingHTTPServer(("127.0.0.1", 0), Relay) as server:
        server.schemas, server.mcp_ticket, server.perform = schemas, mcp_ticket, perform
        worker = threading.Thread(target=server.serve_forever, args=(.05,), daemon=True)
        worker.start()
        try:
            argv, env = adapter.launch_agent(path, Path(folder), "http://127.0.0.1:%d/v1" % server.server_port,
                                             ticket, MODEL, mcp_ticket, names)
            assert all(secret not in str(argv) for secret in (ticket, mcp_ticket))
            assert argv[argv.index("--tools") + 1] == "" and "--strict-mcp-config" in argv
            with subprocess.Popen(argv, cwd=folder, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL) as process:
                try:
                    if cancel:
                        process.stdin.write(PROMPT.encode())
                        process.stdin.close()
                        assert waiting.wait(10)
                        process.terminate()
                        process.wait(timeout=5)
                        assert len(rounds) == 1 and performed == [("read_file", 1)]
                    else:
                        out, _ = process.communicate(input=PROMPT.encode(), timeout=25)
                        assert not failed, failed
                        assert process.returncode == 0 and adapter.result_agent(out) == ANSWER
                        assert len(rounds) == 3
                        assert sorted(performed) == [("read_file", 1), ("task", 2), ("test_preview", 3)]
                finally:
                    finish.set()
                    if process.poll() is None:
                        process.kill()
                    process.wait()
        finally:
            server.shutdown()
            worker.join()
    print("OK Claude native MCP", "cancellation" if cancel else "three model turns, two tools in one turn, errors and final text")


if __name__ == "__main__":
    contract()
    agent_contract()
    if len(sys.argv) > 1:
        native(sys.argv[1])
        native_agent(sys.argv[1])
        native_agent(sys.argv[1], cancel=True)
