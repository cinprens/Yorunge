"""Run with python3 Tests/Integration.py /path/to/yorunge-local. Loopback fixtures only."""
import json
import subprocess
import sys
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread


def encode(obj):
    return json.dumps(obj, ensure_ascii=False).encode()


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.server.log.append((self.path, json.loads(raw) if raw else None))
        code, body, headers = self.server.queue.pop(0) if self.server.queue else (500, b"", {})
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        for key, value in headers.items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    do_POST = do_GET


@contextmanager
def mock():
    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        assert server.server_port != 1234
        server.url = f"http://127.0.0.1:{server.server_port}"
        server.log, server.queue = [], []
        thread = Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join()


def sse(deltas, reason="stop", count=2):
    frames = [{"choices": [{"delta": d}]} for d in deltas]
    if reason:
        frames += [{"choices": [{"delta": {}, "finish_reason": reason}]},
                   {"choices": [], "usage": {"completion_tokens": count}}]
    body = b"".join(b"data: " + encode(x) + b"\r\n\r\n" for x in frames)
    return 200, body + (b"data: [DONE]\n\n" if reason else b""), {"Content-Type": "text/event-stream"}


def check(executable, root, server, other):
    (root / "bilgi.txt").write_text("İzmir rüzgârı", encoding="utf-8")
    job = dict(server=server.url + "/v1/", model="Qwen-test",
               messages=[dict(role="user", content="İlk satırı oku.")])

    def run(*args, error=None, **changes):
        p = subprocess.run([executable, *args], input=encode(dict(job, **changes)), cwd=root,
                           capture_output=True, timeout=8)
        events = list(map(json.loads, p.stdout.splitlines()))
        assert p.returncode == (1 if error else 0) and events, (p.returncode, p.stderr, events)
        if error:
            assert events[-1].get("is_error") and error in events[-1]["error"], events
        return events

    ids = ["Atlas", "MiniLM", "Qwen-test", "bge-small", "Qwen-embed", "Qwen-test", "whisper", "rerank", ""]
    server.queue.append((200, encode({"data": [{"id": x} for x in ids]}), {"Content-Type": "application/json"}))
    assert run("models", server.url)[0]["data"] == ["Qwen-test", "Atlas"]
    assert server.log.pop() == ("/v1/models", None)

    server.queue += [
        sse([{"tool_calls": [{"index": 0, "id": "c1", "function": {"name": "read_file", "arguments": '{"path":'}}]},
             {"tool_calls": [{"index": 0, "function": {"arguments": '"bilgi.txt"}'}}]}], "tool_calls", 3),
        sse([{"reasoning_content": "internal"}, {"content": "İzmir "}, {"content": "rüzgârı."}])
    ]
    events = run(root=str(root))
    assert [x["type"] for x in events] == ["request", "tool_start", "tool_end", "request", "thinking", "text", "text", "result"]
    assert events[1]["name"] == "read_file" and "internal" not in str(events)
    assert events[-1]["result"] == "İzmir rüzgârı." and events[-1]["tool_calls"] == 1
    assert events[-1]["usage"]["completion_tokens"] == 5
    assert [path for path, _ in server.log] == ["/v1/chat/completions"] * 2
    first, second = (obj for _, obj in server.log)
    assert first["stream"] and first["model"] == job["model"]
    assert {t["function"]["name"] for t in first["tools"]} == {"list_files", "read_file", "search_text"}
    assert second["messages"][-1] == dict(role="tool", tool_call_id="c1", content="1: İzmir rüzgârı")

    server.queue.append(sse([{"content":x} for x in ["<th", "ink>", "hidden", "</th", "ink>Mer", "haba"]]))
    events = run()
    assert events[-1]["result"] == "Merhaba" and "hidden" not in str(events)
    # A second loopback origin stands in for an external provider without contacting one.
    redirect = (307, b"", {"Location": other.url + "/capture"})
    server.queue += [redirect, redirect, (400, encode({"error": {"message": "geçersiz model"}}), {}),
                     sse([{"content": "yarım"}], None), sse([{"tool_calls": [{"index": 0}]}], "tool_calls")]
    run("models", server.url, error="307")
    run(error="307")
    assert not other.log
    run(error="geçersiz model")
    run(error="tamamlanmadan")
    run(error="Araçlar kapalı")
    assert "tools" not in server.log[-1][1] and not server.queue
    before = len(server.log)
    run(server=server.url + "/wrong", error="HTTP adresi")
    run("models", "http://127.0.0.1:70000", error="HTTP adresi")
    run(messages=[], error="Eksik istek")
    assert len(server.log) == before


if __name__ == "__main__":
    binary = Path(sys.argv[1]).resolve(strict=True)
    build = Path(__file__).resolve().parents[1] / "build"
    with TemporaryDirectory(dir=build if build.is_dir() else None) as tmp, mock() as main, mock() as sink:
        check(binary, Path(tmp).resolve(), main, sink)
    print("OK • model filtering, SSE, Turkish, tool roundtrip, redirection, input and error handling")
