"""Reproduce an exported debug projected rate locally, not its eligibility or accuracy."""
from __future__ import annotations

import argparse
import json
import math
import re
from fractions import Fraction
from pathlib import Path
from statistics import median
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
        return self.coded_bin(*preview_bin(point, self.upright))

    def coded_bin(self, x: int, y: int) -> tuple[int, int]:
        w, h = self.sample
        x, y = {0: (x, y), 90: (y, h - 1 - x), 180: (w - 1 - x, h - 1 - y),
                270: (w - 1 - y, x)}[self.rotation]
        left, top, cw, ch = self.crop
        return left + x * cw // w, top + y * ch // h



def has_geometry_fields(identity: dict) -> bool:
    require(isinstance(identity, dict), "Invalid preview identity")
    require(("geometry" in identity) == ("previewSize" in identity),
            "Incomplete preview geometry evidence")
    return "geometry" in identity


def optional_aspect(value: object) -> Fraction | None:
    return None if value is None else Fraction(*dimensions(value, 2, 1, 2**31 - 1))


def decoder_color_range(geometry: dict) -> str | None:
    value = geometry.get("decoderColorRange")
    require(value in (None, "unknown", "limited", "full"), "Invalid decoder color range")
    require(geometry["kind"] != "iosDecodedLumaV1" or value in (None, "limited"),
            "Invalid iOS decoder color range")
    return value


def renderer_color(geometry: dict) -> dict | None:
    color = geometry.get("rendererColor")
    if color is None:
        return None
    require(isinstance(color, dict) and set(color) == {"matrix", "matrixSource", "range"},
            "Invalid renderer color")
    decoder = decoder_color_range(geometry)
    require(geometry["kind"] == "androidDecodedLumaV1" and decoder is not None,
            "Invalid renderer color platform or missing decoder range")
    require(color["matrix"] in ("bt601", "bt709", "bt2020") and
            color["matrixSource"] in ("reported", "fallback"), "Invalid renderer color matrix")
    require(color["matrixSource"] != "fallback" or color["matrix"] == "bt601", "Invalid renderer fallback")
    require(color["range"] == ("full" if decoder == "full" else "limited"), "Invalid renderer range")
    return color


def raster_signature(identity: dict) -> tuple:
    size = dimensions(identity["previewSize"], 2, 1, 640)
    geom = identity["geometry"]
    if geom is None:
        return size, None
    require(isinstance(geom, dict), "Invalid preview geometry")
    grid = PreviewRaster(identity)
    return (size, geom["kind"], grid.decoded_size, grid.crop, grid.sample, grid.rotation,
            optional_aspect(geom["trackPixelAspect"]), optional_aspect(geom["decoderPixelAspect"]),
            decoder_color_range(geom), renderer_color(geom))


def compatible_geometry_evidence(report: dict) -> str:
    """Check the app's same-raster plan gate, not independent source geometry."""
    points = report["acceptedPoints"]
    require(isinstance(points, list) and len(points) <= MAX_POINTS, "Invalid point count")
    explicit = [point for point in points if has_geometry_fields(point)]
    if not explicit:
        return "notReported"
    calibration = report["calibration"]
    require(has_geometry_fields(calibration), "Missing calibration geometry evidence")
    expected = raster_signature(calibration)
    require(all(raster_signature(point) == expected for point in explicit),
            "Accepted preview geometry disagrees with calibration")
    if len(explicit) != len(points):
        return "partiallyReported"
    return "reportedUnmapped" if calibration["geometry"] is None else "reportedConsistent"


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


def preview_digest(frame: dict) -> str:
    digest = frame["previewPngSha256"]
    require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest) is not None,
            "Invalid preview identity digest")
    return digest


def calibration_axis(geometry: Geometry, calibration: dict) -> tuple[Fraction, Fraction, Fraction, Fraction]:
    a, b = (geometry.map(calibration[key]) for key in ("pointA", "pointB"))
    dx, dy = b[0] - a[0], b[1] - a[1]
    norm = dx * dx + dy * dy
    distance = rational(calibration["knownDistanceMetres"])
    require(norm > 0 and distance > 0, "Invalid calibration")
    return dx, dy, norm, distance


def project(calibration: dict, points: list[dict], *, perpendicular: bool = False) -> list[Fraction]:
    geometry = Geometry(calibration)
    dx, dy, norm, distance = calibration_axis(geometry, calibration)
    mapped = [geometry.map(point["previewPoint"]) for point in points]
    ox, oy = mapped[0]
    if perpendicular:
        dx, dy = -dy, dx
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


def ordered_accepted_times(points: list[dict]) -> list[Fraction]:
    require(isinstance(points, list) and 2 <= len(points) <= MAX_POINTS, "Invalid point count")
    times = [native_time(point) for point in points]
    keys = [point["timestampUs"] for point in points]
    require(all(a < b for a, b in zip(keys, keys[1:])), "Nonincreasing rounded accepted keys")
    return times


def retained_points(points: list[dict], quality: dict) -> list[dict]:
    ordered_accepted_times(points)
    keys = {point["timestampUs"] for point in points}
    excluded = quality["excludedTimesUs"]
    require(isinstance(excluded, list) and len(excluded) <= len(points), "Invalid exclusions")
    excluded_keys = [integer(key, 0, 2**63 - 1) for key in excluded]
    require(excluded_keys == sorted(set(excluded_keys)) and set(excluded_keys) <= keys,
            "Invalid excluded accepted keys")
    excluded_set = set(excluded_keys)
    retained = [point for point in points if point["timestampUs"] not in excluded_set]
    require(integer(quality["acceptedCount"], 0, MAX_POINTS) == len(points)
            and integer(quality["retainedCount"], 0, MAX_POINTS) == len(retained),
            "Contradictory retained counts")
    return retained


def retained_timing(points: list[dict], quality: dict) -> dict:
    fields = ("retainedSpanSeconds", "longestGapSeconds")
    if not any(field in quality for field in fields):
        return {}
    require(all(field in quality for field in fields), "Incomplete retained timing summary")
    times = [native_time(point) for point in points]
    span = times[-1] - times[0] if len(times) >= 2 else Fraction(0)
    longest = max((b - a for a, b in zip(times, times[1:])), default=Fraction(0))
    computed = dict(zip(fields, map(float, (span, longest))))
    for field, value in computed.items():
        require(rational(quality[field]) >= 0, f"Negative {field}")
        check_number(value, quality[field], field)
    return {"retainedTiming": computed}


def maximum_backtrack(values: list[Fraction]) -> Fraction:
    direction = -1 if values[-1] < values[0] else 1
    furthest = direction * values[0]
    maximum = Fraction(0)
    for value in values[1:]:
        progress = direction * value
        furthest = max(furthest, progress)
        maximum = max(maximum, furthest - progress)
    return maximum


def residual_rms(times: list[Fraction], positions: list[Fraction]) -> float:
    rate = slope(times, positions)
    intercept = (sum(positions) - rate * sum(times)) / len(times)
    squared = [(position - intercept - rate * time) ** 2
               for time, position in zip(times, positions)]
    return math.sqrt(sum(squared) / len(squared))


def shape_values(calibration: dict, points: list[dict]) -> dict[str, float]:
    projected = project(calibration, points)
    perpendicular = project(calibration, points, perpendicular=True)
    times = [native_time(point) for point in points]
    return {"maximumBacktrackMetres": float(maximum_backtrack(projected)),
            "perpendicularSpanMetres": float(max(perpendicular) - min(perpendicular)),
            "fitResidualMetres": residual_rms(times, projected)}


def retained_shape(report: dict, points: list[dict], quality: dict) -> dict:
    if "shape" not in quality:
        return {}
    shape = quality["shape"]
    if len(points) < 2:
        require(shape is None, "Retained shape requires at least two points")
        return {"retainedShape": None}
    require(isinstance(shape, dict), "Missing retained shape")
    computed = shape_values(report["calibration"], points)
    for field, value in computed.items():
        require(rational(shape[field]) >= 0, f"Negative {field}")
        check_number(value, shape[field], field)
    return {"retainedShape": computed}


def projected_sample_step(calibration: dict, *, perpendicular: bool = False) -> Fraction:
    geometry = Geometry(calibration)
    dx, dy, norm, distance = calibration_axis(geometry, calibration)
    sx = math.ceil(Fraction(geometry.crop[2], geometry.sample[0])) * geometry.aspect
    sy = math.ceil(Fraction(geometry.crop[3], geometry.sample[1]))
    if perpendicular:
        dx, dy = -dy, dx
    return (sx * abs(dx) + sy * abs(dy)) * distance / norm


def sample_step(report: dict, quality: dict) -> dict:
    field = "projectedSampleStepMetres"
    if field not in quality:
        return {}
    value = float(projected_sample_step(report["calibration"]))
    require(rational(quality[field]) > 0, "Nonpositive projectedSampleStepMetres")
    check_number(value, quality[field], field)
    return {field: value}


def filter_residuals(times: list[Fraction], positions: list[Fraction]) -> list[Fraction]:
    lag = (len(times) + 1) // 2
    slopes = [(positions[i + lag] - positions[i]) / (times[i + lag] - times[i])
              for i in range(len(times) - lag)]
    rate = median(slopes)
    offsets = [position - rate * time for time, position in zip(times, positions)]
    centre = median(offsets)
    return [abs(offset - centre) for offset in offsets]


def filter_membership(report: dict) -> tuple[list[int], list[int]]:
    points = report["acceptedPoints"]
    if len(points) < 6:
        return [], []
    calibration = report["calibration"]
    residuals = filter_residuals(ordered_accepted_times(points), project(calibration, points))
    tolerance = max(2 * projected_sample_step(calibration), Fraction(9, 2) * median(residuals))
    excluded = [p["timestampUs"] for p, residual in zip(points, residuals) if residual > tolerance]
    boundary = [p["timestampUs"] for p, residual in zip(points, residuals)
                if math.isclose(float(residual), float(tolerance), rel_tol=1e-8, abs_tol=1e-9)]
    return excluded, boundary


def retained_filter(report: dict, quality: dict) -> dict:
    if "projectedSampleStepMetres" not in quality:
        return {}
    excluded, boundary = filter_membership(report)
    declared = quality["excludedTimesUs"]
    require(set(excluded).symmetric_difference(declared) <= set(boundary),
            "Declared exclusions disagree with independently reproduced filter")
    status = "exactAgreement" if excluded == declared else "boundarySensitiveDisagreement"
    return {"retainedFilter": {"status": status, "excludedTimesUs": excluded,
                               "boundarySensitiveTimesUs": boundary}}


def neighbouring_samples(geometry: Geometry, point: list) -> list[Point]:
    geometry.map(point)
    x, y = map(float, point)
    return [geometry.map([x + dx, y + dy])
            for dy in (-1, 0, 1) for dx in (-1, 0, 1)
            if 0 <= x + dx < geometry.upright[0] and 0 <= y + dy < geometry.upright[1]]


def edited_axes(geometry: Geometry, calibration: dict) -> list[tuple[Fraction, Fraction, Fraction]]:
    starts = neighbouring_samples(geometry, calibration["pointA"])
    ends = neighbouring_samples(geometry, calibration["pointB"])
    vectors = [(b[0] - a[0], b[1] - a[1]) for a in starts for b in ends]
    return [(dx, dy, dx * dx + dy * dy) for dx, dy in vectors]


def endpoint_samples(report: dict, retained: list[dict], geometry: Geometry) -> tuple[list[Point], list[Point]] | None:
    points, window = report["acceptedPoints"], report["window"]
    require(points[0]["timestampUs"] == window["startUs"]
            and points[-1]["timestampUs"] == window["endUs"], "Grid scenario window mismatch")
    if len(retained) < 2 or retained[0] != points[0] or retained[-1] != points[-1]:
        return None
    return (neighbouring_samples(geometry, points[0]["previewPoint"]),
            neighbouring_samples(geometry, points[-1]["previewPoint"]))


def endpoint_range(axes: list[tuple[Fraction, Fraction, Fraction]], endpoints: tuple[list[Point], list[Point]],
                   distance: Fraction) -> list[float]:
    starts, ends = endpoints
    ranges = []
    for dx, dy, norm in axes:
        a = [x * dx + y * dy for x, y in starts]
        b = [x * dx + y * dy for x, y in ends]
        ranges.append(((min(b) - max(a)) * distance / norm,
                       (max(b) - min(a)) * distance / norm))
    return [float(min(r[0] for r in ranges)), float(max(r[1] for r in ranges))]


def grid_values(report: dict, retained: list[dict]) -> dict:
    calibration = report["calibration"]
    geometry = Geometry(calibration)
    _, _, norm, distance = calibration_axis(geometry, calibration)
    threshold = max(Fraction(40 ** 2), distance ** 2)
    require(norm >= threshold, "Invalid original grid calibration")
    axes = edited_axes(geometry, calibration)
    valid = [axis for axis in axes if axis[2] >= threshold]
    scales = [math.sqrt(norm / axis[2]) for axis in valid]
    endpoints = endpoint_samples(report, retained, geometry)
    return {"calibrationEdits": len(axes), "invalidCalibrationEdits": len(axes) - len(valid),
            "scaleFactorRange": [min(scales), max(scales)],
            "signedEndpointMetresRange": None if endpoints is None else endpoint_range(valid, endpoints, distance)}


def check_grid_range(field: str, computed: list[float] | None, reported: object) -> None:
    if computed is None:
        require(reported is None, f"Unexpected {field}")
        return
    require(isinstance(reported, list) and len(reported) == 2, f"Invalid {field}")
    require(rational(reported[0]) <= rational(reported[1]), f"Unordered {field}")
    for value, claim in zip(computed, reported):
        check_number(value, claim, field)


def grid_sensitivity(report: dict, points: list[dict], quality: dict) -> dict:
    field = "oneBinEditScenario"
    if field not in quality:
        return {}
    reported = quality[field]
    require(isinstance(reported, dict), "Invalid one-bin edit scenario")
    computed = grid_values(report, points)
    for key in ("calibrationEdits", "invalidCalibrationEdits"):
        require(integer(reported[key], 0, 81) == computed[key], f"Contradictory {key}")
    for key in ("scaleFactorRange", "signedEndpointMetresRange"):
        check_grid_range(key, computed[key], reported[key])
    return {field: computed}


def timing_quality_issues(report: dict, points: list[dict]) -> list[str]:
    # Match the current Dart SpeedEstimatorConfig and PreviewTemplateTracker gates.
    times = [native_time(point) for point in points]
    span = times[-1] - times[0] if len(times) >= 2 else Fraction(0)
    gap = max((b - a for a, b in zip(times, times[1:])), default=Fraction(0))
    accepted = report["acceptedPoints"]
    keeps = len(points) >= 2 and points[0] == accepted[0] and points[-1] == accepted[-1]
    return [issue for issue, has_issue in (
        ("tooFewRetained", len(points) < 4), ("tooShort", span < Fraction(3, 100)),
        ("boundaryRejected", not keeps), ("longGap", gap > Fraction(1, 10)))
            if has_issue]


def geometry_quality_checks(report: dict, points: list[dict], shape: dict | None
                            ) -> list[tuple[str, Fraction | float, Fraction, bool]]:
    calibration = report["calibration"]
    step = 2 * projected_sample_step(calibration)
    positions = project(calibration, points) if len(points) >= 2 else []
    displacement = abs(positions[-1] - positions[0]) if positions else Fraction(0)
    checks = [("insufficientDisplacement", displacement, step, displacement <= step)]
    if shape is not None:
        across = 2 * projected_sample_step(calibration, perpendicular=True)
        for issue, field, limit in (("directionReversal", "maximumBacktrackMetres", step),
                                   ("sidewaysDeviation", "perpendicularSpanMetres", across),
                                   ("highFitResidual", "fitResidualMetres", step)):
            checks.append((issue, shape[field], limit, shape[field] > float(limit)))
    return checks


def quality_issue_evidence(report: dict, points: list[dict], quality: dict, shape: dict) -> dict:
    fields = ("retainedSpanSeconds", "longestGapSeconds", "projectedSampleStepMetres", "shape")
    if not all(field in quality for field in fields):
        return {}
    issues = timing_quality_issues(report, points)
    checks = geometry_quality_checks(report, points, shape["retainedShape"])
    issues.extend(issue for issue, _, _, present in checks if present)
    boundary = [issue for issue, value, limit, _ in checks
                if math.isclose(float(value), float(limit), rel_tol=1e-8, abs_tol=1e-9)]
    return compare_quality_issues(quality["issues"], issues, boundary)


def compare_quality_issues(declared: list[str], issues: list[str], boundary: list[str]) -> dict:
    require(isinstance(declared, list) and all(isinstance(x, str) for x in declared),
            "Invalid declared quality issues")
    require(len(set(declared)) == len(declared), "Duplicate quality issues")
    difference = set(issues).symmetric_difference(declared)
    require(difference <= set(boundary), "Declared quality issues disagree with independent calculation")
    status = "exactAgreement" if not difference else "boundarySensitiveDisagreement"
    return {"qualityIssues": {"status": status, "issues": issues, "boundarySensitiveIssues": boundary}}


def retained_quality(report: dict, trajectory: dict) -> dict:
    quality = trajectory.get("quality")
    fields = ("retainedSpanSeconds", "longestGapSeconds", "shape",
              "projectedSampleStepMetres", "oneBinEditScenario")
    if quality is None or not any(field in quality for field in fields):
        return {}
    points = retained_points(report["acceptedPoints"], quality)
    shape = retained_shape(report, points, quality)
    return {**retained_timing(points, quality),
            **shape, **quality_issue_evidence(report, points, quality, shape),
            **sample_step(report, quality),
            **retained_filter(report, quality),
            **grid_sensitivity(report, points, quality)}


def check_available(report: dict, trajectory: dict, points: list[dict]) -> None:
    require(trajectory["preparationStatus"] == "prepared", "Unprepared trajectory")
    require(isinstance(points, list) and 2 <= len(points) <= MAX_POINTS, "Invalid point count")
    window = report["window"]
    start = integer(window["startUs"], 0, 2**63 - 1)
    end = integer(window["endUs"], 0, 2**63 - 1)
    require(start == points[0]["timestampUs"] and end == points[-1]["timestampUs"], "Window mismatch")
    quality = trajectory["quality"]
    require(all(integer(quality[key], 0, MAX_POINTS) == len(points) for key in
                ("acceptedCount", "candidateCount", "retainedCount")), "Incomplete point coverage")
    require(quality["excludedTimesUs"] == [] and quality["issues"] == [], "Quality exclusions")


def check_metadata_gate(report: dict) -> bool:
    if "videoMetadata" not in report:
        return False
    metadata = report["videoMetadata"]
    require(metadata["stableTimestampMetadata"] is True and metadata["likelyReencoded"] is False
            and metadata["localSourceStampPresent"] is True, "Available rate contradicts timing metadata")
    duration = integer(metadata["durationUs"], 1, 2**63 - 1)
    frames = [report["calibration"], *report["acceptedPoints"]]
    require(all(integer(frame["timestampUs"], 0, duration - 1) < duration for frame in frames),
            "Available rate contains frame outside reported duration")
    return True


def check_review_gate(report: dict) -> bool:
    window = report["window"]
    fields = ("nonacceptedPointCount", "unresolvedSampleCount")
    if not any(field in window for field in fields):
        return False
    require(all(field in window and integer(window[field], 0, MAX_POINTS) == 0 for field in fields),
            "Available rate contradicts review counts")
    return True


def rechecked_identity_count(report: dict) -> int:
    frames = [report["calibration"], *report["acceptedPoints"]]
    keys = {}
    for frame in frames:
        time = native_time(frame)
        digest = preview_digest(frame)
        key = frame["timestampUs"]
        identity = (time, digest)
        require(key not in keys or keys[key] == identity, "Conflicting rechecked frame identities")
        keys[key] = identity
    return len(keys)


def check_recheck_gate(report: dict) -> bool:
    if "recheckedUniquePreviews" not in report:
        return False
    count = integer(report["recheckedUniquePreviews"], 1, MAX_POINTS + 1)
    require(count == rechecked_identity_count(report), "Contradictory rechecked preview count")
    return True


def check_scene_gate(report: dict) -> bool:
    if "scene" not in report:
        return False
    scene = report["scene"]
    expected = rechecked_identity_count(report) - 1
    require(isinstance(scene, dict) and scene["status"] == "compared", "Available rate lacks compared scene")
    require(integer(scene["comparedFrames"], 0, MAX_POINTS) == expected
            and integer(scene["coherentFrames"], 0, MAX_POINTS) == expected
            and integer(scene["maximumChangedPatches"], 0, MAX_POINTS) == 0,
            "Available rate contradicts scene summary")
    require(dimensions(scene["largestShiftPreviewPixels"], 2, 0, 0) == (0, 0),
            "Available rate contradicts zero scene shift")
    return True


def scene_search_positions(size: int) -> list[int]:
    # Four reference centres per axis; patch radius 3 plus search radius 3.
    return [index for index in range(4) if 6 <= (2 * index + 1) * size // 8 < size - 6]


def check_scene_search_capacity(report: dict, reference_count: int) -> None:
    width, height = dimensions(report["calibration"]["previewSize"], 2, 1, 640)
    columns, rows = scene_search_positions(width), scene_search_positions(height)
    capacity = len(columns) * len(rows)
    quadrants = {(column // 2, row // 2) for column in columns for row in rows}
    require(min(width, height) >= 32 and capacity >= 6 and len(quadrants) >= 3
            and capacity * 3 >= reference_count * 2, "Scene search capacity cannot support coherent votes")


def check_scene_provenance(report: dict) -> bool:
    scene = report.get("scene")
    fields = ("referencePatchCount", "worstTimeUs", "largestShiftTimeUs")
    if scene is None or not any(field in scene for field in fields):
        return False
    require(all(field in scene for field in fields), "Incomplete scene provenance")
    count = integer(scene["referencePatchCount"], 6, 16)
    check_scene_search_capacity(report, count)
    require(scene["worstTimeUs"] is None, "Zero changed patches cannot identify a worst time")
    calibration_key = report["calibration"]["timestampUs"]
    first = next(p["timestampUs"] for p in report["acceptedPoints"] if p["timestampUs"] != calibration_key)
    require(integer(scene["largestShiftTimeUs"], 0, 2**63 - 1) == first,
            "Zero scene shifts must retain the first compared frame time")
    return True


def check_direction_gate(evidence: dict, rate: float) -> bool:
    if "oneBinEditScenario" not in evidence:
        return False
    scenario = evidence["oneBinEditScenario"]
    endpoints = scenario["signedEndpointMetresRange"]
    require(scenario["invalidCalibrationEdits"] == 0 and endpoints is not None,
            "Available rate contradicts direction evidence")
    lower, upper = endpoints
    require((lower > 0 and rate > 0) or (upper < 0 and rate < 0),
            "Available rate contradicts resolved direction")
    return True


def available_report_gates(report: dict, evidence: dict, rate: float) -> dict:
    checks = {"timingMetadata": check_metadata_gate(report),
              "reviewCounts": check_review_gate(report),
              "recheckedIdentities": check_recheck_gate(report),
              "sceneSummary": check_scene_gate(report),
              "sceneProvenance": check_scene_provenance(report),
              "directionScenario": check_direction_gate(evidence, rate)}
    if not any(checks.values()):
        return {}
    return {"availableReportGates": {key: "reportedConsistent" if checked else "notReported"
                                     for key, checked in checks.items()}}


def verify(report: dict) -> dict:
    trajectory = recorded_rate(report)
    geometry = {"previewGeometryEvidence": compatible_geometry_evidence(report)}
    if trajectory["rateStatus"] != "available":
        require(trajectory["debugSignedProjectedMetresPerSecond"] is None
                and trajectory["debugProjectedKph"] is None, "Withheld rate has numeric values")
        return {"status": "withheld", "rateStatus": trajectory["rateStatus"],
                **retained_quality(report, trajectory), **geometry}
    return {**verify_available(report, trajectory), **geometry}


def verify_available(report: dict, trajectory: dict) -> dict:
    points = report["acceptedPoints"]
    check_available(report, trajectory, points)
    rate = float(slope(ordered_accepted_times(points), project(report["calibration"], points)))
    kph = abs(rate) * 3.6
    check_number(rate, trajectory["debugSignedProjectedMetresPerSecond"])
    check_number(kph, trajectory["debugProjectedKph"])
    evidence = retained_quality(report, trajectory)
    return {"status": "mathReproduced", "signedMetresPerSecond": rate, "projectedKph": kph,
            **evidence, **available_report_gates(report, evidence, rate)}


def check_number(computed: float, reported: Any, field: str = "rate") -> None:
    require(math.isfinite(computed) and math.isclose(computed, float(rational(reported)),
            rel_tol=1e-8, abs_tol=1e-9), f"Reported {field} disagrees with independent calculation")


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
