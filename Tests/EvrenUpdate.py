"""Offline transaction tests. Run /usr/bin/python3 -I -B Tests/EvrenUpdate.py."""
import hashlib
import json
import os
from contextlib import ExitStack
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import call, patch

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
import evren_compat as compat
import evren_update as update


def digest(data):
    return hashlib.sha256(data).hexdigest()


OLD, NEW = "sürüm1".encode(), "sürüm2".encode()
V1, V2 = "0.2.0-alpha.9.3", "0.2.0-alpha.9.4"
H1, H2 = digest(OLD), digest(NEW)
PACKAGE = digest(b"fictitious portable archive")
INSTALL = ["install", H1, V2, PACKAGE]


class EvrenUpdateTests(unittest.TestCase):
    @staticmethod
    def write(path, data):
        path.write_bytes(data)
        path.chmod(0o755)

    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        use = stack.enter_context
        self.home = Path(use(tempfile.TemporaryDirectory()))
        use(patch.dict(os.environ, {"HOME": str(self.home)}, clear=True))
        use(patch("socket.socket.connect", side_effect=AssertionError("No network in tests")))
        use(patch("subprocess.Popen", side_effect=AssertionError("No external executables")))
        use(patch.dict(compat.BASELINE, {H1: V1}, clear=True))
        self.latest = use(patch.object(update.evren_release, "latest",
                                       return_value={"version": V2, "digest": PACKAGE}))
        self.unpack = use(patch.object(update.evren_release, "unpack",
                                       side_effect=lambda _, path: self.write(path, NEW)))
        self.signature = use(patch.object(update, "verify_signature"))
        self.probe = use(patch.object(update, "probe"))
        self.updater = update.Updater(self.home)
        self.run_update = self.updater.perform
        self.exe = self.home / ".local/bin/evren"
        self.exe.parent.mkdir(parents=True, mode=0o700)
        self.write(self.exe, OLD)
        self.store = compat.directory(self.home)
        self.receipt = self.store / (H2 + ".json")
        self.backup = self.store / ("previous-" + H2)

    def assertOld(self):
        self.assertEqual(self.exe.read_bytes(), OLD)
        self.assertEqual(self.updater.identify(), (H1, V1))
        self.assertEqual(list(self.exe.parent.glob(".yorunge-*")), [])

    def test_status_and_check_leave_installation_alone(self):
        self.assertEqual(self.run_update(["status"]), dict(ok=True, present=True,
                         current=V1, previous="", fingerprint=H1))
        self.latest.assert_not_called()
        info = self.run_update(["check"])
        self.assertEqual((info["latest"], info["digest"], info["available"]), (V2, PACKAGE, True))
        self.assertFalse(self.store.exists())
        self.unpack.assert_not_called()
        self.signature.assert_not_called()
        self.probe.assert_not_called()
        self.assertOld()

    def test_install_certify_and_restore(self):
        probes = []

        def inspect(path, version):
            probes.append((path == self.exe, path.read_bytes(), self.exe.read_bytes(), version))

        self.probe.side_effect = inspect
        info = self.run_update(INSTALL)
        self.assertEqual((info["current"], info["previous"], info["fingerprint"]), (V2, V1, H2))
        self.assertFalse(info["available"])
        self.assertEqual(self.backup.read_bytes(), OLD)
        self.assertEqual(json.loads(self.receipt.read_text()),
                         {"sha256": H2, "version": V2, "protocol": compat.PROTOCOL})
        self.assertEqual(update.Updater(self.home).identify(), (H2, V2))
        self.assertEqual(probes, [(False, NEW, OLD, V2), (True, NEW, NEW, V2)])
        self.signature.assert_called_once()
        with self.assertRaises(ValueError):
            self.run_update(["restore", H2, "0.1.0"])
        self.assertEqual(self.exe.read_bytes(), NEW)
        info = self.run_update(["restore", H2, V1])
        self.assertEqual((info["current"], info["previous"]), (V1, ""))
        self.assertEqual(probes[2:], [(False, OLD, NEW, V1), (True, OLD, OLD, V1)])
        self.latest.assert_called_once()
        self.unpack.assert_called_once()
        self.assertOld()

    def test_stale_or_non_newer_release_rejected_before_unpack(self):
        for version, package in [(V2, digest(b"replacement")), ("0.3.0", PACKAGE), (V1, PACKAGE)]:
            with self.subTest(version=version, package=package):
                self.latest.return_value = dict(version=version, digest=package)
                args = ["install", H1, V1, PACKAGE] if version == V1 else INSTALL
                with self.assertRaises(ValueError):
                    self.run_update(args)
                self.assertOld()
        self.unpack.assert_not_called()
        self.probe.assert_not_called()

    def test_changed_or_absent_installation_rejected(self):
        self.write(self.exe, b"unrelated manual build")
        with self.assertRaises(ValueError):
            self.run_update(INSTALL)
        self.assertEqual(self.exe.read_bytes(), b"unrelated manual build")
        self.exe.unlink()
        self.assertFalse(self.run_update(["status"])["present"])
        with self.assertRaises(ValueError):
            self.run_update(INSTALL)
        self.latest.assert_not_called()
        self.assertFalse(self.exe.exists())

    def test_package_signature_and_preflight_failure(self):
        for stage in (self.unpack, self.signature, self.probe):
            with self.subTest(stage=stage):
                original = stage.side_effect
                stage.side_effect = ValueError("fixture refused")
                with self.assertRaises(ValueError):
                    self.run_update(INSTALL)
                stage.side_effect = original
                self.assertOld()
                self.assertFalse(self.backup.exists())
                self.assertFalse(self.receipt.exists())
        self.probe.assert_called_once()

    def test_candidate_changed_during_probe(self):
        self.probe.side_effect = lambda path, _: self.write(path, b"changed after staging")
        with self.assertRaises(ValueError):
            self.run_update(INSTALL)
        self.assertOld()

    def test_post_install_failure_restores_original(self):
        def check(path, _):
            if path == self.exe:
                self.assertEqual(path.read_bytes(), NEW)
                raise ValueError("failed installed compatibility test")

        self.probe.side_effect = check
        with self.assertRaisesRegex(ValueError, "otomatik"):
            self.run_update(INSTALL)
        self.assertEqual(self.probe.call_count, 2)
        self.assertFalse(self.receipt.exists())
        self.assertOld()

    def test_external_change_is_never_overwritten(self):
        for after_swap in (False, True):
            with self.subTest(after_swap=after_swap):
                self.write(self.exe, OLD)

                def intervening_change(path, _):
                    if (path == self.exe) == after_swap:
                        self.write(self.exe, b"external change")

                self.probe.side_effect = intervening_change
                with self.assertRaises(ValueError):
                    self.run_update(INSTALL)
                self.assertEqual(self.exe.read_bytes(), b"external change")

    def test_corrupt_backup_does_not_replace_working_cli(self):
        self.run_update(INSTALL)
        self.write(self.backup, b"other binary")
        self.assertEqual(self.run_update(["status"])["previous"], "")
        with self.assertRaises(ValueError):
            self.run_update(["restore", H2, V1])
        self.assertEqual(self.exe.read_bytes(), NEW)

    def test_manual_release_must_match_and_pass_probe(self):
        self.write(self.exe, NEW)
        self.assertEqual(self.updater.identify(), (H2, ""))
        self.probe.side_effect = ValueError("incompatible")
        with self.assertRaises(ValueError):
            self.run_update(["verify", H2])
        self.assertFalse(self.receipt.exists())
        self.probe.side_effect = None
        verified = self.run_update(["verify", H2])
        self.assertEqual(verified["current"], V2)
        self.assertEqual(self.probe.call_args_list, [call(self.exe, V2)] * 2)
        self.assertFalse(self.backup.exists())
        self.assertEqual(self.exe.read_bytes(), NEW)
        self.assertEqual(compat.recognized(self.home, H2), V2)
        self.latest.reset_mock()
        self.run_update(["verify", H2])
        self.latest.assert_not_called()

    def test_unknown_manual_binary_is_not_probed(self):
        unknown = b"unverified"
        self.write(self.exe, unknown)
        key = digest(unknown)
        for args in (["install", key, V2, PACKAGE], ["verify", key]):
            with self.assertRaises(ValueError):
                self.run_update(args)
        self.assertIsNone(compat.recognized(self.home, key))
        self.assertEqual(self.exe.read_bytes(), unknown)
        self.probe.assert_not_called()
        self.signature.assert_not_called()

    def test_receipts_require_matching_hash_protocol_version_and_permissions(self):
        self.run_update(INSTALL)
        valid = json.loads(self.receipt.read_text())
        for invalid in (dict(valid, sha256=H1), dict(valid, protocol=compat.PROTOCOL + 1),
                        dict(valid, version="not a release"), [], "not an object"):
            self.receipt.write_text(json.dumps(invalid))
            self.assertIsNone(compat.recognized(self.home, H2))
        self.receipt.write_text(json.dumps(valid))
        self.receipt.chmod(0o666)
        self.assertIsNone(compat.recognized(self.home, H2))

    def test_unsafe_cli_path_rejected(self):
        self.exe.chmod(0o777)
        with self.assertRaises(ValueError):
            self.run_update(INSTALL)
        real = self.home / "separate-file"
        self.exe.rename(real)
        real.chmod(0o755)
        self.exe.symlink_to(real)
        with self.assertRaises(ValueError):
            self.run_update(INSTALL)
        self.assertTrue(self.exe.is_symlink())
        self.assertEqual(real.read_bytes(), OLD)
        self.latest.assert_not_called()

    def test_second_updater_cannot_interrupt_transaction(self):
        with self.updater.transaction():
            with self.assertRaises(ValueError):
                update.Updater(self.home).perform(INSTALL)
        self.latest.assert_not_called()
        self.assertOld()


if __name__ == "__main__":
    unittest.main()
