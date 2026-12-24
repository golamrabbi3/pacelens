#!/usr/bin/env python3
"""Generate small local video/timestamp references; requires ffmpeg and ffprobe."""
import argparse
import json
import subprocess
from fractions import Fraction
from pathlib import Path


def run(*args):
    return subprocess.check_output(args, text=True)


def generate_clip(path, select_filter=None):
    command = ["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i",
               "testsrc2=size=320x180:rate=125:duration=0.3"]
    if select_filter:
        command += ["-vf", select_filter, "-fps_mode", "vfr"]
    command += ["-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p",
                "-g", "12", "-bf", "2", "-video_track_timescale", "125000", str(path)]
    run(*command)


def probe(path):
    data = json.loads(run("ffprobe", "-v", "error", "-select_streams", "v:0",
                          "-show_frames", "-show_streams", "-of", "json", str(path)))
    stream = data["streams"][0]
    scale = Fraction(stream["time_base"])
    times = [exact_microseconds(frame, scale) for frame in data["frames"]]
    if sorted(set(times)) != times or len(times) < 4:
        raise ValueError(f"Fixture has invalid presentation times: {path}")
    return {"width": stream["width"], "height": stream["height"],
            "rotation": next((s["rotation"] for s in stream.get("side_data_list", [])
                              if "rotation" in s), 0),
            "has_b_frames": stream["has_b_frames"], "presentation_us": times,
            "packet_presentation_us": packet_times(path, scale, times),
            "android_requests": expected_requests(times)}


def packet_times(path, scale, decoded_times):
    data = json.loads(run("ffprobe", "-v", "error", "-select_streams", "v:0",
                          "-show_packets", "-show_entries", "packet=pts",
                          "-of", "json", str(path)))
    times = [exact_microseconds(packet, scale) for packet in data["packets"]]
    if sorted(times) != decoded_times or times == decoded_times:
        raise ValueError(f"Fixture must have reordered packets matching decoded PTS: {path}")
    return times


def exact_microseconds(frame, scale):
    value = int(frame["pts"]) * scale * 1_000_000
    if value.denominator != 1:
        raise ValueError("Fixture timestamp must be an integral microsecond.")
    return int(value)


def expected_requests(times):
    targets = [times[0], times[1] + 1, times[len(times) // 2], times[-1] + 1]
    return [{"target_us": target, "expected_first_at_or_after_us":
             next((pts for pts in times if pts >= target), None)} for target in targets]


def generate(directory):
    directory.mkdir(parents=True, exist_ok=True)
    cfr, vfr, rotated = [directory / name for name in ("cfr.mp4", "vfr.mp4", "rotated.mp4")]
    generate_clip(cfr)
    generate_clip(vfr, "select='not(eq(mod(n,3),1))'")
    run("ffmpeg", "-v", "error", "-y", "-display_rotation", "90",
        "-i", str(cfr), "-c", "copy", str(rotated))
    manifest = {path.name: probe(path) for path in (cfr, vfr, rotated)}
    validate_manifest(manifest)
    (directory / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


def validate_manifest(manifest):
    for clip in manifest.values():
        if clip["has_b_frames"] < 1:
            raise ValueError("Fixture must exercise B-frame decoding.")
    if abs(manifest["rotated.mp4"]["rotation"]) != 90:
        raise ValueError("Fixture must carry a rotation matrix.")
    times = manifest["vfr.mp4"]["presentation_us"]
    gaps = [b - a for a, b in zip(times, times[1:])]
    if max(gaps) <= min(gaps) * 1.5:
        raise ValueError("Fixture must retain variable timestamp spacing.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    generate(parser.parse_args().directory)
