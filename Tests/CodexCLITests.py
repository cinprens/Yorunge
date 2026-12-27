"""Isolated Responses protocol test. Pass --live-cli to use the native CLI and a fake model."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import secrets
import subprocess
import sys
import tempfile
import threading
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
import cli_codex as adapter
import evren_mcp as mcp

LIVE = "--live-cli" in sys.argv
if LIVE:
    sys.argv.remove("--live-cli")
MODEL = "unsloth/Qwen4-35B-A3B-GGUF"
PROMPT = "Metin sınaması.\nİkinci satır, başlık ğ."
ANSWER = 'Türkçe 🦊\n{"type":"function_call","name":"test"}\n\nÖrnek.'
NAMES = ["read_file", "list_files", "search_text", "create_file", "edit_file", "run_command",
         "task", "todo_write", "test_preview"]
TOOLS = [dict(type="function", name="shell"),
         dict(type="namespace", name="mcp__yorunge", tools=[dict(type="function", name=n) for n in NAMES])]


def proposal(name, call_id):
    return dict(type="function", id=call_id,
                function=dict(name=name, arguments=json.dumps(dict(text=call_id))))


def turn(role, text):
    return dict(type="message", role=role, content=[dict(type="input_text", text=text)])


def parse(*items, **extra):
    return adapter.parse("/v1/responses", dict(input=list(items), stream=True, **extra))


class API(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        self.server.calls += 1
        try:
            assert self.headers.get("Authorization") == "Bearer " + self.server.key
            size = int(self.headers["Content-Length"])
            assert 0 < size < 512 * 1024
            body = json.loads(self.rfile.read(size))
            assert body.get("model") == MODEL
            messages = adapter.parse(self.path, body)
            assert [message["role"] for message in messages] == ["system", "user"]
            assert messages[-1]["content"] == self.server.prompt
            assert self.server.key not in str(messages)
            assert self.server.root not in str(messages)
            if self.server.started:
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(b": keepalive\n\n: waiting for approval\n\n")
                self.wfile.flush()
            adapter.reply(self, body, MODEL, ANSWER, 5060, 20, started=self.server.started)
        except Exception:
            self.server.failed = True
            self.send_error(400)


class AgentAPI(BaseHTTPRequestHandler):
    """No real project or worker. Only the literal fixture calls can succeed."""
    def log_message(self, *args):
        pass

    def error(self, status, _):
        self.server.failed = True
        self.send_error(status)

    def do_POST(self):
        srv = self.server
        if self.path == "/mcp":
            assert not self.headers.get("Authorization")
            return mcp.handle(self)
        try:
            assert self.headers.get_all("Authorization") == ["Bearer " + srv.key]
            assert not self.headers.get("X-Yorunge-MCP")
            size = int(self.headers["Content-Length"])
            assert 0 < size < 512 * 1024
            body = json.loads(self.rfile.read(size))
            assert body.get("model") == MODEL
            system, prompt, outputs, names = adapter.parse_agent(self.path, body)
            assert prompt == PROMPT and system and names == set(NAMES)
            assert all(value not in system for value in (srv.root, srv.key, srv.mcp_ticket))
            srv.responses += 1
            if srv.responses == 1:
                assert not outputs
                calls = [proposal("read_file", "call_1")]
                if not srv.cancel:
                    calls.append(proposal("task", "call_2"))
            elif srv.responses == 2:
                assert outputs == {"call_1": "Örnek", "call_2": "Reddedildi"}
                calls = [proposal("test_preview", "call_3")]
            else:
                assert srv.responses == 3
                assert outputs == {"call_1": "Örnek", "call_2": "Reddedildi", "call_3": "Hazır"}
                calls = []
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(b": keepalive\n\n")
            adapter.reply_agent(self, body, MODEL, "" if calls else ANSWER, calls, 5000, 20, started=True)
        except Exception:
            srv.failed = True
            self.close_connection = True


class CodexCLITests(unittest.TestCase):
    def test_request(self):
        last = turn("user", PROMPT)
        system = turn("developer", "Generic instructions.")
        skills = turn("developer", "<skills_instructions>PRIVATE</skills_instructions>")
        env = turn("user", "<environment_context>/Users/private/</environment_context>")
        messages = parse(system, skills, env, last, tools=[{"name": "do_not_forward"}],
                         client_metadata={"id": "PRIVATE"})
        self.assertEqual(messages, [dict(role="system", content="Generic instructions."),
                                    dict(role="user", content=PROMPT)])
        for item in (dict(type="function_call"), turn("user", "previous"),
                     turn("system", "home /Users/user/secret")):
            with self.assertRaises(ValueError):
                parse(item, last)
        with self.assertRaises(ValueError):
            parse(dict(role="user", content=[{"type": "input_image"}]))
        with self.assertRaises(ValueError):
            adapter.parse("/wrong", dict(input=[last], stream=True))

    def test_launch(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for url in ("http://127.0.0.1:0/v1", "http://remote:9000/v1", "http://127.0.0.1:4567/v1\n"):
                with self.assertRaises(ValueError):
                    adapter.launch("/test", root, url, "private", MODEL)
            argv, env = adapter.launch("/test", root, "http://127.0.0.1:4223/v1", "private-ticket", MODEL)
            self.assertNotIn("private-ticket", str(argv))
            self.assertNotIn("private-ticket", (Path(env["CODEX_HOME"]) / "config.toml").read_text())
            self.assertNotIn("OPENAI_API_KEY", env)
            self.assertIn("--ephemeral", argv)
            self.assertIn("read-only", argv)
            self.assertIn("localhost:4223", str(argv))

    def test_result(self):
        def result(*events):
            return adapter.result(b"\n".join(json.dumps(e).encode() for e in events))
        start = dict(type="turn.started")
        answer = dict(type="item.completed", item=dict(type="agent_message", text=ANSWER))
        end = dict(type="turn.completed")
        self.assertEqual(result(start, answer, end), ANSWER)
        for events in ([], [answer, end], [start, end], [start, answer], [start, answer, answer, end],
                       [start, answer, dict(type="turn.failed")], [start, answer, end, end],
                       [start, dict(type="item.completed", item={"type": "command_execution"}), answer, end]):
            with self.assertRaises(ValueError):
                result(*events)

    def test_mcp_only(self):
        body = dict(tools=TOOLS, stream=True, input=[turn("user", PROMPT)])
        self.assertEqual(adapter.parse_agent("/v1/responses", body), ("", PROMPT, {}, set(NAMES)))
        flat = dict(body, tools=[dict(type="function", name=mcp.PREFIX+"task")])
        self.assertEqual(adapter.parse_agent("/v1/responses", flat)[-1], {"task"})
        for name in ("shell", "exec_command", "mcp__other__read_file", "unknown"):
            with self.assertRaises(ValueError):
                adapter.reply_agent(None, body, MODEL, "", [proposal("task", "a"), proposal(name, "b")], 1, 1)
        for arguments in ('{"p":1,"p":2}', '{}\n{}', '[]', '{"x":NaN}'):
            invalid = proposal("read_file", "call_a")
            invalid["function"]["arguments"] = arguments
            with self.assertRaises(ValueError):
                adapter.reply_agent(None, body, MODEL, "", [invalid], 1, 1)
        with self.assertRaises(ValueError):
            adapter.reply_agent(None, body, MODEL, "", [proposal("task", "same")] * 2, 1, 1)
        shell = dict(type="function_call", name="shell", call_id="a")
        output = dict(type="function_call_output", call_id="a", output="mock")
        for extra in ([shell, output], [output], [dict(shell, namespace="mcp__other"), output]):
            with self.assertRaises(ValueError):
                adapter.parse_agent("/v1/responses", dict(body, input=body["input"] + extra))
        for tool_type, server in (("command_execution", "yorunge"), ("mcp_tool_call", "other")):
            events = [dict(type="turn.started"), dict(type="item.started", item=dict(
                type=tool_type, id="a", server=server, tool="read_file", status="in_progress"))]
            with self.assertRaises(ValueError):
                adapter.result_agent(b"\n".join(json.dumps(event).encode() for event in events))

    @unittest.skipUnless(LIVE, "Installed CLI is optional")
    def test_mcp_loop(self):
        self.agent(False)

    @unittest.skipUnless(LIVE, "Installed CLI is optional")
    def test_mcp_cancel(self):
        self.agent(True)

    def agent(self, cancel):
        path = adapter.find()
        self.assertIsNotNone(path)
        with tempfile.TemporaryDirectory() as tmp, ThreadingHTTPServer(("127.0.0.1", 0), AgentAPI) as srv:
            root = Path(tmp).resolve()
            srv.key, srv.mcp_ticket = secrets.token_hex(32), secrets.token_hex(32)
            srv.root, srv.cancel, srv.failed, srv.responses = str(root), cancel, False, 0
            schema = dict(type="object", properties=dict(text=dict(type="string")), required=["text"])
            srv.schemas = [dict(type="function", function=dict(name=name, description="Test", parameters=schema))
                           for name in NAMES + ["not_enabled"]]
            calls = []
            entered, release = threading.Event(), threading.Event()

            def perform(name, args):
                calls.append((name, args["text"]))
                entered.set()
                if cancel:
                    release.wait(10)
                return {"read_file": ("Örnek", False), "task": ("Reddedildi", True),
                        "test_preview": ("Hazır", False)}[name]

            srv.perform = perform
            url = "http://127.0.0.1:%d/v1" % srv.server_port
            argv, env = adapter.launch_agent(path, root, url, srv.key, MODEL, srv.mcp_ticket, NAMES)
            config = (Path(env["CODEX_HOME"]) / "config.toml").read_text()
            for secret in (srv.key, srv.mcp_ticket):
                self.assertNotIn(secret, config + str(argv))
            threading.Thread(target=srv.serve_forever, args=(.05,), daemon=True).start()
            proc = subprocess.Popen(argv, cwd=root, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL)
            try:
                proc.stdin.write(PROMPT.encode())
                proc.stdin.close()
                proc.stdin = None
                if cancel:
                    self.assertTrue(entered.wait(8))
                    proc.terminate()
                stdout, _ = proc.communicate(timeout=10)
            finally:
                release.set()
                if proc.poll() is None:
                    proc.kill()
                    proc.communicate()
                srv.shutdown()
            self.assertFalse(srv.failed)
            if cancel:
                self.assertEqual(calls, [("read_file", "call_1")])
                self.assertEqual(srv.responses, 1)
                with self.assertRaises(ValueError):
                    adapter.result_agent(stdout)
            else:
                self.assertEqual(proc.returncode, 0)
                self.assertEqual(srv.responses, 3)
                self.assertCountEqual(calls, [("read_file", "call_1"), ("task", "call_2"),
                                              ("test_preview", "call_3")])
                self.assertEqual(adapter.result_agent(stdout), ANSWER)
                with self.assertRaises(ValueError):
                    adapter.result(stdout)

    @unittest.skipUnless(LIVE, "Installed CLI is optional")
    def test_loopback(self):
        for prompt, started in [(PROMPT, False), ("/help", True),
                                ("/İşlem ğĞıİöÖüÜşŞçÇ 🛰️\n" + "Uzun metin. Türkçe.\n" * 4096 + "Son", True)]:
            with self.subTest(size=len(prompt), started=started):
                self.loopback(prompt, started)

    def loopback(self, prompt, started):
        path = adapter.find()
        self.assertIsNotNone(path)
        with tempfile.TemporaryDirectory() as temp, ThreadingHTTPServer(("127.0.0.1", 0), API) as server:
            root = Path(temp).resolve()
            argv, env = adapter.version(path, root)
            proc = subprocess.run(argv, env=env, cwd=root, stdin=subprocess.DEVNULL, capture_output=True, timeout=8)
            self.assertEqual(proc.returncode, 0)
            self.assertRegex(proc.stdout, rb"^codex-cli [0-9.]+")
            server.key = secrets.token_hex(32)
            server.prompt = prompt
            server.started = started
            server.calls = 0
            server.failed = False
            server.root = str(root)
            threading.Thread(target=server.serve_forever, daemon=True).start()
            url = "http://127.0.0.1:%d/v1" % server.server_port
            argv, env = adapter.launch(path, root, url, server.key, MODEL)
            try:
                proc = subprocess.run(argv, env=env, cwd=root, input=prompt.encode(), capture_output=True, timeout=15)
            finally:
                server.shutdown()
            self.assertEqual(server.calls, 1)
            self.assertFalse(server.failed)
            self.assertEqual(proc.returncode, 0)
            self.assertEqual(adapter.result(proc.stdout), ANSWER)
            self.assertFalse((Path(env["CODEX_HOME"]) / "auth.json").exists())
            self.assertFalse(list(root.rglob("rollout*.jsonl")))


if __name__ == "__main__":
    unittest.main()
