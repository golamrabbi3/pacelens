"""Synthetic fixtures test arithmetic only, never physical tracking accuracy."""
import random
import unittest

from preview_reciprocal_patch import correlation, replay
from verify_preview_scene_pixels import Raster


def fixture(*centres):
    rng = random.Random(137)
    values = [rng.randrange(256) for _ in range(81)]
    pixels = bytearray(80 * 80)
    for x, y in centres:
        for row in range(9):
            start = (y - 4 + row)*80 + x - 4
            pixels[start:start+9] = bytes(values[row*9:row*9+9])
    return Raster(80, 80, bytes(pixels))


class ReciprocalPatchTest(unittest.TestCase):
    def test_translated_unique_patch(self):
        result = replay(fixture((30, 30)), fixture((37, 34)), 30, 30)
        self.assertIsNotNone(result)
        self.assertEqual(result.forward.peak[:2], (37, 34))
        self.assertEqual(result.reverse.peak[:2], (30, 30))
        self.assertEqual(result.forward.peak.score, 1)
        self.assertEqual(result.reverse.peak.score, 1)
        self.assertEqual(result.residual, 0)
        self.assertGreaterEqual(result.forward.margin, 0.08)
        self.assertGreaterEqual(result.reverse.margin, 0.08)

    def test_ambiguous_forward_and_reverse(self):
        one = fixture((30, 30))
        two = fixture((30, 30), (42, 30))
        self.assertIsNone(replay(one, two, 30, 30))
        self.assertIsNone(replay(two, one, 30, 30))

    def test_boundary_and_flat(self):
        self.assertIsNone(replay(fixture((30, 30)), fixture((54, 30)), 30, 30))
        self.assertIsNone(replay(fixture(), fixture((30, 30)), 30, 30))
        self.assertIsNone(replay(fixture((30, 30)), fixture(), 30, 30))

    def test_correlation_invariance_and_inversion(self):
        a = tuple(range(81))
        self.assertAlmostEqual(correlation(a, tuple(2*x+5 for x in a)), 1)
        self.assertAlmostEqual(correlation(a, tuple(255-x for x in a)), -1)
        self.assertIsNone(correlation(a, (7,)*81))
