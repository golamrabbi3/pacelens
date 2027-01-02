# PaceLens Feature Inventory

This document describes the features currently implemented in this repository. It is based on the app routes, screens, domain services, native platform channels, and tests in this checkout.

## Product Scope

PaceLens is a local-first Flutter MVP for experimental speed measurement from mobile camera input. It currently supports a live calibrated guide-line test, imported-video timestamp inspection, and a synthetic manual analysis workflow. It does not use cloud APIs, accounts, analytics SDKs, or video upload behavior.

Results are experimental estimates, not certified radar measurements.

## App Navigation

Routes are defined in `lib/app/router.dart`:

| Route | Screen | Purpose |
| --- | --- | --- |
| `/` | `HomeScreen` | Entry point, safety warning, live/import/history/setup actions. |
| `/setup` | `CameraSetupScreen` | Capture guidance and native 60 FPS camera profile query. |
| `/record` | `RecordingScreen` | Live local speed test with calibrated guide lines and AR-depth mode gate. |
| `/import` | `VideoImportScreen` | Local video picker and native timestamp inspection. |
| `/preview` | `FramePreviewScreen` | Draft local selected-frame preview, session calibration, manual object point annotation and review. |
| `/calibration` | `CalibrationScreen` | Manual side-on linear calibration for the synthetic debug model. |
| `/ball-selection` | `BallSelectionScreen` | Initial ball point review for the loaded fixture. |
| `/tracking` | `TrackingCorrectionScreen` | Manual trajectory correction and point filtering. |
| `/results` | `ResultsScreen` | Speed estimate, confidence, warnings, and save action. |
| `/replay` | `ReplayScreen` | Annotated trajectory replay over tracked observations. |
| `/history` | `HistoryScreen` | Local saved analysis and separate draft live-result pages, detail and analysis JSON report. |

## Home and Setup

`HomeScreen` exposes:

- Measure moving object: opens the setup and live recording flow.
- Analyse existing video: opens local video import.
- Previous results: opens Drift-backed saved results.
- Setup guide: opens the camera setup checklist.
- Synthetic debug analysis: debug-build-only entry into the synthetic fixture.

An app-wide version badge is rendered over every route. It reads the installed version/build from the platform package metadata generated from `pubspec.yaml`. In release builds, the same app chrome checks Google Play or the Apple App Store for a newer version and turns the badge into an update action when the store reports one.

`CameraSetupScreen` shows fixed-camera setup guidance and calls `HighSpeedCameraPlatform.getSupportedProfiles()` through Riverpod. The native capability query reports back-camera 60 FPS or higher profiles and does not silently fall back below 60 FPS.

## Live Speed Test

`RecordingScreen` is a local live estimate surface. It uses the Flutter `camera` plugin for a back-camera preview and image stream. The screen does not save video.

The default mode is calibrated guide-line measurement:

- The user enters the real distance between two on-screen guide lines. The draft overlay and camera preview now share the same clipped, aspect-fitted viewport, including camera aspect/orientation updates; the AR-depth placeholder has no guide overlay. This corrects widget letterboxing only, not native stream-coordinate mapping.
- A draft camera geometry fence rejects unavailable preview geometry at start and stops a live guide crossing if the controller reports a device/preview orientation change, preview raster size change or invalid preview state. It latches the first change, discards the pending motion/crossing history and detaches on completion, stop, failure or disposal. Controller state is not frame-associated orientation or optical proof.
- Camera focus and exposure are locked when supported by the device.
- Frames are sampled to a compact luma grid. Draft sampling validates YUV420 first-plane or packed BGRA8888 row/pixel stride and the complete active raster before reading, bounds each grid side to 320 samples, rejects unsupported or truncated layouts rather than substituting black pixels, and breaks continuity across encoding changes. Actual device layout/range verification remains pending.
- Draft `LiveMotionTracker` detects a single qualifying eight-connected changed region between consecutive frames using a bounded Dart mask and shared region scanner. Multiple qualifying regions (including separated appearance/disappearance ghosts) return no observation, resetting live guide continuity. This conservatively reduces ambiguous results but can reject fast motion; it is not object identity. No per-frame OpenCV matrix allocation.
- `LiveSpeedDetector` detects left-to-right or right-to-left guide crossings.
- Speed is reported in km/h and mph after a valid crossing, with a draft evidence card for the retained completed observation summary.
- Typed detector/pipeline outcomes distinguish first-frame priming, invalid/unsupported raster or timing, discontinuity, no qualifying region and competing regions. A measured broad change uses the existing coverage rejection even when no centroid can be selected; rejected outcomes reset crossing state and clear the motion marker. Frame-processing exceptions stop the test without overwriting the failure message with waiting status. No new sensor or identity claim.

The recording screen also exposes an AR-depth mode selector. The Dart-side `ArDepthPlatform`, `ArDepthMotionSample`, and `ArDepthSpeedEstimator` contracts exist and are tested, but native AR-depth sampling is not implemented. Android and iOS currently return unsupported AR-depth capability responses and unsupported start-session errors.

## Native Camera Capability Channels

`lib/core/platform/high_speed_camera_platform.dart` defines the high-speed camera interface.

Android implementation:

- File: `android/app/src/main/kotlin/com/w3artists/pacelens/MainActivity.kt`
- Uses Camera2.
- Enumerates advertised back-camera constrained high-speed size/range pairs and standard MediaRecorder output sizes with a compatible reported minimum frame duration.
- Returns profiles at 60 FPS or higher.
- Native initialize/start/stop return explicit unsupported/no-recording errors.

iOS implementation:

- File: `ios/Runner/AppDelegate.swift`
- Uses AVFoundation device formats and frame-rate ranges.
- Returns back-camera formats at 60 FPS or higher.
- Marks formats with 120 FPS or higher as high-speed.
- Native recording commands return explicit unsupported/no-recording errors.

## Video Import and Timestamp Inspection

`VideoImportScreen` uses `file_selector` to choose `.mp4`, `.mov`, or `.m4v` files. It calls `NativeVideoInspector.inspect()` through the `pacelens/video_inspector` method channel.

Android uses `MediaMetadataRetriever` and `MediaExtractor`. iOS uses `AVAsset`, `AVAssetTrack`, and `AVAssetReader`.

Both native paths report:

- URI, resolution, duration, and nominal/computed FPS.
- sampled frame count.
- monotonic timestamp status.
- duplicated timestamp status.
- irregular frame spacing status.
- average frame interval.
- warning messages for low FPS, unreliable timestamps, irregular frame spacing, and likely re-encoding where available.

A video is considered supported only when it is at least 60 FPS, has stable timestamps, has monotonic timestamps, and has no duplicated timestamps. Videos below 120 FPS are allowed but warned.

Imported-video metadata is loaded into the analysis workflow. The draft preview screen requests selected real frames from both mobile platforms, displays the requested and actual image time separately, accepts calibration endpoints on the decoded preview, and supports timestamp-keyed manual object point annotation and review. Opt-in compressed-sample navigation requests exact previews; verified decoded-frame indexing and automatic tracking remain incomplete.

## Synthetic Manual Analysis Flow

The current full recorded-video analysis path uses a synthetic debug fixture from `SyntheticAnalysisService`.

That path supports:

- generated high-FPS moving-dot metadata and observations.
- manual linear side-on calibration.
- initial ball-point review.
- manual observation editing, deleting, acceptance toggling, and uncertainty toggling. New points require real frame data and are not available yet.
- timestamp-based speed estimation.
- confidence and warning generation.
- annotated trajectory replay.
- local result saving.

The analysis controller starts empty. The synthetic fixture is explicitly loaded in debug builds, and synthetic results cannot be saved to history.

## Calibration and Tracking Correction

Calibration is a manual side-on linear model. `CalibrationScreen` lets the user place two points on a known visible distance and enter metres. `CalibrationMath.createLinear()` rejects out-of-frame points, too-short pixel distances, non-positive distances, and invalid metres-per-pixel values.

`TrackingCorrectionScreen` lets the user step through observations, edit X/Y ball-center coordinates, reject or accept points, mark uncertainty, and delete points. The trajectory preview is drawn by `TrajectoryPainter`.

The existing synthetic calibration and tracking screens still use the synthetic model. The separate imported-video preview editor creates a measured-distance calibration in the upright preview raster, retains it only for the current import session, and never sends it to the speed estimator. Letterboxed taps are ignored.

## Speed Estimation

There are separate estimators for live and recorded-style workflows:

- `LiveSpeedDetector` estimates speed from guide-line crossings and elapsed time in the live camera preview.
- `ArDepthSpeedEstimator` estimates speed from consecutive 3D world-position samples, but native sample production is not implemented.
- `SpeedEstimator` calculates release and average speed from projected ball observations in the manual analysis workflow.

`SpeedEstimator` requires:

- nominal FPS of at least 60.
- stable and ordered timestamps.
- camera motion score at or below the configured limit.
- at least four accepted, real, non-occluded observations above the confidence threshold.
- a minimum tracked time window.

It projects points onto the calibration line, converts pixels to metres, rejects velocity outliers, fits linear regression slopes, computes a likely speed range from residual error, and assigns `high`, `medium`, `low`, or `failed` confidence. Failure results hide speed values.

## Results, Replay, and History

`ResultsScreen` shows release speed in km/h and mph when confidence is not failed, plus likely range, average tracked speed, source FPS, calibration distance, observation counts, and warnings. Users can save the current result locally.

`ReplayScreen` shows an annotated trajectory progression over the observation list. It is a custom-painted analysis replay, not decoded video playback.

`HistoryScreen` reads saved results from `AppDatabase`, a Drift database named `pacelens`. Stored fields include video URI, source FPS, calibration distance, release and average speed, confidence, and warning messages. Video bytes are not stored.

## Tests Covering Features

Current tests cover:

- home/import/recording route flow and warning copy in `test/widgets/app_flow_test.dart`;
- guide-line live speed detection, direction handling, noisy crossings, distance validation, and full-scene movement rejection in `test/core/live_speed_detector_test.dart`;
- local changed-pixel centroid, coverage, competing regions and threshold/buffer checks in `test/core/open_cv_motion_tracker_test.dart` (draft; no OpenCV host test library required);
- AR-depth capability parsing/channel errors and AR-depth speed estimation in `test/core/ar_depth_platform_test.dart` and `test/core/ar_depth_speed_estimator_test.dart`;
- speed estimation across synthetic speeds, noisy/outlier data, low FPS warning, duplicate timestamps, insufficient observations, interpolated point exclusion, and reversed movement in `test/core/speed_estimator_test.dart`;
- video inspection payload parsing and support checks in `test/core/video_inspection_result_test.dart`;
- calibration math and unit conversion in `test/core/calibration_math_test.dart`.

Run `flutter test` and `flutter analyze` before changing feature behavior.

## Known Gaps

- Both mobile platforms have draft on-demand selected-frame previews and session-only calibration. Indexed sequential extraction, native verification, zoom and verified preview-to-source mapping remain incomplete.
- Imported-video manual point annotation and per-point review use selected real previews; indexed navigation, continuous replay, release-frame semantics and automatic tracking remain incomplete.
- Native high-speed recording is a capability-query stub, not a recording implementation.
- Native AR-depth sampling is not implemented.
- Automatic cricket-ball tracking for imported footage has interfaces and low-level motion utilities but no production UI workflow.
- Replay uses drawn trajectory data rather than actual video frames.
- History has draft bounded analysis and live result pages, read-only detail, separate analysis/live JSON clipboard and mobile document export. Platform/SDK verification remains pending.

### Estimator correctness safeguards

The recorded estimator rejects invalid calibration, non-finite camera-motion scores, uncertain observations, and off-frame points. Reverse motion uses signed regression residuals; sideways deviation is calculated in metres relative to the first tracked point. Displayed ranges remain indicative heuristics, not statistically validated confidence intervals. The pre-existing long estimator orchestration is retained for this targeted correction; its extraction into shorter functions is planned before adding new modes.

### Live guide-crossing safeguards

Live guide-line mode now requires a user-entered measured distance, uses one consistent motion centroid to interpolate both crossings, and rejects incomplete crossings, duplicate or delayed observations, missed detection, reversal and mid-run calibration changes. The default maximum frame gap is 100 ms and a two-guide jump in a single frame is rejected. No 120 ms minimum flight duration is imposed. This still uses preview-arrival timing and general motion; native sensor timing and cricket-specific tracking remain prerequisites for validated live measurement.

### Camera lifecycle serialization

Preview initialization, stream start/stop, reset and disposal now share a serial camera operation queue. Backgrounding or opening the video import route suspends the camera; resuming reinstates preview without automatically restarting a measurement. Rear-camera absence is explicit instead of silently substituting the front camera. Native device interruption tests and preview coordinate alignment are still required.

### Shared frame timing and continuity

Video frames now carry explicit timestamp provenance (unknown, preview arrival, sensor capture or video presentation). The live preview uses a bounded two-frame motion pipeline that rejects stale or missing frames, format changes, nonconsecutive frame indexes and timing discontinuities. Preview timestamps are explicitly marked as arrival times; this does not implement native sensor capture or decoded video frames.

### Measurement profile registry

Camera setup and video import now share one session-level profile selection. Automatic is the default and is explicitly limited to the current experimental motion preview. Cricket, football, tennis, running, cycling, vehicle and manual profiles expose capture recommendations but cannot launch live measurement until their respective trackers are implemented. These recommendations are not verified device capture modes. Imported-video metadata inspection remains available independently of tracking mode.

### Selected video frame previews (draft)

A separate selected-frame source requests a single timestamp from the iOS
AVFoundation image generator. It returns the actual image time supplied by the
generator, rounded to microseconds, with an upright PNG bounded to 640 pixels
per side and 2 MiB. The native channel rejects a concurrent request rather than
queuing images. It accepts local MOV, MP4 and M4V assets only, forbids external
media references, and rejects source dimensions over 4096 pixels per side.
Dart checks the PNG header, timestamp, bounded chunk extents, presence of nonempty image data and a terminal end chunk. Animated PNG chunks, duplicate headers and trailing bytes are refused. This is a structural still-image gate, not CRC, decompression or pixel validation.
The source is connected to preview-only calibration, manual point review and read-only reviewed-sample replay, not continuous tracking or playback. It does not return an invented frame index and is not a sequential full-resolution decoder.
Android now seeks to a previous sync sample with MediaExtractor, decodes
through MediaCodec in flexible YUV420 mode, and selects the first eligible
decoded output at or after a free-seek target, using its BufferInfo PTS.
Native-time requests instead require equal decoded PTS.
Input EOS is identified by the absence of an extractor sample track; a
present sample with negative PTS fails instead of signaling EOS. On API 28+
the reported sample size must fit the codec input buffer and equal the actual
read count. Older Android versions still enforce a positive bounded read.
This is metadata consistency, not codec payload or frame-identity validation.
It converts only the bounded preview raster from cropped, strided YUV planes,
applies the container rotation directly to the sampled raster and returns through the same PNG contract with decoder-raster geometry.
Color is a display approximation (no HDR tone mapping). Local self-contained
MOV/MP4/M4V files, source size, input buffer, output size and decode-loop
budgets are checked. The draft 12-second monotonic cooperative decode
budget now starts before extractor setup and is checked through codec
setup, polling, selected image acquisition/encoding and resource release,
before returning successful output. It cannot interrupt a blocking native
call or guarantee a wall-clock response deadline. Only one Android preview
request can be active.
Unsupported formats/decoder errors are explicit; no requested-time or
metadata-retriever fallback. Build, device timestamp comparison and native
memory profiling remain unverified.


### Real-frame preview and calibration editor (draft)

The import screen can open a preview for a local file with known positive
duration. A seek slider and millisecond input request one frame at a time;
the returned actual timestamp is displayed separately from the requested time.
The screen discards the previous frame before a seek and decodes a single
validated static PNG into a RawImage without a global ImageProvider cache.
Late results are discarded after disposal. Unsupported, busy and failed native
requests are explicit. Content URI preview, native cancellation, verified decoded-frame indexing
and device-verified frame-accurate stepping remain pending.

A reusable contain-fit viewport rejects taps in letterbox bars, maps placed
points into actual preview-pixel coordinates and overlays calibration points.
CalibrationMath validates the measured distance and endpoints; no points
or distance are prefilled for a new frame. A preview-only calibration stores
the video's URI, actual image time, preview raster size and line, isolated
from the estimator and history. Reimport clears it and stale session saves
are rejected. Physical accuracy, native timestamps, source-coordinate
mapping and the Flutter runtime remain unverified.


### Manual preview annotation and review (draft)

After saving preview calibration, switch to Track object and place the same
object's centre on each requested real preview. The user explicitly saves
points as accepted, uncertain or rejected; these are review decisions rather
than estimated confidence. Points can be corrected, deleted and reopened
from a bounded list of up to 1000 timestamps. Each point retains the video
URI, actual decoded preview time, raster size, reported decoder geometry
and SHA-256 of the encoded PNG, not image bytes or an invented frame index. Same timestamp/different
imagery and incompatible raster updates are rejected. Review asks for the
stored timestamp and refuses the preview if the returned exact identity
differs. Calibration restoration uses the same identity check. Reimport
clears all draft points and rejects stale writes.

This is manual per-point review, not continuous frame-accurate playback,
automatic object identity continuity, source-pixel tracking or speed
estimation. Exact encoded PNG matching is intentionally conservative; a
different encoding of the same pixels can fail review. Native/device
validation, indexed navigation and measured timing remain pending.


### Compressed-sample timestamp candidates (draft)

The preview channel can request a bounded list of presentation timestamp
candidates from the first local video track (Android MediaExtractor, iOS
AVAssetReader with compressed output). Up to 12,000 distinct timestamps
are sorted into presentation order, without deriving timestamps from
nominal FPS or transferring frame pixels. Scans that detect invalid,
duplicate, unsupported or oversized sample sequences fail instead of
returning a truncated candidate list. iOS compressed import inspection,
timestamp navigation and owned recording reconciliation now require one
valid, ready sample with a positive declared byte count within its available
block buffer. This metadata-only check does not apply to decoded image
buffers or validate compressed payload content. The native loop checks an eight-second
budget; native setup and individual blocking I/O are not hard real-time bounded.
The Dart contract validates the full response against the imported duration
and supports strict previous/next lookups. This is not a decoded-frame
index: a candidate requires a successful exact-timestamp preview retrieval
before annotation. No speed-estimation integration yet.


### Exact sample candidate navigation (draft)

Load sample timestamps explicitly to scan the selected local video. The
preview session retains its current image during metadata loading and shares
one busy gate between scans and image retrieval. The user can select strict
previous/next candidate times relative to the actual decoded time, or the
requested time after a failed seek. Results with a different actual timestamp
are discarded before image decoding; calibration and object editing cannot
open against a mismatched candidate. A failed exact request can be retried
or bypassed using free seek, which continues to show the native actual time
separately. No automatic skipping of failed candidates or synthetic frame
indices. Changing the imported metadata instance recreates the preview
session and clears the candidate list; existing saved points are not modified
by navigation. Native device mapping and app runtime are still unverified.


### Manual measurement window (draft)

Users can select start and end times on saved accepted object points while
viewing the exact preview identity. Both boundaries are explicit; no default
release or impact time is inferred. The start must precede the end.
Only accepted points within the inclusive window are eligible for later
measurement, and the displayed span is video presentation time, not verified
sensor time. Partial selection has no span or eligible point set.

The bounded session track owns the selection and validates ordering, point
acceptance and identity. Correcting an accepted point on the same image retains
its boundary; rejecting, marking uncertain or deleting either boundary clears
the entire window rather than silently shifting it. Clearing the window
preserves existing annotations, while a replacement import resets everything.
No estimation, physical validation or persistence is added by this draft.


### Exact reviewed-sample replay (draft)

From a completed measurement window, users can review all saved point
dispositions and unresolved samples in chronological order. This is a sparse read-only sample sequence,
not continuous video playback or original elapsed-time playback. The replay
displays each saved timestamp and marker only after the native preview
matches the saved timestamp, raster and encoded-PNG digest. Mismatches and
decode failures never show stale or substitute imagery. Manual previous/next
and retry are available; optional paced review advances after a 500 ms pause
following a successful load, stops at the end, first nonaccepted sample or
first failure, and pauses when the app loses foreground activity. A competing
shared-session navigation cancels the pending advance, even if it reloads
the same saved identity. Busy or invalidated previews are hidden. No automatic
skipping or inference.

Replay borrows the existing one-image preview session; no additional image
cache, image bytes in track data, full trajectory overlay or new observation
is created. The selected track snapshot is invalidated by an import or
window/point change. Return to editing to correct points. Source geometry,
native timing, UI behavior and device resource use remain unverified.


### Native decoder raster geometry (draft)

Android reports the actual decoded luma raster size, crop origin/extent,
pre-rotation sampled dimensions and applied clockwise rotation in the
selected-preview response. Rotation is now performed in the pixel writer
using integer indices, without a second rotated bitmap. The typed Dart
contract checks bounded integral dimensions, crop containment, the actual
fit rule and rotated PNG dimensions. It maps an upright preview pixel to the
discrete decoder luma sample selected by the writer; it does not recover
subpixel locations, file-level clean aperture or physical sensor geometry.

Calibration, accepted points and saved-frame identity now compare the
reported geometry as well as preview dimensions and (for exact identity)
time and image digest. Same-size crop/rotation changes or known/unknown
mixing reject writes and disable editing. Older/native iOS responses lacking
this mapping are explicitly unknown; unknown/unknown remains available for
preview-only annotation, never for a verified physical estimate.

Android device orientation, crop/plane handling and source/display pixel
aspect still require validation. iOS needs a separately verified aperture,
pixel-aspect and track-transform mapping. The displayed geometry label is
not an accuracy guarantee.


### Local video source change detection (draft)

Supported local imported previews now keep a filesystem metadata stamp
(resolved path, size, modification and metadata-change times) in memory.
Selected preview and compressed timestamp requests check it on both sides
of the native call. A detected change or unavailable source invalidates
the session and requires reimport rather than mixing frames and timestamps
from different files. No media is copied or uploaded. Content URI preview
support remains unchanged.

This is an advisory guard, not a content hash or atomic file lock. A
replacement with the same metadata or a change restored between checks may
not be detected; operating-system permissions and timestamp precision need
device QA. Saved drafts are not production measurement evidence.


### Bounded preview magnification (draft)

The shared calibration, object annotation and accepted-point replay view
can magnify a selected decoded preview at 1×, 2× or 4×. Dragging at higher
magnification pans within the raster; fit/reset or a replacement frame
restores the initial view. Taps, saved points, calibration endpoints and
markers use the same image-coordinate transform; read-only replay never
adds points. The view magnifies existing pixels, without requesting more
frames, generating higher-resolution observations or asserting improved
measurement accuracy. Device gesture behavior and Flutter rendering
remain unverified.


### Manual measurement evidence diagnostics (draft)

A completed manual measurement window shows accepted, uncertain and
rejected point counts and the longest gap between accepted video times.
When a compressed timestamp scan is loaded, the view also compares saved
actual point times against candidate times inside the selected bounds,
including unannotated candidates and accepted times missing from the scan.
No synthetic observations, inferred confidence, corrected timestamps or
speed result are generated. Candidate coverage is not decoded-frame
coverage or evidence of physical motion, and must not be treated as such.


### Saved preview identity recheck (draft)

A completed manual measurement window can recheck its calibration image and
all accepted point images in one read-only operation. The immutable plan
deduplicates an identical calibration/point timestamp and refuses incompatible
sources, raster geometry or conflicting imagery. Each unique preview must
match its saved native time, raster, geometry and PNG digest and decode
successfully. Requests run sequentially under the session's existing busy
gate; decoded images are released after each check. Mismatch stops the
sequence; cancellation waits for the outstanding native request and does not
accept its late match. Reimport, calibration/track change and disposal
invalidate the check. This is a historical identity comparison, not physical
speed, immutable file identity, camera stability or sensor timing validation.
No result is persisted or passed to the estimator.


### Shared calibrated trajectory math (draft)

The recorded-style estimator now delegates side-on projection, signed linear
regression, regression residuals, perpendicular deviation and its existing
adjacent-velocity MAD selection to a shared typed trajectory component.
Manual preview points and existing tracker observations implement the same
time/position contract without manufacturing a frame index or tracker
confidence. The math takes strictly increasing nonnegative times and finite
image coordinates; callers still own all evidence/eligibility, calibration
geometry, motion and confidence decisions. Imported-video preview calibration
and points are not wired to estimation or history. Legacy MAD policy,
including its zero-MAD fallback, and heuristic confidence/range remain
unvalidated and require stronger outlier/quality safeguards before release.

### Robust projected-position filtering (draft)

The recorded estimator now uses disjoint long-baseline pair slopes and a
median/MAD position-offset filter with a two-calibrated-pixel floor, instead
of unconditional first-point retention and zero-MAD bypass. The release
window begins at the first retained observation and must still satisfy
minimum count and elapsed time. This is a heuristic for approximately
linear motion, not identity tracking, acceleration estimation or a
calibrated confidence interval. Imported previews remain excluded.

### Android reported pixel-aspect evidence (draft)

The native preview records separate optional sample-aspect ratios from the
extractor track and selected decoder output format. The Dart geometry
contract normalizes rational pairs, distinguishes missing/single-source/
agreeing/conflicting reports, and includes them in raster identity. Changed
metadata prevents reusing incompatible annotations. A coordinate helper
applies the agreed reported width/height ratio to the unrotated discrete
decoded sample, not to a physical scene or sensor location. The preview
shows report status; pixel rendering and existing annotation coordinates
are unchanged. Unknown or conflicting reports never produce corrected
coordinates. Even agreement is unverified device metadata; no imported
speed calculation is enabled.

### Rational native presentation times (draft)

Selected previews and bounded compressed-sample indices preserve native
value/timescale pairs alongside microsecond navigation keys. iOS uses the
original CMTime for exact candidate and saved-image requests; Android preserves
the integer microseconds supplied by extractor/codec. A same-rounded-time
response with a different rational value fails exact navigation, identity
comparison and candidate coverage. Equivalent rational representations compare
equally. Legacy payloads without pairs remain microsecond-only preview
compatibility. This is not a decoded-frame index, physical sensor timestamp,
camera stability or measured speed. Imported estimates remain disabled.

### Manual-seeded preview template matching (draft foundation)

The reusable local matcher extracts a small immutable grayscale template
from a manually accepted point on the actual decoded preview, then searches
a bounded region of a later same-source/raster preview using normalized
cross-correlation. It refuses weak texture, ambiguous peaks, search-edge
matches and incompatible times/geometry. A returned pixel-centre candidate
and appearance scores are for manual review only; they do not prove identity
or constitute an accepted observation. The draft next-candidate workflow starts only from a saved accepted seed
with native rational timestamp evidence and an unannotated next candidate.
It uses the existing single-request gate and discards the old decoded image
before retrieval. Proposals default to uncertain and require explicit save;
cancellation and seed/source invalidation prevent late suggestions. No
specialized or automatic tracking mode is enabled.


### Native presentation-time regression foundation (draft)

The shared trajectory component has an explicit strict-native-time entry
point that requires every point to supply its original rational presentation
value matching the rounded navigation key. It subtracts integer rational
values before conversion to relative seconds, so different timescales and
large absolute timestamps do not introduce subtraction cancellation or
microsecond navigation rounding into the time axis. Missing, inconsistent,
duplicate or disordered values fail rather than falling back to nominal FPS
or rounded times. The existing recorded-style estimator retains its legacy
time path. The manual window reports how many accepted points match non-null
native candidate values, separately from legacy rounded candidate coverage.
Neither the match count nor the regression entry point establishes verified
source geometry, physical sensor timing, camera stability, tracking identity
or a usable speed. No imported estimate is enabled.


### Guarded mapped imported trajectory inputs (draft)

After the sequential saved-image recheck, its successful result is tied to
the exact immutable calibration/track plan. With the current session's
source metadata stamp and native sample index, every calibration and accepted
window image must have a non-null rational value matching its candidate.
Consistent Android decoder geometry and agreeing extractor/decoder sample
aspect are required. Both calibration endpoints and accepted object
coordinates map to the same discrete, unrotated aspect-corrected grid;
invalid or missing mapping fails rather than falling back to raw preview
pixels. The measured distance is recalibrated in that grid, and the existing
strict native-time trajectory projection prepares internal inputs without
inventing indices, numerical tracking confidence or missing points. Uncertain,
rejected and out-of-window points do not contribute. The recheck panel displays
only a preparation status/actionable failure, never a speed or physical
accuracy claim. It retains no mapped point list or decoded-image cache.
Device geometry, timestamp provenance, camera stability, localization error
from preview decimation, identity and quality gates remain unverified.


### Decimation-aware manual trajectory quality diagnostics (draft)

After successful input preparation, the shared robust filter uses a two-step
projected preview-grid floor instead of the legacy two decoded-pixel floor.
The neighbour-step bound is derived from the ceiling of each crop/sample
dimension ratio, reported pixel aspect and calibration direction/scale;
this is a sampling-grid heuristic, not measured localization uncertainty.
The legacy estimator keeps its default floor. The report identifies
excluded annotation times and retained candidate coverage, exact native
elapsed span and longest retained gap. It flags fewer than four retained
points, less than 30 ms retained span, excluded selected boundaries, gaps
over 100 ms and projected displacement no greater than two sample steps.
The retained timing vetoes compare native rational values exactly, including
mixed timescales; the displayed seconds remain floating-point diagnostics.
These are draft mathematical checks, not validated sport-specific
thresholds. The recheck panel displays diagnostics without altering saved
points or silently shifting the selected measurement window.
No speed estimate, confidence score, physical validation, sensor timing
or camera stability evidence is produced.


### Retained trajectory shape diagnostics (draft)

The selected window's retained points now report maximum backtracking from
the furthest point along the net motion direction, perpendicular span
(maximum minus minimum signed perpendicular offset), and root-mean-square
projected constant-speed fit residual. Excluded points cannot contribute
to the retained span or fit. Both directions of travel are supported; for
zero net displacement the separate minimum-displacement warning applies.
Warnings flag backtrack or fit residual over two projected sample steps
and perpendicular span over two perpendicular sample steps, calculated
from mapped geometry/aspect. These deliberately conservative, unvalidated
side-on consistency checks are not proof of object identity, constant
speed or camera stability. They may also flag real acceleration or
nonparallel movement. No speed, identity confidence or physical accuracy
claim is exposed.


### Calibration-reference scene appearance check (draft)

During a completed exact identity recheck, compare decoded preview luma
against the calibration preview at a 4 by 4 grid of fixed 7 by 7 patches.
A reference must have at least six patches with luma standard deviation
at least 8, spanning at least three quadrants (minimum raster 32 by 32).
Subtract each patch mean to reduce sensitivity to additive brightness
changes; a mean absolute difference over 12 luma levels marks a changed
patch. Report the largest changed-patch count and its actual checked time,
or insufficient texture/unavailable. Shared calibration/annotation
identity is compared only once; partial rechecks do not produce a report.
The batch keeps at most 784 reference luma values, not a reference image,
and makes no extra native requests. The existing decode path owns at most
one preview and transient luma conversion; report retention is constant
with frame count. Pixel read failure leaves identity checking intact.

These are fixed-grid appearance diagnostics, not camera-motion tracking,
background segmentation, stabilization, localization error or proof of
fixed camera geometry. Moving foreground, shadows, exposure changes,
repeated texture, movement between checked times and sub-grid shifts can
affect or evade the check. No camera-stability pass, speed, identity
confidence or physical accuracy is inferred. The thresholds and runtime
cost remain unvalidated on devices.


### Bounded coherent preview-scene offsets (draft)

The calibration-reference scene check additionally searches each textured
7 by 7 patch over integer displacements ±3 upright preview pixels. A patch
votes only when the full search fits the raster, its best mean-centred
absolute luma difference is at most 12, the next best is at least 4 worse,
and the best is not at the search boundary. Require agreement on the exact
same signed offset from at least two thirds of all textured reference
patches, at least six patches and three quadrants. Integer zero is a valid
matching displacement; insufficient agreement is represented separately.
Report the number of compared previews with coherent offsets and the largest
offset by squared displacement with its actual checked time. No extra seeks,
per-frame history or reference image; the patch scorer uses two passes and
no candidate pixel allocation. Search is limited to 16×49 candidates per
frame; runtime cost on devices remains unverified.

This is not a verified background landmark, physical camera motion, optical
flow, stabilization or registered calibration. Foreground motion spanning
the grid, perspective, repeated texture, subpixel movement, movement beyond
the search window and sparse checks can produce missing or misleading
evidence. Never use it alone to assert camera stability, shift annotations,
correct geometry or admit a speed estimate. Thresholds require actual
device/reference validation.


### One-bin mapped measurement sensitivity (draft)

After strict mapped trajectory preparation, consider each in-raster
neighbouring preview bin (including the original bin, ±1 in each axis)
independently for both calibration endpoints. Map every candidate through
the existing discrete rotation/crop/decimation/aspect transform. Up to
81 mapped calibration alternatives are evaluated against the existing
linear calibration requirements. Report the minimum and maximum valid
scale factor relative to the original and the count of invalid mapped
alternatives (off-raster edits are not counted). If both explicit selected
measurement boundaries were retained, independently vary their coordinates
over the same one-bin neighbourhood, reporting signed projected boundary
displacement extrema across valid calibration alternatives. If either
boundary was rejected, omit this range, rather than using a different
window. Projection extrema use independent start/end minima and maxima,
without enumerating a Cartesian product of object-point pairs.

The scenario holds the entered known distance, timestamps, selected
window, current filter membership and source geometry fixed. It is a
discrete sensitivity exercise, not an exhaustive error bound, statistical
confidence, validated pixel localization error, actual edit acceptance or
speed estimate. It does not model depth/perspective, blur, subpixel detail,
human localization, camera motion, calibration distance error or timing
uncertainty. No annotations are modified.


### Saved result detail and local JSON report (draft)

Tap a persisted history record to view its stored release and average
estimates, saved confidence, calibration distance, nominal source FPS,
local creation time, source URI and warnings. No video is reopened.
A shared report model suppresses speeds for failed confidence or missing/
nonfinite/nonpositive values; invalid nominal FPS or distance is shown as
unavailable. The nominal FPS is not verified sensor timing. Legacy schema
does not store frame counts, measurement method or native timestamps.

The explicit **Copy JSON report** action copies a versioned, UTF-8-compatible
JSON document through the system clipboard with record ID, UTC creation
time, stored numeric fields or null, saved confidence and warning strings.
The source URI field and video bytes are excluded; warning text is
included, not anonymized. No clipboard write occurs on opening a result.
The interface warns that the device clipboard may be shared, and reports
copy errors without claiming success. No database schema/dependency
changes, file writes, network transfers, or automatic sharing. Separate native document export is described below; this clipboard
action does not write a file. Live-result persistence and additional
provenance remain future work.


### Indexed bounded history pages (draft)

History requests up to 51 stored records at once (50 displayed plus one
lookahead) using descending creation time and record ID as a stable
composite order, including same-second timestamps. Older queries seek
strictly before the last displayed key rather than using OFFSET or
loading the entire history. Previous/Next controls retain only visited
cursor metadata; the current page provider is automatically disposed
when no longer in use. Retry and earlier-page navigation remain available
after an empty/error page. A version-2 additive migration creates the
composite index for existing and fresh databases without modifying
stored records. Previous unbounded database methods remain for contract
compatibility; the history UI no longer calls them.

Pages are live views, not a frozen snapshot. Newer results do not alter a
previously selected older boundary, but revisiting an earlier page can
reflect concurrent writes; no total count or arbitrary page jump is
claimed. Migration, Dart stream reactivity and Flutter UI remain
unverified on devices.


### Android user-selected JSON file export (draft)

A separate explicit Save JSON file action in saved-result detail sends the
same versioned JSON report as UTF-8 bytes through a dedicated native channel,
limited to 256 KiB at both Dart and Kotlin boundaries. No source URI field,
video bytes, destination path or credentials are transferred; saved warning
strings remain as entered. Oversized reports are refused, not truncated.
The Android Storage Access Framework opens ACTION_CREATE_DOCUMENT with
application/json, a generic suggested filename and a local-only request.
A document is written only after the user selects an allowed content URI;
writing and closing the provider stream occur off the UI thread. No
storage permission, retained URI grant, temporary file, upload API or
new dependency is introduced. Local-only is a picker request, not a
guarantee against device/provider sync; the UI warns about this.

Only one request may be pending per attached Android activity, and the
button is disabled while awaiting completion. Cancellation is separate
from success; errors or missing outcomes never report saved. If a write
fails or the activity/process is interrupted, a provider may leave an
empty or partial file; no automatic deletion or retry is attempted.
Success means the selected provider's output stream wrote and closed
without throwing, not a read-back or persistence/sync guarantee.
Native picker lifecycle and actual file contents need Android device
testing. Other platforms are described below.


### iOS user-selected JSON file export (draft)

The same bounded UTF-8 report channel and explicit Save JSON file button
now support iOS. A single generic-named report is staged atomically with
complete file protection in an app-private temporary directory (maximum
256 KiB, nonempty); no source video, destination path, network service,
new entitlement or package is introduced. The small local staging write
is synchronous before presenting the native picker. iOS 14+ uses
UIDocumentPickerViewController copy export; iOS 13 uses its older export
mode. The picker is presented only from the single active scene's
attached, unoccupied key-window root controller. Users choose the
destination; iOS providers can include cloud-backed locations, so choose
a local device location if required. PaceLens does not upload or sync.

The channel refuses overlapping requests, invalid sizes and unavailable
presentation. A matching single destination callback reports success;
cancel or interactive dismissal reports cancellation, and scene
disconnection interrupts the request. On completion/cancellation/error
or next channel registration without an active request, the app attempts
to remove only its own staging file, never the user-selected copy.
Cleanup is best-effort and a process interruption may leave a protected
temporary file until next launch or system eviction. No destination
read-back, durable persistence or device sync is guaranteed. Desktop
and web file export remain unavailable; clipboard copy remains separate.
Device tests must verify picker presentation/delegate lifecycle,
protection, cancellation, interruption and actual copied bytes.


### Completed live guide crossing evidence (draft)

The shared live detector retains constant-size crossing evidence from
the actual observation immediately before entry through the observation
bracketing exit. Store the exact distance used, interpolated elapsed
time and computed experimental speed, direction, timing-source enum,
number of accepted motion observations, maximum adjacent observation
gap, entry and exit bracket durations and peak reported motion coverage.
An immutable snapshot is emitted only after a completed crossing. Missed
motion, invalid distance/coverage, reversal, invalid timing or a change
of timing source clears the in-progress evidence; pre-entry observations
outside the bracket are not counted. A caller that does not supply a
source retains unknown provenance; the recording screen passes the
existing preview-arrival source from FrameTiming, never a guessed FPS
or sensor timestamp.

A completed-crossing card shows the frozen used distance, direction,
explicit timing basis, observation count, longest gap, bracket lengths
and peak coverage. Editing the input after completion does not change
the snapshot; a new test, reset or mode switch clears it. Existing
crossing speed math is unchanged apart from refusing a nonpositive
computed result. These are sampled motion-centroid diagnostics, not
verified object identities, sensor frame counts, physical uncertainty,
sensor FPS or a calibrated accuracy/confidence claim. The draft separate live-result store is described below. The live screen
has a draft explicit save action and a separate live history/detail view; the legacy result schema requires
a video URI, nominal FPS and confidence, and must not receive invented
placeholder values.


### Typed local live-guide result storage (draft)

Schema version 3 adds a separate explicit SQL table in the existing
Drift database and a composite descending creation-microseconds/ID index.
Fresh databases create it after the legacy table; upgrades from versions
1 and 2 preserve existing rows and the legacy index. The manually
managed SQL table is created by the migration rather than by generated
Drift mappings. Its typed store binds parameters and reads the exact
live measurement snapshot, actual provided creation time, record ID
and immutable warning strings. Video URI, source FPS, release speed,
confidence and video bytes are not columns. Structural checks reject
invalid/nonfinite values, impossible bracket relationships, insufficient
observations, invalid IDs and excessive warning data. Draft arithmetic validation also checks stored rate against distance and microsecond elapsed time (relative 1e-9 arithmetic tolerance), and elapsed bounds implied by entry/exit brackets, observation count and maximum gap. The shared predicate gates completion, storage read/write and export. Contradictory legacy rows fail the existing sanitized read-error path; no rows are rewritten or deleted. These checks do not validate object identity, sensor timing or accuracy.

A retry with the same live ID confirms success only when the entire stored
snapshot matches. Transactional insert/read-back rejects a conflicting snapshot
without overwriting the first record; the
legacy and live namespaces remain separate. On-demand keyset loads at
most 51 rows (50 visible plus lookahead) and use stable time/ID ordering
with no full history read. The store does not claim reactive Drift
invalidation for a manually managed table. The draft live save action is
wired; bounded live history, read-only detail and explicit JSON export are implemented in draft. The SQL and
migration tests must run on the supported Flutter SDK and device
database before merging.


### Explicit completed live result save (draft)

The recording screen creates one UUID and UTC wall-clock creation time
when a structurally valid preview-arrival crossing completes. It retains
the same immutable measurement, distance and warning context through
input changes and save retries. No write occurs automatically; the user
chooses **Save live result locally**. The button is disabled during a write
and after confirmed completion. Failures show a sanitized retry message
and retry the same record ID; a conflicting ID instead disables retry and
asks for a new measurement. An old asynchronous completion cannot
change the save state of a replacement result. The save action retains
its state while scrolled offscreen in the recording list. Reset, mode change and
a new test clear the unsaved result; an already requested write may
finish locally after the screen is replaced. No video is saved.

Only completed preview-arrival crossings are eligible in this path;
unknown timing and other measurement sources do not become preview
records. The saved warning strings explicitly distinguish preview
arrival from sensor timing and note unverified object identity and
physical accuracy. The stored time is crossing-completion wall-clock
metadata, not a native frame timestamp. Live history, read-only detail and live JSON export are available in draft. Flutter widget/device execution is unverified.


### Separate live-result history and detail (draft)

From Previous results, open **Live results** to browse the separately
stored guide crossings. The existing saved-analysis list and report
fields remain separate. Both screens share cursor navigation, sanitized
retry, explicit current-page refresh and a bounded list. The live
provider loads 50 records plus one lookahead on demand and is disposed
when no longer watched. Only previous cursor metadata is accumulated;
the pages are not a transactional snapshot or a reactive live-store
subscription. Refresh re-reads the selected boundary.

Live rows show experimental crossing speed, local creation time and
the actual recorded timing-source label. Read-only detail shows the
stored speed, interpolated crossing duration, completion wall-clock
time, exact distance/direction/observation and bracket summary using the
same evidence card as recording, and saved warning strings. It does
not present a video URI, release speed, nominal/source FPS, or a
confidence rating. No playback or object-identity validation is claimed.
Live JSON clipboard and document export are wired in draft. Flutter
widget/runtime and device DB verification remain pending.


### Versioned live crossing JSON report (draft)

The saved live detail shares the same explicit clipboard and mobile
system-document actions as the saved analysis detail. Both actions
serialize the same immutable typed record; the existing legacy report's
field set and version remain unchanged. The live report is a distinct
schema (schemaVersion 1, reportType liveGuideCrossing, experimental true).
It includes the record ID, UTC creation time (wall-clock metadata),
guide distance in metres, crossing speed in km/h, interpolated crossing
duration in microseconds, direction, exact stored timing-source name,
motion-observation count, maximum observation gap and entry/exit bracket
durations in microseconds, peak motion coverage as a fraction, and saved
warnings. Unknown timing remains unknown. Structurally invalid live
records refuse serialization rather than producing partial reports.
There are no video/source-URI, FPS, release-speed, confidence, native
frame timestamps or inferred object identity fields.

No report is copied or exported automatically. The native channel and
UTF-8 256 KiB cap are unchanged, with empty reports also rejected on the
Dart side. The shared file button retains pending state during list
scrolling and preserves the separate success/cancel/error outcomes.
The clipboard and chosen document provider are system-controlled and
may sync; choose a local destination if needed. Warning strings are
included verbatim. No app upload or new dependencies; native device,
Flutter and actual provider verification are still required.


### Honest native camera capability candidates (draft)

Android standard candidates use the reported MediaRecorder output
sizes and AE target ranges. A positive per-size single-stream minimum
frame duration must permit the upper FPS (one nanosecond ceiling for
period rounding); unknown duration does not qualify. The constrained
path uses actual high-speed size/range pairs only when the device
advertises constrained high-speed capability. These are not encoder,
multi-stream session, or achieved frame-rate guarantees. See Android's
[stream configuration reference](https://developer.android.com/reference/android/hardware/camera2/params/StreamConfigurationMap)
and [camera characteristics](https://developer.android.com/reference/android/hardware/camera2/CameraCharacteristics).
iOS reports actual positive-dimension AVFoundation format/range metadata,
including smaller high-FPS formats, rather than asserting stable timing.

Fixed and variable advertised ranges remain distinct, and malformed
dimensions, invalid FPS ranges, and sub-60 max FPS are refused by the
Dart capability adapter. Exact descriptor duplicates collapse. The
capability channel explicitly refuses native initialization on both
platforms; preview recording behavior is unchanged. No declared
capability can assert stable timestamps or an actual capture rate.
Android only reports the elapsed-realtime sensor clock domain when
CameraCharacteristics explicitly declares REALTIME. Other cases
(including iOS capability enumeration) remain unknown. Clock comparability
is not evidence of stable cadence or verified sensor timestamps. The
setup panel shows advertised candidates, ranges, and unverified timing;
it does not enable native capture. Device capability/session/encoder
and reference checks remain mandatory.


### Native capture-result cadence evidence (draft)

A Camera2 callback adapter collects completed-result frame numbers and
`SENSOR_TIMESTAMP` values in constant memory. Adjacent valid timestamp
intervals retain nanosecond minimum/maximum; missing timestamps, frame
number discontinuities, non-increasing timestamps, capture failures,
buffer loss and sequence aborts prevent a continuous elapsed/rate claim.
The optional Dart stop-response summary rejects malformed evidence and
never substitutes nominal FPS or preview arrival time. This is observed
result cadence, not encoded-frame cadence or a physical accuracy claim.
The adapter is not wired to an actual capture session; native recording
remains explicitly unsupported. See [Camera2 callbacks](https://developer.android.com/reference/android/hardware/camera2/CameraCaptureSession.CaptureCallback)
and [capture metadata](https://developer.android.com/reference/android/hardware/camera2/CaptureResult).


### Private native Android recording output (draft)

The isolated Android output prepares a silent H.264 MP4 MediaRecorder
surface only for an exact currently advertised fixed-rate rear-camera
candidate with a reported surface AVC encoder size/rate and bitrate
range. MediaRecorder chooses its own encoder; preflight is not proof of
session or throughput. It requests the selected FPS without a slow-motion
capture-rate override. Recording output uses a private cache file and
requires a background owner Looper, rotation hint, and free-space check.
The recorder requests 20 seconds and 128 MiB limits (asynchronous, not
hard instantaneous caps), and caps requested bitrate at 48 Mbit/s. A
successful finalizer releases the recorder, checks the actual file byte
size, single AVC track, two timestamped samples, exact encoded dimensions
and positive bounded media duration before transferring file ownership.
An optional encoded nominal rate is read only from container metadata.
Invalid output is discarded on normal failure paths; cache recovery and
session teardown are still required. No audio recording, permission or
channel behavior change. This is not yet connected to a camera session,
so no native capture or sensor/encoded cadence validation is claimed.
See [MediaRecorder](https://developer.android.com/reference/android/media/MediaRecorder)
and [video codec capabilities](https://developer.android.com/reference/android/media/MediaCodecInfo.VideoCapabilities).


### Native Android recording session engine (draft)

An internal one-shot engine now connects the previously isolated recorder
output and cadence adapter. On a background owner Looper it checks camera
permission, prepares an exact fixed-rate encoder output, opens the selected
camera, and configures one recording surface. Standard sessions repeat a
TEMPLATE_RECORD request with fixed AE range; constrained sessions submit
only the platform-generated high-speed request burst (API 23+). The start
callback means request submission, not verified first frame or FPS.

Stop cancels repetition and requires the matching sequence-completed
callback before closing session/device. Only confirmed device closure after
that drain can return an inspected file and observed result cadence. An
abort, sequence abortion, recorder fault, camera failure or close timeout
revokes publication. There are background-handler deadlines for open/configure,
drain and close, with a 15-second scheduled stop before the existing recorder
limits; handler deadlines do not interrupt blocking platform calls. A close
timeout requests best-effort cleanup and discards output instead of claiming
success. The owner must retain its Looper for late camera callbacks. This
engine has no channel or UI caller and is not device-verified. It does not
prove encoded-frame/sensor correspondence or physical accuracy. See
[constrained sessions](https://developer.android.com/reference/android/hardware/camera2/CameraConstrainedHighSpeedCaptureSession),
[capture callbacks](https://developer.android.com/reference/android/hardware/camera2/CameraCaptureSession.CaptureCallback)
and [device callbacks](https://developer.android.com/reference/android/hardware/camera2/CameraDevice.StateCallback).


### Android native recording channel bridge (draft)

The existing high-speed camera channel now accepts an exact fixed-rate
Android profile selection and explicit foreground start/stop. The process
owns one background camera Looper and one attempt lease; late results cannot
release a newer lease. Main-thread replies follow the engine callbacks.
Auto-finalized output is retained only until one stop collection or disposal;
Activity pause/engine teardown cancels active work and discards unclaimed
files. A close timeout is best-effort; a late Camera2 callback can still
arrive. The owner Looper stays alive for the process. Output carries the
actual local file URI, encoded dimensions, microsecond duration, optional
container nominal FPS and capture-result cadence; no motion score is
invented. The orientation hint follows sensor and display metadata, not
physical camera calibration. Caller ownership starts on successful stop
collection. UI/preview-exclusivity flow, orphan-cache recovery, import
handoff and device validation remain pending. iOS remains unsupported.


### Debug Android native recording test flow (draft)

Android debug builds expose a camera-setup action for an advertised fixed
integral rate only. The separate screen requests existing camera permission
explicitly, opens the native recorder only on Start, collects a stopped or
auto-finalized clip, and displays actual dimensions, duration, optional
container FPS and result count. No viewfinder, speed or verified rate is
claimed. The preview screen's explicit back action awaits camera shutdown.
The release/iOS UI remains gated. Native Activity pause cancels active work;
Dart invalidates stale asynchronous results and requests managed clip
cleanup. The channel holds at most one collected clip, permits deletion
only of its exact returned URI, and discards it on disposal/teardown. Failed
cleanup is reported; orphan recovery after process death and future import
ownership transfer are pending. SDK, device and UI execution remain unverified.


### Temporary native clip handoff to shared preview (draft)

A collected Android debug clip is inspected through the same local
video inspector, including a source stamp, exact URI and valid geometry
and duration. Only then can it acquire one process-scoped retained-file
lease; the recording channel no longer owns that clip. The existing manual
frame preview/calibration uses the inspected metadata, without equating
sensor result cadence to encoded timestamps. Leaving preview releases
only the matching retained clip; failed transfer keeps the original,
failed release offers retry. The currently matching analysis state is
cleared on normal return. Dedicated private capture scratch files from a
previous process are removed before its first new recording, never from
user import directories. Clips are session-only, not saved media; old
legacy root-cache artifacts are not automatically removed. No speed,
device or release UI claim.


### Bounded Android import sample inspection (draft)

The initial Android metadata inspector now uses the same compressed sample
gate as selected decoding, timestamp navigation and recording inspection.
It preserves extractor order and samples at most 1,800 entries, with an
eight-second cooperative scan deadline checked before and after each read.
Invalid present samples fail rather than ending the scan; a known positive
track duration bounds sample PTS. A repeat anywhere in the prefix is a
duplicate, and interval averages are reported only for strictly increasing
PTS. Advertised capture/format FPS is still metadata, not measured cadence.
Android import now runs on one admitted background worker; concurrent
inspection or pending cleanup returns VIDEO_BUSY. Completion releases the
shared native read fence on the main thread, even after engine detachment
when the reply is dropped. A twelve-second cooperative worker budget spans setup, prefix scan (at
most eight seconds), metadata and cleanup. Late successful payloads fail;
native setup, reads and cleanup remain unverified and cannot be interrupted.

### Bounded iOS video inspection (draft)

The native inspector accepts the same restricted local assets as selected-frame
preview, runs one scan off the UI thread, and returns explicit busy or failure
responses. It inspects at most 1,800 compressed single-sample buffers using
the same rational timestamp conversion as preview, with an eight-second
cooperative scan deadline. Invalid or out-of-range timestamps and incomplete
reads fail without returning partial metadata. Nonadjacent duplicate rounded
timestamps and reordered presentation times invalidate monotonicity evidence
and suppress interval-derived FPS. This is prefix evidence, not decoded-frame
availability, sensor timing, whole-file validation or physical calibration.
iOS raster mapping remains unknown; native tests are not executed.


### Draft exact iOS decoded-luma preview

For a single H.264 format with full clean aperture, bounded encoded
dimensions and an exact right-angle track rotation, the selected-frame
channel attempts an AVAssetReader uncompressed NV12 video-range decode.
It requests a range beginning up to one second before the target, accepts
only the actual matching rational sample PTS, validates the output plane,
full aperture and upper-left orientation, and copies the selected luma
bins into a bounded upright grayscale PNG. At most 600 sample buffers and
an eight-second cooperative scan deadline (or the remaining portion of the
shared 12-second selected-preview budget, whichever is shorter) are permitted;
decoder-internal memory and blocking platform calls are not bounded by these
app limits.
The explicit iOS mapping differs from Android identity. Unknown aspect
prevents mapped metric preparation. Unsupported geometry, inability to add
the mapped output or completed scans without a rendered exact sample can
fall back to the unmapped image generator within the remaining budget.
Reader start failure and scan exceptions propagate. Unmapped/mapped transitions cannot
reuse annotation identity. No iOS device, decoded media or physical
validation; this path may be unavailable on some recordings.


### Draft iOS decoded sample-aspect reports

For mapped iOS luma previews only, the native code reads explicit horizontal
and vertical spacing from the eligible track's Core Media format-description
extension and the selected decoded Core Video image-buffer attachment.
Both reports retain separate provenance; no default square-pixel assumption,
display-size inference or track-to-decoder substitution is made. Invalid,
missing, fractional or out-of-range values become unknown. The shared Dart
contract compares rational ratios and refuses aspect-corrected coordinates
when reports are missing or conflict. Agreement may simply reflect metadata
propagation and is not independent physical evidence. Changed reports
invalidate compatible preview identity. Imported speed remains disabled;
actual decoded buffers, geometry and aspect require device validation.


### Draft iOS fixed-rate capture catalog

Keep advertised AVFoundation format ranges and separately identify exact
integral upper-duration endpoints from 60 to 240 FPS on rear physical
wide-angle 8-bit NV12 formats up to 4096 pixels per dimension. Fractional,
invalid or rounded durations are not promoted into fixed integer requests.
A format-specific session-local token preserves distinct candidates across
the existing Dart capability channel; native selection re-enumerates and
requires exact camera, token, dimensions and rate. This is a conservative
metadata subset, not a measured rate or guarantee of supported capture
configuration. The token is not persistent hardware identity; native iOS
capture and UI remain disabled pending session integration and validation.


### Draft iOS owned capture session configuration

An internal preparer re-resolves the selected format on a background
session owner, requires existing camera authorization, attaches one video
input and one uncompressed video-data output, and sets the supported active
format and equal native frame durations under the exclusive device lock and
session configuration bracket. No audio or second preview output is added.
The output requests the matching NV12 subtype, full rather than preview-sized
buffers, late-frame discard, no mirroring and stabilization off. After commit,
it checks exact rational duration, active format, input-priority preset and
output configuration. The serial sample callback queue and actual buffer
dimension/subtype guard are available for a subsequent recording owner.
This class does not start a session, make a file, claim capture timing,
or enable the channel/UI. Failure removes the owned input/output; it does
not restore previous external camera settings. The future owner must stop
other camera use, own lifecycle and drain callbacks before discarding.
Device support, post-start readback and physical timing are unverified.


### Draft iOS delivered sample timing

A native serial callback observer records real rational presentation timestamps
from delivered, format-checked video samples and counts AVFoundation drop
notifications separately. It rejects invalid/rounded/nonzero-epoch PTS and
checks adjacent intervals without inventing timestamps. Rejected samples and
drop notifications break adjacency; non-positive or unrepresentable intervals
invalidate the continuous span. Memory is constant and no buffers are retained.
The span and min/max intervals describe delivered output, not sensor cadence,
uniform rate, encoded frames, or an exact lost-frame count. This evidence is
not yet wired to a recording owner, file writer, Dart or the UI.


### Draft iOS bounded staged video writer

An internal serial-queue AVCAssetWriter primitive configures a video-only
H.264 MP4 with the selected raster, real-time input and no requested frame
reordering. It starts its source-time session at the first actual sample
PTS and appends unchanged, format-checked samples. Exact increasing PTS,
a 2,400-sample admission limit and ten-second PTS span bound are enforced
before append; rejection, backpressure or append failure stops admission
without app-side buffering or retries. Successful append is counted separately
from delivered callbacks and is not proof of encoded samples. Asynchronous
finalization requires two accepted samples and completed writer status,
yielding staged metadata only. The 40 Mbps average bitrate is a compression
target, not a file-size ceiling. Platform internal memory, blocking calls,
wall time, disk capacity and encoded duration remain owner/device concerns.
The future owner must provide exclusive private scratch storage, drain before
finalization, delete failures/stale output, and verify the file before handoff.
No capture lifecycle, Flutter channel, recording UI or speed is enabled.


### Draft iOS private capture scratch leases

The future single background capture owner can reserve one UUID-named
directory in the private app cache, with a nonexistent clip.mp4 destination.
A 256 MiB available-capacity preflight refuses allocation when insufficient;
the 128 MiB growing/finalized size check is cooperative, not a filesystem
quota. Startup recovery is limited to exact canonical capture-directory
names and expected regular clip files. Unknown names are untouched;
unexpected contents and symlinks refuse cleanup. Release is lease-specific
and retryable; it never recursively deletes nonempty directories. The lease
remains active through any retained-preview lifetime. No imported or saved
files are accepted. The app privacy manifest declares local capacity,
app-container metadata and existing elapsed-time API reasons; the complete
app/dependency privacy audit and device build remain pending. No capture
owner, timer, UI or file handoff is connected yet.


### Draft iOS capture sample sink integration

The prepared session can create a sink/writer from its exact resolved
format and a private scratch lease, then attach the retained delegate
before starting. The sink is initially disarmed; the future background
session owner must arm after successful post-start readback. While armed,
the same serial sample queue records delivered timing/drop evidence and
passes format-checked samples synchronously to bounded writer admission.
A writer or sample fault closes admission and reports once; later callbacks
are ignored. Finalization returns distinct delivered and writer-admitted
evidence, not encoded or sensor cadence. The owner must stop, detach and
drain before finish/abort; async completion cannot race a writer cancel.
This is an internal connection only: no running session owner, periodic
storage/time check, final media inspection, Flutter channel or UI yet.


### Draft iOS internal capture run lifecycle

A single internal background run reserves one scratch lease, configures
and attaches the exact session/sink, starts the session and checks running,
interruption and format readback before arming samples. A 250 ms cooperative
monitor rechecks configuration and file size; normal stop begins at eight
seconds of armed wall time, below writer admission bounds. Session
interruption/runtime/unexpected-stop and sample faults terminate capture.
Stop detaches and drains before writer finalization; cancellation during
finalization invalidates the eventual result rather than racing the writer.
Staged completion checks exact lease URL and positive bounded bytes, not media
contents or encoded timing. Failed cleanup retains ownership for retry.
This run is not connected to a process-level channel owner, foreground
permission/lifecycle bridge, file verification or UI. Blocking platform calls,
finalization latency, device timing and physical accuracy remain unverified.


### Draft iOS finalized capture file reconciliation

The writer now retains at most 2,400 rational timestamps for successfully
appended samples, not buffers. After staged URL/byte validation, a separate
serial verifier opens only the owned clip with local asset reference
restrictions. It requires one unprotected readable H.264 video track,
matching raster/full clean aperture/identity transform and positive exact
duration up to 11 s.
A complete compressed-sample reader must return exactly the admitted
count, with each actual PTS equal to its exact source-time offset from
the first admitted PTS (zero file origin). Missing, extra, reordered,
rounded or retimed samples fail rather than infer cadence. No decoded
frame verification or sensor timing is implied. Scan time is cooperatively
bounded to eight seconds, not blocking platform latency. The owner retains
the lease through verification, checks size again and discards cancelled
results only after the reader terminates. The strict zero-origin policy
may refuse recordings on some devices; no device or channel claim yet.


### Draft iOS process capture owner

A process-scoped serial owner holds one capture run and private clip lease.
A generation identifies terminal callbacks; one pending collect stops the
active run, or collects an already completed cooperative-limit result.
Collection is single-use; the exact returned URL must be released after
preview. Dispose cancels a running or finalizing run and waits for the
terminal callback before cleanup, rejects concurrent disposal, and resolves
a pending collector with cancellation. Failed cleanup retains the slot
for explicit retry. These are internal operations, not yet a Flutter
channel, foreground permission/lifecycle gate or preview retention bridge.
The future bridge must dispatch on this queue and return on the main thread.


### Draft iOS capture evidence contract (initial version 1)

Before staged success, the internal run validates a compact version-1
AVFoundation delivered-sample/writer/encoded evidence contract. Counts,
exact rational source and zero-origin encoded endpoints, encoded duration,
geometry and bounded file bytes stay distinct; drop notifications are not
lost-frame counts. Optional observed intervals/continuous span are omitted
when unavailable. No video bytes, timestamp arrays, nominal sensor rate,
or physical accuracy claim are serialized. The map is not yet sent over
a channel; strict Dart parsing and foreground integration remain pending.


### Draft Dart iOS capture evidence parsing

Version-1 iOS capture evidence can now be parsed as separate typed delivered,
writer and encoded records, without treating it as Camera2 cadence. The
parser checks bounded counts, exact rational source offsets, interval
extrema/span consistency, drops, encoded geometry/duration and file bytes. Both
exact extrema must fit the entire writer span when all adjacencies are
observed, even with drop notifications outside those intervals. With partial
coverage, the observed intervals must leave a positive unobserved span.
Drops still withhold continuous elapsed evidence and cadence comparison.
The optional recording envelope must identify iOS, include exact rounded
microsecond duration, agree on geometry, and carry no Android cadence.
Absent iOS evidence preserves compatibility; malformed evidence fails closed.
The iOS native recording channel is still not enabled; no sensor or decoded
frame cadence or physical speed is inferred.


### Draft iOS foreground capture authorization

The single-scene app now tracks active UIWindowScene generations from
UIKit notifications. An internal explicit video permission request does
not start capture; authorization is rechecked before a foreground token
is issued. The shared owner rejects missing/stale tokens at start and
collection, and the run rechecks before configuration, around blocking
session start, at monitor ticks, stop and staged success. Scene
deactivation/background/disconnect invalidates tokens and asynchronously
cancels uncollected work without deleting an already handed-off clip.
Cancellation remains cooperative; engine detachment, permission UI,
capture channel and actual device validation remain pending.


### Draft iOS engine-client isolation and recording envelope

The shared capture owner requires a unique future engine-client ID at
start and checks the same ID for collect, discard, retain/release preview
and dispose. A stale engine cannot collect or delete another client's
clip. Preview retention is an explicit lease state: generic disposal and
foreground cancellation preserve it; only an exact client and URI release
it after preview readers finish. Cleanup failure allows an exact retry.
The native response builder validates the reconciled evidence and selected
geometry, returns only a local MP4 URI, actual rounded duration and compact
iOS evidence, and labels the requested rate as profile metadata only.
The channel is not registered yet; engine detach, stale main-thread results,
retained reader teardown and actual device validation remain pending.


### Draft iOS debug-only recording channel

Debug builds register an engine-scoped Flutter capture plugin using the
existing camera method channel. Explicit permission, profile selection,
start, stop/collect, discard and dispose dispatch camera/file work to the
process owner. A main-thread reply ticket suppresses cancelled or detached
results; start and stop recheck the foreground generation before replying,
and stale collected output is released by exact client/URI. The plugin
publishes its instance for Flutter engine detach cleanup. Release builds
retain the unsupported recording stub. The iOS debug route, preview
retention methods/reader teardown and status stream remain unavailable;
no native or physical accuracy validation is claimed.


### Draft iOS reader quiescence before capture cleanup

A process-wide main-queue read barrier admits inspection and selected-frame
workers, including across engine replacements. Capture discard, stale
collected-result release and session disposal close reader admission and
wait for all admitted workers to leave their autorelease pools before
scheduling owner cleanup; admission stays closed until every cleanup
returns. Engine-local read scopes drop detached results without falsely
declaring their workers finished. Other local video requests may receive
a busy error during this conservative global fence. Blocking platform
calls remain cooperative. Preview retention methods and the iOS debug
route are still disabled until the handoff is connected.


### Draft iOS debug preview lease handoff

The debug channel accepts exact-URI retain/release operations. Generic
recording disposal preserves pending or retained preview leases. Explicit
preview release and engine detach wait for admitted native readers; detach
can join an in-flight disposal and retry failed disposal once. Foreign
clients cannot release the current lease. The iOS UI route remains disabled;
actual native execution and device/reference validation remain pending.


### Draft shared debug capture route for iOS

Camera setup and routing share one debug-only, non-web gate. On iOS only
fixed-rate bounded candidates with an exact native format token can open
the existing capture screen; native resolution is still authoritative.
Android's fixed-profile debug entry remains unchanged, and release iOS
capture remains unsupported. The shared clip card shows iOS delivered,
writer-admitted and reconciled encoded sample counts separately, exact
reported interval/span pairs and drop notifications (not lost-frame counts).
Missing evidence is explicit. No sensor FPS or physical speed is derived.
Failed native start/stop attempts request disposal before enabling a fresh
permission/retry. There is no live viewfinder or asynchronous native status
stream integration in this debug UI; native/device verification is pending.


### Draft iOS debug terminal status snapshots

A client-scoped read-only method reports pending (no terminal result yet),
ready (staged verified native result), failed, or inactive. It never
consumes the clip, supplies a URI or asserts the sensor is recording.
The debug screen polls only while awaiting collection, with one in-flight
read, generation-checked replies, and no new polls after a terminal or
unavailable snapshot, stop, suspension or disposal. Stop/collect remains
explicit and revalidates the native clip. Release and Android UI are
unchanged. Platform calls can block; this is a snapshot, not real-time
progress, native event streaming, or device validation.


### Draft native debug cleanup recovery

Start/stop failures and foreground suspension now invalidate old results
and block further permission/start actions until the disposal call returns.
A failed cleanup call leaves an explicit retry state, not silent success;
route disposal does not duplicate an already pending cleanup. The iOS
owner joins a same-client disposal already initiated by foreground loss,
shares the terminal cleanup result and rejects foreign clients. Android
still acknowledges disposal before its worker has completed; this is not
proof of Android file deletion or camera release. Native admission guards
remain authoritative. Device and lifecycle verification remain pending.


### Draft Android terminal disposal acknowledgement

Android dispose now waits for the current attempt's terminal worker
callback and completion of known unretained staged-file deletion. A
failed deletion keeps the exact file in a quarantined slot, blocking new
capture/preview until explicit retry. Concurrent manual discard and dispose
share the same in-flight deletion; stale completions cannot clear a newer
lease. Retained preview leases remain separate. Foreground cancellation
still preserves already-collected clips. This is terminal callback/file
acknowledgement, not proof of physical Camera2 closure: existing close
timeouts and lower-level recorder/preparation release failures need
separate evidence and recovery hardening. Device tests are pending.


### Draft Android capture cleanup quarantine

A close timeout or unconfirmed recorder/surface release or scratch deletion
now produces a typed terminal failure and permanently quarantines the
process capture lease. Permission, selection, start and disposal reject
that lease, including on a new route. The shared controller distinguishes
restart-required from retryable known-file cleanup. This is conservative
failure handling, not proof of camera closure. Restart or device behavior
is unverified; imported speed and production readiness remain unverified.


### Draft Android retained preview reader fence

Retained preview files are scoped to the capturing channel's client token.
Explicit release or engine detach closes process-wide native media read
admission, waits for admitted inspection/selected-frame or timestamp scan
calls to return, then attempts deletion. Generic dispose preserves retained
preview. Duplicate/foreign release cannot own deletion; stale frame replies
are suppressed after detach. Failed deletion keeps the slot for owner retry;
a detached failure may require process restart. This is call-return
ordering, not proof of physical codec release or a device lifecycle test.


### Draft Android collected clip cleanup coordination

The exact process capture lease remains held after successful terminal
recording until its pending/collected clip is deleted or transferred to
the retained preview slot. Failed deletion retains the lease for explicit
retry; a detached failed unretained deletion quarantines capture until
process restart. Both retained and unretained clip deletion use a bounded
(two-operation) serial cleanup batch behind admitted native readers. New
reads are blocked until that batch finishes, including when dispose and
engine detach request different clip deletions. This does not cover first
startup orphan recovery or establish physical codec closure.


### Draft Android detached retained cleanup recovery

Engine detach marks only its own retained clip and joins any deletion
already in flight. On failure, the worker can retry exactly once within
the same reader-fenced cleanup operation. New capture admission is blocked
while detached cleanup is unresolved. Success clears the slot; exhausted
or unadmitted detached cleanup keeps the file and requires process restart.
An attached client's failed release remains explicitly retryable, without
automatic retry. This is draft process/file ownership, not device validation.


### Draft Android startup scratch recovery coordination

First capture waits for the native reader fence before scanning the private
capture scratch directory. Only matching session clip files are removed;
unrelated files and directories are preserved. The process records successful
recovery once, retries on failure, and holds the capture lease while waiting.
A stale/cancelled attempt cannot open the camera after recovery completes.
The fence covers app-native inspection/preview calls, not physical codec
release or independent plugin readers. Directory listing is not streaming.


### Draft imported-video automatic motion candidates

Internal three-preview differencing proposes changed regions in the middle
image using same-polarity differences against both adjacent exact rational
sample candidates. It rejects incompatible rasters, large scene changes,
long gaps and excessive regions; it retains no image beyond the supplied
bounded luma inputs. Candidate centres/bounds are image evidence, not
object identity, class, confidence probability, sensor cadence or speed.
No UI integration or automatic acceptance yet; caller must verify the same
local source and decoded preview identity. Device validation is pending.


### Draft motion window retrieval

The preview session can request the immediately preceding and following
indexed samples sequentially around its current exact rational preview.
A recorded local-file stamp is required; source checks wrap the entire
scan and each native retrieval. Wrong timing or raster, a detected source
change, cancellation or session closure prevents returning a result.
The middle preview stays visible during the scan unless invalidated;
one temporary neighbor image is decoded at a time and disposed after
luma extraction. The busy gate blocks navigation and overlapping requests.
Returned regions remain tied to the middle frame identity and are not
accepted annotations. No UI or verified tracking/speed claim yet.


### Draft initial motion-region review

Calibrated tracking on an unannotated exact middle preview offers Find
motion regions when source and adjacent candidate prerequisites hold.
The scan is cancellable; the native request gate stays busy until return.
Candidate region buttons place an uncertain editable centre, not a saved
annotation; saving follows the existing point-review path with an extra
current workflow/frame check. Results and unsaved region drafts are
invalidated on source, session, frame, track/calibration or lifecycle
changes. Scene-change, overflow and no-motion results offer manual
placement. No inferred object class, identity, accuracy or speed.


### Draft numbered motion-region overlays

Motion-region bounds and their review-list numbers are drawn on the exact
middle preview, using the same contain-fit, zoom and pan transform as
manual point placement. Bounds are clipped to the visible raster; the
selected region is highlighted and the draft centre remains independently
correctable. The overlay is display-only and does not intercept taps or
save annotations. A stale result or incompatible frame is hidden. Dense
labels may overlap; these are changed regions, not classified objects.


### Draft movement consistency veto for appearance assistance

The next-sample appearance matcher still requires its independent patch
score and peak separation. When the immediately preceding indexed sample
also has an accepted point on the same raster/source, checked local-source
metadata and exact rational intervals are required. A constant-velocity
pixel prediction is used only to veto an inconsistent appearance match:
intervals must be positive and at most 100 ms with exact inclusive rational
ratio 0.5–2 before floating-point prediction; residual tolerance is 3 px
plus 25% of predicted displacement, capped at 8 px.
Known uncertain/rejected or invalid prior evidence falls back to manual
placement. Missing adjacent annotation gives an explicitly appearance-only
suggestion. A proposal is tied to the original immutable track snapshot;
any track edit invalidates it. The prediction is not an observation, identity
proof, confidence probability or speed, and does not resolve ambiguous
appearance peaks. No automatic acceptance or calibration claim.


### Draft adjacent reviewed patch continuity recheck

For a suggestion with adjacent accepted history, the session now retrieves
that prior sample using its exact rational timestamp and compares the
entire saved preview identity, including PNG digest and geometry. It reads
bounded luma and disposes the temporary neighbor before navigating forward.
The independently scored prior patch must locate the current accepted
position within 2 preview pixels; weak texture, ambiguous match, changed
imagery, invalid history or scan failure suppresses the next suggestion.
The next sample remains available for manual placement if it can be read.
Cancellation before the prior read completes skips the next request;
the session busy gate remains held until the outstanding read returns.
Detected local-source changes invalidate the session. No prediction becomes
an observation; the 2 px threshold and appearance scores are heuristics,
not identity proof or a probability. Missing prior annotation remains
explicitly appearance-only.


### Draft review-bound point saves

Manual saves recheck the editor's session, exact current frame, seek revision,
tracking mode, calibration and track snapshot synchronously before writing.
Appearance and motion drafts additionally require the exact currently active
proposal or scan result, including after user correction; no fallback to the
manual writer. Replacing review evidence resets the draft and removes old
corrections. This is an in-memory stale-state safeguard, not a fresh file
read or a claim of object identity or calibrated speed.


### Draft reciprocal appearance consistency

A forward patch match must now also return uniquely to the original seed
within 2 preview pixels using the candidate patch independently against the
actual previous raster. The same variance, correlation, peak-margin and
search-boundary checks apply in both directions. The existing exact earlier
reviewed link receives the same reciprocal check. A failure preserves the
next exact preview for manual review, never manufactures an observation,
and cannot be rescued by movement prediction. The session temporarily keeps
only the seed and one other bounded luma raster (each at most 640 × 640 bytes,
excluding decode buffers), then releases them; no additional native reads.
A reciprocal match does not prove identity or recover occlusion, and the
heuristic's latency and thresholds require validation.


### Draft interrupted tracking review

A verified target preview with failed appearance, prior-link or movement
checks now produces a typed, session-only interruption rather than a point.
The review explains the failed check; it does not infer occlusion or object
absence. Users can manually identify the same object or explicitly skip to
one subsequent indexed native sample without writing a coordinate. The
skip is guarded by the exact interruption, workflow and current frame;
seeking, cancellation, saving or changed track/calibration invalidates it.
No unattended reacquisition, interpolation, gap persistence or speed claim.


### Draft unresolved sample metadata

The explicit interrupted-review action records the exact unresolved frame
identity in the immutable in-memory track, without a coordinate. Points and
gaps share the 1,000-entry capacity and raster/source/timestamp safeguards.
Review can reopen a gap by exact imagery; only an accepted point on that
same identity resolves it. Uncertain/rejected corrections leave it intact.
A window containing unresolved samples cannot initiate evidence recheck;
select a narrower window or resolve the marked sample. No automatic speed,
identity recovery, persistent history of gaps or inferred occlusion.


### Draft unresolved-sample replay and diagnostics

Review includes accepted, uncertain, rejected and explicitly unresolved
samples in chronological order, using the same exact-identity decoder and
one active image. Only accepted points show a marker; every other disposition
is labelled, pauses paced review, and requires manual navigation or return to
editing. An unresolved marker takes precedence over an overlapping nonaccepted
point so the same saved sample is not replayed twice. Candidate coverage counts exact native
unresolved samples separately from uncertain/rejected-only and unannotated
samples; overlapping uncertain/rejected coordinates are not double counted.
Unresolved samples outside the candidate index are reported, and the
spanning measurement window continues to be blocked. No interpolation,
continuous playback, automated reacquisition or measured speed.


### Draft bounded unreviewed-sample queue

A complete window with a rational native timestamp index now offers up to
eight unannotated interior candidate times, ordered by time. Previously
reviewed points (including uncertain/rejected) and explicit unresolved gaps
are excluded; reviewing a sample exposes the next one. The queue only
requests a selected exact native preview and is bound to the current track,
index, session and seek revision. Users may explicitly mark any current
unannotated exact indexed preview unresolved, not only a failed suggestion.
No coordinate is generated by the queue, no batch decoding/caching or
subsequent automatic acceptance; it is a bounded manual review workflow.


### Draft bounded assisted review sequence

An accepted exact point can start an optional review of up to four next
samples. Each match still uses the existing reciprocal appearance and
reviewed-history gates and remains uncertain until explicitly reviewed.
Only saving an accepted point for the exact current proposal allows the
next request, using that newly accepted point as seed. Uncertain/rejected
saves, a missing proposal, stop/cancel, changed context, gap marking or
manual navigation terminate the sequence. No unattended chain, bulk
acceptance, inferred observations or identity/accuracy guarantee.

### Draft imported-preview profile policy

Each import snapshots its profile; changing the selector affects the next import, not retained evidence. Automatic permits generic motion-region and reviewed appearance assistance. Manual uses exact manual annotation, calibration and replay only; six specialized profiles also offer explicitly seeded shared appearance review (see below). Specialized classifiers are not implemented. The preview session itself checks the policy before any assistance request. No profile-specific thresholds or measured accuracy are claimed.

### Draft debug projected-rate diagnostic

A debug-only numeric diagnostic reuses the native-rational calibrated trajectory's linear fit over the entire selected window. It withholds the rate for incomplete candidate review, excluded points, unstable/reencoded timing metadata, quality issues, ambiguous one-bin displacement or incomplete/changed/nonzero-offset scene evidence. A zero-offset patch comparison does not prove a static camera. Values describe the calibration axis only, with no measured accuracy, release speed, confidence score or persistence.

### Draft debug validation export

A completed current exact-preview recheck can copy or save a versioned JSON validation report through the existing local report actions. Includes calibration, accepted review coordinates and preview PNG digests, native rational PTS (decimal string value and integer timescale), decoder geometry, comparison and quality diagnostics, and debug-rate status/value when eligible. Unavailable values remain null; nonaccepted points are counted but not represented as rechecked. Omits source URI, filesystem stamp details and video bytes. The report is not a history record or accuracy certificate. The user controls the clipboard/document destination, which may sync externally.

### Draft background preview tracking computation

The existing motion-region scan, forward/reverse template match and earlier reviewed appearance-link check run via Flutter compute with bounded luma and immutable metadata only. No native frame or image handle crosses the compute boundary. Native preview requests and state remain sequential; the busy gate stays held until the worker completes, and cancellation, changed review or source invalidation discards the returned proposal. Local source stamp checks bracket the worker. No new tuning, auto acceptance, background capture, specialized classifier or measured performance claim.

### Draft specialized-profile seeded review

The six imported specialized profiles now explicitly guide the user to select their ball or a consistent visible landmark and may use the shared reciprocal appearance and reviewed continuity gate only from an accepted exact-preview seed with a local source stamp. The generic unseeded motion scan remains unavailable in those profiles. Manual remains point-only, live specialized tracking remains unavailable, and no profile classifier, profile-tuned thresholds, auto-acceptance or calibrated accuracy is claimed.

### Draft reciprocal appearance diagnostics

Successful reviewed appearance proposals retain forward and reverse correlation, peak separation margins, and actual return offset; the editor shows these unitless patch scores and preview-pixel offset only for the original current suggestion. Manual corrections do not turn those scores into measurement confidence. No diagnostic is invented for failed, ambiguous or unverified reverse matches, and no score is persisted or used to relax existing thresholds.

### Draft exact native assistance gap gate

Before any automatic motion-neighbor or seeded next-frame request, the session checks both indexed rational PTS and the existing inclusive 100 ms limit in integer arithmetic. The motion and continuity gates reuse that check; the template matcher checks exact values when available (its standalone legacy preview-only fixture path still accepts two rounded-only keys). Mixed/missing timing cannot start session assistance. No threshold tuning, timing or identity accuracy claim.

### Draft unresolved-predecessor continuity veto

An explicit gap on the immediately preceding indexed sample is known unresolved evidence, not absent history. The continuity service refuses a proposal across it. The session bypasses patch computation and opens the next exact preview for manual recovery with an explicit reason; cancellation and source checks remain in force. A newly reviewed adjacent accepted pair can restart assistance without deleting older gaps. Target gaps invalidate proposals even without a track snapshot. No inferred recovery, fabricated coordinate or measurement eligibility is added.

### Draft Android capture-result evidence diagnostics

The debug clip card surfaces valid and invalid timestamp counts, frame-number discontinuities, non-increasing timestamp counts, failed captures, lost-buffer callbacks, aborted sequences, adjacent intervals and exact nanosecond extrema. A continuous result span and observed results/s appear only when the existing fault-free report gate passes. Exact integer feasibility checks now require both reported interval extrema to fit in the span, not just its average. Drop/loss callbacks are not missing-frame counts; these fields do not prove sensor timing, encoded/decoded cadence or accuracy.

### Draft native debug capture metadata export

Explicit clipboard or system-document export from a currently collected debug clip reuses shared JSON report actions. The versioned `debugNativeCapture` report separates reported container and profile values from Android capture results or iOS delivered/writer/encoded evidence; exact counts, nanoseconds, duration and PTS numerators are decimal strings, rational times use `[valueString, timescale]`, and missing values stay null. No source URI, camera identifier, native format token, video bytes or physical speed are included. Export does not retain the clip, create history, authenticate the evidence, or change release eligibility.

### Draft native debug MP4 copy export

Android and iOS collected debug clips expose an explicit **Save MP4 copy**
action before preview/discard, separate from the metadata-only JSON report.
The native owner validates the exact current local clip, Android streams its
bounded bytes and iOS stages a separate bounded private copy. The system
document picker returns saved/cancelled/error; generation fencing suppresses
stale route replies, and temporary export cleanup failure does not imply the
destination copy failed. No release action, automatic sharing, transcoding,
source retention or physical speed claim. SDK, provider and device validation
are pending; choose a local destination because a provider may sync files.

### Draft independently decoded iOS capture raster verification

The local capture comparator checks every FFprobe decoded frame's reported
width and height against the iOS encoded raster, separately from compressed
stream dimensions and timing summaries. Midstream disagreement vetoes an
otherwise agreeing result; local iOS probes require all per-frame sizes.
Older supplied references without frame dimensions remain summary-only,
with explicit unavailable raster evidence; partial coverage is not full
agreement. No native acquisition change, optical geometry, sensor or
physical validation is claimed.

### Draft bounded Android continuous result sequence

Camera2 metadata retains a fixed 2400-entry native relative offset buffer;
only a complete fault-free sequence is exported, as exact decimal-string
nanoseconds. No partial prefix, absolute clock origin or inferred callbacks.
Flutter and the local host check exact count, endpoints, ordering and
interval extrema. Host ordinal comparison of relative decoded/result
offsets is descriptive only, not a sensor/frame association or physical
accuracy claim. The host also reports an exact shared-phase nearest-tick
quantization hypothesis separately from exact offset equality. It compares
residual spread with the reference stream tick; boundary ties remain unverified
and equal sequence counts are required. This does not determine encoder
rounding or establish sensor alignment. Native/Flutter builds and device
verification pending.

### Draft independent local iOS capture format checks

The bounded local snapshot verifier additionally checks FFprobe's total
stream count, selected video codec and full reported stream display matrix
against the native single-track H.264 identity-transform capture contract.
A second stream, other codec or nonidentity matrix with agreeing timing/raster
summaries returns format disagreement. Separate diagnostics retain all checks
even when byte count or timing differs. Absence of a reported matrix is not
proof of all native geometry invariants. Android local comparisons now report
the single-stream and H.264 checks, even without Camera2 metadata, but do not
apply the iOS matrix gate. Android remains descriptive (exit 2); malformed
required local format evidence is invalid. Supplied references are unchanged.
No device or physical validation.

### Draft exact writer-sequence capture and reference comparison

The draft native channel and debug export preserve iOS contract version 2 with
the complete writer-accepted rational source PTS sequence. It checks
count, order, endpoints and compatibility with observed delivered interval
extrema, then compares exact zero-origin offsets with decoded PTS by ordinal
only if counts agree. A legacy version 1 report remains summary-only.
The Flutter parser preserves a bounded immutable sequence and validates the
same constraints. SDK compilation and actual device capture are pending.
No inferred missing sample,
sensor-clock alignment, frame identity or physical validation.

### Draft seeded execution and first-review evidence

Seeded preview assistance retains the first 256 completed executions and an
explicit omitted count. Standalone debug schema 3 reports the exact requested
and retained target identities, terminal outcome, offered or continuity-vetoed
reciprocal evidence, and the first current successfully saved human point or
unresolved mark. Navigation, cancellation and failed saves do not imply
rejection. The bounded local host comparator independently checks decoded PTS,
per-frame geometry dimensions and optional exact-frame target labels. It keeps
offered, vetoed and accepted-review errors separate and compares raw and saved
positions only on the same retained, visibly labelled execution, with explicit
candidate/compared counts. This is not automatic identity recognition, a full
review history, physical accuracy, or a calibrated confidence metric. Flutter,
native device and real independently labelled clip validation remain pending.

### Draft independent decoded-frame label bundle

A local host CLI exports up to four actual unrotated decoded PNGs from a
bounded MP4 snapshot, checking exact decoded rational PTS and raw raster
against FFprobe and recording clip/image hashes. It never reads proposal or
review positions and does not create target labels. Independent human
annotation, identity/occlusion evaluation and device validation remain pending.

### Draft independent target-label compiler

Explicit human visibility/coordinate annotations can be compiled from up
to 16 disjoint decoded-frame bundles against a fresh bounded local clip
probe. Exact ordinal/PTS/raster, clip and PNG digests and annotation identity
fields must agree; duplicate, unreviewed and invalid observations are not
inferred. Only explicit reviewed frames become ordered v1 target labels.
The compiled label output retains the verified clip SHA-256; local preview
and seeded attempt comparators reject mismatched bytes before diagnostics.
Legacy labels and external references remain explicitly digest-unchecked.
This checks evidence consistency, not image authenticity, independent
human conduct, accuracy or physical validation. Visual point authoring and
representative real clips remain pending.

### Draft local visual point authoring

A separate local Python/Tk reviewer opens one verified unrotated frame at
native pixel scale, with scroll-aware pixel clicks, explicit visibility,
correction/clear and bounded navigation. Only saved human observations are
compiled; no automatic labels or report proposals enter the editor. Real
desktop UI testing, independently reviewed real clips, identity/occlusion
evaluation and device/physical validation remain pending.

### Draft paired independent human review diagnostics

A bounded local host comparison verifies two explicit annotation documents
against the same decoded clip and PNG bundles. Reports exported-frame
coverage, visibility cross-tab (unlabelled separate), raw pixel deltas for
jointly visible labels and displacement deltas on jointly visible immediate
decoded neighbors with exact intervals. No interpolation, automatic consensus,
ground-truth or identity/physical accuracy claim; real review data pending.


### Draft independent bundle reproduction audit

A local bounded verifier re-decodes each ordinal of one supplied PNG
bundle from a single MP4 snapshot, checks exact reference PTS/raster and
compares newly encoded PNG SHA-256 with checked bundle digests. Detects
consistent-but-wrong substituted images; byte differences may also reflect
encoder/build differences, not necessarily different pixels. No app-report
binding, independent human conduct or physical validation established.

### Draft supplied-reference target raster checks

Independent trajectory-label comparisons now reject per-frame raster
disagreement, malformed dimensions or incomplete required dimensional
coverage for the calibration and decoded measurement window. Legacy
stream-only references remain explicitly marked with zero frame checks;
local decoded references report per-frame agreement and count. Neither
authenticates decoder imagery nor establishes physical accuracy.

### Draft cross-attempt preview digest consistency

The host seeded-attempt comparator detects distinct reported encoded-PNG
digests for the same exact rational PTS across all retained seed and target
frames. Affected executions retain timing/raster diagnostics, scores and
human decisions, but cannot contribute mapped points or localization errors.
They are partial unless separately disagreeing with the decoded reference.
This is conservative byte-identity consistency, not image equivalence,
authenticity, object identity or physical validation.

### Draft saved appearance decoded-neighbor timing gate

The independent label comparator now checks each saved appearance review
against the immediate next decoded PTS and unique rounded keys for both
seed and target across the full reference, including an out-of-window seed.
Ineligible rows retain review metadata but are excluded from appearance
localization and paired corrections; general accepted trajectory localization
is unchanged. Shared timing rule with seeded-attempt comparisons. No
device/image identity, calibrated confidence or physical validation.

### Draft historical seed raster gate

Saved appearance scoring also checks independent per-frame seed dimensions,
including historical seeds outside the measurement window. Missing,
invalid or disagreeing dimensions withhold affected appearance errors; the
row retains timing, scores, decision and visible-label evidence. Legacy
stream-only references remain explicitly marked. General trajectory label
localization is separate. This is not optical or image identity validation.


### Draft saved appearance encoded preview consistency

The label comparator shares exact-PTS digest conflict detection with the
seeded-attempt comparator. Conflicts between saved seed/target identities
and retained rechecked frames exclude only affected appearance errors,
not independent accepted trajectory localization. This is conservative
encoded-byte consistency, not image equivalence, identity or physical QA.


### Draft independent label candidate-count consistency

The supplied-reference label comparator now shares the existing native
candidate/accepted-count validation used by local decoded comparisons.
Contradictory reported counts cannot produce supplied-reference label
scores. Quality-absent reports retain explicit null candidate-count evidence.
No identity or physical accuracy follows from matching counts.


### Draft projected-rate retained timing reproduction

The standalone host rate verifier checks optional retained span and maximum
gap against the reported exact PTS subset after explicit exclusions.
Contradictory counts, exclusions, rounded keys and timing summaries reject
the evidence, while valid withheld rates remain withheld. Legacy reports
without timing fields retain their existing output. No external timing,
identity, confidence or physical speed validation is inferred.


### Draft projected-rate retained shape reproduction

The standalone host verifier reproduces reported retained backtrack,
perpendicular span and fitted residual RMS from exact retained PTS and
discrete calibrated points, including reports with withheld speed. Missing
legacy shape evidence is not inferred; explicit null requires fewer than
two retained samples. This independently checks reported math, not
measurement eligibility, tracking identity or physical accuracy.


### Draft independent preview grid sensitivity reproduction

The debug host verifier checks the projected sampling step and optional
one-bin calibration/endpoint edit scenario from reported crop, rotation,
sample aspect and coordinates. Bounded enumeration validates edit counts,
scale and endpoint ranges, without changing timestamps or inventing
measurement boundaries. This is numerical consistency, not physical QA.


### Draft independent robust filter membership reproduction

The host projected-rate verifier independently reproduces the bounded
long-baseline median/MAD retained-index rule when sample-step evidence
exists. Wrong declared exclusions reject evidence except explicitly
reported near-threshold numerical disagreements. This checks estimator
arithmetic, not target identity, confidence or physical speed.


### Draft independent trajectory quality issue reproduction

The host debug rate verifier independently checks reported mathematical
quality flags when all relevant summary fields exist. Exact retained PTS
and calibrated geometry reproduce count, span, boundary and gap checks
alongside displacement and shape warnings. Near-threshold geometric
disagreement is explicit; incomplete legacy summaries remain unchecked.
No physical accuracy or eligibility follows.


### Draft available projected-rate report gate checks

The standalone verifier rejects available rates contradicting reported
timestamp/source metadata, review counts, rechecked identities and counts,
scene summary or independently reproduced direction scenario. Omitted
legacy gates are explicitly unchecked when other gate evidence exists.
This is report-internal consistency, not source authentication or proof
of actual scene stability, speed or measurement eligibility.


### Draft available scene provenance consistency

Available debug projected-rate reports now check reference patch count,
possible bounded search votes, and the zero-change/zero-shift timestamp
contract where scene provenance fields are present. Missing legacy
provenance is explicitly unchecked. No actual scene or physical validation.


### Draft local scene pixel reproduction

Given exact digest-matched upright native preview PNGs supplied separately,
a bounded local FFmpeg/Python verifier independently computes textured
reference patches, changed counts and coherent shift summary from pixels.
The draft debug panel can stage this PNG set privately. This checks scene arithmetic,
not independently decoded native/source correspondence or physical speed.

### Draft exact preview bundle staging backend

After a complete recheck, a debug-only second pass streams up to 64
matching native PNGs under the session busy gate, with source stamp checks,
actual native PTS and identity matching. The private staging helper writes
timestamp-named PNG files and the paired JSON report to a fresh temporary
directory; incomplete attempts are deleted on normal exception/cancel paths.
A caller must provide an app-private cache parent and current-snapshot
guard. The debug panel now provides these and explicit staging/deletion.
No system document-picker transfer yet; Flutter/device validation pending.

### Draft debug preview bundle staging controls

Current, stamped exact rechecks can explicitly stage one bounded private
cache bundle. The panel distinguishes staging from export, supports
cancellation and deletion, hides stale paths, and attempts cleanup on
review close. Manual debugger retrieval only; crash recovery and native
document-picker transfer remain pending. No physical validation.

### Draft bounded preview archive backend

The private archive writer checks staged report bytes and PNG digests,
then packages up to 64 bounded previews and their JSON as regular-file
USTAR without extra dependencies or multiple-image retention. A local
host reader validates/extracts only the expected members and reproduces
scene arithmetic. Native document-picker transfer is not yet wired.

### Draft Android private archive transport

The debug-only Android document channel admits a bounded regular archive in
the exact preview/transfer cache layout and pins its descriptor until picker
completion or cancellation. It copies with a fixed buffer and exact length
checks. The Dart transport exposes Android support only; the preview UI does
not invoke it yet. Native compilation and device/provider QA remain pending.

### Draft Android preview archive save controls

A current staged debug bundle can explicitly save a bounded TAR through the
Android document picker. Before handoff the source stamp is rechecked; the
archive writer checks the exact paired report and PNG digests. The action
warns that images are sensitive and the selected destination may sync.
Preparation can be cancelled; after picker handoff only native completion
determines the outcome. Transfer directories are deleted on normal
completion/cancel/failure; the original private bundle remains for explicit
deletion or review-close cleanup. Cleanup failures require deletion before
retry. iOS archive transfer and process-death recovery are not implemented.
Flutter and native device verification remain pending.

### Draft iOS private preview archive document transfer

Both mobile debug builds expose the explicit staged archive action. The iOS
channel admits only a bounded regular cache archive in the expected layout,
copies it on a serial background queue into an independently owned private
temporary directory, and presents the existing document picker as a copy.
The native request retains the file through dismissal and cleanup, including
engine detach or scene disconnect; failures do not report a successful save.
The original staging remains owned by Dart. Process-death recovery and
actual iOS build/provider/device verification remain pending.

### Draft Android abandoned preview cache recovery

Before the first real debug preview staging request in a process, Android
runs a private cache recovery pass on a worker. Only recognized preview
directory names and exact report, timestamp PNG and optional transfer TAR
entries are eligible. Each layout is checked before nonrecursive deletions;
unexpected files, symlinks or failed cleanup block staging rather than
risk deletion of other data. A successful process-wide gate is retained
across activity/engine changes so later staging cannot erase live bundles.
This is lazy recovery on the next staging request, not launch-time cleanup;
iOS recovery and native/device verification remain pending.

### Draft iOS abandoned preview cache recovery

Both mobile debug staging flows now require native recovery acknowledgement
before creating a real bundle. iOS lazily checks its private cache and
temporary roots on a serial worker with a process-wide once gate. Only
recognized Dart bundle/transfer entries and UUID-named native picker
copies with their exact TAR child are eligible. Each candidate is validated
before nonrecursive deletion; unexpected entries or symlinks fail closed.
Native copy release also uses this restricted cleanup. Recovery is on the
next staging request, not at application launch. Native/device verification
remains pending; no physical validation.

### Independent local archive/source luma comparison

The host verifier `tools/verify_preview_archive_source.py ARCHIVE CLIP`
checks the exact archive identities and PNG digests, then selects actual
rational PTS in one bounded local MP4 snapshot and independently extracts
8-bit planar 4:2:0 luma (yuv420p or yuvj420p). It applies each frame’s reported crop/sample/rotation grid and reports exact pixel agreement or
descriptive differences; missing/ambiguous PTS and raster mismatch are
explicit. No tolerance, source authentication, native decoder calibration
or physical validation is inferred. Decoder range/conversion differences
can cause disagreement. Draft app reports now include the accepted frame’s own preview size and geometry (explicit null if unavailable). Legacy points lacking both fields use the calibration grid only as a labelled hypothesis. Explicitly unmapped frames are withheld from pixel comparison; conflicting duplicate geometry and incomplete fields fail closed. The existing app evidence plan still requires compatible rasters; this diagnostic does not enable mixed-grid speed or physical measurement.

### Independent compatible-preview geometry gate

Rate, scene-pixel, timestamp and target-label host diagnostics check the
app's same-raster evidence plan whenever accepted points report geometry.
Each supplied size, mapping kind, crop, sample, rotation and separate
track/decoder aspect ratio must agree with calibration. Explicit null is
not a missing field. Results distinguish complete compatible mappings,
complete unmapped evidence, partially reported fields, and legacy records
without per-point geometry; malformed or incompatible evidence is rejected.
The independent archive/source luma diagnostic remains able to inspect
different reported grids individually, without endorsing a mixed-grid rate
or scene comparison. No device or physical accuracy follows from the gate.


### Raw source luma extraction evidence

The archive/source host verifier checks the selected decoded Y-plane's
FFmpeg showinfo checksum against the extracted byte plane before mapping
the preview grid. It reports actual decoded pixel format and reported
color range (unknown or absent remains unknown), plus mean signed
preview-minus-source luma difference. Both limited/unspecified-range
yuv420p and full-range yuvj420p can be compared without normalization;
unsupported formats or missing/conflicting checksums are rejected.
The checksum is an extraction integrity diagnostic, not authentication.
Range conversion, PNG rendering and device-specific decoder differences
remain possible; only exact raw agreement is counted, with no automatic
range correction or physical accuracy claim.

### Draft native preview decoder color range

Android reports only the selected output format's explicit full or limited
range, otherwise unknown; its existing limited-range display fallback is
not substituted as metadata. iOS reports limited for the mapped path that
requires the actual video-range pixel buffer. Missing legacy evidence
remains absent. The typed Dart geometry and report preserve this field
and require compatible range evidence across a preview plan.

The host archive diagnostic reports whether comparable native/source range
metadata agrees, independently of raw numeric differences. Android's
preview PNG is RGB rendered from YUV (not a raw Y plane), so its grayscale
comparison to source Y is labelled RGB-derived. iOS uses a grayscale
rendering of sampled Y. Neither is proof of native raw-byte identity;
PNG rendering, range conversion, chroma and rounding can cause differences.
No range normalization or device/physical validation is claimed.

Draft Android geometry now separately records the effective RGB renderer
matrix (BT.601, BT.709 or BT.2020), whether it was selected from a recognized
decoder standard or used the BT.601 fallback, and the effective full/limited
range. Legacy reports remain unknown. These parameters describe rendering,
not independently verified source color or raw decoded pixel identity.

Host archive/source diagnostics can now additionally reproduce the reported
Android RGB renderer from independently selected planar 8-bit YUV420 source
data. All three extracted planes must match the decoded showinfo checksums
and selected rational timestamp/raster. The RGB comparison uses absolute
coded chroma bins, the reported effective matrix/range and Android rounding
and clamping; only explicit per-frame renderer evidence enables it. The
existing luma metrics and CLI exit status remain unchanged and may disagree
even when the separate rendererRgbComparison matches. This is a renderer
hypothesis over host-decoded samples, not decoder identity, HDR fidelity or
physical validation.

The archive/source output now includes `rendererRgbSummary` with total,
explicitly reported, compared, exactly matching, disagreeing and uncompared
frame counts. Its status is `notReported`, `partialOrDisagreement` or
`exactRgbAgreement` (all selected frames must be explicitly reported and
exactly match). The default luma status and exit code remain compatible.
Opt into the RGB exit criterion with `--comparison rgb`: 0 for complete
exact RGB agreement, 2 for any unavailable or differing frame, 1 for invalid
inputs or failed decoding. The report still includes both comparisons.
Synthetic lossless BT.2020 limited-range colored 270-degree crop/decimation
is now covered; no device color or physical validation is implied.

### Reciprocal appearance review admission

Draft Dart appearance-review attachment now requires the same actual
reciprocal matcher thresholds (both correlations at least 0.85, both margins
at least 0.08, bounded score domains and reverse residual at most 2 pixels)
and an exact positive rational PTS gap no greater than 100 ms. The tracker
and review use one Dart threshold contract. Manual review without proposal
evidence is unchanged. Host saved-review, proposed-attempt and
continuity-vetoed-match parsers reject scores below those successful-match
thresholds; attempt geometry also validates optional renderer/range
evidence. These checks only establish internal contract consistency, not
identity probability, authenticity, classifier support or physical accuracy.

### Draft geometry-bound saved appearance evidence

Saved reciprocal review seed/target records now retain their own preview
size and geometry, not just native PTS and digest. Host archive and label
readers validate complete matching pair geometry and geometry-aware
recheck flags. Legacy nested records retain key-only membership; their
label mapping is explicitly a calibration hypothesis. Different historical
reported rasters cannot supply coded localization errors using the current
calibration. No change to runtime assistance, automatic acceptance, physical
speed or confidence.

### Independently compared archived appearance images

The local archive/source diagnostic can explicitly include the extra
appearance-only PNGs selected for a private debug archive. It verifies each
selected digest, independently locates exact rational source PTS and
compares the reported raster with decoded luma or explicit renderer RGB.
Measurement rows/status remain separate. Opt-in exit success requires
nonempty and matching extra coverage as well as measurement agreement.
This is pixel comparison of archived members only, not physical validation,
identity confidence or assurance that all attempts were archived.

### Saved seed and target label diagnostics

Saved review diagnostics retain mapped original seed coordinates separately
from the final accepted point. The independent target-label document can
include a referenced historical seed outside the measurement window;
only appearance diagnostics use it. Per-review seed visibility/error and
matched seed/target localization summaries use the same conservative
timestamp, adjacency, digest-conflict and geometry gates. Missing or
nonvisible labels do not imply a position. This is localization evidence,
not target identity or confidence validation.

### Paired coded-pixel displacement diagnostics

Saved appearance reviews and retained seeded attempts now quantify
seed-to-target displacement error separately from endpoint localization.
Exact rational intervals and signed unrotated coded-pixel errors are
reported only when both endpoint mappings and independent labels qualify.
Proposed, accepted-review and continuity-vetoed groups remain separate;
legacy attempt schemas do not invent unavailable groups. No physical
speed, trajectory continuity or confidence claim follows from this metric.

### Exact sparse native-PTS independent frame export

The existing local FFmpeg/FFprobe label-frame exporter accepts up to four
explicit rational presentation timestamps, including nonconsecutive
decoded frames, without approximating to rounded time keys. The version-2
sparse manifest retains exact PTS, decoded ordinal, source and PNG digests;
existing version-1 ordinal pages remain supported by authoring and
reproduction. Missing, duplicate, ambiguous or raster-incompatible requests
fail closed. This is independent host decoding, not mobile device decoding
or physical accuracy validation.

### Draft native-time conflict feedback in manual review queue

The bounded unreviewed-sample queue detects occupied indexed keys whose
saved point or unresolved marker does not match the index's exact native
rational PTS. It reports unique conflicting keys in the current window,
including boundaries, separately from openable interior samples. The
panel shows the count and up to eight rounded navigation keys with
correction guidance, without treating conflicts as completed review or
silently replacing annotations. No tracking confidence or speed claim.

### Draft exact unresolved-marker recovery

After exact indexed preview retrieval, an explicit tracking-mode action
can replace a conflicting unresolved marker at the same rounded key with
a marker for the actual rational PTS and preview identity. This is not an
observation or an accepted point. It preserves the window and unresolved
gate; conflicts with any saved point, calibration, raster, stale snapshot
or missing/different indexed native PTS prohibit recovery. Same-native-time
digest differences cannot be silently rebound. Source/session guards
remain in the preview workflow; native device behavior remains unverified.

### Draft complete bounded Android compressed PTS inspection

Android owned recording finalization replaces its two-sample timestamp
check with constant-memory extraction of every reported compressed sample
PTS through extractor end. Encryption, partial-frame flags and known
nonpositive sample sizes (API 28+) invalidate the scan even after a valid
prefix, using the same metadata gate as Android selected decode and timestamp
navigation. Unknown size on older Android versions is not treated as zero.
Invalid late timestamps, fewer than two samples, excessive count and
cooperative deadline failure reject the
scratch recording through existing cleanup. The native stop response
contains separate count, min/max microsecond PTS and non-increasing
extractor-order transition evidence; reordered presentation is not
assumed to indicate sensor loss. Actual native build/device validation
remains outstanding.

The draft Flutter stop response now retains this optional Android inspection
as validated typed evidence, with explicit compressed PTS debug labels and a
separate optional decimal-string JSON section. Older stop responses remain
supported; mixed-platform/contradictory evidence is rejected. Host tooling
now validates and compares the optional section against independent
same-snapshot FFprobe compressed packet count, extrema and demux-order
transitions, with bounded probes and explicit fractional-microsecond
quantization uncertainty. It does not establish identical extractor order,
individual sample identity, sensor cadence or physical accuracy.

### Draft shared calibration arithmetic consistency

The shared estimator/calibrated trajectory admission gate now rejects
nonfinite or coincident endpoint geometry, scale inconsistent with the
entered distance and endpoint separation, direction inconsistent with the
actual ordered endpoints, and invalid calibration confidence metadata.
The interactive calibration factory rejects nonfinite or degenerate frame
sizes; the endpoint factory refuses underflowed/overflowed scale. Reversed
valid axes remain supported. This is arithmetic consistency, not validation
of camera perspective, entered distance or physical speed.

### Draft retained speed-fit timing gate

The recorded-style synthetic/debug estimator now rejects negative and
out-of-duration observation keys before filtering, and withholds both
release and average fit when retained adjacent observations span more
than 100 ms. This cap shares the existing preview assistance timing limit;
neither interpolation nor spatial outlier rejection can silently bridge
a longer interval. The generated constant-rate synthetic clip duration
now includes its last frame's interval. This is a conservative continuity
gate, not decoded or sensor timing evidence. Imported physical speed is
still not enabled.

### Draft selected-preview microsecond phase diagnostic

The independent decoded-PTS host comparison reports whether distinct integral
microsecond calibration/review PTS could share one hypothetical quantization
phase against uniquely eligible reference PTS. Missing/ambiguous matches or
nonintegral report times remain unresolved/not applicable. Exact rational
comparison status is unchanged; compatible phase is not evidence of decoder
identity, actual rounding behavior, sensor timing or physical accuracy.

### Draft live motion source-grid coordinates

The live changed-region detector maps centroid and horizontal extent from
anchored sample-grid coordinates to normalized source pixel indices
(`gridX * step / max(1, width - 1)`), without treating the final sampled
column as the source edge. Grid coordinates outside the claimed source
raster are rejected before component allocation. Grid coverage remains the
observed sample fraction. This does not establish orientation, displayed
preview crop/guide alignment, object identity or physical speed accuracy.

### Draft live guide stream continuity

Each image-stream callback is scoped to the geometry fence of the run
that registered it. Observed stream termination after streaming began
invalidates the run even if streaming resumes before another callback.
Callbacks from explicitly closed or invalidated runs are rejected before
the motion pipeline; an already-active stream prevents a new start.
Failed stream-start cleanup is attempted. Native plugin behavior,
frame-associated orientation, timing and physical accuracy remain unverified.

### Draft exact native-time selected output

The Android decoder now retains the native-time request intent and only
selects a decoded output with matching BufferInfo PTS for that request;
a greater output is not a substitute. Free seek keeps its first-at-or-after
policy. Missing exact output at EOS has its own error, while time/iteration
bounds and output-buffer release remain intact. Flutter enforces rational
PTS equality at the native adapter boundary, including iOS fallback output.
No assertion of native sample identity, timing accuracy or unique PTS.

### Draft iOS native-time selection boundary

The native iOS channel now carries the request's rational time and
exact/free intent through the mapped and fallback image retrieval paths.
It validates the actual returned CMTime and requires rational equality
for native-time requests before encoding a PNG. Equivalent fractions
are accepted, but equal rounded microsecond keys alone are insufficient.
Explicit time mismatch maps to FRAME_NOT_EXACT, without changing
free-seek, timestamp-index or fallback raster behavior. The Flutter
adapter still checks actual response time independently. No device or
sensor validation is established.

### Draft iOS mapped preview failure boundary

The mapped iOS reader now propagates start failure and requires
AVAssetReader completion when sample retrieval returns nil.
An exact native-time request that reaches the existing 600-step
mapped scan limit fails without another image-generator attempt;
free seeks retain the existing fallback on sample-budget exhaustion.
Unsupported mappings and completed scans with no rendered target
can still use the unmapped generator and its exact-time response gate.
The 600-step limit and single-sample processing remain unchanged.
A shared 12-second monotonic cooperative budget now covers asset/reader
setup, mapped scan (still capped at eight seconds), unmapped generation and
PNG preparation. Expired results fail instead of starting fallback or
returning a successful payload. Blocking native calls are not interrupted;
no device timing, hard response deadline or physical accuracy certification.

### Draft imported-video inspection payload validation

Flutter requires the native inspection fields instead of substituting
missing metadata or converting fractional sample counts and timestamps
to integers. Finite nonnegative nominal FPS, integer nonnegative metadata,
a bounded sample count, explicit flags and string warnings are checked.
The existing support gate also requires positive geometry, duration and
average interval, with at least four sampled buffers. Irregular but
increasing timestamps remain eligible for timestamp-based analysis.
This is a compressed-prefix eligibility check, not decoded-frame or
sensor timing verification.

### Draft Android import source and descriptor boundary

Android import rejects network/opaque/ambiguous file URIs before opening
media. Local-file syntax and regular-file checks are shared with selected
preview; the preview extension restriction is unchanged. For inspection,
both native readers use one opened file descriptor or one resolver-issued
asset descriptor. Known provider offsets and lengths are preserved and
invalid ranges rejected; unknown length requires zero offset. This avoids
passing URL or context/URI data sources to the media readers. Android
content providers remain metadata-only sources and may supply unavailable
or nonseekable content; this does not certify that a provider is offline,
that its bytes are immutable, or that decoded frames match its metadata.

### Draft Android selected-track timing metadata

Android reports positive selected-track duration in microseconds, using
the same duration for prefix sample bounds. If absent, duration remains
unavailable and preview eligibility fails; rounded container duration is
not a substitute. Finite track FPS takes precedence over a monotonic
compressed-prefix rate estimate. Invalid or unavailable track FPS can
fall back to that estimate, explicitly labeled; unknown remains unknown.
Advertised capture FPS is used only for a possible capture/track rate
discrepancy, not to promote a slow-motion playback track to high FPS.
This does not establish decoded-frame cadence, track geometry, sensor
timing, or physical accuracy.

### Draft Android selected-track dimensions and reader cleanup

Initial inspection, native timestamp indexing and selected-frame decoding
admit exactly one identifiable video track before selection. Separate audio
and metadata tracks are allowed; missing/blank media types and multiple
video tracks are rejected, avoiding ambiguous asset-level capture metadata.
Reported dimensions come from
that track only and use the shared preview cardinal-rotation transform
(absent rotation follows the existing zero-degree decoder default).
Invalid/missing dimensions or unsupported rotation fail instead of
borrowing container-wide retriever metadata. The reported dimensions
remain metadata, not decoded crop, optical aspect or sensor geometry;
oversized reported dimensions trigger a warning about the existing decoder limit.
Nested native reader cleanup attempts retriever release even if extractor
construction, work or release fails. SDK/device behavior remains unverified.

### Draft Android import cooperative worker deadline

One monotonic twelve-second budget begins before import URI validation and
native reader setup. The existing eight-second/1,800-buffer scan cap is
also enforced within the remaining total budget. Descriptor acquisition,
reader setup, shared track selection, capture metadata and post-cleanup
success are checked cooperatively. A late success is discarded after
both releases, not while a reader still holds the cleanup fence. This
cannot interrupt blocking framework/provider calls, establish a hard
wall-clock response deadline or verify device performance.
