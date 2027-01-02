"""Independent visual review state regressions; test observations are synthetic."""
import argparse
import json
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch
from types import SimpleNamespace

from author_preview_labels import author_labels
from export_preview_label_frames import export_bundle
from generate_frame_preview_fixtures import generate_clip
from preview_label_bundles import BundleFrame
from preview_label_review import ReviewSession, pixel_at
from review_preview_label_frames import prepare
from test_author_preview_labels import synthetic_bundle
from verify_preview_validation import native_time


def session():
    reference, frames = synthetic_bundle()
    sources = {index: BundleFrame(frame, Path(frame["file"])) for index, frame in frames.items()}
    return ReviewSession(reference, sources, "cricket", "fixture-target")


class ReviewTests(unittest.TestCase):
    def test_raw_pixel_edges_and_scroll_coordinates(self):
        size = (320, 180)
        self.assertEqual(pixel_at(0, 0, size), (0, 0))
        self.assertEqual(pixel_at(319.999, 179.999, size), (319, 179))
        self.assertEqual(pixel_at(140.5, 76.9, size), (140, 76))
        for point in ((-0.01, 0), (320, 0), (0, 180), (0, float("inf")), (float("nan"), 0)):
            self.assertIsNone(pixel_at(*point, size))

    def test_navigation_never_creates_observations_and_correction_is_local(self):
        review = session()
        self.assertEqual(review.document()["frames"], [])
        self.assertFalse(review.move(-1))
        review.mark("visible", (0, 0))
        self.assertTrue(review.move(2))
        self.assertEqual(review.index, 2)
        review.mark("ambiguous", None)
        self.assertTrue(review.move(-2))
        review.mark("visible", (319, 179))
        self.assertEqual(review.labels[0]["codedPoint"], [319, 179])
        self.assertEqual(review.labels[2]["visibility"], "ambiguous")
        review.clear()
        self.assertEqual([f["decodedIndex"] for f in review.document()["frames"]], [2])
        self.assertFalse(review.move(10))

    def test_invalid_labels_and_ambiguous_rounded_keys_preserve_prior_observation(self):
        review = session()
        review.mark("visible", (2, 3))
        for visibility, point in (("visible", (320, 0)), ("visible", None), ("notVisible", (0, 0))):
            with self.subTest(visibility=visibility), self.assertRaises(ValueError):
                review.mark(visibility, point)
        review.reference.rounded_counts[review.current.metadata["timestampUs"]] = 2
        with self.assertRaisesRegex(ValueError, "Ambiguous"):
            review.mark("ambiguous", None)
        self.assertEqual(review.labels[0]["codedPoint"], [2, 3])

    def test_invalid_target_and_no_empty_output(self):
        review = session()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "annotations.json"
            with self.assertRaises(ValueError):
                review.save(output)
            self.assertFalse(output.exists())
        with self.assertRaises(ValueError):
            ReviewSession(review.reference, review.sources, "unknown", "target")
        with self.assertRaises(ValueError):
            ReviewSession(review.reference, review.sources, "cricket", " ")

    def test_save_rechecks_images_and_keeps_existing_destination(self):
        review = session()
        review.mark("notVisible", None)
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "annotations.json"
            with patch("preview_label_review.verified_png_bytes", side_effect=ValueError("changed image")):
                with self.assertRaisesRegex(ValueError, "changed image"):
                    review.save(output)
            self.assertFalse(output.exists())
            with patch("preview_label_review.verified_png_bytes", return_value=b"fixture"):
                review.save(output)
                old = output.read_bytes()
                with self.assertRaises(FileExistsError):
                    review.save(output)
                self.assertEqual(output.read_bytes(), old)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_real_vfr_verified_pixels_and_authoring_round_trip(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, a, b = root / "clip.mp4", root / "a", root / "b"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            export_bundle(clip, a, 0, 2)
            export_bundle(clip, b, 3, 2)
            output = root / "annotations.json"
            review = prepare(argparse.Namespace(clip=clip, bundle=[b, a], profile="tennis", target_id="target"))
            self.assertEqual(review.indices, [0, 1, 3, 4])
            self.assertEqual(review.image(), review.current.path.read_bytes())
            review.mark("visible", (10, 11))
            review.move(2)
            review.mark("notVisible", None)
            review.save(output)
            authored = author_labels(clip, [a, b], output)
            self.assertEqual([native_time(f) for f in authored["frames"]],
                             [review.reference.times[i] for i in (0, 3)])
            self.assertEqual([f["codedPoint"] for f in authored["frames"]], [[10, 11], None])
            doc = json.loads(output.read_text())
            self.assertEqual(doc["profile"], "tennis")
            self.assertEqual(doc["targetId"], "target")
            self.assertEqual(doc["frames"][1]["frameSha256"], review.current.metadata["sha256"])
            review.current.path.write_bytes(b"changed")
            with self.assertRaises(ValueError):
                review.image()
            with self.assertRaises(ValueError):
                review.save(root / "changed.json")

    def test_view_click_uses_scrolled_canvas_coordinates_and_ignores_unavailable_image(self):
        try:
            from preview_label_review_window import ReviewWindow
        except ImportError as error:
            self.skipTest(f"Tk unavailable: {error}")
        window = object.__new__(ReviewWindow)
        window.session = session()
        window.canvas = Mock()
        window.canvas.canvasx.return_value = 108.5
        window.canvas.canvasy.return_value = 55.0
        window.mark = Mock()
        event = SimpleNamespace(x=8, y=5)
        window.ready = False
        window.clicked(event)
        window.mark.assert_not_called()
        window.ready = True
        window.clicked(event)
        window.mark.assert_called_once_with("visible", (108, 55))
        window.canvas.canvasx.return_value = 320
        window.clicked(event)
        self.assertEqual(window.mark.call_count, 1)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_tk_window_load_click_navigate_and_clear_when_display_available(self):
        try:
            import tkinter as tk
            from preview_label_review_window import ReviewWindow
        except ImportError as error:
            self.skipTest(f"Tk unavailable: {error}")
        try:
            widget_root = tk.Tk()
        except tk.TclError as error:
            self.skipTest(f"Tk graphical desktop unavailable: {error}")
        try:
            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                clip, bundle = root / "clip.mp4", root / "bundle"
                generate_clip(clip)
                export_bundle(clip, bundle, 0, 2)
                output = root / "annotations.json"
                review = prepare(argparse.Namespace(clip=clip, bundle=[bundle], profile="cricket",
                                                    target_id="fixture-target"))
                window = ReviewWindow(widget_root, review, output)
                widget_root.update()
                self.assertTrue(window.ready)
                self.assertEqual((window.image.width(), window.image.height()), (320, 180))
                window.canvas.event_generate("<Button-1>", x=int(10 - window.canvas.canvasx(0)),
                                             y=int(10 - window.canvas.canvasy(0)))
                widget_root.update()
                self.assertEqual(review.labels[0]["codedPoint"], [10, 10])
                window.navigate(1)
                self.assertIsNone(review.labels.get(1))
                window.mark("ambiguous")
                window.clear_label()
                self.assertIsNone(review.labels.get(1))
        finally:
            widget_root.destroy()


if __name__ == "__main__":
    unittest.main()
