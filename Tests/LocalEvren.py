"""Run python3 Tests/LocalEvren.py [path/to/evren-yerel.py]. Loopback fixtures only."""
import http.client
import importlib.util
import json
import os
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Event, Thread
from unittest.mock import patch

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
MODEL = "qwen/qwen4-35b-a3b"
PROMPT = "Yalnızca deneme metni."
ANSWER = "Çiçek ve gökyüzü."
MODELS = "/v1/models"
CHAT = "/v1/chat/completions"
sys.path.insert(0,str(ROOT / "Sources"))
import evren_compat
def tested_version(exe):
    value = evren_compat.recognized(Path.home(), evren_compat.fingerprint(exe))
    return ("evren " + value) if value else None


def encode(data):
    return json.dumps(data, ensure_ascii=False).encode()


def stream():
    def event(delta, finish=None):
        return b"data: " + encode({
            "id": "chatcmpl-local", "object": "chat.completion.chunk", "created": 1234567890,
            "model": MODEL, "choices": [{"index": 0, "delta": delta, "finish_reason": finish}],
        }) + b"\r\n\r\n"
    return (event({"role": "assistant", "content": "Çiçek "}),
            event({"content": "ve gökyüzü."}) + event({}, "stop") + b"data: [DONE]\r\n\r\n")


class Model(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        headers = {k.lower(): v for k, v in self.headers.items()}
        self.server.requests.append((self.command, self.path, headers, json.loads(body) if body else None))
        status, mime = 200, "application/json"
        if self.server.redirect:
            status, chunks = 307, (b"",)
        elif self.path == MODELS:
            chunks = (encode({"object": "list", "data": [
                {"object": "model", "id": key, "owned_by": "local"} for key in self.server.ids]}),)
        elif self.path == CHAT:
            mime, chunks = "text/event-stream; charset=utf-8", stream()
        else:
            status, chunks = 404, (b"{}",)
        self.send_response(status)
        if self.server.redirect:
            self.send_header("Location", self.server.redirect)
        self.send_header("Set-Cookie", "fixture-only=1")
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(sum(map(len, chunks))))
        self.end_headers()
        self.wfile.write(chunks[0])
        self.wfile.flush()
        if len(chunks) > 1:
            self.server.release.wait(5)
            self.wfile.write(chunks[1])

    do_POST = do_GET


@contextmanager
def serve(server):
    with server:
        thread = Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join()


def fixture():
    s = ThreadingHTTPServer(("127.0.0.1", 0), Model)
    s.address = "http://127.0.0.1:%d" % s.server_port
    s.requests, s.ids, s.redirect = [], [MODEL, "another-model"], None
    s.release = Event()
    s.release.set()
    return s


def check_direct(mod, lm, sink, tmp):
    assert mod.destination("localhost") == ("127.0.0.1", 1234)
    with patch.dict(os.environ, {"YORUNGE_LM_MODEL": MODEL}, clear=True):
        assert mod.selected_model(["--", "-m", "other"]) == MODEL
        assert mod.selected_model(["--mode", "plan", "-m", "unsloth/new-model"]) == "unsloth/new-model"
        assert mod.selected_model(["--model=local/gguf"]) == "local/gguf"
    for address in ("http://127.0.0.1:0", "127.0.0.1:65536", "127.0.0.1:4567/not-api",
                    "https://127.0.0.1:1234", "http://name:pass@127.0.0.1", "example.invalid",
                    "0.0.0.0", "127.0.0.2", "172.32.0.1", "203.0.113.1", "127.0.0.1?key=value"):
        try:
            mod.destination(address)
        except ValueError:
            continue
        raise AssertionError("Invalid endpoint accepted: " + address)
    with serve(mod.LocalServer(lm.address + "/v1/", MODEL)) as relay:
        assert relay.server_address[0] == "127.0.0.1"
        with patch.dict(os.environ, {"EVREN_LLM_API_KEY": "dummy", "EVREN_DEV": "1",
                                     "EVREN_API_BASE": sink.address}, clear=True):
            env = mod.local_env(relay, tmp)
        assert env["EVREN_LLM_API_KEY"] == relay.ticket and "EVREN_DEV" not in env
        assert env["EVREN_API_BASE"] == "http://127.0.0.1:%d/v1" % relay.server_port
        assert env["EVREN_HOME"] == str(tmp) and env["EVREN_CREDENTIAL_STORE"] == "none"
        with patch.dict(os.environ, {"YORUNGE_DESKTOP_PLAN":"1", "HTTPS_PROXY": sink.address,
                                     "UNRELATED_SECRET": "fixture"}):
            clean = mod.local_env(relay, tmp)
        assert "HTTPS_PROXY" not in clean and "UNRELATED_SECRET" not in clean
        assert clean["HOME"] == str(tmp) and clean["EVREN_API_BASE"] == env["EVREN_API_BASE"]
        if sys.platform == "darwin":
            # Two real loopback listeners. Only the dedicated relay is reachable.
            command = mod.desktop_command(Path("/usr/bin/nc"), tmp, relay.server_port)
            def connect(port):
                return subprocess.run(command + ["-n", "-z", "-w", "2", "127.0.0.1", str(port)],
                                      cwd=tmp, env=clean, capture_output=True, timeout=5)
            allowed = connect(relay.server_port)
            assert allowed.returncode == 0, allowed.stderr
            assert connect(sink.server_port).returncode != 0
            assert connect(lm.server_port).returncode != 0
            print("OK desktop plan sandbox • only its own loopback relay is accessible")

        def request(path, payload=None, authorized=True):
            conn = http.client.HTTPConnection(*relay.server_address, timeout=3)
            headers = {"Cookie": "fixture-key=xyz", "X-Test": "local"}
            if authorized:
                headers["Authorization"] = "Bearer " + relay.ticket
            conn.request("GET" if payload is None else "POST", path,
                         None if payload is None else encode(payload), headers)
            with conn.getresponse() as res:
                assert res.getheader("Location") is None and res.getheader("Set-Cookie") is None
                if res.status == 200 and path == CHAT:
                    assert res.getheader("Content-Type") == "text/event-stream"
                    # Release the second event only after the first reached the client.
                    first = res.readline()
                    lm.release.set()
                    assert first + res.read() == b"".join(stream())
                    return res.status, None
                return res.status, json.loads(res.read())

        assert request(MODELS, authorized=False)[0] == 401
        assert request("/v1/other")[0] == 404
        assert request(CHAT, {"model": "another-model"})[0] == 400
        assert request(CHAT, {})[0] == 400
        assert not lm.requests
        status, result = request(MODELS)
        assert status == 200 and [item["id"] for item in result["data"]] == [MODEL]
        lm.ids.remove(MODEL)
        assert request(MODELS)[0] == 404
        lm.ids.append(MODEL)
        lm.release.clear()
        payload = {"model": MODEL, "stream": True, "evren_tools": ["remote"], "messages": []}
        assert request(CHAT, payload)[0] == 200
        method, path, headers, sent = lm.requests[-1]
        assert (method, path, headers["accept"]) == ("POST", CHAT, "text/event-stream")
        assert sent["model"] == MODEL and "evren_tools" not in sent
        assert all(not {"authorization", "cookie", "x-test"}.intersection(h) for _, _, h, _ in lm.requests)
        lm.redirect = sink.address + "/redirected"
        assert request(CHAT, payload)[0] == 502 and request(MODELS)[0] == 502
        assert not sink.requests
        lm.redirect = None
        lm.requests.clear()


def check_cli(launcher, lm, tmp):
    real = Path.home() / ".local/bin/evren"
    if not real.is_file():
        return "SKIP real CLI (not installed)"
    # The CLI sees only a disposable HOME, an empty profile, an empty project and a
    # symlink to the installed executable. macOS denies outbound non-loopback sockets.
    project, home, profile = tmp / "Örnek proje", tmp / "home", tmp / "profile"
    project.mkdir()
    link = home / ".local/bin/evren"
    link.parent.mkdir(parents=True)
    link.symlink_to(real)
    env = {"HOME": str(home), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
           "TMPDIR": str(tmp), "YORUNGE_EVREN_HOME": str(profile), "YORUNGE_LM_ADDRESS": lm.address,
           "YORUNGE_LM_MODEL": MODEL}
    policy = ('(version 1)(allow default)(deny network-outbound)'
              '(allow network-outbound (remote ip "localhost:*"))')
    sandbox = ["/usr/bin/sandbox-exec", "-p", policy] if sys.platform == "darwin" else []

    def execute(args, stdin="", **extra):
        return subprocess.run(sandbox + args, env={**env, **extra}, cwd=project, input=stdin,
                              capture_output=True, text=True, timeout=20, check=False)

    expected = tested_version(real)
    if not expected:
        return "SKIP real CLI (unverified binary)"
    key = evren_compat.fingerprint(real)
    if key not in evren_compat.BASELINE:
        meta = evren_compat.directory(home)
        meta.mkdir(parents=True, mode=0o700)
        (meta / (key + ".json")).write_text(json.dumps(dict(sha256=key, protocol=evren_compat.PROTOCOL,
                                                           version=expected.split()[1])))
    version = execute([str(link), "--version"])
    assert version.returncode == 0, version.stderr
    assert version.stdout.strip() == expected
    args = [sys.executable, "-I", str(launcher)]
    assert execute(args + ["models", "--refresh"], YORUNGE_LM_MODEL="").returncode != 0
    assert not lm.requests
    models = execute(args + ["models", "--refresh"])
    assert models.returncode == 0 and MODEL in models.stdout, (models.stdout, models.stderr)
    assert "another-model" not in models.stdout
    assert [(r[0], r[1]) for r in lm.requests] == [("GET", MODELS)]
    lm.requests.clear()
    response = execute(args + ["--mode", "plan", "--no-session", "--output-format", "stream-json",
                               "-m", MODEL], stdin=PROMPT + "\n")
    assert response.returncode == 0, (response.stdout, response.stderr)
    events = [json.loads(line) for line in response.stdout.splitlines()]
    assert any(e["type"] == "text" for e in events), events
    result = events[-1]
    assert result["type"] == "result" and result["outcome"] == "done" and result["result"] == ANSWER, events
    assert result["model"] == MODEL and not result["is_error"]
    assert len(lm.requests) == 1
    method, path, headers, sent = lm.requests[0]
    assert (method, path) == ("POST", CHAT) and "authorization" not in headers
    assert sent["stream"] and sent["model"] == MODEL and PROMPT in sent["messages"][-1]["content"]
    # A later LM Studio model can be selected without changing the installed default.
    other = "unsloth/test-local-model"
    lm.ids.append(other)
    lm.requests.clear()
    changed = execute(args + ["--mode", "plan", "--no-session", "-m", other, "-p", PROMPT])
    assert changed.returncode == 0 and ANSWER in changed.stdout, (changed.stdout, changed.stderr)
    assert len(lm.requests) == 1 and lm.requests[0][-1]["model"] == other
    if sys.platform == "darwin":
        lm.requests.clear()
        # The desktop launcher itself applies sandbox-exec, so no nested sandbox.
        plan = subprocess.run(args + ["--mode", "plan", "--no-session", "--max-turns", "8",
                                      "--output-format", "stream-json", "-m", MODEL, "-C", str(project)],
                              env={**env, "YORUNGE_DESKTOP_PLAN": "1"}, cwd=project,
                              input=PROMPT + "\n", capture_output=True, text=True, timeout=20)
        assert plan.returncode == 0, (plan.stdout, plan.stderr)
        assert json.loads(plan.stdout.splitlines()[-1])["result"] == ANSWER
        assert any(r[1] == CHAT for r in lm.requests)
        print("OK real EVREN desktop plan • local relay under the GUI sandbox")
    assert not list(project.iterdir()), "Unexpected project writes"
    return "OK real EVREN CLI • models --refresh, piped stdin, plan, SSE → stream-json, -m override"


if __name__ == "__main__":
    launcher = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "Sources/evren-yerel.py").resolve(strict=True)
    spec = importlib.util.spec_from_file_location("evren_local", launcher)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    with TemporaryDirectory() as d, serve(fixture()) as lm, serve(fixture()) as sink:
        tmp = Path(d).resolve()
        check_direct(mod, lm, sink, tmp)
        print("OK local relay • filtering, headers, streaming, redirects, input validation")
        print(check_cli(launcher, lm, tmp))
