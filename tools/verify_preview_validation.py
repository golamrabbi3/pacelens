"""Reproduce an exported debug projected rate locally, not its eligibility or accuracy."""
import argparse
import json
import math
import re
from fractions import Fraction
from pathlib import Path
from typing import Any

MAX_BYTES = 1024 * 1024
MAX_POINTS = 1000
Point = tuple[Fraction, Fraction]


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def integer(value: Any, low: int, high: int) -> int:
    require(type(value) is int and low <= value <= high, "Invalid integer")
    return value


def rational(value: Any) -> Fraction:
    require(type(value) in (int, float) and math.isfinite(value), "Invalid number")
    return Fraction(value)


def dimensions(value: Any, count: int, low: int, high: int) -> tuple[int, ...]:
    require(isinstance(value, list) and len(value) == count, "Invalid dimensions")
    values = tuple(rational(v) for v in value)
    require(all(v.denominator == 1 for v in values), "Nonintegral dimensions")
    return tuple(integer(v.numerator, low, high) for v in values)


def aspect_ratio(geometry: dict) -> Fraction:
    track = dimensions(geometry["trackPixelAspect"], 2, 1, 2**31 - 1)
    decoder = dimensions(geometry["decoderPixelAspect"], 2, 1, 2**31 - 1)
    ratio = Fraction(*track)
    require(ratio == Fraction(*decoder), "Conflicting pixel aspect")
    return ratio


def preview_bin(point: list, size: tuple[int, ...]) -> tuple[int, int]:
    require(isinstance(point, list) and len(point) == 2, "Invalid point")
    x, y = (math.floor(rational(v)) for v in point)
    require(0 <= x < size[0] and 0 <= y < size[1], "Point outside preview")
    return x, y


class PreviewRaster:
    """Discrete raw decoded-pixel mapping; independent of optical aspect."""

    def __init__(self, preview: dict):
        geom = preview["geometry"]
        self.crop = dimensions(geom["cropLTWH"], 4, 0, 4096)
        self.sample = dimensions(geom["sampleSize"], 2, 1, 640)
        self.rotation = integer(geom["rotationDegrees"], 0, 270)
        require(self.rotation in (0, 90, 180, 270), "Invalid rotation")
        self.upright = self.sample[::-1] if self.rotation in (90, 270) else self.sample
        require(dimensions(preview["previewSize"], 2, 1, 640) == self.upright,
                "Preview size mismatch")
        self.validate_crop(geom)

    def validate_crop(self, geom: dict) -> None:
        self.decoded_size = dimensions(geom["decodedSize"], 2, 1, 4096)
        width, height = self.decoded_size
        left, top, cw, ch = self.crop
        require(cw > 0 and ch > 0 and left + cw <= width and top + ch <= height,
                "Invalid crop")
        require(geom["kind"] in ("androidDecodedLumaV1", "iosDecodedLumaV1"),
                "Unsupported geometry")
        if geom["kind"] == "iosDecodedLumaV1":
            require(self.crop == (0, 0, width, height), "Invalid iOS crop")
        scale = min(Fraction(1), Fraction(640, max(cw, ch)))
        expected = tuple(max(1, math.floor(d * scale + Fraction(1, 2))) for d in (cw, ch))
        require(self.sample == expected, "Sample size mismatch")

    def coded_pixel(self, point: list) -> tuple[int, int]:
        x, y = preview_bin(point, self.upright)
        w, h = self.sample
        x, y = {0: (x, y), 90: (y, h - 1 - x), 180: (w - 1 - x, h - 1 - y),
                270: (w - 1 - y, x)}[self.rotation]
        left, top, cw, ch = self.crop
        return left + x * cw // w, top + y * ch // h


class Geometry(PreviewRaster):
    """Projected-rate geometry additionally requires agreed reported aspect."""

    def __init__(self, calibration: dict):
        super().__init__(calibration)
        self.aspect = aspect_ratio(calibration["geometry"])

    def map(self, point: list) -> Point:
        x, y = self.coded_pixel(point)
        return Fraction(x) * self.aspect, Fraction(y)


def coded_pixel(geometry: PreviewRaster, point: list) -> tuple[int, int]:
    return geometry.coded_pixel(point)


def native_time(point: dict) -> Fraction:
    raw = point["nativePts"]
    require(isinstance(raw, list) and len(raw) == 2, "Missing native PTS")
    value, scale = raw
    require(isinstance(value, str) and re.fullmatch(r"[0-9]{1,19}", value) is not None,
            "Invalid native PTS value")
    pts = Fraction(integer(int(value), 0, 2**63 - 1), integer(scale, 1, 2**31 - 1))
    rounded = integer(point["timestampUs"], 0, 2**63 - 1)
    require(math.floor(pts * 1000000 + Fraction(1, 2)) == rounded, "PTS/key mismatch")
    return pts


def project(calibration: dict, points: list[dict]) -> list[Fraction]:
    geometry = Geometry(calibration)
    a, b = (geometry.map(calibration[key]) for key in ("pointA", "pointB"))
    dx, dy = b[0] - a[0], b[1] - a[1]
    norm = dx * dx + dy * dy
    distance = rational(calibration["knownDistanceMetres"])
    require(norm > 0 and distance > 0, "Invalid calibration")
    mapped = [geometry.map(point["previewPoint"]) for point in points]
    ox, oy = mapped[0]
    return [((x - ox) * dx + (y - oy) * dy) * distance / norm for x, y in mapped]


def slope(times: list[Fraction], positions: list[Fraction]) -> Fraction:
    require(all(a < b for a, b in zip(times, times[1:])), "Nonincreasing native PTS")
    x_mean = sum(times) / len(times)
    y_mean = sum(positions) / len(positions)
    dx = [t - x_mean for t in times]
    dy = [p - y_mean for p in positions]
    return sum(x * y for x, y in zip(dx, dy)) / sum(x * x for x in dx)


def recorded_rate(report: dict) -> dict:
    require(type(report["schemaVersion"]) is int and report["schemaVersion"] == 1
            and report["reportType"] == "debugPreviewValidation", "Unsupported report")
    require(report["experimental"] is True and report["physicalValidation"] is False,
            "Not an experimental report")
    return report["trajectory"]


def check_available(report: dict, trajectory: dict, points: list[dict]) -> None:
    require(trajectory["preparationStatus"] == "prepared", "Unprepared trajectory")
    require(isinstance(points, list) and 2 <= len(points) <= MAX_POINTS, "Invalid point count")
    window = report["window"]
    require(window["startUs"] == points[0]["timestampUs"]
            and window["endUs"] == points[-1]["timestampUs"], "Window mismatch")
    quality = trajectory["quality"]
    require(all(quality[key] == len(points) for key in
                ("acceptedCount", "candidateCount", "retainedCount")), "Incomplete point coverage")
    require(quality["excludedTimesUs"] == [] and quality["issues"] == [], "Quality exclusions")


def verify(report: dict) -> dict:
    trajectory = recorded_rate(report)
    if trajectory["rateStatus"] != "available":
        require(trajectory["debugSignedProjectedMetresPerSecond"] is None
                and trajectory["debugProjectedKph"] is None, "Withheld rate has numeric values")
        return {"status": "withheld", "rateStatus": trajectory["rateStatus"]}
    points = report["acceptedPoints"]
    check_available(report, trajectory, points)
    rate = float(slope([native_time(p) for p in points], project(report["calibration"], points)))
    kph = abs(rate) * 3.6
    check_number(rate, trajectory["debugSignedProjectedMetresPerSecond"])
    check_number(kph, trajectory["debugProjectedKph"])
    return {"status": "mathReproduced", "signedMetresPerSecond": rate, "projectedKph": kph}


def check_number(computed: float, reported: Any) -> None:
    require(math.isfinite(computed) and math.isclose(computed, float(rational(reported)),
            rel_tol=1e-8, abs_tol=1e-9), "Reported rate disagrees with independent calculation")


def load_report(path: Path) -> dict:
    with path.open("rb") as source:
        data = source.read(MAX_BYTES + 1)
    require(len(data) <= MAX_BYTES, "Report exceeds 1 MiB")
    return json.loads(data)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    try:
        result = verify(load_report(args.report))
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        parser.exit(1, f"Invalid report: {error}\n")
    print(json.dumps({**result, "physicalValidation": False}, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
