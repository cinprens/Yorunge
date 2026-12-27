"""Local fixtures only. Never mount a volume or change the real queue."""
from contextlib import redirect_stderr
from io import BytesIO, StringIO
from pathlib import Path
import importlib.util
import plistlib
import tempfile
import threading
import unittest
from unittest import mock
import zipfile

spec = importlib.util.spec_from_file_location("archive_build", Path(__file__).resolve().parents[1] / "archive_build.py")
archive = importlib.util.module_from_spec(spec)
spec.loader.exec_module(archive)


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        temp = Path(root.name)
        self.volume = temp / "Backup"
        self.queue = temp / "build/.arsiv-kuyrugu"
        self.queue.mkdir(parents=True)
        self.dest = self.volume / "Backup/Archives/Yörünge/Derlemeler"
        self.dest.parent.mkdir(parents=True)
        for patch in (
            mock.patch.object(archive, "QUEUE", self.queue),
            mock.patch.object(archive, "VOLUME_UUID", "test-volume"),
            mock.patch.object(archive, "VOLUME", self.volume),
            mock.patch.object(Path, "is_mount", return_value=True),
            mock.patch.object(archive.subprocess, "check_output", side_effect=lambda *a, **k: plistlib.dumps(self.info)),
            redirect_stderr(StringIO()),
        ):
            patch.__enter__()
            self.addCleanup(patch.__exit__, None, None, None)
        self.info = dict(VolumeUUID=archive.VOLUME_UUID, MountPoint=str(self.volume))
        self.data = b"Yorunge test"
        sha = archive.hashlib.sha256(self.data).hexdigest()
        self.package = self.queue / f"Yorunge-1.0-b1-20261226-000001-{sha}.zip"
        self.package.write_bytes(self.data)
        self.final = self.dest / self.package.name

    def test_offline_and_wrong_disk_then_retry(self):
        with mock.patch.object(Path, "is_mount", return_value=False):
            self.assertFalse(archive.run())
        self.info["VolumeUUID"] = "other"
        self.assertFalse(archive.run())
        self.assertEqual(self.package.read_bytes(), self.data)
        self.assertFalse(self.dest.exists())
        self.info["VolumeUUID"] = archive.VOLUME_UUID
        self.assertTrue(archive.run())
        self.assertEqual(self.final.read_bytes(), self.data)
        self.assertFalse(self.package.exists())
        self.assertTrue(archive.run())

    def test_no_overwrite_or_duplicate(self):
        self.dest.mkdir()
        self.final.write_bytes(b"other")
        self.assertFalse(archive.run())
        self.assertEqual(self.final.read_bytes(), b"other")
        self.assertTrue(self.package.exists())
        self.final.write_bytes(self.data)
        self.assertTrue(archive.run())
        self.assertFalse(self.package.exists())
        self.assertEqual(list(self.dest.glob("*.zip")), [self.final])

    def test_mount_event_drains_queue(self):
        # Trigger a real macOS directory event using only the temporary fixture.
        ready = self.volume.parent / "attached"
        mount = threading.Timer(0.2, ready.touch)
        with mock.patch.object(Path, "is_mount", side_effect=ready.exists):
            mount.start()
            try:
                archive.wait_for_volume(seconds=4)
            finally:
                mount.join()
        self.assertEqual(self.final.read_bytes(), self.data)
        self.assertFalse(self.package.exists())

    def test_distinguish_repackaging_from_a_changed_build(self):
        self.package.unlink()
        for day, data, count in [(1, b"app", 1), (2, b"app", 1), (3, b"new", 2)]:
            stream = BytesIO()
            with zipfile.ZipFile(stream, "w") as archive_file:
                entry = zipfile.ZipInfo("Yorunge.app/main", (2026, 12, day, 0, 0, 0))
                archive_file.writestr(entry, data)
            sha = archive.hashlib.sha256(stream.getvalue()).hexdigest()
            path = self.queue / f"Yorunge-1.0-b1-2026120{day}-000001-{sha}.zip"
            path.write_bytes(stream.getvalue())
            self.assertTrue(archive.run())
            self.assertFalse(path.exists())
            self.assertEqual(len(list(self.dest.glob("*.zip"))), count)

    def test_write_failure_and_corruption(self):
        with mock.patch.object(archive.shutil, "copyfileobj", side_effect=OSError("disk full")):
            self.assertFalse(archive.run())
        self.assertEqual(self.package.read_bytes(), self.data)
        self.assertEqual(list(self.dest.iterdir()), [])
        self.package.write_bytes(b"broken")
        self.assertFalse(archive.run())
        self.assertTrue(self.package.exists())
        self.assertFalse(self.final.exists())

    def test_reject_links_and_ignore_unrelated_files(self):
        other = self.queue / "private.zip"
        other.write_bytes(self.data)
        self.dest.symlink_to(self.queue, target_is_directory=True)
        self.assertFalse(archive.run())
        self.dest.unlink()
        self.package.unlink()
        self.package.symlink_to(other)
        self.assertFalse(archive.run())
        self.assertTrue(self.package.is_symlink())
        self.assertEqual(other.read_bytes(), self.data)
        self.assertFalse(self.final.exists())


if __name__ == "__main__":
    unittest.main()
