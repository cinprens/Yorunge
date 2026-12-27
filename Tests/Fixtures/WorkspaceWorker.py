"""Offline GUI + worker regression fixture. No server or model required."""
import json
from pathlib import Path
import subprocess
import sys
import uuid

def emit(kind, **values):
    print(json.dumps(dict(type=kind,**values)),flush=True)

def plan(states):
    emit("plan", steps=["Başlığı değiştir","Önizlemeyi doğrula"],statuses=states)

def change():
    name="edit_file"
    emit("tool_start", name=name,path="index.html")
    worker=Path(__file__).with_name("yorunge-local")
    if not worker.exists():
        worker=Path(__file__).parent.parent/"MacOS"/"yorunge-local"
    with subprocess.Popen([str(worker),"--evren-tool"],stdin=subprocess.PIPE,stdout=subprocess.PIPE) as proc:
        args=dict(path="index.html",old_text="Deneme başlığı",new_text="Yeni başlık")
        proc.stdin.write(json.dumps(dict(name=name,root=job["root"],arguments=json.dumps(args))).encode()+b"\n")
        proc.stdin.flush()
        for raw in proc.stdout:
            message=json.loads(raw)
            kind=message.pop("type")
            if kind=="approval":
                assert message.get("undoDigest")
                emit(kind,**message)
                proc.stdin.write(sys.stdin.buffer.readline())
                proc.stdin.close()
            elif kind=="tool_result":
                assert message["status"]=="done"
                emit("tool_end",name=name,status=message["status"],ms=5)
            else:
                emit(kind,**message)

def preview():
    identity=str(uuid.uuid4()).upper()
    emit("tool_start",name="test_preview",path="index.html")
    steps=[dict(action="expect",text="Yeni başlık"),dict(action="click",text="Dene"),dict(action="wait",seconds=2),dict(action="expect",text="Oldu")]
    emit("preview_test",id=identity,root=job["root"],test=dict(path="index.html",steps=steps))
    response=json.loads(sys.stdin.buffer.readline())
    assert response["id"]==identity and response["type"]=="preview_result"
    assert set(response)=={"type","status","id","count"}
    if prompt=="Başarılı": assert response["status"]=="done" and response["count"]==4
    if prompt=="Reddet": assert response["status"]=="denied" and response["count"]==0
    if prompt=="Hata": assert response["status"]=="failed" and response["count"]==1
    emit("tool_end",name="test_preview",status=response["status"],ms=2000)
    return response["status"]=="done"

job=json.loads(sys.stdin.buffer.readline())
assert job.get("workspaceTools") is True
assert Path(job["root"]).name.startswith("Yorunge-workspace-fixture-")
assert job["model"]=="synthetic/Qwen-Test"
prompt=job["messages"][-1]["content"]
emit("cli_status",detail="Çevrimdışı arayüz testi")
plan(["in_progress","pending"])
if prompt=="Başarılı":
    change()
plan(["completed","in_progress"])
emit("plan",steps=["geçersiz"],statuses=[])
ok=preview()
if ok: plan(["completed","completed"])
emit("result",result="Test geçti." if ok else "Test geçmedi.")
