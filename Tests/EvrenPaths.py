"""Regression tests for redundant project/ in the temporary CLI workspace."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
from evren_paths import normalize


class EVRENPaths(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve() / "project"
        self.root.mkdir()
        (self.root / "hesap_makinesi.html").touch()
        (self.root / "src").mkdir()
        (self.root / "src/örnek ad.txt").touch()

    def test_screenshot_paths(self):
        self.assertEqual(normalize(self.root, "list_dir", {"path": "project"}), {"path": "."})
        args = {"path": "project/hesap_makinesi.html", "limit": 24, "offset": 3}
        self.assertEqual(normalize(self.root, "read_file", args),
                         {"path": "hesap_makinesi.html", "limit": 24, "offset": 3})
        self.assertEqual(args["path"], "project/hesap_makinesi.html")

    def test_directory_and_file_scope(self):
        for tool, path, result in [
            ("list_dir", "./project/", "."), ("glob", "project/src/", "src"),
            ("grep", "project", "."), ("grep", "project/src/örnek ad.txt", "src/örnek ad.txt")
        ]:
            args = {"path": path, "pattern": "project/*", "glob": "project/**/*.txt"}
            self.assertEqual(normalize(self.root, tool, args), {**args, "path": result})

    def test_ambiguous_entry(self):
        child = self.root / "project"
        for create in (lambda: child.symlink_to("absent"), child.touch, child.mkdir):
            create()
            for tool, path in [("list_dir", "project"), ("read_file", "project/hesap_makinesi.html")]:
                args = {"path": path}
                self.assertIs(normalize(self.root, tool, args), args)
            child.unlink() if child.is_symlink() or child.is_file() else child.rmdir()

    def test_no_mutation_or_guess(self):
        for tool in ("write_file", "create_file", "edit_file", "run_command",
                     "mcp__yorunge__edit_file", "task", "unknown"):
            args = {"path": "project/hesap_makinesi.html"}
            self.assertIs(normalize(self.root, tool, args), args)
        for tool, path in [("read_file", "project"), ("list_dir", "project/hesap_makinesi.html"),
                           ("glob", "project/hesap_makinesi.html"), ("read_file", "project/src"),
                           ("read_file", "project/hesap_makinesi.html/")]:
            args = {"path": path}
            self.assertIs(normalize(self.root, tool, args), args)

    def test_unsafe_or_unresolved(self):
        (self.root / "link").symlink_to(self.root / "src")
        (self.root / "alias").symlink_to(self.root / "hesap_makinesi.html")
        (self.root / ".env").touch()
        for raw in [None, 42, [], "", ".", "hesap_makinesi.html", "project/absent.txt",
                    "project//src", "project/./src", "project/src/../src", "project/../project",
                    "project/link/örnek ad.txt", "project/alias", "project/.env", "project/\x00",
                    "project/\\src", "/project/src", str(self.root / "src"), "project2/src"]:
            args = {"path": raw}
            self.assertIs(normalize(self.root, "grep", args), args)


if __name__ == "__main__":
    unittest.main()
