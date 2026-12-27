"""Run python3 Tests/AgentIntegration.py /path/to/yorunge-local. No real model required."""
import json
import subprocess
import sys
from contextlib import contextmanager
from http.server import ThreadingHTTPServer
from pathlib import Path
from queue import Queue
from tempfile import TemporaryDirectory
from threading import Barrier, Thread

sys.dont_write_bytecode = True
from Integration import Fixture, encode, sse

READ = {"list_files", "read_file", "search_text"}
ACTIONS = {"create_file", "edit_file", "run_command"}
MODEL = "Qwen-test"
COMMAND = "printf YG-35 > komut.txt; printf YG-35"
CREATE = ("create_file", {"path": "not.txt", "content": "İzmir\n"})
EDIT = ("edit_file", {"path": "not.txt", "old_text": "İzmir", "new_text": "Muğla"})
RUN = ("run_command", {"command": COMMAND})


def calls(*items):
    return sse([{"tool_calls": [
        {"index": i, "id": f"call-{i}", "type": "function",
         "function": {"name": name, "arguments": encode(args).decode()}}
        for i, (name, args) in enumerate(items)
    ]}], reason="tool_calls")


def answer(text="Tamam."):
    return sse([{"content": text}])


def names(request):
    return {tool["function"]["name"] for tool in request.get("tools", [])}


class Model(Fixture):
    def do_POST(self):
        self.server.paths.append(self.path)
        try:
            assert self.path == "/v1/chat/completions"
            req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert req["model"] == self.server.job["model"] and req["stream"]
            if self.server.secret:
                assert self.headers.get("Authorization") == "Bearer " + self.server.secret
                assert self.headers.get("Cookie") is None and self.server.secret not in str(req)
            else:
                assert self.headers.get("Authorization") is None
            status, body, headers = self.server.reply(req)
        except Exception as error:
            self.server.errors.append(error)
            status, body, headers = 500, b"fixture mismatch", {}
        self.send_response(status)
        for key, value in headers.items():
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


@contextmanager
def fixture(binary, *, model=MODEL, secret=None):
    with ThreadingHTTPServer(("127.0.0.1", 0), Model) as server:
        server.errors = []
        server.paths = []
        server.binary = binary
        server.secret = secret
        server.job = dict(server=f"http://127.0.0.1:{server.server_port}", model=model)
        thread = Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join()
            if server.errors:
                raise server.errors[0]


def run(server, folder, reply, decisions=(), *, interactive=True, agent=True, project=True,
        fail=False, before=None, overrides=None):
    """Feed the real worker a job, observing filesystem state at each approval boundary."""
    server.reply = reply
    job = dict(server.job, root=str(folder) if project else None,
              messages=[dict(role="user", content="Yerel test")], agent=agent)
    job.update(overrides or {})
    args = [server.binary] + (["--interactive"] if interactive else [])
    ids, events = [], []
    with subprocess.Popen(args, cwd=folder, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as child:
        try:
            lines = Queue()
            def drain():
                for raw in child.stdout:
                    lines.put(raw)
                lines.put(None)
            reader = Thread(target=drain, daemon=True)
            reader.start()
            child.stdin.write(encode(job) + b"\n")
            child.stdin.flush()
            if not interactive:
                child.stdin.close()
            while True:
                line = lines.get(timeout=12)
                if line is None:
                    break
                event = json.loads(line)
                events.append(event)
                if event["type"] != "approval":
                    continue
                assert len(ids) < len(decisions), ("unexpected approval", event)
                assert event["id"] and event["id"] not in ids
                assert Path(event["root"]).resolve() == folder
                if before:
                    before(len(ids), event)
                mode = decisions[len(ids)]
                ids.append(event["id"])
                if mode == "eof":
                    child.stdin.close()
                    continue
                nonce = {"wrong": "unknown", "replay": ids[0]}.get(mode, event["id"])
                response = dict(type="decision", id=nonce, allow=mode is not False)
                if mode == "safe":
                    assert event["name"] == "run_command" and event["safeDigest"]
                    response["safeDigest"] = event["safeDigest"]
                child.stdin.write(encode(response) + b"\n")
                child.stdin.flush()
                if mode in ("wrong", "replay"):
                    child.stdin.close()
            reader.join(timeout=1)
            status = child.wait(timeout=3)
            stderr = child.stderr.read()
            if server.secret:
                assert server.secret not in str(events) and server.secret.encode() not in stderr
            assert len(ids) == len(decisions), events
            assert events and events[-1]["type"] == "result", (events, stderr)
            assert bool(status) == fail and bool(events[-1].get("is_error")) == fail, events
            return events
        finally:
            if child.poll() is None:
                child.kill()


def safe_terminal(server, folder):
    note = folder / "oku.txt"
    note.write_text("deneme\n", encoding="utf-8")
    def respond(req):
        assert "safeDigest" not in str(req)
        results = [m["content"] for m in req["messages"] if m["role"] == "tool"]
        if not results:
            return calls(("run_command", {"command":"ls -la"}), ("run_command", {"command":"cat oku.txt"}), RUN)
        assert "oku.txt" in results[0] and "deneme" in results[1] and "reddetti" in results[2]
        return answer()
    events = run(server, folder, respond, ["safe", "safe", False])
    assert [e["status"] for e in events if e["type"] == "tool_end"] == ["done", "done", "denied"]
    assert list(folder.iterdir()) == [note] and note.read_text() == "deneme\n"
    note.unlink()


def mutations(server, folder):
    note, marker = folder / "not.txt", folder / "komut.txt"
    for decision in ["eof", "wrong"]:
        run(server, folder, lambda _: calls(CREATE), [decision], fail=True)
        assert not note.exists()

    note.write_text("İzmir\n", encoding="utf-8")
    different = ("create_file", dict(CREATE[1], path="yeni.txt"))
    for action in (different, EDIT, RUN):
        def denied(req):
            results = [m["content"] for m in req["messages"] if m["role"] == "tool"]
            if not results:
                assert READ | ACTIONS | {"delegate_task"} <= names(req)
                # Denying one action must also block later mutations in the same batch.
                return calls(action, RUN if action != RUN else different)
            assert not (names(req) & ACTIONS)
            assert "reddetti" in results[0].lower()
            # Try another action even though the worker stopped advertising it.
            return calls(EDIT) if len(results) == 2 else answer()

        events = run(server, folder, denied, [False])
        assert [e["name"] for e in events if e["type"] == "approval"] == [action[0]]
        assert [e["status"] for e in events if e["type"] == "tool_end"] == ["denied", "failed", "failed"]
        assert not (folder / "yeni.txt").exists()
        assert note.read_text() == "İzmir\n" and not marker.exists()
    note.unlink()

    def apply(req):
        step = sum(m["role"] == "tool" for m in req["messages"])
        if step < 3:
            return calls([CREATE, EDIT, RUN][step])
        assert "YG-35" in req["messages"][-1]["content"]
        return answer()

    def verify_preview(i, event):
        assert event["name"] == [CREATE, EDIT, RUN][i][0]
        if i < 2:
            assert event["path"] == "not.txt" and "İzmir" in event["preview"]
        if i == 0:
            assert not note.exists()
        if i == 1:
            assert "Muğla" in event["preview"] and note.read_text() == "İzmir\n"
        if i == 2:
            assert COMMAND in event["preview"] and not marker.exists()

    run(server, folder, apply, [True, "replay"], before=verify_preview, fail=True)
    assert note.read_text() == "İzmir\n"
    note.unlink()
    run(server, folder, apply, [True] * 3, before=verify_preview)
    assert note.read_text() == "Muğla\n" and marker.read_text() == "YG-35"
    note.unlink()
    marker.unlink()


def restrictions(server, folder):
    def forged(req):
        assert not (names(req) & ACTIONS)
        return calls(CREATE, RUN) if req["messages"][-1]["role"] == "user" else answer()
    run(server, folder, forged, interactive=False)
    run(server, folder, forged, agent=False)
    run(server, folder, forged, project=False)
    assert not any(folder.iterdir())


def local_tools(server, folder):
    name = "open_local_tool"
    catalog = [dict(id="t1", name="Hesap Makinesi", description="Aritmetik işlemler"),
               dict(id="t32", name="KDV", description="Tutar ve oran gir")]
    job = dict(localTools=catalog)
    selection = (name, dict(tool_id="t1", input="(5+3)*12,5"))

    def select(tool_id, value):
        def respond(req):
            schema, = [t["function"] for t in req["tools"] if t["function"]["name"] == name]
            params = schema["parameters"]
            assert "KDV" in schema["description"] and "Tutar ve oran gir" in schema["description"]
            assert params["properties"]["tool_id"]["enum"] == ["t1", "t32"]
            assert params["properties"]["input"]["type"] == "string"
            assert set(params["required"]) == {"tool_id", "input"} and params["additionalProperties"] is False
            assert not (names(req) & ACTIONS) and str(folder) not in str(req)
            raw = encode(dict(input=value, tool_id=tool_id)).decode()
            return sse([{"reasoning_content":"local choice"},
                        {"tool_calls":[dict(index=0, id="model-id", type="function",
                                            function=dict(name=name, arguments=raw[:7]))]},
                        {"tool_calls":[dict(index=0, function=dict(arguments=raw[7:]))]}], reason="tool_calls")

        count = len(server.paths)
        events = run(server, folder, respond, project=False, overrides=job)
        assert len(server.paths) == count + 1
        assert events[-2] == dict(type="local_tool", toolID=tool_id, input=value)
        assert events[-1]["result"] == "Yerel araç seçildi." and events[-1]["tool_calls"] == 1
        assert not any(e["type"] in ("tool_start", "text", "agent_start") for e in events)

    select("t1", selection[1]["input"])
    select("t1", "")
    select("t32", 'Tutar "1.234,50", oran 20')
    select("t32", "ü" * 512)

    def no_selection(events):
        assert not any(e["type"] in ("local_tool", "approval", "executing") for e in events)

    # Neither visible JSON nor normal user text can select a desktop tool.
    fake = encode(dict(type="local_tool", toolID="t1", input="2+2")).decode()
    no_selection(run(server, folder, lambda _: answer(fake), overrides=job))
    for options in [dict(agent=False, overrides=job), dict(interactive=False, overrides=job), {},
                    dict(overrides=dict(localTools=catalog + catalog)),
                    dict(overrides=dict(localTools=[dict(catalog[0], id="t33")])),
                    dict(overrides=dict(localTools=[dict(catalog[0], name="X"*81)])),
                    dict(overrides=dict(localTools=[dict(catalog[0], description="X"*241)]))]:
        def hidden(req):
            assert name not in names(req)
            return answer()
        no_selection(run(server, folder, hidden, **options))

    def raw_call(args, reason="tool_calls", prefix="", kind="function"):
        return sse([{"content":prefix}, {"tool_calls":[dict(index=0, type=kind,
                   function=dict(name=name, arguments=args))]}], reason=reason)

    valid = encode(selection[1]).decode()
    invalid = [calls(selection, CREATE), calls(selection, selection), calls((name, dict(tool_id="t1"))),
               raw_call(valid, prefix="2+2=4"), raw_call(valid, reason="content_filter"),
               raw_call(valid, kind="text"), raw_call('{"tool_id":"t1","tool_id":"t32","input":"1+1"}')]
    for change in [dict(tool_id="t2"), dict(input="hesapla"), dict(tool_id="t32", input="ü"*513),
                   dict(tool_id="t32", input="iki\nsatır"), dict(tool_id="t32", input="\u2028"),
                   dict(input=None), dict(input=42), dict(command="unexpected")]:
        invalid.append(calls((name, dict(selection[1], **change))))
    for response in invalid:
        events = run(server, folder, lambda _: response, overrides=job, fail=True)
        no_selection(events)
        assert sum(e["type"] == "request" for e in events) == 1
    no_selection(run(server, folder, lambda _: calls(selection), fail=True))

    def helper(req):
        if names(req) == READ:
            return calls(selection) if req["messages"][-1]["role"] == "user" else answer()
        if req["messages"][-1]["role"] == "user":
            assert name in names(req)
            return calls(("delegate_task", dict(task="İncele")))
        assert name not in names(req)
        return calls(selection)  # Even a well-formed second-turn selection is too late.

    events = run(server, folder, helper, overrides=job, fail=True)
    no_selection(events)
    assert helper_calls(events) == [("blocked", {}, "error")] and not any(folder.iterdir())


def local_factory(server, folder):
    create, select = "create_local_tool", "open_local_tool"
    catalog = [dict(id="t1", name="Hesap Makinesi", description="Aritmetik")]
    job = dict(localTools=catalog, toolFactory=True, root=None)
    discovery = dict(job, toolDiscovery=True)
    limits = dict(name=64, description=220, fields=180, code=6144, test_a=512,
                  expect_a=512, test_b=512, expect_b=512, input=1024)
    recipe = dict(name="Paket Adedi", description="Kutu ve içindeki ürün sayısından adedi hesaplar.",
                  fields="Kutu|Ürün", code="const n = num(0);\n\treturn n*num(1);",
                  test_a="3|7", expect_a="21", test_b="0|4", expect_b="0", input="8|12")

    def proposal(payload, prefix="", finish="tool_calls"):
        args = payload if isinstance(payload, str) else encode(payload).decode()
        return sse([dict(content=prefix), dict(tool_calls=[
            dict(index=0, type="function", id="factory-1", function=dict(name=create, arguments=args[:17]))]),
            dict(tool_calls=[dict(index=0, function=dict(arguments=args[17:]))])], reason=finish)

    def accept(data):
        def respond(req):
            assert names(req) == {select, create}
            assert "Araç Mutfağı" in req["messages"][0]["content"]
            assert "delegate_task" not in str(req) and "ana ajanısın" not in str(req)
            schema, = [t["function"] for t in req["tools"] if t["function"]["name"] == create]
            params = schema["parameters"]
            assert schema["strict"] and not params["additionalProperties"]
            assert set(params["required"]) == set(params["properties"]) == set(limits)
            for key, prop in params["properties"].items():
                assert prop["type"] == "string" and prop["maxLength"] == limits[key]
                assert prop["minLength"] == (0 if key == "input" else 1)
            return proposal(data)

        count = len(server.paths)
        events = run(server, folder, respond, overrides=job, project=False)
        assert len(server.paths) == count + 1
        assert [e["type"] for e in events] == ["request", "local_factory", "result"]
        assert events[1] == dict(type="local_factory", recipe=data)
        assert events[2]["tool_calls"] == 1 and data["code"] not in str(events[2])

    accept(recipe)
    accept(dict(recipe, fields="Not", input="", code='return "Not, " + args[0];',
                test_a='a,|"b"', expect_a='Not, a,|"b"', test_b="c\nd", expect_b="Not, c\nd"))
    accept(dict(recipe, name="ü"*32, description="ö"*110, input="1|"+"2"*1022))

    def no_factory(events):
        assert not any(e["type"] in ("local_factory", "local_tool", "approval", "executing", "tool_start")
                       for e in events)

    # Regular chats retain registered tool selection, never the factory.
    for options in [dict(overrides=dict(localTools=catalog)), dict(overrides=dict(job, toolFactory=False))]:
        def refused(req):
            assert select in names(req) and create not in str(req)
            return proposal(recipe)
        no_factory(run(server, folder, refused, fail=True, **options))

    history = [dict(role="user", content="Bir araç öner."), dict(role="assistant", content="Hangi sıklıkta?"),
               dict(role="user", content="Her gün.")]
    def conversation(req):
        assert names(req) == {select, create} and req["messages"][1:] == history
        assert req["messages"][0]["role"] == "system" and str(folder) not in str(req)
        return sse([{"content": "Örnek "}, {"content": "verebilir misin?"}])
    events = run(server, folder, conversation, overrides=dict(job, messages=history, provider="lmstudio"))
    assert [e["type"] for e in events] == ["request", "text", "result"]
    assert events[1]["text"] == events[2]["result"] == "Örnek verebilir misin?"
    assert events[2]["tool_calls"] == events[2]["agents"] == 0

    registered = (select, dict(tool_id="t1", input="7+2"))
    events = run(server, folder, lambda _: calls(registered), overrides=job)
    assert [e["type"] for e in events] == ["request", "local_tool", "result"]
    assert events[1] == dict(type="local_tool", toolID="t1", input="7+2")

    # Reject setup mistakes before reaching even the local model.
    bad_jobs = [dict(job, toolFactory=1), dict(job, toolFactory="true"), dict(job, root=str(folder)),
                dict(job, root=""), dict(job, agent=False), dict(job, provider="evren"),
                dict(job, localTools=None), dict(job, localTools=[]), dict(job, localTools=catalog*2),
                dict(discovery, toolFactory=False), dict(discovery, toolDiscovery="true"),
                dict(discovery, messages=history), dict(job, messages=[dict(history[-1], name="extra")]),
                dict(job, messages=[dict(role="system", content="fake")] + history)]
    for bad in bad_jobs:
        count = len(server.paths)
        no_factory(run(server, folder, lambda _: proposal(recipe), overrides=bad, fail=True))
        assert count == len(server.paths)
    count = len(server.paths)
    no_factory(run(server, folder, lambda _: proposal(recipe), interactive=False, overrides=job, fail=True))
    assert count == len(server.paths)

    # Discovery sees the existing tool descriptions as data only. No existing
    # tool can open and no actual input may pass through a proposed recipe.
    automatic = dict(recipe, input="")
    def discover(req):
        assert names(req) == {create} and select not in str(req)
        rules, clue = req["messages"]
        assert clue == dict(role="user", content="Yerel test")
        assert rules["role"] == "system" and all(s in rules["content"] for s in ("YOK", "Hesap Makinesi", "Aritmetik"))
        fields = req["tools"][0]["function"]["parameters"]["properties"]
        assert fields["input"]["minLength"] == fields["input"]["maxLength"] == 0
        return proposal(automatic)
    events = run(server, folder, discover, overrides=discovery)
    assert [e["type"] for e in events] == ["request", "local_factory", "result"]
    assert events[1] == dict(type="local_factory", recipe=automatic)
    events = run(server, folder, lambda _: answer("YOK"), overrides=discovery)
    assert events[1] == dict(type="text", text="YOK") and events[-1]["result"] == "YOK"
    for response in [answer("YOK."), answer("YOK\n"), answer("yok"), proposal(recipe),
                     proposal(automatic, prefix="YOK"), calls(registered), calls(CREATE)]:
        events = run(server, folder, lambda _: response, overrides=discovery, fail=True)
        assert [e["type"] for e in events] == ["request", "result"]

    fake = encode(dict(type="local_factory", recipe=recipe)).decode()
    no_factory(run(server, folder, lambda _: answer(fake), overrides=job))
    call = (create, recipe)
    duplicate = encode(recipe).decode()[:-1] + ',"name":"İkinci"}'
    invalid = [calls(call, CREATE), calls(call, (select, dict(tool_id="t1", input="2+2"))),
               proposal(recipe, prefix="Hazır."), proposal(recipe, finish="stop"), proposal(duplicate),
               proposal({k: v for k, v in recipe.items() if k != "input"})]
    invalid += [calls(item) for item in [CREATE, EDIT, RUN, ("delegate_task", dict(task="İncele")),
                                        ("list_files", {}), ("read_file", dict(path="a.txt")),
                                        ("search_text", dict(query="x")), ("unknown", {})]]
    changes = [dict(other="x"), dict(name=""), dict(name="İsim\n"), dict(description="x\ty"),
               dict(fields="A||B"), dict(fields="a|b|c|d|e|f|g"), dict(fields="A|\tB"),
               dict(code="\n\t"), dict(test_b=recipe["test_a"]), dict(expect_b=0), dict(expect_b=recipe["expect_a"]),
               dict(test_a="3"), dict(input="1|2|3"), dict(input="x|\u202e"), dict(expect_a="\r")]
    changes += [{key: "ş" * (limit // 2) + "a"} for key, limit in limits.items()]
    invalid.extend(proposal(dict(recipe, **change)) for change in changes)
    for response in invalid:
        count = len(server.paths)
        def invalid_reply(req):
            assert len(server.paths) == count + 1 and names(req) == {select, create}
            return response
        events = run(server, folder, invalid_reply, overrides=job, fail=True)
        no_factory(events)
        assert [e["type"] for e in events] == ["request", "result"]

    def helper(req):
        if names(req) == READ:
            return proposal(recipe) if req["messages"][-1]["role"] == "user" else answer()
        if req["messages"][-1]["role"] == "user":
            assert create not in names(req) and "delegate_task" in names(req)
            return calls(("delegate_task", dict(task="İncele")))
        assert create not in names(req)
        return proposal(recipe)

    events = run(server, folder, helper, overrides=dict(localTools=catalog), fail=True)
    no_factory(events)
    assert helper_calls(events) == [("blocked", {}, "error")] and not any(folder.iterdir())


def helper_calls(events):
    """Model call IDs can repeat across helpers and rounds. Match only worker IDs."""
    helpers, seen, pending, pairs = set(), set(), {}, []
    for event in events:
        kind = event["type"]
        if kind == "agent_start":
            helpers.add(event["id"])
        elif kind == "agent_end":
            assert not any(start["id"] == event["id"] for start in pending.values())
            helpers.remove(event["id"])
        elif kind == "agent_tool":
            ident = event["toolID"]
            assert ident and ident not in seen and not ident.startswith("call-")
            assert event["id"] in helpers
            seen.add(ident)
            pending[ident] = event
        elif kind == "agent_tool_end":
            start = pending.pop(event["toolID"])
            assert event == dict(type=kind, id=start["id"], toolID=start["toolID"],
                                 name=start["name"], status=event["status"])
            fields = {k: v for k, v in start.items() if k not in ("type", "id", "toolID", "name")}
            pairs.append((event["name"], fields, event["status"]))
    assert not pending and not helpers
    return pairs


def helper_activity(server, folder):
    source = folder / "Kaynak"
    source.mkdir()
    note = source / "örnek.txt"
    note.write_text("ilk\nİkinci satır\n", encoding="utf-8")
    batch = [
        ("list_files", {}),
        ("read_file", dict(path="./Kaynak//./örnek.txt", start_line=2, extra="do-not-log")),
        ("search_text", dict(query="İkinci satır", path="./Kaynak/")),
        ("read_file", dict(path="eksik.txt")),
        ("read_file", dict(path="../outside.txt")),
        ("list_files", dict(path=str(source))),
        ("read_file", dict(path=".env")),
        ("search_text", dict(query="Bearer do-not-log")),
        ("search_text", dict(query="sk-proj-do-not-log")),
        ("search_text", dict(query="ŞİFRE do-not-log")),
    ]

    def respond(req):
        messages = req["messages"]
        if "delegate_task" in names(req):
            if messages[-1]["role"] == "user":
                return calls(("delegate_task", dict(task="Dosyayı incele")))
            return answer()
        assert names(req) == READ
        if messages[-1]["role"] == "user":
            return calls(*batch)
        results = [m["content"] for m in messages if m["role"] == "tool"]
        assert len(results) == len(batch) and "İkinci satır" in results[1] and "ilk" not in results[1]
        assert "örnek.txt" in results[2] and all(r.startswith("Hata:") for r in results[3:7])
        return answer()

    try:
        events = run(server, folder, respond)
        assert "do-not-log" not in str(events) and str(source) not in str(events)
        assert helper_calls(events) == [
            ("list_files", dict(path="."), "done"),
            ("read_file", dict(path="Kaynak/örnek.txt", line=2), "done"),
            ("search_text", dict(path="Kaynak", query="İkinci satır"), "done"),
            ("read_file", dict(path="eksik.txt", line=1), "error"),
            ("read_file", {}, "error"),
            ("list_files", {}, "error"),
            ("read_file", {}, "error"),
        ] + [("search_text", dict(path="."), "done")] * 3
    finally:
        note.unlink()
        source.rmdir()


def long_agent(server, folder):
    # Exercise both former limits, then decline an actual proposal. A late
    # tool still needs the same decision and denial still closes write access.
    listing = ("list_files", {"path": "."})

    def respond(req):
        messages = req["messages"]
        count = sum(m["role"] == "tool" for m in messages)
        if messages[1]["content"] == "Uzun inceleme":
            assert names(req) == READ
            return calls(listing) if count < 8 else answer("Sekiz kontrol tamam.")
        if count == 27:
            assert not names(req) & ACTIONS
            assert "reddetti" in messages[-1]["content"]
            return answer("İşlem reddedildi.")
        assert READ | ACTIONS | {"delegate_task"} <= names(req)
        if count < 25:
            return calls(listing)
        if count == 25:
            return calls(("delegate_task", {"task": "Uzun inceleme"}))
        assert count == 26 and messages[-1]["content"] == "Sekiz kontrol tamam."
        return calls(CREATE)

    events = run(server, folder, respond, [False])
    assert [e["turn"] for e in events if e["type"] == "request"] == list(range(1, 29))
    assert [e["calls"] for e in events if e["type"] == "agent_end" and e["ok"]] == [8]
    assert helper_calls(events) == [("list_files", dict(path="."), "done")] * 8
    assert [e["name"] for e in events if e["type"] == "approval"] == ["create_file"]
    assert not any(e["type"] == "executing" for e in events) and not any(folder.iterdir())
    assert events[-1]["result"] == "İşlem reddedildi." and events[-1]["tool_calls"] == 35


def delegation(server, folder):
    # Both independent model requests must arrive before either receives an answer.
    gate = Barrier(2, timeout=5)
    main_results = {}
    def respond(req):
        messages = req["messages"]
        if messages[-1]["role"] == "user" and "delegate_task" in names(req):
            return calls(("delegate_task", {"task": "YK-1"}), ("delegate_task", {"task": "YK-2"}))
        if messages[-1]["role"] == "tool" and "delegate_task" in names(req):
            main_results.update({m["tool_call_id"]: m["content"] for m in messages if m["role"] == "tool"})
            return answer("Özetler hazır.")
        assert not names(req) - READ, names(req)
        task = next(label for label in ("YK-1", "YK-2")
                    if any(label in m["content"] for m in messages if m["role"] == "user"))
        if messages[-1]["role"] == "user":
            assert names(req) == READ
            gate.wait()
            # A compromised helper response cannot opt itself into additional tools.
            if task == "YK-1":
                return calls(CREATE, RUN, ("delegate_task", {"task": "recursive"}))
            return calls(("list_files", {"path": "."}))
        return answer(f"{task} bulgusu")

    events = run(server, folder, respond)
    starts = [e for e in events if e["type"] == "agent_start"]
    ends = [e for e in events if e["type"] == "agent_end"]
    assert len(starts) == len(ends) == 2 and all(e["ok"] for e in ends), events
    assert len({e["id"] for e in starts}) == 2
    assert {e["id"] for e in starts} == {e["id"] for e in ends}
    assert sorted(e["name"] for e in events if e["type"] == "agent_tool") == ["blocked"] * 3 + ["list_files"]
    assert sorted(helper_calls(events)) == [("blocked", {}, "error")] * 3 + [("list_files", dict(path="."), "done")]
    for i in range(2):
        assert f"YK-{i+1} bulgusu" in main_results[f"call-{i}"], main_results
    assert not any(folder.iterdir()) and events[-1]["result"] == "Özetler hazır."


if __name__ == "__main__":
    binary = Path(sys.argv[1]).resolve(strict=True)
    with TemporaryDirectory() as tmp, fixture(binary) as server:
        for test in (restrictions, local_tools, local_factory, safe_terminal, mutations, delegation, helper_activity, long_agent):
            test(server, Path(tmp).resolve())
            print("OK", test.__name__)
