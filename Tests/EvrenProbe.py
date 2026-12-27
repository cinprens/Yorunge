"""Run with /usr/bin/python3 -I Tests/EvrenProbe.py [expected-version]."""
import importlib.util
from pathlib import Path
import sys
import time
from unittest.mock import patch

sys.dont_write_bytecode = True
source = Path(__file__).resolve().parents[1] / "Sources/evren_probe.py"
sys.path.insert(0, str(source.parent))
spec = importlib.util.spec_from_file_location("evren_probe", source)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def rejected(exe, version, stage):
    try:
        module.probe(exe, version)
    except ValueError as error:
        assert stage in str(error)
        assert "private-marker" not in str(error) and str(exe) not in str(error)
    else:
        raise AssertionError("Incompatible EVREN accepted")


if __name__ == "__main__":
    version = sys.argv[1] if len(sys.argv) > 1 else "0.2.0-alpha.9.3"
    exe = Path.home() / ".local/bin/evren"
    start = time.monotonic()
    assert module.probe(exe, version) is None
    print("OK installed EVREN · isolated loopback, model selection, plan, agent, explore, MCP, SSE, stream-json · %.3fs" %
          (time.monotonic() - start))
    rejected(exe, "0.0.0-private-marker", "sürüm")
    rejected(exe, "invalid-private-marker", "korumalı")
    rejected(Path("/usr/bin/false"), version, "sürüm")

    # Exercise the actual command and API, then break only one contract at a time.
    run = module._run
    for flag, stage in [("--help", "komut seçenekleri"), ("--refresh", "yerel model"),
                        ("--output-format", "akışlı yanıt")]:
        def malformed(command, *args):
            value = run(command, *args)
            return "private-marker" if flag in command else value

        with patch.object(module, "_run", malformed):
            rejected(exe, version, stage)
    with patch.object(module.mcp, "flags", lambda schemas, **kw: ["--deny", module.mcp.PREFIX + "probe_echo"]):
        rejected(exe, version, "yardımcı ve MCP")
    print("OK rejected version mismatch, command failure, unsupported help, invalid catalog and invalid stream")
