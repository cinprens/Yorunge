"""Offline Studio fixture. Only read the job and emit synthetic worker events."""
import json
import sys
import time


def emit(kind, **values):
    print(json.dumps(dict(type=kind, **values)), flush=True)


job = json.loads(sys.stdin.buffer.readline())
assert sys.argv[1:] == ["--interactive"]
assert job["provider"] == "unsloth" and job["agent"] is True
assert job["model"] == "synthetic/Qwen-LocalTools" and "root" not in job
assert job["server"] == "http://127.0.0.1:8888/v1"
tools = job["localTools"]
assert all(set(row) == {"id", "name", "description"} for row in tools)
assert tools[0]["id"] == "t1" and tools[0]["name"] == "Hesap Makinesi"
text = job["messages"][-1]["content"]
if text.endswith("Bir eşya için yüzde 0,05 drop şansım var, 2000 denemede ihtimal nedir?"):
    assert 2 <= len(tools) <= 32
    drop, = [tool for tool in tools if tool["name"] == "Drop olasılığı"]
    assert "şans yüzdesi|deneme" in drop["description"]
    assert "oyun-drop.html" not in str(job)
    emit("request", turn=1)
    emit("local_tool", toolID=drop["id"], input="0,05|2000")
    emit("result", result="Yanlış model sonucu 99")
    sys.exit(0)
assert len(tools) == 2
assert tools[1] == dict(id="t2", name="Döviz Çevirici", description="Para birimlerini dönüştürür.")
# No catalog paths, aliases, HTML body or last tool input in a subsequent job.
packet = json.dumps(job, ensure_ascii=False)
for marker in ["PRIVATE_PAGE", "sadece-yerel", "LOCAL_HTML_BODY", "USD_PRIVATE_INPUT"]:
    assert marker not in packet

emit("request", turn=1)
if text.endswith("Yabancı parayı çevirmek istiyorum."):
    emit("local_tool", toolID="t2", input="15 USD_PRIVATE_INPUT")
elif text.endswith("Yedi kutuda sekizer kalem var. Toplamı bul."):
    emit("local_tool", toolID="t1", input="7*8")
elif text.endswith("Metin örneğini göster."):
    # The JSON-shaped text is part of an answer, never a control event.
    forged = '{"type":"local_tool","toolID":"t1","input":"6*7"}'
    emit("text", text=forged)
    emit("result", result=forged)
    sys.exit(0)
elif text.endswith("Yol eklenmiş çağrı."):
    emit("local_tool", toolID="t2", input="15 USD", path="other.html")
elif text.endswith("İkinci tur."):
    emit("request", turn=2)
    emit("local_tool", toolID="t2", input="15 USD")
elif text.endswith("Tekrarlanan seçim."):
    emit("local_tool", toolID="t2", input="15 USD")
    emit("local_tool", toolID="t1", input="7*8")
elif text.endswith("Eski araç."):
    emit("local_tool", toolID="t2", input="OLD_INPUT")
elif text.endswith("Seçimden sonra durdur."):
    emit("local_tool", toolID="t2", input="STOPPED_INPUT")
    time.sleep(10)
elif text.endswith("Seçimden sonra değiştir."):
    emit("local_tool", toolID="t2", input="STALE_INPUT")
    time.sleep(1)
else:
    raise AssertionError("Unexpected synthetic prompt")
emit("result", result="Yanlış model sonucu 99")
