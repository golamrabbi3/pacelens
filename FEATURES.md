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
| `/calibration` | `CalibrationScreen` | Manual side-on linear calibration for the loaded analysis model. |
| `/ball-selection` | `BallSelectionScreen` | Initial ball point review for the loaded fixture. |
| `/tracking` | `TrackingCorrectionScreen` | Manual trajectory correction and point filtering. |
| `/results` | `ResultsScreen` | Speed estimate, confidence, warnings, and save action. |
| `/replay` | `ReplayScreen` | Annotated trajectory replay over tracked observations. |
| `/history` | `HistoryScreen` | Local saved result list from Drift storage. |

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

- The user enters the real distance between two on-screen guide lines.
- Camera focus and exposure are locked when supported by the device.
- Frames are sampled to a compact luma grid.
- `OpenCvMotionTracker` detects the largest changed component between consecutive frames.
- `LiveSpeedDetector` detects left-to-right or right-to-left guide crossings.
- Speed is reported in km/h and mph after a valid crossing.
- Full-scene movement is rejected as too much motion.

The recording screen also exposes an AR-depth mode selector. The Dart-side `ArDepthPlatform`, `ArDepthMotionSample`, and `ArDepthSpeedEstimator` contracts exist and are tested, but native AR-depth sampling is not implemented. Android and iOS currently return unsupported AR-depth capability responses and unsupported start-session errors.

## Native Camera Capability Channels

`lib/core/platform/high_speed_camera_platform.dart` defines the high-speed camera interface.

Android implementation:

- File: `android/app/src/main/kotlin/com/w3artists/pacelens/MainActivity.kt`
- Uses Camera2.
- Enumerates back-camera constrained high-speed video sizes and standard FPS ranges.
- Returns profiles at 60 FPS or higher.
- Native recording commands return explicit unsupported/no-recording errors.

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

Imported-video metadata is loaded into the analysis workflow. Draft selected-preview channels now exist on both mobile platforms, but indexed decoding and frame-backed calibration/tracking are not wired into the UI.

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

These screens currently operate on the loaded synthetic model or imported metadata dimensions, not decoded imported-video frames.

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
- OpenCV changed-pixel centroid and coverage detection in `test/core/open_cv_motion_tracker_test.dart`;
- AR-depth capability parsing/channel errors and AR-depth speed estimation in `test/core/ar_depth_platform_test.dart` and `test/core/ar_depth_speed_estimator_test.dart`;
- speed estimation across synthetic speeds, noisy/outlier data, low FPS warning, duplicate timestamps, insufficient observations, interpolated point exclusion, and reversed movement in `test/core/speed_estimator_test.dart`;
- video inspection payload parsing and support checks in `test/core/video_inspection_result_test.dart`;
- calibration math and unit conversion in `test/core/calibration_math_test.dart`.

Run `flutter test` and `flutter analyze` before changing feature behavior.

## Known Gaps

- Both mobile platforms have draft on-demand selected-frame preview channels. Indexed sequential extraction, native verification and UI integration remain incomplete.
- Imported-video calibration, ball selection, tracking correction, and replay do not yet show real decoded frames.
- Native high-speed recording is a capability-query stub, not a recording implementation.
- Native AR-depth sampling is not implemented.
- Automatic cricket-ball tracking for imported footage has interfaces and low-level motion utilities but no production UI workflow.
- Replay uses drawn trajectory data rather than actual video frames.
- History has a list view but no detail/export/report flow.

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
The PNG header and timestamp are checked in Dart.
The source is not connected to calibration, tracking or replay, does not return
an invented frame index, and is not a sequential full-resolution decoder.
Android now seeks to a previous sync sample with MediaExtractor, decodes
through MediaCodec in flexible YUV420 mode, and selects the first eligible
decoded output at or after the requested time, using its BufferInfo PTS.
It converts only the bounded preview raster from cropped, strided YUV planes,
applies the container rotation and returns through the same PNG contract.
Color is a display approximation (no HDR tone mapping). Local self-contained
MOV/MP4/M4V files, source size, input buffer, output size and decode-loop
budgets are checked. Only one Android preview request can be active.
Unsupported formats/decoder errors are explicit; no requested-time or
metadata-retriever fallback. Build, device timestamp comparison and native
memory profiling remain unverified.

### Selected-preview session foundation (draft)

A single-video preview session manages bounded native requests, validates and
decodes one static PNG, discards stale/failed previews and disposes image and
codec handles. A reusable contain-fit transform maps preview coordinates.
A separate preview calibration model retains a measured-distance line for
the current import session only. It does not feed the estimator or history.
UI integration and native/Flutter verification remain pending.
