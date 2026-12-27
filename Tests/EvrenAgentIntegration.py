"""Exercise EVREN, the loopback Swift probe, MCP and the real approval worker offline."""
from http.server import ThreadingHTTPServer
import base64
import json
import os
from pathlib import Path
from select import select
from shutil import copy2
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Barrier, Event
from time import monotonic, sleep

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "Tests"), str(ROOT / "Sources")]
from AgentIntegration import ACTIONS, COMMAND, CREATE, EDIT, RUN, names
from LocalEvren import encode, evren_compat, serve
from UnslothAgentIntegration import MODEL, SECRET
from evren_compaction import estimate
from evren_mcp import PREFIX, valid_preview
from evren_probe import _API


# Synthetic 2 x 2 grey JPEG, generated locally with CoreGraphics.
PICTURE = (
    "/9j/4AAQSkZJRgABAQAASABIAAD/4QBARXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAAqAC"
    "AAQAAAABAAAAAqADAAQAAAABAAAAAgAAAAD/wAALCAACAAIBAREA/8QAHwAAAQUBAQEBAQEAAAAAAAAA"
    "AAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII"
    "0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3"
    "R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19"
    "jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/9sAQwACAgICAgIDAgIDBQMDAwUGBQUFBQYIBgYGBgYICgg"
    "ICAgICAoKCgoKCgoKDAwMDAwMDg4ODg4PDw8PDw8PDw8P/90ABAAB/9oACAEBAAA/APsyv//Z"
)


# The second JPEG has a different JFIF pixel density so order can be checked.
_second = bytearray(base64.b64decode(PICTURE))
_second[15] += 1
PAIR = [PICTURE, base64.b64encode(_second).decode("ascii")]
FIX_GAME = ("edit_file", {"path": "game.html", "old_text": "Puan 0", "new_text": "Puan 1"})
NEW_GAME = ("create_file", {"path": "game.html", "content": "<p>Puan 0</p>"})


class Model(_API):
    # Reuse the offline EVREN compatibility probe's /models and stream framing.
    def do_POST(self):
        api = self.server
        try:
            api.calls.append((self.command, self.path))
            assert self.path == "/v1/chat/completions"
            assert self.headers.get_all("Authorization") == ["Bearer " + SECRET]
            assert not self.headers.get("Cookie")
            req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert req["model"] == MODEL and req["stream"] is True
            assert SECRET not in str(req) and "PRIVATE_FIXTURE" not in str(req)
            assert "yorunge-wait-" not in str(req)
            answer = api.reply(req)
            if callable(answer):
                # Stream the fixture directly, including timed gaps. A timeout
                # should close this connection before the sender is finished.
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                try:
                    answer(self)
                except (BrokenPipeError, ConnectionResetError):
                    pass
                return
        except Exception as exc:
            api.errors.append(exc)
            answer = "Fixture failed."
        delta = {"role": "assistant"}
        if isinstance(answer, str):
            delta["content"] = answer
        else:
            delta["tool_calls"] = [
                dict(index=i, id=identity, type="function",
                     function=dict(name=name, arguments=json.dumps(arguments)))
                for i, (identity, name, arguments) in enumerate(answer)]
        finish = "tool_calls" if "tool_calls" in delta else "stop"
        self._reply("text/event-stream", [self._event(delta), self._event({}, finish), b"data: [DONE]\n\n"])


def invoke(api, reply, approvals=(), *, fail=False, stream_finished=None, preview=None, delay=0,
           budget=25, **overrides):
    """Play the GUI side. Check each preview against the *unmodified* project."""
    api.reply = reply
    project = api.root / "project"
    job = dict(provider="unsloth", model=MODEL, server=f"http://127.0.0.1:{api.server_port}/v1",
               root=str(project), agent=True, messages=[dict(role="user", content="Yerel test")])
    job.update(overrides)
    command = ["/usr/bin/python3", "-I", "-B", api.root / "Contents/Resources/evren_agent.py", "--interactive"]
    env = dict(HOME=str(api.root / "home"), TMPDIR=str(api.root / "tmp"),
               PATH="/usr/bin:/bin:/usr/sbin:/sbin", LANG="en_US.UTF-8", NO_PROXY="127.0.0.1,localhost")
    events, seen = [], set()
    with subprocess.Popen(command, env=env, cwd=project, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, bufsize=0) as child:
        try:
            child.stdin.write(encode(job) + b"\n")
            deadline = monotonic() + budget + (len(approvals) + 1) * delay
            while True:
                remaining = deadline - monotonic()
                assert remaining > 0 and select([child.stdout], [], [], remaining)[0], ("worker stalled", events)
                line = child.stdout.readline()
                if not line:
                    break
                event = json.loads(line)
                events.append(event)
                if event["type"] == "preview_test":
                    assert preview and Path(event["root"]).resolve() == project
                    sleep(delay)
                    decision = preview(event)
                    if decision is not None:
                        child.stdin.write(encode(decision) + b"\n")
                    continue
                if event["type"] != "approval":
                    continue
                assert stream_finished is None or stream_finished.is_set(), "Approval before complete tool stream"
                assert event["id"] and event["id"] not in seen and len(seen) < len(approvals), event
                assert Path(event["root"]).resolve() == project
                sleep(delay)
                action, allow = approvals[len(seen)]
                seen.add(event["id"])
                assert action[0] == event["name"]
                note, marker = project / "not.txt", project / "komut.txt"
                assert not marker.exists()
                if action == NEW_GAME:
                    assert event["path"] == "game.html" and "Puan 0" in event["preview"]
                    assert not (project / "game.html").exists()
                elif action == FIX_GAME:
                    assert event["path"] == "game.html" and "Puan 1" in event["preview"]
                    assert (project / "game.html").read_text() == "<p>Puan 0</p>"
                elif action in (CREATE, EDIT):
                    assert event["path"] == note.name and "İzmir" in event["preview"]
                    if action == CREATE:
                        assert not note.exists()
                    else:
                        assert note.read_text() == "İzmir\n" and "Muğla" in event["preview"]
                else:
                    assert action == RUN and event["preview"] == COMMAND
                    assert note.read_text() == "Muğla\n"
                if allow == "cancel":
                    child.terminate()  # GUI cancellation sends SIGTERM while approval is pending.
                    continue
                identity = allow if isinstance(allow, str) else event["id"]
                answer = dict(type="decision", id=identity, allow=allow is not False)
                child.stdin.write(encode(answer) + b"\n")
            status = child.wait(timeout=3)
            stderr = child.stderr.read()
            if api.errors:
                raise api.errors[0]
            for value in (SECRET, "PRIVATE_FIXTURE", "HIDDEN_STREAM_MARKER", *PAIR, "data:image/"):
                assert value not in str(events) and value.encode() not in stderr
            assert not api.failed
            assert bool(status) == fail and events and len(seen) == len(approvals), (events, stderr)
            assert events[-1]["type"] == "result" and bool(events[-1].get("is_error")) == fail, events
            assert fail or events[-1].get("result") == "Bitti", events
            assert [e["name"] for e in events if e["type"] == "executing"] == [
                action[0] for action, allow in approvals if allow is True]
            return events
        finally:
            if child.poll() is None:
                child.kill()


def permissions(api):
    def no_project(req):
        assert names(req) == {"task"}, names(req)
        return "Bitti"

    # Profile mismatches fail before any upstream request, including /models.
    before = len(api.calls)
    for options in (dict(model="other-model"), dict(server="http://127.0.0.1:1/v1"), dict(agent=False)):
        invoke(api, no_project, fail=True, **options)
    assert len(api.calls) == before
    invoke(api, no_project, root=None)
    invoke(api, no_project, root=None, workspaceTools=True)
    assert not any((api.root / "project").iterdir())
    print("OK EVREN pinned profile, agent permission and no-project tool restrictions")


def vision_and_usage(api):
    def usage_response(prompt, completion, *, total=None):
        def stream(handler):
            usage = dict(prompt_tokens=prompt, completion_tokens=completion, context_length=65536,
                         total_tokens=prompt + completion if total is None else total,
                         extra="HIDDEN_STREAM_MARKER")
            event = dict(object="chat.completion.chunk", id="usage", model=MODEL,
                         created=123456, choices=[], usage=usage)
            handler.wfile.write(handler._event({"role":"assistant", "content":"Bitti"}))
            handler.wfile.write(handler._event({}, "stop"))
            handler.wfile.write(b"data: " + encode(event) + b"\n\ndata: [DONE]\n\n")
        return stream

    def counts(events):
        return [event for event in events if event["type"] == "context_usage"]

    def check_images(req):
        assert req["stream_options"]["include_usage"] is True
        assert "işlem izni değildir" in req["messages"][0]["content"]
        content, = [m["content"] for m in req["messages"] if m["role"] == "user"]
        assert content[0]["type"] == "text" and content[0]["text"].endswith("Yerel test")
        assert len(content) == 5
        for i, value in enumerate(PAIR):
            assert content[1 + i * 2] == dict(type="text", text=f"\nGörsel {i + 1}/2\n")
            assert content[2 + i * 2] == dict(type="image_url", image_url=dict(url="data:image/jpeg;base64," + value))
            assert str(req).count(value) == 1

    observed = []
    def reply(req):
        if "task" not in names(req):
            assert PICTURE not in str(req) and "image_url" not in str(req)
            assert req.get("reasoning_effort") == "low"
            observed.append("helper")
            return usage_response(9, 7)
        check_images(req)
        observed.append("main")
        if req["messages"][-1]["role"] == "user":
            return [("inspect", "task", dict(description="Read", prompt="Inspect", agent="explore"))]
        return usage_response(321, 27)

    events = invoke(api, reply, images=PAIR, thinking="max")
    assert observed == ["main", "helper", "main"]
    assert counts(events) == [dict(type="context_usage", prompt_tokens=321,
                                   completion_tokens=27, context_length=65536)]

    # An approval parked across EVREN processes retains the original text.
    # Each model call receives exactly two pictures, never nested duplicates.
    def park(req):
        check_images(req)
        if req["messages"][-1]["role"] == "user":
            return [("pending", PREFIX + CREATE[0], CREATE[1])]
        return "Bitti"

    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    try:
        script.write_text(original.replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.10"))
        events = invoke(api, park, [(CREATE, False)], images=PAIR, delay=0.35)
        assert not counts(events) and not (api.root / "project/not.txt").exists()
    finally:
        script.write_text(original)

    for mode, effort, maximum, levels in [
            ("quick", None, 8192, None), ("balanced", "low", 8192, None),
            ("max", "high", 16384, None), ("ultra", "xhigh", 24576, None),
            ("ultra", "max", 24576, ["max", "low", "high"]),
            ("ultra", "high", 24576, ["low", "high"]),
            ("balanced", None, 8192, [])]:
        def configured(req):
            assert "image_url" not in str(req) and PICTURE not in str(req)
            assert req["enable_thinking"] is (mode != "quick")
            assert req["chat_template_kwargs"]["enable_thinking"] is (mode != "quick")
            assert req.get("reasoning_effort") == effort and req["max_tokens"] == maximum
            return usage_response(100, 6, total=50)
        options = {} if levels is None else dict(effortLevels=levels)
        assert not counts(invoke(api, configured, thinking=mode, **options))

    before = len(api.calls)
    for bad in [dict(images=[PICTURE]*4), dict(images=[PICTURE[:-8]]),
                dict(images=["https://example.invalid/picture"]), dict(images=["aGVsbG8="]),
                dict(images=["A" * (2097152 + 4)]), dict(thinking="bogus"),
                dict(thinking="ultra", effortLevels=["unrecognized"])]:
        invoke(api, reply, fail=True, **bad)
    assert len(api.calls) == before
    attempts = []
    def unavailable(req):
        check_images(req)
        attempts.append(1)
        return lambda handler: None  # Empty response on a vision request.
    events = invoke(api, unavailable, images=PAIR, fail=True)
    assert len(attempts) == 1 and "görsel" in events[-1]["error"]
    print("OK EVREN image isolation, parked vision, context reporting, invalid input and thinking levels")


def compaction(api):
    """Real CLI history, a synthetic loopback model and a parked MCP denial."""
    limit = 26000
    turns = []

    def reply(req):
        turns.append(estimate(req))
        assert turns[-1] + req["max_tokens"] <= limit, turns
        assert "autoCompact" not in req and "contextLimit" not in req
        assert str(req).count(PICTURE) == 1
        results = {m["tool_call_id"]: m["content"] for m in req["messages"] if m["role"] == "tool"}
        if len(turns) == 1:
            return [("old", "read_file", {"path": path})]
        if len(turns) == 2:
            assert "BULKY_OLD_RELAY" in results["old"]
            return [("new", "list_dir", {"path": "."})]
        assert "BULKY_OLD_RELAY" not in str(req) and "Güvenilmeyen" in results["old"], turns
        assert len(results) == len(turns) - 1
        if len(turns) == 3:
            assert folder.name in results["new"]
            return [("pending", PREFIX + CREATE[0], CREATE[1])]
        assert len(turns) == 4 and "pending" in results
        assert not names(req) & {PREFIX + name for name in ACTIONS}
        return "Bitti"

    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    with TemporaryDirectory(dir=api.root / "project") as tmp:
        folder = Path(tmp)
        path = folder.name + "/bulk.txt"
        (folder / "bulk.txt").write_text(("BULKY_OLD_RELAY " + "z" * 130 + "\n") * 85)
        try:
            script.write_text(original.replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.10"))
            events = invoke(api, reply, [(CREATE, False)], delay=0.40, images=[PICTURE],
                            autoCompact=True, contextLimit=limit, thinking="ultra")
        finally:
            script.write_text(original)
    assert len(turns) == 4 and not (api.root / "project/not.txt").exists()
    event, = [e for e in events if e["type"] == "context_compacted"]
    assert set(event) == {"type", "before", "after", "groups"} and event["groups"] == 1
    assert event["before"] > event["after"] == turns[2]
    assert [e["status"] for e in events if e["type"] == "tool_end"] == ["done", "done", "denied"]

    def unexpected(_):
        raise AssertionError("Oversized request reached model")
    events = invoke(api, unexpected, autoCompact=True, contextLimit=512,
                    messages=[dict(role="user", content="HIDDEN_STREAM_MARKER" * 100)], fail=True)
    assert "bağlam" in events[-1]["error"]
    print("OK EVREN compacted CLI history, preserved pictures and parked denial, oversized prompt stopped")


def readonly(api):
    # A helper must not be able to reach even the approval channel by inventing
    # a tool name absent from its schema. Use only a synthetic text file.
    def reply(req):
        nonlocal attempted
        if "task" in names(req):
            return [("inspect", "task", dict(description="Read", prompt="Inspect", agent="explore"))]
        assert PREFIX + CREATE[0] not in names(req)
        attempted = True
        return [("unexpected", PREFIX + CREATE[0], CREATE[1])]

    for options in ({}, dict(specialists=dict(mode="manual", roles=["developer"]))):
        attempted = False
        events = invoke(api, reply, fail=True, **options)
        assert attempted and not any((api.root / "project").iterdir())
        assert not any(e["type"] == "tool_start" for e in events)
        if options:
            assert [e["specialist"] for e in events if e["type"] == "agent_start"] == ["developer"]
    print("OK EVREN rejected forged helper and specialist mutations before approval")


def workspace(api, *, wait=0):
    """Real EVREN native todos and MCP roundtrip. GUI answers use fixtures."""
    preview = PREFIX + "test_preview"
    tools = {preview, "todo_write"}
    test = dict(path="foo.html", steps=[
        dict(action="click", text="Başlat"), dict(action="wait", seconds=1),
        dict(action="expect", text="Puan")])
    todos = [dict(content="Oyunu incele", status="in_progress"),
             dict(content="Başlatmayı doğrula", status="pending")]
    def reply(req):
        assert tools <= names(req), names(req)
        results = [m for m in req["messages"] if m["role"] == "tool"]
        if not results:
            return [("start", "todo_write", dict(todos=todos))]
        if len(results) == 1:
            return [("inspect", "todo_write", dict(todos=[dict(todos[0], status="completed"),
                                                           dict(todos[1], status="in_progress")]))]
        if len(results) == 2:
            return [("preview", preview, test)]
        if len(results) == 3:
            assert "3/3" in results[-1]["content"], results
            return [("finish", "todo_write", dict(todos=[dict(t, status="completed") for t in todos]))]
        return "Bitti"

    def success(event):
        assert event["test"] == test
        return dict(type="preview_result", id=event["id"], status="done", count=3, detail="PRIVATE_FIXTURE")

    events = invoke(api, reply, workspaceTools=True, preview=success, delay=wait,
                    autoCompact=True, contextLimit=65536)
    plans = [ev for ev in events if ev["type"] == "plan"]
    assert [plan["current"] for plan in plans] == [0, 1, 2], events
    assert plans[1]["statuses"] == ["completed", "in_progress"]
    assert plans[-1]["steps"] == [t["content"] for t in todos]
    assert [e["status"] for e in events if e["type"] == "tool_end"] == ["done"]
    assert not any(e["type"] in ("approval", "executing") for e in events)

    def attempt(req):
        if req["messages"][-1]["role"] == "user":
            return [("preview", preview, test)]
        feedback = req["messages"][-1]["content"]
        if "başarısız" in feedback:
            assert "1/3" in feedback and preview in names(req)
        else:
            assert not (names(req) & (tools | {PREFIX + name for name in ACTIONS}))
        return "Bitti"

    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    try:
        script.write_text(original.replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.15"))
        delayed = invoke(api, reply, workspaceTools=True, preview=success, delay=0.45)
        assert [e["status"] for e in delayed if e["type"] == "tool_end"] == ["done"], delayed
        for state in ("failed", "denied", "mismatched", "partial"):
            def answer(event):
                value = success(event)
                if state == "mismatched":
                    value["id"] = "other"
                elif state == "partial":
                    value["count"] = 1
                else:
                    value.update(status=state, count=1)
                return value
            events = invoke(api, attempt, workspaceTools=True, preview=answer)
            expected = "failed" if state == "failed" else "denied"
            assert [e["status"] for e in events if e["type"] == "tool_end"] == [expected], events
    finally:
        script.write_text(original)

    def invalid(req):
        if req["messages"][-1]["role"] == "user":
            return [("preview", preview, dict(test, path="../outside.html"))]
        assert "HTML testi geçersiz" in req["messages"][-1]["content"]
        return "Bitti"
    invoke(api, invalid, workspaceTools=True)

    def helper(req):
        if "task" in names(req):
            if req["messages"][-1]["role"] == "user":
                return [("helper", "task", dict(description="Read", prompt="Inspect", agent="explore"))]
        else:
            assert tools.isdisjoint(names(req))
        return "Bitti"
    invoke(api, helper, workspaceTools=True)
    print("OK native live plans, preview MCP isolation, pass, failure, denial, stale result and delayed approval")


def play(api):
    preview = PREFIX + "test_preview"
    steps = [dict(action="observe"), dict(action="tap", x=1000, y=0), dict(action="key", text="ArrowLeft")]
    play_test = dict(path="game.html", steps=steps, visual=True)
    assert valid_preview(play_test)
    for bad in (dict(play_test, visual=1), dict(play_test, visual=False), dict(play_test, visual="true")):
        assert not valid_preview(bad)
    for bad in (dict(action="key", text="Escape"), dict(action="key", text="A"), dict(action="key", text=" "),
                dict(action="tap", x=-1, y=900), dict(action="tap", x=800, y=1001),
                dict(action="tap", x=True, y=0), dict(action="tap", x=5.5, y=900),
                dict(action="observe", text="secret"), dict(action="script", text="bad")):
        assert not valid_preview(dict(play_test, steps=[bad]))
    page = api.root / "project/game.html"
    page.write_text("<p>Puan 0</p>")
    states = []
    annotation = "Örnek inceleme verisi"

    def answer(event):
        assert event["test"] == play_test
        fixed = "Puan 1" in page.read_text()
        return dict(type="preview_result", id=event["id"], status="done", count=3, frames=PAIR,
                    verdict="verified" if fixed else "repair", feedback=annotation)

    def game(req):
        if "task" not in names(req):
            assert "data:image" not in str(req) and annotation not in str(req)
            return "ok"
        messages = req["messages"]
        spec, = [t["function"]["parameters"] for t in req["tools"] if t["function"]["name"] == preview]
        assert spec["properties"]["visual"]["type"] == "boolean"
        assert "key" in spec["properties"]["steps"]["items"]["properties"]["action"]["enum"]
        content, = [m["content"] for m in messages if m["role"] == "user"]
        results = [m["content"] for m in messages if m["role"] == "tool"]
        assert annotation not in str(results) and "data:image" not in str(results)
        i = len(states)
        states.append(len(results))
        if i == 0:
            assert not results
            return "UNVERIFIED_DRAFT"
        if i == 1:
            assert "Son kontrol eksik" in messages[0]["content"] and not results
            return [("initial_test", preview, play_test)]
        if i in (2, 4):
            assert isinstance(content, list) and annotation in str(content)
            assert [p["image_url"]["url"] for p in content if p["type"] == "image_url"] == [
                "data:image/jpeg;base64," + value for value in PAIR]
            assert "Test öncesi" in content[2]["text"] and "Test sonrası" in content[4]["text"]
            if i == 2:
                assert "doğrulanmadı" in results[-1] and "repair" in str(content)
                return [("repair", PREFIX + FIX_GAME[0], FIX_GAME[1])]
            assert "doğruladı" in results[-1] and "verified" in str(content)
            return [("helper", "task", dict(description="Read", prompt="Inspect", agent="explore"))]
        assert "data:image" not in str(req) and annotation not in str(req)
        if i == 3:
            return [("final_test", preview, play_test)]
        return "Bitti"

    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    try:
        script.write_text(original.replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.10"))
        events = invoke(api, game, [(FIX_GAME, True)], workspaceTools=True, visualPreview=True,
                        verifyPreview=True, preview=answer, delay=.3, autoCompact=True, contextLimit=65536)
    finally:
        script.write_text(original)
    assert states == [0, 0, 1, 2, 3, 4], states
    assert "UNVERIFIED_DRAFT" not in str(events) and annotation not in str(events)
    assert page.read_text() == "<p>Puan 1</p>"
    assert [e["status"] for e in events if e["type"] == "tool_end"] == ["done"] * 3
    page.unlink()

    # The model cannot add visual privileges by inventing tool parameters.
    def unauthorized(req):
        if req["messages"][-1]["role"] == "user":
            return [("invalid", preview, play_test)]
        assert "data:image" not in str(req)
        return "Bitti"
    blocked = invoke(api, unauthorized, workspaceTools=True, verifyPreview=True)
    assert not any(e["type"] == "preview_test" for e in blocked)

    def limited(req):
        count = sum(m["role"] == "tool" for m in req["messages"])
        # A user attachment must survive frame replacement. The fourth call
        # cannot open the panel or get a stale copy of the third result.
        parts, = [m["content"] for m in req["messages"] if m["role"] == "user"]
        images = [p["image_url"]["url"] for p in parts if p["type"] == "image_url"]
        prefix = "data:image/jpeg;base64,"
        if 0 < count <= 3:
            assert images == [prefix + PICTURE, prefix + PAIR[1]]
            assert "Son panel görüntüsü" in str(parts)
            assert "doğrulanmadı" in req["messages"][-1]["content"]
            assert '"verdict":"uncertain"' in str(parts)
        else:
            assert images == [prefix + PICTURE]
        return [(f"probe{count}", preview, play_test)] if count < 4 else "Bitti"
    def incomplete(event):
        return dict(type="preview_result", id=event["id"], status="failed", count=2,
                    frames=[PAIR[1]], verdict="verified")
    capped = invoke(api, limited, workspaceTools=True, visualPreview=True, verifyPreview=True,
                    images=[PICTURE], preview=incomplete)
    assert sum(e["type"] == "preview_test" for e in capped) == 3
    assert [e["status"] for e in capped if e["type"] == "tool_end"] == ["failed"] * 3

    def stopped(req):
        assert "data:image" not in str(req)
        if req["messages"][-1]["role"] == "user":
            return [("test", preview, play_test)]
        assert preview not in names(req) and "Son kontrol eksik" not in str(req)
        return "Bitti"
    for problem in ("denied", "stale", "jpeg", "extra"):
        def invalid(event):
            return dict(type="preview_result", id="other" if problem == "stale" else event["id"],
                        status="denied" if problem == "denied" else "done", count=3, verdict="verified",
                        frames=["AAAA"] if problem == "jpeg" else PAIR + ([PICTURE] if problem == "extra" else []))
        rejected = invoke(api, stopped, workspaceTools=True, visualPreview=True, verifyPreview=True, preview=invalid)
        assert [e["status"] for e in rejected if e["type"] == "tool_end"] == ["denied"]

    calls = []
    def unsupported(req):
        calls.append(1)
        return "Bitti"
    invoke(api, unsupported, workspaceTools=True, visualPreview=True, verifyPreview=True)
    assert len(calls) == 2
    print("OK EVREN visual play, one nudge, parked verification, approved fix, retest, 3-run cap, "
          "malformed evidence, denial and main-only images")


def task_schema(req):
    task, = [t["function"] for t in req["tools"] if t["function"]["name"] == "task"]
    props = task["parameters"]["properties"]
    assert props["agent"]["enum"] == ["explore"] and "model" not in props
    assert "role" not in task["parameters"]["required"]
    return props


def parallel(api):
    project = api.root / "project"
    source = project / "safe.txt"
    source.write_text("SNAPSHOT_FIXTURE")
    (project / "hidden.txt").write_text("Authorization: Bearer PRIVATE_FIXTURE")
    (project / ".env").write_text("PRIVATE_FIXTURE")
    (project / "link.txt").symlink_to(source)
    gate = Barrier(2, timeout=6)
    labels = ["alfa-test", "beta-test"]
    roles = {"alfa-test": "performance", "beta-test": "qa"}
    second_done = Event()

    def reply(req):
        messages = req["messages"]
        tools = names(req)
        results = {m["tool_call_id"]: m["content"] for m in messages if m["role"] == "tool"}
        if PREFIX + CREATE[0] in tools:
            if not results:
                props = task_schema(req)
                if manual:
                    assert set(props["role"]["enum"]) == set(roles.values())
                else:
                    assert "role" not in props
                # Neither a request for a general agent nor a model override may
                # broaden the helper's toolset or change the pinned endpoint.
                source.write_text("PRIVATE_FIXTURE")
                calls = []
                for label in labels:
                    args = dict(agent="general", model="other-model",
                                prompt="Inspect the snapshot " + label, description="Inspect " + label)
                    if manual:
                        # Same visible label, opposite order from the user's selection.
                        args.update(role=roles[label], description="Kopyayı incele")
                    calls.append((label, "task", args))
                return calls
            assert ("task" in tools) is not manual
            tasks = [json.loads(call["function"]["arguments"])
                     for message in messages for call in (message.get("tool_calls") or [])
                     if call["function"]["name"] == "task"]
            assert len(tasks) == 2 and all(t["agent"] == "explore" and set(t) == {
                "agent", "description", "prompt"} for t in tasks), tasks
            for label in labels:
                assert "REPORT_" + label in results[label], results
            return "Bitti"
        assert not tools - {"read_file", "list_dir", "glob", "grep"}, tools
        assert PICTURE not in str(req) and "image_url" not in str(req)
        if not results:
            prompt = messages[-1]["content"]
            label, = [label for label in labels if label in prompt]
            if manual:
                if label == labels[0]:
                    title, expertise = "Performans (performance)", "bellek"
                else:
                    title, expertise = "Test (qa)", "test adımları"
                assert prompt.startswith("Yörünge uzmanı: " + title + "\n"), prompt
                assert expertise in prompt and prompt.endswith("Inspect the snapshot " + label)
            else:
                assert prompt == "Inspect the snapshot " + label
            # A serialized implementation cannot answer either request in time.
            gate.wait()
            if label == labels[0]:
                if manual:
                    assert second_done.wait(6)
                return [(label, "read_file", {"path": "safe.txt"})]
            return [(label, "list_dir", {"path": "."})]
        label, text = next(iter(results.items()))
        if label == labels[0]:
            assert "SNAPSHOT_FIXTURE" in text, text
        else:
            assert "safe.txt" in text and not any(s in text for s in (".env", "link.txt", "hidden.txt")), text
            if manual:
                second_done.set()
        return "REPORT_" + label

    for manual in (False, True):
        options = dict(specialists=dict(mode="manual", roles=["qa", "performance"]),
                       images=[PICTURE], workspaceTools=True) if manual else {}
        events = invoke(api, reply, **options)
        assert source.read_text() == "PRIVATE_FIXTURE"
        source.write_text("SNAPSHOT_FIXTURE")
        starts = [e for e in events if e["type"] == "agent_start"]
        ends = [e for e in events if e["type"] == "agent_end"]
        assert len(starts) == len(ends) == len({e["id"] for e in starts}) == 2, events
        assert not any(e.get("issue") for e in events if e["type"] == "cli_status"), events
        for label, tool in zip(labels, ("read_file", "list_files")):
            title = "Kopyayı incele" if manual else "Inspect " + label
            role = roles[label] if manual else None
            start, = [e for e in starts if e["task"] == title and e.get("specialist") == role]
            end, = [e for e in ends if e["id"] == start["id"]]
            assert end["ok"] and end["summary"].startswith("REPORT_" + label), events
            assert [e["name"] for e in events if e["type"] == "agent_tool" and e["id"] == start["id"]] == [tool]
    print("OK EVREN legacy and manual parallel explore, pinned model, isolated snapshot and per-role reports")


def specialist_routing(api):
    all_roles = {"architect", "developer", "design", "game", "qa", "performance"}
    auto = dict(mode="auto", roles=["game", "qa"])
    task = dict(description="Görevi incele", prompt="İncele", agent="explore")

    before = len(api.calls)
    for invalid in (dict(mode="manual", roles=["qa", "qa"]), dict(mode="solo", roles=["game"])):
        events = invoke(api, lambda req: "Bitti", specialists=invalid, fail=True)
        assert "Uzman seçimi" in events[-1]["error"] and len(api.calls) == before

    def choose(req):
        if "task" not in names(req):
            assert not names(req)  # No project, no tools or nested delegation.
            prompt = req["messages"][-1]["content"]
            if prompt.startswith("Yörünge uzmanı: Oyun (game)\n"):
                return "GAME_REPORT"
            assert prompt.startswith("Yörünge uzmanı: Mimar (architect)\n"), prompt
            return "ARCHITECT_REPORT"
        reports = {m["tool_call_id"]: m["content"] for m in req["messages"] if m["role"] == "tool"}
        if not reports:
            assert set(task_schema(req)["role"]["enum"]) == all_roles
            assert "Yerel öneri: game, qa" in req["messages"][0]["content"]
            # A legacy call can take the suggestion. The next call can override it.
            return [("old", "task", task)]
        assert "GAME_REPORT" in reports["old"]
        if "new" not in reports:
            assert set(task_schema(req)["role"]["enum"]) == all_roles - {"game"}
            return [("new", "task", dict(task, role="architect"))]
        assert "ARCHITECT_REPORT" in reports["new"]
        return "Bitti"

    events = invoke(api, choose, root=None, specialists=auto)
    assert [e["specialist"] for e in events if e["type"] == "agent_start"] == ["game", "architect"], events

    def finish(req):
        assert "task" in names(req)
        return "Bitti"

    for config in (auto, dict(mode="manual", roles=["qa"])):
        events = invoke(api, finish, specialists=config)
        assert not any(e["type"].startswith("agent_") for e in events)
        warnings = [e["detail"] for e in events if e["type"] == "cli_status" and e["issue"]]
        if config["mode"] == "manual":
            assert len(warnings) == 1 and "Test" in warnings[0], events
        else:
            assert not warnings, events

    def alone(req):
        assert "task" not in names(req) and PREFIX + CREATE[0] in names(req)
        if forged:
            # Fail the entire batch, including the otherwise valid proposal.
            return [("write", PREFIX + CREATE[0], CREATE[1]), ("forged", "task", dict(task, role="qa"))]
        return "Bitti"

    for forged in (False, True):
        events = invoke(api, alone, specialists=dict(mode="solo", roles=[]), fail=forged)
        assert not any(e["type"].startswith("agent_") or e["type"] == "tool_start" for e in events)
        if forged:
            assert "sunulmayan" in events[-1]["error"], events
    assert not (api.root / "project/not.txt").exists()
    print("OK EVREN optional suggestions, explicit choice, skipped manual warning and solo batch rejection")


def specialist_reports(api):
    # Qwen may stream an XML-shaped tool call as ordinary answer text. Retry
    # only that model generation, without dispatching or executing another task.
    def malformed(handler):
        for fragment in ("<tool_", "call>\n<function=list_dir>\n", "</function>\n</tool_call>"):
            handler.wfile.write(handler._event({"content": fragment}))
        handler.wfile.write(handler._event({}, "stop") + b"data: [DONE]\n\n")

    def reply(req):
        reports = [m for m in req["messages"] if m["role"] == "tool"]
        if reports:
            stages.append("synthesis")
            report, = reports
            assert report["tool_call_id"] == "check"
            expected = "QA_REPORT" if recovers else "Uzman raporu alınamadı."
            assert report["content"].startswith(expected), report
            assert "<tool_" not in str(reports) and "<function=" not in str(reports)
            return "Bitti"
        if "task" in names(req):
            stages.append("dispatch")
            return [("check", "task", dict(role="qa", agent="explore", description="Test planı",
                                           prompt="Test adımlarını öner."))]
        assert any("Test (qa)" in m["content"] for m in req["messages"] if m["role"] == "user")
        stages.append("specialist")
        if stages.count("specialist") == 1:
            assert ("list_dir" in names(req)) == bool(root)
            return malformed
        assert not names(req) and "tool_choice" not in req
        return "QA_REPORT" if recovers else malformed

    for root, recovers in [(None, True), (None, False), (str(api.root / "project"), True)]:
        stages = []
        events = invoke(api, reply, root=root, specialists=dict(mode="manual", roles=["qa"]))
        assert stages == ["dispatch", "specialist", "specialist", "synthesis"], stages
        assert "<tool_" not in str(events) and "<function=" not in str(events), events
        assert not any(e["type"] in ("agent_tool", "tool_start", "executing") for e in events), events
        start, = [e for e in events if e["type"] == "agent_start"]
        end, = [e for e in events if e["type"] == "agent_end"]
        assert start["specialist"] == "qa" and start["id"] == end["id"] and end["ok"] is recovers, events
        warnings = [e["detail"] for e in events if e["type"] == "cli_status" and e["issue"]]
        if recovers:
            assert end["summary"].startswith("QA_REPORT") and not warnings, events
        else:
            assert len(warnings) == 1 and "Test" in warnings[0], events
    print("OK EVREN malformed specialist text suppressed, one tool-free retry, missing-report warning")


def peer_reviews(api):
    """Two original explore tasks, reciprocal reviews, then only Qwen may propose an edit."""
    page = api.root / "project/game.html"
    roles = ("game", "qa")
    originals = {"game": "OYUN_RAPORU: Puan 0 olarak başlıyor.",
                 "qa": "TEST_RAPORU: İlk açılışta Puan 1 görünmeli."}
    findings = {"game": "UYGUN: İlk puanın 1 olması istenmiş.",
                "qa": "BULGU: game.html ilk puanı 0 gösteriyor. 1 olmalı."}
    assignments = [(role, "task", dict(role=role, agent="explore", description="Başlangıç puanı",
                                      prompt="game.html başlangıç puanını incele."))
                   for role in roles]

    def reply(req):
        messages, tools = req["messages"], names(req)
        results = {m["tool_call_id"]: m["content"] for m in messages if m["role"] == "tool"}
        request, = [m["content"] for m in messages if m["role"] == "user"]
        if isinstance(request, str) and request.startswith("Yörünge uzmanı:"):
            assert not tools - {"read_file", "list_dir", "glob", "grep"}
            assert PICTURE not in str(req) and "image_url" not in str(req)
            role, = [r for r in roles if "(" + r + ")" in request.splitlines()[0]]
            other, = [r for r in roles if r != role]
            review = "Karşılıklı inceleme" in request
            if not review:
                if case == "missing" and role == "qa":
                    return "<tool_call>invalid</tool_call>"
                # Only a bounded excerpt crosses into the other expert's prompt.
                return originals[role] + (" kanıt" * 340 + " RAPOR_SONU" if role == "game" else "")
            assert case not in ("off", "missing")
            assert originals[other] in request and originals[other] not in messages[0]["content"]
            assert originals[role] not in request and "game.html başlangıç puanını incele." not in request
            assert "RAPOR_SONU" not in request
            if case == "forged" and role == "qa":
                return [("unauthorized", PREFIX + FIX_GAME[0], FIX_GAME[1])]
            if case == "partial" and role == "qa":
                return "Bu metin bir değerlendirme sonucu içermiyor."
            if not results:
                if case == "accept":
                    gate.wait()  # Both review tasks have actually reached the fixture concurrently.
                return [("inspect", "read_file", {"path": page.name})]
            assert "Puan 0" in results["inspect"]
            return findings[role]

        assert "peerReview" not in req and str(req).count(PICTURE) == 1
        if case == "own":
            if not results:
                return [("initial", PREFIX + NEW_GAME[0], NEW_GAME[1])]
            assert results.pop("initial")
        if not results:
            assert "task" in tools
            return assignments[:1] if case == "deny" else assignments
        if case == "deny" and len(results) == 1:
            assert originals["game"] in results["game"]
            return assignments[1:]  # A pair can also be formed across turns.
        assert "<tool_call>" not in str(req)
        if case in ("off", "missing"):
            assert len(results) == 2
            return "Bitti"
        assert case != "forged" and "task" not in tools
        assert all(originals[r] in results[r] for r in roles)
        assert "RAPOR_SONU" not in messages[0]["content"]
        tasks = [json.loads(c["function"]["arguments"]) for m in messages
                 for c in m.get("tool_calls") or [] if c["function"]["name"] == "task"]
        assert len(tasks) == 4 and all(t["agent"] == "explore" for t in tasks)
        assert not any(report in str(tasks) for report in originals.values())
        assert findings["game"] in str(results)
        if case == "partial":
            assert findings["qa"] not in str(results)
            return "Bitti"
        assert findings["qa"] in str(results)
        if "fix" not in results:
            assert PREFIX + FIX_GAME[0] in tools and len(results) == 4
            assert "Karşılıklı inceleme" in messages[0]["content"]
            assert findings["qa"] not in messages[0]["content"]
            batch = [("fix", PREFIX + FIX_GAME[0], FIX_GAME[1])]
            if case == "mixed":
                batch.append(("same_turn", "read_file", {"path": page.name}))
            return batch
        if case == "deny":
            assert not tools & {PREFIX + name for name in ACTIONS}
        elif "check" not in results:
            if case == "mixed":
                assert "same_turn" in results
                # A read launched in the write batch may come from an old
                # snapshot. Finishing must still trigger one fresh-read nudge.
                if not premature:
                    premature.append(True)
                    return "UNVERIFIED_DRAFT"
            return [("check", "read_file", {"path": page.name})]
        else:
            assert "Puan 1" in results["check"]
        return "Bitti"

    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    gate = Barrier(2, timeout=6)
    premature = []
    try:
        # Park one approval across CLI processes. The review phase must not repeat.
        script.write_text(original.replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.10"))
        for case in ("own", "accept", "mixed", "deny", "partial", "missing", "off", "forged"):
            if case == "own":
                page.unlink(missing_ok=True)
            else:
                page.write_text("<p>Puan 0</p>")
            mode = "auto" if case == "accept" else "manual"
            allowed = case in ("accept", "mixed", "own")
            approvals = [(FIX_GAME, allowed)] if allowed or case == "deny" else []
            if case == "own":
                approvals.insert(0, (NEW_GAME, True))
            events = invoke(api, reply, approvals, delay=.4 if case == "accept" else 0,
                            fail=case == "forged", workspaceTools=True, images=[PICTURE],
                            messages=[dict(role="user", content="game.html başlangıç puanını 1 yap.")],
                            specialists=dict(mode=mode, roles=list(roles)), peerReview=case != "off",
                            autoCompact=True, contextLimit=65536)
            starts = [e for e in events if e["type"] == "agent_start"]
            ends = {e["id"]: e for e in events if e["type"] == "agent_end"}
            stages = [e["stage"] for e in events if e["type"] == "peer_review"]
            assert page.read_text() == ("<p>Puan 1</p>" if allowed else "<p>Puan 0</p>")
            assert "<tool_call>" not in str(events)
            if case == "forged":
                assert not stages and not any(e["type"] == "approval" for e in events)
                continue
            assert len(ends) == len(starts) == len({e["id"] for e in starts})
            if case in ("off", "missing"):
                assert len(starts) == 2 and not any(e.get("reviewOf") for e in starts)
                assert stages == ([] if case == "off" else ["skipped"]), stages
                continue
            assert len(starts) == 4
            for role, other in zip(roles, reversed(roles)):
                first, second = [e for e in starts if e["specialist"] == role]
                assert "reviewOf" not in first and second["reviewOf"] == other
                assert ends[first["id"]]["summary"].startswith(originals[role])
                result = ends[second["id"]]
                if case == "partial" and role == "qa":
                    assert not result["ok"]
                else:
                    assert result["ok"] and result["summary"].startswith(findings[role])
            if allowed:
                assert stages == ["assessing", "edited", "readback"], stages
                reads = [i for i, e in enumerate(events) if e["type"] == "tool_end" and e["name"] == "read_file"]
                assert len(reads) == (2 if case == "mixed" else 1)
                assert events[reads[-1]]["status"] == "done"
                assert reads[-1] < next(i for i, e in enumerate(events) if e.get("stage") == "readback")
                if case == "mixed":
                    assert premature and "UNVERIFIED_DRAFT" not in str(events)
            else:
                assert stages == (["assessing", "denied"] if case == "deny" else ["partial"]), stages
    finally:
        script.write_text(original)
        page.unlink(missing_ok=True)
    print("OK EVREN reciprocal explore, isolated reviewers, approved edit and reread, refusal and incomplete pairs")


def streamed_read(api):
    project = api.root / "project"
    (project / "foo.html").write_text("<html>ROOT_EXAMPLE</html>")
    finished = Event()

    def fragments(handler):
        def send(delta):
            handler.wfile.write(handler._event(delta))
            sleep(0.10)

        send({"role": "assistant", "reasoning_content": "HIDDEN_STREAM_MARKER"})
        args = json.dumps(CREATE[1])
        send({"tool_calls": [dict(index=0, id="delayed", type="function",
                                 function=dict(name=PREFIX + CREATE[0], arguments=args[:8]))]})
        send({"tool_calls": [dict(index=0, function=dict(arguments=args[8:]))]})
        # Even syntactically complete JSON must wait for the stream terminator.
        finished.set()
        handler.wfile.write(handler._event({}, "tool_calls") + b"data: [DONE]\n\n")

    def reply(req):
        results = {m["tool_call_id"]: m["content"] for m in req["messages"] if m["role"] == "tool"}
        if not results:
            return [("listing", "list_dir", {"path": "project"}),
                    ("reading", "read_file", {"path": "project/foo.html"})]
        assert "foo.html" in results["listing"] and "ROOT_EXAMPLE" in results["reading"], results
        return "Bitti" if "delayed" in results else fragments

    events = invoke(api, reply, [(CREATE, False)], stream_finished=finished)
    stages = [ev["stage"] for ev in events if ev["type"] == "progress"]
    assert "reasoning" in stages and "tool" in stages, stages
    assert [ev["status"] for ev in events if ev["type"] == "tool_end"] == ["done", "done", "denied"], events
    assert not (project / "not.txt").exists()

    # The synthetic staging name can also be a genuine child directory.
    nested = project / "project"
    nested.mkdir()
    (nested / "foo.html").write_text("<html>NESTED_EXAMPLE</html>")

    def preserve(req):
        if req["messages"][-1]["role"] == "user":
            return [("nested", "read_file", {"path": "project/foo.html"})]
        assert "NESTED_EXAMPLE" in req["messages"][-1]["content"]
        return "Bitti"

    invoke(api, preserve)
    print("OK EVREN root aliases, real project child, private reasoning and delayed tool fragments")


def buffered_arguments(api, *, seconds=0):
    # Real EVREN sees no tool fragments until the entire batch is verified.
    # --long-tool lasts longer than the stock CLI's 90 s stall timeout.
    finished = Event()
    def stream(handler):
        handler.wfile.write(handler._event({"role": "assistant"}))
        args = json.dumps(CREATE[1])
        for index, char in enumerate(args):
            part = dict(index=0, function=dict(arguments=char))
            if index == 0:
                part.update(id="buffered", type="function")
                part["function"]["name"] = PREFIX + CREATE[0]
            handler.wfile.write(handler._event({"tool_calls": [part]}))
            if seconds:
                sleep(seconds / len(args))
        finished.set()
        handler.wfile.write(handler._event({}, "tool_calls") + b"data: [DONE]\n\n")

    def reply(req):
        return stream if req["messages"][-1]["role"] == "user" else "Bitti"

    events = invoke(api, reply, [(CREATE, False)], stream_finished=finished, workspaceTools=True,
                    budget=seconds + 25)
    assert sum(e["type"] == "approval" for e in events) == 1
    assert not (api.root / "project/not.txt").exists()
    print(f"OK EVREN buffered file call ({seconds}s), one decision after completion, no write")


def truncated_tools(api):
    # Even a complete-looking argument is not a complete batch when the
    # upstream reports a truncated response. Never ask or execute in this case.
    for finish, fragment, expected in [
            ("length", json.dumps(CREATE[1]), "çıktı sınırına"),
            ("length", '{"path":', "çıktı sınırına"),
            ("tool_calls", '{"path":', "eksik veya geçersiz"),
            ("content_filter", json.dumps(CREATE[1]), "filtreledi")]:
        def stream(handler):
            call = dict(index=0, id="truncated", type="function",
                        function=dict(name=PREFIX + CREATE[0], arguments=fragment))
            handler.wfile.write(handler._event({"role":"assistant", "tool_calls":[call]}))
            handler.wfile.write(handler._event({}, finish) + b"data: [DONE]\n\n")
        events = invoke(api, lambda req: stream, fail=True, workspaceTools=True)
        assert expected in events[-1]["error"], events
        assert not any(e["type"] in ("approval", "executing", "tool_start") for e in events)
        assert not (api.root / "project/not.txt").exists()
    print("OK EVREN truncated, filtered or invalid tool calls never enter approval")


def stalled_streams(api):
    # Use short deadlines exclusively in this temporary copy. A healthy
    # stream sends changing deltas, while empty SSE frames are not progress.
    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    def check(kind):
        started = Event()
        complete = Event()

        def stream(handler):
            started.set()
            if kind == "silent":
                complete.wait(5)
                return
            if kind == "empty":
                # Complete-looking arguments with no finish_reason or DONE
                # must never cause an approval, even with SSE heartbeats.
                call = dict(index=0, id="incomplete", type="function",
                            function=dict(name=PREFIX + CREATE[0], arguments=json.dumps(CREATE[1])))
                handler.wfile.write(handler._event({"role": "assistant", "tool_calls": [call]}))
            for index in range(70):
                if complete.wait(0.07):
                    return
                delta = {"reasoning_content": "HIDDEN_STREAM_MARKER_" + str(index)} if kind == "reasoning" else {}
                handler.wfile.write(handler._event(delta))

        try:
            events = invoke(api, lambda req: stream, fail=True)
        finally:
            complete.set()
        message = events[-1].get("error", "").lower()
        assert started.is_set() and any(key in message for key in ("saniye", "süre", "zaman aş")), events
        assert not any(e["type"] in ("approval", "executing", "tool_start") for e in events)
        assert not (api.root / "project/not.txt").exists()
        assert not list((api.root / "tmp").glob("yorunge-agent-*"))
        if kind == "reasoning":
            assert any(e.get("stage") == "reasoning" for e in events), events

    try:
        # Exercise each deadline independently. Otherwise a broken idle
        # watchdog can pass simply because the overall cap was reached.
        idle, overall = "MODEL_IDLE_SECONDS = 60", "MODEL_TURN_SECONDS = 300"
        assert original.count(idle) == original.count(overall) == 1
        script.write_text(original.replace(idle, "MODEL_IDLE_SECONDS = 0.8"))
        check("silent")
        check("empty")
        script.write_text(original.replace(overall, "MODEL_TURN_SECONDS = 1.8"))
        check("reasoning")
    finally:
        script.write_text(original)
    print("OK EVREN silent stream, empty keepalives, bounded endless reasoning and no incomplete actions")


def interruptions(api):
    def create(req):
        if req["messages"][-1]["role"] == "user":
            return [("pending", PREFIX + CREATE[0], CREATE[1])]
        assert PREFIX + CREATE[0] not in names(req)
        return "Bitti"

    note = api.root / "project/not.txt"
    invoke(api, create, [(CREATE, "cancel")], fail=True)
    assert not note.exists() and not list((api.root / "tmp").glob("yorunge-agent-*"))

    # Exercise CLI parking without slowing the regular suite. --long-wait
    # keeps the production settings and waits beyond both former timeouts.
    script = api.root / "Contents/Resources/evren_agent.py"
    original = script.read_text()
    assert "MCP_HOLD_SECONDS = 25" in original
    try:
        script.write_text(original.replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.15"))
        delayed = invoke(api, create, [(CREATE, False)], delay=0.50)
        assert [e["status"] for e in delayed if e["type"] == "tool_end"] == ["denied"]
        invoke(api, create, [(CREATE, "cancel")], fail=True, delay=0.50)
    finally:
        script.write_text(original)
    assert not note.exists()
    stale = next(e["id"] for e in delayed if e["type"] == "approval")
    replay = invoke(api, create, [(CREATE, stale)])
    assert [e["status"] for e in replay if e["type"] == "tool_end"] == ["denied"], replay
    assert not note.exists()
    print("OK EVREN SIGTERM, parked rejection, cancellation and stale decision rejection")


def actions(api, delay=0):
    project = api.root / "project"
    note, marker = project / "not.txt", project / "komut.txt"
    proposals = {PREFIX + name for name in ACTIONS}

    def reject(req):
        if req["messages"][-1]["role"] == "user":
            assert proposals <= names(req)
            assert not names(req) & {"bash", "write_file", "edit_file"}
            # A rejection must also stop later calls from this same batch.
            return [(name, PREFIX + name, args) for name, args in (CREATE, RUN)]
        assert not proposals & names(req)
        return "Bitti"

    for decision in (False, "wrong"):
        denied = invoke(api, reject, [(CREATE, decision)])
        assert [e["status"] for e in denied if e["type"] == "tool_end"] == ["denied"], denied
        assert not note.exists() and not marker.exists()

    steps = [CREATE, EDIT, RUN]

    def approve(req):
        results = [m["content"] for m in req["messages"] if m["role"] == "tool"]
        if len(results) < len(steps):
            name, args = steps[len(results)]
            return [(name, PREFIX + name, args)]
        # EVREN reads the refreshed copy after a successful mutation.
        if len(results) == 3:
            assert "YG-35" in results[-1], results
            return [(path, "read_file", {"path": path}) for path in (note.name, marker.name)]
        assert "Muğla" in results[-2] and "YG-35" in results[-1], results
        return "Bitti"

    accepted = invoke(api, approve, [(step, True) for step in steps], delay=delay)
    assert len([e for e in accepted if e["type"] == "approval"]) == 3
    assert "yorunge-wait-" not in str(accepted)
    assert [e["status"] for e in accepted if e["type"] == "tool_end"] == ["done"] * 5, accepted
    assert note.read_text() == "Muğla\n" and marker.read_text() == "YG-35"
    print("OK EVREN MCP rejection and individual create, edit and terminal approvals")


def long_task(api):
    """Two native session handoffs, including a write at each boundary."""
    note = api.root / "project/not.txt"
    seen = []

    def reply(req):
        messages = req["messages"]
        assert sum(m["role"] == "user" for m in messages) == 1
        results = [m for m in messages if m["role"] == "tool"]
        assert [r["tool_call_id"] for r in results] == seen, (len(results), len(seen))
        turn = len(seen) + 1
        if turn == 121:
            assert not names(req) & {PREFIX + name for name in ACTIONS}
            return "Bitti"
        key = "long_" + str(turn)
        seen.append(key)
        if turn == 59 or turn == 118:
            op, args = CREATE if turn == 59 else EDIT
            return [(key, PREFIX + op, args)]
        if turn in (60, 119):
            assert note.read_text() == ("İzmir\n" if turn == 60 else "Muğla\n")
            return [(key, "read_file", {"path": note.name})]
        if turn == 120:
            assert "Muğla" in results[-1]["content"]
            return [(key, PREFIX + RUN[0], RUN[1])]
        return [(key, "todo_write", {"todos":[dict(content="Adım " + str(turn), status="in_progress")]})]

    events = invoke(api, reply, [(CREATE, True), (EDIT, True), (RUN, False)],
                    workspaceTools=True, autoCompact=True, contextLimit=131072, budget=65)
    assert [e["turn"] for e in events if e["type"] == "request"] == list(range(1, 122))
    assert sum(e["type"] == "result" for e in events) == 1
    assert sum(e["type"] == "plan" for e in events) == 115
    assert not (note.parent / "komut.txt").exists() and note.read_text() == "Muğla\n"
    note.unlink()
    print("OK EVREN 121 turns, continuous history and plans, two handoffs, late approvals and denial")


def main():
    executable = Path.home() / ".local/bin/evren"
    if sys.platform != "darwin" or not os.access(executable, os.X_OK):
        return print("SKIP EVREN agent requires macOS and a local EVREN CLI")
    digest = evren_compat.fingerprint(executable)
    version = evren_compat.recognized(Path.home(), digest)
    if not version:
        return print("SKIP unverified EVREN CLI")
    probe = ROOT / "build/UnslothTest/MacOS/yorunge-unsloth"
    assert probe.is_file() and not probe.is_symlink(), "Compile Tests/UnslothProbe.swift first"
    with TemporaryDirectory(dir=ROOT / "build") as tmp, serve(ThreadingHTTPServer(("127.0.0.1", 0), Model)) as api:
        api.model, api.ticket, api.failed, api.errors, api.calls = MODEL, SECRET, False, [], []
        api.root = root = Path(tmp).resolve()
        resources, binaries, home = root / "Contents/Resources", root / "Contents/MacOS", root / "home"
        for folder in [resources, binaries, home / ".local/bin", root / "project", root / "tmp"]:
            folder.mkdir(mode=0o700, parents=True)
        # Only the verified executable enters the test home. No real profile or credentials.
        copy2(executable, home / ".local/bin/evren")
        if digest not in evren_compat.BASELINE:
            record = evren_compat.directory(home) / (digest + ".json")
            record.parent.mkdir(mode=0o700, parents=True)
            record.write_bytes(encode(dict(protocol=evren_compat.PROTOCOL, sha256=digest, version=version)))
        for path in (ROOT / "Sources").glob("*.py"):
            copy2(path, resources)
        copy2(Path(sys.argv[1]).resolve(strict=True), binaries / "yorunge-local")
        copy2(probe, binaries / "yorunge-unsloth")
        (binaries / "port").write_text(str(api.server_port))
        if "--long-task" in sys.argv:
            return long_task(api)
        if "--long-tool" in sys.argv:
            return buffered_arguments(api, seconds=130)
        if "--long-preview" in sys.argv:
            return workspace(api, wait=126)
        if "--long-wait" in sys.argv:
            return actions(api, delay=126)
        if "--park" in sys.argv:
            interruptions(api)
            script = resources / "evren_agent.py"
            script.write_text(script.read_text().replace("MCP_HOLD_SECONDS = 25", "MCP_HOLD_SECONDS = 0.12"))
            return actions(api, delay=0.5)
        if "--play" in sys.argv:
            return play(api)
        if "--compact" in sys.argv:
            play(api)
            workspace(api)
            return compaction(api)
        if "--specialists" in sys.argv:
            readonly(api)
            parallel(api)
            specialist_routing(api)
            return specialist_reports(api)
        if "--peer-reviews" in sys.argv:
            return peer_reviews(api)
        permissions(api)
        long_task(api)
        play(api)
        vision_and_usage(api)
        compaction(api)
        readonly(api)
        parallel(api)
        specialist_routing(api)
        specialist_reports(api)
        peer_reviews(api)
        streamed_read(api)
        workspace(api)
        buffered_arguments(api)
        truncated_tools(api)
        stalled_streams(api)
        interruptions(api)
        actions(api)


if __name__ == "__main__":
    main()
