# PaceLens production development progress

Base: [PR #7](https://github.com/golamrabbi3/pacelens/pull/7),
`production/roadmap` at `079faef76ea66f0d2d57c780f4d1771143b769f4`.
PRs #1–#6 are integrated there. Main is not a development target.

Owner-approved [PR #22](https://github.com/golamrabbi3/pacelens/pull/22) integrated
PRs #8–#21 (all 28 commits preserved) at `c121721d914efcabed27a470296bc9f6ea7d46ad`.
Historical draft notes below describe verification at submission time; development
integration is not a release or device-validation claim.

## Increment 07 — selected video frame source

Review: [PR #8](https://github.com/golamrabbi3/pacelens/pull/8) — `production/07-native-frame-retrieval`
(draft; do not merge automatically). Planned next branch starts from this
branch while its PR remains open.

- [x] Separate typed selected-preview source and channel, with explicit
  native capability. No fabricated frame index or requested-time substitution.
- [x] iOS uses AVFoundation image generation off the UI thread, with actual
  image time, preferred orientation, zero time tolerances, bounded PNG output,
  single outstanding native request, and local self-contained media only.
- [x] Dart validates timestamps, image dimensions, PNG header and payload size.
- [x] Regression tests for channel capability, requested vs actual timestamp,
  invalid requests and payloads, and native errors (written, not run).
- [ ] Compile on Xcode/Flutter; verify timestamp against known sample PTS for
  constant/variable frame rate, B-frames, edit lists and rotated video. The
  generator's actual asset-timeline time is not yet independently validated
  against decoded sample PTS. Do not use this for speed estimation yet.
- [ ] Measure peak decoder memory, latency, timeout/cancellation behavior and
  repeated scrubbing on physical devices. Output and concurrency limits do not
  prove a bound on AVFoundation's internal allocations or decode duration.
- [x] Draft Android selected decode with actual MediaCodec output timestamps;
  see [PR #9](https://github.com/golamrabbi3/pacelens/pull/9). Device validation pending.
- [ ] Implement indexed sequential frame decoding, actual frame navigation and
  bounded cache; do not fabricate a frame index from nominal FPS.
- [ ] Wire real previews to calibration/manual selection/correction/replay, with
  verified preview-to-source coordinate transforms, zoom and error recovery.
- [ ] Native sensor timestamps and real high-FPS capture; device verification.
- [ ] Shared tracking with identity continuity and confidence: automatic,
  cricket, football, tennis, running, cycling, vehicle and manual.
- [ ] End-to-end calibrated speed estimation, reference comparisons,
  history/export, observability, performance and production release checks.

### Verification

- `git diff --check`: passed before submission.
- `flutter analyze`, `flutter test`, `flutter build apk`, `dart format`:
  unavailable (Flutter and Dart executables absent).
- No Xcode/Swift compiler or iOS hardware available. The native implementation
  and tests are unverified, so this increment must remain a draft.
- Source API verified against Apple's
  [actual image time documentation](https://developer.apple.com/documentation/avfoundation/avassetimagegenerator/copycgimage(at:actualtime:)),
  [frame tolerance documentation](https://developer.apple.com/documentation/avfoundation/avassetimagegenerator/requestedtimetolerancebefore)
  and [external reference restrictions](https://developer.apple.com/documentation/avfoundation/avassetreferencerestrictions).
  The synchronous image generator API is deprecated on newer iOS versions but
  intentionally retained for deployment compatibility and executed on a worker;
  migrate to the newer asynchronous API after target coverage and cancellation
  are verified.
- Function length exceptions: the existing AppDelegate channel-registration
  method received one registration call; unrelated legacy setup was retained.
  The test main is declarative Flutter test registration. Multiline typed
  validation/return expressions are retained for readability.
- No UI integration, physical accuracy claim, changes to credentials, publishing
  or merge into any branch.

## Increment 08 — Android selected video preview

Review: [PR #9](https://github.com/golamrabbi3/pacelens/pull/9) — `production/08-android-frame-preview`
(draft, stacked on [PR #8](https://github.com/golamrabbi3/pacelens/pull/8)).

- [x] Register Android on the existing preview channel without modifying
  the inspector or the UI.
- [x] Read local files by file descriptor, seek to previous sync sample and
  decode with flexible YUV420 MediaCodec output. Select the first nonempty,
  non-config output at or after the target and return BufferInfo PTS; no
  timestamp or image fallback. End-of-stream without a candidate is an error.
- [x] Restrict source dimensions to 4096 per side and compressed input buffer
  to 32 MiB. One active request, 2400 decode-loop iterations and 12-second
  polling deadline; release images, buffers, extractor and codec on exit.
  These limits are not a measured bound on internal codec allocations or
  blocking setup/teardown, and no cancellation API exists yet.
- [x] Sample directly into an at-most-640-pixel-per-side raster honoring YUV
  crop, row/pixel strides and chroma subsampling; rotate the preview and
  enforce 2 MiB PNG response. Color is approximate; HDR not tone-mapped.
- [x] Add native JUnit tests for preview geometry, padded/strided planes,
  neutral color, crop/chroma sampling and safe request validation
  (written, not run).
- [x] Generate reference clips and exact PTS manifest with FFmpeg/ffprobe
  (host tool verified). Device decoder comparison remains unchecked.
- [ ] Android Gradle compile and unit tests; actual hardware-codec decoding,
  repeated requests, rotation, malformed/oversized clips, memory/latency
  measurements and error behavior. Supported channel does not imply every
  codec/device is supported.
- [ ] Independent timestamp alignment against known media PTS, including
  edit lists and B-frames on both platforms; no speed calculation until
  frame-source timing is validated.
- [ ] Indexed frame navigation, real-frame calibration, manual
  selection/correction/replay, sensor timing/high-FPS capture, shared
  automatic/specialized/manual trackers, calibrated speed estimation,
  history/export, physical reference comparisons and release readiness.

### Verification

- `git diff --check`: passed.
- `python3 tools/generate_frame_preview_fixtures.py /tmp/pacelens-preview-fixtures`:
  passed using FFmpeg/ffprobe 7.1.6. Generated 38 CFR frames at 125 FPS,
  25 VFR frames and 38 rotated frames, all with B-frames. The manifest
  contains integral-microsecond frame PTS and forward-selection cases
  derived from ffprobe, not outputs from an Android device.
- `flutter analyze`, `flutter test`, `flutter build apk`, `dart format`:
  attempted, unavailable (executables missing). No Android SDK,
  Kotlin compiler, Gradle wrapper script, Xcode or device available.
  Do not merge as verified.
- APIs checked against Android developer documentation:
  [MediaCodec](https://developer.android.com/reference/android/media/MediaCodec),
  [BufferInfo](https://developer.android.com/reference/android/media/MediaCodec.BufferInfo),
  [MediaExtractor](https://developer.android.com/reference/android/media/MediaExtractor),
  [Image](https://developer.android.com/reference/android/media/Image),
  [MediaFormat](https://developer.android.com/reference/android/media/MediaFormat).
- Existing long `MainActivity.configureFlutterEngine` received one
  registration call; no unrelated legacy refactor. The new Gradle test
  dependency is JUnit 4.13.2, test-only. No runtime SDK/network dependency.
- Nothing was merged, published, or changed on main or production/roadmap.

### Device fixture procedure (pending)

Run the generator with FFmpeg 7+ (libx264 and ffprobe required); it produces
three small local MP4 files and `manifest.json`. Do not commit the video
files. On a device test harness call `pacelens/video_preview.frameAt` for
each manifest target and compare `actualTimestampUs` with
`expected_first_at_or_after_us`; a null expectation must yield a native
error on Android. Check landscape 320x180 and rotated portrait 180x320
images against their visual orientation. iOS uses different seek semantics,
so compare returned time to the actual sample PTS and imagery, not the Android
forward-selection expectation. Record device model, OS, codec, actual results
and peak memory. Host fixture generation alone does not validate either
native implementation.

## Increment 09 — selected-preview session and calibration foundation

Review: [PR #10](https://github.com/golamrabbi3/pacelens/pull/10) — `production/09-preview-session`
(draft, stacked on [PR #9](https://github.com/golamrabbi3/pacelens/pull/9)).

- [x] One-video preview session: request one native frame at a time, expose
  requested vs actual time, reject out-of-video times and unsupported file
  URIs, discard previous previews on seek and late results on disposal.
- [x] Decode one static PNG, check decoded dimensions and explicitly dispose
  codec/image handles. No global ImageProvider cache or frame index synthesis.
- [x] Centered contain-fit viewport transform rejects taps in letterbox bars
  and maps coordinates in the actual bounded preview raster.
- [x] PreviewCalibration domain model uses shared CalibrationMath, URI,
  actual timestamp and raster size; isolated from estimator and history.
  Reimport clears it and stale session saves are rejected.
- [x] Add unit tests for transform, request concurrency/lifecycle/errors,
  calibration bounds and state isolation (written, not run).
- [x] Draft reusable preview viewport, seek and calibration editor wired to import in [PR #11](https://github.com/golamrabbi3/pacelens/pull/11).
- [ ] Native verification, indexed navigation, source-coordinate mapping,
  manual tracking/correction/replay and all remaining roadmap priorities.

Verification: `git diff --check` passed; generated test-only 120x80 PNG
fixture dimensions, CRCs and decompressed RGB payload checked with Python.
Flutter/Dart unavailable, so analyze/test/build/format attempts could not run.
The image lifecycle contract was checked against Flutter's
[Codec.getNextFrame](https://api.flutter.dev/flutter/dart-ui/Codec/getNextFrame.html)
documentation. No UI, device or physical accuracy claim. Existing workflow
copyWith declaration gained one field without unrelated refactor. No new
runtime dependencies, no merges, and no changes to main or production/roadmap.

## Increment 10 — real-frame preview and session calibration UI

Review: [PR #11](https://github.com/golamrabbi3/pacelens/pull/11) — `production/10-real-frame-calibration`
(draft, stacked on [PR #10](https://github.com/golamrabbi3/pacelens/pull/10)).

- [x] Import opens a separate local selected-frame preview route. Seek
  slider and millisecond input request one frame only when confirmed; show
  actual native image time separately from requested time, never nominal-FPS
  frame indices. Busy/unsupported/failed requests are explicit.
- [x] Reusable RawImage viewport and overlay align with centered contain-fit
  image, reject letterbox taps, and map A/B endpoints to actual bounded
  preview-pixel coordinates. No points or measured distance are prefilled
  for a new frame. Shared CalibrationMath validates the measurement.
- [x] Store draft preview calibration only for the current import session;
  restore it on the same actual frame and replace it on new save. It remains
  isolated from source-pixel calibration, observations, speed and history.
- [x] Widget regression tests for explicit seeking, letterbox tap rejection
  and preview calibration save (written, not run).
- [ ] Flutter compile/analyze/test/widget rendering and screenshots.
- [ ] Native device timestamp alignment and verified preview-to-upright-
  source mapping (crop, pixel aspect ratio, rotation, mirroring), zoom,
  memory/latency. Preview pixels are NOT assumed to equal source pixels.
- [ ] Content URI import access/copy lifecycle, native cancellation and full
  indexed frame navigation. Seeking is not frame stepping; Android near-end
  seeks can fail when no subsequent frame exists.
- [ ] Real-frame motion/object selection, correction and replay, calibrated
  speed, native sensor timing/high-FPS capture, shared tracking modes,
  history/export, reference and production validation.

Verification:

- `git diff --check`: passed; `flutter analyze`, `flutter test`,
  `flutter build apk`, `dart format` attempted, unavailable (SDK absent).
  No screenshots or device measurements were produced. Native verification
  in PRs #8 and #9 and unit tests from PR #10 remain pending.
- Image ownership verified against Flutter's
  [RawImage.updateRenderObject](https://api.flutter.dev/flutter/widgets/RawImage/updateRenderObject.html):
  the render object owns a clone while the session owns its original image.
  Declarative Flutter build trees and test registration are kept together
  for readability; existing route/import build declarations gained a CTA
  and route without unrelated restructuring.
- No runtime dependency, cloud service, credential changes, merges or
  physical accuracy claim. Preview calibration is current-session only,
  not durable across app restarts or file replacement.

## Increment 11 — manual preview point model and identity

Review: [PR #12](https://github.com/golamrabbi3/pacelens/pull/12) — `production/11-manual-preview-track`
(draft, stacked on [PR #11](https://github.com/golamrabbi3/pacelens/pull/11)).

- [x] Preview identity uses actual native image timestamp, raster dimensions
  and SHA-256 of the bounded PNG. Frame owns immutable encoded bytes.
  Calibration restoration requires the same identity; this is not a verified
  source-frame index, media file fingerprint or timestamp proof.
- [x] User-placed point model stores explicit accepted/uncertain/rejected
  labels, actual image timestamp and pixel coordinates. No guessed frame
  index, numeric confidence, inferred observation or physical estimate.
- [x] Sorted immutable bounded track (max 1000 points, no image retention),
  rejecting timestamp collisions with different imagery, incompatible raster
  and different source URI. Current imported session/anchor calibration
  enforced. Reimport clears track and rejects stale writes/deletes.
- [x] Regression tests written for identity, immutable input, point bounds,
  capacity, replacement, collisions, session isolation and no speed result.
- [ ] Wire manual placement/correction and exact-image review UI; native
  PTS/geometry validation, indexed navigation and calibrated estimation.
  Remaining capture/tracking/history/export/release work unchanged.

Verification: `git diff --check` passed; alternate test-only PNGs' CRC,
dimensions, decompressed RGB payload and SHA-256 verified with Python.
Flutter/Dart unavailable (analyze/test/build/format attempted), so draft.
Existing locked `crypto` 3.0.7 promoted to direct dependency for local
SHA-256, no version change or new network service; dependency resolution
pending SDK. Existing workflow copyWith declaration extended without an
unrelated refactor. No merge/publish or changes to main/production/roadmap.

## Increment 12 — manual point editor and saved-frame review

Review: [PR #13](https://github.com/golamrabbi3/pacelens/pull/13) — `production/12-manual-point-review`
(draft, stacked on [PR #12](https://github.com/golamrabbi3/pacelens/pull/12)).

- [x] Import preview now has a Track object editor after saving calibration.
  Explicit user tap to place/correct the same object's centre and save as
  accepted, uncertain or rejected. No prefilled object positions or inferred
  confidence. Shared contain-fit viewport ignores letterboxed taps.
- [x] User can delete saved points or reopen them from a bounded lazy review
  list. Requests seek to actual saved time; compare full preview identity
  before showing the saved annotation. Different returned imagery hides
  editing/annotation instead of mislabeling another frame.
- [x] Seek field follows a reviewed target; busy requests disable review
  navigation. Current import metadata checked before presenting editors.
- [x] Widget regression tests written for placement, letterbox rejection,
  anchor identity mismatch, seek synchronization and saved-point actions.
- [ ] Flutter compile/analyze/test and UI screenshots; native/device
  verification from earlier PRs remains pending. Exact PNG hash matching
  can reject visually identical re-encoded images; it is not source identity.
- [ ] Indexed transient frame navigation, release semantics, verified native
  PTS/source mapping, zoom, continuous frame-backed replay and estimator
  integration. No physical timing or accuracy claim.
- [ ] Native sensor timing/high-FPS capture, shared automatic/specialized
  tracking, identity continuity/confidence, history/export and release QA.

Verification: `git diff --check` passed. Flutter/Dart SDK absent;
analyze/test/build/format attempted but unavailable. Unit/widget tests
and runtime rendering unverified. The UI is draft; no screenshot or
physical reference data. No runtime dependency beyond PR #12, no merges,
publish or changes to main/production/roadmap. Existing Flutter build
trees are declarative; no unrelated legacy refactors.


## Increment 13 — bounded native sample timestamp candidates

Review: [PR #14](https://github.com/golamrabbi3/pacelens/pull/14) — `production/13-timestamp-candidates` (draft), stacked on
[PR #13](https://github.com/golamrabbi3/pacelens/pull/13).

- [x] Local first-video-track PTS scanning via MediaExtractor (Android) and
  compressed AVAssetReader output (iOS); no pixel transfer, FPS arithmetic,
  partial-list fallback or frame identity assertion. Same single-worker gate
  as selected preview. Retains at most 12,000 distinct timestamps; checks
  an eight-second scan budget between reads, not a hard native IO timeout.
- [x] Dart immutable bounded index validates native payload against imported
  duration and ascending unique integer microseconds; binary-search strict
  neighbours. Shared local video URI check; existing free seek unchanged.
- [x] Regression tests written for ordered/irregular PTS, boundaries,
  malformed/duplicate/oversized payloads, immutable data, channel failures
  and Kotlin accumulator. FFmpeg fixture generator now compares reordered
  compressed packet PTS against decoded PTS (see verification).
- [ ] Wire index into preview session with explicit load and exact returned
  timestamp enforcement; native sample-to-image comparison, edit-list
  behavior, release semantics, source-raster mapping, stepping and replay.
- [ ] Calibrated estimator, capture with sensor timing, shared tracking
  modes/identity/confidence, local history/export, release and physical QA.

Verification: regenerated local CFR125, VFR and rotated H.264 fixtures via
FFmpeg/ffprobe; 38, 25 and 38 decoded PTS respectively. Packet order was
nonmonotonic and the sorted packet PTS exactly matched decoded PTS for all
three generated files. This verifies fixture references only, not Android
or iOS reader behavior on devices. `git diff --check` passed. Flutter/Dart
(analyze/test/build apk/format attempted), Kotlin/Gradle and Swift SDK absent;
all app/native tests and builds remain unverified, so draft. Test registration and fixture manifest literals are declarative.
No new dependencies, network, credentials, publishing or merging.


## Increment 14 — exact sample candidate navigation

Review: [PR #15](https://github.com/golamrabbi3/pacelens/pull/15) — `production/14-exact-preview-navigation` (draft), stacked on
[PR #14](https://github.com/golamrabbi3/pacelens/pull/14).

- [x] Explicit sample timestamp loading from the native source, with the
  preview session's existing single-request busy gate. Scan retains the
  current image and has independent failure/retry state; free seek unchanged.
- [x] Previous/next candidate buttons use strict neighbours of the actual
  preview time, or requested time if no frame is shown. Exact requests require
  index membership and native actual-time equality; mismatch cannot render
  the image or open annotation tools. No automatic candidate skipping or
  invented frame number. Failed candidates can be retried.
- [x] Precise seek field follows a new seek even when target equals the old
  request. A replacement import recreates the one-video session, discards
  old candidate metadata and prevents old late responses from being retained.
- [x] Regression tests written for scan opt-in, retry, concurrency, disposal,
  exact mismatch, boundary buttons, seek-field synchronization and replacement
  import. Saved-point state is not modified by candidate navigation.
- [ ] Native sample/image timestamp equivalence (edit lists, VFR, rotation),
  device memory/latency, image geometry and coordinate mapping. Exact
  microsecond equality is a conservative gate, not source-frame identity proof.
- [ ] Release/measurement window, zoom, frame-backed replay, calibrated
  estimator, sensor timing/capture, automatic and specialized tracking,
  confidence/identity continuity, local history/export and release QA.

Verification: `git diff --check` passed. Flutter/Dart absent; analyze/test/
build apk and format attempted but unavailable. Unit/widget tests written
but not executed, no screenshots or device/reference timing evidence.
Draft only. Existing and new declarative widget trees and test registrations
are kept intact; no unrelated refactors, dependencies, paid/cloud services,
credential changes, app publishing or merges.


## Increment 15 — manual measurement window

Review: [PR #16](https://github.com/golamrabbi3/pacelens/pull/16) — `production/15-measurement-window` (draft), stacked on
[PR #15](https://github.com/golamrabbi3/pacelens/pull/15).

- [x] Explicit measurement start/end in session-only preview track; exact saved
  accepted image identity and strict chronological ordering. Partial selection
  has no video span or eligible points. Inclusive selection contains only
  accepted points in the user-selected window, not automatic confidence.
- [x] Reusable controls display selected times, video-time span and accepted
  point count. The active decoded image must match its accepted saved point;
  review mismatch and busy state disable selection. No inferred release,
  impact, speed or observation frame index.
- [x] Existing exact accepted correction retains selected frame; reject,
  uncertain or delete a boundary clears the whole window. Clear preserves
  annotations, stale imports reject writes and reimport resets track/window.
- [x] Regression tests written for boundary validity, inclusive filtering,
  partial selection, correction/invalidation, reimport, no speed/history
  result and widget actions. No change to the estimator or physical timing.
- [ ] Verified native timestamp/source geometry, zoom, exact-identity
  frame-backed replay, and calibrated measurement with explicit quality gates.
- [ ] Capture/sensor timing, shared automatic/specialized tracking,
  confidence/identity continuity, local history/export and release QA.

Verification: `git diff --check` passed. Flutter/Dart unavailable;
analyze/test/build apk/format attempted but not executed. Unit/widget tests
are unverified and no UI screenshots or physical validation are available.
Draft only. Declarative widget trees/test registration retained. No new
dependencies, network services, credentials, publishing or merges.


## Increment 16 — exact accepted-point replay

Review: [PR #17](https://github.com/golamrabbi3/pacelens/pull/17) — `production/16-exact-frame-replay` (draft), stacked on
[PR #16](https://github.com/golamrabbi3/pacelens/pull/16).

- [x] Saved-frame retrieval now requires the actual timestamp, raster and
  encoded PNG digest before image decoding, for saved-point review and
  replay. A mismatch leaves no frame or editable annotation.
- [x] Read-only replay of accepted points in the explicit measurement
  window, with previous/next/retry and 500 ms paced review after each
  successful load. Stops at the end or first mismatch/failure, pauses on
  loss of foreground activity; not continuous or real-time video playback.
- [x] Shares the existing one-request/one-retained-image preview session,
  never queues/caches images or adds observations. Changes to the import
  or track invalidate the replay; timer cancelled on pause/dispose. Marker
  is current-frame only; no cross-frame trajectory inference.
- [x] Regression tests written for exact identity mismatch, chronological
  accepted selection, stale track rejection, pause/failure/disposal,
  read-only overlay and retry.
- [ ] Native sample/image timestamp equivalence, source geometry, zoom,
  continuous replay (if needed), calibrated estimation and device QA.
- [ ] Capture/sensor timing, shared automatic/specialized tracking,
  confidence/identity continuity, local history/export and release QA.

Verification: `git diff --check` passed. Flutter/Dart SDK unavailable;
analyze/test/build apk/format attempted but could not execute. Tests and UI
rendering unverified; no screenshots or device/reference timing evidence.
Draft only; no dependencies, service changes, credentials, publishing or
merges. Existing declarative widget trees/test registration remain intact.


## Increment 17 — Android decoder raster geometry

Review: [PR #18](https://github.com/golamrabbi3/pacelens/pull/18) — `production/17-preview-geometry` (draft), stacked on
[PR #17](https://github.com/golamrabbi3/pacelens/pull/17).

- [x] Android reports actual decoder luma dimensions, crop, pre-rotation
  sampled size and rotation. Direct indexed clockwise rotation writes the
  bounded upright raster without allocating a second rotated bitmap.
- [x] Strongly typed Dart geometry validates integral bounds, crop, fit and
  upright dimensions, maps a preview pixel to the discrete decoder luma
  sample chosen by the writer. It is not subpixel, file-aperture or sensor
  geometry. Unknown payload remains unknown (including iOS).
- [x] Exact image identity includes mapping where present. Calibration and
  manual tracks reject same-size geometry changes and known/unknown mixing;
  editor refuses mismatched writes. Unknown/unknown is preview-only.
- [x] Regression tests written for rotations, crop/decimation, malformed
  metadata, exact identity, track/workflow and editor rejection.
- [ ] Validate Android device pixel aspect, crop/plane semantics, orientation,
  memory and timing. Implement verified iOS aperture/pixel-aspect/transform
  mapping. Native timestamp equivalence, file identity continuity, zoom
  and calibrated estimation still pending.
- [ ] Capture/sensor timing, shared automatic/specialized tracking,
  confidence/identity continuity, local history/export and release QA.

Verification: independent NumPy reference rotation/decimation checks matched
1,743,432 sampled positions across five asymmetric/cropped/downsampled
raster cases and four rotations. This checks the reference mapping math,
not execution of Dart/Kotlin or device behavior. Android
[MediaFormat rotation documentation](https://developer.android.com/reference/android/media/MediaFormat#KEY_ROTATION)
describes output-surface rotation; our no-surface raster writer explicitly
applies rotation. `git diff --check` passed; Flutter/Dart, Kotlin/Gradle
and device SDK unavailable; analyze/test/build/format attempted but not
executed. Draft only; no screenshot, physical accuracy or iOS mapping claim.
Declarative payloads/widget trees/test registration retained. No new
dependencies, service changes, credentials, publishing or merges.


## Increment 18 — local source change detection

Review: [PR #19](https://github.com/golamrabbi3/pacelens/pull/19) — `production/18-local-source-continuity` (draft), stacked on
[PR #18](https://github.com/golamrabbi3/pacelens/pull/18).

- [x] Supported local-file imports retain a session-only resolved-path,
  byte-size, modification-time and metadata-change-time stamp. Native
  inspection must return the requested URI and the same stamp must be
  readable after inspection.
- [x] Selected-frame retrieval (including exact review/replay) and optional
  timestamp scans compare the stamp before native work and after completion,
  including native failures. A mismatch or unavailable file permanently
  invalidates that preview session, releases its image/index, hides the
  editing/replay UI and instructs the user to reimport.
- [x] Regression tests written for local stat changes/missing/empty files,
  native import payload and stamp changes, content URI compatibility,
  changed files before/during frame retrieval and failed scans, and index
  invalidation. Unstamped legacy/test metadata remains preview-only.
- [ ] This is advisory metadata continuity, not cryptographic identity,
  immutable file ownership or an atomic read lock. Same-stamp replacement,
  change-and-restore races and changes between operations are not excluded.
  Device file-picker access and file timestamp granularity need validation;
  consider stable native file handles or bounded streaming content identity
  before persisted evidence or production estimation.
- [ ] Verified iOS geometry, Android device orientation/pixel aspect,
  native timestamp equivalence, zoom, calibrated estimation and device QA.
- [ ] Sensor timing/high-FPS native capture, shared automatic/specialized
  tracking, confidence/identity continuity, local history/export, release QA.

Verification: Dart [FileStat.stat](https://api.dart.dev/dart-io/FileStat/stat.html),
[changed](https://api.dart.dev/dart-io/FileStat/changed.html) and
[resolveSymbolicLinks](https://api.dart.dev/dart-io/FileSystemEntity/resolveSymbolicLinks.html)
API semantics checked. `git diff --check` passed. Analyze, test, debug
APK build and Dart formatting attempted; Flutter/Dart SDK unavailable, so
none executed. No screenshot or physical validation. Draft only. Existing
inspection-map construction and test registrations/assertion sequences are
declarative exceptions to the function-length limit. No new dependencies,
media copies, services, credentials, publishing or merges.


## Increment 19 — bounded preview zoom and pan

Review: [PR #20](https://github.com/golamrabbi3/pacelens/pull/20) — `production/19-preview-zoom` (draft), stacked on
[PR #19](https://github.com/golamrabbi3/pacelens/pull/19).

- [x] Shared calibration, object annotation and accepted-point replay
  viewport now provides 1×/2×/4× magnification, bounded drag-to-pan and
  fit/reset. A replacement decoded preview resets the view; replay remains
  read-only. Panning is disabled at fit to preserve screen scrolling.
- [x] One contain/zoom/pan transform positions the raster and overlays and
  converts taps back to the existing preview-pixel coordinate system.
  Letterbox, off-viewport taps and out-of-range transforms are rejected;
  panning clamps each axis independently and retains fixed-size markers.
- [x] No extra native frame requests, enlarged decode or image cache.
  Nearest-neighbour magnification exposes the already decoded pixels; it
  cannot increase source resolution, timestamp precision or measurement
  accuracy. Drag gestures must not create observations.
- [x] Regression tests written for crop/letterbox mapping, bounded pan,
  invalid scales, tap versus drag, view reset and read-only behavior.
- [ ] Verify native media timing, iOS geometry, Android orientation/pixel
  aspect, picker permissions and immutable source continuity. Validate
  zoom gestures, accessibility and precision on devices before release.
- [ ] Shared calibrated estimation, sensor timing/high-FPS native capture,
  automatic/specialized tracking, confidence/identity continuity, local
  history/export and release QA.

Verification: independent Python reference checked 108,000 visible coordinate
round trips across six image aspect ratios, four viewport sizes, three zoom
levels and fifteen pan positions, including bounds. This is math validation,
not Dart/Flutter execution. Flutter [tap](https://api.flutter.dev/flutter/widgets/GestureDetector/onTapUp.html)
and [pan](https://api.flutter.dev/flutter/widgets/GestureDetector/onPanUpdate.html)
gesture contracts checked. `git diff --check` passed. Flutter and Dart SDK
unavailable; analyze/test/debug build/format attempted but not executed.
Draft only; no rendered screenshots or physical evidence. Declarative
widget trees and test registrations/assertion sequences are exceptions
to the function-length limit. No new dependencies, credentials, media copies,
service changes, publishing or merges.


## Increment 20 — measurement-window evidence diagnostics

Review: [PR #21](https://github.com/golamrabbi3/pacelens/pull/21) — `production/20-preview-measurement-readiness` (draft), stacked on
[PR #20](https://github.com/golamrabbi3/pacelens/pull/20).

- [x] Shared domain diagnostics describe only the complete user-selected
  window: accepted/uncertain/rejected counts and longest video-time gap
  between accepted points. Partial/cleared windows expose no diagnostics.
- [x] When an optional compressed-sample scan is available, count inclusive
  candidates with binary bounds and compare actual saved point timestamps.
  Distinguish accepted matches, uncertain/rejected matches, candidate times
  without annotations and accepted times absent from the scan. Unknown
  coverage is distinct from an empty candidate intersection.
- [x] Wire the diagnostics to current session index and track in the
  measurement-window controls. Review/boundary edits recompute them;
  invalidated sessions already hide the controls. No new native calls,
  frame cache, guessed observations, timing, confidence or speed.
- [x] Regression tests written for binary inclusive bounds, partial and
  cleared windows, mixed review states, off-candidate accepted points,
  gaps, zero candidate intersection and UI labels.
- [ ] These diagnostics are not a production measurement readiness claim:
  candidate timestamps are compressed presentation samples, not verified
  decoded or sensor capture times. Need complete evidence revalidation,
  geometry/pixel-aspect and timeline device validation, stability/motion
  evidence, and an estimator accepting real manually reviewed observations
  without fabricating tracker confidence or frame indices.
- [ ] Native capture timing, automatic/specialized trackers, calibrated
  speed, confidence/identity continuity, history/export and release QA.

Verification: independent Python oracle compared 100,000 binary inclusive
candidate counts against direct filtering. `git diff --check` passed.
Flutter/Dart SDK unavailable; analyze/test/debug build/format attempted
but not executed. Draft only; no UI rendering or physical validation.
Declarative widget trees and test registration/assertion sequences remain
exceptions to the function-length limit. No new dependencies, services,
credentials, publishing or merges.


## Increment 21 — sequential saved-evidence identity recheck

Review: [PR #23](https://github.com/golamrabbi3/pacelens/pull/23) — `production/21-preview-evidence-recheck` (draft), based on the
owner-integrated [PR #22](https://github.com/golamrabbi3/pacelens/pull/22)
(`production/roadmap`, `c121721`).

- [x] Immutable plan requires the current calibration and a complete window.
  Deduplicate identical calibration/accepted identities, reject source,
  raster, timestamp and same-time imagery conflicts; no invented frames.
- [x] Explicit read-only recheck of calibration plus every accepted point
  within the window using existing exact preview retrieval, source-stamp
  checks and PNG decode. One outstanding native operation and no retained
  decoded image after each check. A mismatch stops rather than skips.
- [x] Progress counts successful unique identity checks only, cancellation
  stops after the outstanding operation, stale snapshots cannot report a
  complete match, and screen/lifecycle disposal cannot retain imagery.
- [x] Regression tests written for deduplication, geometry/source conflicts,
  mismatch, cancellation, source change, busy gating, disposal and stale
  snapshot UI. No speed, observation confidence or persisted result.
- [ ] Native timestamp/decoded-frame equivalence, iOS geometry, Android
  pixel aspect/orientation, camera motion and immutable file identity
  still unverified. Matching previews is not physical timing validation.
- [ ] Shared calibrated speed contract, accurate sensor timing/high-FPS
  capture, automatic/specialized tracking with identity and confidence,
  history/export and release QA.

Verification: `git diff --check` passed. Flutter/Dart SDK unavailable;
analyze/test/debug APK build/format attempted but not executed. Draft only;
no UI screenshot or device/physical evidence. Declarative widget trees and
test registration/assertion sequences remain function-length exceptions.
No dependencies, services, credentials, media copies, publishing or merges.


## Increment 22 — shared calibrated trajectory math

Review: [PR #24](https://github.com/golamrabbi3/pacelens/pull/24) — `production/22-shared-calibrated-regression` (draft), stacked on
[PR #23](https://github.com/golamrabbi3/pacelens/pull/23).

- [x] Shared typed observed-time/image-position interface implemented by
  existing tracker observations and human-reviewed preview points. No fake
  frame index or confidence adapter.
- [x] Isolate side-on projection, relative timestamp conversion, signed
  slope/residual, perpendicular deviation and legacy adjacent-velocity MAD
  index filter in a reusable immutable trajectory. Reject nonfinite
  positions/projections and invalid timestamp order or fit indices.
- [x] Existing recorded estimator delegates to shared math and separates
  input gates, observation eligibility, fit/window choice, warning policy,
  and result assembly. At least two points required even with an invalid
  one-point minimum configuration. Preserve prior warning order and
  legacy outlier/confidence/range policy for otherwise valid inputs.
- [x] Regression tests written for manually reviewed fixture coordinates,
  irregular intervals, reverse motion, signed residual, invalid geometry/
  times/indices, legacy filter selection and one-point rejection.
- [ ] This is only a math foundation. Imported preview evidence still
  cannot flow to estimator/history; need verified timeline/geometry,
  durable source identity, camera stability and explicit quality gates.
  Legacy zero-MAD fallback, first-point retention and heuristic confidence
  and ranges are not robustly validated.
- [ ] Native capture/sensor timing, automatic/specialized tracking identity
  and confidence, history/export, reference/device validation and release QA.

Verification: independent Python reference compared 10,000 legacy/new
adjacent-velocity MAD selections and confirmed the focused outlier fixture.
This is math equivalence, not Dart execution. `git diff --check` passed.
Flutter/Dart SDK unavailable; analyze/test/debug build/format attempted
but not executed. Draft only. Typed result-construction payload and
declarative test registrations/assertions are function-length exceptions;
no new dependencies, services, credentials, publishing or merges.

## Increment 23 — robust projected trajectory fit

Review: [PR #25](https://github.com/golamrabbi3/pacelens/pull/25) — `production/23-robust-trajectory-fit` (draft), stacked on
[PR #24](https://github.com/golamrabbi3/pacelens/pull/24).

- [x] Replace adjacent-velocity outlier selection, including its zero-MAD
  bypass and unconditional first-point retention, with a median of disjoint
  long-baseline slopes and median/MAD of projected position offsets.
  Linear auxiliary storage and O(n log n) sorting, not an all-pairs matrix.
- [x] Use an explicit two-calibrated-pixel residual floor to avoid rejecting
  small coordinate jitter when MAD is zero. This floor and 4.5 MAD are
  heuristic thresholds, not physically validated accuracy or confidence.
- [x] Anchor release-window selection to the first retained observation and
  require minimum observation count and elapsed time after rejection.
- [x] Add synthetic regression tests for endpoint/interior corruption,
  zero MAD, irregular reverse motion with jitter and insufficient retained
  duration. Existing tests still cover the preceding recorded estimator.
- [ ] Linear residual filtering cannot establish object identity, distinguish
  acceleration from corruption, or validate physical speed. Sideways warning
  still uses the original points; confidence/range policy remains heuristic.
  Need real reference sequences and explicit temporal/geometry quality gates.
- [ ] Imported-preview estimator integration remains gated on verified native
  geometry/timeline and source/camera stability evidence. Native high FPS
  capture, automatic/specialized tracking, history/export and release QA remain.

Verification: independent Python reference passed 2,065 single-error placements
(6–64 points), 10,000 seeded jittered linear paths, the noisy and irregular
reverse fixtures, and the retained-duration rejection fixture. This is not
Dart execution or physical validation. `git diff --check` passed. Flutter/Dart
SDK unavailable; analyze/test/debug build/format attempted but not executed.
Draft only. Declarative test registration/fixture assertions are function-length
exceptions. No dependency, service, credential, publishing or merge changes.

## Increment 24 — Android pixel-aspect evidence

Review: [PR #26](https://github.com/golamrabbi3/pacelens/pull/26) — `production/24-pixel-aspect-evidence` (draft), stacked on
[PR #25](https://github.com/golamrabbi3/pacelens/pull/25).

- [x] Read optional sample-aspect width/height from the selected extractor
  track before configuring the codec and independently from the selected
  decoded output format. Preserve both reports, reject partial/nonpositive
  pairs, and never replace absence with square pixels.
- [x] Extend the preview geometry contract with normalized rational reports
  and explicit unknown/track-only/decoder-only/agreement/conflict states.
  Include these in raster and frame identity so changed aspect evidence
  invalidates existing calibration/point/replay/recheck compatibility.
- [x] Add an unrotated, aspect-corrected discrete decoded-sample coordinate
  helper only when both reports agree; it does not interpolate subpixels or
  change rendered PNGs or saved preview coordinates. Show metadata status in
  the editor, without treating agreement as device/optical validation.
- [x] Add native and Dart regression tests for absent, malformed, equivalent,
  conflicting and changed reports, coordinate bounds and rotated mapping.
- [ ] Verify actual track/output aspect metadata, decoder crop/rotation,
  non-square-pixel media and timestamp equivalence on physical devices.
  iOS geometry remains unknown. Explicitly handle camera stability, real
  scene geometry, timing and reference measurements before enabling imported
  speed. Native high FPS, automatic/specialized tracking, history/export
  and release QA remain.

Native API basis: Android [MediaFormat](https://developer.android.com/reference/android/media/MediaFormat)
and [MediaExtractor](https://developer.android.com/reference/android/media/MediaExtractor)
document optional sample-aspect integer keys `sar-width` and `sar-height`.
This is metadata evidence, not measurement proof.

Verification: independent Python rational/rotation reference checked 10,000
seeded coordinate cases and the focused rotated fixture; not Kotlin or Dart
execution. `git diff --check` passed. Flutter/Dart SDK and Android build/test
toolchain unavailable; analyze/test/debug APK build/format attempted but not
executed. Draft only; UI rendering and device validation pending. Declarative
geometry payload, widget tree and test registration/fixtures are function-length
exceptions. No dependencies, media copies, services, credentials, publishing
or merges.

## Increment 25 — preserve rational native presentation times

Review: [PR #27](https://github.com/golamrabbi3/pacelens/pull/27) — `production/25-native-presentation-time` (draft), stacked on
[PR #26](https://github.com/golamrabbi3/pacelens/pull/26).

- [x] Preserve iOS compressed-sample CMTime value/timescale and image
  generator actual value/timescale alongside rounded microseconds.
  Android returns the extractor/codec APIs' original integer microseconds
  as a rational pair, not an inferred sensor time.
- [x] Keep bounded ordered candidates and reject collisions at the
  microsecond UI key. Validate rational-to-rounded consistency without
  multiplication overflow; normalize equality, not the original seek pair.
- [x] Exact candidate requests and saved-frame replay/recheck transmit the
  original rational time. Reject distinct rational values even when their
  rounded microseconds and imagery match. Candidate coverage uses the same
  equality; older payloads lacking raw values remain microsecond-only
  preview compatibility, not evidence of rational equality.
- [x] Regression tests for rounding collisions, equivalent rationals, large
  values, parser errors, channel requests, saved identity, navigation and
  coverage. Android request rejects inconsistent original pairs.
- [ ] Verify device-specific AVAssetReader/AVAssetImageGenerator timeline,
  edit lists, duplicate/reordered samples, actual native times and memory.
  Reported presentation values are not verified physical sensor timestamps.
  Unknown iOS source geometry, actual camera stability and reference
  measurements still block imported estimation. Native high FPS capture,
  automatic/specialized tracking and release validation remain.

API basis: Apple [CMTimeConvertScale](https://developer.apple.com/documentation/coremedia/cmtimeconvertscale(_:timescale:method:))
and [AVAssetImageGenerator actualTime](https://developer.apple.com/documentation/avfoundation/avassetimagegenerator/copycgimage(at:actualtime:)).
Verification: independent Python reference passed 10,000 seeded integer
rounding/rational normalization cases and the rounded-collision fixture.
Not Dart/Swift/Kotlin execution. `git diff --check` passed. Flutter/Dart SDK
and native toolchains unavailable; analyze/test/debug APK build/format
attempted but not executed. Draft only, no device accuracy claim.
Declarative test setup/registration is a function-length exception.
No new dependencies, services, credentials, publishing or merges.

## Increment 26 — bounded manual-seeded appearance matcher

Review: [PR #28](https://github.com/golamrabbi3/pacelens/pull/28) — `production/26-preview-template-matcher` (draft), stacked on
[PR #27](https://github.com/golamrabbi3/pacelens/pull/27).

- [x] Add validated, opaque, bounded RGBA-to-luma conversion of a decoded
  preview and expose it from the actual decoded image adapter.
- [x] Seed a 9×9 immutable appearance patch only from an accepted point on
  the exact preview identity. Reject a clipped or low-texture seed. Match
  one later compatible preview within 100 ms, same source/raster, using
  normalized cross-correlation over a fixed ±24 pixel search window
  (at most 2,401 candidates and 194,481 patch-pixel comparisons).
- [x] Refuse weak, ambiguous, missing or search-edge matches; retain the
  original template, not an automatically updated background/target.
  Scores are appearance heuristics, not calibrated identity confidence.
  Return only a pixel-centre review proposal, never a BallObservation,
  accepted annotation, synthetic index or speed.
- [x] Add tests for translated/brightened appearance, repeated targets,
  missing texture, boundary refusal, wrong source/time/status, malformed
  pixels and actual decoded synthetic PNG preview-to-preview matching.
- [ ] Connect the matcher to the single-request session and explicit
  next-candidate manual-review UI; invalidate proposals on source/seed
  changes and respect cancellation. No automatic UI mode enabled yet.
  Test real ball size, occlusion, motion blur, deformation, camera motion,
  identity switches, thresholds and latency on devices. Native high FPS,
  iOS geometry, calibrated imported estimation and release QA remain.

Verification: independent NumPy correlation reference reproduced the focused
translated/brightness, repeated target, missing texture and search-edge
fixtures (not Dart execution). `git diff --check` passed. Flutter/Dart SDK
unavailable; analyze/test/debug APK build/format attempted but not executed.
Draft only. Declarative test setup/registration is a function-length
exception. No dependencies, media copies, services, credentials, publishing
or merges.

## Increment 27 — review-only next-candidate tracking assistance

Review: [PR #29](https://github.com/golamrabbi3/pacelens/pull/29) — `production/27-preview-tracking-assistance` (draft), stacked on
[PR #28](https://github.com/golamrabbi3/pacelens/pull/28).

- [x] Wire the bounded appearance matcher to actual decoded previews in
  manual review. Require a saved accepted seed on the exact current
  image, matching rational sample time, and an unannotated next candidate
  within the matcher's time bound.
- [x] Reuse the session's exclusive request gate; keep only a small seed
  patch while releasing the previous preview and loading the exact next
  sample. Refuse incompatible images, missing or ambiguous matches.
- [x] Bind the review proposal to the seed object and target image identity.
  Pre-fill an uncertain coordinate only; never auto-save or auto-accept.
  Cancel on user action or backgrounding, without releasing the request
  gate early; discard stale or late proposals on session/track changes.
- [x] Add synthetic PNG/session regression cases for exact match,
  cancellation with delayed retrieval, mismatched timestamp and stale
  workflow snapshot; widget regression for explicit uncertain save.
- [ ] Execute Flutter regression tests and native builds; validate matcher
  latency, false positives, motion blur, occlusion, camera motion and
  identity retention on real devices. No automatic/specialized tracking
  mode or imported speed estimate enabled by this increment.
- [ ] Remaining: verified iOS geometry, native sensor timing/high FPS,
  calibrated imported estimation, automatic/specialized tracking,
  local history/export and production release QA.

Verification: `git diff --check` passed. Flutter/Dart SDK unavailable;
analyze/test/debug APK build/format attempted but not executed. This is a
draft, not a verified physical measurement. Declarative widget composition
and test setup/registration are documented function-length exceptions.
No dependencies, external services, credentials, publishing or merges.

## Increment 28 — strict rational trajectory time axis

Review: [PR #30](https://github.com/golamrabbi3/pacelens/pull/30) — `production/28-native-trajectory-time` (draft), stacked on
[PR #29](https://github.com/golamrabbi3/pacelens/pull/29).

- [x] Expose native rational presentation values from manual preview points
  through a typed time/position contract; preserve the recorded estimator's
  existing rounded-duration path.
- [x] Add strict native-time trajectory construction reusing projection,
  outlier filtering and regression. Require every rational value to match
  its rounded key and a strictly increasing usable relative timeline.
  Compute cross-multiplied differences with BigInt before conversion to
  seconds, without absolute-double subtraction, nominal-FPS inference or
  rounded-time fallback.
- [x] Distinguish accepted annotations with non-null matching native times
  from legacy rounded-only candidate matches in manual-window diagnostics.
  No identity confidence, decoded-frame index or speed is inferred.
- [x] Add regression fixtures for mixed-timescale elapsed values, large
  absolute timestamps, missing/contradictory times, rounded collisions,
  duplicate/reversed keys, equivalent rational candidate matches, and
  visible legacy/native coverage distinction.
- [ ] Connect guarded aspect-corrected imported calibration and accepted
  coordinates to the strict math path; verify source geometry and all
  evidence, retained coverage, camera stability, physical timing and
  quality thresholds before any user-facing imported estimate.
- [ ] Device/reference QA, iOS geometry, native high FPS, automatic and
  specialized modes, local history/export and production release QA remain.

Verification: independent Python Fraction reference passed 10,000 seeded
rational delta cases, the large-offset microsecond case and the mixed-scale
mathematical regression fixture. This is not Dart execution or physical
speed validation. `git diff --check` passed. Flutter/Dart SDK unavailable;
analyze/test/debug APK build/format attempted but not executed. Draft only;
declarative widget/test setup and registration are documented function-length
exceptions. No new dependencies, external services, credentials, publishing
or merges. No user-facing imported speed result.

## Increment 29 — guarded mapped imported trajectory inputs

Review: [PR #31](https://github.com/golamrabbi3/pacelens/pull/31) — `production/29-mapped-preview-trajectory` (draft), stacked on
[PR #30](https://github.com/golamrabbi3/pacelens/pull/30).

- [x] Bind a successful identity recheck to the exact immutable plan;
  incomplete, interrupted, manually constructed or old-snapshot status
  alone cannot authorize preparation.
- [x] Require local source-change stamp, the current session's sample
  index, matching non-null native rational values on every calibration and
  accepted-window identity, known decoder mapping and agreed sample aspect.
- [x] Map endpoints and accepted points to the same discrete unrotated
  aspect-corrected decoder sample grid. Recalibrate measured distance
  with shared calibration validation; refuse unmappable coordinates.
  Build shared strict-native-time trajectory inputs only; no fit, speed,
  invented observation index, tracker confidence or persisted data.
- [x] Connect preparation status to the existing recheck panel, with
  actionable failures and stale/source-invalidated result suppression.
  The controller retains only status, not the mapped trajectory or frames.
- [x] Add generated regression fixtures for cropped/rotated non-square
  mapping, off-axis projection, exclusion of uncertain/out-of-window
  annotations, forged/failed/stale recheck, missing stamp/index/native
  time, rounded collision, missing/conflicting aspect and edge mapping.
  Add actual session/decoded-preview and widget regression cases.
- [ ] Next: evidence quality gates (retained count, duration, candidate gaps/
  coverage, decimation-aware localization error, direction, residuals,
  scene stability and timing evidence). The mapping is discrete,
  metadata-derived and not physically validated; do not use the legacy
  two-corrected-pixel filter floor as preview localization uncertainty.
- [ ] Device/reference QA, verified iOS geometry, native high FPS/sensor
  timing, automatic/specialized tracking, local history/export, release QA.

Verification: independent exact-rational Python reference reproduced the
cropped/rotated 2:1 aspect coordinate/projection and sideways residual
fixture. Not Dart execution or physical validation. `git diff --check`
passed. Flutter/Dart SDK unavailable; analyze/test/debug APK build/format
attempted but not executed. Draft only. Declarative test fixture maps,
registration/setup and widget composition are function-length exceptions.
No new dependencies, services, credentials, publishing or merges.

## Increment 30 — decimation-aware imported trajectory quality diagnostics

Review: [PR #33](https://github.com/golamrabbi3/pacelens/pull/33) — `production/30-preview-quality-diagnostics` (draft), based on
owner-approved [PR #32](https://github.com/golamrabbi3/pacelens/pull/32)
(`aef1902`, integrated #23–#31 into `production/roadmap`).

- [x] Calculate a conservative neighbour-step bound from the actual
  crop/sample ratios, agreeing aspect and corrected calibration direction.
  Use twice the projected step as the shared robust filter floor; preserve
  the legacy recorded estimator default. Sampling resolution is not an
  experimentally established localization error.
- [x] Report retained/accepted count, candidate count, excluded timestamps,
  exact rational native retained span and largest adjacent gap. Reuse
  existing minimum count (4) and duration (30 ms); flag lost explicit
  boundaries, gaps over 100 ms and displacement no greater than two steps.
  These are draft mathematical checks, not sport-specific validated gates.
- [x] Connect compact diagnostics to current exact-recheck panel; do not
  mutate saved annotations, move measurement bounds, retain decoded imagery,
  publish an estimate or invent confidence. Hide stale/invalidated reports.
- [x] Add tests for noninteger decimation/aspect, shared filter floor,
  rotated mapped resolution, sparse and reverse motion, exact gap cap,
  excluded endpoint, too few/stationary points, and session/widget reporting.
- [ ] Next: retained direction/line residual and camera stability evidence,
  calibrated uncertainty and identity/physical-time quality gates. Validate
  all thresholds on device/reference clips. No imported speed enabled.
- [ ] Verified iOS geometry, native high FPS/sensor timing, automatic and
  specialized modes, local history/export and production release QA remain.

Verification: independent Python reference passed 10,000 seeded neighbour
grid-step bounds and focused projected step, jitter and endpoint-filter
fixtures. Not Dart execution or physical validation. `git diff --check`
passed. Flutter/Dart SDK unavailable; analyze/test/debug APK build/format
attempted but not executed. Draft only. Declarative widget composition,
test setup and registration are function-length exceptions. No added
dependencies, services, credential changes, publishing or merges.


## Increment 31 — retained shape and fit diagnostics

Review: [PR #34](https://github.com/golamrabbi3/pacelens/pull/34) — `production/31-preview-retained-shape` (draft), stacked on
[PR #33](https://github.com/golamrabbi3/pacelens/pull/33).

- [x] Share immutable signed perpendicular offsets alongside the existing
  calibrated trajectory; preserve legacy absolute median residual semantics.
- [x] Calculate retained maximum backtrack along net motion direction,
  perpendicular span and shared projected fit RMS; ignore excluded
  points, handle reverse direction, and omit report with fewer than two.
- [x] Report shape metrics and draft two-sample-step warnings in the existing
  panel without showing speed, editing annotations or changing boundaries.
  Perpendicular tolerance uses mapped aspect and the perpendicular axis.
  These warnings may flag legitimate acceleration and nonparallel movement;
  they are unvalidated, not a localization error bound or confidence.
- [x] Add regression fixtures for both directions, cumulative backtrack,
  grid-scale jitter, nonparallel motion, excluded sideways endpoint,
  immutable signed offsets, insufficient retained points and widget output.
- [ ] Next: scene stability evidence, localization uncertainty, identity
  and physical timing quality checks; execute all regression and device
  tests and validate thresholds before enabling imported speed.
- [ ] Remaining: verified iOS geometry, native high FPS/sensor timing,
  shared automatic/specialized tracking, history/export and release QA.

Verification: independent Python mathematical reference reproduced reverse
and forward cumulative backtrack, fit residual threshold, sample-step
jitter, mapped perpendicular spans and projected sample step. Not Dart
execution or physical validation. Flutter/Dart unavailable; analyze, test,
debug APK build and format attempted but could not execute. Draft only.
`git diff --check` passed. Existing declarative widget composition and
test registration/setup remain documented line-length exceptions. No new
dependencies, services, credential changes, publishing or merges.


## Increment 32 — bounded calibration-reference scene appearance diagnostics

Review: [PR #35](https://github.com/golamrabbi3/pacelens/pull/35) — `production/32-preview-scene-comparison` (draft), stacked on
[PR #34](https://github.com/golamrabbi3/pacelens/pull/34).

- [x] During existing sequential exact recheck, sample a distributed
  calibration-frame reference of at most 16 fixed 7x7 patches. Compare
  mean-centred luma at identical raster positions against each unique
  accepted image; no extra native retrieval or retained reference frame.
- [x] Require at least six textured patches (standard deviation >=8)
  across at least three quadrants; report worst changed-patch count
  (mean-centred absolute difference >12) and its actual checked time.
  Insufficient texture, pixel-read failure and incomplete comparison
  never fabricate a zero-change result. Failed/interrupted identity
  checks never attach scene diagnostics.
- [x] Reuse preview luma adapter and single-request lock; release decoded
  images in finally. Display compact result only for current successful
  exact snapshot. Scene appearance is not a camera-stability pass:
  foreground motion, lighting, repeating patterns and sparse checks
  can cause false positives and misses. Thresholds are draft heuristics.
- [x] Add generated raster and actual decoded PNG fixture regressions:
  additive brightness, local/global difference, insufficient distributed
  texture, wrong/duplicate reference, partial comparison, cancellation,
  identity mismatch, bounded native request count and stale UI.
- [ ] Next: background landmark displacement/scene-motion evidence,
  calibrated localization uncertainty, identity/physical-time quality
  gates, verified device/reference data before any imported estimate.
- [ ] Remaining: verified iOS geometry, accurate native high FPS/sensor
  timing, automatic/specialized tracking, local history/export, release QA.

Verification: independent Python check decoded fixture PNGs, validated
CRC and raster dimensions, reproduced fixed-grid comparison examples
and checked all grid dimensions 32–640 for in-bounds nonoverlap.
Not Dart execution or physical validation. Flutter/Dart SDK unavailable;
analyze, tests, debug APK build and format attempted but not executed.
`git diff --check` passed; draft only. Existing declarative widget
composition and fixture/test registration/setup are function-length
exceptions. No runtime screenshots, new dependencies, network services,
credential changes, publishing or merges.


## Increment 33 — bounded coherent preview-scene offset diagnostics

Review: [PR #36](https://github.com/golamrabbi3/pacelens/pull/36) — `production/33-preview-scene-offset` (draft), stacked on
[PR #35](https://github.com/golamrabbi3/pacelens/pull/35).

- [x] Reuse fixed calibration patches, factoring shared mean-centred
  scoring and distributed texture checks. No per-candidate pixel
  list allocation; keep one reference patch set and existing one-preview
  request lock. At most 16 x 49 integer candidates per compared image.
- [x] Reject incomplete search region, high difference, ambiguous minima
  and search-edge minima. Require an exact shared offset from >=2/3
  of all textured reference patches, >=6 patches and >=3 quadrants.
- [x] Report coherent-frame count, signed largest preview-pixel offset
  and actual checked time; distinguish observed zero offset from
  missing agreement. No scene report on failed/incomplete recheck.
  Do not register geometry, change annotations or enable speed.
- [x] Add deterministic raster, decoded repetitive-PNG and widget
  regressions for positive/negative shifts, additive brightness, local
  foreground shift, split motion, ambiguous pattern, search edge and
  incomplete checks. These are generated fixtures, not physical motion.
- [ ] Next: calibrated localization uncertainty, verified background
  landmarks/scene stability, identity and physical-time quality checks.
  Foreground, parallax, subpixel shifts, repetitive textures or larger
  motion can mislead or evade these draft diagnostics; no stability pass.
- [ ] Verified iOS geometry, native high FPS/sensor timing, automatic and
  specialized tracking, history/export, release QA remain.

Verification: independent Python reference reproduced all seven focused
translation/consensus fixtures (including exact directional votes).
Not Dart execution or physical validation. Flutter/Dart SDK unavailable;
analyze, test, debug APK build and format attempted but not executed.
`git diff --check` passed; draft only. Declarative widget composition
and fixture/test registration/setup are documented function-length
exceptions. No runtime screenshots, new dependencies, external services,
credential changes, publishing or merges.


## Increment 34 — one-bin mapped measurement sensitivity

Review: [PR #37](https://github.com/golamrabbi3/pacelens/pull/37) — `production/34-preview-grid-sensitivity` (draft), stacked on
[PR #36](https://github.com/golamrabbi3/pacelens/pull/36).

- [x] Enumerate in-raster adjacent preview bins for each calibration
  endpoint using the established crop/rotation/decimation/aspect map.
  Check up to 81 alternatives with shared mapped calibration validation;
  report valid scale extrema relative to nominal and invalid edit count.
- [x] With both explicit boundaries retained, independently vary their
  bins and report exact signed projected displacement extrema across
  valid calibration alternatives; withhold if either boundary excluded.
  Reuse linear projection, compute independent endpoint extrema rather
  than a full Cartesian product; no speed, confidence or changed points.
- [x] Report discrete one-bin sensitivity separately from sample-step
  diagnostics; known distance, timing, geometry and current filter
  membership are fixed. Not an accuracy interval, physical localization
  bound, UI edit approval or validated uncertainty.
- [x] Add generated rotated/aspect-mapped diagonal, reverse, stationary,
  edge-clipped, invalid alternate calibration and excluded-boundary
  regression cases, plus widget checks.
- [ ] Next: measured localization uncertainty, verified scene stability,
  identity and physical timing evidence; device/reference validation
  mandatory before imported estimates. Continue other implementation
  priorities while these physical checks are unavailable.
- [ ] Remaining: verified iOS geometry, accurate native high FPS/sensor
  timing, shared automatic/specialized tracking, history/export, release QA.

Verification: independent Python exhaustive scenario reference reproduced
five focused fixture cases and compared optimized endpoint extrema with
exhaustive pair ranges across 100 seeded rotated/decimated grid scenarios.
Not Dart execution or physical validation. Flutter/Dart SDK unavailable;
analyze, test, debug APK build and format attempted but not executed.
`git diff --check` passed; draft only. Declarative widget composition and
fixture/test registration/setup are documented function-length exceptions.
No runtime screenshots, dependencies, services, credentials, publishing
or merges.


## Increment 35 — saved-result detail and clipboard report

Review: [PR #38](https://github.com/golamrabbi3/pacelens/pull/38) — `production/35-saved-result-report` (draft), stacked on
[PR #37](https://github.com/golamrabbi3/pacelens/pull/37).

- [x] Advance history/export independently while imported measurement
  accuracy requires physical reference data. Open existing Drift records
  in a read-only detail screen with saved source location, nominal FPS,
  calibration distance, saved confidence, estimates and warnings.
- [x] Share a report model between history card, detail and versioned
  JSON. Do not expose speed for failed confidence or missing/nonfinite/
  nonpositive release estimate; preserve saved confidence separately.
  Invalid numeric metadata becomes unavailable/null, not invented.
- [x] Explicit clipboard copy only: portable JSON excludes the source URI
  field and video bytes, retains saved warnings and UTC creation time.
  Warn about system clipboard exposure; show copy success/failure and
  sanitized retry on history-load failure. No new dependencies or schema.
- [x] Add regression tests for exact report fields, omitted path, failed/
  invalid values, immutable warnings, history navigation and clipboard
  success/error. No sensor timing, frame counts or measurement method
  invented from the legacy record schema.
- [ ] Next: native user-selected local file export/share (clipboard alone
  does not create a file), paginated history, live measurement persistence
  and actual capture/timing provenance with backward-compatible migration.
- [ ] Continue: verified iOS geometry, accurate native high FPS/sensor
  timing, shared automatic/specialized tracking, physical calibration/
  identity/scene validation, release QA. Imported speeds remain disabled.

Verification: source and schema inspection confirmed only persisted fields
are included; static `git diff --check` passed. Regression tests added,
not executed. Flutter/Dart SDK unavailable; analyze, tests, debug APK
build and format attempted but not executed. Draft only; runtime UI and
clipboard platform behavior unverified. Declarative widget composition
and fixture/test registration/setup are documented function-length
exceptions. No screenshots, credentials, cloud services, publishing or
merges.


## Increment 36 — indexed bounded history pages

Review: [PR #39](https://github.com/golamrabbi3/pacelens/pull/39) — `production/36-history-keyset-pages` (draft), stacked on
[PR #38](https://github.com/golamrabbi3/pacelens/pull/38).

- [x] Replace the history UI's unbounded result subscription with a
  50-row keyset page plus one lookahead, ordered by creation time and
  unique ID. Bind cursor variables using Drift; do not count or fetch
  the entire table. Existing unbounded methods are retained for API
  compatibility but no longer used in the UI.
- [x] Add previous/next page controls, auto-disposed per-cursor stream,
  sanitized retry and recovery from empty older pages. Keep only cursor
  metadata for prior pages, not all previous result rows. Pages are
  live views, not a transactionally consistent historical snapshot.
- [x] Add schema v2 migration creating an index on
  `(created_at DESC, id DESC)` on creation or upgrade from version 1.
  No result columns/rows changed; no regenerated table mapping needed.
- [x] Add Drift-memory regression tests for empty/exact boundary,
  same-second tie ordering, insertion after selecting an older cursor,
  reactive update and version-1 preservation/index creation; widget
  tests for navigation, last page, empty older page and detail.
- [ ] Next: run Flutter/Drift migration and widget regressions on SDK,
  native user-selected file export/share, live-result persistence,
  capture/timing provenance and release QA.
- [ ] Continue: verified iOS geometry, native high FPS/sensor timing,
  shared automatic/specialized tracking, physical calibration,
  identity/scene validation. Imported speeds remain disabled.

Verification: independent Python SQLite reference preserved a v1 row,
traversed 10,001 rows with same-time ties without duplication/omission,
verified a newer insert does not move an existing older boundary, and
confirmed both SQL query plans use the composite index without a
temporary sort. This is SQL execution only, not Drift or device execution.
Flutter/Dart SDK unavailable; analyze, tests, debug APK build and format
attempted but not executed. `git diff --check` passed. Draft only;
declarative widget composition and fixture/test registration/setup are
documented function-length exceptions. No runtime screenshots,
dependencies, credentials, cloud services, publishing or merges.


## Increment 37 — Android user-selected report file export

Review: [PR #40](https://github.com/golamrabbi3/pacelens/pull/40) — `production/37-android-report-export` (draft), stacked on
[PR #39](https://github.com/golamrabbi3/pacelens/pull/39).

- [x] Reuse the saved report JSON; encode UTF-8 and reject payloads over
  256 KiB without truncation at both platform boundaries. Generic
  suggested filename; no source URI field or video bytes in the report.
- [x] Android document picker requests a local JSON destination with
  ACTION_CREATE_DOCUMENT. Only a successful content URI selection starts
  one background write/close; no new storage permission, dependency,
  retained URI grant, temp document or app network action.
- [x] Distinct cancelled/saved/error outcomes, pending-request and button
  guards, cleanup on activity/engine detachment; sanitized UI feedback
  and partial-file warning. Local-only is a provider request, not a
  device-sync guarantee; no auto-delete or retry. iOS remains explicitly
  unavailable for file export; clipboard copy unchanged.
- [x] Add Dart channel tests for exact UTF-8/privacy, cancelled, missing
  and failed outcome, size cap and unsupported platform; widget tests
  for busy/success/cancel/failure/unsupported behavior.
- [ ] Run Flutter/Android build and regression tests; test picker
  cancellation, native document provider writes, URI refusal, activity
  destruction and actual file bytes on devices. Implement iOS document
  export/share, live-result persistence and capture/timing provenance.
- [ ] Continue verified iOS preview geometry, accurate native high FPS/
  sensor timing, shared automatic/specialized tracking, calibrated speed
  validation, identity/scene evidence and release QA. Imported speed
  remains disabled until physical/reference validation.

Verification: inspected the existing native channel attachment and
locked file_selector support; Android SAF and Flutter activity lifecycle
APIs checked against official documentation. Static source review and
`git diff --check` passed. Flutter/Dart SDK, Android build tools and
Kotlin compiler unavailable; analyze, tests, debug APK build and format
attempted but not executed. Draft only; no actual provider/device
execution or screenshots. Declarative composition, test registration and
the existing long configureFlutterEngine method (one added registration
line only, unrelated refactor deferred) are documented length exceptions.
No credentials, paid/cloud services, publishing or merges.


## Increment 38 — iOS user-selected report file export

Review: [PR #41](https://github.com/golamrabbi3/pacelens/pull/41) — `production/38-ios-report-export` (draft), stacked on
[PR #40](https://github.com/golamrabbi3/pacelens/pull/40).

- [x] Extend the existing report channel and button to iOS, using the
  same exact UTF-8 data and 256 KiB cap. Reject empty/oversized payloads
  at native boundary, no truncation or path parameters.
- [x] Add native app-private atomic complete-protection staging and
  document picker copy export (iOS 14+; older iOS 13 export mode).
  Register Swift source in Runner target and channel in AppDelegate.
  Present only with an attached single foreground key-window root and
  no active modal. Small bounded local staging write is synchronous.
- [x] Guard active request and matching picker/scene callbacks; separate
  single-destination completion, cancellation/interactive dismissal
  and interruption/error. Best-effort cleanup of only the app-owned
  staging file on completion or idle channel registration. Process
  interruption may leave the protected temp file; no destination
  read-back, deletion, retry, sync or upload by the app. User-selected
  iOS provider may be cloud-backed; local destination guidance remains.
- [x] Add Swift XCTest staging fixtures for byte fidelity/Unicode,
  bounded size, overwrite replacement and scoped/idempotent cleanup;
  Dart/widget tests for shared iOS channel contract and platform gate.
- [ ] Execute Swift/Xcode and Flutter regressions, on-device Android/iOS
  picker/provider, actual byte integrity, protection and lifecycle tests;
  live-result persistence and capture/timing provenance remain.
- [ ] Continue verified iOS preview geometry, accurate native high FPS/
  sensor timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speed
  remains disabled pending physical validation.

Verification: official Apple document picker copy-export and delegate
semantics, interactive dismissal and file protection APIs inspected;
static source/project membership review and `git diff --check` passed.
Flutter/Dart, Swift/Xcode unavailable; analyze, tests, debug APK build,
iOS no-codesign build and format attempted but not executed. Draft only;
no provider/device execution or screenshots. Declarative UI and test
registration, and a single registration line in the existing long
AppDelegate initialization method, are documented function-length
exceptions. No new dependencies, credentials, paid/cloud service,
publishing or merges.


## Increment 39 — completed live guide crossing evidence

Review: [PR #42](https://github.com/golamrabbi3/pacelens/pull/42) — `production/39-live-crossing-evidence` (draft), stacked on
[PR #41](https://github.com/golamrabbi3/pacelens/pull/41).

- [x] Build immutable completed guide measurement from the existing
  interpolation and actual accepted observation sequence. Store used
  distance, elapsed duration, experimental speed, direction, timing
  source, bracketed observation count, max adjacent gap, entry/exit
  bracket durations and peak motion coverage; constant-size state.
- [x] Pass the existing FrameTiming source through the live screen;
  unspecified source stays unknown. Refuse changed sources and reset
  evidence on invalid/missing motion or rejected crossing. Preserve
  speed calculation and no sensor FPS, native timestamp, object
  confidence or physical validation inferred.
- [x] Show completed summary in a reusable evidence card; input edits do
  not alter the result, new test/reset/mode change clears it. Thin UI
  delegates crossing logic to the detector; existing public update
  contract remains available.
- [x] Add forward/reverse and exact bracket, count, coverage, reset,
  unknown/mixed source and widget evidence regression cases.
- [ ] Next: add backward-compatible live storage/typed history records
  without fake legacy video URI, source FPS, release speed or
  confidence. Regenerate Drift mappings with a supported SDK; execute
  migration/device and report export regressions. No persistence added
  in this slice.
- [ ] Continue verified iOS preview geometry, native high FPS/sensor
  timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speed
  remains disabled pending physical validation.

Verification: independent rational interpolation and bracket reference
checked three focused forward/reverse fixture sequences (not Dart
execution); static `git diff --check` passed. Flutter/Dart SDK unavailable;
analyze, tests, debug APK build and format attempted but not executed.
Draft only; no runtime screenshots, physical timing or accuracy
validation. Declarative widget composition, test registration and
assertion-heavy fixtures are documented function-length exceptions.
No schema change, dependencies, credentials, services, publishing
or merges.


## Increment 40 — typed separate live-guide result storage

Review: [PR #43](https://github.com/golamrabbi3/pacelens/pull/43) — `production/40-live-result-storage` (draft), stacked on
[PR #42](https://github.com/golamrabbi3/pacelens/pull/42).

- [x] Implement schema v3 additive live-guide result table and index
  in the existing Drift database. Fresh creation and v1/v2 upgrade
  preserve legacy delivery data and index. Use explicit handwritten
  SQL managed by the migration, not hand-edited generated Drift
  mappings. No fake video URI, nominal FPS, release speed or confidence.
- [x] Strongly typed immutable record, measurement and warning list;
  validate finite positive fields, observation/bracket structure,
  identity and warning bounds before write and after read. Store
  actual supplied creation microseconds and explicit timing source.
  Structural validation is not measurement confidence or accuracy.
- [x] Bound on-demand queries to 50 records plus lookahead using
  descending creation microseconds/ID keyset. Bind SQL parameters,
  preserve first record on repeated ID, keep legacy and live IDs
  separate. No reactive stream claim for manually managed table.
- [x] Add Drift memory tests for round trip, legacy separation,
  duplicate retry, invalid records, same-time page ties and upgrades
  from v1/v2. Independent SQLite execution verifies SQL, not Dart.
- [ ] Next: explicit save from completed crossing with one persistent
  ID per attempt, separate live history/read-only detail and shared
  versioned JSON export. Execute migrations/Drift/Flutter/device
  regressions; the live screen is not connected to the store yet.
- [ ] Continue verified iOS preview geometry, native high FPS/sensor
  timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speeds
  remain disabled pending physical validation.

Verification: Python SQLite executed the literal schema/index/insert
SQL, preserved an existing v2 row/index, traversed 10,001 same-time
live records without duplicates/omission, confirmed both query plans
use the composite index, validated duplicate retry and rejected an
invalid observation count. This is SQL only, not Drift migration
execution. `git diff --check` passed. Flutter/Dart SDK unavailable;
analyze, tests, debug APK build and format attempted but not executed.
Draft only. Test registration and legacy migration fixture setup are
documented function-length exceptions. No new dependency, credentials,
cloud services, publishing or merges.


## Increment 41 — explicit completed live crossing save

Review: [PR #44](https://github.com/golamrabbi3/pacelens/pull/44) — `production/41-live-result-save` (draft), stacked on
[PR #43](https://github.com/golamrabbi3/pacelens/pull/43).

- [x] Create one typed result ID and actual UTC wall-clock creation time
  on completion of a structurally valid preview-arrival guide crossing.
  Keep the exact immutable evidence and warning context; other timing
  sources and missing/invalid evidence are not represented as preview
  records. No synthetic FPS, confidence, native frame time or video URI.
- [x] Explicit local save only. Use the existing typed store, preserve
  retry ID, disable duplicate/pending/success taps and show sanitized
  failure feedback. A replaced or disposed result cannot display
  stale write feedback; keep the action state on lazy-list scrolling.
  An already requested write can still finish
  locally after reset/navigation; no cancellation or auto-save claim.
- [x] Add regression tests for missing/wrong timing source, UTC record
  metadata and warnings, explicit save, busy/success guards, retry
  identity, scrolling and stale completion after new result.
- [ ] Next: separate bounded live history, read-only detail and shared
  versioned JSON export; run Drift migration, Flutter and device tests.
- [ ] Continue verified iOS preview geometry, native high FPS/sensor
  timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speeds
  remain disabled pending physical/reference validation.

Verification: inspected recorded detector source, immutable snapshot,
storage idempotency and screen reset/start/mode paths; connector source
blob hashes verified against the selected parent and staged
`git diff --check` passed. Flutter/Dart SDK
unavailable; analyze, tests, debug APK build and format attempted but
not executed. Draft only, no runtime screenshots or physical validation.
Declarative widget composition and test registration/assertion fixtures
are documented function-length exceptions; no new dependencies, cloud
services, credentials, publishing or merges.


## Increment 42 — separate bounded live history and detail

Review: [PR #45](https://github.com/golamrabbi3/pacelens/pull/45) — `production/42-live-result-history` (draft), stacked on
[PR #44](https://github.com/golamrabbi3/pacelens/pull/44).

- [x] Open separate Live results from Previous results without changing
  the legacy stored data/export contract. Use the typed live store's
  indexed 50+1 keyset fetch via auto-disposed on-demand providers.
- [x] Share typed page interface, page controls, list, sanitized retry
  and explicit refresh across both history types. Retain prior cursor
  metadata, not all older pages; no reactive live-store subscription
  or transactional snapshot asserted. Preserve previous navigation on
  empty older pages.
- [x] Display read-only live detail using the existing completed evidence
  card and shared saved warnings; show actual stored experimental speed,
  interpolated crossing duration, creation time and timing basis. No
  fake source URI, FPS, release speed, confidence, playback or accuracy.
- [x] Add widget tests for separation, cursor navigation, empty older
  page, saved evidence, sanitized error, retry and on-demand refresh.
  Existing legacy pagination/detail regression tests remain applicable.
- [ ] Next: versioned live JSON report and reuse both explicit clipboard
  and system document export actions. Execute Flutter/Drift/native
  regressions and device checks.
- [ ] Continue verified iOS preview geometry, native high FPS/sensor
  timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speeds
  remain disabled pending physical/reference validation.

Verification: inspected the existing typed store, bounded queries,
legacy provider, reports and regression tests; source blob hashes
verified against the selected parent and staged `git diff --check`
passed. Flutter/Dart SDK unavailable; analyze, tests, debug APK build
and formatter attempted but not executed. Draft only; no runtime
screenshots or physical validation. Declarative UI composition and
test registration/assertion fixtures are documented function-length
exceptions. No new dependencies, generated files, schema changes,
cloud services, credentials, publishing or merges.


## Increment 43 — versioned live result JSON export

Review: [PR #46](https://github.com/golamrabbi3/pacelens/pull/46) — `production/43-live-result-export` (draft), stacked on
[PR #45](https://github.com/golamrabbi3/pacelens/pull/45).

- [x] Define distinct versioned live report with explicit experimental
  label and exact stored crossing/timing/observation fields; units
  include microseconds and coverage fraction. Preserve unknown timing,
  UTC completion wall-clock metadata, saved warnings and no invented
  release speed/source FPS/confidence, video URI or sensor timestamps.
  Refuse structurally invalid records without partial serialization.
- [x] Reuse strongly typed JSON report contract, clipboard and native
  document picker actions for live and legacy detail; preserve legacy
  JSON shape and channel contract. Keep 256 KiB UTF-8 cap, reject empty
  payload before native call, preserve pending file action during
  scrolling and distinct success/cancel/failure feedback. System clipboard
  or document provider may sync; warning text is included verbatim.
- [x] Add exact live schema, unknown timing, invalid evidence, both
  mobile byte-contract and live clipboard/file/cancel widget regressions,
  plus pending-scroll guard test. Existing legacy regressions retained.
- [ ] Next: address native capture and sensor timing or imported-video
  geometry/tracking priorities; execute all Flutter/Drift/native/device
  regressions to verify the accumulated stack.
- [ ] Continue verified iOS preview geometry, native high FPS/sensor
  timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speeds
  remain disabled pending physical/reference validation.

Verification: source and native-channel contract inspected, legacy report
JSON expression unchanged, parent source blob hashes and staged
`git diff --check` verified. Static schema/units/native cap checks only;
Flutter/Dart SDK unavailable; analyze, tests, debug APK build and format
attempted but not executed. Draft only; no runtime screenshots, actual
document-picker/provider execution or physical validation. Declarative
UI composition and test registration/assertion fixtures are documented
function-length exceptions. No dependencies, schema or native changes,
credentials, cloud services, publishing or merges.


## Increment 44 — truthful native capability and sensor clock candidates

Review: [PR #47](https://github.com/golamrabbi3/pacelens/pull/47) — `production/44-native-capture-candidates` (draft), stacked on
[PR #46](https://github.com/golamrabbi3/pacelens/pull/46).

- [x] Replace invented Android standard 1080p/720p combinations with
  actual MediaRecorder output sizes and AE target ranges whose positive
  single-stream minimum duration permits the upper FPS. Preserve actual
  constrained high-speed size/range pairs behind the declared capability.
  No encoder, multiple-stream or achieved-cadence claim.
- [x] Preserve iOS actual positive-dimension format/range metadata.
  Reject malformed Dart records, deduplicate exact descriptors while
  retaining min/max ranges, prioritize fixed rates on otherwise equal
  candidates, and never accept stability claims from capability query.
- [x] Carry Android-declared REALTIME sensor clock domain (unknown
  otherwise); no capture timestamp, frame or timing accuracy inferred.
  Show actual advertised range and unverified timing in reusable setup
  panel; native initialize explicitly unsupported on both platforms.
- [x] Add Dart channel/model, Android rate boundary and setup widget
  regressions. No actual recorder or sensor sample path yet.
- [ ] Next: device-specific native capture session, encoder capability,
  exact selected format/rate, sensor timestamp observation/continuity,
  local video finalization/import, lifecycle/error and device fixtures.
- [ ] Continue verified iOS preview geometry, native high FPS/sensor
  timing, shared automatic/specialized tracking, calibrated speed,
  identity/scene/reference validation and release QA. Imported speeds
  remain disabled pending physical/reference validation.

Verification: Android official stream and timestamp-clock API semantics
checked; independently checked 8 integer period boundary cases and 941 FPS values, source
blob hashes and staged `git diff --check`. Flutter/Dart, Android/Kotlin
and Xcode SDK unavailable; analyze, tests, debug APK and formatter
attempted but not executed. Draft only; no runtime screenshots, actual
camera sessions or physical validation. Declarative UI/metadata map
composition, test registration and the two existing native channel
registration methods (minimal contract edits) are documented length
exceptions. No dependencies, credentials, cloud services, publishing
or merges.


## Increment 45 — native capture-result cadence evidence

Review: [PR #48](https://github.com/golamrabbi3/pacelens/pull/48) — `production/45-native-capture-cadence` (draft), stacked on
[PR #47](https://github.com/golamrabbi3/pacelens/pull/47).

- [x] Add synchronized constant-memory Camera2 capture-result collector
  and callback reading actual frame numbers and SENSOR_TIMESTAMP. Count
  discontinuities, missing/invalid times, non-increasing times, failed
  captures, lost buffers and aborted sequences; do not bridge missing
  intervals or assert a continuous rate after any fault.
- [x] Add strict typed optional native stop-response summary preserving
  integer nanoseconds, rejecting inconsistent fields and deriving only
  continuous observed result FPS. Existing recording metadata unchanged.
- [x] Add native accumulator and Flutter model/channel regression fixtures.
- [ ] Next: actual device-specific native recording session and encoder
  profile, recording-request callback scope and drain before snapshot,
  local finalization/import, failure cleanup, and encoded-frame vs sensor
  correspondence (including high-speed batch metadata).
- [ ] Native iOS geometry/capture, automatic/specialized tracking,
  calibrated imported speed, physical validation and release QA remain.

Verification: Camera2 callback and SENSOR_TIMESTAMP API references
reviewed. SDK checks attempted but unavailable; no compiled or device
verification. Source hashes and staged patch checked before submission.
Declarative map/DTO composition and test registration are documented
function-length exceptions. This draft does not attach the callback to
an active session, enable native recording, or claim measured physical
cadence, encoded-frame correspondence or improved speed accuracy. No new
dependencies, credentials, cloud services, publishing or merges.


## Increment 46 — native Android recording output preparation and finalization

Review: [PR #49](https://github.com/golamrabbi3/pacelens/pull/49) — `production/46-android-recording-output` (draft), stacked on
[PR #48](https://github.com/golamrabbi3/pacelens/pull/48).

- [x] Require exact fixed-rate rear-camera candidate and advertised AVC
  surface encoder size/rate support with bounded bitrate. Camera capability
  and encoder preflight do not guarantee actual encoder or achieved rate.
- [x] Implement isolated Android MediaRecorder private-cache silent AVC MP4
  surface preparation/start/finish/abort on a background owning Looper.
  Explicit orientation, available storage check, duration/file-size and bitrate
  budgets; no setCaptureRate or invented timing; fault/limit notification.
- [x] Verify actual finalized container bounds, AVC track, at least two
  timestamped samples, dimensions and media duration before returning file
  ownership. No placeholder video metadata; nominal FPS optional.
- [x] Add pure Kotlin exact-candidate, bitrate overflow/range, byte and
  duration budget regressions. Existing preview/native channel behavior unchanged.
- [ ] Next: integrate actual standard/constrained Camera2 capture session,
  permissions, selected fixed AE range, recording request sequence and sensor
  callback drain, lifecycle/timeouts/abort and orphan-file recovery. Ensure
  device-specific orientation, actual encoder operation and validated import.
- [ ] Verify sensor vs encoded timing/identity, iOS capture/geometry,
  automatic/specialized tracking, calibrated imported speed and release QA.

Verification: Android MediaRecorder surface/configuration and asynchronous
limit semantics plus VideoCapabilities API reviewed. Local source hashes,
reference budget arithmetic and staged patch checked; Flutter/Dart/Kotlin/
Android SDK/Xcode unavailable, so analyze, tests, build and format attempted
but not executed. Draft only; no device camera, sensor, encoded-file or
physical validation. Existing recording commands are still unsupported.
MediaRecorder limits are asynchronous; post-check rejects over-budget files,
not a guarantee of instantaneous resource caps. The session must be closed
before output release; lifecycle and cache recovery require integration.
Declarative constructor/map/test fixture composition is the length exception.
No dependencies, credentials, permissions, uploads, publishing or merges.


## Increment 47 — draft native Android Camera2 recording session engine

Review: [PR #50](https://github.com/golamrabbi3/pacelens/pull/50) — `production/47-android-recording-session` (draft), stacked on
[PR #49](https://github.com/golamrabbi3/pacelens/pull/49).

- [x] Connect actual Camera2 open/configure and one encoder surface to the
  existing isolated MediaRecorder output. Check permission; use fixed AE
  range, standard repeat or constrained platform-generated burst on API 23+.
- [x] Wire capture-result cadence to the recording sequence; stop repeating
  and gate finalization on matching sequence completion and confirmed device
  closure. Return inspected container evidence and actual result cadence.
  No encoded-frame/sensor correspondence asserted.
- [x] Add one-shot lifecycle, cancellation, failure/timeout revocation,
  serialized owner-Looper callbacks, 15-second scheduled stop, late callback
  rejection and best-effort timeout cleanup. Keep surface owned until camera
  closure on normal paths; do not release it immediately on recorder start
  failure. No publication after abort or close timeout.
- [x] Add pure lifecycle transition regression fixtures. Native engine is
  internal only; existing Flutter commands and preview remain unchanged.
- [ ] Next: channel/owner integration with strict profile/orientation,
  once-only results, Activity lifecycle and late-callback Looper retention,
  orphan cache recovery and local file import handoff. Verify on devices
  before enabling UI. No actual encoder/session/sensor verification yet.
- [ ] iOS capture/geometry, automatic/specialized tracking, calibrated
  imported speed, reference/device validation and release QA remain.

Verification: official Camera2 constrained request, capture sequence and
closure semantics reviewed; source blob hashes, independent lifecycle
transition table and staged patch checked. Flutter/Dart/Kotlin/Android SDK
and Xcode unavailable; analyze/test/debug APK/formatter attempted but not
executed. No runtime device, session, encoded media or physical validation.
Handler deadlines are not hard deadlines on blocking native calls; owner
must retain Looper for late callbacks. Callback registrations/test fixtures
are declarative length exceptions. No dependencies, credentials, permissions,
cloud services, publishing or merges.


## Increment 48 — draft Android native recording channel bridge

Review: [PR #51](https://github.com/golamrabbi3/pacelens/pull/51) — `production/48-android-recording-channel` (draft), stacked on
[PR #50](https://github.com/golamrabbi3/pacelens/pull/50).

- [x] Replace Android unsupported recording commands with foreground-only
  strict fixed-rate selection and explicit start/stop, using actual
  Camera2/MediaRecorder engine. iOS and existing preview UI unchanged.
- [x] Process-scoped background Looper and attempt lease; marshaled start
  and terminal callbacks, single unclaimed result, stale callback and
  duplicate stop guards, Activity pause/engine cleanup cancellation and
  unclaimed file discard. Retain worker for late open/close callbacks.
- [x] Derive rear-camera orientation hint from sensor/display metadata.
  Return actual local URI, dimensions, microsecond container duration,
  optional nominal FPS and observed result cadence. Dart preserves exact
  duration and nullable nominal/motion observations; legacy durationMs
  fallback retained. No physical cadence or stability inference.
- [x] Add Kotlin profile/orientation/lease regressions and Dart stop
  response fixtures; inspect all non-generated Dart sources for affected
  RecordedVideo consumers. No recording UI or device execution yet.
- [ ] Next: native recording permission and preview exclusivity UI,
  collected-file handoff and cache ownership/recovery; device-test stop,
  auto-stop, background/teardown, fault and late callbacks; actual sensor
  to encoded-frame correspondence, iOS capture and geometry.
- [ ] Automatic/specialized tracking, calibrated imported speed,
  reference/device validation and release QA remain.

Verification: official Android MediaRecorder orientation-hint API and
Camera2Video sample mapping checked; independent orientation/lease
reference and source hashes/staged patch checked. Flutter/Dart/Kotlin/
Android SDK/Xcode unavailable; analyze, tests, APK and format attempted
but not executed. Draft only. A process-scoped worker is intentional;
close timeout cleanup cannot guarantee immediate device release. No UI,
media, physical or device validation. Existing Activity engine registration
and declarative callback/map/fixture composition are length exceptions.
No dependencies, permissions, credentials, publishing or merges.


## Increment 49 — debug native Android capture test and managed clip cleanup

Review: [PR #52](https://github.com/golamrabbi3/pacelens/pull/52) — `production/49-native-capture-test-ui` (draft), stacked on
[PR #51](https://github.com/golamrabbi3/pacelens/pull/51).

- [x] Add Android-only debug route/action for exact fixed integral capture
  candidates, explicit camera permission request using existing permission,
  and componentized start/stop test screen. No viewfinder, speed estimate,
  release UI or iOS capture claim.
- [x] Manage one collected clip in native channel; exact URI-only discard,
  retry on deletion failure, disposal/teardown cleanup. Dart tracks phases,
  invalidates late stop results after interruption, and reports unknown
  FPS/motion instead of inventing observations.
- [x] Await preview shutdown on explicit back-to-setup action, avoid repeated
  exit. System back/navigation and simultaneous camera release still require
  native/device validation.
- [x] Add controller regression fixtures for denied permission, stale stop,
  collected clip retry/discard and duplicate start prevention.
- [ ] Next: validated native clip handoff to shared import/preview with
  durable ownership and orphan recovery, actual viewfinder/preview exclusivity
  and device tests for permission, foreground, auto-stop and teardown.
- [ ] Sensor/encoded-frame correspondence, iOS capture/geometry,
  automatic/specialized tracking, calibrated speed and release QA remain.

Verification: existing navigation/permission/channel contracts inspected,
source hashes and staged diff checked. Flutter/Dart/Kotlin/Android SDK/Xcode
unavailable; analyze, tests, APK and formatter attempted but not executed.
No runtime screenshots, actual media, device or physical validation. Debug
route deliberately gated; no import handoff yet. Declarative widget and
fixture composition and existing route/Activity registration are length
exceptions. No new dependencies, permissions, credentials, publishing or merges.


## Increment 50 — shared manual preview handoff for native test clips

Review: [PR #53](https://github.com/golamrabbi3/pacelens/pull/53) — `production/50-native-clip-preview` (draft), stacked on
[PR #52](https://github.com/golamrabbi3/pacelens/pull/52).

- [x] Inspect collected native clip via common local-video inspector and
  require matching URI, source stamp, valid dimensions and preview duration.
  Reuse existing import workflow and manual frame preview route; no sensor
  timestamps substituted for encoded or decoded frame timing.
- [x] Transfer exact collected clip into single process-retained preview
  lease, separate from recording teardown. Release only matching URI;
  guard discard-in-progress and stale release, keep clip on transfer failure,
  offer cleanup retry, clear matching analysis state on normal return.
- [x] Dedicated temporary capture cache with first-attempt process recovery
  limited to generated capture files; legacy root-cache files untouched.
  Temporary preview media is not persistent user-saved media.
- [x] Add native identity lease and Flutter inspection/transfer/release
  regression fixtures; preserve existing debug Android gate.
- [ ] Next: device verify preview navigation/exclusivity, media orientation,
  lifecycle/recovery races, encoded/sensor evidence; optional user-controlled
  durable clip retention. iOS capture/geometry, automatic/specialized tracking,
  calibrated speed, physical validation and release QA remain.

Verification: parent source and shared inspector/preview contracts examined;
source hashes and staged diff checked. Flutter/Dart/Kotlin/Android SDK/Xcode
unavailable; analyze, tests, APK and formatter attempted but not executed.
No runtime/device/physical validation. Preview clips are session-only; if
route teardown interrupts cleanup, native exact-release retry or next-process
scratch recovery applies. Declarative UI/fixture composition is a length
exception. No dependencies, credentials, publishing or merges.


## Increment 51 — bounded local iOS video inspection (draft)

Review: [PR #54](https://github.com/golamrabbi3/pacelens/pull/54) — `production/51-ios-inspection-safety` (draft), stacked on
[PR #53](https://github.com/golamrabbi3/pacelens/pull/53).

- [x] Move iOS inspection off the UI thread with a single in-flight request
  and explicit busy/error replies. Share strict local MOV/MP4/M4V URI and
  restricted AVURLAsset creation with selected-frame preview.
- [x] Use the same rational-to-microsecond rounding for inspection and preview;
  reject invalid, negative, nonzero-epoch and out-of-range presentation times.
  Bound compressed sample inspection to 1,800 single-sample buffers and an
  eight-second cooperative deadline, release each buffer and cancel prefix
  reads. Failed or incomplete scans do not return partial success.
- [x] Detect nonadjacent rounded timestamp duplicates and reordered PTS;
  withhold average interval and inferred nominal FPS on nonmonotonic input.
  Preserve the advertised track FPS when finite and valid. Warn that
  sampled compressed-buffer timing is not decoded-frame or sensor evidence.
- [x] Add XCTest fixtures for rational rounding, duplicate/reordered timing,
  prefix diagnostics and local-only URL validation.
- [ ] Next: actual iOS decoded-luma mapping and aspect evidence, iOS native
  capture, Android clip/device validation, automatic/specialized tracking,
  calibrated speed and physical/reference validation, release QA.

Verification: Apple Core Media rounding and AVAssetReader status documentation
reviewed; source hashes, independent timing fixtures and staged diff checked.
Flutter/Dart/Kotlin/Android SDK/Xcode unavailable; analyze, tests, APK and
formatter attempted but not executed. No native or physical validation.
The deadline is cooperative, not a hard interrupt for blocking AVFoundation
calls; compressed read-order PTS may conservatively reject reordered media.
Prefix diagnostics are not whole-file validation. Channel registration and
declarative payload/test compositions are length exceptions. No dependencies,
credentials, permissions, publishing or merges.


## Increment 52 — draft exact iOS decoded-luma preview

Review: [PR #55](https://github.com/golamrabbi3/pacelens/pull/55) — `production/52-ios-decoded-luma` (draft), stacked on
[PR #54](https://github.com/golamrabbi3/pacelens/pull/54).

- [x] Implement AVAssetReader selected-frame attempt for eligible H.264
  full-aperture sources with exact orthogonal transforms and validated
  NV12 video-range luma plane. Match actual rational decoded sample PTS,
  never return the requested timestamp as observed.
- [x] Bound scan to 600 buffers, eight-second cooperative read deadline
  and 4096 decoded/640 preview dimensions. Release each buffer scope,
  lock/unlock luma plane and sample integer bins with actual row stride.
  Unsupported/no-exact-match cases retain unmapped generator preview.
- [x] Emit distinct full-raster iOS geometry with unknown aspect; shared
  Dart inverse mapping and identity validation reject malformed/mixed
  geometry. No mapped metric preparation without aspect agreement.
- [x] Add XCTest stride/rotation/downsampling fixtures and Dart mapping
  regression. Register source in Xcode Runner build.
- [ ] Next: verify actual media/device decode, clean aperture, orientation,
  exact seek/edit lists, PNG row ordering and timing; collect independent
  track/decoder pixel-aspect reports; support other formats conservatively.
  iOS capture, Android device validation, automatic/specialized tracking,
  calibrated speed, physical validation and release QA remain.

Verification: Apple AVAssetReaderTrackOutput, timeRange, clean aperture,
CVImageBuffer orientation and CGImage APIs reviewed; source hashes,
independent raster arithmetic fixtures and staged diff checked.
Flutter/Dart/Kotlin/Android SDK/Xcode unavailable; analyze/test/APK/format
attempted but not executed. Draft only, no native/media/device validation.
The scan deadline is cooperative and decoded-frame memory is not a hard
platform cap. Grayscale direct preview may differ from unmapped color
fallback; exact annotation identity cannot cross either mapping. Native
wire-map/fixture compositions are declarative length exceptions. No
dependencies, credentials, publishing or merges.


## Increment 53 — draft iOS explicit pixel-aspect evidence

Review: [PR #56](https://github.com/golamrabbi3/pacelens/pull/56) — `production/53-ios-aspect-evidence` (draft), stacked on
[PR #55](https://github.com/golamrabbi3/pacelens/pull/55).

- [x] Read only explicit Core Media track-format pixel-aspect extension and
  selected Core Video pixel-buffer attachment on the mapped iOS path.
  Preserve both separately, including missing/invalid reports; validate
  positive exact integral spacing within the existing Dart wire range.
  No synthesized square ratio or display-size inference.
- [x] Extend existing shared Dart rational aspect evidence to iOS full-raster
  geometry; preserve kind and aspect identity, reject incompatible edits
  and missing/conflicting aspect-corrected coordinates. Internal trajectory
  preparation still requires exact recheck and native candidates.
- [x] Add XCTest format/attachment and invalid-input fixtures; Dart iOS
  agreement/conflict and existing full-raster/identity regressions.
- [ ] Next: actual iOS decoded-buffer, exact PTS/edit-list, orientation,
  crop and aspect device verification; iOS capture, automatic/specialized
  tracking, measured reference validation and release QA remain.

Verification: Apple format-description extension and Core Video buffer
attachment APIs reviewed; original source hashes, independent rational
fixtures and staged diff checked. Flutter/Dart/Kotlin/Android SDK/Xcode
unavailable; analyze/tests/APK/format attempted but not executed. No native,
media, device or physical validation. Track and decoder reports may derive
from propagated metadata, so agreement is not independent measurement.
Imported speed remains disabled. Declarative wire maps/test fixtures are
length exceptions. No dependencies, credentials, publishing or merges.


## Increment 54 — draft iOS fixed-rate capture catalog

Review: [PR #57](https://github.com/golamrabbi3/pacelens/pull/57) — `production/54-ios-capture-catalog` (draft), stacked on
[PR #56](https://github.com/golamrabbi3/pacelens/pull/56).

- [x] Preserve advertised AVFoundation ranges; expose exact rational
  integral upper-rate candidates from a conservative subset of physical
  rear wide-angle 8-bit NV12 formats, 60–240 FPS and bounded dimensions.
  Reject fractional/rounded/invalid duration evidence rather than rounding.
- [x] Carry a session-local format token through the shared Dart capability
  model and deduplication; label exact-duration candidates separately.
  Internal resolver re-enumerates and matches camera, token, dimensions
  and fixed rate. Android wire behavior unchanged when token absent.
- [x] Add native rational/request fixtures, Dart token identity regression
  and Xcode source registration. iOS recording commands remain disabled.
- [ ] Next: session configuration under exclusive device lock, readback,
  actual local capture and sample/drop timing evidence, permission and
  lifecycle/ownership, iOS/Android physical test matrix, automatic and
  specialized tracking, reference validation and release QA.

Verification: Apple active format and supported duration configuration
docs reviewed; source hashes, independent rational endpoint arithmetic and
staged diff checked. Flutter/Dart/Kotlin/Android SDK/Xcode unavailable;
analyze/tests/APK/format attempted but not executed. Draft only. The
session-local format token is not persistent identity, and the reported
capabilities are not proof of actual configured rate or sensor timing.
No native/device validation. Declarative payload/test setup is a length
exception. No dependencies, credentials, publishing or merges.


## Increment 55 — draft iOS owned capture session preparation

Review: [PR #58](https://github.com/golamrabbi3/pacelens/pull/58) — `production/55-ios-capture-session` (draft), stacked on
[PR #57](https://github.com/golamrabbi3/pacelens/pull/57).

- [x] Re-resolve the exact capture request on a background owner; require
  existing camera permission, attach one video input and one native
  data output, set supported device format/equal duration inside the
  session transaction under exclusive device configuration lock.
- [x] Request matching NV12 subtype, full output dimensions, late-frame
  discard and no mirroring/stabilization; validate post-commit format,
  rational duration, input-priority preset and output readback.
- [x] Dedicated serial sample queue and actual image-buffer dimension/
  subtype guard for later sample timing and writer; failure detaches owned
  input/output, no camera start or user-visible recording. Explicit owner
  stop/drain contract before teardown.
- [x] Add native rational readback and synthetic pixel-buffer fixtures,
  Xcode source registration and documentation.
- [ ] Next: actual sample PTS/drop evidence with bounded local writer,
  interruption/stop/drain/cleanup, permission and ownership bridge,
  device tests and physical reference validation, automatic/specialized
  tracking, calibrated speed and release QA.

Verification: Apple active-format transaction, output pixel-format and
buffer-size/drop semantics reviewed; original/new source hashes, independent
rational fixtures and staged diff checked. Flutter/Dart/Kotlin/Android SDK/
Xcode unavailable; analyze/tests/APK/format attempted but not executed.
Draft only, no runtime/device validation. Configuration readback is not
measured cadence; future owner must release other preview/capture sessions,
verify after startRunning, handle blocking calls/interruption, and drain
sample callbacks. Failure removes local session configuration but does not
restore external camera format settings. Declarative test fixtures and
error mapping are length exceptions. No dependencies, credentials,
permissions changes, publishing or merges.


## Increment 56 — draft iOS delivered sample cadence evidence

Review: [PR #59](https://github.com/golamrabbi3/pacelens/pull/59) — `production/56-ios-sample-cadence`, stacked on
[PR #58](https://github.com/golamrabbi3/pacelens/pull/58).

- [x] Serial native callback observer, shared buffer format guard and actual
  delivered presentation timestamps; no retained buffers or synthetic timing.
- [x] Constant-state exact rational interval bounds, separated rejected
  samples and drop notifications, continuity refusal for gaps with observed
  rejection/drop, duplicate/backward PTS or inexact arithmetic.
- [x] Xcode registration and synthetic XCTest cases for mixed timescales,
  discontinuity/rejection, invalid PTS, duplicate/backward order, single sample.
- [ ] Wire owner/writer and bounds, permission/lifecycle, encoded-file PTS
  reconciliation, native/device/reference validation; automatic tracking,
  calibrated speed and release QA still pending.

Verification: Apple callback/drop and CoreMedia rounding semantics reviewed;
staged diff and source hashes checked; Flutter/Dart/Xcode unavailable, analyze,
test, debug APK and format attempted but not executed. Native tests unrun.
Draft only. Drop notifications are not exact lost-frame counts, and observed
elapsed does not certify uniform cadence, no silent loss, or sensor timing.
No dependencies, publication, merges or credentials changes.


## Increment 57 — draft bounded iOS staged video writer

Review: [PR #60](https://github.com/golamrabbi3/pacelens/pull/60) — `production/57-ios-staged-writer`, stacked on
[PR #59](https://github.com/golamrabbi3/pacelens/pull/59).

- [x] Video-only real-time H.264 MP4 writer, exact selected raster and
  sample format guard; source-time session at first actual PTS.
- [x] Strict increasing exact timestamps, 2,400 accepted-sample cap
  and ten-second accepted PTS span; no app-side queue, retry or retiming.
  Explicit terminal admission failure and independent accepted count.
- [x] Async staged finalization only after at least two successful appends
  and completed writer status; pre-finish abort contract.
- [x] Native admission fixtures, Xcode registration and documentation.
- [ ] Next: exclusive private scratch allocation/free space and cleanup,
  wall-time/file-size limits, serial session/callback owner, interrupt and
  stop/drain/finalization lifecycle, actual encoded PTS reconciliation,
  native/device/reference tests, automatic tracking, calibrated speed,
  release QA.

Verification: Apple AVAssetWriter real-time append/backpressure and
finalization semantics reviewed; staged diff, source hashes and independent
rational arithmetic fixtures checked.
Flutter/Dart/Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. XCTest unrun; draft only. Compression target is not a
hard byte cap; native memory and call latency unverified. Writer admission
is not encoded count or sensor timing. No channel/UI enabled, no
dependencies, credentials, permissions, publishing or merges.


## Increment 58 — draft private iOS capture scratch leases

Review: [PR #61](https://github.com/golamrabbi3/pacelens/pull/61) — `production/58-ios-capture-scratch`, stacked on
[PR #60](https://github.com/golamrabbi3/pacelens/pull/60).

- [x] Single process-owner private cache lease with exclusive UUID directory
  and nonexistent clip path, initial 256 MiB free-capacity gate.
- [x] Cooperative 128 MiB growing/final size checks; final file must exist,
  be regular and nonempty; stale leases cannot delete current clips.
- [x] Conservative first-use orphan recovery; exact directory names, no
  unexpected entries/symlinks or recursive deletion of nonempty directories;
  cleanup errors preserve the active lease for retry.
- [x] Native storage fixtures, Xcode registration and scoped Apple required
  reason API declarations for disk space, app-container metadata and
  existing elapsed-time checks.
- [ ] Next: capture owner, periodic wall-time and size checks, visible
  capacity errors, stop/drain/interrupt/finalization, actual file PTS
  reconciliation, UI/channel handoff, complete privacy/dependency audit,
  device/reference validation, automatic tracking, speed and release QA.

Verification: Apple required-reason API semantics reviewed; staged diff,
source hashes and plist syntax checked. Flutter/Dart/Xcode unavailable;
analyze/test/debug APK/format attempted but not executed. XCTest unrun.
Draft only. Capacity is a snapshot and size is a cooperative check, not
a hard byte quota. No capture enabled and no imported/saved media cleanup.
No dependencies, credentials, runtime permission changes, publishing or merges.


## Increment 59 — draft iOS capture sample sink integration

Review: [PR #62](https://github.com/golamrabbi3/pacelens/pull/62) — `production/59-ios-capture-sink`, stacked on
[PR #61](https://github.com/golamrabbi3/pacelens/pull/61).

- [x] Create bounded writer/sink using one prepared session's exact format,
  private lease and serial sample queue; attach separately before start.
- [x] Initially disarmed sink, explicit arm after future post-start check,
  synchronous format-checked sample admission, separate delivered/drop
  evidence and writer-admitted evidence, no buffer queue or retiming.
- [x] Terminal first sample/writer fault closes admission and reports once;
  drain/finish/abort contract and staged combined evidence.
- [x] Synthetic native sample/fake-writer fixtures and Xcode registration.
- [ ] Next: actual background session lifecycle, interrupt/error observers,
  wall-time/size checks, stop/detach/drain, stale completion and cleanup,
  encoded-file timing reconciliation, channel/UI, native/device/reference
  validation, automatic tracking, calibrated speed and release QA.

Verification: Apple capture session and sample buffer documentation reviewed;
staged diff and source hashes checked. Flutter/Dart/Xcode unavailable;
analyze/test/debug APK/format attempted but not executed. XCTest unrun.
Draft only; synthetic test writer is isolated to tests, not runtime evidence.
Declarative sample fixture setup is a function-length exception. No session
is started by this slice. No dependencies, credentials, runtime permission
changes, publishing or merges.


## Increment 60 — draft iOS internal capture run lifecycle

Review: [PR #63](https://github.com/golamrabbi3/pacelens/pull/63) — `production/60-ios-capture-run`, stacked on
[PR #62](https://github.com/golamrabbi3/pacelens/pull/62).

- [x] Single background run reserves lease, prepares/attaches exact session,
  starts it, checks running/interruption/format, arms serial sample sink.
- [x] Cooperative 250 ms monitor checks readback and growing file; normal
  stop at eight seconds armed wall time. Session and sample faults terminate.
- [x] Stop/detach/drain before async finish, cancel invalidates in-flight
  result, validate staged URL/size, retain lease until release; cleanup retry.
- [x] Native wall-budget and synchronous start-failure fixtures, registration.
- [ ] Next: finalized MP4 timing/geometry reconciliation, process-owned run
  orchestration, foreground/permission and channel/UI, actual device and
  reference validation, automatic tracking, calibrated speed and release QA.

Verification: Apple capture session notification and blocking start/stop
semantics reviewed; staged diff and source hashes checked. Flutter/Dart/
Xcode unavailable; analyze/test/debug APK/format attempted but not executed.
Native XCTest unrun. Declarative test fixture setup and assertions are
function-length exceptions. Draft only. Platform call/finalization latency and
cooperative storage bounds are not hard time/byte guarantees. No user-facing
recording or physical timing claim. No dependencies, credentials, runtime
permission changes, publishing or merges.


## Increment 61 — draft iOS finalized capture file reconciliation

Review: [PR #64](https://github.com/golamrabbi3/pacelens/pull/64) — `production/61-ios-capture-file-evidence`, stacked on
[PR #63](https://github.com/golamrabbi3/pacelens/pull/63).

- [x] Keep a bounded sequence of successfully appended rational PTS, not
  buffers; exact source-offset comparison for every compressed file sample.
- [x] Require a readable single H.264 video track, exact raster/full clean
  aperture/identity transform, positive bounded duration, full reader completion and exact
  count/order/PTS (zero origin); fail closed on mismatch.
- [x] Separate serial verifier with cooperative scan deadline, exact lease
  URL/size checks before/after and cancellation invalidating stale success;
  no release before writer/reader terminates.
- [x] Native rational alignment and mismatch/count fixtures, registration.
- [ ] Next: process-level run owner, foreground permission/lifecycle,
  explicit delivered/writer/encoded evidence contract, Flutter handoff/UI,
  native/device/reference validation, automatic tracking, speed, release QA.

Verification: Apple writer source-time mapping and reader stored-sample
semantics reviewed; staged diff, source hashes and independent rational
fixtures checked. Flutter/Dart/Xcode unavailable; analyze/test/debug APK/
format attempted but not executed. Native XCTest unrun. Draft only: strict
zero-origin exact equality may reject native MP4 timebase quantization;
full compressed evidence is not decoded-frame or sensor timing. File size
recheck is not a content hash; scratch ownership is internal. No user-visible
recording, credentials, permissions, publishing or merges.


## Increment 62 — draft iOS process capture ownership

Review: [PR #65](https://github.com/golamrabbi3/pacelens/pull/65) — `production/62-ios-capture-owner`, stacked on
[PR #64](https://github.com/golamrabbi3/pacelens/pull/64).

- [x] Single process-scoped queue and capture slot, generation guards,
  one pending stop/collect and retained auto-stopped result.
- [x] Single-use collection, exact clip release, disposal cancellation
  waiting for terminal writer/reader, pending callback cancellation,
  cleanup retry retaining the slot.
- [x] Native fake-run lifecycle fixtures and Xcode registration.
- [ ] Next: foreground permission/engine lifecycle, typed iOS
  delivered/writer/encoded evidence, debug channel/UI, retained preview
  handoff, native/device/reference validation, automatic tracking,
  calibrated speed and release QA.

Verification: staged diff and original/new source hashes checked.
Flutter/Dart/Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. XCTest unrun. Draft only; fake owner run is test-only.
Declarative fixture setup and assertions are function-length exceptions.
No foreground or channel integration or user-visible capture yet.
No dependencies, credentials, permissions, publishing or merges.


## Increment 63 — draft iOS capture evidence contract

Review: [PR #66](https://github.com/golamrabbi3/pacelens/pull/66) — `production/63-ios-capture-evidence`, stacked on
[PR #65](https://github.com/golamrabbi3/pacelens/pull/65).

- [x] Internal version-1 compact map with distinct delivered, writer and
  reconciled encoded count/timing domains; rational `[value, timescale]`
  pairs, duration, size and geometry; no frame buffers or full PTS array.
- [x] Reject inconsistent delivery/count/endpoints/file before staged success.
  Preserve drop notification counts and omit unavailable continuous span.
- [x] Native fixture coverage for rational endpoints, drop discontinuity,
  inconsistent counts and endpoints; Xcode source registration.
- [ ] Next: strict Dart platform-specific parser, foreground permission and
  engine lifecycle, channel and retained preview/UI, device/reference
  validation, automatic tracking, calibrated speed and release QA.

Verification: staged diff and source hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed.
XCTest unrun. Declarative fixture setup and assertions are function-length
exceptions. Draft only; no channel exposure or sensor cadence, decoded
frame or physical accuracy claim. No dependencies, credentials, permissions,
publishing or merges.


## Increment 64 — draft Dart iOS capture evidence parsing

Review: [PR #67](https://github.com/golamrabbi3/pacelens/pull/67) — `production/64-ios-evidence-parser`, stacked on
[PR #66](https://github.com/golamrabbi3/pacelens/pull/66).

- [x] Typed delivered/writer/encoded records; strict source/version, bounded
  samples/size/geometry and exact rational span/interval/drop validation
  without rounding or floating-point arithmetic.
- [x] Optional iOS-only recorded-video evidence with matching dimensions and
  rounded microsecond duration; no mixing with Android Camera2 cadence.
- [x] Add parser and mock-channel regression fixtures for timing, large
  origin, malformed and contradictory evidence.
- [ ] Next: foreground permission/engine lifecycle, native recording channel,
  retained preview handoff and UI, real-device/reference validation,
  automatic tracking, calibrated speed and release QA.

Verification: staged diff and source blob hashes checked; Flutter/Dart/Xcode
unavailable, analyze/test/debug APK/format attempted but not executed.
Dart tests unrun. Declarative fixture and test registration definitions
are function-length exceptions. Native recording is not enabled; no
sensor cadence, decoded frame or physical accuracy claim. No credentials,
permissions, dependencies, publishing or merges.


## Increment 65 — draft iOS foreground capture authorization

Review: [PR #68](https://github.com/golamrabbi3/pacelens/pull/68) — `production/65-ios-foreground-access`, stacked on
[PR #67](https://github.com/golamrabbi3/pacelens/pull/67).

- [x] Active single-window scene generation invalidation, explicit native
  video permission request (no automatic recording), current authorization
  checks before token issuance and on owner/run queues.
- [x] Cooperative owner cancellation on scene deactivation/background/
  disconnect, stale start/collection rejection and collected lease retention.
- [x] Native fixtures for token invalidation, denied access, pending
  collection cancellation, stale admission and retained preview lease;
  Xcode registration.
- [ ] Next: engine detachment and native debug recording channel, stale
  main-thread completion guard/clip release, retained preview/UI, device
  and reference verification, automatic tracking, calibrated speed and release QA.

Verification: Apple AVFoundation authorization/request and UIKit scene
deactivation semantics reviewed; staged diff and blob hashes checked.
Flutter/Dart/Xcode unavailable; analyze/test/debug APK/format attempted
but not executed; XCTest unrun. Declarative fixture setup and assertions
are function-length exceptions. Draft only: OS calls and background
cancellation remain cooperative, no capture channel or permission prompt
is exposed to Flutter yet. Existing camera usage description is unchanged;
no dependencies, credentials, publishing or merges.


## Increment 66 — draft iOS client-scoped clip ownership and response

Review: [PR #69](https://github.com/golamrabbi3/pacelens/pull/69) — `production/66-ios-client-clip-ownership`, stacked on
[PR #68](https://github.com/golamrabbi3/pacelens/pull/68).

- [x] Shared owner requires a per-engine client ID; collect, discard,
  retain/release and disposal reject foreign clients. Foreground owner
  cancellation remains process-scoped and lease-safe.
- [x] Explicit retained-preview state survives generic disposal and
  foreground loss; only exact client/URI release can remove the lease.
- [x] Compact native stopRecording envelope matching the typed Dart
  contract, geometry and exact rounded duration, no inferred FPS/motion.
- [x] Native regression fixtures and Xcode registration.
- [ ] Next: debug-only Flutter plugin registration, engine detach and
  stale main-thread result disposal, preview reader quiescence before
  detach release, UI, device/reference validation, automatic tracking,
  calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed;
XCTest unrun. Declarative fixtures/assertions are function-length exceptions.
Draft only: client isolation and response builder not wired to an engine;
retained lease requires explicit release until engine reader teardown is
implemented. No permissions, credentials, dependencies, publishing or merges.


## Increment 67 — draft iOS debug recording channel

Review: [PR #70](https://github.com/golamrabbi3/pacelens/pull/70) — `production/67-ios-debug-recording-channel`, stacked on
[PR #69](https://github.com/golamrabbi3/pacelens/pull/69).

- [x] Debug-only published Flutter plugin, internal main-thread session
  for permission, selection, start, stop, discard and dispose; release
  builds keep unsupported capture stub.
- [x] Per-engine client and one-shot reply ticket, foreground recheck at
  success, stale exact-clip cleanup, detach cancellation/disposal.
- [x] Native reply-gate and mocked capture/collect/discard fixtures,
  Xcode registration and docs.
- [ ] Next: preview-reader quiescence and retention/release methods,
  debug iOS UI/status, device and reference validation, automatic
  tracking, calibrated speed and release QA.

Verification: Flutter plugin registrar publication/detach contract reviewed;
staged diff and source blob hashes checked. Flutter/Dart/Xcode unavailable;
analyze/test/debug APK/format attempted but not executed; XCTest unrun.
Existing AppDelegate framework-required channel registration and declarative
test fixtures/assertions are function-length exceptions. Draft only: iOS
route remains disabled, preview methods not exposed, actual engine detach
ordering and native capture/device behavior unverified. No permission
manifest, dependencies, credentials, publishing or merges.


## Increment 68 — draft iOS native reader quiescence

Review: [PR #71](https://github.com/golamrabbi3/pacelens/pull/71) — `production/68-ios-reader-quiescence`, stacked on
[PR #70](https://github.com/golamrabbi3/pacelens/pull/70).

- [x] Global reader admission fence: cleanup waits for all admitted
  inspection/selected-frame workers to return from autorelease pools;
  no new reads until all cleanup callbacks finish.
- [x] Engine-local read scope suppresses detached replies, not live
  reader reservations. Wire discard, stale release and disposal through
  the fence, including failed-start and engine detach cleanup.
- [x] Native regression fixtures for concurrent readers/cleanup,
  duplicate reader completion and old/new engine scopes; Xcode registration.
- [ ] Next: exact retain/release and retained engine-detach cleanup
  through the fence, debug iOS UI/status, native/device/reference
  validation, automatic tracking, calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed;
XCTest unrun. Existing AppDelegate framework registration and declarative
fixture/assertions are function-length exceptions. Draft only: global
fence conservatively blocks unrelated local reads during capture cleanup;
blocking native calls and actual engine detachment order unverified.
No new dependencies, permissions, credentials, publishing or merges.


## Increment 69 — draft iOS debug preview retention

Review: [PR #72](https://github.com/golamrabbi3/pacelens/pull/72) — `production/69-ios-preview-retention`, stacked on
[PR #71](https://github.com/golamrabbi3/pacelens/pull/71).

- [x] Debug channel exact-URI retain and release with separate preview
  phases, generic dispose preserving retained or transitioning previews.
- [x] Engine detach drains native readers before owner-scoped retained
  cleanup; joins pending disposal and retries failed disposal once.
- [x] Regression fixtures for exact URI, retained disposal, reader fence,
  foreign-client rejection and joining pending disposal.
- [ ] Next: debug iOS UI/status, native/device/reference validation,
  automatic tracking, calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed;
XCTest unrun. Declarative test fixtures/assertions are function-length
exceptions. Draft only: iOS route still disabled, global reader fencing
conservative, detached cleanup failure may retain the owner slot until
process restart; no physical timing or speed validation. No dependencies,
permissions, credentials, publishing or merges.


## Increment 70 — draft shared iOS debug capture UI and evidence

Review: [PR #73](https://github.com/golamrabbi3/pacelens/pull/73) — `production/70-ios-debug-capture-ui`, stacked on
[PR #72](https://github.com/golamrabbi3/pacelens/pull/72).

- [x] Shared setup/route gate: debug non-web only, Android fixed profile,
  iOS exact native format token and bounded integer rate/geometry; native
  re-resolution remains authoritative.
- [x] Reuse capture/retained preview workflow. Show delivered, writer and
  encoded evidence separately with exact interval pairs, drop caveat and
  explicit missing evidence. Remove platform-specific auto-stop claim.
- [x] Failed start/stop requests native disposal before permission retry;
  regression fixtures cover gate, evidence display and failed-stop cleanup.
- [ ] Next: native terminal/interruption status, cleanup recovery,
  native/Flutter/device/reference validation, automatic tracking,
  calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed;
widget tests and XCTest unrun. Declarative widgets, fixtures and assertions
are function-length exceptions. No screenshots because the SDK is absent.
Draft only: debug route available in source, not native/device verified;
no sensor FPS, speed, live viewfinder or real-time native status claim.
No dependencies, permissions, credentials, publishing or merges.


## Increment 71 — draft iOS debug terminal status snapshots

Review: [PR #74](https://github.com/golamrabbi3/pacelens/pull/74) — `production/71-ios-terminal-status`, stacked on
[PR #73](https://github.com/golamrabbi3/pacelens/pull/73).

- [x] Read-only owner-client snapshot with foreground recheck: pending,
  ready, failed or inactive; does not consume clip or reveal its URI.
- [x] Debug bridge admits at most one pending status read per session.
  Typed Dart parser rejects unrecognized values; iOS debug controller
  polls at 500 ms while awaiting collection, at most one in flight.
- [x] Stop polling on terminal/unavailable, lifecycle changes or disposal;
  stale replies cannot change current status. Explicit stop/collect still
  validates the result and cleans failures. Regression fixtures for
  owner isolation, terminal states, parser and stale replies.
- [ ] Next: cleanup/lifecycle retry, SDK/device/reference validation,
  automatic tracking, calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed;
XCTest and Flutter tests unrun. Declarative test fixtures/assertions are
function-length exceptions. Draft only: snapshot polling is not a native
status stream, platform calls may block, no physical or sensor timing claim.
No dependencies, permissions, credentials, publishing or merges.


## Increment 72 — draft native debug cleanup recovery

Review: [PR #75](https://github.com/golamrabbi3/pacelens/pull/75) — `production/72-native-cleanup-recovery`, stacked on
[PR #74](https://github.com/golamrabbi3/pacelens/pull/74).

- [x] Failed start/stop and lifecycle suspension share an asynchronous
  cleanup state; permission/start remain blocked until disposal responds.
- [x] Failed cleanup exposes explicit retry; stale completions and route
  teardown cannot publish success or duplicate the in-flight request.
- [x] iOS owner same-client disposal joins foreground cancellation and
  shares terminal cleanup success/failure; foreign clients remain rejected.
  Detach-specific retry remains intact. Add regression fixtures.
- [ ] Next: Android terminal worker/file cleanup acknowledgement,
  SDK/device/reference validation, automatic tracking, calibrated speed
  and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
unavailable; analyze/test/debug APK/format attempted but not executed;
XCTest and Flutter tests unrun. Declarative test fixtures/assertions and
widget layout are function-length exceptions. Draft only: Android dispose
still acknowledges before actual worker/file cleanup, so the controller
cannot prove release there. Native calls can block and device behavior
remains unverified. No dependencies, credentials, publishing or merges.


## Increment 73 — draft Android terminal disposal acknowledgement

Review: [PR #76](https://github.com/golamrabbi3/pacelens/pull/76) — `production/73-android-terminal-disposal`, stacked on
[PR #75](https://github.com/golamrabbi3/pacelens/pull/75).

- [x] Android channel holds one disposal reply until current attempt
  terminal callback and known unretained file cleanup return.
- [x] Main-thread exact clip slot with one deletion, quarantine on disposal,
  retention on failed deletion, and retry; stale deletion cannot clear a
  different clip. Retained preview remains separate.
- [x] Cancellation, route disposal and manual discard share cleanup path;
  add JVM regression fixtures for the lease state.
- [ ] Next: physical camera close/recorder and preparation cleanup evidence
  (existing timeout/failure paths can still emit terminal without confirmed
  release), retained-reader teardown, SDK/device/reference validation,
  automatic tracking, calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
and Kotlin/Android SDK unavailable; analyze/test/debug APK/format attempted
but not executed; native JVM tests unrun. Declarative test assertions are
function-length exceptions. Draft only: worker terminal acknowledgement
and known staged deletion are not proof of physical camera or recorder
release; lower-level cleanup and callback ordering remain unverified.
No dependencies, permissions, credentials, publishing or merges.


## Increment 74 — draft Android unconfirmed cleanup quarantine

Review: [PR #77](https://github.com/golamrabbi3/pacelens/pull/77) — `production/74-android-cleanup-quarantine`, stacked on
[PR #76](https://github.com/golamrabbi3/pacelens/pull/76).

- [x] Distinguish close timeout, recorder/surface release and preparation
  scratch deletion failures from ordinary terminal capture failure.
- [x] Quarantine process-wide exact capture owner on unconfirmed cleanup;
  reject disposal acknowledgement, new permission/selection/start, and
  stale owner release until full process restart.
- [x] Shared controller restart-required phase; known collected-file
  cleanup remains retryable. Add JVM and Flutter regression fixtures.
- [ ] Next: Android retained-reader teardown and native callback/close
  race verification, SDK/device/reference tests, automatic tracking,
  calibrated speed and release QA.

Verification: staged diff and source blob hashes checked. Flutter/Dart/Xcode
and Kotlin/Android SDK unavailable; analyze/test/debug APK/format attempted
but not executed; native JVM and Flutter tests unrun. Declarative test
assertions are function-length exceptions. Draft only: timeout quarantine
is not proof of physical resource release; no in-process automatic recovery.
No dependencies, permissions, credentials, publishing or merges.


## Increment 75 — draft Android retained preview reader fence

Review: [PR #78](https://github.com/golamrabbi3/pacelens/pull/78) — `production/75-android-retained-reader-fence`, stacked on
[PR #77](https://github.com/golamrabbi3/pacelens/pull/77).

- [x] Process-wide main-thread read admission fence blocks new native
  inspection and selected-frame/timestamp readers during retained cleanup,
  and waits for admitted worker calls to return before deletion.
- [x] Retained clip exact client token, single in-flight deletion, stale
  completion guard, owner retry on failure; generic disposal preserves it.
- [x] Engine detach unregisters reader handlers, suppresses stale selected
  frame replies, and requests retained cleanup through the same fence.
- [x] JVM fixtures for multiple readers, cleanup admission, retry and
  foreign/stale clip ownership.
- [ ] Next: native close/callback and device validation, detached failed
  cleanup recovery, unretained cleanup/read coordination, automatic
  tracking, calibrated speed, SDK/reference and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; JVM tests unrun. Existing framework-declarative
engine channel registration and declarative test assertions are function
length exceptions. Draft only: global fence is intentionally conservative;
waiting for native calls to return is not proof of physical codec release.
Failed detached deletion may require restart; no timeout-based deletion,
physical validation, new dependencies, credentials, publishing or merges.


## Increment 76 — draft Android collected clip cleanup coordination

Review: [PR #79](https://github.com/golamrabbi3/pacelens/pull/79) — `production/76-android-collected-reader-fence`, stacked on
[PR #78](https://github.com/golamrabbi3/pacelens/pull/78).

- [x] Hold exact process capture owner through pending or collected file
  after successful terminal result; release only after deletion or preview
  transfer. Failed deletion after detach quarantines capture.
- [x] Both retained and unretained deletion use shared worker function and
  bounded serial cleanup batch (two operations); reader admission remains
  closed across the batch, and worker post failure returns false.
- [x] Extend JVM fence fixture to cover two queued deletions, no read
  admission between them and capacity rejection.
- [ ] Next: detached retained cleanup recovery, startup orphan read
  coordination, native callback/device validation, automatic tracking,
  calibrated speed, SDK/reference tests and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; JVM tests unrun. Declarative test assertions
are function-length exceptions. Draft only: app-side cleanup ordering,
not proof of native codec release; detached retained failure still may
require restart. No physical validation, new dependencies, credentials,
publishing or merges.


## Increment 77 — draft Android detached retained cleanup recovery

Review: [PR #80](https://github.com/golamrabbi3/pacelens/pull/80) — `production/77-android-detached-retained-recovery`, stacked on
[PR #79](https://github.com/golamrabbi3/pacelens/pull/79).

- [x] Mark only the exact retained owner detached; join a pending deletion
  and block new capture selection/admission until successful cleanup.
- [x] Retry failed detached deletion once within the same worker/fence
  operation; on exhausted or unadmitted cleanup keep the exact file and
  report process-restart-required. Attached failures remain owner-retryable.
- [x] JVM fixtures for detach during deletion, owner isolation, successful
  retry, exhausted retry and admission failure.
- [ ] Next: startup orphan recovery/read coordination, native callback and
  device validation, automatic tracking, calibrated speed, SDK/reference
  tests and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; JVM fixtures unrun. Declarative test assertions
are function-length exceptions. Draft only: reader call-return fencing and
one bounded retry do not certify physical codec release, file-system or
restart behavior. No dependencies, credentials, publishing or merges.


## Increment 78 — draft Android startup scratch recovery coordination

Review: [PR #81](https://github.com/golamrabbi3/pacelens/pull/81) — `production/78-android-startup-scratch-fence`, stacked on
[PR #80](https://github.com/golamrabbi3/pacelens/pull/80).

- [x] First capture keeps its exact process lease and waits for shared
  native reader admission to close before private scratch recovery.
- [x] Main-thread recovery gate records success once; failure/admission
  rejection remains retryable. Cancelled/stale attempt cannot open camera
  after recovery. Directory scope and matching-file deletion checked.
- [x] JVM fixtures for reader wait, duplicate/admission rejection, retry,
  successful one-time recovery and preservation of unrelated files.
- [ ] Next: native callback/device validation, automatic tracking,
  calibrated speed, SDK/reference tests and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; JVM fixtures unrun. Declarative test assertions
are function-length exceptions. Draft only: process-local native reader
call-return fencing; independent plugin readers and physical device behavior
unverified. Directory listing remains non-streaming; no physical validation,
new dependencies, credentials, publishing or merges.


## Increment 79 — draft automatic motion candidate detector

Review: [PR #82](https://github.com/golamrabbi3/pacelens/pull/82) — `production/79-preview-motion-candidates`, stacked on
[PR #81](https://github.com/golamrabbi3/pacelens/pull/81).

- [x] Draft bounded three-preview middle-region motion detector on decoded
  luma; require adjacent candidate keys with agreeing exact rational times,
  compatible rasters and bounded forward gaps.
- [x] Same-polarity temporal intersection reduces two-frame ghosts;
  broad scene-change and candidate overflow fail closed. Return region
  centres, bounds and measured change fractions only; no identity or speed.
- [x] Synthetic regression fixtures for displaced bright/dark regions,
  ambiguity/overflow, scene change, polarity, timing and geometry rejection.
- [ ] Next: sequential exact-source retrieval and review UI for initial
  candidates, identity continuity, specialized tracking, calibrated speed,
  native callback/device and SDK/reference validation, release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; Flutter fixtures unrun. Declarative test
assertions are function-length exceptions. Draft only: fixed thresholds
need reference testing; temporal intersection can miss slow/overlapping
motion and produce other scene-change regions. No UI, automatic identity,
classification, physical validation, dependencies, credentials or merges.


## Increment 80 — draft exact-source motion window retrieval

Review: [PR #83](https://github.com/golamrabbi3/pacelens/pull/83) — `production/80-preview-motion-window`, stacked on
[PR #82](https://github.com/golamrabbi3/pacelens/pull/82).

- [x] Require current exact rational middle sample, two bounded adjacent
  candidate targets and recorded local-source metadata before scan.
- [x] Retrieve neighbors serially with exact time/raster checks and
  source-stamp checks around individual requests and whole scan; dispose
  each temporary image after reading luma. Preserve displayed middle frame
  and navigation revision, with no accepted point or speed written.
- [x] Busy gate, cooperative cancellation/closure and source invalidation;
  regression fixtures for decoded synthetic PNGs, request ordering, wrong
  native time, cancellation, source mutation and missing prerequisites.
- [ ] Next: initial candidate review UI with workflow/frame identity and
  cancellation checks, identity continuity, specialized modes, speed,
  performance, native callbacks and SDK/device/reference release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; Flutter fixtures unrun. Declarative test
assertions are function-length exceptions. Draft only: local metadata
checks do not prove immutable source identity; three preview luma buffers
and bounded detector scratch remain in memory, CPU latency unmeasured.
No UI, automatic acceptance, physical validation, dependencies, credentials,
publishing or merges.


## Increment 81 — draft initial motion-region review UI

Review: [PR #84](https://github.com/golamrabbi3/pacelens/pull/84) — `production/81-motion-region-review`, stacked on
[PR #83](https://github.com/golamrabbi3/pacelens/pull/83).

- [x] Calibrated unannotated exact middle preview offers cancellable scan
  when adjacent samples and source checks are available.
- [x] Review-only region buttons place the centre on the existing editable
  preview as uncertain. Explicit save uses shared workflow validation
  plus current motion context; no automatic point persistence/acceptance.
- [x] Reject stale workflow/session/frame/revision results; clear drafts on
  invalidation and keep underlying request busy during cancellation.
- [x] Synthetic widget fixtures for explicit uncertain save and draft
  invalidation. No fake observations.
- [ ] Next: region overlays and identity continuity, specialized modes,
  calibrated speed, performance, native callbacks and SDK/device/reference
  release QA; screen-level cancellation integration tests pending.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; widget fixtures unrun; screenshots unavailable.
Declarative UI/widget constructors and test assertions are function-length
exceptions. Draft only: region centres are not detected object identities;
selection uses preview marker rather than simultaneous region overlays.
No physical validation, dependencies, credentials, publishing or merges.


## Increment 82 — draft numbered motion-region overlays

Review: [PR #85](https://github.com/golamrabbi3/pacelens/pull/85) — `production/82-motion-region-overlays`, stacked on
[PR #84](https://github.com/golamrabbi3/pacelens/pull/84).

- [x] Render bounded numbered region outlines on the exact preview,
  reusing raster-edge transform and clip for fit, zoom and pan.
- [x] Highlight selected region and corresponding review chip; retain
  existing uncertain-point correction and explicit saving workflow.
- [x] Hide overlays on stale frame/result, no gesture interception;
  synthetic widget and transform tests for zoom, selection and stale frame.
- [ ] Next: conservative identity association and ambiguity fallback,
  specialized modes, calibrated speed, performance, SDK/device/reference
  validation and release QA. Screen-level cancellation tests pending.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; tests and screenshots unavailable. Declarative
UI and test fixture/assertion definitions are function-length exceptions.
Draft only: labels may overlap in dense/off-edge views; no auto acceptance,
object identity, confidence probability, speed or physical validation.
No dependencies, credentials, publishing or merges.


## Increment 83 — draft movement consistency veto

Review: [PR #86](https://github.com/golamrabbi3/pacelens/pull/86) — `production/83-preview-continuity-gate`, stacked on
[PR #85](https://github.com/golamrabbi3/pacelens/pull/85).

- [x] Shared domain gate uses only immediately adjacent accepted history,
  exact rational index/time agreement, raster/source and checked local
  metadata; bounded gap ratio and pixel residual veto appearance matches.
- [x] No prediction substituted as an observation; appearance ambiguity
  still fails closed, unknown adjacent history is explicitly appearance-only,
  known invalid/uncertain history falls back to manual placement.
- [x] Bind proposals to immutable track snapshot; display heuristic status,
  add domain and decoded synthetic PNG fixtures for irregular timing,
  veto, manual fallback, and track invalidation.
- [ ] Next: verified appearance continuity and occlusion/ambiguity handling,
  bounded multi-sample review, specialized modes, calibrated speed,
  performance, native callbacks, SDK/device/reference and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; tests/screenshots unavailable. Declarative
UI and test fixture/assertion definitions are function-length exceptions.
Draft only: fixed prediction thresholds are unvalidated heuristics and
may reject acceleration/bounces; prior reviewed pixels are not redecoded
in this increment. No identity or probability/physical accuracy claim,
automatic persistence, dependencies, credentials, publishing or merges.


## Increment 84 — draft exact reviewed patch continuity recheck

Review: [PR #87](https://github.com/golamrabbi3/pacelens/pull/87) — `production/84-reviewed-patch-continuity`, stacked on
[PR #86](https://github.com/golamrabbi3/pacelens/pull/86).

- [x] Reuse adjacent prior validation; reread exact accepted presentation
  identity and PNG digest under the local-source check and busy gate.
- [x] Prior patch must independently match the current accepted point
  within 2 preview pixels before next-sample appearance and kinematic
  checks; insufficient or changed evidence falls back to manual review.
- [x] Dispose temporary prior image, retain only bounded current/patch
  evidence, cancel before next request, preserve source invalidation.
- [x] Synthetic decoded PNG fixtures for sequential exact read, changed
  digest, textureless prior, cancellation, appearance/movement veto.
- [ ] Next: stale-draft save guards, ambiguity/occlusion handling and bounded
  multi-sample review, specialized tracking, calibrated speed, performance,
  native callbacks, SDK/device/reference and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Kotlin/Android SDK and Xcode unavailable; analyze/test/debug APK/format
attempted but not executed; fixtures/screenshots unavailable. Declarative
test fixtures/assertions and UI layout are function-length exceptions.
Draft only: additionally rereads one selected frame per linked suggestion;
latency, 2 px and existing patch thresholds unvalidated. Metadata checks
are not immutable source proof; no identity probability, calibrated speed,
physical validation, dependencies, credentials, publishing or merges.


## Increment 85 — draft review-bound point saves

Review: [PR #88](https://github.com/golamrabbi3/pacelens/pull/88) — `production/85-preview-proposal-save-guards`, stacked on
[PR #87](https://github.com/golamrabbi3/pacelens/pull/87).

- [x] Capture editor session, workflow and exact frame/revision at render;
  require active tracking context before writing any point.
- [x] Bind appearance review to original workflow and exact proposal;
  bind motion review to exact result, not just same-frame identity.
- [x] Preserve provenance through correction; no manual fallback; reset
  stale/replaced evidence and sync changes to saved points.
- [x] Add widget fixtures for corrected proposal routing, missing writer,
  same-frame replacement/removal, and motion replacement.
- [ ] Next: ambiguity/occlusion, bounded multi-sample review, specialized
  tracking, calibrated speed, performance, SDK/device/reference and release QA.

Verification: staged diff and source/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed; fixtures/screenshots unavailable. Declarative widget
construction and test fixture/assertion callbacks are function-length
exceptions. Draft only: no fresh source reread at save, identity proof,
physical validation, dependencies, credentials, publishing or merges.


## Increment 86 — draft reciprocal appearance consistency

Review: [PR #89](https://github.com/golamrabbi3/pacelens/pull/89) — `production/86-reciprocal-preview-matching`, stacked on
[PR #88](https://github.com/golamrabbi3/pacelens/pull/88).

- [x] Require an independent reverse patch match back to the original
  seed pixel centre within 2 px, with identical peak and boundary gates.
- [x] Apply the check to both candidate and earlier reviewed links; retain
  the exact next preview without proposing or saving a point on failure.
- [x] Reuse bounded seed luma; no extra native requests or retained images.
- [x] Synthetic luma/PNG fixtures for unique match, reverse ambiguity,
  seed identity mismatch, reviewed-link failure and current-frame fallback.
- [ ] Next: explicit lost/occluded review, bounded multi-sample review,
  specialized tracking, calibrated speed, performance, SDK/device/reference QA.

Verification: staged diff and original/new blob hashes checked; Flutter/Dart,
Android SDK and Xcode unavailable. Analyze/test/debug APK/format attempted
but not executed. Test fixtures/assertion callbacks and declarative UI are
function-length exceptions. Up to two bounded luma rasters retained during
matching (819,200 bytes of luma, excluding transient decode buffers); extra
synchronous correlation passes increase CPU cost and are not profiled.
Draft only: no identity proof, calibrated speed, physical validation,
dependencies, credentials, publishing or merges.


## Increment 87 — draft interrupted tracking review

Review: [PR #90](https://github.com/golamrabbi3/pacelens/pull/90) — `production/87-tracking-interruption-review`, stacked on
[PR #89](https://github.com/golamrabbi3/pacelens/pull/89).

- [x] Represent failed exact-target checks as typed transient interruption
  evidence, bound to the original track, seed and actual target frame.
- [x] Review current failure with manual placement or explicit one-sample
  skip; guard skip against stale workflow/identity/revision, native index
  and outstanding operations. Do not create a point or auto-reacquire.
- [x] Regression fixtures for missing texture, exact skip navigation,
  changed track and cancellation; preserve prior failure messages.
- [ ] Next: bounded multi-sample review and durable gap evidence,
  specialized tracking, shared calibrated speed, performance, SDK/device/
  reference and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widgets and regression fixtures/assertion
callbacks are function-length exceptions. Screenshot and execution pending.
Draft only: skipped samples remain unannotated, no persistent occlusion
classification, automatic reacquisition, accuracy, dependencies, credential
changes, publishing or merges.


## Increment 88 — draft unresolved preview sample evidence

Review: [PR #91](https://github.com/golamrabbi3/pacelens/pull/91) — `production/88-unresolved-preview-gaps`, stacked on
[PR #90](https://github.com/golamrabbi3/pacelens/pull/90).

- [x] Store user-marked exact unresolved identities in immutable session
  track, with shared capacity, source/raster/conflict and calibration gates.
- [x] Explicit marking and exact rereview UI; retain unresolved evidence
  through navigation, uncertain/rejected edits; accepted correction resolves.
- [x] Block evidence plan across explicit gaps, suppress automatic next
  suggestion onto a marked gap; no coordinate or observation manufactured.
- [x] Domain and workflow fixtures for correction, conflicts, reset and
  evidence veto.
- [ ] Next: bounded multi-sample review, replay/trajectory gap diagnostics,
  specialized profiles, speed, performance, SDK/device/reference and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widgets and test fixture/assertion callbacks
are function-length exceptions. No screenshots or runtime verification.
Draft only: session metadata, no database persistence or inferred occlusion,
physical validation, dependencies, credentials, publishing or merges.


## Increment 89 — draft gap-aware exact replay and coverage

Review: [PR #92](https://github.com/golamrabbi3/pacelens/pull/92) — `production/89-gap-aware-preview-replay`, stacked on
[PR #91](https://github.com/golamrabbi3/pacelens/pull/91).

- [x] Include explicit unresolved frame identities in chronological replay;
  exact frame/digest required, no marker, stop paced review at unresolved.
- [x] Distinguish unresolved candidate matches from nonaccepted-only and
  unannotated samples; report outside-index gaps and preserve window veto.
- [x] Controller, diagnostics and widget fixtures for gap review, pause,
  exact marker absence and nonduplicated coverage.
- [ ] Next: bounded multi-sample tracking review, specialized modes,
  calibrated speed, performance, SDK/device/reference and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widgets and test fixture/assertion callbacks
are function-length exceptions. Screenshots and execution pending.
Draft only: preview replay remains manual review, not continuous video;
no persistence, identity proof, physical validation, dependencies, credentials,
publishing or merges.


## Increment 90 — draft bounded exact-sample review queue

Review: [PR #93](https://github.com/golamrabbi3/pacelens/pull/93) — `production/90-bounded-sample-review-queue`, stacked on
[PR #92](https://github.com/golamrabbi3/pacelens/pull/92).

- [x] Queue at most eight interior unannotated native-indexed candidates,
  skip reviewed timestamps, expose next group as reviews are saved.
- [x] Guard exact navigation by original track/index/session/revision and
  active workflow; no decoded-image cache or automatic observations.
- [x] Allow explicit unresolved marking on any current eligible exact
  unannotated preview, independently of matcher failure.
- [x] Domain and widget fixtures for cap, ordering, stale context,
  rational index requirement, completion and busy selection.
- [ ] Next: bounded automatic proposal review, specialized profiles,
  calibrated speed, performance, SDK/device/reference and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widgets and test fixture/assertion callbacks
are function-length exceptions. Screenshots and execution pending.
Draft only: queue is candidate navigation, not verified coverage or automatic
tracking. No guessed points, physical validation, dependencies, credentials,
publishing or merges.


## Increment 91 — draft bounded human-gated assisted review

Review: [PR #94](https://github.com/golamrabbi3/pacelens/pull/94) — `production/91-assisted-review-sequence`, stacked on
[PR #93](https://github.com/golamrabbi3/pacelens/pull/93).

- [x] Optional four-sample review sequence from an accepted exact seed;
  reuse the single-request reciprocal and prior-history checks.
- [x] Immutable allowance only advances after exact current proposal is
  saved accepted; uncertain/rejected, missing or stale evidence stops.
- [x] Stop/cancel, lifecycle, navigation and workflow guards; no image
  cache or automatic accepted point, and no unreviewed template chain.
- [x] State-machine and widget fixtures for cap, explicit acceptance,
  stale and unsaved proposals and start control.
- [ ] Next: specialized profile integration, calibrated speed readiness,
  performance, SDK/device/reference and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widgets and test fixture/assertion callbacks
are function-length exceptions. Screenshots and execution pending.
Draft only: sequential human review, no autonomous tracking or accuracy
claim, dependencies, credentials, publishing or merges.


## Increment 92 — draft imported-preview measurement profile policy

Review: [PR #95](https://github.com/golamrabbi3/pacelens/pull/95) — `production/92-import-preview-profile-policy`, stacked on
[PR #94](https://github.com/golamrabbi3/pacelens/pull/94).

- [x] Freeze selected profile at import initiation and retain through edits;
  controller defaults to selected profile for other import callers.
- [x] Only Automatic may request generic motion/appearance assistance;
  manual and six specialized profiles retain manual exact review.
- [x] Preview identifies actual profile and limitations; regression fixtures
  cover selection changes and eligible exact-sample assistance gating.
- [ ] Next: validated specialized tracking, calibrated speed, performance,
  SDK/device/reference and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widgets, existing import orchestration and
test fixture/assertion callbacks are function-length exceptions.
Draft only: no specialized classifier, autonomous identity or speed claim,
physical validation, dependencies, credentials, publishing or merges.


## Increment 93 — draft debug projected-rate diagnostic

Review: [PR #96](https://github.com/golamrabbi3/pacelens/pull/96) — `production/93-debug-projected-rate`, stacked on
[PR #95](https://github.com/golamrabbi3/pacelens/pull/95).

- [x] Reuse calibrated native-rational trajectory fit, without fake confidence
  or camera motion values; signed axis rate and unit conversion only.
- [x] Withhold for incomplete review, excluded samples, timing metadata,
  mathematical quality, ambiguous edit sensitivity or incomplete/changed/
  nonzero-offset scene evidence. Debug UI only, stale snapshot guards reused.
- [x] Synthetic fixtures for both directions, missing/shifted scene, coverage,
  sideways displacement and withheld UI.
- [ ] Next: real device/reference validation of geometry, timing and rate;
  validated specialized trackers, quality thresholds, release/history
  eligibility, performance and SDK/device/reference QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative UI, test fixture/assertion callbacks and
existing controller orchestration are function-length exceptions.
Draft only: diagnostic is not physical speed, release speed, identity,
confidence or validated camera stability; no persistence, publishing or merges.


## Increment 94 — draft debug validation evidence export

Review: [PR #97](https://github.com/golamrabbi3/pacelens/pull/97) — `production/94-debug-validation-export`, stacked on
[PR #96](https://github.com/golamrabbi3/pacelens/pull/96).

- [x] Compact versioned JSON with exact accepted preview identities, native PTS
  strings, calibration, geometry, profile and scene/trajectory diagnostics.
- [x] Reuse local document picker and clipboard actions; debug only, matched
  current recheck required at serialization. Stale or replaced review blocked.
- [x] Exclude URI, path, file stamp details and video bytes; explicit privacy
  text, null withheld rates, no history or physical validation claim.
- [x] Regression fixtures for schema, withheld values, privacy and stale
  action; widget checks for availability and hiding stale controls.
- [ ] Next: device/reference datasets and validation, specialized tracking,
  calibrated speed release eligibility, history, performance and release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Declarative widget/JSON maps and test fixture/assertion
callbacks are function-length exceptions. Runtime/screenshots pending.
Draft only: local export of debug evidence, not certified measurement,
physical validation, persistence, dependencies, credentials, publishing or merges.


## Increment 95 — draft isolate-backed preview tracking computation

Review: [PR #98](https://github.com/golamrabbi3/pacelens/pull/98) — `production/95-preview-tracking-worker`, stacked on
[PR #97](https://github.com/golamrabbi3/pacelens/pull/97).

- [x] Move motion-region scans, reciprocal matches and prior reviewed link
  checks to Flutter compute; send bounded grayscale data and metadata only.
- [x] Keep native decoding, one-request gate, source stamps and review
  state on the UI isolate; cancellation waits for the bounded job, discards
  its result, and does not permit overlapping requests.
- [x] Regression fixtures for cancellation during worker and source mutation
  during scan, along with existing exact-match/motion fixtures.
- [ ] Next: device benchmarks, scene recheck computation, specialized
  trackers, physical calibration/timing/reference validation, release QA.

Verification: staged diff and original/new blob hashes checked. Flutter/Dart,
Android SDK and Xcode unavailable; analyze/test/debug APK/format attempted
but not executed. Existing async orchestration and test fixture/assertion
callbacks are function-length exceptions.
Draft only: no measured latency/memory claim, specialized tracking, physical
validation, dependencies, credentials, publishing or merges.

## Increment 96 — offline projected-rate math verification

Review: [PR #99](https://github.com/golamrabbi3/pacelens/pull/99) — `production/96-offline-validation-verifier`, stacked on
[PR #98](https://github.com/golamrabbi3/pacelens/pull/98).

- [x] Local bounded JSON reader and independent rational projection/regression, including native PTS/key consistency and discrete rotated/cropped sample mapping.
- [x] Withheld reports remain withheld; inconsistent numeric diagnostics fail. This is not an eligibility verifier or evidence authentication tool.
- [x] Synthetic tests cover rotated/cropped geometry and pixel aspect, large timestamps, inconsistent rates, PTS, aspect, withheld state and bounds.
- [ ] Run against actual device-exported evidence; independently authenticate preview/sample timing, scene, identity and reference speeds. No physical validation or release speed claim.
- [ ] Native SDK compilation, real high-FPS sensor timing, specialized trackers, release/history integration, performance and device/reference acceptance remain outstanding.

Verification: 9 local Python unittest cases and diff check passed; Flutter/Dart/native SDK execution unavailable. The synthetic fixture is not a measured observation. No changes to main, credentials, publishing or merges. Function-length exception: synthetic fixture construction is declarative test data.

## Increment 97 — independent local decoded PTS comparison

Review: [PR #100](https://github.com/golamrabbi3/pacelens/pull/100) — `production/97-reference-pts-comparison`, stacked on
[PR #99](https://github.com/golamrabbi3/pacelens/pull/99).

- [x] Compare exported calibration and accepted exact rational PTS against a user-supplied local FFprobe decoded-frame reference; separately count unreviewed reference PTS, candidate-count disagreement and rounded key collisions.
- [x] Bounded report/reference inputs, single-stream ordered PTS, explicit malformed/partial/disagreement outcomes; no fallback to DTS, inferred FPS, best-effort time or rounded equality.
- [x] Regression cases and local instructions. No dependency in the Flutter app, no uploaded media, no source authentication or physical-validation claim.
- [ ] Collect real device report/identical source pairs; verify actual native PTS and imagery, sensor cadence, geometry, identity and physical ground truth. Specialized tracking, release/history integration, benchmarks and SDK/device QA remain open.

Verification: 19 local Python unittest cases passed (10 new, 9 prior); staged diff check passed. FFmpeg/FFprobe 7.1.6 generated the existing synthetic CFR/VFR/rotated fixtures. The documented probe command on the VFR clip and a synthetic report built from the fixture manifest agreed on all 25 decoded PTS (exit 0); a sub-microsecond rational mutation with unchanged rounded key produced disagreement (exit 2). Both are host-only synthetic checks, not app/device reports. Flutter analyze/test/debug APK and Dart format attempted but executables absent; Android/Xcode unavailable. No physical validation. Function-length exceptions: declarative report dict and test fixture construction.

## Increment 98 — background scene evidence comparison

Review: [PR #101](https://github.com/golamrabbi3/pacelens/pull/101) — `production/98-scene-evidence-worker`, stacked on
[PR #100](https://github.com/golamrabbi3/pacelens/pull/100).

- [x] Reuse bounded scene reference patches and translation algorithm on native Flutter compute, sequentially replacing the per-recheck accumulator; no image handle, full source raster or growing frame history crosses the boundary.
- [x] Dispose transient decoded imagery before computation, preserve exact identity checking and the single busy gate; bracket processing with local source stamp checks. Source change invalidates the session, cancellation waits for the worker, and computation failure withholds scene evidence even if identities match.
- [x] Regression fixtures cover worker cancellation/busy gate, source mutation and computation error; existing scene and widget fixtures exercise diagnostic parity.
- [ ] SDK/device execution and isolate sendability, performance/latency/memory profiling, physical geometry/timing, identity and reference speed validation; specialized trackers and release eligibility/history remain open.

Verification: staged diff check and original/new blob hashes checked. Flutter analyze/test/debug APK and Dart format attempted but executables absent; native SDKs unavailable; tests written, not executed. Existing async orchestration and test fixture/assertion callbacks are documented function-length exceptions. No new physical claim, dependencies, cloud processing, publishing or merges.

## Increment 99 — explicitly seeded review for specialized imported profiles

Review: [PR #102](https://github.com/golamrabbi3/pacelens/pull/102) — `production/99-specialized-seeded-review`, stacked on
[PR #101](https://github.com/golamrabbi3/pacelens/pull/101).

- [x] Separate unseeded generic motion capability from manually seeded shared appearance review. Cricket, football, tennis, running, cycling and vehicle can request the latter on exact indexed previews with source stamp; Automatic unchanged, Manual no tracker.
- [x] Profile-specific target-selection instructions and explicit no-classifier notice. Reuse reciprocal match, earlier-link/continuity veto, exact frame/source/review guards, uncertain proposals and human-gated sequence; no duplicate tracker or silent unseeded fallback.
- [x] Regression fixtures for all profile capability gates, rejection of unstamped specialized seed requests and the shared exact PNG seed proposal path for each specialized profile; import and live availability copy updated.
- [ ] Actual specialized recognition/localization and validated object-specific thresholds, identity evidence, SDK/device/reference tests, performance, sensor cadence and calibrated speed release/history remain open.

Verification: staged diff check and original/new blob hashes checked. Flutter analyze/test/debug APK and Dart format attempted but executables absent; Android/Xcode unavailable; tests written, not executed. Declarative profile switch and test fixture/assertion callbacks are function-length exceptions. No physical accuracy claim, live specialized tracker, publishing or merge.

## Increment 100 — reciprocal appearance evidence diagnostics

Review: [PR #103](https://github.com/golamrabbi3/pacelens/pull/103) — `production/100-reciprocal-match-diagnostics`, stacked on
[PR #102](https://github.com/golamrabbi3/pacelens/pull/102).

- [x] Preserve the actual forward/reverse correlations, distinct-peak margins and reverse return displacement from the existing successful reciprocal match; failed matches retain no reciprocal evidence. No change to matching thresholds.
- [x] Pass the immutable evidence through the session proposal and display it in a reusable editor component as original-suggestion diagnostics only. Existing uncertain human review, correction and source/current-frame gates remain; no identity probability or history score.
- [x] Regression fixtures for forward-only/failed reverse withholding, exact synthetic reciprocal proposal values, and editor display/removal.
- [ ] Independently labelled object-specific datasets, calibrated identity confidence/physical speed and sensor cadence, native SDK/device tests, performance and release/history eligibility remain open.

Verification: staged diff check and original/new blob hashes checked. Flutter analyze/test/debug APK and Dart format attempted but executables absent; native SDKs unavailable; tests written, not executed. Declarative widget and test fixture/assertion callbacks are function-length exceptions. No physical validation, new dependencies, publishing or merge.

## Increment 101 — exact rational assistance gap preflight

Review: [PR #104](https://github.com/golamrabbi3/pacelens/pull/104) — `production/101-exact-assistance-gap`, stacked on
[PR #103](https://github.com/golamrabbi3/pacelens/pull/103).

- [x] Central exact positive elapsed-time bound using BigInt cross multiplication; preserve the inclusive 100 ms policy and avoid rounded-key or floating-point comparison at the boundary.
- [x] Preflight seeded next-frame and unseeded motion scans before native neighbor fetches. Reuse the indexed bound in motion and continuity checks; template matching checks native rational values whenever supplied. Legacy standalone rounded-only matcher retained; session assistance never uses that fallback.
- [x] Regression fixtures for mixed scales, +/- sub-microsecond boundary, large Int64, absent PTS, no neighbor fetch for invalid windows and exact inclusive success; direct motion and continuity veto fixtures.
- [ ] Native decoder/sensor timing validation, labelled object-specific identification/localization, physical reference and calibration thresholds, SDK/device QA, performance, speed release/history eligibility remain open.

Verification: staged diff check and original/new blob hashes checked; five independent Python Fraction checks verified the synthetic boundary arithmetic only. Flutter analyze/test/debug APK and Dart format attempted but executables absent; Android/Xcode unavailable. Dart tests written, not executed. Test fixture/assertion callbacks and test group declarations are function-length exceptions. No physical validation, publishing or merges.

## Increment 102 — known unresolved predecessor continuity veto

Review: [PR #105](https://github.com/golamrabbi3/pacelens/pull/105) — `production/102-unresolved-prior-veto`, stacked on
[PR #104](https://github.com/golamrabbi3/pacelens/pull/104).

- [x] Distinguish an explicit immediately preceding indexed gap from genuinely absent review. Veto appearance-only fallback in the continuity service.
- [x] Skip seed/target patch matching and open the next exact preview for manual review with a typed interruption. Existing cancellation/source/one-request gates remain; a resolved gap or fresh reviewed adjacent pair can restore assistance without removing older gaps. Target gaps invalidate proposals even without a track snapshot.
- [x] Six synthetic regression fixtures cover domain veto, resolution, older gaps, exact manual recovery, cancellation and stale target proposal; no inferred point or identity recovery.
- [ ] Native SDK/device and reference validation, labelled specialized localization/identity, real sensor cadence, calibrated speed release/history eligibility, performance and release QA remain open.

Verification: staged diff check and original/new blob hashes checked. Flutter analyze/test/debug APK and Dart format attempted but executables absent; Android/Xcode unavailable. Dart tests written, not executed. Test fixture/assertion callbacks are function-length exceptions. No physical validation, dependencies, publishing or merges.

## Increment 103 — Android capture-result evidence diagnostics

Review: [PR #106](https://github.com/golamrabbi3/pacelens/pull/106) — `production/103-android-cadence-diagnostics`, stacked on
[PR #105](https://github.com/golamrabbi3/pacelens/pull/105).

- [x] Reject impossible fault-free elapsed spans even when the average lies between reported extrema. Require both extrema to occur using exact BigInt sum bounds without native integer overflow; preserve existing fault gates.
- [x] Expand the Android debug clip card to show reported counts, faults, exact nanosecond intervals and continuous span, observed results/s only when present. Explicitly distinguish callbacks and metadata from missing-frame counts, sensor or encoded rate. iOS presentation and native contracts unchanged.
- [x] Five synthetic regressions for impossible spans, multi-interval/Int64 boundaries, clean and faulted diagnostic presentation; share capture fixture.
- [ ] Native SDK/device execution and same-source decoded PTS/sensor/reference comparison, labelled specialized tracking, physical speed release eligibility/history, performance and release QA remain open.

Verification: staged diff check and original/new blob hashes checked. Independent Python enumeration compared the integer-extrema bound against all small positive sequences of length 1–5 (1,125 feasibility checks passed; validates arithmetic, not Dart runtime). Flutter analyze/test/debug APK and Dart format attempted but executables absent; Android/Xcode unavailable. Dart tests written, not executed. Declarative widget bodies and test fixture/assertion callbacks are function-length exceptions. No physical validation, dependencies, publishing or merges.

## Increment 104 — portable native debug capture evidence

Review: [PR #107](https://github.com/golamrabbi3/pacelens/pull/107) — `production/104-native-capture-report`, stacked on
[PR #106](https://github.com/golamrabbi3/pacelens/pull/106).

- [x] Independent versioned debug report with reported container/profile and separate Android capture-result or iOS delivered/writer/encoded data. Exact Int64 counts/times use decimal strings, rational times retain numerator/timescale; absent evidence remains null. Refuse contradictory platform envelopes and invalid container metadata.
- [x] Reuse explicit clipboard/document actions only for collected current debug clip. Omit URI, camera ID, native format token and video bytes; no background upload, clip retention, history record, release speed or authenticated binding.
- [x] Seven synthetic regressions for privacy, schema, dropped/absent evidence, exact large timestamps, incompatible platforms, explicit copy/file equality and active-phase gate.
- [ ] Device SDK execution, exported real-device/reference comparison, sensor/encoded/decoded cadence, labelled tracking and physical speed eligibility/history, performance and release QA remain open.

Verification: staged diff check and original/new blob hashes checked; new report field allowlist and source gate reviewed statically. Flutter analyze/test/debug APK and Dart format attempted but executables absent; Android/Xcode unavailable. Dart tests written, not executed. Declarative report maps/widgets and test fixture/assertion callbacks are function-length exceptions. No physical validation, publishing or merges.

## Increment 105 — independent local capture summary comparison

Review: [PR #108](https://github.com/golamrabbi3/pacelens/pull/108) — `production/105-reference-capture-comparison`, stacked on
[PR #107](https://github.com/golamrabbi3/pacelens/pull/107).

- [x] Compare the exported iOS encoded sample count, dimensions, first/last PTS and duration against supplied decoded reference using exact rational time bases. Distinguish disagreement, incomplete evidence and summary agreement. Reuse bounded reference parser; never substitute nominal FPS, DTS or best-effort timestamps.
- [x] Android capture-result counts provide descriptive differences only, even if equal. No frame correspondence, sensor-clock alignment, cadence or missing-frame claim. Missing capture evidence is explicit.
- [x] Synthetic regressions for exact agreement, sub-microsecond disagreement, partial and absent evidence, malformed/mixed platform data and diagnostic-only Android output.
- [ ] Same-source real-device export and independent reference collection, per-frame sensor/encoded/decoded reconciliation, labelled specialized localization/identity, calibrated physical speed release/history eligibility, performance and release QA remain open.

Run on a local, independently retained copy of the **same** clip (do not upload it):

```sh
ffprobe -v error -select_streams v:0 -show_frames -show_streams \
  -show_entries stream=index,time_base,width,height,duration_ts:frame=stream_index,pts \
  -of json clip.mp4 > decoded-pts.json
python3 tools/compare_native_capture.py native-capture.json decoded-pts.json
```

Exit 0 only for all five iOS encoded summary fields agreeing; 2 for disagreement, partial, missing or Android diagnostic-only evidence; 1 for malformed input. Compare coded dimensions, not display-rotated dimensions. This deliberately does not validate unused report fields (including delivered/writer details and Android interval statistics), authenticate clips or establish physical accuracy. Stream duration may differ under edits; differences are not automatically decoder errors.

Verification: staged diff check and original/new blob hashes checked; all 29 host Python tests passed (10 new). Generated a three-frame synthetic 120 FPS H.264 clip and independently probed it with ffprobe; synthetic report CLI returned exit 0 for matching summary, 2 for count mismatch, 1 for malformed envelope. This is host-tool evidence only, not device capture. Flutter analyze/test/debug APK and Dart format attempted; executables absent, Android/Xcode unavailable. Test fixtures and assertion callbacks are function-length exceptions. No physical validation, publishing or merges.

## Increment 106 — independently checked Android cadence diagnostics

Review: [PR #109](https://github.com/golamrabbi3/pacelens/pull/109) — `production/106-reference-cadence-validation`, stacked on
[PR #108](https://github.com/golamrabbi3/pacelens/pull/108).

- [x] Independently validate every Android result count, adjacent-pair count, fault flag, nullable positive interval and continuous-span constraint against the current Dart metadata contract. Exact integer extrema feasibility prevents a plausible average from masking an impossible summary.
- [x] Display reported result counts and observed extrema/span separately from decoded PTS interval extrema/span using exact rational seconds; single decoded frames have null interval/span. Keep existing count-difference fields and diagnostic-only status/exit code. No alignment, inferred missing frames or rate equivalence.
- [x] Preserve Python 3.9 compatibility for the shared host tooling and publish the local capture comparison workflow in README.
- [x] Synthetic regressions for continuous/faulted sequences, variable/single-frame decoded evidence, malformed counts, missing fields, impossible spans and Int64 boundaries.
- [ ] Actual native-device/reference export and sensor/encoded/decoded correspondence, independent iOS delivered/writer validation, labelled localized object tracking, calibrated speed release/history eligibility, performance and release QA remain open.

Verification: staged diff check and original/new blob hashes checked. All 37 host Python tests passed (eight new); Python 3.9 grammar check passed under Python 3.12, not execution on 3.9. Generated existing CFR/VFR/rotated fixtures and independently probed the 25-frame VFR clip: decoded interval minimum, maximum and elapsed rational values matched the fixture manifest; synthetic Android report CLI returned 2, impossible result span returned 1. Synthetic report not from the clip or a device; host-tool checks only. Flutter analyze/test/debug APK and Dart format attempted, executables absent; Android/Xcode unavailable. Test fixture/assertion methods are function-length exceptions. No physical validation, publishing or merges.

## Increment 107 — independent iOS delivery and writer reconciliation

Review: [PR #110](https://github.com/golamrabbi3/pacelens/pull/110) — `production/107-reference-ios-delivery`, stacked on
[PR #109](https://github.com/golamrabbi3/pacelens/pull/109).

- [x] Require all exported iOS delivered/writer/encoded fields used by the Dart reconciliation contract: exact count agreement, rational endpoint/span agreement, bounded file metadata, adjacency/drop coverage and exact feasibility of interval extrema. Reject missing/contradictory fields; retain null continuous span for dropped delivery.
- [x] Report delivered and decoded rational cadence separately. Compare interval extrema and elapsed only for continuous delivery and matching decoded count/endpoints. An interior cadence disagreement vetoes encoded-summary exit 0; dropped or incomparable evidence stays null. No comparison of every interior PTS, frame identity, clock alignment or physical timing claim.
- [x] Regression coverage for rational timebase equivalence, mismatched interior cadence despite matching encoded endpoints, dropped/all-gap reports, incompatible writer/encoded metadata, impossible spans and missing fields; update local workflow.
- [ ] Real-device/reference capture, exact per-frame sensor/encoded/decoded correspondence, labelled object-specific localization/identity, calibrated physical speed/release history eligibility, performance and release QA remain open.

Verification: staged diff check and original/new blob hashes checked. All 44 host Python tests passed (seven new), Python 3.9 grammar check passed on Python 3.12; comparator function bodies <=13 nonblank implementation lines. Generated existing video fixtures and probed the 25-frame VFR clip: constructed synthetic iOS summary (not device evidence) returned exit 0 for matching metadata, 2 for changed feasible delivery extrema despite encoded summary agreement, 1 for contradictory writer count. Flutter analyze/test/debug APK and Dart format attempted; executables absent; Android/Xcode unavailable. Test fixture/assertion bodies are function-length exceptions. No physical validation, publishing or merges.

## Increment 108 — Android collected clip export transport

Review: [PR #111](https://github.com/golamrabbi3/pacelens/pull/111) — `production/108-android-clip-export-transport`, stacked on
[PR #110](https://github.com/golamrabbi3/pacelens/pull/110).

- [x] Add Android debug-only `saveNativeDebugClip` to the existing single-flight report/document picker channel. Only the currently collected, non-quarantined clip owned by that foreground engine and exact URI is eligible; never accept arbitrary paths or send video bytes through Flutter.
- [x] Admit a process-wide native reader before the picker opens. Hold until cancellation/failure or worker completion; engine detach immediately releases a picker-only read and interrupts a writing reply without releasing its active read. Original clip ownership/cleanup remains unchanged. JSON keeps the same picker intent, limits and result contract. Allocate non-reused process-local picker codes in a app-allocated bounded range; reject stale activity results and fail closed if exhausted (restart required).
- [x] Stream the admitted immutable scratch snapshot in 64 KiB chunks, bounded by the existing 128 MiB capture budget; reject size/mtime changes, truncation or growth. No transcoding, background upload or persistent app history. Destination can be incomplete on failure; a provider may sync or stall, and cleanup cannot be confirmed until an admitted write finishes.
- [x] Five JVM regression fixtures for byte identity, buffer boundaries, bounded input, truncation/growth and stale snapshots.
- [ ] Flutter controller/UI wiring (explicit debug save and busy state), equivalent iOS export transport, native picker/provider/device and teardown tests, actual same-clip reference capture, labelled tracking, calibrated speed/release history and QA remain open. The new method is not surfaced in the app yet.

Verification: staged diff check and original/new blob hashes checked; all 44 existing host Python tests passed (unrelated to the native transport). Flutter analyze/test/debug APK and Dart format attempted; executables absent, Kotlin/Gradle/Android/Xcode unavailable. Five JVM tests written, not executed; picker/worker/owner/cleanup lifecycle reviewed statically only. MainActivity's existing framework registration override is a function-length exception (minimal wiring change); test fixture/assertion callbacks are exceptions. No physical validation, publishing or merges.

## Increment 109 — explicit Flutter debug MP4 save action (Android)

Review: [PR #112](https://github.com/golamrabbi3/pacelens/pull/112) — `production/109-android-clip-export-ui`, stacked on
[PR #111](https://github.com/golamrabbi3/pacelens/pull/111).

- [x] Wire Android debug-only `saveNativeDebugClip` through the shared document exporter, validating local URI syntax and preserving saved/cancelled/error acknowledgement. Native owner validation remains the authority; no video bytes cross Flutter.
- [x] Add controller export phase with exact current URI, single-flight admission, generation-fenced completion, no preview/discard/start while exporting, no interruption on document picker backgrounding, and existing native cleanup on route disposal.
- [x] Explicit MP4 copy action with privacy/destination warning, busy state, confirmed success/cancel feedback and retryable partial-destination error. Current temporary clip remains unchanged and subject to normal cleanup. No iOS or release MP4 action.
- [x] Eight Dart regression fixtures for platform/channel/gate, pending/duplicate operations, cancellation/failure, stale disposal, and button interaction. README gives same-clip export workflow.
- [ ] Equivalent iOS export transport and UI, Flutter/native builds and device picker/teardown tests, actual native/reference capture comparison, labelled specialized tracking, calibrated speed/release history and QA remain open.

Verification: staged diff check and original/new blob hashes checked; all 44 existing host Python tests passed (unrelated to Dart UI/controller). Flutter analyze/test/debug APK and Dart format attempted; executables absent, Android/Kotlin/Gradle/Xcode unavailable. Eight Dart regressions written, not executed; actual screenshots, picker/provider/device and teardown verification pending. Declarative widget builds, phase switch and test fixtures/assertion callbacks are function-length exceptions. No native release support, physical validation, publishing or merges.

## Increment 110 — iOS owner-scoped MP4 export staging

Review: [PR #113](https://github.com/golamrabbi3/pacelens/pull/113) — `production/110-ios-clip-export-staging`, stacked on
[PR #112](https://github.com/golamrabbi3/pacelens/pull/112).

- [x] Debug-only native staging primitive; stage only the exact currently collected clip via the owner queue and client ID, with the original verified byte count. No Flutter transport, imported-file access, or picker yet.
- [x] Independent app-private temporary lease using the existing single-slot scratch budget, 64 KiB stream buffer, explicit short-write handling, exact byte-count and EOF checks, and final regular-file size validation. Never move or delete the source on export. Failed staging cleans the exact lease, retaining a failed cleanup for retry; recognized orphan recovery reuses the scratch policy.
- [x] XCTest regressions for independent byte-identical copy across buffer boundaries, busy staging, invalid size/symlink, oversize and owner/client isolation, plus survival after source release.
- [ ] Wire the iOS document picker and engine-local admission/teardown to this primitive; release staging on every terminal outcome, then enable Flutter iOS debug MP4 UI. Native picker/provider/device and teardown verification, same-clip reference evidence, labelled tracking, calibrated speed/release history and release QA remain open.

Verification: staged diff check and original/new blob hashes checked; all 44 existing host Python tests passed (unrelated to Swift). Flutter analyze/test/debug APK and Dart format attempted; executables absent; Android/Kotlin/Gradle/Xcode/Swift unavailable. Four new XCTest methods (including copy/ownership assertions) written, not executed; native stream and owner lifecycle reviewed statically only. Test fixtures/assertion callbacks are function-length exceptions. No physical validation, publishing or merges.

## Increment 111 — iOS debug MP4 document transport

Review: [PR #114](https://github.com/golamrabbi3/pacelens/pull/114) — `production/111-ios-clip-export-picker`, stacked on
[PR #113](https://github.com/golamrabbi3/pacelens/pull/113).

- [x] Register `saveNativeDebugClip` only with an engine-local debug capture source, on the existing single-flight report/document channel. Select the exact currently collected URI and stage via the owner queue behind the native reader fence. No full video bytes or arbitrary path cross into the picker; release builds have no clip source.
- [x] Recheck the original foreground scene after staging; present the separate private lease using the system copy-export picker (iOS 13 legacy export). JSON export shares the busy gate. Return saved/cancelled/error only after staging cleanup; source capture remains independently owned.
- [x] Scene disconnect or engine detach interrupts the matching request. Drop stale engine replies immediately; hold admission while staging, picker dismissal or lease cleanup is outstanding. Late staging still cleans the copy; failed stage release is retried on the next stage without deleting unexpected entries.
- [x] Six XCTest regressions for request cleanup and duplicate finish, detached/interrupted outcomes, cleanup failure and retry, and exact URI/source-discard reader fencing.
- [ ] Enable the Flutter iOS debug MP4 action and test on the supported SDK and physical device. Actual UIKit/provider dismissal and file integrity, native reference timing, labelled specialized tracking, calibrated speed/release history and release QA remain open. This transport is not surfaced in the iOS app yet.

Verification: staged diff check and original/new blob hashes checked; all 44 existing host Python tests passed (unrelated to native picker code). Flutter analyze/test/debug APK and Dart format attempted; executables absent; Android/Kotlin/Gradle/Xcode/Swift unavailable. Six XCTest methods written, not executed. Native request, source fence and picker callbacks reviewed statically; actual presentation, dismissal, provider behavior and copy integrity require iOS device/SDK validation. AppDelegate's existing framework registration override and test fixture/assertion callbacks are function-length exceptions. No physical validation, publishing or merges.

## Increment 112 — explicit iOS debug MP4 copy action

Review: [PR #115](https://github.com/golamrabbi3/pacelens/pull/115) — `production/112-ios-clip-export-ui`, stacked on
[PR #114](https://github.com/golamrabbi3/pacelens/pull/114).

- [x] Enable the existing debug mobile MP4 exporter and controller action for iOS collected clips; reuse the same URI-only channel, explicit button, busy phase, source ownership and stale reply fence. Unknown recorded platforms remain blocked; web/desktop/release support is unchanged.
- [x] Distinguish iOS temporary-stage cleanup failure from a confirmed failed destination copy; advise checking the destination before retrying. Retain the original clip and allow retry.
- [x] Four Dart regressions for iOS URI/acknowledgement, cleanup failure and retry, unsupported recorded platform, and actual recording-screen action with mock platform channels. Updated user-facing workflow and feature documentation.
- [ ] Run Flutter/native builds and device picker/teardown tests, collect actual same-clip reference evidence, validate native timing/physical accuracy, labelled specialized tracking, calibrated speed/release history and production QA. No physical validation or release eligibility is claimed.

Verification: staged diff check and original/new blob hashes checked; all 44 existing host Python tests passed (unrelated to Flutter). Flutter analyze/test/debug APK and Dart format attempted; executable SDKs absent; Android/Kotlin/Gradle/Xcode/Swift unavailable. Four Dart regression tests written, not executed; widget screenshots, iOS native/provider behavior and teardown remain unverified. Test fixture/assertion callbacks are function-length exceptions. No physical validation, publishing or merges.

## Increment 113 — bounded direct native-capture reference probe

Review: [PR #116](https://github.com/golamrabbi3/pacelens/pull/116) — `production/113-local-native-capture-probe`, stacked on
[PR #115](https://github.com/golamrabbi3/pacelens/pull/115).

- [x] Add a local report + MP4 CLI that snapshots the selected regular file under the existing 128 MiB capture budget, with a 64 KiB copy buffer, size/stamp checks, exact EOF and SHA-256. Decode the private snapshot, not a second user-selected path; remove it on all normal/error exit paths. No network, source mutation, media persistence or report-authentication claim.
- [x] Reuse the existing exact rational PTS summary comparator and 4 MiB/12,000-frame reference bounds. FFprobe is invoked without shell, forced MOV/MP4 demuxer, file-only protocol, external data references disabled, one decoder thread, requested pixel and single-allocation limits, bounded output and 30-second timeout. Reject decoder error output and nonzero exit. The limits do not guarantee aggregate decoder memory.
- [x] Include local snapshot byte count and fingerprint. Explicit iOS reported size mismatch vetoes agreement (exit 2), missing/Android size remains null. Retain older supplied-JSON comparator without changes.
- [x] Eleven host regressions for snapshot identity, limits/source mutation, short writes, process failure/output/timeout, size mismatch and absence; actual generated CFR/VFR MP4s with synthetic reports exercise CLI statuses 0/1/2. README explains both workflows.
- [ ] Actual handset capture metadata + same-clip MP4, per-frame sensor/encoded/decoded alignment, physical reference speed, labelled object-specific tracking, release history eligibility, mobile SDK builds and device QA remain open.

Verification: staged diff check and original/new blob hashes checked; all 55 host Python tests passed (11 new, including actual local FFmpeg/FFprobe 7.1.6 CFR and VFR integration tests; synthetic reports only, not device evidence). CLI returned 0 for matching synthetic iOS summary and byte count, 2 for size mismatch and Android descriptive output, 1 for malformed media. Timeout and output-limit fixtures passed. Python 3.9 grammar check under Python 3.12.16 passed; production function body counts <=13 nonblank lines, test fixture/assertion bodies are exceptions. Flutter analyze/test/debug APK and Dart format attempted; executables absent; Android/Kotlin/Gradle/Xcode/Swift unavailable. No physical validation, publishing or merges.

## Increment 114 — independent reviewed-target localization diagnostics

Review: [PR #117](https://github.com/golamrabbi3/pacelens/pull/117) — branch `production/114-preview-target-labels`, stacked on
[PR #116](https://github.com/golamrabbi3/pacelens/pull/116).

- [x] Add a bounded offline label schema and comparator against an exported debug preview validation report and independent decoded-PTS reference. Match exact rational PTS inside the review window; require compatible decoded raster, profile, calibration PTS, strict label order and unique rounded reference keys. User-provided labels describe the same named target/landmark and distinguish visible, not visible and ambiguous frames.
- [x] Map accepted positions back through verified report crop/decimation/rotation geometry to unrotated raw decoded-pixel indices; remove pixel-aspect scaling for this coordinate-space-only comparison. Report signed sample errors, mean/RMSE/maximum radial pixel error for matched visible labels; null when none. Count missing accepted points, unlabelled frames and accepted points on absent/ambiguous labels separately. No fabricated ground truth, confidence threshold or identity/physical/release claim.
- [x] Ten host regressions for rotation/non-square pixels, crop/decimation, partial/ambiguous coverage, exact-versus-rounded PTS, malformed labels, dimension/profile mismatch and CLI outcomes. README documents independent annotation format and limits; fixture values are synthetic.
- [ ] Collect independent labelled real-device datasets, record raw suggestion decisions/provenance for automatic tracker metrics, validate identity continuity/confidence and object-specific localization, native timing/physical reference speed, mobile builds, history eligibility and release QA remain open.

Verification: all 65 host Python tests passed (10 new synthetic label tests; existing real FFmpeg integration tests also passed). Python 3.9 grammar checked under Python 3.12; staged diff check and production function body counts <=13 nonblank lines passed; test fixture/assertion bodies are exceptions. Flutter analyze/test/debug APK and Dart format attempted; executables absent; Android/Kotlin/Gradle/Xcode/Swift unavailable. No real target labels, physical validation, publishing or merges.

## Increment 115 — direct bounded preview MP4 reference diagnostics

Review: [PR #118](https://github.com/golamrabbi3/pacelens/pull/118) — branch `production/115-local-preview-reference`, stacked on
[PR #117](https://github.com/golamrabbi3/pacelens/pull/117).

- [x] Reuse the bounded local capture MP4 snapshot/probe path for a direct preview report verifier. Exact reference PTS/window comparisons and optional independent target labels use one private decoded snapshot; record byte count and SHA-256, not a path. No report authentication or media persistence.
- [x] Require independently decoded per-frame raster width/height for all frames in the review window and the calibration frame, not just stream dimensions. Record count and mismatch separately; missing report geometry withholds agreement, missing reference dimensions are malformed, and geometry/PTS contradictions withhold label diagnostics. No inferred crop, pixel content or physical rate.
- [x] Nine host regressions including actual generated CFR/VFR MP4s, interior dimension disagreement despite matching stream dimensions, out-of-window calibration, missing frame geometry, exact PTS mismatch, partial review and CLI 0/1/2 outcomes. Synthetic labels and reports are fixtures only. README describes limits, distinctions and the direct command.
- [ ] Real device reports and independently labelled same-clip datasets, native per-frame sensor/encoded/decoded association and physical reference speed, raw automatic proposal provenance/identity, confidence and specialized detection validation, mobile SDK builds, production history eligibility and release QA remain open.

Verification: all 74 host Python tests passed (9 new, including generated local CFR/VFR MP4s via FFmpeg/FFprobe 7.1.6; all prior capture/label tests passed). Original fetched file hashes checked, staged diff check and Python 3.9 grammar under Python 3.12.16 passed; new/modified production function bodies <=13 nonblank implementation lines. Test fixture/assertion bodies are documented exceptions. Flutter analyze/test/debug APK and Dart format attempted; executables unavailable, as are Android/Kotlin/Gradle/Xcode/Swift toolchains. No actual device/reference labels, physical validation, publishing or merges.

## Increment 116 — bounded saved appearance-review provenance

Review: [PR #119](https://github.com/golamrabbi3/pacelens/pull/119) — branch `production/116-saved-appearance-provenance`, stacked on
[PR #118](https://github.com/golamrabbi3/pacelens/pull/118).

- [x] Retain immutable seed frame identity/position, raw suggested preview position and actual reciprocal patch scores when a current exact-target proposal is explicitly saved. Preserve the user's final position/status and use the enriched object for the assisted-run continuation identity check. Require exact current track/target, source, accepted seed, compatible raster, native times, bounded position and finite evidence; never fabricate evidence where absent.
- [x] Attach a compact provenance snapshot to the existing bounded session point, not a separate unbounded log or image. Reuse the shared reciprocal evidence type from the domain entity; ordinary manual overwrite/deletion clears the previous snapshot. No timing/continuity gates, motion selection, speed calculation, storage or release policy changes.
- [x] Add additive schema-v1 debug JSON appearanceReviews for current saved window points (including nonaccepted decisions) with target/seed identity and recheck inclusion flags. Flags refer only to image identity inclusion in the completed plan; they do not validate the original seed location, patch scores or the proposed coordinates. README documents scope and omissions.
- [x] Write seven focused Flutter regressions for corrected proposal coordinates, immutable snapshot, assisted continuation, stale/foreign review, absent/invalid scores, manual replacement and recheck/export bounds. Synthetic test fixtures only.
- [ ] Execute Flutter/native tests and device QA; independently compare raw appearance proposal coordinates with labelled clips; collect complete attempted/failed/cancelled proposal evidence, identity/continuity and confidence validation, specialized detection, sensor/decoded association, calibrated physical reference speed and history/release eligibility remain open.

Verification: original fetched file hashes checked and staged diff check passed; manually reviewed new/modified production function bodies against the 13-line policy (Flutter declarative data/constructors excluded; test fixture/assertion callbacks are exceptions). Existing 74 host Python tests passed including prior real FFmpeg fixtures; these do not execute the new Dart code. Flutter analyze/test/debug APK and Dart format attempted but SDK executables absent; native toolchains unavailable. Seven new Flutter regressions written, not executed. No real device data, physical validation, release publishing or merges.

## Increment 117 — independent saved appearance proposal localization

Review: [PR #120](https://github.com/golamrabbi3/pacelens/pull/120) — branch `production/117-appearance-label-diagnostics`, stacked on
[PR #119](https://github.com/golamrabbi3/pacelens/pull/119).

- [x] Parse the additive saved reciprocal appearance review records from the actual debug JSON schema; refuse malformed/duplicate/out-of-window target identities, absent or invalid seed PTS/gap, impossible scores, inconsistent accepted coordinates/digests, recheck flags/counts and decision counts. Keep older reports readable and distinguish absent/empty evidence.
- [x] Reuse exact PTS and raw decoded raster mapping from the independent label comparator. Separately aggregate proposals for targets included/not included in the app's image recheck; compare the original proposal and human-saved point on the same visible accepted subset. Nonaccepted, missing/ambiguous/nonvisible label counts remain explicit; no invented localization or confidence threshold.
- [x] Reuse the direct MP4 verifier's existing label path and timing/geometry disagreement gate; existing exit semantics unchanged. README documents interpretation and limitations. Ten host regression tests use synthetic saved reviews/labels, including one actual local generated VFR MP4 CLI integration.
- [ ] Device SDK builds, real labelled same-target clips, complete attempted/failed/cancelled proposal provenance, identity continuity and confidence calibration, object-specific detection, native sensor/frame association, calibrated physical reference speed and production release/history eligibility remain open.

Verification: all 84 host Python tests passed (10 new, including a generated VFR MP4 with real FFmpeg/FFprobe decode and synthetic review/label records; prior integrations also passed). Original file blob hashes checked; staged diff check, Python 3.9 grammar under Python 3.12.16, and new/modified production function bodies <=13 nonblank implementation lines passed; test fixture/assertion bodies are exceptions. Flutter analyze/test/debug APK and Dart format attempted; executables absent; Android/Kotlin/Gradle/Xcode/Swift unavailable. No real device evidence, physical validation, publishing or merges.

## Increment 118 — bounded seeded suggestion execution ledger

Review: [PR #121](https://github.com/golamrabbi3/pacelens/pull/121) — branch `production/118-suggestion-attempt-ledger`, stacked on [PR #120](https://github.com/golamrabbi3/pacelens/pull/120).

- [x] Record terminal outcomes for started seeded suggestions (offered, interrupted, unavailable, cancelled, abandoned, source invalidated), distinct from human decisions and non-starting preflight. Snapshot exact seed identity/point and indexed target request, with actual exact retained target identity only when available.
- [x] Keep proposal point and reciprocal diagnostics for offered matches and explicit interruption reason for interrupted executions. No media, URI, track snapshot, fictitious observations or timing. First 256 completed attempts plus explicit omitted count; immutable snapshot reads and no impact on measurement/review state.
- [x] Eight Flutter regressions written (offered then discarded, interruption, seed failure, mismatched target, cancellation during decode, abandoned/non-starting, changed source, immutable bounded ledger). Synthetic fixture only.
- [ ] Add explicit standalone attempt export with evidence limitations, human dispositions, raw continuity-vetoed proposals, independent real labelled clip coverage and identity/confidence evaluation. Native SDK/device tests, object-specific tracking, sensor/frame association, calibrated physical speed and production release/history eligibility remain open.

Verification: original fetched file hashes matched; staged diff check and manual production function-body review passed (<=13 implementation lines; declarative constructors and test fixture/assertion callbacks excluded). All 84 existing host Python tests passed, including generated local FFmpeg/FFprobe video fixtures; none execute new Dart code. Flutter analyze/test/debug APK and Dart format attempted but SDK executables absent; new Flutter regressions unexecuted. No physical/device validation, publishing or merges.

## Increment 119 — standalone debug seeded-attempt export

Review: [PR #122](https://github.com/golamrabbi3/pacelens/pull/122) — branch `production/119-suggestion-attempt-export`, stacked on [PR #121](https://github.com/golamrabbi3/pacelens/pull/121).

- [x] Versioned standalone execution report snapshots an idle nonempty bounded ledger without requiring an eligible measurement/recheck. Distinguishes indexed requested PTS from actual retained frame identity, per-frame raster/geometry/aspect, outcomes, optional proposal and interruption evidence, source-invalidated state, retained/omitted counts and explicit scope limitations. No paths, media, track snapshots, inferred target, review decisions or physical validation.
- [x] Reuse common preview JSON field serialization without changing the previous validation report schema; reuse explicit clipboard/system-document actions. Debug only, hidden while busy, available for historical attempts after source invalidation. Existing 256 KiB file guard is preserved; larger complete snapshots can be copied instead, never silently truncated.
- [x] Five core report regressions, one export-action widget regression and expanded session regressions written for exact rational encoding, per-frame geometry, failure nulls, immutable bounded snapshot, privacy, omission and source-invalidation semantics, busy/empty gating, explicit copy/save.
- [ ] Independent host comparator for this new execution dataset and real same-target label sets; human dispositions and raw continuity-vetoed matches, identity/confidence validation and specialized detection. Native SDK/device verification, sensor/decoded association, calibrated physical speed and production release/history eligibility remain open.

Verification: original fetched blob hashes matched; staged diff check and manual production function-body review passed (<=13 implementation lines; declarative mappings/widgets/constructors and test fixture/assertion callbacks exempt). All 84 existing host Python tests passed, including prior real FFmpeg/FFprobe fixture tests; they do not execute the new Dart code. Flutter analyze/test/debug APK and Dart format attempted but SDK executables absent; six new Flutter regressions and expanded session assertions remain unexecuted. No physical/device validation, publishing or merges.

## Increment 120 — independent seeded-attempt decoded reference diagnostics

Review: [PR #123](https://github.com/golamrabbi3/pacelens/pull/123) — branch `production/120-attempt-reference-diagnostics`, stacked on [PR #122](https://github.com/golamrabbi3/pacelens/pull/122).

- [x] Parse actual standalone attempt schema with bounded retained/omitted prefix, terminal status/nullable evidence, exact seed/request/target PTS, 100 ms bound, geometry/points, raw score ranges and source-invalidated sequence checks; preserve retry and backward-navigation execution order.
- [x] Compare against complete supplied FFprobe decoded reference or existing bounded local MP4 snapshot. Separate seed, requested and actual target timing, immediate next decoded PTS, rounded keys, per-retained-frame raster evidence and unretained targets. No fabricated target or rounded matching. Explicit row/aggregate coverage, failure and partial statuses; no authentication or accuracy assertion.
- [x] Extract raw coded-raster mapping shared with existing label/projected-rate tools. Raw coordinates do not assume square pixels; projected-rate computation still requires mutually agreed reported aspect. Add 13 host regressions including actual generated local VFR MP4 FFprobe decode and CLI exit-code tests.
- [ ] Independent per-attempt label coverage and localization comparisons, raw continuity-vetoed proposals and human dispositions; real same-target clip labels, identity/confidence and specialized detection evaluation; native SDK/device validation, sensor/decoded association, physical reference speed and release/history eligibility remain open.

Verification: all 97 host Python tests passed (13 new including actual generated VFR MP4/FFprobe integration with synthetic report; no real app/device observations). Original fetched blob hashes, staged diff check, Python 3.9 AST grammar and <=13 nonblank implementation-line check passed for modified/new production Python functions; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but executables absent. No Flutter/native compilation, physical/device validation, publishing or merges.

## Increment 121 — independent retained-attempt label diagnostics

Review: [PR #124](https://github.com/golamrabbi3/pacelens/pull/124) — branch `production/121-attempt-label-diagnostics`, stacked on [PR #123](https://github.com/golamrabbi3/pacelens/pull/123).

- [x] Reuse independent target-label schema on either bounded MP4 or supplied decoded reference, validating exact label PTS and per-labelled-frame raster dimensions; preserve no-label behavior and reference-only exit semantics.
- [x] Report unique labelled seed/request coverage separately from per-execution visibility and terminal outcomes, including unavailable requests. Compare signed raw coded-pixel seed/proposal errors only for visible labels and independently comparable mappings; pair both errors on the same retained execution without inventing missing points or thresholds.
- [x] Document scope and add 11 host regressions covering rotated crop, retry/omission order, unavailable and nonvisible labels, timing/raster discrepancies, malformed labels, source invalidation and actual generated VFR MP4 CLI decoding.
- [ ] Real same-target clip labels, human dispositions and raw continuity-vetoed proposal evidence; identity/confidence and specialized detection evaluation; native SDK/device verification, sensor/decoded association, calibrated reference speed and release/history eligibility remain open.

Verification: all 108 host Python tests passed (11 new including real FFmpeg/FFprobe generated VFR fixture with synthetic labels/attempts, not real device data). Original file blob hashes, staged diff check, Python 3.9 AST grammar and modified/new production functions <=13 nonblank implementation lines passed; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted, executables absent. No Flutter/native compilation, device/physical validation, publication or merges.

## Increment 122 — continuity-vetoed reciprocal match diagnostics

Review: [PR #125](https://github.com/golamrabbi3/pacelens/pull/125) — branch `production/122-continuity-veto-evidence`, stacked on [PR #124](https://github.com/golamrabbi3/pacelens/pull/124).

- [x] Retain the actual successful reciprocal match point and patch scores when the existing movement gate vetoes it, as a separate immutable diagnostic on the interrupted execution. Never offer, accept, predict or use it for a measurement; cancellation, abandonment, source invalidation and nonmatching interruptions do not retain it. Existing bounded ledger and thresholds unchanged.
- [x] Version standalone debug export to schema 2 with explicit nullable continuity-vetoed match payload and scope. Host parser supports schema 1 unchanged and rejects contradictory schema 2 rows, missing target/invalid geometry, point or scores. Independently matched timing/raster gates raw coordinate mapping; visible independent labels give separate vetoed-match localization, not mixed with offered proposals or identity/confidence metrics.
- [x] Add eight host regressions including actual local generated VFR MP4 decode with synthetic vetoed match/labels, plus a Flutter session regression using synthetic shifted/stationary textured patches and expanded report/cancellation/gap assertions.
- [ ] Human dispositions associated with original executions, real independent same-target clips and tracking/identity/confidence evaluation; specialized detection, SDK/native/device validation, sensor/decoded association, calibrated reference speed and release/history eligibility.

Verification: all 116 host Python tests passed (8 new, including actual FFmpeg/FFprobe generated VFR fixture with synthetic report/labels). Original fetched blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation lines for new/modified production Python verified. Manually reviewed changed Dart function bodies against the same limit (declarative mappings/constructors and test fixture/assertion callbacks exempt). Flutter analyze/test/debug APK and Dart format attempted but executables absent; new Flutter regression and expanded assertions unexecuted. No Flutter/native compilation, actual app/device observations, physical validation, publishing or merges.

## Increment 123 — first committed human review associated with each retained execution

Review: [PR #126](https://github.com/golamrabbi3/pacelens/pull/126) — branch `production/123-attempt-human-dispositions`, stacked on [PR #125](https://github.com/golamrabbi3/pacelens/pull/125).

- [x] Bind the first explicitly committed point or unresolved mark to the exact currently reviewable retained attempt, not a PTS-only lookup. Distinguish proposal review/correction, manual or motion-region recovery, and unresolved. Confirm workflow write via the updated track before recording; no inferred human rejection from navigation, discarded/cancelled proposals, failed saves or later unrelated edits. Omitted attempts get no ledger index. Immutable record replacement preserves previously exported snapshots and original computed evidence.
- [x] Version standalone report to schema 3 with nullable human disposition. Host accepts schemas 1/2 unchanged and checks schema 3 scope, required fields, terminal outcome, matching review raster, point/status and unresolved null contract. Report per-kind recorded/not-recorded counts, separate mapped saved points and proposal edit indicator; accepted-only label localization remains separate from offered/vetoed raw matches. No final track, identity or confidence claim.
- [x] Six host regressions for corrected, retried, nonaccepted, unresolved, manual recovery, invalid/legacy inputs and reference disagreement; four Flutter regressions plus expanded omission and serialization assertions written for current/committed/stale associations and snapshot immutability.
- [ ] Independent real same-target clips and paired review vs raw localization analysis, identity continuity/confidence and specialized detector evaluation; SDK/native/device verification, sensor/decoded association, calibrated physical reference speed and release/history eligibility.

Verification: all 122 host Python tests passed (6 new synthetic disposition cases, earlier actual generated FFmpeg/FFprobe VFR integrations also passed). Original fetched blob hashes, staged diff check, Python 3.9 AST grammar and modified/new production Python function bodies <=13 nonblank implementation lines checked; Dart bodies manually reviewed (declarative mappings/constructors and test fixture/assertion callbacks exempt). Flutter analyze/test/debug APK and Dart format attempted, executables absent; new and modified Flutter tests unexecuted. No actual human/device observations, physical validation, publication or merges.

## Increment 124 — same-execution paired raw and accepted-review localization

Review: [PR #127](https://github.com/golamrabbi3/pacelens/pull/127) — branch `production/124-paired-review-diagnostics`, stacked on [PR #126](https://github.com/golamrabbi3/pacelens/pull/126).

- [x] Add schema 3 review status and outcome/status cross-tab counts without turning absent dispositions into rejections or requiring labels.
- [x] Compare only same retained execution/visible-label raw and first accepted saved positions, with separate cohorts for offered proposal reviews, alternate manual/motion reviews, and continuity-vetoed recovery. Count accepted saves lacking raw matches separately; candidate versus comparable counts, paired mean/RMSE/max on exactly the same subset, exact squared-distance change classification and signed radial-error delta. No retry cross-joins, inferred label/point, threshold, population/causal accuracy or calibrated confidence claim.
- [x] Preserve schema 1/2 outputs and reference exit semantics; eight host regressions including actual generated VFR MP4 decode with synthetic attempt/review/labels, plus updated README, feature inventory and roadmap.
- [ ] Bounded independent real-frame labelling workflow, real same-target/occlusion/reference clips, specialized detection, identity/confidence evaluation, native SDK/device verification, sensor/decoded association, calibrated physical speed and release/history eligibility.

Verification: all 130 host Python tests passed (8 new including generated VFR MP4 with actual FFmpeg/FFprobe, synthetic labels and reviewed positions, not real device/human observations). Original fetched file blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation-line audit for modified/new production functions passed; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but SDK executables absent; no new Dart code in this increment. No device/physical validation, publication or merges.

## Increment 125 — bounded independent decoded-frame export

Review: [PR #128](https://github.com/golamrabbi3/pacelens/pull/128) — branch `production/125-independent-label-frame-bundle`, stacked on [PR #127](https://github.com/golamrabbi3/pacelens/pull/127).

- [x] Local-only independent PNG bundle export with bounded snapshot, decoded ordinal selection, exact FFprobe/FFmpeg filter PTS agreement, raw unrotated raster and image/clip digests. No app proposals, accepted points, visibility or labels are included. Explicit count/offset; reject oversized, mismatched, ambiguous or incomplete output and avoid overwriting existing directories.
- [x] Seven host regressions, including actual generated rotated VFR MP4 with exact native PTS and identical exported unrotated pixels; bounds, mismatch, timeout, malformed PNG and cleanup checks. README/feature inventory/roadmap document the limits and manual label workflow.
- [ ] Independent label authoring/validation workflow, representative real same-target/occlusion clips, specialized detection, identity/confidence evaluation, SDK/native/device verification, sensor/decoded association, calibrated physical speed, performance and release/history eligibility.

Verification: all 137 host Python tests passed, including actual FFmpeg/FFprobe generated rotated VFR media (synthetic fixture, not device/human observations). Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation-line audit for new production functions checked; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but executables absent; no new Dart code. No actual human labels, device/physical validation, publication or merges.

## Increment 126 — independent explicit target-label compilation

Review: [PR #129](https://github.com/golamrabbi3/pacelens/pull/129) — branch `production/126-independent-label-compiler`, stacked on [PR #128](https://github.com/golamrabbi3/pacelens/pull/128).

- [x] Compile only explicit human visibility/point annotations from up to 16 disjoint verified frame bundles against a fresh bounded local MP4 probe. Match clip and image digests, exact decoded ordinals/PTS, per-frame dimensions and unique rounded keys. Preserve unspecified frames as unlabelled; reject duplicate/unknown ordinals, inconsistent digests, invalid coordinates or visibility and duplicate JSON keys. Emit compatible ordered v1 labels without reading app proposals or overwriting existing files.
- [x] Eight host regressions including actual generated VFR MP4 export, multi-page CLI compilation and downstream comparison using synthetic observations; malformed annotations, changed images, overlap, bounds, key ambiguity and no-clobber checks. Document usage and provenance limitations.
- [ ] Visual pixel-point authoring for independent reviewers; real representative same-target/occlusion data, specialized detection, identity/confidence evaluation, SDK/native/device verification, sensor/decoded association, calibrated physical speed, performance and release/history eligibility.

Verification: all 145 host Python tests passed, including actual FFmpeg/FFprobe generated VFR video with synthetic annotations (not human/device observations). Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation-line audit for new production functions checked; test fixtures/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but SDK executables absent; no Dart changes. The compiler checks digest/manifest and reference consistency, not image authenticity or app-report binding. No actual human labels, device/physical validation, publication or merges.

## Increment 127 — independent visual raw-pixel authoring

Review: [PR #130](https://github.com/golamrabbi3/pacelens/pull/130) — branch `production/127-independent-visual-review`, stacked on [PR #129](https://github.com/golamrabbi3/pacelens/pull/129).

- [x] Local draft Tk reviewer for a fixed explicit profile/target and bounded disjoint PNG bundles. Reuse bundle/reference validation; recheck each image digest before displaying exact native raster, map scrolled canvas coordinates to integer pixels, and keep navigation, visibility, correction and clear explicit. No inferred observations or app proposal positions. Save only annotated rows, recheck image digests and compiler contract, preserve existing output; cancellation creates no labels.
- [x] Seven new passing host regressions (including actual generated VFR MP4 and compiler round trip with synthetic annotations, raw pixel bounds, scroll callback, navigation/correction and digest/no-clobber checks). A separate real Tk window test is implemented but skipped on the headless host. README/feature inventory/roadmap updated.
- [ ] Graphical desktop interaction and visual verification (no display/screenshot available here), repeatable independent real-clip review collection, representative occlusion/identity and specialized detection/confidence evaluation, SDK/native/device timing/sensor association, calibrated physical speed, performance and release/history eligibility.

Verification: 153 host Python tests discovered: 152 passed, 1 Tk graphical test skipped (no graphical display). Includes actual FFmpeg/FFprobe generated VFR media with synthetic observations only. Fetched blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation-line audit for new/modified production functions checked; test fixtures/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but SDK executables absent; no Dart changes. Tk graphical interaction and rendering unverified, no screenshots; no actual human/device/physical validation, publication or merges.

## Increment 128 — exact paired independent review diagnostics

Review: [PR #131](https://github.com/golamrabbi3/pacelens/pull/131) — branch `production/128-independent-review-agreement`, stacked on [PR #130](https://github.com/golamrabbi3/pacelens/pull/130).

- [x] Compare two distinct explicit annotation files against one bounded local clip probe and verified disjoint PNG bundles, reusing the compiler's exact ordinal/PTS/raster, clip/image digest and visibility/point validation. Require matching profile/target ID; report complete supplied-export coverage, visibility cross-tab including separate unlabelled state, joint visible position differences and exact-agreement counts. Adjacent displacement differences only compare jointly visible immediate decoded neighbors with exact rational interval; no interpolation, consensus, assumed ground truth or physical speed.
- [x] Seven new host regressions, including actual generated VFR MP4 with synthetic annotation documents, coverage/visibility, signed point/displacement differences, interval/adjacency, zero-sample, wrong identity/digest, and no false independence/validation claims. Document repeatable reviewer workflow and limits.
- [ ] Real independent representative same-target/occlusion review collection and adjudication; graphical desktop verification, specialized detection, identity/confidence evaluation, SDK/native/device timing/sensor association, calibrated physical speed, performance and release/history eligibility.

Verification: 160 host Python tests discovered: 159 passed, 1 existing Tk graphical test skipped (no display). Actual FFmpeg/FFprobe generated VFR media with synthetic annotations only. Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation-line audit for new production functions checked; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but executables absent; no Dart changes. No actual independent human reviews, device/physical validation, publication or merges.

## Increment 129 — exact independent frame bundle reproduction audit

Review: [PR #132](https://github.com/golamrabbi3/pacelens/pull/132) — branch `production/129-label-bundle-reproduction`, stacked on [PR #131](https://github.com/golamrabbi3/pacelens/pull/131).

- [x] Close the manifest-only consistency gap with an optional bounded local audit: snapshot the clip once, FFprobe decoded PTS/raster, validate one supplied PNG bundle and independently re-decode every selected ordinal using the shared exact-timestamp PNG path. Compare actual new PNG SHA-256 with verified bundle PNG digests; report all disagreements without modifying files. Scope is exact PNG-byte reproduction (same FFmpeg build recommended), not general pixel equivalence or authenticated app identity.
- [x] Four new host regressions, including actual generated rotated VFR MP4 reproduction and a valid wrong-frame PNG substituted with a matching updated manifest digest that passes ordinary manifest checks but fails reproduction. Separate decoder/reference failure from digest disagreement. README/feature inventory/roadmap updated.
- [ ] Actual independent representative same-target/occlusion clip review and adjudication, graphical desktop verification, specialized detection/identity/confidence evaluation, native SDK/device timing/sensor association, calibrated physical speed, performance and release/history eligibility.

Verification: 164 host Python tests discovered: 163 passed, 1 existing Tk graphical test skipped (no display). Actual generated VFR/rotated FFmpeg/FFprobe fixtures only, no human/device observations. Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 nonblank implementation-line audit for new/modified production functions checked; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but executables absent; no Dart changes. No actual human/device/physical validation, publication or merges.

## Increment 130 — exact retained trajectory timing eligibility

Review: [PR #133](https://github.com/golamrabbi3/pacelens/pull/133) — branch `production/130-exact-retained-timing`, stacked on [PR #132](https://github.com/golamrabbi3/pacelens/pull/132).

- [x] Replace floating-point retained span/gap veto comparisons with exact rational PTS arithmetic, inclusive at the existing 30 ms minimum and 100 ms maximum. Reuse the tracking gap policy; maintain approximate elapsed display values and unchanged filtering, annotations, geometry and projected-rate eligibility otherwise.
- [x] Add three Flutter regressions: direct positive inclusive lower bound (including invalid bounds), mixed-timescale gap infinitesimally over 100 ms and span infinitesimally under 30 ms even when double diagnostics round to the boundary; retain existing exact-cap coverage.
- [ ] Flutter/native compilation and on-device regression, independent real same-target/occlusion review, specialized detection and identity/confidence evaluation, sensor/decoded timing association, calibrated physical speed, performance and release/history eligibility.

Verification: exact Python Fraction arithmetic independently reproduced both boundary collisions: rational deltas exceed 1/10 or fall below 3/100 by 1/3999999994000000000 second while numerator/denominator double division yields 0.1 or 0.03 respectively. 164 existing host Python tests discovered: 163 passed, 1 Tk graphical test skipped (no display); host tests do not exercise the Dart change. Fetched baseline blob hashes, staged diff check and manual <=13 implementation-line audit of modified production functions checked (test fixture/assertion callbacks and declarative mappings exempt). Flutter analyze/test/debug APK and Dart format attempted but executables absent; Dart regressions unexecuted. Draft only; no device/physical validation, publication or merges.

## Increment 131 — exact adjacent continuity interval ratio

Review: [PR #134](https://github.com/golamrabbi3/pacelens/pull/134) — branch `production/131-exact-continuity-ratio`, stacked on [PR #133](https://github.com/golamrabbi3/pacelens/pull/133).

- [x] Enforce the existing inclusive 0.5–2 adjacent native PTS interval ratio using positive exact rational differences and BigInt cross-products before computing a floating-point prediction. An out-of-range ratio returns unavailable with no predicted point; unchanged gap cap, appearance, source, review and displacement tolerance policies.
- [x] Four Flutter regression cases covering upper/lower mixed-timescale boundary collisions, exact equalities, invalid interval/factor inputs and gate behavior (no predicted position for the rejected ratios, consistent extrapolation at exact bounds).
- [ ] Flutter/native build and device verification, independent same-target/occlusion evidence, specialized detection and identity/confidence evaluation, sensor/decoded timing association, calibrated physical reference speed, performance and release/history eligibility.

Verification: independent Python Fraction arithmetic using the unreduced numerator/denominator operations reproduced exact ratios 159999999760000001/79999999880000000 (>2) and 79999999880000000/159999999760000001 (<1/2), but the previous double interval division yields 2.0 and 0.5 respectively. Host Python suite: 164 discovered, 163 passed, 1 Tk graphical test skipped (no display); host tests do not execute the Dart change. Fetched baseline blob hashes, staged diff check and manually reviewed modified production functions <=13 implementation lines (test callbacks/fixtures exempt). Flutter analyze/test/debug APK and Dart format attempted; SDK executables absent, Dart regressions unexecuted. Draft only, no actual device/physical validation, publishing or merges.

## Increment 132 — validate complete iOS delivered adjacency despite drops

Review: [PR #135](https://github.com/golamrabbi3/pacelens/pull/135) — branch `production/132-ios-adjacency-span`, stacked on [PR #134](https://github.com/golamrabbi3/pacelens/pull/134).

- [x] Correct shared native-capture evidence acceptance in Dart and the independent Python comparator: if all delivered adjacencies were observed, both exact extrema must fit the complete writer span even when drop notifications are present (e.g. before or after the observed sequence). With missing adjacencies the observed extrema must leave a positive unobserved span. Any drop still withholds continuous elapsed/cadence comparison; no inferred frame-loss count or sensor timing.
- [x] Reproduced the host defect before the fix (invalid report incorrectly accepted); two new host regressions now pass. Expanded actual FFmpeg/FFprobe CFR MP4 CLI fixture to accept a feasible synthetic dropped report without cadence comparison and reject contradictory extrema; two Flutter regressions cover equivalent cases.
- [ ] Flutter/native builds and device verification, actual native capture reference data, independent same-target/occlusion reviews, specialized detection, identity/confidence evaluation, calibrated reference speed, performance and release/history eligibility.

Verification: 166 host Python tests discovered, 165 passed and 1 existing Tk graphical test skipped (no display), including the expanded actual generated MP4/FFprobe test with synthetic capture metadata. Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 implementation-line audit for changed/new production Python functions checked; Dart bodies manually reviewed (test callbacks/fixtures exempt). Flutter analyze/test/debug APK and Dart format attempted but executables absent; Flutter regressions unexecuted. No physical/device validation, native capture behavior change, publication or merges.

## Increment 133 — independently decoded iOS capture raster consistency

Review: [PR #136](https://github.com/golamrabbi3/pacelens/pull/136) — branch `production/133-capture-decoded-raster`, stacked on [PR #135](https://github.com/golamrabbi3/pacelens/pull/135).

- [x] Fix independent local iOS capture validation: check each decoded frame's actual reported raster against the reported fixed encoded size, not only FFprobe stream dimensions. Report checked/missing/mismatched counts separately, veto otherwise agreeing results on mismatch or partial coverage, require complete frame sizes for direct local iOS probes. Legacy supplied reference without frame dimensions remains summary-only with explicit unavailable raster evidence. Android descriptive status and five encoded summary field semantics unchanged.
- [x] Reproduced false agreement before the fix with an actual generated H.264 MP4 containing two 640x480 frames and one 320x240 frame at the same expected PTS/count/duration and 640x480 stream metadata. Five new host regressions now pass (actual changed-raster clip, direct missing sizes, mismatched/partial/absent reference raster evidence). No fake device observation; metadata report is synthetic.
- [ ] Verify native per-sample format/raster behavior and real capture/device timing association, Flutter/native builds, independent same-target/occlusion data, specialized detection and identity/confidence evaluation, calibrated physical reference speed, performance and release/history eligibility.

Verification: 171 host Python tests discovered, 170 passed and 1 existing Tk graphical test skipped (no display); focused native-capture suites 43 passed, including actual FFmpeg/FFprobe synthetic media. Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 implementation-line audit for modified/new production Python checked; test fixtures/assertions exempt. Flutter analyze/test/debug APK and Dart format attempted but executables absent; no Dart or native changes in this increment. No physical/device validation, publication or merges.

## Increment 134 — exact bounded iOS writer-sequence reference reader

Review: [PR #137](https://github.com/golamrabbi3/pacelens/pull/137) — branch `production/134-ios-writer-pts-reader`, stacked on [PR #136](https://github.com/golamrabbi3/pacelens/pull/136).

- [x] Implement the local host reader for future iOS native contract version 2 (outer report schema unchanged). Require 2–2400 actual writer-accepted source PTS pairs with exact count, ascending order, matching endpoints and observed delivered extrema compatible with a subset of adjacent writer intervals. Compare zero-origin source offsets against each decoded PTS by ordinal only for equal counts; otherwise report count disagreement with no paired comparison. Legacy version 1 remains supported with null sequence diagnostics. Drop notifications still withhold continuous delivered cadence comparison.
- [x] Seven new host regressions, including actual generated VFR MP4 with interior PTS offset disagreement while existing summary and interval-extrema checks agree; version 1 correctly stays summary-only. Also expanded actual CFR MP4 CLI test for the version 2 sequence. Synthetic metadata only, no fabricated device measurements.
- [ ] Native producer: expose actual bounded `IOSWriterAdmission.acceptedPTS` (already reconciled to compressed file PTS) in version 2; strict Dart parsing, versioned debug export and native/Flutter tests. App remains version 1 in this increment. Then SDK/device verification, real device decoded timing association, independent same-target/occlusion data, specialized detection, identity/confidence evaluation, calibrated physical speed, performance and release/history eligibility.

Verification: 178 host tests discovered, 177 passed, 1 existing Tk graphical test skipped (no display); focused native-capture suites 50 passed, including actual FFmpeg/FFprobe generated media with synthetic metadata. Fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 implementation-line audit for modified/new production Python checked; test fixture/assertion methods exempt. Flutter analyze/test/debug APK and Dart format attempted but executables absent; no Flutter/native changes in this increment. No sensor alignment, sample identity, physical/device validation, publication or merges.

## Increment 135 — export actual bounded iOS writer PTS

Review: [PR #138](https://github.com/golamrabbi3/pacelens/pull/138) — branch `production/135-ios-writer-pts-export`, stacked on [PR #137](https://github.com/golamrabbi3/pacelens/pull/137).

- [x] Native evidence contract v2 exposes the existing reconciled, bounded writer admission PTS array as exact integer pairs; no new capture buffers, inferred timestamps or sample identities. The Dart parser accepts v1 summary-only and v2 immutable exact sequences, rejects invalid count/order/endpoints and requires delivered extrema/coverage compatible with actual writer gaps using exact rational arithmetic.
- [x] Outer debug JSON schema remains 1; native version is preserved, v2 writer values are decimal strings with integer timescales, v1 emits no acceptedPts array. No change to Android evidence, physical eligibility or inferred continuous delivery after drops.
- [x] Added Flutter regression cases for versioning, immutable sequence, malformed/oversized/order/endpoint/interval conflicts, large exact values and drop handling; expanded Swift evidence tests to assert actual writer pairs with and without drop notifications.
- [ ] Run Flutter and iOS builds/tests and real channel round-trip, collect actual device reports and compare independently decoded timing/raster, validate sensor association, independent target/occlusion reviews, specialized detection and identity/confidence, calibrated physical speed, performance and release/history eligibility.

Verification: 178 existing host Python tests discovered, 177 passed, 1 Tk graphical test skipped (no display); these do not execute Dart/Swift changes. Verified fetched baseline blob hashes, staged diff check and manual <=13 implementation-line review of modified production bodies (declarative payload maps and test callbacks/fixtures/assertion methods exempt). Flutter analyze/test/debug APK, Dart format, xcodebuild and Swift attempted; executables absent. New native/Flutter tests unexecuted, draft only. No device or physical validation, app publication or merges.

## Increment 136 — independently check local iOS capture format

Review: [PR #139](https://github.com/golamrabbi3/pacelens/pull/139) — branch `production/136-ios-local-format-verification`, stacked on [PR #138](https://github.com/golamrabbi3/pacelens/pull/138).

- [x] Close a false-agreement gap between the native single-track H.264 identity-transform capture inspector and local independent decoder verification. Extend the bounded existing FFprobe snapshot probe to collect total stream count, codec and stream display matrix; require one stream, H.264 and no reported nonidentity matrix for otherwise agreeing direct local iOS capture reports. Full matrix coefficients detect reflections and other nonidentity transforms rather than relying on rotation angle. Missing/malformed required format evidence fails closed; no change to Android or supplied-reference comparison eligibility.
- [x] Report independent `localCaptureFormat` checks even when other diagnostics disagree; no inferred sample identity, report authentication or exhaustive native format/clean-aperture claim. Reproduced four baseline false agreements using actual generated CFR MP4s (rotated, reflected, non-H.264, extra audio stream), with synthetic v2 metadata and agreeing exact writer offsets/encoded summary. All four cases now veto agreement. Added three host regression methods, including malformed metadata and full-matrix parsing.
- [ ] SDK/native/device build and channel round-trip, real independent device timing/geometry and capture association, representative independently annotated target/occlusion data, specialized detection/identity/confidence, calibrated physical speed, performance and release/history eligibility.

Verification: 181 host Python tests discovered, 180 passed, 1 existing Tk graphical test skipped (no display); focused local native capture probe suite 17 passed. Actual FFmpeg 7.1.6/FFprobe media with synthetic report metadata only. Baseline blob hashes verified, staged diff check, Python 3.9 grammar and <=13 implementation-line check passed for changed/new production functions; test methods/fixtures exempt. Flutter analyze/test/debug APK, Dart format and xcodebuild attempted but unavailable; no Dart/native code changed. Draft only, no device/physical validation, publication or merges.

## Increment 137 — bounded exact Android continuous result offsets

Review: [PR #140](https://github.com/golamrabbi3/pacelens/pull/140) — branch `production/137-android-result-offsets`, stacked on [PR #139](https://github.com/golamrabbi3/pacelens/pull/139).

- [x] Retain a fixed 2400-entry native LongArray (19,200 bytes of values per capture attempt) of actual Camera2 reported timestamp offsets from first valid result. Only complete, fault-free sequences with positive elapsed time and count within budget are copied into the channel snapshot; over-budget, empty/single, missing/faulted sequences remain null without truncation or changing the existing summary. No absolute sensor-clock origin exported.
- [x] Strict immutable Flutter parsing and decimal-string JSON export; optional field accepts legacy reports. Local host validates exact count, origin, endpoint and gap extrema, then compares exact relative result/decoded offsets by ordinal only for equal counts. Counts, mismatches and unavailable diagnostics remain explicit; Android stays descriptive, no association, rejected-frame inference, sensor alignment or physical claims.
- [x] New Kotlin bounded/fault/large-timestamp and existing interval assertions, Flutter parser/export tests; three new host regressions including actual generated 125 fps CFR MP4 with exact matching synthetic relative offsets, nonzero decoded origins, rational disagreement and malformed evidence. No device measurements invented.
- [ ] Android/Flutter SDK build/tests and actual result callback/clip association, iOS build/round-trip, independently labelled representative target/occlusion data, specialized detection/identity/confidence, calibrated physical speed, performance and release/history eligibility.

Verification: 184 host Python tests discovered, 183 passed and 1 existing Tk graphical test skipped (no display); focused native-capture suites 56 passed including actual generated FFmpeg media with synthetic result metadata. Verified fetched baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 implementation-line audit for changed/new production functions (declarative maps and test fixtures/assertions exempt). Flutter analyze/test/debug APK, Dart format, Kotlin compiler and xcodebuild attempted but unavailable; native/Flutter regressions unexecuted. Draft only, no device/physical validation, publication or merges.

## Increment 138 — preserve compiled independent label clip identity

Review: [PR #141](https://github.com/golamrabbi3/pacelens/pull/141) — branch `production/138-label-clip-digest`, stacked on [PR #140](https://github.com/golamrabbi3/pacelens/pull/140).

- [x] Fix the independent label compiler's loss of the already verified clip digest. Preserve `clipSha256` in backward-compatible v1 target labels; validate its exact lowercase SHA-256 form. Local trajectory and seeded-attempt comparators compare it with the same bounded decoded snapshot, rejecting mismatch before computing label errors. Legacy labels and supplied FFprobe JSON stay supported with null `labelClipSha256Matches`; a checked digest match is not authenticated app-report binding.
- [x] Reproduced baseline digest removal and ignored mismatch in focused tests. Two new host regressions plus expanded actual generated VFR/bundle authoring workflow: a second clip with inverted image pixels and identical exact PTS/raster cannot be used with the first clip's compiled labels in either local comparator. Matching clips pass. No inferred observations or independent human activity claimed.
- [ ] Collect actual independent representative labels against verified clip bytes, validate app report/decoded image identity, specialized detection and confidence, SDK/native/device behavior and capture timing association, calibrated physical speed, performance and release/history eligibility.

Verification: 186 host Python tests discovered, 185 passed, 1 existing Tk graphical test skipped (no display). Actual FFmpeg/FFprobe generated VFR clips with synthetic annotations and reports only. Verified baseline blob hashes, staged diff check, Python 3.9 grammar and <=13 implementation-line audit for changed/new production functions; test cases/fixtures exempt. Flutter analyze/test/debug APK and Dart format attempted but unavailable; no Flutter/native code changed. Draft only, no real device/human/physical validation, publication or merges.

## Increment 139 — check supplied decoded raster before label scoring

Review: [PR #142](https://github.com/golamrabbi3/pacelens/pull/142) — branch `production/139-label-reference-raster`, stacked on [PR #141](https://github.com/golamrabbi3/pacelens/pull/141).

- [x] Close the supplied-reference trajectory-label comparator's stream-only trust gap: whenever per-frame dimensions are supplied, every decoded window frame and exact calibration frame must have valid matching dimensions before localization diagnostics. Refuse partial, invalid or conflicting dimensions; retain the previously documented stream-only reference format with explicit zero checked frames and no per-frame claim. Reuse strict raster parsing across local and supplied comparison paths; update the documented FFprobe command to include frame dimensions.
- [x] Three new regression methods reproduced ignored interior/calibration mismatches, incomplete/malformed dimensions and missing scope evidence; expanded CLI and actual generated CFR/VFR local media regression assertions. Local same-clip label comparison now additionally reports per-frame checked count; no app imagery authentication.
- [ ] Collect actual independent labelled representative clips, native SDK/device timestamp and raster evidence, sensor association, specialized identity/occlusion/confidence, calibrated physical speed, resource profiling and production release/history eligibility.

Verification: 189 host Python tests discovered, 188 passed and one existing Tk graphical test skipped (no display). Actual generated CFR/VFR media with synthetic report/label metadata only; malformed supplied references are synthetic. Python 3.9 grammar, fetched blob hashes, staged diff and changed production function <=13 implementation-line review passed (test methods/fixtures exempt). Flutter analyze/test/debug APK and Dart format attempted but executables unavailable. No native/Flutter changes, builds, device or physical validation; draft only. No publication or merges.

## Increment 140 — cross-attempt exact preview digest consistency

Review: [PR #143](https://github.com/golamrabbi3/pacelens/pull/143) — branch `production/140-attempt-preview-digest`, stacked on [PR #142](https://github.com/golamrabbi3/pacelens/pull/142).

- [x] Fix host seeded-attempt comparison accepting conflicting reported encoded-PNG digests at the same exact rational PTS across retained seed/target executions. Bounded two-pass comparison (up to 512 retained frame references) lists conflicting PTS per affected attempt. Preserve separate timing and raster findings, scores, outcomes and human disposition; mark affected rows partial unless independently disagreeing, and withhold all mapped points and dependent label/paired-review errors. No assumption that matching PNG bytes authenticate the frame, or that differing bytes prove different pixels. Unaffected attempts remain eligible for existing diagnostics.
- [x] Three new regressions reproduce baseline false agreement and erroneous scoring across retries, seed/target roles and first review/vetoed matches; matching reported digests preserve existing behavior. Expanded real generated VFR clip CLI coverage (synthetic conflicting app metadata) for both local and external reference paths.
- [ ] Collect actual device decoder repeatability and independent pixel identity, representative human-labelled target/occlusion data and native sensor/capture association; verify specialized tracking and confidence, calibrated physical speed, SDK/device builds, performance and release/history eligibility.

Verification: 192 host Python tests discovered, 191 passed, one existing Tk graphical test skipped (no display). Actual generated VFR media with synthetic report metadata only. Baseline hashes, staged diff, Python 3.9 grammar and changed production <=13 implementation-line audit passed (test methods/fixtures exempt). Flutter analyze/test/debug APK and Dart format attempted but unavailable. No Flutter/native changes, device or physical validation, publication or merges. Draft only.

## Increment 141 — gate saved appearance errors on independent decoded neighbors

Review: [PR #144](https://github.com/golamrabbi3/pacelens/pull/144) — branch `production/141-appearance-decoded-neighbor`, stacked on [PR #143](https://github.com/golamrabbi3/pacelens/pull/143).

- [x] Fix saved appearance-review label diagnostics that scored an apparently valid seed/target pair even when the independent decoded reference contained an intervening frame or collided rounded seed keys outside the selected window. Share exact decoded-neighbor and rounded-key rules with the seeded-attempt comparator using a bounded reference index. Per-review flags and per-group excluded counts distinguish evidence; preserve scores, dispositions and label visibility but withhold affected proposed and paired accepted errors. General accepted trajectory-point localization and existing CLI exit semantics remain independent of saved appearance provenance.
- [x] Two new host regressions reproduce baseline skipped-neighbor and historical seed-collision scoring; an expanded actual generated VFR MP4 local CLI regression checks both normal and skipped decoded neighbors with synthetic metadata and verifies independent trajectory errors are unchanged.
- [ ] Collect actual device repeatability, timestamp/raster and native sensor association, independently labelled representative targets and occlusions, specialized detection/identity/confidence, calibrated physical speed, SDK/device builds, resource profiling and release/history eligibility.

Verification: 194 host Python tests discovered, 193 passed and one existing Tk graphical test skipped (no display). Actual generated VFR media with synthetic app/report labels only. Fetched baseline hashes, staged diff, Python 3.9 grammar and changed production <=13 implementation-line review passed (test methods/fixtures exempt). Flutter analyze/test/debug APK and Dart format attempted but unavailable. No native/Flutter changes, actual device or physical validation, publication or merges. Draft only.

## Increment 142 — historical seed raster evidence before saved appearance scoring

Review: [PR #145](https://github.com/golamrabbi3/pacelens/pull/145) — branch `production/142-appearance-seed-raster`, stacked on [PR #144](https://github.com/golamrabbi3/pacelens/pull/144).

- [x] Close an independent-reference gap: an appearance seed preceding the selected window can have matching PTS but conflicting, missing or invalid raster dimensions. The bounded reference now checks each exact saved seed against the validated calibration/stream raster whenever frame dimensions are supplied; affected proposal and paired review errors are withheld while retaining decisions, raw scores, timing and independent trajectory label localization. Explicit `seedRasterStatus` retains legacy stream-only diagnostics without representing them as per-frame agreement.
- [x] Added two host regression methods for old stream-only references and matching, mismatched, incomplete and invalid historical seed rasters through both supplied and local snapshot comparator contracts. No real device observations or fabricated timestamps.
- [ ] Execute host regressions and Python grammar checks when the local executor is available; Flutter SDK/device builds and real decoder repeatability/independent target labels, native sensor association, specialized identity/confidence, calibrated physical speed, performance and release/history eligibility remain outstanding.

Verification: source inspected at the exact preceding branch SHA; reviewed changed production function bodies against <=13 implementation lines and preserved existing inputs/legacy output semantics other than the additive field and conservative affected-error exclusion. The execution environment failed to connect (exec-server DNS/unavailable), so Python regression tests, media generation, grammar checks, Flutter analyze/test/build and Dart formatting could not be executed this run. The previous branch's 194 host test count is not a result for this change. Draft only; no native/Flutter changes, actual device or physical validation, publication or merges.


## Increment 143 — saved appearance exact-PTS encoded digest consistency

Review: [PR #146](https://github.com/golamrabbi3/pacelens/pull/146) — branch `production/143-appearance-digest-consistency`, stacked on [PR #145](https://github.com/golamrabbi3/pacelens/pull/145).

- [x] Recovered deferred #145 host verification: 196 tests, 195 passed and 1 Tk skip.
- [x] Share exact rational PTS digest conflict checks across saved appearance reviews and seeded attempts. Compare seed/target keys against all retained review keys plus calibration and accepted rechecked keys; expose affected PTS and withhold only affected appearance errors. Raw scores, decisions, independent trajectory errors and timing/raster flags remain available. Different encoded PNG bytes need not mean different pixels; no authentication or image identity claim.
- [x] Two synthetic regressions fail on the preceding implementation and pass here, including conflicts against rechecked seeds and unrechecked review identities. Full suite: 198 tests, 197 passed and 1 Tk skip, with local FFmpeg/FFprobe fixtures. Python 3.9 grammar and diff checks passed.
- [ ] Flutter analyze/test/debug APK and Dart format attempted, but SDK commands unavailable. Real native decoder repeatability, native sensor association, independently annotated identity/confidence in specialized modes, physical calibrated speed, performance and history/release eligibility remain outstanding.

Line-limit exceptions: the declarative output dictionary in `appearance_sample` spans over 13 physical lines; the first regression keeps its related scenario assertions together. No long imperative production method introduced. Draft only; no physical or device validation, publishing, merges or main changes.


## Increment 144 — consistent decoded candidate count before supplied label scoring

Review: [PR #147](https://github.com/golamrabbi3/pacelens/pull/147) — branch `production/144-label-candidate-consistency`, stacked on [PR #146](https://github.com/golamrabbi3/pacelens/pull/146).

- [x] Inspect the native-index candidate count producer in `preview_trajectory_preparation.dart` and the debug report schema. Close the mismatch between supplied-reference and local-clip label eligibility: reuse the existing accepted/candidate count contract, reject contradictory declared counts before scoring, expose null when trajectory quality is absent. Local candidate disagreement still withholds labels and returns partial/disagreement; supplied reference rejects with exit 1. Matching counts do not prove identity.
- [x] Three synthetic supplied-reference regressions fail on the baseline and pass here; a fourth tests local withholding and subsequent agreement. Correct synthetic fixtures where reference/accepted coverage changes so they test their intended independent conditions rather than contradictory counts. Baseline 198 host tests (197 passed, one Tk skip); updated 202 (201 passed, one Tk skip), including actual generated FFmpeg/FFprobe fixture media. Python 3.9 grammar and staged diff checks passed.
- [ ] Flutter analyze/test/debug APK and Dart format attempted but SDK commands unavailable. Real device decoder repeatability, native sensor association, independent target/occlusion evidence, specialized identity/confidence, physical calibrated speed, performance and release/history eligibility remain outstanding.

Changed production function has 13 implementation statements/lines excluding the declarative return continuation. Draft only; no native/Flutter changes, device or physical validation, publishing, merges or main modification.


## Increment 145 — reproduce retained exact PTS timing in debug rate verification

Review: [PR #148](https://github.com/golamrabbi3/pacelens/pull/148) — branch `production/145-retained-timing-reproduction`, stacked on [PR #147](https://github.com/golamrabbi3/pacelens/pull/147).

- [x] Inspect actual Dart projected-rate and retained-quality producer. The standalone host verification now independently derives retained PTS after explicit ordered exclusions, validates strict accepted/retained counts and checks reported span and largest adjacent gap. Available rates require strictly increasing rounded accepted keys and integer window/count evidence. Both available and withheld reports can reproduce timing summaries; withheld stays withheld. Legacy reports lacking both summary fields retain output; a partially supplied summary is invalid. Report-internal numerical consistency only, not proof of decoder, sensor or physical time.
- [x] Added six synthetic verifier tests covering contradictory span/gap, retained subset, exclusions/counts, missing field, zero gap for single retained point, colliding rounded keys and noninteger contract values; expanded large-origin case. Initial four regressions reproduced missing checks on the preceding branch. Baseline 202 tests (201 passed, one Tk skip); full updated suite 208 (207 passed, one Tk skip), including local generated FFmpeg/FFprobe media. Final targeted verifier 15/15 passed, Python 3.9 grammar and staged diff passed. Changed production functions comply with <=13 implementation lines (excluding declaration/continuations); multi-assertion test scenarios kept contiguous.
- [ ] Flutter analyze/test/debug APK and Dart format attempted but SDK commands unavailable. Device decoder repeatability, actual native sensor association, independent target/occlusion labels, specialized identity/confidence, calibrated physical speed, resource profiling and release/history eligibility remain outstanding.

Draft only; no native/Flutter changes, actual device or physical validation, publishing, merges or main modification.


## Increment 146 — reproduce calibrated retained trajectory shape independently

Review: [PR #149](https://github.com/golamrabbi3/pacelens/pull/149) — branch `production/146-retained-shape-reproduction`, stacked on [PR #148](https://github.com/golamrabbi3/pacelens/pull/148).

- [x] Inspect the actual Dart `PreviewRetainedShape`, `PreviewTrajectoryQuality`, projection and statistics producers. Reproduce the retained cumulative backtrack normalized to the net direction, perpendicular displacement span and projected OLS residual RMS using discrete aspect-corrected calibration, exact rational PTS and the shared bounded retained-point subset. Require each reported metric to agree. Explicit null shape is valid only for fewer than two retained points; legacy absence is not inferred and withheld rates remain withheld.
- [x] Five new synthetic host tests demonstrated missing checks on the preceding branch and pass here, including both directions, reversals, nonzero residual, excluded outliers, null shape and malformed/conflicting metrics. Expanded cropped/decimated non-square pixel aspect regression. Baseline 208 tests (207 passed, one Tk skip); final full suite 213 tests (212 passed, one Tk skip), including generated FFmpeg/FFprobe fixture media; final targeted verifier 20/20 passed. Python 3.9 grammar, staged diff and changed production function <=13 implementation-line review passed.
- [ ] Flutter analyze/test/debug APK and Dart format attempted but commands unavailable. Native decoder repeatability and sensor association, independently labelled target/occlusion evidence, specialized identity/confidence, physical calibrated speed, performance and release/history eligibility remain outstanding.

Numerical report-internal consistency only; no physical, device, optical or tracker validation. Draft only; no native/Flutter changes, app publication, merges or main modification.


## Increment 147 — independently reproduce projected sample step and one-bin grid sensitivity

Review: [PR #150](https://github.com/golamrabbi3/pacelens/pull/150) — branch `production/147-grid-sensitivity-reproduction`, stacked on [PR #149](https://github.com/golamrabbi3/pacelens/pull/149).

- [x] Inspect Dart `PreviewGridSensitivity`, `PreviewTrajectoryQuality`, geometry and calibration/track boundary contracts. Reuse exact aspect-corrected axis math to verify the projected sample step, enumerate up to 81 calibration endpoint bin-edit pairs with the existing 40-pixel and 1 metre/pixel gates, and reproduce scale-factor and signed measurement endpoint ranges. Retained boundary exclusion withholds endpoint range; absent legacy fields remain absent. Independent exact host arithmetic may conservatively disagree at a floating-point threshold. Numerical sensitivity only, not physical uncertainty or measurement eligibility.
- [x] Four synthetic regressions fail on the preceding branch and pass here: raster edges and calibration threshold, excluded boundary, contradictory counts/ranges/step, cropped decimated non-square sample step. Baseline 213 tests (212 passed, one Tk skip); final suite 217 (216 passed, one Tk skip), including generated FFmpeg/FFprobe fixture media. Python 3.9 grammar, staged diff and changed production functions reviewed for <=13 implementation lines (declarative return continuations excluded).
- [ ] Flutter analyze/test/debug APK and Dart format attempted but commands unavailable. Native decoder repeatability, sensor association, independent labels/occlusion and specialized identity/confidence, physical calibrated speed, resource profiling and release/history eligibility remain outstanding.

Draft only; no native/Flutter changes, actual device or physical validation, publishing, merges or main modification.


## Increment 148 — independently reproduce robust retained-point membership

Review: [PR #151](https://github.com/golamrabbi3/pacelens/pull/151) — branch `production/148-retained-filter-reproduction`, stacked on [PR #150](https://github.com/golamrabbi3/pacelens/pull/150).

- [x] Inspect Dart `CalibratedTrajectory.filteredIndices`, quality sample-step floor and export producer. Reproduce the bounded long-baseline median/MAD exclusion rule with reported exact rational PTS and independently projected positions/step; require declared exclusion membership, not only count agreement or a matching fitted rate. Fewer than six points keep all. Near-threshold keys are listed and disagreement confined to these keys explicitly marked boundary-sensitive, never exact filter agreement; unrelated mismatches reject. Other metric checks use the declared retained subset; legacy missing sample-step evidence retains behavior.
- [x] Five synthetic regressions cover even/odd pairs, floor boundary, MAD scaling, wrong same-count membership, near-threshold disagreement and matching rate that hides an exclusion. Corrected the prior excluded-boundary fixture to actually produce the filter exclusion. Baseline 217 tests (216 passed, one Tk skip); final full suite 222 tests (221 passed, one Tk skip), including generated FFmpeg/FFprobe fixtures. Targeted verifier 29/29 passed; Python 3.9 grammar and staged diff passed. Changed production functions reviewed for <=13 implementation lines excluding declarative continuations.
- [ ] Flutter analyze/test/debug APK and Dart format attempted but commands unavailable. Real native decoder repeatability, native sensor association, independently labelled target/occlusion data, specialized identity/confidence, physical calibrated speed, resource profiling and release/history eligibility remain outstanding.

Numerical report-internal consistency only; no actual decoder, tracker, physical or device validation. Draft only; no native/Flutter changes, publishing, merges or main modification.


## Increment 149 — independently reproduce retained mathematical quality issues

Review: [PR #152](https://github.com/golamrabbi3/pacelens/pull/152) — branch `production/149-quality-issue-reproduction`, stacked on [PR #151](https://github.com/golamrabbi3/pacelens/pull/151).

- [x] Inspect Dart `PreviewTrajectoryQuality` and current shared minimum count/span and gap constants. Reproduce the eight mathematical quality flags from complete reported retained timing, sample step and shape fields: four retained points, 30 ms min span, retained boundaries, 100 ms max gap, displacement, backtrack, perpendicular span and fit residual. Exact PTS for timing; near-threshold geometric differences explicitly marked, unrelated missing/extra/duplicate flags rejected. Incomplete legacy summary fields do not imply eligibility. Withheld remains withheld. Actual eligibility and physical validation remain separate.
- [x] Seven new synthetic regressions cover exact timing boundary, long gap, excluded boundary, shape flags, low count/displacement, invalid flags, near-threshold status and matching numerical rate hiding a veto. Baseline 222 tests (221 passed, one Tk skip); final full suite 229 (228 passed, one Tk skip), including generated FFmpeg/FFprobe media; targeted 36/36 passed. Python 3.9 grammar and staged diff passed; postponed annotations prevent Python 3.9 union evaluation in this verifier, but that runtime is unavailable. Changed production functions reviewed against <=13 implementation lines; multi-assertion test scenarios intentionally contiguous.
- [ ] Flutter analyze/test/debug APK and Dart format attempted but SDK commands unavailable. Native decoder repeatability, sensor association, independent target/occlusion labels, specialized identity/confidence, physical calibrated speed, resource profiling and release/history eligibility remain outstanding.

Numerical report-internal consistency only; no actual optical, decoder, device, tracker or physical validation. Draft only; no native/Flutter changes, publishing, merges or main modification.


## Increment 150 — Available projected-rate report gate consistency

Review: [PR #153](https://github.com/golamrabbi3/pacelens/pull/153) (draft), stacked on [PR #152](https://github.com/golamrabbi3/pacelens/pull/152); no merge or main changes.

- [x] Independently check available source metadata, unresolved/invalid edit counts, distinct evidence identity and recheck totals, exact PTS and digest fields, scene checks, and signed one-bin direction.
- [x] Explicitly mark missing gates in partially reported legacy evidence; preserve fully legacy and withheld report behavior. Reuse digest parser.
- [x] Six synthetic regression cases; full Python suite: 235 tests (234 passed, 1 skipped), Python 3.9 grammar and staged whitespace checks passed. Flutter/Dart unavailable; analyze, tests, format and APK build could not run. Function-length exception for paired direction regression keeps fixture and assertions together.
- [ ] Actual source pixels, stable source timing, scene truth, calibration and physical reference measurement cannot be established by report-internal consistency alone. Native device decoding, high-FPS capture/timing, specialized detection and identity continuity, mobile builds, measured accuracy and release readiness still require validation. Continue from this branch; no physical accuracy or supported-mode claim.


## Increment 151 — available scene provenance and bounded vote feasibility

Review: [PR #154](https://github.com/golamrabbi3/pacelens/pull/154) (draft), stacked on [PR #153](https://github.com/golamrabbi3/pacelens/pull/153).

- [x] Inspect native-preview Dart scene patch grid, search radius, distributed vote threshold, offset accumulator, immutable evidence plan and sorted track. Check available reported reference patch count (6–16), potential searchable capacity and quadrant coverage, null worst time for zero changed patches, and exact first non-calibration comparison key for coherent zero shifts. Partial provenance rejects; all-absent legacy fields explicitly unchecked. Withheld rate behavior unchanged.
- [x] Five synthetic regression scenarios confirmed failing against baseline; targeted 47/47 passed, full Python suite 240 tests (239 passed, one skipped; baseline 235). Python 3.9 grammar and staged whitespace passed. Production functions reviewed for <=13 implementation lines; contiguous multi-case test fixture/assertion exceptions retained for clarity.
- [ ] Flutter analyze/test/debug APK and Dart format attempted: SDK absent. Report consistency does not establish actual texture, optical scene motion, target identity or physical speed. Independent decoded scene evidence, native device timing/decoder association, specialized tracking and confidence, physical references, performance and release QA remain outstanding.

No native/Flutter changes, merges, publishing or main modification. Continue from this branch.


## Increment 152 — local digest-matched scene pixel reproduction

Review: [PR #155](https://github.com/golamrabbi3/pacelens/pull/155) (draft), stacked on [PR #154](https://github.com/golamrabbi3/pacelens/pull/154).

- [x] Inspect actual Dart luma, textured patch, translation, offset accumulator and scene comparison contracts; add bounded local FFmpeg/Python CLI for available reports and separately collected exact native upright preview PNGs. Checks SHA-256, PTS/key, dimensions, opacity and 64 unique preview budget, then computes luma, exact centred patch arithmetic, reference texture, changed counts, coherent shift and first-maximum timing semantics. No fabricated comparisons for insufficient texture; no image collection retained. Explicit agreement/disagreement; exact integer versus Dart floating-point thresholds may differ at boundaries.
- [x] Nine synthetic tests including real FFmpeg PNG decode, translated and textureless pixels, tampered/missing/transparent PNGs, provenance and capacity. Targeted 9/9 passed; full suite 249 tests (248 passed, one skipped; baseline 240). Python 3.9 grammar and staged whitespace passed. Production functions reviewed for <=13 implementation lines; contiguous fixture/test assertions retained for readability.
- [ ] Flutter analyze/test/debug APK and Dart format attempted: SDK unavailable. Native app does not yet export the exact preview PNG collection automatically. Safe debug export, independent source video association, real native sensor/device timing, specialized identity/confidence accuracy, physical reference speed, resource profiling and platform release QA remain outstanding. Supplied PNG digest agreement is not source authentication or physical validation.

No merges, publishing or main modification. Continue from this branch.


## Increment 153 — private exact preview PNG bundle staging backend

Review: [PR #156](https://github.com/golamrabbi3/pacelens/pull/156) (draft), stacked on [PR #155](https://github.com/golamrabbi3/pacelens/pull/155).

- [x] Debug-only second pass for a previously matched evidence plan: stamped source and exact native PTS/digest/raster identity, <=64 unique previews, existing session busy gate, awaited sequential immutable PNG sink and source stamp checks before/after write. Interruption, mismatch and sink failure release the preview/busy gate; caller must discard partial writes.
- [x] Private temporary-directory staging service using the same capture path, checks ordered frame identity, writes bounded timestamp-named PNG and paired JSON only after complete pass, deletes incomplete directory on normal exception/cancellation. No user-facing transfer action or cache-root choice yet; process-kill cleanup remains future work.
- [x] Seven Dart regression scenarios added; Flutter analyze/test/debug APK and Dart format attempted but SDK absent, thus Dart tests/build unverified. Unchanged host suite passed 249 tests (248 passed, one skipped); staged whitespace passed. Production methods reviewed for <=13 implementation lines; contiguous fixture/assertion test exceptions for readability.
- [ ] Wire explicit debug-only consent and current-snapshot controller guard, app-private cache parent, local transfer/cleanup and recovery; then verify on physical device. Native sensor timing, independent decoded/source correspondence, specialized tracking/confidence, calibrated reference speed, performance and production release QA remain outstanding.

No merges, publishing or main modifications. Continue from this branch.


## Increment 154 — explicit debug private preview staging controls

Review: [PR #157](https://github.com/golamrabbi3/pacelens/pull/157) (draft), stacked on [PR #156](https://github.com/golamrabbi3/pacelens/pull/156).

- [x] Inspect review controller/panel lifecycle, existing debug export guard, path provider and exact PNG staging backend. Add explicit mobile debug action for a matched current stamped plan with native time evidence and <=64 unique previews. Private temporary cache via existing path_provider, one bundle per review, guard before/during/after staging, cancel via existing lifecycle cancel, block competing report/recheck/close while busy. Display path only for current completed bundle; explicit deletion and best-effort cleanup on disposal. User must manually retrieve via debugging tools; no system picker/share or network transfer. Withheld rates remain withheld.
- [x] Three controller and one widget test scenarios plus unstamped gate assertion added; Flutter analyze/test/debug APK and Dart format attempted but SDK absent, therefore Dart tests/build/UI unverified. Existing host suite 249 tests (248 passed, one skipped); staged whitespace passed. Production methods reviewed for <=13 implementation lines excluding declarative widget trees; contiguous test fixtures/assertions retained for readability.
- [ ] Bounded user-controlled document-picker/transfer, cache recovery after process kill/deletion failure, SDK/device tests and real native source/scene/timing, specialized identity/confidence, calibrated physical reference speed, performance and release readiness remain outstanding.

No merges, publishing or main modification. Continue from this branch.


## Increment 155 — bounded private preview archive and strict local reader

Review: [PR #158](https://github.com/golamrabbi3/pacelens/pull/158) (draft), stacked on [PR #157](https://github.com/golamrabbi3/pacelens/pull/157).

- [x] Inspect current staging controller and platform picker contracts. Add private uncompressed regular-file USTAR backend (fixed report/PNG names, no new dependencies or extensions), validate exact staged report, actual PNG digests, regular files and bounded reads. One file at a time; fresh transfer subdirectory and normal failure cleanup. Archive header uses deterministic zero metadata time, not invented observation timing.
- [x] Strict local host reader validates raw bounded USTAR headers, member size/count/order/name, no links or traversal, padding and terminator, exact identity set before pixel reproduction. Four synthetic host regressions including actual FFmpeg PNG decode passed; full suite 253 tests (252 passed, one skipped), Python 3.9 grammar/staged whitespace passed. Host fixtures produced independently with Python, not Dart. Two Dart archive tests added but SDK absent: analyze/test/debug APK/format attempted and unavailable. Production methods reviewed for <=13 implementation lines; contiguous test fixtures/assertion exceptions for clarity.
- [ ] Wire explicit native picker transfer and archive ownership/lease cleanup, abandoned cache recovery. Actual Dart/platform/device checks, independent source/scene and sensor timing, specialized tracking/confidence, calibrated reference speed, performance and release QA remain outstanding. No automatic transfer or physical validation.

No merges, publishing or main modification. Continue from this branch.


## Increment 156 — Android bounded preview archive transport
- Draft [PR #159](https://github.com/golamrabbi3/pacelens/pull/159), stacked on [#158](https://github.com/golamrabbi3/pacelens/pull/158). No merges; main untouched.
- [x] Debug-only Android document endpoint; exact private cache layout, bounded regular-file admission, descriptor pinned across picker/worker lifetime, URI-only Dart channel, shared fixed-buffer exact copy.
- [x] Added native admission/descriptor tests and Dart channel/cancellation/platform tests.
- [x] Staged diff whitespace check passed; remote implementation commit verified as one commit with exactly eight changed paths. Dart format, Flutter analyze/test/debug APK build and Gradle unavailable (commands not found). Kotlin tests not executed; host suite not rerun for this native/Dart-only change. No physical validation.
- [ ] Connect explicit debug staging controller and consent UI to archive endpoint; gate current snapshot, clean transfer artifacts on success/cancel/failure, implement iOS and abandoned cache recovery. Verify native builds, actual document providers, independent decoder correspondence and device/reference measurements. Archive transfer is not yet user-accessible.


## Increment 157 — explicit Android debug preview archive save
- Draft [PR #160](https://github.com/golamrabbi3/pacelens/pull/160), stacked on [#159](https://github.com/golamrabbi3/pacelens/pull/159). No merges; main untouched.
- [x] Current matched staged review can explicitly request Android local document save, with sensitive-content and destination-sync disclosure. Revalidate source stamp immediately before native handoff; block stale reviews and unsupported iOS. Archive is kept through native response; preparation cancellation is gated separately from native picker cancellation. Transfer cleanup attempted on all normal terminal paths; failure requires deleting staged bundle before retry. Original PNG bundle retained for explicit deletion or review-close cleanup.
- [x] Added regression scenarios for acknowledgement, failure, cancellation before handoff, revalidation after source change, stale review, unsupported iOS and widget action visibility. Test fixture callbacks exceed 13 implementation lines where contiguous assertions/setup are clearer; production functions remain bounded.
- [x] Staged whitespace check passed; seven implementation paths verified against remote parent. Dart format, Flutter analyze/test/debug APK build attempted, missing executables; tests and native UI not executed. Host suite not rerun for Dart-only changes. No physical or device validation.
- [ ] Implement iOS debug archive transfer and process-death cache recovery; validate Flutter/native builds, actual document providers, independent decoded/source correspondence, tracking/sensor accuracy and calibrated physical reference speed before release. No automated transfer or publishing.


## Increment 158 — bounded iOS debug preview archive document transfer
- Draft [PR #161](https://github.com/golamrabbi3/pacelens/pull/161), stacked on [#160](https://github.com/golamrabbi3/pacelens/pull/160). No merges; main untouched.
- [x] iOS debug-only method admits exact private cache path layout and bounded regular file, rejects foreign/symlink source, copies with shared 64 KiB exact stream on serial background queue to independently owned temporary directory. Original staged evidence remains Dart-owned. Shared native file request holds picker/cleanup lifetime through scene disconnect and engine detach; archive-specific failures cannot report success. User-selected copy only; existing consent and lifecycle gates preserved.
- [x] Added XCTest exact-copy/cleanup, foreign/empty/oversized/symlink cases and updated Dart URI/capability/widget tests for both mobile platforms. Longer contiguous test setups/assertions and existing shared streaming-loop extraction retained for clarity.
- [x] Staged whitespace check passed; exact twelve-path implementation commit verified, Xcode source registry references checked structurally (not parsed by Xcode). Flutter analyze/test/iOS build/Dart formatting/Xcode/Swift attempted but executables unavailable; tests/build/provider behavior unverified. Host suite not rerun for native/Dart-only changes. No physical validation.
- [ ] Implement process-death/abandoned preview cache recovery on both platforms, including independent iOS native copy; validate real native builds and document providers, independent source/scene correspondence, tracking/sensor accuracy and calibrated physical reference speed before release. Keep all stacked PRs unmerged.


## Increment 159 — Android abandoned preview cache recovery
- Draft [PR #162](https://github.com/golamrabbi3/pacelens/pull/162), stacked on [#161](https://github.com/golamrabbi3/pacelens/pull/161). No merges; main untouched.
- [x] Real debug Android staging requires positive native recovery acknowledgement. First process-wide recovery runs off UI; subsequent activity/engine requests retain the gate rather than deleting live staging. Only recognized private bundle/transfer names and regular report/timestamp PNG/TAR children are eligible. Validate each candidate before nonrecursive deletion; unknown entries/symlinks/failures block staging and can be retried. Lazy recovery on next staging request, not app-launch cleanup. Custom injected test cache remains separate.
- [x] Added JVM partial orphan, live-stage preservation, unexpected entry retry and symlink tests plus Dart affirmative/missing/negative acknowledgement regression. Contiguous test setup/assertions may exceed 13 lines; production implementation functions kept small.
- [x] Staged whitespace passed, remote commit exact nine paths verified. Dart format, Flutter analyze/test/debug APK build, Gradle/Kotlin commands attempted but absent. Tests/build/cache behavior not executed; host suite unchanged and not rerun. No device/physical validation.
- [ ] Equivalent iOS recovery for Dart cache bundles and independent native picker copies; validate real platform cache layouts and lifecycle/provider behavior. Independent decoder correspondence, sensor timing, tracking and calibrated reference speed, performance and release QA remain outstanding. Keep stack unmerged.


## Increment 160 — iOS abandoned preview cache recovery
- Draft [PR #163](https://github.com/golamrabbi3/pacelens/pull/163), stacked on [#162](https://github.com/golamrabbi3/pacelens/pull/162). No merges; main untouched.
- [x] Both mobile real debug staging paths require native recovery acknowledgement. iOS serial worker scans canonical app cache and temporary roots once per process, under a shared lock; validates exact Dart preview/transfer and independent UUID-native TAR-copy layout before nonrecursive unlink/rmdir. Unknown entries/symlinks block staging; native picker release uses the same restricted cleanup. Detached engine reply is dropped while worker retains busy slot. Lazy next-staging recovery, not startup cleanup.
- [x] Added XCTest orphan/live-process/symlink/unexpected-entry/retry tests plus iOS Dart channel acknowledgement/failure tests. Longer contiguous test setups/assertions retained for clarity.
- [x] Staged whitespace and nine implementation paths verified against remote parent; new Xcode registry references structurally checked. Dart format, Flutter analyze/test/iOS build, Xcode and Swift attempted but executables absent. Tests/build/cache/provider behavior not executed. Host suite unchanged and not rerun; no physical validation.
- [ ] Actual Flutter/native platform builds and cache/lifecycle/document provider tests; independent native-frame/source correspondence, sensor timing, specialized tracking/confidence, calibrated reference speed, performance and production release QA. Continue verified host-side evidence where safe; do not claim release readiness or physical accuracy without device/reference data. Keep stack unmerged.


## Increment 161 — independent archive/source luma comparison
- Draft [PR #164](https://github.com/golamrabbi3/pacelens/pull/164), stacked on [#163](https://github.com/golamrabbi3/pacelens/pull/163). No merges; main untouched.
- [x] Local host verifier uses bounded private archive extraction, exact identities/digest, one bounded clip snapshot, actual independent rational PTS and selected 8-bit yuv420p Y plane. Shared calibration crop/sample/rotation grid applied as a hypothesis to all reported previews, per-frame exact/different pixel counts and descriptive luma differences; missing/ambiguous PTS and raster mismatch explicit. Withheld-rate archives can be inspected, without asserting rate validity. No tolerance, native range conversion or frame identity/physical claims.
- [x] Synthetic H264 actual FFmpeg regression passed: two frame luma matches and digest-consistent altered preview disagreement. Full Python suite 254 tests (253 passed, one skipped); Python 3.9 grammar and staged whitespace passed. Seven implementation paths verified remotely. Larger contiguous fixture/assertions documented exception. Flutter/Dart/native SDKs absent, mobile tests/build not executed; no device/reference evidence.
- [ ] Extend per-frame geometry evidence and source comparison regression for rotation/crop/scale, collect real paired device archives and clips and independently validate native source correspondence/decoder range, sensor timing/tracking/calibrated physical speed, performance and production readiness. Keep stack unmerged.


## Increment 162 — per-frame preview geometry (2026-12-30)

- [x] [Draft PR #165](https://github.com/golamrabbi3/pacelens/pull/165), stacked on [#164](https://github.com/golamrabbi3/pacelens/pull/164): accepted-point size/geometry export; independent archive luma comparison with per-frame mapping, explicit legacy hypotheses, null geometry withholding, duplicate/partial evidence rejection, one-grid cache.
- [x] Host verification: 6 targeted tests passed; full suite 259 tests (258 passed, 1 skipped); Python 3.9 grammar and diff whitespace passed. Synthetic H264 fixture tests actual decoded rotated/cropped luma; no device/physical evidence. Existing extended integration callbacks and fixture assembly are documented test-only length exceptions.
- [ ] Flutter analyze/tests/build and native SDK verification: unavailable locally (Flutter, Dart, Gradle, Kotlin, Swift absent); PR remains draft. No app publication or merge.
- [ ] Next: verify per-frame geometry consistency in independent scene/rate/timestamp checks, downsample and decoder range comparisons, actual mobile archives and source clips, native timing, independent target/identity/confidence labels, physical reference speeds, all platform builds and release QA. Existing compatible-raster gate remains unchanged; no mixed-grid speed support or source authentication claimed.


## Increment 163 — compatible preview geometry gate (2026-12-30)

- [x] [Draft PR #166](https://github.com/golamrabbi3/pacelens/pull/166) stacked on [#165](https://github.com/golamrabbi3/pacelens/pull/165). Shared per-point geometry consistency gate for local rate, scene, PTS and target-label diagnostics. Validate reported raster dimensions, kind, crop, sampling, rotation and separate normalized aspect fields against the calibration plan, surface full/partial/legacy/unmapped evidence, reject partial field pairs and incompatible mappings. Independent source luma comparison remains descriptive per-grid, not mixed-grid eligibility.
- [x] Eight synthetic regressions; 91 targeted tests passed; full host suite 267 tests (266 passed, 1 skipped). Python 3.9 grammar and staged whitespace passed; eleven changed implementation/documentation paths verified against exact predecessor. Existing longer label orchestration is a documented exception (ordered input gates and diagnostic dispatch). No actual device/physical observations.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift executables absent: analyze/tests/platform build not executed. Draft only; no merges, no main changes, no app publication.
- [ ] Next: downsample/additional rotation and decoder range comparison tests; actual native source/preview archives and sensor timing, independent identity/target/confidence labels and physical reference speeds, mobile platform builds and performance/release QA.


## Increment 164 — raw source luma integrity and range (2026-12-30)

- [x] [Draft PR #167](https://github.com/golamrabbi3/pacelens/pull/167) stacked on [#166](https://github.com/golamrabbi3/pacelens/pull/166). Check extracted bytes against actual selected decoded Y-plane showinfo Adler-32, support bounded 8-bit yuv420p/yuvj420p with no normalization, disclose format and reported range (unknown/absent preserved) and signed preview-minus-source luma bias. Missing/ambiguous checksum or unsupported format fail closed. Checksum is not authentication.
- [x] Synthetic lossless full-range H264 from known raw Y samples; actual selected frames at 960×540 with independent 180° and 270° crop/decimation PNGs reproduced exactly. Checksum corruption/unsupported and ambiguous logs rejected. 9 targeted tests passed; full host suite 270 tests (269 passed, 1 skipped). Python 3.9 grammar and staged whitespace passed. Four implementation paths verified against exact predecessor. Longer test fixture assembly documented exception.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift unavailable, no analyze/tests/native build or physical reference/device validation. Draft only. No merges, no main changes, no app publication.
- [ ] Next: actual mobile source/preview archives and native output range evidence (iOS requests video range, Android range must not be guessed), sensor timing, independent target/identity/confidence labels and physical reference speeds, all platform builds and performance/release QA. Do not treat raw byte equality as decoder identity or physical accuracy.


## Increment 165 — native decoder range evidence (2026-12-30)

- [x] [Draft PR #168](https://github.com/golamrabbi3/pacelens/pull/168) stacked on [#167](https://github.com/golamrabbi3/pacelens/pull/167). Android reads selected output MediaFormat range once, preserving unknown rather than claiming the display fallback. iOS mapped path checks actual video-range pixel buffer and reports limited. Dart typed geometry identity/report retains range and legacy null; incompatible/impossible metadata rejected. Host per-frame gate and range metadata comparison distinguish true reports from legacy hypotheses. Android PNG is RGB-rendered from YUV, so comparison to raw Y is explicitly RGB-derived; iOS grayscale PNG is likewise not raw-native authentication. No normalization or accuracy claim.
- [x] 63 targeted host tests passed before final legacy-provenance assertion; final full Python suite 272 tests (271 passed, 1 skipped); Python 3.9 grammar and staged whitespace passed. Thirteen implementation/documentation paths verified against exact predecessor. Existing encode cleanup and declarative native payload length exceptions documented. Native/Dart tests added but not executed.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift absent; no mobile build/test or physical device/reference validation. Draft only. No merges, main changes or publication.
- [ ] Next: capture renderer matrix and fallback separately from decoder metadata, independently reproduce Android YUV→RGB/chroma/range/rounding where supported, collect actual device archives/source clips and sensor timing, target/identity/confidence labels and physical reference speeds; platform builds, performance and release QA.


## Increment 166 — Android renderer color evidence (2026-12-30)

- [x] [Draft PR #169](https://github.com/golamrabbi3/pacelens/pull/169) stacked on [#168](https://github.com/golamrabbi3/pacelens/pull/168). Preserve original RGB rendering while separately reporting effective BT.601/709/2020 matrix, recognized-standard versus fallback selection, and full/limited range. Typed Dart identity/export and host same-raster validation reject impossible or conflicting metadata; legacy absent evidence is not inferred. Source diagnostic exposes only explicitly reported renderer evidence. No independent RGB reproduction yet.
- [x] Full host suite: 274 tests (273 passed, 1 skipped); Python 3.9 grammar and staged whitespace passed. Eleven implementation/documentation paths verified against exact predecessor. Existing declarative maps and bitmap cleanup encoder line-limit exceptions retained. Kotlin and Dart regressions added but unexecuted.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift unavailable; no mobile builds, tests or physical/device validation. Draft only; no merges, main changes or publication.
- [ ] Next: checksum-verified independent chroma extraction and bounded RGB reconstruction/comparison, real device preview/source archives and sensor timing, independent target/identity/confidence labels and physical reference speeds, platform builds and performance/release QA.


## Increment 167 — independently reproduced Android renderer RGB (2026-12-30)

- [x] [Draft PR #170](https://github.com/golamrabbi3/pacelens/pull/170) stacked on [#169](https://github.com/golamrabbi3/pacelens/pull/169). Explicit renderer evidence enables single-frame bounded planar 8-bit YUV decode with automatic pixel conversion disabled, exact rational PTS/raster and all three independent showinfo plane checksums. Compare reported renderer matrix/range and absolute coded chroma bins, RGB rounding/clamping against digest-matched PNG. Legacy points retain luma-only path; RGB metrics are separate, existing luma status and CLI exit behavior unchanged. Host decoded samples are a hypothesis, not native decoder identity or physical proof.
- [x] Synthetic lossless full/limited-range colored H264, odd rotated crop and one-pixel alteration, odd-dimension plane sizes, corruption of each plane, unsupported/ambiguous evidence. Four targeted tests passed; final full suite 278 tests (277 passed, 1 skipped); Python 3.9 grammar and staged whitespace passed. Eight paths checked against exact predecessor. Existing archive orchestration, combined checksum parsing, fixture assembly and integration test setup/assertions are documented line-limit exceptions.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift absent; mobile build/test and actual device/reference validation remain unverified. Draft only; no merge, main changes or publication.
- [ ] Next: BT.2020 and decimation coverage, clear RGB-vs-luma aggregate/CLI reporting, real native archives and sensor timestamps, independent target/identity/confidence labels and physical reference speeds, platform builds/performance/release QA.


## Increment 168 — renderer RGB coverage and explicit exit criterion (2026-12-30)

- [x] [Draft PR #171](https://github.com/golamrabbi3/pacelens/pull/171) stacked on [#170](https://github.com/golamrabbi3/pacelens/pull/170). Renderer RGB summary reports selected/reported/compared/exact/disagreeing/uncompared counts, distinguishing missing and partial evidence. New opt-in `--comparison rgb` insists on exact RGB agreement for every selected frame; default luma status and exit semantics remain unchanged. Both diagnostics always reported. No accuracy or authentication claim.
- [x] Synthetic independent BT.2020 limited-range H264 palette with 270-degree odd crop/decimation and two-axis chroma confirms exact RGB despite luma disagreement. Initial fixture detected FFmpeg color-standard conversion; fixed by declaring BT.2020 on both input and output. RGB CLI disagreement/legacy/partial cases covered. Twenty targeted tests passed; final full suite 283 tests (282 passed, 1 skipped); Python 3.9 grammar and staged whitespace passed. Six implementation/documentation paths verified against exact predecessor. Existing archive orchestration and fixture/assertion assembly remain documented line-limit exceptions.
- [ ] Mobile SDKs unavailable: no Flutter analyze/tests/build or device/reference verification. Draft only; no merges, main changes or publication.
- [ ] Next: actual device archives and sensor timestamp evidence, independent target/identity/confidence labels, reference speed data, native platform builds and performance/release QA. Continue independently implementable timing/tracking/reliability work without claiming physical validation.


## Increment 169 — reciprocal tracking review admission (2026-12-30)

- [x] [Draft PR #172](https://github.com/golamrabbi3/pacelens/pull/172) stacked on [#171](https://github.com/golamrabbi3/pacelens/pull/171). Fix saved review evidence admitting finite but unsuccessful scores or over-limit exact native gaps. Share Dart reciprocal success constants with the actual tracker, preserving its algorithm/thresholds. Require successful scores and exact positive <=100 ms gap for appearance-review attachment; ordinary manual annotations unchanged. Independent host parsers enforce the same successful-score contract for saved, proposed and movement-vetoed matches, and validate optional decoder/renderer metadata in attempt geometry. No classifier, calibrated confidence or identity guarantee.
- [x] 42 targeted host tests passed before final valid-renderer regression; final full suite 287 tests (286 passed, 1 skipped). Python 3.9 grammar and staged whitespace passed. Eleven implementation/documentation paths verified against exact predecessor. Dart tests cover inclusive thresholds, weak finite evidence and rounded-key/exact-gap distinction but were not executed. Declarative test fixture expressions/registration remain documented length exceptions.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift unavailable: no analyze/test/build or device/reference validation. Draft only; no merges, main changes or publication.
- [ ] Next: independently labelled actual native previews, timing and physical reference data; further shared automatic/seeded tracking continuity and calibrated confidence, native/platform build and performance/release QA, without unverified specialist recognition or physical accuracy claims.


## Increment 170 — independent reciprocal patch replay (draft)

- PR [#173](https://github.com/golamrabbi3/pacelens/pull/173), stacked on [#172](https://github.com/golamrabbi3/pacelens/pull/172); no merge/main changes.
- [x] Host-only bounded 9×9 luma NCC, row-major peak choice, separated alternative, edge rejection, reverse match and residual gate. Four synthetic regression tests passed; Python 3.9 syntax check passed.
- [x] Full host suite rerun after restoring the SHA-verified fixture generator: 291 tests, 290 passed, 1 skipped (51.702 s); staged whitespace check passed. Initial incomplete mirror run superseded.
- [ ] Flutter analyze/test/build and native compilation unavailable in this environment.
- [ ] Wire core to verified archive review identities, geometry and native timestamps; compare actual proposal and score evidence only where both digest-matched PNGs exist. No runtime behavior change or physical validation; remaining native capture, accuracy, specialist modes and release gates remain open.


## Increment 171 — archived reciprocal proposal replay (draft)

- PR [#174](https://github.com/golamrabbi3/pacelens/pull/174), stacked on [#173](https://github.com/golamrabbi3/pacelens/pull/173); no merge/main changes.
- [x] Local archive replay of historical seed coordinates and original proposed centre, requiring exact rational PTS/digest pair membership, reported compatible raster metadata, actual opaque digest-matched PNGs and successful reciprocal patch evidence. Compare five scores with absolute 1e-9 arithmetic tolerance. Explicit unavailable/conflicting/disagreement statuses; never substitute accepted human correction or calibration geometry for omitted point geometry. Legacy/no-review status distinct; exit 0 only for nonempty fully reproduced saved reviews.
- [x] Nine synthetic integration regressions passed; full host suite 300 tests (299 passed, 1 skipped, 45.454 s). Python 3.9 grammar and staged whitespace checks passed. Function line check passed; declarative test fixture map is not a runtime exception. SDK unavailable: Flutter analyze/test/build and native compilation not executed.
- [ ] Replay is limited to saved reviews whose exact pair exists in the current archive, not all attempted suggestions; unused PNGs are not verified by this command. Exact reported frame PTS and digest do not establish independently decoded adjacency, source-video authentication, device correctness, tracking identity, confidence or physical accuracy.
- [ ] Next: gather actual device archives and independent reference clips/labels; improve bounded archival coverage for historical/unaccepted attempts without implying full capture, evaluate shared continuity and specialist tracking, native timing, calibrated speed, release/performance QA. No production speed/history eligibility or physical validation claim.


## Increment 172 — saved reciprocal review raster provenance (draft)

- PR [#175](https://github.com/golamrabbi3/pacelens/pull/175), stacked on [#174](https://github.com/golamrabbi3/pacelens/pull/174); no merges/main changes.
- [x] Draft Dart saved review seed/target identities now report own preview dimensions and geometry including explicit null. Both local archive and label readers validate same-raster pair evidence and geometry-aware recheck membership, beyond exact native PTS and digest. Legacy nested rows retain earlier key-only interpretation. Label output distinguishes reported compatible geometry, legacy calibration hypothesis and different historical raster; different raster withholds coded errors, not guessed remapping. Archive never replays a geometry-excluded pair.
- [x] 31 targeted host tests passed (five new regressions); full host suite 305 tests (304 passed, 1 skipped, 47.587 s); Python 3.9 grammar and staged whitespace passed. Dart serialization assertions added but unexecuted. Length exceptions: existing declarative Dart report map/test registration and host appearance_sample result map; parse_rows retains 14 lines of linear schema/admission checks in one boundary rather than adding an artificial wrapper.
- [ ] Flutter/Dart/Gradle/Kotlin/Swift unavailable; no mobile analysis/tests/build, actual archive/device validation, physical reference speed or independently labelled identity data. No change to tracking or calibrated-speed eligibility.
- [ ] Next: explicitly consented bounded archival of eligible historical/unaccepted attempt pairs, exact frame retrieval and independent source/target validation, shared tracking/continuity and specialist profiles, native capture timing, release/performance QA. Do not infer missing evidence or physical accuracy.


## Increment 173 — optional appearance-only archive members (draft)

- PR [#176](https://github.com/golamrabbi3/pacelens/pull/176), stacked on [#175](https://github.com/golamrabbi3/pacelens/pull/175); no merges/main changes.
- [x] Host archive reader accepts optional archiveAppearanceFrames manifest within existing 64-PNG total limit; unique rounded filenames, exact rational PTS/digest, explicit compatible raster, and full eligible saved-review pair are required for each extra member. Missing, orphaned, duplicate and over-budget members reject. Appearance replay can read digest-verified extra historical seed/target PNGs without changing measurement recheck flags/count. Scene/rate/source diagnostics retain existing measurement scope; unused extras not independently decoded by those tools.
- [x] 18 targeted host tests passed; full suite 308 tests (307 passed, 1 skipped, 54.039 s); Python 3.9 grammar and staged whitespace checks passed. Explicit length exceptions: linear optional member admission loop keeps related budget/identity checks together; existing archive and appearance result assembly remain declarative/orchestration exceptions.
- [ ] Mobile producer not connected: implement deterministic atomic pair selection under same total budget, explicit separate debug consent, exact native sequential retrieval with current-snapshot/source/cancellation fences, manifest serialization and archive transfer. Flutter/native SDK unavailable; no analyze/test/build or real device/reference validation.
- [ ] Collect actual independent source and target annotations, evaluate native timing, object identity, calibrated physical speed and shared specialist tracking; complete platform/performance/release QA. No supported-mode or physical accuracy claim.

## Increment 174 — bounded planned appearance archive membership (draft)

- PR [#177](https://github.com/golamrabbi3/pacelens/pull/177), stacked on [#176](https://github.com/golamrabbi3/pacelens/pull/176); no merges/main changes.
- [x] Immutable Dart archive selection preserves mandatory evidence order, defaults to no extras, and selects complete saved-review pairs deterministically with compatible native timing/raster and timestamp conflict rejection within 64 total frames. Skips entire over-budget pairs; may admit a later pair that fits. Planned membership is not successful retrieval and does not change measurement evidence.
- [x] Three synthetic Dart regressions added covering opt-in, budget, immutable ordering and historical/uncertain pairs. Changed source whitespace checked; host code unchanged, previous #176 suite (308 tests, 307 passed, one skipped) not rerun. Flutter/Dart/native SDK unavailable; regressions, analysis and builds not executed.
- [ ] Next: wire separate consent, source-fenced exact sequential capture, manifest serialization only after successful capture, staging/archive transfer and lifecycle regression tests. Gather actual device/reference archives; shared specialist tracking, continuity, calibrated speed, native timing and platform/performance/release validation remain open. No physical or supported-mode claim.

## Increment 175 — opt-in appearance archive staging and transfer (draft)

- PR [#178](https://github.com/golamrabbi3/pacelens/pull/178), stacked on [#177](https://github.com/golamrabbi3/pacelens/pull/177); no merges/main changes.
- [x] Separate debug consent action stages eligible extra review images using exact native identity, one awaited write at a time, current snapshot/source/cancellation fences and shared 64-PNG total budget. Manifest appears only after successful capture; archive transfer uses the retained selection, exact staged JSON and per-image digest. Measurement recheck and default JSON/bundle remain unchanged.
- [x] Two synthetic integration regressions added for expanded TAR membership and mismatch cleanup/default fallback. Source/test git diff --check passed; previous host suite not rerun (host code unchanged). Flutter/Dart/native SDK absent, tests/analyze/build/screenshots unverified. Length exceptions: report declarative assembly, existing TAR orchestration and lifecycle integration test callbacks.
- [ ] Verify mobile control/consent lifecycle on device, extra-frame source/label validation, native capture timing, shared identity continuity and specialist tracking, calibrated speed and release QA. No physical validation or supported-mode claim.

## Increment 176 — independent source comparison of extra review images (draft)

- PR [#179](https://github.com/golamrabbi3/pacelens/pull/179), stacked on [#178](https://github.com/golamrabbi3/pacelens/pull/178); no merges/main changes.
- [x] Host source comparator explicitly opts into extra archived review frames. Reuses exact rational PTS, digest, raster and checksum-verified source luma/RGB pipeline, sharing one source snapshot/timing index and one bounded offset cache. Separate appearanceComparison reports extra rows and RGB coverage; opt-in exit success requires nonempty extras and both scopes to match. Default measurement output semantics and recheck remain unchanged.
- [x] Five targeted synthetic tests passed (18.722 s); full host suite 313 tests (312 passed, 1 skipped, 92.396 s). Python 3.9 grammar and staged whitespace checks passed. Length exceptions: verify_source report assembly and synthetic fixture assembly retain related orchestration.
- [ ] Flutter/Dart/native SDK unavailable, no mobile tests/analyze/build or real-device/reference validation. Actual device consent/transfer and source/native timing, independent labels, identity continuity/specialist tracking, calibrated speed and release QA remain open. No source authentication or physical accuracy claim.

## Increment 177 — original saved seed label diagnostics (draft)

- PR [#180](https://github.com/golamrabbi3/pacelens/pull/180), stacked on [#179](https://github.com/golamrabbi3/pacelens/pull/179); no merges/main changes.
- [x] Host label diagnostics retain mapped original seed coordinates and accept exact historical labels only for referenced saved review seeds. Outside-window labels never change measurement coverage/localization. Per-row seed visibility/error and paired seed/proposal localization use the same adjacency, unique rounded key, conflicting digest and raster gates; missing/nonvisible labels withhold error, legacy hypotheses remain explicit.
- [x] Five new synthetic regressions passed; 54 targeted tests passed (5.479 s); full host suite 318 tests (317 passed, 1 skipped, 81.042 s). All host Python 3.9 grammar and staged whitespace passed. Existing compare_labels linear validation, appearance_sample/group and parse_review report assembly are documented line-limit exceptions.
- [ ] Flutter/Dart/native SDK unavailable, no mobile analyze/test/build or actual device/independent reference validation. Collect real paired labels, evaluate seed-to-target continuity, shared specialist tracking/confidence, native timing, calibrated speed and release QA. No source authentication, identity or physical accuracy claim.

## Increment 178 — independent paired displacement error (draft)

- PR [#181](https://github.com/golamrabbi3/pacelens/pull/181), stacked on [#180](https://github.com/golamrabbi3/pacelens/pull/180); no merges/main changes.
- [x] Shared signed coded-pixel displacement error (target error minus seed error) with exact rational interval, gated by both eligible endpoint labels. Saved review groups and retained attempt schemas keep proposed, accepted and available vetoed evidence separate; zero bias cancellation is not speed or identity validation. Existing localization and measurement coverage unchanged.
- [x] Six new synthetic regressions and 66 targeted tests passed (3.645 s); Python 3.9 grammar and staged whitespace passed. Initial full suite ran 324 tests (322 passed, 1 skipped, 1 error from missing schema-v3 humanDisposition in a newly added synthetic test fixture); corrected fixture passed all targeted tests. Full suite on final fixture not rerun within this run; rerun next. Length exceptions: existing declarative appearance-group and compare-attempt report assembly retain related orchestration.
- [ ] Flutter/Dart/native SDK unavailable; no mobile analyze/test/build or actual device/reference validation. Collect real paired labels, measure profile/outcome coverage and displacement errors, validate native timing, shared identity continuity/specialist tracking, calibrated physical speed and release readiness. No physical accuracy or supported-mode claim.

## Increment 179 — exact native-PTS independent label-frame export (draft)

- PR [#182](https://github.com/golamrabbi3/pacelens/pull/182), stacked on [#181](https://github.com/golamrabbi3/pacelens/pull/181); no merges/main changes.
- [x] Local host exporter supports up to four exact rational PTS requests, including sparse frames, independently resolves decoded ordinals, verifies actual decode PTS/raster, and retains existing memory/output/time bounds. Version-2 sparse bundle readers require strictly increasing ordinals and unique rounded keys in the entire reference for selected frames. Version-1 consecutive bundles remain supported. Duplicate/missing/colliding requests or raster change fail; selection order cannot affect manifest order.
- [x] Six new synthetic regressions, including actual VFR FFmpeg CLI export and PNG reproduction, passed. 12 targeted new/prior displacement tests passed (2.005 s); 27 related tests previously ran (26 passed, 1 skipped). Full final host suite 330 tests (329 passed, 1 skipped, 77.094 s), including the corrected #181 fixture; Python 3.9 grammar and staged whitespace passed. Existing bounded export and manifest orchestration retained.
- [ ] Flutter/Dart/native SDK unavailable; mobile analysis/tests/build and actual device/reference validation not performed. Collect real native archives and independent labels (prespecified sample selection for population claims); verify native capture cadence, shared identity continuity and specialized tracking, calibrated physical speed and release QA. Host decode is not native mobile decode or physical validation.

## Increment 180 — exact manual-review queue conflict feedback (draft)

- PR [#183](https://github.com/golamrabbi3/pacelens/pull/183), stacked on [#182](https://github.com/golamrabbi3/pacelens/pull/182); no merges/main changes.
- [x] Fixed a review-feedback inconsistency: rounded-key occupancy suppressed a queue candidate even when the saved native rational PTS was absent or different. Queue now explicitly exposes unique conflicts inside the window, including endpoints, separately from the bounded openable interior candidates. Panel lists count and first eight navigation keys, correction guidance, and does not claim an empty openable queue means all samples were reviewed. Exact equivalent rational values still match. No annotation or unresolved marker is silently replaced/deleted.
- [x] Three synthetic Dart domain regressions and one widget regression added for deduplication, rational equality, legacy/mismatch, explicit deletion reopening, boundary conflicts and blocked-queue feedback. Actual source contracts and staged whitespace checked; declarative widget/test registration exempt from function-length limit. Host code unchanged; previous #182 full suite (330 tests, 329 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable; Dart regressions, format/analyze/build and visible UI/device verification not executed. Verify recovery/reselection/replay on device, collect independently labelled native frames, validate native capture timing, shared identity continuity/specialist tracking, calibrated physical speed and release QA. No supported-mode or physical accuracy claim.

## Increment 181 — explicit exact unresolved-marker recovery (draft)

- PR [#184](https://github.com/golamrabbi3/pacelens/pull/184), stacked on [#183](https://github.com/golamrabbi3/pacelens/pull/183); no merges/main changes.
- [x] Added explicit user-triggered replacement of an unresolved marker at a same-rounded-key native PTS conflict after reopening the exact indexed preview. Shared track admission checks expected marker identity, exact current native index, compatible raster and absence of a saved point; controller additionally checks current import/calibration, screen checks current workflow/session/seek and no replay/verification. Rebind preserves unresolved status, window, point collection and capacity; same-native-time digest disagreement, conflicting points/calibration and stale contexts fail closed. No coordinate or speed inferred.
- [x] Five synthetic Dart domain/workflow regressions added for immutable replacement, subsequent acceptance, stale marker/import, missing rational index, incompatible raster, coexisting point and calibration conflict. Staged whitespace passed; existing declarative editor/test registration assembly exempt from line limit. Host code unchanged; #182 host suite (330 tests, 329 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable; format/analyze/test/build, visual/widget and physical/device validation remain unexecuted. Verify exact retrieval, user recovery and manual acceptance/replay on devices; collect independent labels, validate native cadence, shared identity continuity/specialist tracking, calibrated physical speed and release QA. No supported-mode or physical accuracy claim.

## Increment 182 — bounded Android finalized compressed sample PTS scan (draft)

- PR [#185](https://github.com/golamrabbi3/pacelens/pull/185), stacked on [#184](https://github.com/golamrabbi3/pacelens/pull/184); no merges/main changes.
- [x] Finalized owned Android recording now checks compressed sample PTS through extractor-reported end, not just two samples. Constant-memory accumulator validates each timestamp against container duration, requires at least two, caps 12,000 samples and checks an eight-second cooperative deadline before/after calls. Invalid or over-budget clips follow existing failed-finalization scratch cleanup. Native stop response adds distinct encodedSampleInspection count, min/max microsecond PTS and non-increasing extractor-order transitions (reordering is not automatically rejected or attributed to sensor loss).
- [x] Four Kotlin synthetic regressions added for reordered/equal PTS, late invalid/missing samples, exact count cap plus one, cooperative deadline including EOS. Staged whitespace passed; related native source and cleanup contracts reviewed. Existing declarative native payload map exempt from function-length limit. Host unchanged; #182 suite (330 tests, 329 passed, one skipped) not rerun.
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable; tests, analyze/build and actual native/device timing validation unexecuted. Next parse/display/export the new field backward compatibly in Dart, compare independent encoded packet/reference timing and native capture results, then verify decoded frames, calibrated speed, shared identity/specialist tracking and release QA. This is compressed extractor PTS evidence, not exact rational sensor, decoded frame, codec payload or physical validation. Cooperative deadline cannot interrupt a blocked native call.

## Increment 183 — typed Android compressed sample evidence (draft)

- PR [#186](https://github.com/golamrabbi3/pacelens/pull/186), stacked on [#185](https://github.com/golamrabbi3/pacelens/pull/185); no merges/main changes.
- [x] Optional typed Android stop-response evidence validates exact source, bounded integer count, PTS extrema within reported duration, transition counts and platform envelope. Legacy responses remain supported.
- [x] Separate debug display and optional decimal-string JSON section retain compressed PTS without inferring decoded or sensor FPS. Host comparator does not yet independently validate/compare the added section.
- [x] Seven focused Dart regression tests written for model, platform, report and widget; staged whitespace passed, base files and uploaded blobs hash-verified. Existing declarative constructor/report maps exempt from function length limit. Host unchanged; #182 suite (329 passed, one skipped) not rerun.
- [ ] Flutter/Dart/Gradle/Kotlin/native SDK unavailable; tests, analyze/build and device/reference timing unexecuted. Next validate the optional section in host tooling and compare against independent same-clip compressed packet PTS, keeping sensor and decoded timing separate. Continue device-backed decoding, manual calibration/replay, calibrated speed and shared identity/specialist tracking and release QA. No physical validation.

## Increment 184 — independent Android compressed packet summary (draft)

- PR [#187](https://github.com/golamrabbi3/pacelens/pull/187), stacked on [#186](https://github.com/golamrabbi3/pacelens/pull/186); no merges/main changes.
- [x] Host validates the optional Android compressed sample evidence and rejects invalid or mixed-platform input. Local verifier runs a second packet-only FFprobe pass on the same private snapshot with matched stream/time base and existing per-probe output/timeout limits. Compares packet count, extrema and non-increasing transitions in demux order without sorting or substituting DTS. Separate nested statuses cover missing reference, agreement, disagreement and fractional-microsecond quantization uncertainty; nearest-half-up is a reference hypothesis. Existing Android descriptive top-level status/exit 2 and decoded-reference gates remain; no extractor-order or sensor alignment assertion.
- [x] Seven new Python regressions passed, including actual local synthetic H.264 MP4; full host suite 337 tests (336 passed, one skipped, 58.523s). Staged whitespace and blob hashes verified.
- [ ] Flutter/Dart/Gradle/Kotlin/native SDK unavailable; analyze/tests/build and actual Android/iOS device/reference validation outstanding. Next obtain actual same-clip Android reports, verify extractor rounding/order and individual sample correspondence or explicitly withhold sensor reconciliation; continue real decoded frame, calibrated speed, manual correction/replay, shared identity/specialist tracking and release QA. No physical accuracy or supported-mode claim.

## Increment 185 — shared calibration arithmetic consistency (draft)

- PR [#188](https://github.com/golamrabbi3/pacelens/pull/188), stacked on [#187](https://github.com/golamrabbi3/pacelens/pull/187); no merges/main changes.
- [x] Shared calibrated trajectory and synthetic speed estimator already use the same admission predicate, which now checks finite distinct endpoints, positive finite scale/distance and agreement with ordered endpoint-derived scale/direction (1e-6 arithmetic tolerance), and finite confidence metadata in [0,1]. Reversed axes supported. Interactive calibration rejects nonfinite or degenerate raster dimensions; direct endpoint factory rejects underflowed/overflowed scale.
- [x] Six focused Dart regressions added for contradictory geometry, valid reverse axes, invalid raster, scalar extremes, and shared estimator/trajectory rejection; source contracts, staged whitespace and uploaded blob hashes verified. Existing declarative constructor/test assembly exempt from function length limit. Host unchanged; #187 suite (337 tests, 336 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable; regressions/analyze/build/device tests not executed. Verify actual mapped coordinates, physical calibration plane/known distance, real decoded frame review/replay, native timing, independent speed reference, shared specialist identity continuity and release QA. Arithmetic consistency is not physical validation.

## Increment 186 — retained trajectory timing gate (draft)

- PR [#189](https://github.com/golamrabbi3/pacelens/pull/189), stacked on [#188](https://github.com/golamrabbi3/pacelens/pull/188); no merges/main changes.
- [x] Recorded-style estimator rejects negative, end-or-later and duplicate presentation keys before observation filtering and fails nonpositive duration. Both fits are withheld if any retained adjacent gap exceeds the inclusive 100 ms review cap, including gaps introduced by interpolation exclusion/spatial outlier filtering. A single domain timing constant serves existing preview assistance and this fit gate; native rational-time matching is unchanged. Synthetic constant-rate clip duration now includes the last frame interval.
- [x] Five focused Dart regressions added for synthetic duration, out-of-range observations, exact/over cap, interpolation exclusion and outlier-induced gap. Source reviewed, staged whitespace and uploaded blob hashes checked. Existing declarative fixture/test assembly exempt from function length limit. Host unchanged; #187 suite (337 tests, 336 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable; regressions/analyze/build/device tests not executed. Recorded-style full result remains synthetic-only. Verify native timestamp/frame retrieval, real manual calibration/correction/replay, capture timing, independently measured distance/speed, shared specialist identity/continuity and release QA; no physical accuracy claims.

## Increment 187 — live-result retry identity (draft)

- [x] [PR #190](https://github.com/golamrabbi3/pacelens/pull/190), stacked on [#189](https://github.com/golamrabbi3/pacelens/pull/189): transactional immutable snapshot comparison; conflict preserves first record and disables futile retries.
- [x] Store and widget regression cases authored; whitespace check and Python SQLite SQL smoke passed (not Dart execution).
- [ ] Flutter analyze/test/build and Drift concurrency verification pending (SDK absent); native device/reference testing, real-frame calibration/tracking, sensor timing and release readiness remain. No main modifications or merges.

## Increment 188 — validated bounded live preview sampling (draft)

- [x] [PR #191](https://github.com/golamrabbi3/pacelens/pull/191), stacked on [#190](https://github.com/golamrabbi3/pacelens/pull/190): reusable stride-aware luma/BGRA sampler validates full active raster, rejects unsupported/malformed layouts rather than inventing zero pixels, bounds sampled axes to 320, and fences encoding changes. Preview arrival timing and motion centroid semantics are unchanged.
- [x] Six focused Dart regression cases authored; source contracts reviewed, staged whitespace and base/uploaded blob hashes checked. Declarative constructor arguments kept together. Host comparator unchanged; #187 host suite not rerun.
- [ ] Flutter/Dart/native SDK unavailable: format/analyze/test/build and native image layout, color range, orientation, cadence and UI verification pending. Real decoder/timestamp retrieval, calibrated manual replay, sensor timing, shared identity/specialist tracking, independent speed reference and release QA remain. No physical accuracy claims, main modifications or merges.

## Increment 189 — shared bounded motion regions and ambiguity veto (draft)

- [x] [PR #192](https://github.com/golamrabbi3/pacelens/pull/192), stacked on [#191](https://github.com/golamrabbi3/pacelens/pull/191): shared eight-connected scanner preserves imported candidate geometry/order/caps; live detector uses one Dart difference mask, no per-frame native matrices, shared bounded-grid validity, and rejects multiple qualifying regions instead of choosing largest. Existing no-observation path resets crossing. Compatibility alias retained; no dependency changes. This deliberately may reduce fast-object recall and does not establish identity.
- [x] Six live regressions and one imported diagonal/edge test authored; prior native-library-skipped live test no longer requires OpenCV. Staged whitespace and source/upload hashes checked. Host comparator unchanged; #187 host suite not rerun.
- [ ] Flutter/Dart/native SDK absent: format/analyze/test/build, performance, real motion/ghost rejection and device/reference verification pending. Continue decoded frame retrieval, physical calibration, exact correction/replay, native sensor timing, calibrated speed and shared specialist identity continuity/release QA. No main modifications, merges or physical accuracy claims.

## Increment 190 — typed live motion diagnostics (draft)

- [x] [PR #193](https://github.com/golamrabbi3/pacelens/pull/193), stacked on [#192](https://github.com/golamrabbi3/pacelens/pull/192): detailed tracker/pipeline outcomes distinguish priming, invalid input, discontinuity, absent/ambiguous region and detected motion; measured coverage for valid pairs only. Guide detector resets on rejected outcomes, surfaces actionable guidance and uses existing broad-scene gate even without a centroid. Screen clears the marker and preserves terminal processing failure rather than replacing it with waiting. Nullable API compatibility retained; no changed timing provenance.
- [x] Six focused synthetic Dart regressions authored; source contracts, staged whitespace and base/upload hashes checked. Declarative status switch and constructors retained. Host comparator unchanged; #187 host suite not rerun.
- [ ] Flutter/Dart/native SDK absent: format/analyze/test/build and UI/device validation pending. Verify detection/recall, native capture cadence/layout and exact decoded frames, physical calibration, manual correction/replay, independent speed reference, shared identity/specialist tracking and release QA. No main modifications, merges or physical claims.

## Increment 191 — live crossing arithmetic integrity (draft)

- [x] [PR #194](https://github.com/golamrabbi3/pacelens/pull/194), stacked on [#193](https://github.com/golamrabbi3/pacelens/pull/193): shared finite distance/time conversion, relative arithmetic rate consistency and exact integer elapsed bounds from bracket/count/max-gap evidence; completion, persistence and report share the predicate. No migration or record deletion/rewrite; contradictory existing rows fail the prior read-error path.
- [x] Ten Dart regressions authored for arithmetic, actual synthetic detector evidence and completion/store/export rejection. Independent Python enumeration of 62,400 synthetic gap/endpoint combinations passed (not Dart execution); staged whitespace and source/upload hashes checked. Declarative constructors retained. Host comparator unchanged; #187 full suite not rerun.
- [ ] Flutter/Dart/native SDK absent: format/analyze/test/build, database migration/device verification pending. Continue exact native frame/timing retrieval, real calibration/manual correction/replay, native sensor timing, shared identity/specialist tracking, independent physical speed reference and release QA. No main changes, merges or physical validation claims.

## Increment 192 — bounded still-preview container integrity (draft)

- [x] [PR #195](https://github.com/golamrabbi3/pacelens/pull/195), stacked on [#194](https://github.com/golamrabbi3/pacelens/pull/194): existing selected-frame admission rejects incomplete or animated PNG containers before identity creation, bounded by existing 2 MiB input cap; no extra image buffers or dependencies. Requires nonempty IDAT and terminal IEND, refuses impossible chunk lengths, duplicate IHDR, APNG chunks and trailing bytes. CRC, decompression and actual pixel decoding remain separate checks; timing semantics unchanged.
- [x] Six focused Dart regression cases authored; eight existing static fixture PNGs independently structurally checked in Python, staged whitespace and base/uploaded blob hashes verified. Host comparator unchanged; #187 host suite not rerun.
- [ ] Flutter/Dart/native SDK unavailable: format/analyze/test/build, native PNG compatibility and device verification pending. Continue exact real decoded frames and timing, calibration/manual correction/replay, native capture cadence, shared identity/specialist tracking, independent physical speed reference and release QA. No main changes, merges or physical validation claims.

## Increment 193 — exact offset quantization hypothesis (draft)

- [x] [PR #196](https://github.com/golamrabbi3/pacelens/pull/196), stacked on [#195](https://github.com/golamrabbi3/pacelens/pull/195): separate bounded host rational residual-spread comparison for complete equal-count Android result offsets and decoded PTS, under hypothetical shared nearest-tick phase. Below one reference tick is compatible, equality boundary-only, above incompatible. Exact status and descriptive Android exit 2 unchanged; no actual rounding, clock alignment or frame identity established.
- [x] Five new Python regressions and synthetic MP4 integration assertion; 68 targeted tests passed, 1,200 independent phase-grid checks passed; full host suite 342 tests (341 passed, one skipped, 49.584s). Staged whitespace and base/uploaded blob hashes verified.
- [ ] Flutter/Dart/native SDK unavailable; analyze/tests/build and real device/reference validation pending. Continue real decoding, manual calibration/correction/replay, native capture cadence, calibrated physical speed reference, shared specialist identity tracking and release QA. No main changes, merges or physical validation claims.

## Increment 194 — disposition-aware exact replay (draft)

- [x] [PR #197](https://github.com/golamrabbi3/pacelens/pull/197), stacked on [#196](https://github.com/golamrabbi3/pacelens/pull/196): exact review now includes uncertain and rejected saved samples rather than silently skipping them. Only accepted coordinates are shown as markers; all other dispositions pause paced review and require manual navigation/correction. An unresolved marker takes precedence at an overlapping time; no duplicates, inferred coordinates or extra decoded-image cache. Shared busy/invalidated session interrupts timer rather than stranding playback state.
- [x] Six new Dart core/widget regression cases authored, existing chronology and mismatch cases adjusted; source contracts, staged whitespace and base/uploaded blob hashes verified. Existing declarative widget and test trees retained. Host suite unchanged; #196 full suite (341 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK absent: format/analyze/test/build, actual UI screenshots, physical-device/imported-video checks pending. Continue exact real-frame retrieval, calibration/manual correction/replay, native sensor timing, independent physical speed, shared specialist identity continuity and release QA. No main changes, merges or physical validation claims.

## Increment 195 — experimental depth sample continuity (draft)

- [x] [PR #198](https://github.com/golamrabbi3/pacelens/pull/198), stacked on [#197](https://github.com/golamrabbi3/pacelens/pull/197): strict integral wire timestamps, normalized confidence, valid finite positions and normal tracking; rejected observations or invalid timing reset the baseline instead of allowing a subsequent estimate to bridge them. Shared finite distance/time rate conversion; confidence capped at the weaker endpoint. Native AR sampling remains unsupported, and this does not establish object identity or capture cadence.
- [x] Four synthetic Dart regressions authored; existing low-confidence and duplicate timestamp regression adjusted. Source contracts reviewed, staged whitespace and base/uploaded blob hashes verified. Declarative factory argument list retained as a documented function-length exception. Host comparator unchanged; #196 full suite (341 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable: formatting, analyze/test/build and native device/reference checks pending. Continue exact native decoded frames, real calibration/manual review and correction, capture sensor timing, shared tracking and specialist identity, independent physical speed reference and release QA. No main changes, merges, accuracy or supported-mode claims.

## Increment 196 — calibrated fit finite integrity (draft)

- [x] [PR #199](https://github.com/golamrabbi3/pacelens/pull/199), stacked on [#198](https://github.com/golamrabbi3/pacelens/pull/198): shared rounded/native elapsed-double validation rejects collapsed intervals; nonfinite regression slope is classified before residual arithmetic. Synthetic recorded-style estimator refuses invalid normalized confidence/motion thresholds and invalid observation confidence, converts numerical calibration failure to a failed result, and withholds both speed rates and range on conversion overflow. Existing typed timestamp failures remain. No imported physical/release speed path was enabled.
- [x] Six focused Dart regressions authored; independent Python binary64 boundary arithmetic confirmed elapsed collapse and finite-slope conversion overflow; staged whitespace and base/uploaded blob hashes checked. Existing declarative result constructor and test registration retained as function-length exceptions. Host comparator unchanged; #196 host suite (341 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable: format/analyze/test/build, actual native selected frame and timing, physical calibration/manual correction and replay, capture sensor timing, shared identity/specialist tracking, independent physical speed reference and release QA remain. No main changes, merges or physical validation claims.

## Increment 197 — joint compressed packet phase hypothesis (draft)

- [x] [PR #200](https://github.com/golamrabbi3/pacelens/pull/200), stacked on [#199](https://github.com/golamrabbi3/pacelens/pull/199): bounded host diagnostic tests all half-open intervals of a hypothetical shared floor(PTS_us + phase) quantizer jointly against Android compressed packet extrema and non-increasing transitions in FFprobe demux order. Exact Fraction event sweep handles simultaneous changes and updates only affected neighboring edges; no sorting of packet order or timestamp replacement. Equal packet counts required, prior nearest-half-up status and descriptive Android exit 2 unchanged. Compatibility assumes extractor order, not proof of rounding, identity or clock association.
- [x] Five new Python regressions including all 2,401 four-sample rational sequences checked against brute force and a synthetic H.264 integration assertion. All 73 targeted tests passed; full host suite 347 tests (346 passed, one skipped, 48.022s). Independent maximum-cap sweep: 12,000 samples / 12,001 intervals in 0.125s locally; not a device performance claim. Staged whitespace and base/uploaded blob hashes verified.
- [ ] Flutter/Dart/native SDK unavailable: analyze/tests/build and actual Android/iOS clip/report reference validation pending. Continue native selected-frame decoding/timing, physical calibration/manual correction/replay, capture sensor timing, shared identity/specialist tracking, independent physical speed reference and release QA. No main changes, merges or physical validation claims.

## Increment 198 — paced replay navigation fence (draft)

- [x] [PR #201](https://github.com/golamrabbi3/pacelens/pull/201), stacked on [#200](https://github.com/golamrabbi3/pacelens/pull/200): timer captures shared preview seek revision; any intervening seek (even a successfully reloaded identical frame) or invalid/nonexact preview prevents automatic advancement. Busy and invalidated previews are not represented as exact. No additional frame cache or original-speed playback.
- [x] Two focused widget regression scenarios authored for completed external same-frame and different-frame seeks. Source contracts, staged whitespace and base/uploaded blob hashes checked. Host suite unchanged; #200 full suite (346 passed, one skipped) not rerun.
- [ ] Flutter/Dart/native SDK unavailable: format/analyze/tests/build and native/device lifecycle validation pending. Continue real native selected-frame retrieval/timing, real calibration/manual correction/replay, capture sensor timing, shared specialist identity/confidence, independent physical speed reference and release QA. No main changes, merges or physical validation claims.

## Increment 199 — selected-preview microsecond phase hypothesis (draft)

- [x] [PR #202](https://github.com/golamrabbi3/pacelens/pull/202), stacked on [#201](https://github.com/golamrabbi3/pacelens/pull/201): bounded independent decoded-PTS comparison adds a separate shared floor(referencePTS_us + phase) diagnostic for distinct integral-microsecond calibration and accepted timestamps. Binary-search possible correspondence strictly within one microsecond; refuse absent or ambiguous matches and nonintegral observations. Intersect exact half-open intervals; no promotion of exact disagreement, no timestamp replacement or inference of actual platform quantization.
- [x] Five new Python regressions and strengthened exact case; 70 targeted tests passed and final comparator suite 16 passed. Independent brute-force lattice check: 840 cases passed. Full available host suite: 352 tests (351 passed, one Tk GUI test skipped without display; 42.034s); final strengthened assertion also verified separately. Staged whitespace and base/uploaded blob hashes checked.
- [ ] Flutter/Dart/native SDK unavailable: analyze/tests/build and physical-device/reference validation pending. Continue actual native selected-frame decoding/timing, real calibration/manual correction/replay, capture sensor cadence, shared identity/specialist tracking, independent physical speed reference and release QA. No main changes, merges or physical validation claims.

## Increment 200 — live motion source-grid coordinates (draft)

- [x] [PR #203](https://github.com/golamrabbi3/pacelens/pull/203), stacked on [#202](https://github.com/golamrabbi3/pacelens/pull/202): normalize changed-region centroid/extents in original raster coordinates rather than stretching the last sampled column to the width edge. Reject out-of-raster grid geometry before mask allocation. Coverage and full-resolution historical normalization retained; no inference of physical object coordinates.
- [x] Three focused Dart regressions authored for decimation, invalid grid bounds and sampler integration. Independent Python rational arithmetic checked 7,696 bounded source grid cases; staged whitespace, source contracts and base/uploaded blob hashes checked. Existing host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Flutter/Dart/native SDK unavailable: formatting/analyze/tests/build, actual live orientation and preview guide alignment (overlay currently spans the outer preview box while CameraPreview is fitted), physical reference checks pending. Continue native selected-frame retrieval/timing, real calibration/manual correction/replay, capture sensor cadence, shared identity/specialist tracking, speed reference and release readiness. No main changes, merges or physical validation claims.

## Increment 201 — fitted live guide viewport (draft)

- [x] [PR #204](https://github.com/golamrabbi3/pacelens/pull/204), stacked on [#203](https://github.com/golamrabbi3/pacelens/pull/203): share one clipped aspect-fitted viewport between the camera preview and guide overlay; listen to controller value changes for aspect/orientation updates. Keep guide fractions and measurement logic unchanged; exclude guides on AR placeholder, error and initialization surfaces.
- [x] Three widget regressions authored (portrait containment, changed aspect ratio, nonintercepting overlay); independent rational rectangle calculations verified expected geometry. Staged whitespace, source contracts and base/uploaded blob hashes checked. Current public [camera controller API](https://pub.dev/documentation/camera/latest/camera/CameraController-class.html) confirms value-listenable shape; version-specific docs for locked 0.12.0+1 inaccessible. Existing declarative screen/widget tree retained as function-length exception. Host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Flutter/Dart/native SDK unavailable: formatting/analyze/tests/build, actual screenshots and device tests pending. Widget bounds do not verify source-stream orientation, crop or optical alignment; reject/resolve orientation changes during measurements and validate actual guide reference geometry. Continue native selected-frame retrieval/timing, calibration/manual correction/replay, capture sensor cadence, shared identity/specialist tracking, independent physical speed reference and release readiness. No main changes, merges or physical validation claims.

## Increment 202 — live guide geometry continuity fence (draft)

- [x] [PR #205](https://github.com/golamrabbi3/pacelens/pull/205), stacked on [#204](https://github.com/golamrabbi3/pacelens/pull/204): live guide run snapshots valid controller preview geometry and latches first observed device/effective preview orientation, size or availability change, even when reverted between image callbacks. Recheck before each frame; discard incomplete crossing and motion history, present restart guidance and detach listener on stop, completion, failure or disposal. Reuses preview orientation selection.
- [x] Eight focused Dart regression scenarios authored: invalid startup, unrelated controller update, transient orientation change, effective orientation/size/paused changes, locked preview device rotation, explicit close/restart. Source contracts, staged whitespace and base/uploaded blob hashes checked. Host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Flutter/Dart/native SDK unavailable: format/analyze/tests/build and device lifecycle validation pending. Controller state does not establish frame-associated orientation, actual optical alignment or sensor timing. Continue native selected-frame retrieval/timing, real calibration/manual correction/replay, capture sensor cadence, shared identity/specialist tracking, independent physical speed reference and release readiness. No main changes, merges or physical validation claims.

## Increment 203 — live guide stream continuity (draft)

- [x] [PR #206](https://github.com/golamrabbi3/pacelens/pull/206), stacked on [#205](https://github.com/golamrabbi3/pacelens/pull/205): scope each image callback to its registration's run fence. Closed/invalidated registrations cannot submit frames to a newer crossing. Latch an observed stream end after active streaming, even if streaming resumes; refuse already-active stream at start and attempt cleanup after failed start.
- [x] Four Dart regression scenarios authored: active stream refusal, transient stream termination, old callback after restart, invalidated callback rejection. Source wiring checks, staged whitespace and verified base/uploaded blob hashes passed. Host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Flutter/Dart/native SDK unavailable: format/analyze/tests/build and native camera lifecycle verification pending. Callback registration checks do not tag native frames or establish delivery reliability, optical geometry, sensor timing or physical accuracy. Continue exact native selected-frame retrieval, calibration/manual correction/replay, capture sensor cadence, shared identity/specialist tracking, independent physical speed reference and release readiness. No main changes, merges or physical validation claims.

## Increment 204 — exact native-time selected decoder output (draft)

- [x] [PR #207](https://github.com/golamrabbi3/pacelens/pull/207), stacked on [#206](https://github.com/golamrabbi3/pacelens/pull/206): preserve native-time intent through Android request and decoder selection. Skip unequal decoded output PTS including larger values under the existing time/iteration bounds; fail explicitly at EOS if exact output is absent, release buffers, preserve free-seek behavior. Flutter native adapter rejects absent or unequal returned rational times on both platforms, including equal rounded keys, with exact-preview failure guidance.
- [x] Five Kotlin policy/parser and two Dart adapter regression scenarios authored. Source request/error wiring and decoder bound checks, staged whitespace and base/uploaded blob hashes verified. Host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Flutter/Dart/Android/Kotlin SDK unavailable: formatting/analyze/tests/build and real native decoder execution pending. Verify actual reordered/duplicate/VFR samples, decoder output selection, bounded failure, geometry and sensor timing. Equality is not uniqueness or physical timing evidence. Continue calibration/manual correction/replay, capture cadence, shared identity/specialist tracking, independent speed references and release readiness. No main changes, merges or physical validation claims.

## Increment 205 — iOS exact preview boundary (draft)

- [x] [PR #208](https://github.com/golamrabbi3/pacelens/pull/208), stacked on [#207](https://github.com/golamrabbi3/pacelens/pull/207): preserve iOS request's exact/free intent and native CMTime through mapped luma and unmapped image-generator retrieval. Check valid actual native presentation and rational equality before PNG encoding, with FRAME_NOT_EXACT for a valid unequal time. Free seek, timestamp index and fallback raster semantics unchanged; Flutter adapter independently checks actual response.
- [x] Six XCTest policy/parser scenarios authored: equivalent fractions, rounded-key collision, later PTS, free seek difference, invalid/out-of-duration actual, contradictory/malformed request. Source wiring, presentation bounds and error mapping, staged whitespace and base/uploaded blob hashes verified. Host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Swift/iOS/Flutter SDK unavailable: format/analyze/tests/build and native reader/generator execution pending. Verify reordered/duplicate/VFR/edited clips, fallback and decoder failure bounds, raster identity, native/sample time and sensor cadence on devices; returned PTS equality does not certify these or physical accuracy. Continue real calibration/manual correction/replay, shared identity/specialist tracking, independent physical reference and release readiness. No main changes, merges or physical validation claims.

## Increment 206 — iOS mapped preview reader failure boundary (draft)

- [x] [PR #209](https://github.com/golamrabbi3/pacelens/pull/209), stacked on [#208](https://github.com/golamrabbi3/pacelens/pull/208): propagate mapped-reader start failure and require completed status when sample retrieval returns nil, preserving underlying reader errors. Carry exact/free intent through the bounded scan; exact requests fail at the existing 600-step cap without starting the unmapped generator. Free seek cap fallback and unsupported/unrenderable/completed-miss fallback retained subject to #208 exact-time check. Cooperative deadline, autorelease and reader cancellation retained.
- [x] Six XCTest policy scenarios authored: match at final allowed step, exact/free exhaustion, terminal nil, incomplete status rejection, original reader error propagation. Source wiring, retained bounds, staged whitespace and base/uploaded blob hashes verified. Host suite unchanged (#202: 351 passed, one skipped; not rerun).
- [ ] Swift/iOS/Flutter SDK unavailable: formatting/analyze/tests/build and actual AVAssetReader execution pending. Cooperative checks do not guarantee decoder/generator deadlines, actual sample identity, sensor timing, optical geometry or speed accuracy. Verify VFR/reordered/edited clips and native fallback, real calibration/manual correction/replay, capture cadence, shared identity/specialist tracking, independent physical reference and release readiness. No main changes, merges or physical validation claims.

## Increment 207 — calibration reference navigation-key gate (draft)

- [x] [PR #210](https://github.com/golamrabbi3/pacelens/pull/210), stacked on [#209](https://github.com/golamrabbi3/pacelens/pull/209): require unique rounded calibration navigation key across the bounded full decoded reference even outside the measurement window, separately from exact rational membership and measurement-window uniqueness. Collision prevents complete agreement; reject supplied-reference label diagnostics and withhold local snapshot label diagnostics. Native decoder selection unchanged.
- [x] Three regression scenarios authored and 102 tests passed across timestamp, label, local snapshot (including generated ffmpeg media) and report-verification modules. Staged whitespace and base/uploaded blob hashes verified. Full host suite not rerun.
- [ ] Flutter/Dart/native SDKs unavailable: formatting/analyze/tests/build and actual native reader/camera execution pending. This conservative gate is not wrong-image proof or physical accuracy validation. Continue VFR/reordered/edited clip verification, real calibration/manual correction/replay, native sensor cadence, shared identity/specialist tracking, independent speed reference and release readiness. No main changes, merges or physical validation claims.

## Increment 208 — Android selected-frame cooperative deadline (draft)

- [x] [PR #211](https://github.com/golamrabbi3/pacelens/pull/211), stacked on [#210](https://github.com/golamrabbi3/pacelens/pull/210): scope the existing 12-second monotonic budget to the entire selected decoder invocation, not just its polling loop. Check startup, feed/output retrieval, selected image access/encoding and final result after resource release; discard late success. Retain exact/free selection, 2400-iteration cap, explicit errors and finally-based buffer/image/codec/extractor release.
- [x] Four deterministic JVM clock-policy scenarios authored: final accepted millisecond, expiry boundary, repeated checkpoints without reset, separate request budget. Source-order, retained-bound/selection checks, staged whitespace and base/uploaded blob hashes verified. Host suite unchanged (#210: 102 focused tests passed, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable: formatting/analyze/tests/build and actual decoder execution pending. The cooperative budget does not interrupt native calls or establish a hard response deadline, resource-release latency, actual frame identity or physical accuracy. Continue VFR/reordered clip and device decoder checks, actual calibration/manual correction/replay, sensor cadence, shared identity/specialist tracking, independent speed reference and release readiness. No main changes, merges or physical validation claims.

## Increment 209 — iOS selected-frame cooperative deadline (draft)

- [x] [PR #212](https://github.com/golamrabbi3/pacelens/pull/212), stacked on [#211](https://github.com/golamrabbi3/pacelens/pull/211): share a 12-second monotonic selected-decode budget (chosen for Android parity) across asset/reader setup, mapped scan/render, unmapped generation and PNG preparation. The existing eight-second mapped scan maximum is limited by remaining overall time. Reject expired success and prevent expired fallback without interrupting native calls. Preserve 600-step cap, exact/free selection, terminal reader/error policies, autorelease, cancellation and read fence. Timestamp index unchanged.
- [x] Five deterministic XCTest clock-policy scenarios authored: overall boundary, mapped limit, reduced remaining budget, child after expiry, non-resetting checkpoints and new request. Source-order/retained PTS and payload bound checks, staged whitespace, base/uploaded blob hashes verified. Host code unchanged (#210: 102 focused tests passed, not rerun).
- [ ] Swift/Xcode/iOS/Flutter SDK unavailable: format/analyze/tests/build and actual native reader/generator execution pending. Cooperative checks do not establish a hard wall-clock response or physical accuracy. Verify VFR/reordered/edited clips, actual resource release, real optical geometry/calibration/manual review/replay, native sensor cadence, shared identity/specialist tracking, physical reference and release readiness. No main changes, merges or physical validation claims.

## Increment 210 — Android capture reference raster and container diagnostics (draft)

- [x] [PR #213](https://github.com/golamrabbi3/pacelens/pull/213), stacked on [#212](https://github.com/golamrabbi3/pacelens/pull/212): compare reported Android MediaExtractor container dimensions with reference stream/each available decoded frame, reusing raster evidence logic. Expose exact reference stream duration and signed rounded-reference-minus-reported microseconds (nullable if unknown) rather than ignore duration. Diagnostics remain available without Camera2 evidence. Local probes require complete frame dimensions; supplied references preserve unavailable/partial/disagreement distinctions. Valid Android comparisons retain descriptive status and exit 2; no clock-alignment claim.
- [x] Five regression scenarios added, two actual generated CFR/VFR local probe scenarios strengthened. Ran 78 tests across native capture comparison, local probe and compressed packet/phase modules: all passed. Staged whitespace and verified base/uploaded blob hashes passed. Full host suite not rerun.
- [ ] Flutter/Dart/native SDK unavailable: mobile formatting/analyze/tests/build and actual native decoder/capture execution pending. Matching raster/duration is not authentication or sensor/physical validation; stream and native duration semantics can differ. Continue real geometry/calibration/manual review/replay, native cadence, shared identity/specialist tracking, independent physical speed reference and release readiness. No main changes, merges or publication.

## Increment 211 — Android complete compressed sample gate (draft)

- [x] [PR #214](https://github.com/golamrabbi3/pacelens/pull/214), stacked on [#213](https://github.com/golamrabbi3/pacelens/pull/213): recording finalization carries extractor PTS and flags together and fails on encrypted or partial samples before accumulating evidence, even after a valid prefix. Share the flag gate with timestamp navigation and selected decode. Retain bounded scan, original order and existing cleanup/error policy.
- [x] Two regression tests authored for ordinary/sync acceptance and late encrypted or partial samples with/without sync; existing scan tests updated. Source-order/shared gate/retained scan budget checks, staged whitespace and base/uploaded blob hashes passed. Host suite unchanged (#213: 78 focused tests passed, not rerun).
- [ ] Flutter/Dart/Android SDK/Kotlin/Gradle unavailable: mobile analyze/tests/build and native execution pending. Flag acceptance is not payload validity, decoded-frame identity or sensor timing. Continue native decoder/capture verification, real frame calibration/manual correction/replay, shared identity/specialist tracking, independent speed reference and release readiness. No main changes, merges, publication or physical validation claims.

## Increment 212 — Android local capture format diagnostics (draft)

- [x] [PR #215](https://github.com/golamrabbi3/pacelens/pull/215), stacked on [#214](https://github.com/golamrabbi3/pacelens/pull/214): report local FFprobe stream count and H.264 checks matching Android native recording admission, even absent Camera2 evidence. Share metadata parsing with iOS; keep the display-matrix requirement iOS-only. Android comparison remains descriptive (exit 2), malformed local evidence invalid; supplied-reference behavior unchanged.
- [x] Two new tests, actual CFR and wrong-codec/extra-stream/rotation/reflection fixture checks extended. 80 focused tests passed; staged whitespace and base/uploaded blob hashes passed. Function length exception: existing CFR integration test gained one assertion helper call; preserve its existing fixture and assertions rather than unrelated restructuring.
- [ ] Full host discovery: 362 tests, 360 passed, one skipped, one unrelated error in unchanged test_compare_preview_appearance.AppearanceLabelTests.test_rounded_seed_collision_outside_window_withholds_appearance_errors (calibration rounded-key collision rejected by #210 gate). Reproduced in isolation; repair fixture without weakening the calibration gate. Flutter/Dart/native SDK absent; mobile analyze/tests/build and native execution pending. Format agreement is not authenticated clip identity, sensor alignment or physical validation. Continue frame calibration/correction/replay, native cadence, shared identity/specialist tracking, independent speed reference and release readiness. No main changes, merges or publication.

## Increment 213 — appearance seed collision regression repair (draft)

- [x] [PR #216](https://github.com/golamrabbi3/pacelens/pull/216), stacked on [#215](https://github.com/golamrabbi3/pacelens/pull/215): repair the stale historical seed collision fixture discovered in full host discovery. Calibration now references the unique rechecked target, with matching digest and corrected unique count. Preserve the historical seed collision and diagnostic assertions; no production gate changes.
- [x] 56 focused appearance, labels and timestamp tests passed; whitespace and blob hashes verified.
- [ ] Full host suite rerun pending after repair. Native/Flutter SDK unavailable; device decode, calibration/manual replay, sensor timing, identity/specialist tracking, physical reference and release checks remain. No merges or main modifications.

## Increment 214 — Android compressed sample size and EOS gate (draft)

- [x] [PR #217](https://github.com/golamrabbi3/pacelens/pull/217), stacked on [#216](https://github.com/golamrabbi3/pacelens/pull/216): retain extractor PTS, flags and reported sample size (API 28+) together. Timestamp navigation and recording inspection reject nonpositive known sizes before accumulation. Selected decode rejects negative PTS on a present sample instead of treating it as EOS; known size must fit the codec buffer and match the actual read. Older Android size explicitly unavailable; actual reads still bounded. No payload allocation added; preserve scan bounds and cleanup.
- [x] Four JVM regression scenarios authored: invalid PTS, known-size capacity/read consistency, unknown-size read limits and invalid late sizes. Source-order/API guard/shared gate/retained budget checks, staged whitespace and base/uploaded blob hashes passed.
- [x] Full host discovery on exact #216 source: 362 tests, 361 passed, one skipped, no failures/errors; confirms #216 repair of the #215 suite error. Host code unchanged in #217.
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable: mobile tests/analyze/build and real native execution pending. Metadata/read size is not payload or decoded-frame identity validation; continue VFR/reordered/edited clip checks, real calibration/manual correction/replay, sensor cadence, shared identity/specialist tracking, independent physical speed reference and production release readiness. No main changes, merges, publication or physical validation claims.

## Increment 215 — iOS compressed sample readiness and size gate (draft)

- [x] [PR #218](https://github.com/golamrabbi3/pacelens/pull/218), stacked on [#217](https://github.com/golamrabbi3/pacelens/pull/217): share valid/ready single-sample, positive declared size and available block-buffer length checks across compressed import metadata, timestamp navigation and recording reconciliation. No payload copies or changes to decoded image paths. Preserve native timing, scan bounds and cleanup.
- [x] Two XCTest scenarios authored for count/size bounds and rejecting a synthetic ready decoded image buffer; CoreMedia API documentation checked, source wiring, staged whitespace, verified base/uploaded blob hashes passed. Host code unchanged (361 passed, one skipped in full #217 discovery, not rerun).
- [ ] Swift/Xcode/iOS/Flutter SDK unavailable: native tests/analyze/build and execution pending. Buffer metadata does not establish accessible codec content or decoded identity. Verify actual clips and capture cadence, real calibration/manual correction/replay, shared identity/specialist tracking, independent speed reference and release readiness. No main changes, merges, publication or physical validation claims.

## Increment 216 — bounded Android import sample prefix (draft)

- [x] [PR #219](https://github.com/golamrabbi3/pacelens/pull/219), stacked on [#218](https://github.com/golamrabbi3/pacelens/pull/218): use shared typed compressed sample metadata gate in initial Android import diagnostics. Reject invalid present samples and PTS outside known positive track duration. Preserve extractor order and 1,800-sample prefix; check eight-second cooperative deadline before/after reads including EOS. Detect nonadjacent duplicate timestamps; average interval only for strictly increasing PTS. Advertised FPS remains metadata, with explicit compressed-prefix warning.
- [x] Seven JVM scenarios authored; source wiring, bounds, staged whitespace and base/uploaded blob hashes passed. Host code unchanged (#217: 361 passed, one skipped, not rerun). Function length exception: three targeted substitutions in legacy inspectVideo preserve existing payload and unrelated behavior.
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable: mobile tests/analyze/build and native execution pending. Android import remains synchronous on the platform thread; move to bounded worker with lifecycle/read-fence handling. Prefix evidence is not whole-file or decoded-frame/sensor accuracy validation. Continue real calibration/manual correction/replay, shared identity/specialist tracking, independent physical reference and release readiness. No main changes, merges or publication.

## Increment 217 — Android import inspection worker (draft)

- [x] [PR #220](https://github.com/golamrabbi3/pacelens/pull/220), stacked on [#219](https://github.com/golamrabbi3/pacelens/pull/219): move initial Android import from platform thread to one admitted worker per process, including engine replacement. Main-thread admission/fence completion retained; engine detach drops reply but does not release read fence before worker completion. Explicit busy and worker-start failure; no queued work. Application context for media reads; preserve payload and prefix limits.
- [x] Two deterministic JVM admission scenarios authored (single active/readmission/double finish, cleanup fence waits). Source-order/lifecycle wiring, staged whitespace and verified base/uploaded blob hashes passed. Host unchanged (#217: 361 passed, one skipped). Function length exceptions: targeted registration, cleanup and context substitutions in legacy configureFlutterEngine/cleanUpFlutterEngine/inspectVideo, preserving unrelated logic.
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: mobile tests/analyze/build and actual native lifecycle verification pending. Cooperative scan cannot interrupt native setup/read/cleanup or guarantee latency. Continue real frame calibration/manual correction/replay, native cadence, shared identity/specialist tracking, independent physical reference and production release readiness. No main changes, merges, publication or physical validation claims.

## Increment 218 — strict Flutter import inspection payload (draft)

- [x] [PR #221](https://github.com/golamrabbi3/pacelens/pull/221), stacked on [#220](https://github.com/golamrabbi3/pacelens/pull/220): require the actual native inspection fields, exact nonnegative integers, finite nonnegative nominal FPS, at most 1,800 sampled buffers, explicit flags, nullable positive interval and string warnings. No missing-field defaults, fractional truncation or string coercion. Eligibility additionally requires positive geometry/duration/interval and at least four samples; preserve irregular increasing PTS eligibility and existing URI/source identity checks.
- [x] Five authored regression scenarios (missing fields, malformed types/bounds, insufficient evidence, irregular timestamps and incomplete channel response); updated mock responses. Both native payload definitions and relevant test call sites inspected; staged whitespace and verified base/uploaded blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun). Declarative payload/test registration excluded from function-length limit; targeted mock substitutions in existing callbacks only.
- [ ] Dart/Flutter/native SDK unavailable; formatting, analyze, tests, builds and real device behavior not executed. Prefix metadata is not proof of decoded sample identity or sensor timing. Continue Android source/metadata validation, native cadence, real-frame calibration/manual correction/replay, shared identity/specialist tracking, independent physical reference and production release readiness. No main changes, merges, publishing or physical validation claims.

## Increment 219 — Android import source descriptors (draft)

- [x] [PR #222](https://github.com/golamrabbi3/pacelens/pull/222), stacked on [#221](https://github.com/golamrabbi3/pacelens/pull/221): reject network/ambiguous file URIs, share local regular-file verification with selected preview (extension gate unchanged), and use a single open file or resolver-issued asset descriptor for both inspection readers. Known byte ranges preserve offset/length; unknown length requires offset zero, invalid or overflowing ranges fail. No context/URI or URL data-source calls in inspection; content-provider sources remain metadata-only.
- [x] Four authored JVM regression scenarios covering local encoded paths/missing files, provider query/path, rejected schemes/malformed URIs, and descriptor boundaries. Host Java URI parsing assumptions verified (not native/Kotlin tests), actual native wiring and staged whitespace/base/uploaded blob hashes checked. Host Python unchanged (#217: 361 passed, one skipped, not rerun). Legacy inspectVideo source setup substitutions only (function-length exception).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable; mobile analyze/tests/build and device verification pending. Provider bytes, locality, seekability, and native FD offset/lifetime behavior are not certified. Continue native import metadata normalization, bounded cleanup and timing, real frame calibration/manual selection/correction/replay, shared identity/specialist tracking, independent reference and release readiness. No main changes, merges, publication or physical validation claims.

## Increment 220 — Android selected-track import timing (draft)

- [x] [PR #223](https://github.com/golamrabbi3/pacelens/pull/223), stacked on [#222](https://github.com/golamrabbi3/pacelens/pull/222): use selected-track positive microsecond duration for payload and compressed prefix bounds; missing remains unavailable, no rounded container substitution. Track FPS (including fractional values) precedes labeled monotonic prefix rate fallback; advertised capture FPS never promotes eligibility. Capture/track discrepancy is advisory; unknown nominal FPS explicitly warned.
- [x] Five authored JVM rate cases (30 FPS track versus 240 capture, fractional rate, invalid track fallback, absent/invalid prefix, invalid capture). Host FFmpeg/ffprobe fixture independently measured 1.000 s video at 30 FPS and 2.000 s audio/container, illustrating distinction only, not Android execution. Source wiring, staged whitespace and verified base/uploaded blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun). Legacy inspectVideo shortened by warning extraction but retains existing payload/reader lifecycle (documented function-length exception).
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable: formatting/analyze/tests/build and actual Android descriptor/track metadata behavior unverified. Continue geometry consistency and native resource cleanup, real frame calibration/manual correction/replay, shared identity/specialist tracking, independent reference/sensor timing and production release readiness. No main changes, merges, publishing or physical validation claims.

## Increment 221 — Android selected-track geometry and reader cleanup (draft)

- [x] [PR #224](https://github.com/golamrabbi3/pacelens/pull/224), stacked on [#223](https://github.com/golamrabbi3/pacelens/pull/223): initial inspection shares first-video-track selector with timestamp indexing and selected decode. Dimensions from selected format only, existing cardinal PreviewRotation (missing rotation follows decoder default zero); invalid/missing dimensions and unsupported rotation fail. Oversized reported dimensions preserved with decoder-limit warning. Extracted track inspection and nested resource scopes so retriever release is attempted even when extractor allocation/work/release fails. Existing channel keys and reader admission preserved; declarative channel map is the function-length exception.
- [x] Four authored JVM geometry scenarios (cardinal transforms, invalid dimensions, unsupported rotation, oversized metadata not downsampled). Host FFmpeg/ffprobe fixture measured first video track 160x90 with rotation 90 and second 320x240; illustrates track metadata distinction only. Source wiring, payload keys, staged whitespace and verified base/uploaded blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable; mobile formatting/analyze/tests/build and actual reader cleanup/rotation behavior unverified. Reported track dimensions do not establish decoded crop/aspect, sensor geometry or optical calibration. Continue cooperative import deadline including setup/cleanup, native cadence, real frame calibration/manual correction/replay, shared identity/specialist tracking, independent reference and release readiness. No main changes, merges, publication or physical validation claims.

## Increment 222 — Android import cooperative worker deadline (draft)

- [x] [PR #225](https://github.com/golamrabbi3/pacelens/pull/225), stacked on [#224](https://github.com/golamrabbi3/pacelens/pull/224): one monotonic 12-second worker budget begins before URI validation/setup; the existing eight-second/1,800-buffer scan cap operates within that budget. Check descriptor setup between readers, shared track selection, prefix reads including EOS, capture metadata and successful return after both releases. Share file/provider descriptor reader path; selected-preview track enumeration also consults its separate existing deadline. Preserve payload and admission/error contract.
- [x] Six authored deterministic JVM cases: exact total boundary, setup reducing sample time, independent prefix cap, cleanup after successful scan, expired setup, and sample read exhausting remaining total time. Existing prefix tests use the shared injected clock. Source-order assertions verified both reader calls, per-read checks and post-cleanup success check; staged whitespace, verified base/uploaded blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable; formatting/analyze/tests/build and actual device timing unverified. Cooperative checkpoints do not interrupt native/provider calls or guarantee a hard response deadline; cleanup/read fence retained until actual worker completion. Continue real source/device and sensor timing evidence, real-frame calibration/manual correction/replay, shared identity/specialist tracking, independent reference and production release readiness. No main changes, merges, publishing or physical validation claims.

## Increment 223 — Android timestamp candidate scan worker deadline (draft)

- [x] [PR #226](https://github.com/golamrabbi3/pacelens/pull/226), stacked on [#225](https://github.com/golamrabbi3/pacelens/pull/225): shared cooperative 12-second scanner budget includes extractor setup, selected-track enumeration, sample reads/advance including EOS, cleanup and payload construction. Preserve eight-second sample scan and 12,000-candidate limits, timestamp ordering, duplicate rejection and payload. Reject expired success; no decoded-frame identity claim from compressed PTS.
- [x] Four authored JVM cases for reordered complete candidates, setup consuming total budget, final advance expiry and late EOS; source/selector wiring, staged whitespace and verified base/uploaded blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/native SDK unavailable: formatting/analyze/tests/build and device behavior unverified. Budget starts at scanner entry, not channel admission; checkpoints cannot interrupt blocked native calls. Continue real-frame source/device timing, native sensor cadence, calibration/manual correction/replay, shared identity/specialist tracking, independent reference and release readiness. No main changes, merges, publishing or physical validation claims.

## Increment 224 — Import-screen asynchronous workflow fence (draft)

- [x] [PR #227](https://github.com/golamrabbi3/pacelens/pull/227), stacked on [#226](https://github.com/golamrabbi3/pacelens/pull/226): snapshot existing workflow and profile; guard disposal and replacement at both picker and inspection completion. Preserve unrelated workflow changes, show retry message, disable concurrent debug/choose actions and hide stale preview entry. Existing declarative build is the function-length exception. Injectable picker retains production behavior without dependencies.
- [x] Seven authored widget regressions: disposed picker, disposed inspection, replacement at either boundary, captured starting profile, stale inspection card and pending action/cancel recovery. Source-order guards, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/screenshots unverified. State identity check is conservative (any different current workflow requires retry), not native picker/worker cancellation. Continue real device/native decoder and sensor timing, calibration/manual correction/replay, identity/specialist tracking, local history/export and release readiness. No main changes, merges, publication or physical validation claims.

## Increment 225 — Current-frame calibration commit fence (draft)

- [x] [PR #228](https://github.com/golamrabbi3/pacelens/pull/228), stacked on [#227](https://github.com/golamrabbi3/pacelens/pull/227): reuse point editor's workflow, session, mode, replay/verification and exact frame/seek revision guard for calibration commits. A stale callback cannot overwrite a replacement calibration or commit a different decoded frame. External saved calibration/frame changes reset draft points/distance; own successful save retains confirmation. Existing declarative widget assembly is the function-length exception.
- [x] Five authored widget regressions for current/wrong frame, replacement and same-frame reseek callback fences, external calibration refresh and other-frame draft reset. Source guard assertions, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable; formatting/analyze/tests/build/screenshots and device behavior unverified. This is session-local preview calibration, not optical/physical accuracy evidence. Continue manual review/replay guards, device decoder/sensor timing, real calibration and independent reference, shared identity/specialist tracking, local history/export and production release readiness. No main changes, merges, publication or physical validation claims.

## Increment 226 — Manual review and measurement window mutation fence (draft)

- [x] [PR #229](https://github.com/golamrabbi3/pacelens/pull/229), stacked on [#228](https://github.com/golamrabbi3/pacelens/pull/228): share workflow/session and exact frame revision guards across point and calibration edits. List deletion/review requires the captured point object in the current track; editor deletion requires current editor context. Boundary selection is bound to the displayed frame/seek revision; window clear is bound to the reviewed track. Successful mutations discard stale assistance; domain rules preserved. Declarative widget assembly remains the function-length exception.
- [x] Four authored widget regressions for stale list and editor deletion, stale boundary after seek and stale window clear; positive current list deletion, boundary and clear assertions. Source guard assertions, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable, so formatting/analyze/tests/build/screenshots and device behavior unverified. Continue replay/queue lifecycle guards, real native decoder/sensor timing, physical calibration/reference, shared identity/specialist tracking, local history/export and release readiness. No main changes, merges, publication or physical validation claims.

## Increment 227 — Replay/evidence lifecycle fence (draft)

- [x] [PR #230](https://github.com/golamrabbi3/pacelens/pull/230), stacked on [#229](https://github.com/golamrabbi3/pacelens/pull/229): capture session and review snapshot for replay and recheck start; reuse exclusive review guard, include calibration, track and profile in currentness. Bind close callbacks to specific controllers, do not restore obsolete replay target, refuse close during running/busy evidence work. Stale/busy/invalidated recheck retries do not issue native requests. Existing declarative UI assembly remains the function-length exception.
- [x] Four authored widget regressions for stale start actions, calibration replacement during replay, exclusive replay/recheck and stale close; one core test for no native request on stale evidence start. Source guard assertions, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable; formatting/analyze/tests/build/screenshots and device behavior unverified. Continue real decoder and sensor timing, physical reference/calibration, shared identity/specialist modes, local history/export and production release readiness. No main changes, merges, publication or physical validation claims.

## Increment 228 — Preview navigation context fence (draft)

- [x] [PR #231](https://github.com/golamrabbi3/pacelens/pull/231), stacked on [#230](https://github.com/golamrabbi3/pacelens/pull/230): free seek, index load and candidate navigation require current session, workflow, seek revision and exclusive review gate; exact candidates require current index membership. Saved gap review checks current track.
- [x] Four widget regressions authored (stale control, invalid candidate, disposal and replay); staged whitespace and source contracts checked; remote Git blob hashes verified. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/device behavior unverified; direct gap review regression still needed. Remaining native decoder/sensor timing, physical reference, shared identity/specialist modes, history/export/release verification. No main changes, merges, publication or physical validation.

## Increment 229 — Assistance entry and mode navigation fence (draft)

- [x] [PR #232](https://github.com/golamrabbi3/pacelens/pull/232), stacked on [#231](https://github.com/golamrabbi3/pacelens/pull/231): bind direct suggestion/motion scan to rendered point context; shared suggestion start checks exclusive review and tracking mode. Mode transition and saved gap navigation require current session, workflow and seek revision. Existing declarative UI/test assembly remains the function-length exception.
- [x] Four authored widget regressions: stale mode/disposal, stale suggestion after switching mode, resolved marker and old gap navigation (current mode and current gap open positive checks). Five source assertions, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/device behavior unverified; direct motion scan and stale cancellation regressions needed. Remaining native decoder/sensor timing, calibrated physical reference, identity/specialist modes, shared speed, history/export and release validation. No main changes, merges, publication or physical validation.

## Increment 230 — Assistance cancellation ownership (draft)

- [x] [PR #233](https://github.com/golamrabbi3/pacelens/pull/233), stacked on [#232](https://github.com/golamrabbi3/pacelens/pull/232): suggestion requests own unique tickets for cancellation and completion; assisted stop checks exact run, motion cancel checks exact scan and session. Lifecycle and session replacement invalidate suggestion tickets. Cancellation stays cooperative and native busy gate is preserved. Declarative UI/test assembly remains the function-length exception.
- [x] Three authored widget regressions using held synthetic fixture requests (old single cancel versus assisted, old assisted stop versus single, old motion cancel versus new scan); check current cancel and disposal. Six source guard assertions, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/device behavior unverified; synthetic file stamp is not a video or physical evidence. Remaining native decoder/sensor timing, calibrated physical reference, shared identity/specialist tracking and speed, history/export/release verification. No main changes, merges, publication or physical validation.

## Increment 231 — Native dispatch cancellation fence (draft)

- [x] [PR #234](https://github.com/golamrabbi3/pacelens/pull/234), stacked on [#233](https://github.com/golamrabbi3/pacelens/pull/233): shared native preview dispatch checks cancellation before/after capability and immediately after source-stamp preflight, for suggestions, evidence recheck and archive capture. Motion neighbor dispatch also checks after its stamp. Preserve already-dispatched completion, source identity/invalidations and busy ownership.
- [x] Five authored gated core regressions: suggestion capability, abandoned suggestion stamp, cancelled motion neighbor, evidence and archive stamp; existing in-flight cancellation test unchanged. Six source assertions, staged whitespace and verified base/uploaded hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun). Longer test callbacks are explicit setup/action/assertion sequences.
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/device behavior unverified. Cooperative guards do not interrupt an already-dispatched native call. Remaining native decoder/sensor timing, physical reference/calibration, shared identity/specialist tracking and speed, local history/export/release verification. No main changes, merges, publication or physical validation.

## Increment 232 — Replay native dispatch fence (draft)

- [x] [PR #235](https://github.com/golamrabbi3/pacelens/pull/235), stacked on [#234](https://github.com/golamrabbi3/pacelens/pull/234): saved-frame replay forwards controller disposal and track currentness into the existing capability/source-stamp dispatch guard. Preserve exact frame identity, shared busy ownership and already-dispatched completion.
- [x] Three authored deterministic core regressions for stale review at capability, disposed controller at source stamp (including session reuse) and disposal after dispatch. Six source assertions, staged whitespace, verified base and uploaded Git blob hashes passed. Longer test callbacks are explicit setup/action/assertion sequences. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/device behavior unverified. Remaining native decoder/sensor timing evidence, physical reference/calibration, shared identity/specialist tracking and speed, local history/export/release. No main changes, merges, publication or physical validation.

## Increment 233 — Paced replay pause fence (draft)

- [x] [PR #236](https://github.com/golamrabbi3/pacelens/pull/236), stacked on [#235](https://github.com/golamrabbi3/pacelens/pull/235): paced replay captures play-state ownership before asynchronous dispatch; pause during capability/source preflight prevents a new native request. A synchronous pause notification prevents initial seek; manual retry remains independent. Already-dispatched requests still drain.
- [x] Two authored deterministic core regressions (held stamp with manual retry, synchronous pause); align existing evidence in-flight cancellation test with the dispatch fence by awaiting explicit frameAt entry. Five source assertions, staged whitespace, verified base and uploaded Git blob hashes passed. Longer test callbacks are explicit setup/action/assertion sequences. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/device behavior unverified. Remaining native decoder/sensor timing evidence, physical reference/calibration, shared identity/specialist tracking and speed, local history/export/release. No main changes, merges, publication or physical validation.

## Increment 234 — Withdraw invalidated evidence matches (draft)

- [x] [PR #237](https://github.com/golamrabbi3/pacelens/pull/237), stacked on [#236](https://github.com/golamrabbi3/pacelens/pull/236): hide previously matched evidence and derived diagnostics after source invalidation, retain failure result and staged bundle cleanup. Review observes shared session, removes obsolete progress, requires reimport and shares retry guard.
- [x] Authored regression for invalidation after a matched check, stale report refusal and no additional frame requests; extended staged archive regression. Five source assertions, staged whitespace, verified base and uploaded Git blob hashes passed. Explicit test setup/action/assertion and declarative UI composition are length exceptions. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/UI/device behavior unverified. Remaining native decoder/sensor timing evidence, physical reference/calibration, shared identity/specialist tracking and speed, local history/export/release. No main changes, merges, publication or physical validation.

## Increment 235 — Recover from unexpected evidence recheck failure (draft)

- [x] [PR #238](https://github.com/golamrabbi3/pacelens/pull/238), stacked on [#237](https://github.com/golamrabbi3/pacelens/pull/237): release controller busy ownership in finally; unexpected verification/preparation errors withdraw partial evidence and derived diagnostics, retain only confirmed progress and provide retry/reimport guidance. Match published only after preparation; generic diagnostics omit private exception details.
- [x] Authored fault-injection regression: successful fixture check, failure after first confirmed identity, no obsolete export, both busy gates released and clean retry. Six source assertions, staged whitespace, verified base and uploaded Git blob hashes passed. Longer test callback explicitly shows setup/action/assertion. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart SDK unavailable: formatting/analyze/tests/build/UI/device behavior unverified. Remaining native decoder/sensor timing evidence, physical reference/calibration, shared identity/specialist tracking and speed, local history/export/release. No main changes, merges, publication or physical validation.

## Increment 236 — Android finalized recording inspection deadline (draft)

- [x] [PR #239](https://github.com/golamrabbi3/pacelens/pull/239), stacked on [#238](https://github.com/golamrabbi3/pacelens/pull/238): reuse 12-second cooperative inspection budget from file admission through extractor setup, metadata, compressed sample scan and successful release. Preserve 8-second scan and 12,000-sample limit, constant memory and failed-finalization cleanup.
- [x] Authored two Kotlin regressions (total budget exhausted before first read and at EOS). Six source assertions, staged whitespace, verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: format/analyze/tests/build/device behavior unverified. Cooperative deadline does not interrupt blocked platform calls or establish native sensor timing. Remaining native decoder/capture validation, physical reference/calibration, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 237 — iOS finalized capture inspection deadline (draft)

- [x] [PR #240](https://github.com/golamrabbi3/pacelens/pull/240), stacked on [#239](https://github.com/golamrabbi3/pacelens/pull/239): retain existing eight-second cooperative inspection budget; reject late success after asset and reader setup, compressed reads, reader cleanup and output construction. Snapshot validated exact duration once; preserve exact admission reconciliation and existing lease/failure cleanup.
- [x] Authored three XCTest regressions (before/after bounded work, invalid clock and expired inspection before asset access). Eight source assertions, staged whitespace, verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build/device behavior unverified. Cooperative deadline cannot interrupt blocked native calls or establish native sensor timing. Remaining native decoder/capture validation, physical reference/calibration, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 238 — iOS imported-video inspection deadline (draft)

- [x] [PR #241](https://github.com/golamrabbi3/pacelens/pull/241), stacked on [#240](https://github.com/golamrabbi3/pacelens/pull/240): shared 12-second cooperative total budget for iOS prefix inspection and candidate loading; existing eight-second read budget capped by overall time. Reject late success after setup, cleanup, and payload assembly; share compressed reader setup. Retain existing sample caps and timestamp semantics.
- [x] Two authored XCTest budget regressions. Six source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build/device behavior unverified. Cooperative limits do not interrupt native calls or establish sensor timing. Remaining native decoder/capture validation, physical reference/calibration, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 239 — iOS exact source presentation admission (draft)

- [x] [PR #242](https://github.com/golamrabbi3/pacelens/pull/242), stacked on [#241](https://github.com/golamrabbi3/pacelens/pull/241): reuse exact CMTime policy for imported compressed and decoded presentation evidence. Reject already-rounded source PTS before rational serialization, even for free seek or same-value exact request. Preserve intentional navigation-key rounding and duration metadata conversion.
- [x] Two authored XCTest regressions. Five source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: format/analyze/tests/build and actual reader/generator time flags and clip coverage unverified; no physical timing guarantee. Remaining native capture/sensor validation, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 240 — Android selected decode PTS domain (draft)

- [x] [PR #243](https://github.com/golamrabbi3/pacelens/pull/243), stacked on [#242](https://github.com/golamrabbi3/pacelens/pull/242): share positive selected-track duration and half-open PTS bounds across timestamp indexing and selected decode. Reject invalid request, out-of-domain compressed input and nonempty non-config decoded output; preserve exact matching and free-seek behavior within bounds, without additional sample storage.
- [x] Six authored Kotlin regressions. Seven source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build and edited-media/decoder behavior unverified. Duration bounds are not proof of physical timing or frame identity. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 241 — iOS unambiguous import track admission (draft)

- [x] [PR #244](https://github.com/golamrabbi3/pacelens/pull/244), stacked on [#243](https://github.com/golamrabbi3/pacelens/pull/243): require exactly one unprotected video track across prefix inspection, candidate indexing and selected preview. Preserve separate audio; pass admitted track directly to mapped decode; refuse multiple video tracks before asset-wide generator fallback. Explicit multi-track selection remains unsupported.
- [x] Three authored AVMutableComposition XCTest admission regressions (audio only, one video plus audio, two video tracks). Seven source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build and actual single/multi-track/edited media behavior unverified. Composition fixtures are not decoded real media and admission is not physical or frame-identity validation. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 242 — iOS imported navigation-duration domain (draft)

- [x] [PR #245](https://github.com/golamrabbi3/pacelens/pull/245), stacked on [#244](https://github.com/golamrabbi3/pacelens/pull/244): require valid rational presentation before asset duration and rounded navigation key strictly below published rounded duration, consistent with Flutter index/session acceptance. Reject rather than clamp; preserve source rational values. Snapshot asset duration once per native inspection/index/decode; pass to both preview paths.
- [x] Three authored XCTest regressions. Seven source assertions, two exact rational boundary fixture checks, staged whitespace and verified base/uploaded Git blob hashes passed. Host Python suite unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build and fractional/edited media behavior unverified. Selected-track range and actual generator output remain to validate; bounds do not prove physical timing or frame identity. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 243 — iOS selected-track timeline bounds (draft)

- [x] [PR #246](https://github.com/golamrabbi3/pacelens/pull/246), stacked on [#245](https://github.com/golamrabbi3/pacelens/pull/245): validate selected-track half-open range separately from container duration. Apply to prefix/index and decoded output, refuse exact leading and all trailing seeks; permit free leading targets with in-range actual evidence only. Pass a single snapshot through mapped scan/reader range and generator output, eliminating remaining mapped-source duration rereads. Container duration remains unchanged; track metadata does not resolve internal edit gaps.
- [x] Three authored XCTest regressions. Nine source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Apple track timeRange and Core Media range documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build and delayed/edited real media behavior unverified. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 244 — Android queued/decoded PTS reconciliation (draft)

- [x] [PR #247](https://github.com/golamrabbi3/pacelens/pull/247), stacked on [#246](https://github.com/golamrabbi3/pacelens/pull/246): reconcile nonempty non-config decoder outputs (including nonselected output) with unique unconsumed compressed input PTS for the current attempt. Reject unsubmitted or repeated output and duplicate input PTS; preserve reordered exact/free selection. Bound timestamp-only retention by the existing 2,400 iterations, no sample/frame byte cache.
- [x] Six authored Kotlin regressions; adapted existing reordered/bounds tests. Eight source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Android BufferInfo PTS API documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build, real codec compatibility and reordered/duplicate clips unverified. Decode-attempt agreement is not whole-file uniqueness, decoded-image identity or physical timing certification. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 245 — iOS imported source/output PTS agreement (draft)

- [x] [PR #248](https://github.com/golamrabbi3/pacelens/pull/248), stacked on [#247](https://github.com/golamrabbi3/pacelens/pull/247): require valid, ready single-sample buffers and exact rational source/output PTS agreement for compressed prefix/index and mapped decoded scan. Require mapped decoded image presence; reject contradictions instead of fallback or relabeling. Preserve original rational evidence. Unmapped image generator has no source/output comparison; capture finalization unchanged.
- [x] Five authored XCTest regressions; nine source assertions, one rational boundary fixture check, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Apple Core Media output presentation time API documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build, actual Core Media flags and trimmed/edited/reordered media compatibility unverified. Source/output equality is not independent physical timing or frame identity. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 246 — iOS mapped preview scan integrity (draft)

- [x] [PR #249](https://github.com/golamrabbi3/pacelens/pull/249), stacked on [#248](https://github.com/golamrabbi3/pacelens/pull/248): track at most 600 rounded timestamp keys from the observed decoded prefix. Reject repeats and rational-to-navigation collisions before selecting an image; allow reordering. Check reader status after candidate processing (including selected image); failure/cancellation propagates instead of fallback. Unmapped image generator behavior unchanged.
- [x] Six authored XCTest regressions; ten source assertions, two rational boundary fixture checks, staged whitespace and verified base/uploaded Git blob hashes passed. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/iOS SDK unavailable: formatting/analyze/tests/build and actual reader behavior unverified. Prefix uniqueness does not prove absence of later duplicate PTS or independent decoded image identity. Real duplicate/reordered/edited media and native failure behavior need device validation. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 247 — Android single-video-track admission (draft)

- [x] [PR #250](https://github.com/golamrabbi3/pacelens/pull/250), stacked on [#249](https://github.com/golamrabbi3/pacelens/pull/249): require exactly one identifiable video track for shared Android import inspection/index/selected decode. Allow identifiable audio/metadata tracks; reject multiple video tracks or missing/blank media type before selection. Retain original selected format snapshot; keep cooperative deadline checks through enumeration and selection. This deliberately replaces first-track selection and removes ambiguity in asset-wide capture-rate attribution.
- [x] Seven authored JVM regressions; ten source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. FFmpeg/ffprobe local fixtures confirmed one video plus audio and two different nonadjacent video tracks separated by audio; no Android execution implied. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build, real extractor track classification, multi-track rejection and device decoder behavior unverified. Single-track admission does not prove image identity or sensor timing. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 248 — Android decoder end-of-stream reconciliation (draft)

- [x] [PR #251](https://github.com/golamrabbi3/pacelens/pull/251), stacked on [#250](https://github.com/golamrabbi3/pacelens/pull/250): track input EOS only after native queue success; reject late/repeated input. On observed output EOS reconcile any nonempty last frame with the queued ledger, then require input EOS and zero unconsumed PTS before publishing. Empty/config outputs have no PTS; retain early exact/free result and bounded prefix behavior without requiring a full drain.
- [x] Eight authored JVM regressions; thirteen source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Android MediaCodec end-of-stream documentation. Host FFmpeg/ffprobe fixture confirmed 18 distinct compressed and decoded PTS with equal sets and reordered packet presentation. Host fixture is not Android execution. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build, native EOS, legitimate decoder suppression/drop and selected-image identity unverified. Incomplete drains deliberately fail; selected early prefixes do not certify whole-file uniqueness, physical timing or codec accuracy. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 249 — Android decoded plane admission (draft)

- [x] [PR #252](https://github.com/golamrabbi3/pacelens/pull/252), stacked on [#251](https://github.com/golamrabbi3/pacelens/pull/251): verify complete active Y/U/V plane coverage before selected preview sampling, including unit luma pixel stride, agreeing U/V stride, odd-size ceiling chroma extents, last active byte and nonoverlapping rows. Use actual buffer position/limit and Long offsets; do not require trailing row padding or cache full frames. Reject row aliases even with readable next-row bytes. No payload/timestamp change.
- [x] Nine authored JVM regressions; eleven source assertions, seven numerical extent fixtures, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Android ImageFormat and Image.Plane documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build and actual hardware decoder plane layout/crop compatibility unverified. Conservative full-raster admission may reject incomplete but visually plausible thumbnails; it does not certify optical mapping or timestamps. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 250 — Android selected output crop agreement (draft)

- [x] [PR #253](https://github.com/golamrabbi3/pacelens/pull/253), stacked on [#252](https://github.com/golamrabbi3/pacelens/pull/252): require selected per-buffer format dimensions and inclusive crop to agree with the image dimensions and exclusive crop before raster reads and bitmap allocation. All crop keys absent means full raster; partial, out-of-range, reversed or contradictory geometry fails. No payload change or extra frame copy.
- [x] Ten authored JVM regressions; fourteen source assertions, ten independent numerical crop fixtures, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Android MediaCodec raw output and Image crop semantics. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build and actual vendor padding/crop compatibility unverified. This conservative gate may reject visually plausible images when format and image geometry differ; agreement does not establish optical mapping, rotation or physical timing. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 251 — iOS mapped decoded format/image agreement (draft)

- [x] [PR #254](https://github.com/golamrabbi3/pacelens/pull/254), stacked on [#253](https://github.com/golamrabbi3/pacelens/pull/253): require the observed decoded sample's own video format description and actual image to agree via Core Media before recording its PTS or rendering. Missing/contradictory evidence propagates as a failure without unmapped fallback. Pass the admitted buffer to existing selected-grid checks; keep genuine mapping-unavailable fallback and bounds unchanged. No additional frame copy or retention.
- [x] Six authored XCTest regressions; twelve source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Apple's CMVideoFormatDescriptionMatchesImageBuffer and common image-buffer extension keys documentation. Reviewed throwing mapped/generator caller. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/Xcode/iOS SDK unavailable: formatting/analyze/tests/build, real decoder format/attachment compatibility and actual geometry unverified. This conservative gate may reject attachment disagreement; framework metadata agreement does not certify optical mapping, decoded identity or physical timing. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 252 — iOS capture source/output presentation agreement (draft)

- [x] [PR #255](https://github.com/golamrabbi3/pacelens/pull/255), stacked on [#254](https://github.com/golamrabbi3/pacelens/pull/254): share exact source/output rational PTS and valid/ready single-sample policy with imported samples. Require agreement before delivered-sample sink admission, independently before writer admission/start, and before finalized compressed samples enter the existing exact source-offset reconciler. Reject inconsistent evidence without synthesizing or retiming frames; retain original rational PTS.
- [x] Four authored XCTest regressions, including sink rejection before writer; fourteen source assertions, three rational fixture assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Apple output presentation time documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/Xcode/iOS SDK unavailable: formatting/analyze/tests/build, real device output timing and finalized-file integration unverified. Strict agreement can reject legitimate trimmed/retimed output; it is not proof of sensor/exposure cadence or physical speed. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 253 — iOS capture sample format/image agreement (draft)

- [x] [PR #256](https://github.com/golamrabbi3/pacelens/pull/256), stacked on [#255](https://github.com/golamrabbi3/pacelens/pull/255): share the earlier mapped decoder's native format/image consistency predicate. Capture readback requires valid/ready single-sample evidence, its own matching video format and image, and existing fixed dimensions, subtype and plane count before sink/writer admission. Preserve mapped decoder's throwing semantics. No additional frame copy/retention or payload changes.
- [x] Four authored XCTest regressions; thirteen source assertions (including the two actual readback callers), staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Apple format/image agreement documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/Xcode/iOS SDK unavailable: formatting/analyze/tests/build and real capture metadata/attachment compatibility unverified. The conservative gate may refuse actual attachment differences and does not independently establish camera optics, sensor cadence or physical speed. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 254 — Android capture terminal-frame reconciliation (draft)

- [x] [PR #257](https://github.com/golamrabbi3/pacelens/pull/257), stacked on [#256](https://github.com/golamrabbi3/pacelens/pull/256): compare the Camera2 sequence completion's terminal frame against one highest observed nonnegative result/failure frame number before admitting the drain. Contradictory evidence aborts without successful finalization. Failure callbacks contribute frame number only, not invented timestamps or result count. Existing wire payload and bounded cadence summary unchanged.
- [x] Five authored JVM regressions; fifteen source assertions, seven numerical fixtures, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Camera2 sequence completion documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build, real high-speed batched callback ordering and actual device finalization unverified. Deliberately reject a clip on contradictory terminal evidence. Agreement does not certify initial/interior callback completeness, encoded correspondence or physical timing. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 255 — Android recording sequence-scoped evidence (draft)

- [x] [PR #258](https://github.com/golamrabbi3/pacelens/pull/258), stacked on [#257](https://github.com/golamrabbi3/pacelens/pull/257): bind the actual repeating-request sequence ID once on its existing callback Handler. Exclude unbound or foreign result, failure and terminal events before cadence mutation or terminal notification. Preserve conservative buffer-loss handling (no sequence ID in that callback), terminal-frame reconciliation, session guard and wire payload.
- [x] Five authored JVM regressions; fourteen source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Camera2 sequence ID and callback documentation. Host Python unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: formatting/analyze/tests/build, actual same-Handler delivery, high-speed batching, callback attribution and device recording unverified. Sequence scoping does not prove complete callback evidence, encoded correspondence or physical timing. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 256 — shared preview template arithmetic optimization (draft)

- [x] [PR #259](https://github.com/golamrabbi3/pacelens/pull/259), stacked on [#258](https://github.com/golamrabbi3/pacelens/pull/258): precompute exact integer-scaled centred seed coefficients for each 9×9 patch. Replace per-candidate statistics allocation and repeated seed sum with local integer accumulators, preserving the original NCC numerator and denominator, candidate order, margins, thresholds, edge and reciprocal checks. No changed matching policy, evidence schema, specialist classifier or confidence claim.
- [x] Two authored Flutter regressions covering perturbed forward/reverse and near-edge scores/margins; independent Python 1,016 seeded random/extreme patch-pair and 9,604 full-grid candidate equivalence checks, two reciprocal fixtures, seven source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host repository suite unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/native SDKs unavailable: formatting/analyze/tests/build and actual runtime memory/latency unverified. No measured performance, identity or physical speed improvement claimed. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 257 — bounded shared appearance candidate retention (draft)

- [x] [PR #260](https://github.com/golamrabbi3/pacelens/pull/260), stacked on [#259](https://github.com/golamrabbi3/pacelens/pull/259): keep only the strongest 26 of up to 2,401 search candidates, in stable descending score/row-major order. At most 25 coordinates can be excluded by the radius-two neighbourhood of the best; the strongest independent alternative is preserved if present. Same full scoring coverage, thresholds, margins, tie/edge and reciprocal decisions, no changed review or wire policy.
- [x] Two authored Flutter dense-search regressions; independent Python 1,000 randomized, six adversarial and three dense full-grid ranking-equivalence cases, eight source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host repository suite unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/native SDKs unavailable: format/analyze/tests/build, actual CPU/latency/allocation measurements and device identity accuracy unverified. Bounded retained metadata is not a measured native memory or runtime guarantee. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 258 — Android finalized recording rotation agreement (draft)

- [x] [PR #261](https://github.com/golamrabbi3/pacelens/pull/261), stacked on [#260](https://github.com/golamrabbi3/pacelens/pull/260): retain the exact MediaRecorder orientation hint through finalization and require matching selected AVC track rotation before sample scan or ownership transfer. Missing rotation is compatible only with a zero hint, as in selected preview. Contradictions reject and clean the scratch clip through the existing failure path. No payload, timestamp or raster size change.
- [x] Four authored JVM regressions; 13 source assertions, 72 independent orientation truth-table cases, staged whitespace and verified base/uploaded Git blob hashes passed. Consulted Android MediaRecorder orientation hint and MediaFormat rotation documentation. Host repository suite unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Kotlin/Gradle/Android SDK unavailable: format/analyze/tests/build, actual extractor rotation metadata, vendor compatibility, device recording and optical alignment unverified. A missing nonzero rotation now refuses a clip. Metadata consistency is not independent sensor/physical timing or optical validation. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 259 — iOS finalized compressed sample geometry (draft)

- [x] [PR #262](https://github.com/golamrabbi3/pacelens/pull/262), stacked on [#261](https://github.com/golamrabbi3/pacelens/pull/261): one fixed H.264 format/raster/full-aperture/square-pixel presentation policy now applies to both the track and every observed compressed sample before PTS reconciliation. Reject absent or contradictory sample format evidence, retain existing bounds, ownership and exact timestamps; no new sample copies or retention.
- [x] Two XCTest regressions authored; 15 source assertions, staged whitespace and verified base/uploaded Git blob hashes passed. Host repository suite unchanged (#217: 361 passed, one skipped, not rerun).
- [ ] Flutter/Dart/Swift/Xcode SDKs unavailable: native tests, analyze/build and real AVAssetReader format compatibility remain unverified. Declared geometry is not bitstream or decoded imagery validation. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

Owner-approved [PR #263](https://github.com/golamrabbi3/pacelens/pull/263) integrated #33–#262 into production/roadmap at 103255b216adfd8af7c085a62ee74cdd6a74060f; 462 commits preserved, host suite 361 passed and one skipped; no native/device validation.

## Increment 260 — selected preview PNG ordering (draft)

- [x] [PR #264](https://github.com/golamrabbi3/pacelens/pull/264), based on [#263](https://github.com/golamrabbi3/pacelens/pull/263): reject interrupted IDAT sequences before creating review identity.
- [x] Regression tests authored; Python verified four fixtures' chunk order, CRCs and inflated payloads; staged whitespace and Git blob hashes verified. Host suite not rerun.
- [ ] Flutter/Dart/native SDKs unavailable: analyze/tests/build pending. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.

## Increment 261 — exact review coverage conflicts (draft)

- [x] [PR #265](https://github.com/golamrabbi3/pacelens/pull/265), stacked on [#264](https://github.com/golamrabbi3/pacelens/pull/264): distinguish conflicting occupied timestamp keys from genuinely unannotated candidates; share deduplicated native conflict detection between diagnostics and exact review queue, with explicit UI count. No point mutation or weakened evidence gates.
- [x] Two regression tests added and existing rounded-collision regression updated; independent Python partition model verified 3,375 combinations (not Dart execution), staged whitespace and verified base/uploaded blob hashes passed. Host full suite not rerun.
- [ ] Flutter/Dart/native SDKs unavailable: format, analyze/tests/build and widget/device verification pending. Remaining native decoder/capture evidence, real calibration/reference, shared identity/specialist tracking and speed, history/export/release. No main changes, merges, publication or physical validation.
