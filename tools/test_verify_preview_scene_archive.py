"""Synthetic USTAR fixtures and actual local PNG decoder, not device evidence."""
import io
import json
import shutil
import tarfile
import tempfile
import unittest
from pathlib import Path

from test_verify_preview_scene_pixels import textured, write_fixture
from verify_preview_scene_archive import BLOCK, MAX_FRAME_BYTES, ZERO, extract_members, verify_archive


def entry(name, data, kind=tarfile.REGTYPE, size=None):
    info = tarfile.TarInfo(name)
    info.type = kind
    info.size = len(data) if size is None else size
    return info.tobuf(format=tarfile.USTAR_FORMAT) + data + bytes((-len(data)) % BLOCK)


def archive(entries):
    return b"".join(entries) + ZERO * 2


class ArchiveTests(unittest.TestCase):
    def test_exact_members_and_bytes(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            data = archive([entry("report.json", b"{}"), entry("0.png", b"png")])
            seen = extract_members(io.BytesIO(data), directory)
            self.assertEqual(seen, {"report.json", "0.png"})
            self.assertEqual((directory / "0.png").read_bytes(), b"png")

    def test_rejects_unsafe_duplicate_and_nonregular_entries(self):
        first = entry("report.json", b"{}")
        for invalid in (entry("../0.png", b"x"), entry("report.json", b"x"),
                        entry("0.png", b"x", tarfile.SYMTYPE), entry("/0.png", b"x")):
            with tempfile.TemporaryDirectory() as tmp, self.subTest(invalid=invalid[:100]):
                with self.assertRaises(ValueError):
                    extract_members(io.BytesIO(archive([first, invalid])), Path(tmp))

    def test_rejects_bad_size_truncation_and_trailing_data(self):
        first = entry("report.json", b"{}")
        for data in (archive([first, entry("1.png", b"x", size=MAX_FRAME_BYTES + 1)]),
                     archive([first])[:-1], archive([first]) + b"x"):
            with tempfile.TemporaryDirectory() as tmp, self.assertRaises(ValueError):
                extract_members(io.BytesIO(data), Path(tmp))

    @unittest.skipUnless(shutil.which("ffmpeg"), "FFmpeg required")
    def test_archive_reproduces_scene_and_rejects_extra_member(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = write_fixture(directory, [textured()] * 4)
            entries = [entry("report.json", json.dumps(report).encode())]
            entries += [entry(p.name, p.read_bytes()) for p in sorted(directory.glob("*.png"))]
            path = directory / "bundle.tar"
            path.write_bytes(archive(entries))
            result = verify_archive(path)
            self.assertEqual(result["status"], "sceneMathReproduced")
            self.assertFalse(result["physicalValidation"])
            path.write_bytes(archive(entries + [entry("999.png", b"extra")]))
            with self.assertRaisesRegex(ValueError, "disagree with report"):
                verify_archive(path)


if __name__ == "__main__":
    unittest.main()
