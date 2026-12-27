#!/usr/bin/python3 -I
"""Offline Studio transport fixture. Emits UI events only, never acts on requests."""
import base64
import json
import os
from pathlib import Path
import sys
import uuid

MODEL = "synthetic/Qwen4-Agent"
ADDRESS = "http://192.168.5.24:8888/v1"
LAUNCHER = Path(sys.argv[0]).name


def emit(kind, **fields):
    print(json.dumps(dict(type=kind, **fields)), flush=True)


def review(name, preview, expected, invalid_root=False):
    path = "" if name == "run_command" else "not.txt"
    key = str(uuid.uuid4())
    emit("tool_start", name=name, path=path)
    # Python getcwd can add a /private prefix to the macOS temporary directory.
    # The native worker echoes the spelling from its checked job.
    emit("approval", id=key, name=name, path=path, preview=preview,
         root=str(ROOT.parent) if invalid_root else job["root"])
    raw = sys.stdin.buffer.readline()
    if expected is None:
        # Malformed approvals and stopped requests must not receive a decision.
        assert not raw
        sys.exit(0)
    assert json.loads(raw) == dict(type="decision", id=key, allow=expected)
    if expected:
        emit("executing", name=name)
    emit("tool_end", name=name, status="done" if expected else "denied", ms=9)


if LAUNCHER == "cli_bridge.py":
    if sys.argv[1:] == ["status"]:
        print('{"codex":"0.180.0-alpha.5.1","claude":"2.1.358"}')
        sys.exit(0)
    assert sys.argv[1:] == ["--interactive"] and sys.flags.isolated and sys.flags.dont_write_bytecode
    assert os.environ["YORUNGE_UNSLOTH_ENDPOINT"] == ADDRESS
    job = json.loads(sys.stdin.buffer.readline())
    assert job["server"] == ADDRESS and job["model"] == MODEL
    assert job["provider"] == "unsloth" and job["agent"] is True
    common = {"cli", "cliVersion", "model", "messages", "server", "root", "agent", "provider",
              "workspaceTools", "specialists", "peerReview", "thinking", "visualPreview",
              "autoCompact", "contextLimit"}
    ROOT = Path(job["root"])
    assert ROOT.name.startswith("Yorunge-unsloth-ui-") and Path.cwd().samefile(ROOT.parent)
    client = job["cli"]
    assert job["cliVersion"] == {"codex":"0.180.0-alpha.5.1","claude":"2.1.358"}[client]
    assert job["specialists"] == {"mode":"manual", "roles":["developer","qa"]}
    assert job["peerReview"] is True and job["workspaceTools"] is True
    assert job["autoCompact"] is True and job["contextLimit"] == 32768
    assert job["thinking"] == "ultra" and job["visualPreview"] is True
    prompt = job["messages"][-1]["content"]
    emit("cli_status", cli=client, version=job["cliVersion"])
    emit("request", turn=1)
    if prompt == "test-" + client:
        assert set(job) == common | {"verifyPreview"} and job["verifyPreview"] is True
        key = str(uuid.uuid4())
        emit("tool_start", name="test_preview", path="index.html")
        emit("preview_test", id=key, root=job["root"], test={
            "path":"index.html","visual":True,"steps":[{"action":"observe"}]})
        assert json.loads(sys.stdin.buffer.readline()) == dict(type="preview_result",id=key,status="denied",count=0)
        emit("tool_end", name="test_preview", status="denied", ms=2)
        emit("result", result="Test reddedildi.")
        sys.exit(0)
    assert client == prompt and set(job) == common | {"images"}
    emit("cli_status", issue=True, detail="Uzman uyarısı")
    emit("cli_status", cli="wrong", version=job["cliVersion"], detail="WRONG")
    assert len(job["images"]) == 1 and base64.b64decode(job["images"][0]).startswith(b"\xff\xd8")
    assert job["images"][0] not in str(job["messages"])
    emit("progress", stage="reasoning")
    emit("plan", steps=["İncele", "Düzelt"], statuses=["completed", "in_progress"])
    emit("context_usage", prompt_tokens=301, completion_tokens=13, context_length=32768)
    emit("context_compacted", before=950, after=614, groups=2)
    for role in ("developer","qa"):
        emit("agent_start", id=role, specialist=role, task="Dosyayı incele")
        emit("agent_end", id=role, summary="İncelendi.", ok=True, ms=5)
    emit("agent_start", id="review", specialist="qa", reviewOf="developer", task="Raporu denetle")
    emit("agent_end", id="review", summary="Doğrulandı.", ok=True, ms=8)
    emit("peer_review", stage="assessing")
    review("create_file", "+test", False)
    emit("result", result=client+" onay bekledi.", usage={"completion_tokens":12})
    sys.exit(0)

if LAUNCHER == "evren-yerel.py":
    ROOT = Path.cwd()
    assert ROOT.name.startswith("Yorunge-unsloth-ui-")
    assert sys.argv[1:2] == ["unsloth"]
    assert sys.argv[2:-1] == ["--mode", "plan", "--no-session", "--max-turns", "8",
                              "--output-format", "stream-json", "-m", MODEL, "-C"]
    assert ROOT.samefile(sys.argv[-1])
    assert os.environ["YORUNGE_UNSLOTH_ENDPOINT"] == ADDRESS
    assert sys.stdin.buffer.read().decode().endswith("Plan kontrolü")
    emit("result", result="EVREN planı", outcome="done")
    sys.exit(0)

assert sys.argv[1:] == ["--interactive"]
assert LAUNCHER in ("evren_agent.py", "yorunge-local")
if LAUNCHER == "evren_agent.py":
    assert sys.flags.isolated and sys.flags.dont_write_bytecode
    assert os.environ["YORUNGE_UNSLOTH_ENDPOINT"] == ADDRESS
job = json.loads(sys.stdin.buffer.readline())
assert job["provider"] == "unsloth" and job["agent"] is True
assert job["server"] == ADDRESS and job["model"] == MODEL
ROOT = Path(job["root"])
assert ROOT.name.startswith("Yorunge-unsloth-ui-")
assert Path.cwd().samefile(ROOT.parent if LAUNCHER == "evren_agent.py" else ROOT)
assert not any(name in job for name in ("key", "api_key", "token", "authorization"))
assert job["messages"][-1]["role"] == "user"
prompt = job["messages"][-1]["content"]
if prompt == "İlk istek":
    assert LAUNCHER == "evren_agent.py"
    emit("result", result="İlk yanıt")
elif prompt == "Durdur":
    review("run_command", "printf dur", None)
elif prompt == "Yanlış kök":
    review("edit_file", "-ilk\n+son", None, invalid_root=True)
else:
    assert prompt == ("EVREN ajan kontrolü" if LAUNCHER == "evren_agent.py"
                      else "Doğrudan ajan kontrolü")
    if LAUNCHER == "evren_agent.py":
        emit("cli_status", detail="Geçici proje hazır.")
        emit("permission_denied", name="bash", reason="Yerleşik komut engellendi.")
    emit("agent_start", id="a", task="Kaynakları incele")
    emit("agent_start", id="b", task="Testleri incele")
    emit("agent_tool", id="a", name="read_file")
    emit("agent_end", id="b", summary="Test raporu", ok=True, ms=4)
    emit("agent_end", id="a", summary="Kod raporu", ok=True, ms=7)
    review("create_file", "+ilk", True)
    review("edit_file", "-ilk\n+son", True)
    review("run_command", "printf son", False)
    emit("result", result="Komut reddedildi.", usage={"completion_tokens": 13})
