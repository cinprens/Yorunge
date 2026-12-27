import os,sys,json
assert sys.flags.isolated and sys.flags.dont_write_bytecode
assert not any(k.startswith("EVREN_") for k in os.environ)
assert os.environ.get("YORUNGE_DESKTOP_PLAN")=="1"
assert os.environ["YORUNGE_LM_MODEL"]=="test/qwen-model"
assert os.environ["YORUNGE_LM_ADDRESS"]=="192.168.5.24:8123"
assert sys.argv[1:-1]==["--mode", "plan", "--no-session","--max-turns","8","--output-format","stream-json","-m","test/qwen-model","-C"]
body=sys.stdin.read()
assert "private old message" not in body and "ilk istek" in body
assert "Proje Beyni" not in body
if body.endswith("satır denetimi"):
    print(json.dumps(dict(type="text",delta="main.swift:990")))
    print(json.dumps(dict(type="result",outcome="done")))
    sys.exit(0)
if body.endswith("ilk istek"):
    assert '"type":"flow"' in body and "yorunge" in body
if body.endswith("stream test"):
    assert '"type":"flow"' not in body
    for char in "hızlı yanıt ✓" * 40:
        print(json.dumps(dict(type="text",delta=char)))
    print(json.dumps(dict(type="result",outcome="done")))
    sys.exit(0)
if "test failure" in body:
    print("EVREN Yerel · Bağlantı denenmedi.", file=sys.stderr)
    sys.exit(1)
print(json.dumps(dict(type="tool_start",name="read_file",summary="read_file: ornek.txt")))
print(json.dumps(dict(type="tool_end",name="read_file",elapsed_ms=7,is_error=False,output="Oku")))
for part in ["İle","til","di"]:
    print(json.dumps(dict(type="text",delta=part)))
print(json.dumps(dict(type="result",result="İletildi",is_error=False,outcome="done")))
