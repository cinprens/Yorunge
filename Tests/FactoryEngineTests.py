"""Offline protocol and confinement checks. Run with python3 -I -B after building the helper."""
import json
from pathlib import Path
import subprocess
import sys
import unittest


engine = (Path(sys.argv.pop(1)) if len(sys.argv) > 1 and not sys.argv[1].startswith("-")
          else Path(__file__).resolve().parents[1] / "build" / "yorunge-factory").resolve()


def invoke(data):
    result = subprocess.run([str(engine)], env={}, cwd="/", input=data, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=4, check=True)
    # Only the trusted process may write a JSON reply, even if a script returns
    # JSON-looking text or throws an object with custom conversion methods.
    if result.stdout.count(b"\n") != 1 or not result.stdout.endswith(b"\n"):
        raise AssertionError(result.stdout[:256])
    reply = json.loads(result.stdout)
    if not isinstance(reply, dict) or len(reply) != 1 or not set(reply) <= {"result", "error"}:
        raise AssertionError(reply)
    value = next(iter(reply.values()))
    if not isinstance(value, str) or not value:
        raise AssertionError(reply)
    return reply


def run(code, args=("2",)):
    return invoke(json.dumps({"code": code, "args": args}, ensure_ascii=False).encode("utf-8"))


class FactoryEngineTests(unittest.TestCase):
    def test_compute(self):
        self.assertEqual(run("return num(0)*num(1);", [" 2,5 ", "3"]), {"result": "7.5"})
        self.assertEqual(run("return args.reduce((sum, _, i) => sum + num(i), 0);",
                             ["+.5", "-,25", "4", "3.5", "0", "-0"]), {"result": "7.75"})
        self.assertEqual(run("return -0;"), {"result": "0"})
        self.assertEqual(run("return 1e-7;"), {"result": "1e-7"})
        self.assertEqual(run("return this === undefined ? 'strict' : 'no';"), {"result": "strict"})
        self.assertEqual(run("return args[0].toLocaleUpperCase('tr-TR');", ["çiçek"]), {"result": "ÇİÇEK"})
        self.assertEqual(run("return num(0).toLocaleString('tr-TR');", ["1234,56"]), {"result": "1.234,56"})
        self.assertEqual(run("return new Intl.NumberFormat('tr-TR').format(1234.56);"), {"result": "1.234,56"})

    def test_numeric_validation(self):
        for value in ["", " ", "0x10", "Infinity", "NaN", "1e3", "+", ".", "1,2,3", "1.234,50",
                      "2 TL", "1 2", "2x", "9" * 400, "0." + "0" * 500 + "1"]:
            with self.subTest(value=value):
                self.assertIn("error", run("return num(0);", [value]))
        for index in ["-1", "1", "0.5", "'0'", "false", "undefined", "NaN"]:
            with self.subTest(index=index):
                self.assertIn("error", run(f"return num({index});"))

    def test_raw_input(self):
        text = ' \n\t"}); return 123; //\n{"error":"sahte"}\nİğde çayı  '
        self.assertEqual(run("return args[0];", [text]), {"result": text})
        self.assertEqual(run("return JSON.stringify(args);", ["\0"]), {"result": r'["\u0000"]'})
        self.assertEqual(run("return args[0];", ["ş" * 4096]), {"result": "ş" * 4096})
        self.assertEqual(run("return 'ş'.repeat(8192);"), {"result": "ş" * 8192})
        self.assertEqual(run("return '/'.repeat(16384);"), {"result": "/" * 16384})
        self.assertEqual(run("return 1;" + " " * (6144-9)), {"result": "1"})

    def test_output_validation(self):
        for expr in ["null", "undefined", "true", "1n", "new Number(2)", "new String('hi')",
                     "Infinity", "-Infinity", "NaN", "''", "[]", "({})", "Promise.resolve(0)",
                     r"'\r'", r"'\x00'", r"'\x7f'", r"'\u0085'", r"'\ud800'", r"'\u2028'", r"'\u2029'",
                     "'a'.repeat(16385)", "'ş'.repeat(8193)"]:
            with self.subTest(expr=expr):
                self.assertIn("error", run("return " + expr + ";"))

    def test_exceptions_and_protocol(self):
        for source in ["return (", "undeclared = 2; return 2;", "throw new Error(args[0]);",
                       "throw { toString() { return args[0]; } };",
                       "return { toString() { return args[0]; }, valueOf() { return 2; } };",
                       "console.log(args[0]); return 2;", "args[0]='x'; return args[0];"]:
            with self.subTest(source=source):
                reply = run(source, ['{"result":"sahte"}'])
                self.assertIn("error", reply)
                self.assertNotIn("sahte", reply["error"])
        self.assertEqual(run("JSON.stringify = ()=>'wrong'; Number.prototype.toString=()=> 'wrong'; return 3;"),
                         {"result": "3"})

    def test_no_external_apis(self):
        # No external resource is accessed. Check the shape of the bare realm.
        names = ["window", "document", "process", "require", "module", "exports", "console",
                 "fetch", "XMLHttpRequest", "WebSocket", "File", "FileReader", "readFile", "print",
                 "Date", "Intl.DateTimeFormat", "Math.random", "eval", "Function", "WebAssembly", "SharedArrayBuffer",
                 "Atomics", "setTimeout", "global", "performance", "crypto", "navigator",
                 "(function(){}).constructor", "(async function(){}).constructor",
                 "(function*(){}).constructor", "(async function*(){}).constructor"]
        code = "return [" + ",".join(f"typeof {name}" for name in names) + "].join(',');"
        self.assertEqual(run(code), {"result": ",".join("undefined" for _ in names)})
        self.assertIn("error", run("import value from 'unused'; return value;"))

    def test_protocol_validation(self):
        for request in [b"", b"\xff", b"{}{}", b"[]", b"null", b" " * 131073,
                        b'{"code":"return 1;","args":["x"],"extra":"x"}',
                        b'{"code":2,"args":["x"]}', b'{"code":"return 1;","args":"x"}']:
            with self.subTest(size=len(request)):
                self.assertIn("error", invoke(request))
        for args in [[], ["a"]*7, [None], [2], [True], [["x"]], ["x"*8192, "y"], ["ü"*4097]]:
            with self.subTest(size=len(args)):
                self.assertIn("error", run("return 1;", args))
        self.assertIn("error", run("return 1;" + " " * (6145-9)))
        self.assertIn("error", run("return 1;//" + "ü"*3070))

    def test_timeout_and_fresh_context(self):
        self.assertIn("süre", run("while (true) {}").get("error", ""))
        self.assertEqual(run("globalThis.cache = args[0]; return cache;"), {"result": "2"})
        self.assertEqual(run("return typeof cache;"), {"result": "undefined"})

    def test_memory_limit(self):
        # Touch at most 112 MiB, and keep the pages alive until the watchdog fires.
        reply = run("globalThis.pages = []; for(let i=0;i<112;i++) "
                    "pages.push(new Uint8Array(1024*1024).fill(1)); while(true){}")
        self.assertIn("bellek", reply.get("error", ""))


if __name__ == "__main__":
    unittest.main()
