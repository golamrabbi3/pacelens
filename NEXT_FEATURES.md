# Next Feature Roadmap

This roadmap is based on the current PaceLens implementation documented in `FEATURES.md`. The app now has a live calibrated guide-line speed test, native imported-video timestamp inspection, and a synthetic manual analysis flow. The main priority is still turning imported-video inspection into real frame-backed analysis, while hardening the live test that already exists.

## Priority 1: Complete Imported-Video Analysis

### Decode Frames From Imported Videos

Extract real frames after `NativeVideoInspector.inspect()` succeeds. Draft iOS and Android selected-preview sources are the first increments; see `DEVELOPMENT_PROGRESS.md` for its boundaries and verification checklist.

- Implement a platform-backed `VideoFrameSource`.
- Return selected frames or compact thumbnails without continuously streaming full-resolution video through `MethodChannel`.
- Preserve native presentation timestamps for every decoded frame.
- Acceptance: imported videos can show real frame imagery in calibration, ball selection, tracking, and replay screens.

### Calibrate On Real Video Frames

Draft preview-only calibration now renders decoded imagery and places endpoints in the bounded upright preview raster. Complete verified source-coordinate mapping and indexed navigation before using it for speed estimation.

- Display a decoded frame in `CalibrationScreen`.
- Store calibration against actual video dimensions.
- Keep the current side-on linear calibration validation.
- Acceptance: users can tap known-distance endpoints on imported footage.

### Select The Ball On A Real Release Frame

A draft manual preview annotation editor now allows user-placed object centres on actual returned previews with exact identity and review status, but does not yet assert release-frame semantics or feed the estimator. Complete indexed navigation and verified source geometry/timing next.

- Add frame step controls or a simple scrubber around the release moment.
- Save the first real `BallObservation` from user input.
- Show timestamp and frame index while selecting.
- Acceptance: imported-video analysis no longer depends on synthetic observations.

## Priority 2: Manual Tracking On Real Frames

### Frame-by-Frame Correction UI

Draft per-point review and correction now request the saved actual timestamp and display the marker only if the preview identity matches. Continue with indexed frame stepping and validated observations.

- Add previous/next frame navigation.
- Support tap-to-place ball center instead of numeric-only editing.
- Keep accept/reject/uncertain/delete controls.
- Acceptance: users can manually create a valid observation set from imported footage.

### Frame-Backed Replay

Draft reviewed-sample replay now uses selected exact-identity imagery, with
accepted-only read-only markers and optional paced review that pauses on
uncertain, rejected or unresolved samples. It is not continuous
playback; verify native source geometry/timestamps before a full trajectory
overlay or timing-accurate replay.

- Overlay trajectory and highlighted ball point on actual frames.
- Reuse `TrajectoryPainter` for annotation layers.
- Keep playback lightweight by sampling or caching frames intentionally.
- Acceptance: replay visually verifies the measured delivery against the source video.

## Priority 3: Harden The Live Speed Test

### Live Measurement Diagnostics

Expose why the live guide-line test is waiting, rejected, or complete. Draft completed crossings now retain an immutable observation summary with actual timing-source label, entered distance, direction, count, largest gap, entry/exit brackets and peak motion coverage.

- Draft: show completed crossing distance, movement coverage, detected direction and interpolated elapsed crossing time. Draft typed failure diagnostics now distinguish invalid/unsupported frames, timing/layout discontinuities, competing regions, excessive motion and interrupted crossings; verify guidance and recovery on device.
- Add clearer warnings for poor lighting, too much scene movement, and missed guide-line crossings.
- Draft live detector rejects competing changed regions with a shared bounded component scanner; verify rejection/recall on fast objects and independent device fixtures before claiming identity continuity.
- Draft camera sampling rejects malformed/unsupported plane layouts and encoding changes; verify actual Android/iOS image layouts, range, orientation and latency before release.
- Acceptance: users can understand and correct failed live attempts without reading logs.

### Save Live Results

Draft schema v3 adds a separate typed live-result SQL store in the existing Drift database, with bounded indexed pages. Draft explicit save is connected to the completed snapshot, with separate bounded live history, read-only evidence detail and versioned live JSON export; execute the v1/v2 migration and store tests with the supported SDK. Do not invent a video URI, nominal FPS, release speed or confidence.

- Draft: separate live guide record type and SQL table; no placeholder legacy fields.
- Draft: store distance, elapsed time, direction, speed, timing/observation evidence and warning context through the typed store; draft explicit screen save with stable ID, sanitized retry and immutable warnings; mismatched snapshots sharing an ID are rejected without overwrite. Draft arithmetic consistency gates completion, storage and export; SDK verification pending.
- Keep the current privacy rule: no video bytes stored.
- Draft: browse separate bounded live-result pages and read-only crossing evidence with saved warnings; explicit refresh/retry.
- Draft: distinct versioned live JSON report with exact measurement provenance; reused clipboard/document export actions. Validate device export and SDK regressions.
- Acceptance: completed live speed tests can be reviewed later in `HistoryScreen`.

## Priority 4: Automatic Tracking Assistance

### Classical Imported-Video Ball Tracker

Implement a non-cloud tracker behind `BallTracker`.

- Start with template matching or frame differencing around the manually selected ball.
- Use manual corrections as override points.
- Mark low-confidence, occluded, or interpolated observations explicitly.
- Acceptance: the app proposes an imported-video trajectory that users can correct before calculation.

### Tracking Quality Diagnostics

Expose quality warnings before results.

- Flag too few points, large sideways residual, irregular spacing, low confidence, and rejected outliers.
- Show which points were excluded from the final estimate.
- Acceptance: users understand why an estimate failed or degraded.

## Priority 5: Native Capture And AR Depth

### Native High-Speed Recording

Draft metadata-only capability query now refuses invented Android size/rate pairs and claims of timing stability; Android has draft native channel commands; iOS initialization still fails explicitly. Verify media/session timing before exposing native capture.

- Draft: bounded Camera2 result cadence callback and strict optional native
  stop-response summary; connected to an internal recording engine only.
- Draft: exact fixed-rate profile/AVC capability preflight, private-cache
  MediaRecorder surface, bounded recording configuration, lifecycle and
  container finalizer; used by the isolated session engine.
- Draft: single encoder-surface standard/constrained Camera2 session,
  permission check, fixed AE request, observed sequence drain, device-close
  gate and bounded handler deadlines.
- Draft: Android channel bridge, strict selection/orientation, one process
  worker/attempt lease, Activity pause/cleanup cancellation and one unclaimed
  result.
- Draft: debug Android fixed-profile capture test, explicit permission,
  start/stop collection, managed clip discard and stale result checks;
  explicit live preview back action awaits shutdown. No viewfinder or release UI.
- Draft: stamped shared local-file inspection and temporary retained clip
  handoff into manual frame preview; exact release, dedicated scratch recovery.
- Android next: verify preview exclusivity across system navigation,
  recovery and release on devices; optional durable user-controlled clip
  retention/deletion. Device-test channel races, session/encoder negotiation, frame timing
  and sensor-to-encoded-frame correspondence including batched metadata/loss.
- iOS: AVFoundation high-frame-rate capture with configured frame duration.
- Record motion/stability score when available.
- Acceptance: supported devices can record footage usable by the same import/analysis pipeline.

### AR-Depth Sampling

Turn the current AR-depth contracts into a real native sampling path.

- Android: implement ARCore depth/world-position sampling or keep unsupported with a stricter platform gate.
- iOS: implement ARKit scene-depth/world-position sampling where supported.
- Feed native samples into `ArDepthSpeedEstimator`.
- Acceptance: AR-depth mode can produce tested samples on at least one supported device class, or it is hidden until supported.

## Priority 6: Accuracy, Validation, And Reporting

### Measurement Validation Suite

Add repeatable fixtures for known-speed clips and edge cases.

- Include low FPS, duplicated timestamps, dropped frames, re-encoded video, noisy tracking, and poor side-on calibration fixtures.
- Expand tests around `SpeedEstimator`, frame extraction, calibration, and inspection parsing.
- Acceptance: estimator and frame-source changes are checked against known expected ranges.

### History Detail And Export

Draft read-only detail and versioned JSON clipboard export now cover existing stored fields. Draft history now queries indexed 50-result pages with a stable time/ID cursor. Draft Android/iOS user-selected JSON document export is implemented; validate device picker behavior and byte integrity, add missing result provenance, and execute database migration and pagination regressions on the supported Flutter SDK.

- Draft: show saved warnings, calibration distance, source URI, confidence, nominal FPS and saved time. Timestamp diagnostics and live-measurement metadata are not yet stored.
- Draft: explicit copyable JSON with stored speed, confidence, warnings, nominal FPS and calibration context; source URI field omitted. Draft Android/iOS document export uses the same report; include actual frame count/timing only when recorded.
- Do not include video bytes unless that is explicitly added later.
- Acceptance: users can review or share the measurement context, not just the final speed.

## Suggested Build Order

1. Imported-video frame extraction.
2. Real-frame calibration.
3. Manual ball selection and correction on real frames.
4. Frame-backed replay.
5. Live measurement diagnostics and history saving.
6. Classical imported-video tracker assistance.
7. Native high-speed recording.
8. AR-depth sampling only after a real supported-device implementation is chosen.


## Current timestamp navigation gate

- Draft: native compressed-sample PTS candidate scan and validated bounded Dart index.
- Draft: opt-in timestamp loading and strict previous/next candidate navigation;
  mismatched actual timestamp refuses the preview and editing. Exact candidate
  selection does not assert source frame indexing or sensor timing.
- Draft: explicit start/end selection from saved accepted preview points;
  ordered inclusive window with no inferred release/impact or physical time.
- Draft: exact-identity sparse accepted-point replay, manual stepping and
  paced review; no interpolation or original-speed playback.
- Draft: Android decoder-raster crop, rotation and decimation geometry
  reported and validated; incompatible geometry refuses annotation writes.
- Draft: local-file metadata continuity checks invalidate changed/unavailable
  sources before further preview editing or replay. Stronger immutable
  source identity and device file-access validation remain necessary.
- Draft: bounded display-only preview zoom/pan for calibration, annotation
  and replay; original image coordinates remain unchanged. Device gesture
  and rendering validation pending.
- Draft: measurement-window review counts, longest accepted timestamp gap
  and candidate-time coverage; no speed or tracker confidence inferred.
- Draft: explicit sequential exact-identity recheck of calibration and all
  accepted window points; one request at a time, no retained image cache.
- Draft: shared calibrated trajectory math using position and observed time
  without invented frame indexes or tracker confidence. Existing recorded
  estimator delegates to it; imported previews remain isolated.
- Next: verified iOS geometry, Android device orientation/pixel-aspect and
  native timestamp equivalence, then calibrated estimation with explicit
  quality gates. Unknown geometry is preview-only.
- Validate platform-specific media timeline/edit-list behavior, VFR, rotation,
  reordered samples, duplicate timestamps, memory and error handling on devices.
  Compressed sample PTS is not proof of decoded-frame availability or sensor timing.
- Draft: robust projected-position residual filtering and post-rejection
  measurement duration gates. Validate thresholds, acceleration, occlusion,
  identity switches and confidence against reference/device recordings before
  production estimates; imported-video estimates remain disabled.
- Draft: Android extractor-track and selected decoder-output sample-aspect
  evidence, compatibility checks and agreed-aspect discrete coordinate
  helper. Device non-square pixel/crop/rotation tests, iOS mapping and
  physical calibration remain required; do not treat missing or agreeing
  metadata as validated sensor/scene geometry.
- Draft: preserve rational native presentation times through candidate
  retrieval, saved identity and coverage checks; reject distinct times
  sharing a rounded navigation key. Device media timeline/edit-list and
  sensor-time verification still required.
- Draft: local bounded manual-seeded preview template matcher and decoded
  luma adapter with explicit next-candidate review, single retained preview,
  cancellation and stale seed checks. Execute regression tests and tune
  appearance thresholds on device recordings before enabling
  automatic/specialized modes.

- Draft: strict rational presentation-time regression shares the existing
  calibrated projection and fit without rounding navigational timestamps
  into its time axis. Report native candidate matches separately from
  legacy rounded matches in manual-window diagnostics.
- Draft: after exact recheck of the current immutable plan, guarded mapped
  calibration and accepted native-time points prepare a shared internal
  trajectory. Refuse missing source stamp, native candidates or agreeing
  Android geometry/aspect; show input-preparation status only.
- Draft: decimation-aware projected sample-step filter floor, post-filter
  candidate coverage, excluded timestamps, native retained duration/gaps,
  boundary retention and minimum projected displacement checks. Inclusive
  30 ms minimum retained span and 100 ms maximum retained adjacent gaps
  are checked against exact rational PTS, not floating-point diagnostics.
- Draft: retained net-direction backtrack, perpendicular span and shared
  projected fit residual with sample-step warnings in the manual panel.
- Draft: compare fixed-position textured scene patches against the calibration
  preview during exact recheck; report observed appearance disagreement or
  insufficient evidence, never a camera-stability pass.
- Draft: bounded signed integer preview offsets with distributed patch
  consensus; withhold ambiguous, poor-fit or search-edge results. This is
  not validated background landmark or physical camera motion evidence.
- Draft: one-bin mapped calibration and retained explicit boundary sensitivity
  range; no accuracy interval, automatic recalibration or speed.
- Next: measured localization uncertainty and verified background/scene
  stability and physical timing evidence without inferring tracking confidence. Verify geometry
  and native timing on devices and validate thresholds against reference
  measurements before exposing a speed. iOS geometry remains unknown.


- Draft: iOS restricted local inspection on a single background worker,
  bounded compressed-buffer prefix, exact shared rational rounding and
  conservative duplicate/reordered timestamp diagnostics. Verify AVFoundation
  error/timeout behavior, media edit lists and reordered samples on device;
  decoded raster geometry and sensor timing remain unverified.


- Draft: selected iOS H.264 full-aperture luma plane decode with exact
  rational PTS, explicit integer decimation/rotation mapping and unknown
  aspect. Verify upper-left buffer orientation, AVAssetReader edit-list/
  seek behavior, PNG row ordering, padded stride, aspect attachments,
  mixed mapped/unmapped navigation and memory on devices. Extend supported
  formats only with equivalent evidence; imported speed remains disabled.


- Draft: iOS explicit track-format and selected-buffer aspect reports with
  positive integral spacing validation and shared rational comparison.
  Verify actual AVFoundation metadata propagation, non-square pixels, missing
  and conflicting reports, raster orientation and exact recheck on device.
  Agreement alone does not establish geometry or speed accuracy.


- Draft: exact integral iOS fixed-rate format candidates and strict
  re-enumerating resolver. Next configure selected format and equal native
  durations in an owned AVCaptureSession, verify readback, implement bounded
  local recording with real sample timing/drop evidence and lifecycle
  cancellation. Device verification required before enabling capture.


- Draft: owned iOS video-only session preparation with device lock,
  exact format/duration and output readback and actual sample geometry guard.
  Next implement serial sample PTS/drop evidence, bounded local writer,
  stop/drain/interrupt lifecycle and ownership, camera permission bridge
  and device verification. No iOS recording is enabled.


- Draft: serial iOS delivered-sample observer and exact rational interval/drop
  evidence. Next connect it to a single session/AVAssetWriter owner with
  bounded backpressure, explicit writer acceptance and terminal failure,
  interruption/cancellation, stop/drain/finalization and file PTS verification.
  Keep delivered, accepted-by-writer, encoded and sensor timing distinct.
  No iOS capture or physical accuracy is enabled by this primitive.


- Draft: bounded iOS staged AVCAssetWriter primitive, original PTS append,
  distinct admission evidence and async terminal result. Next implement
  private scratch allocation/free-space, owner-level wall-time/size limits,
  serial capture/observer/writer integration, interruption and stop/drain,
  stale completion cleanup, actual finalized media inspection/reconciliation
  and device tests. No recording UI or sensor-rate claim yet.


- Draft: iOS single private capture scratch lease, capacity preflight,
  cooperative size check, conservative orphan recovery and cleanup retry.
  Next connect the owner and periodic wall-time/size checks, expose storage
  refusal to the user, terminate/drain writer before release, reconcile
  finalized media, integrate cancellation/permissions and validate on device.
  Complete app/dependency privacy manifest audit before release.


- Draft: prepared-session sample sink and staged writer connected to the
  same serial queue and exact format/lease; single fault and separate
  delivered/accepted evidence. Next implement session owner start/readback/
  arm, periodic storage/wall-time checks, interrupt/cancel/stop/detach/drain,
  stale completion and lease cleanup; reconcile actual file PTS before
  handoff. Native/device verification still required.


- Draft: internal iOS capture run start/readback/arm, cooperative 8-second
  wall and 250 ms size/readback monitor, notifications, stop/detach/drain,
  cancellation and staged lease cleanup. Next implement finalized MP4
  inspection/reconciliation, process-level run ownership, foreground
  cancellation/permission and channel/UI handoff; validate native behavior
  and timing on device. Platform-call/finish latency remains unbounded.


- Draft: full bounded iOS compressed-file reconciliation against every
  writer-admitted rational PTS and exact geometry/track checks; separate
  verifier queue with cancellation invalidating success and retained lease.
  Next process-level run owner, foreground permission/lifecycle,
  platform-specific delivered/writer/encoded evidence contract, channel/UI,
  device validation and reference testing. Actual decoding/sensor cadence
  and physical speed remain distinct.


- Draft: process-scoped iOS capture owner with generation, single pending
  collect, exact release, dispose waiting for terminal and cleanup retry.
  Next foreground/permission and engine lifecycle bridge, platform-specific
  delivered/writer/encoded evidence contract, debug channel/UI and retained
  preview handoff; validate native and physical timing separately.


- Draft: validated compact version-1 iOS capture evidence map separating
  delivery, writer acceptance and reconciled compressed-file observations;
  exact rational endpoints and nullable interval evidence. Next strict
  Dart parser, foreground permission/engine lifecycle bridge, native
  channel/retained preview/UI, device and reference validation.


- Draft: Dart iOS evidence parser with exact rational consistency and
  optional recording envelope validation. Next foreground permission and
  engine lifecycle bridge, native debug recording channel, retained
  preview handoff/UI, device and reference verification.


- Draft: active-scene generation, explicit native video permission flow
  and shared owner/run authorization checks; cooperative foreground-loss
  cancellation preserves collected leases. Next engine detach and debug
  native channel (main-thread result generation guard and stale-clip
  release), retained preview handoff/UI, device/reference validation.


- Draft: shared iOS owner client isolation, exact preview retention and
  cleanup, and validated compact recording response envelope. Next
  register the debug-only Flutter plugin with engine detach and
  main-thread/stale-result handling, safely quiesce retained preview
  readers before detach cleanup, enable debug UI and validate on device.


- Draft: debug-only iOS recording channel with engine client/reply tickets,
  explicit permission/start/stop/discard and detach cleanup. Next safely
  coordinate in-flight inspection/preview readers, expose retain/release,
  enable debug route and status diagnostics; validate on Apple hardware.


- Draft: process-wide read admission fence for native inspection and
  selected preview workers, engine-local reply scope and capture cleanup
  quiescence. Next connect exact retain/release and detached retained
  clip disposal through the fence, enable debug iOS route and diagnostics;
  verify device/reference and lifecycle behavior.


- Draft: debug iOS exact-URI preview retention and fenced release/detach,
  with owner-scoped cleanup and pending-disposal coordination. Next wire
  the debug iOS UI and status diagnostics, validate on Apple hardware,
  and continue automatic tracking, calibrated speed and release QA.
  Failed detached cleanup may require process restart/orphan recovery.


- Draft: shared debug-only native capture entry gate now accepts bounded
  exact-format iOS candidates and displays delivered/writer/encoded
  evidence without inferred sensor FPS. Next expose real native terminal/
  interruption status (no fabricated progress), improve cleanup recovery,
  run native/Flutter/device lifecycle and reference tests, and continue
  automatic tracking, calibrated speed and release QA. Release iOS capture
  and imported speed remain disabled.


- Draft: iOS debug client-scoped terminal-state query and bounded UI
  polling, no fabricated progress or sensor cadence. Next improve cleanup
  retry and lifecycle recovery, run SDK/device/reference validation,
  and continue automatic tracking, calibrated speed and release QA.


- Draft: shared debug cleanup acknowledgement/retry state and iOS
  same-client foreground-disposal join. Next make Android disposal await
  actual terminal worker/file cleanup (current acknowledgement is not
  completion), validate lifecycle/native builds on hardware, and continue
  automatic tracking, calibrated speed and release QA.


- Draft: Android dispose waits for terminal worker delivery and known
  staged-file deletion, quarantines failed deletion and supports retry.
  Next distinguish confirmed Camera2 close/recorder cleanup from terminal
  timeout and preparation failures; improve retained-reader teardown,
  verify hardware/native builds, and continue tracking and speed QA.


- Draft: Android unconfirmed Camera2 close, recorder/surface release and
  preparation scratch deletion quarantine capture until process restart.
  Next retained-reader teardown and native close/callback race validation,
  SDK/device/reference tests, automatic tracking, calibrated speed and
  release QA. No physical closure or accuracy claim.


- Draft: Android retained clip client isolation and process-wide native
  reader admission fence for explicit release and engine detach. Next
  validate close/callback races, failed detached cleanup and device behavior;
  unretained cleanup/read coordination, automatic tracking, calibrated speed
  and release QA remain pending.


- Draft: Android pending/collected clips hold the process capture lease;
  retained and unretained deletion share a bounded reader-fenced batch.
  Next improve detached retained failure handling and startup orphan
  recovery; verify native close/callback and device races, tracking,
  calibrated speed and release QA.


- Draft: Android detached retained deletion joins in-flight cleanup and
  retries once under the same fence; exhaustion quarantines capture.
  Next coordinate startup orphan recovery with readers, validate native
  callback/device races, tracking, calibrated speed and release QA.


- Draft: Android first-capture private scratch recovery is reader-fenced,
  retryable on failure and generation-checked before camera open. Next
  native callback/device validation, automatic tracking, calibrated speed,
  SDK/reference tests and release QA.


- Draft: internal three-preview bounded motion candidate detection with
  rational adjacent candidate checks, scene-change and overflow rejection.
  Next integrate sequential exact-source retrieval and explicit initial
  candidate review, then identity continuity, specialized modes and speed
  quality; SDK/device/reference validation remains pending.


- Draft: preview session retrieves both adjacent exact rational samples
  under one busy gate and local-source checks, keeps the middle preview,
  and disposes temporary imagery before the next request. Next expose
  explicit candidate review and cancellation with current-frame/workflow
  rechecks; then identity continuity, specialized tracking, calibrated
  speed, performance and SDK/device/reference validation.


- Draft: calibrated preview motion-region review UI, explicit selection
  and uncertain draft correction/save, cancellation and stale result
  checks. Next improve reliable visual region localization/overlay,
  identity continuity, specialized modes, calibrated speed, SDK/device
  and reference validation, performance and release QA.


- Draft: numbered motion-region outlines, selection highlight and
  exact-frame/zoom/pan display checks. Next prioritize identity continuity
  with conservative association and explicit ambiguity fallback; then
  specialized profiles, calibrated speed, performance, SDK/device and
  reference validation, and release QA.


- Draft: next-sample appearance assistance now checks adjacent accepted
  movement with exact-rational interval and inclusive 0.5–2 ratio vetoes
  before floating-point prediction, plus track-snapshot invalidation. Next use verified image evidence to strengthen continuity
  (including ambiguous matches, occlusion and appearance change), add
  bounded multi-sample review and specialized profiles, calibrated speed,
  performance and SDK/device/reference validation.


- Draft: exact earlier accepted preview reread and independent patch-link
  recheck precede the movement consistency veto. Next close stale-draft
  save races, strengthen ambiguity/occlusion handling, bounded multi-sample
  review and specialized profiles, calibrated speed and SDK/device/reference
  validation.


- Draft: review-bound point saves, including exact proposal/scan provenance
  and active editor workflow/frame guards. Next strengthen ambiguity and
  occlusion handling, bounded multi-sample review, specialized tracking,
  calibrated speed, performance and SDK/device/reference validation.


- Draft: reciprocal appearance veto on next-sample and adjacent reviewed
  links; rejects reverse ambiguity and returns to manual review. Next add
  explicit lost/occluded state and bounded multi-sample review, specialized
  tracking, calibrated speed, performance and SDK/device/reference validation.


- Draft: frame-bound typed interruption review and explicit exact-sample
  skip without a fabricated point. Next add bounded multi-sample review
  and explicit continuity-gap evidence (without guessed coordinates),
  specialized profiles, calibrated speed, performance and device validation.


- Draft: explicit unresolved review gaps survive navigation and veto a
  spanning evidence window. Next bounded multi-sample review, gap-aware
  trajectory and replay diagnostics, specialized tracking, calibrated speed,
  performance and SDK/device/reference validation.


- Draft: chronological unresolved-sample replay and gap-aware candidate
  coverage, without double counting or predicted markers. Next bounded
  multi-sample tracking review, specialized profiles, calibrated speed,
  performance and SDK/device/reference validation.


- Draft: bounded manual review queue (eight unannotated native-indexed
  candidates) and explicit gap marking independent of appearance failure.
  Next bounded automatic candidate proposals with independent seed review,
  specialized profiles, calibrated speed, performance and device validation.


- Draft: four-sample human-gated assisted sequence; each accepted proposal
  must be explicitly saved before another request. Next specialized profile
  integration, calibrated speed readiness, performance and SDK/device/
  reference validation.

- Draft: imported profile snapshot and fail-closed preview assistance policy. Next implement evidence-supported specialized tracking, calibrated speed, performance, SDK/device/reference validation and release QA.

- Draft: debug-only projected rate gated by complete reviewed candidates, native-rational recheck, mathematical quality and positive zero-offset scene evidence. Next validate geometry/timing and reference speed on devices, review thresholds and release/result policy, develop specialized trackers, performance and QA.

- Draft: portable debug validation evidence export from a complete current recheck. Next collect real-device/reference datasets using the report, validate geometry/timing and rate thresholds, specialized tracking, release/history eligibility, performance and SDK/device QA.

- Draft: background computation for imported motion and reciprocal appearance checks with busy/source/cancellation fences. Next profile on real devices, optimize scene evidence rechecks, implement validated specialized tracking, calibrated speed release eligibility and QA.

- Draft: independent local decoded-frame PTS reference comparison for exported
  debug reports; collect same-clip probe outputs and actual device reports,
  investigate exact timebase disagreement, geometry/identity and physical
  reference speed. Continue specialized trackers, release eligibility and QA.

- Draft: bounded scene sampling/translation recheck computation moved off the UI isolate; source stamp fencing covers worker completion. Next measure native-device latency, memory and cancellation responsiveness, validate scene gates against real evidence, implement specialized tracking and production result/history eligibility.

- Draft: specialized imported profiles offer explicit human-seeded shared
  appearance review with local source-stamp guard; no unseeded motion scan
  or classifier in these profiles. Next validate object-specific datasets,
  target localization/identity, timing, calibrated speed, release and device QA.

- Draft: surface actual reciprocal patch evidence alongside a human-reviewed
  proposal, not an identity probability. Next calibrate tracking/identity
  quality on labelled real sequences, improve object-specific localization,
  and validate SDK/device/reference performance and physical speed.

- Draft: exact native-rational positive assistance gap gate before decoding
  neighbors and during matching/continuity. Next validate thresholds, native
  sensor cadence, object-specific tracking, performance and physical speed
  eligibility on device/reference data.

- Draft: known unresolved predecessor veto and exact manual recovery without
  patch matching; a fresh reviewed adjacent pair can restart assistance.
  Next labelled occlusion/identity testing, specialized localization,
  native/device timing and physical speed eligibility, performance and QA.

- Draft: Android capture-result evidence card and exact span/extrema contract
  validation. Next compare per-device result evidence and independently
  decoded PTS, validate native sensor/encoded cadence and release capture
  performance; physical speed, specialized tracking and QA remain pending.

- Draft: Android captures retain up to 2400 complete fault-free exact relative
  result offsets, with strict channel/export/host validation and independent
  relative decoded PTS comparison (descriptive only). Next verify channel
  round-trip on Android and collect actual same-clip timing/association data.

- Draft: iOS capture evidence and local comparator require extrema to fit
  the writer span when all adjacencies are observed, even with drops.
  Partial coverage allows a positive unobserved span; no continuous
  cadence is inferred when any drop notification exists.

- Draft: local iOS capture comparison now checks every decoded raster
  against the reported fixed encoded size, with mismatch/coverage diagnostics.
  Next verify native sample format/raster behavior and real device evidence;
  legacy summary-only supplied references remain explicitly limited.

- Draft: local iOS capture format checks now veto otherwise matching timing
  and raster for unexpected total stream count, non-H.264 codec or nonidentity
  stream display matrix (including reflections). Next use real device clips
  to assess decoded geometry and native clean-aperture/format invariants.

- Draft: native channel, Flutter debug report and host reader preserve the
  bounded version 2 exact accepted writer PTS sequence and detect interior
  decoded retiming even when the existing summary agrees. Version 1 remains
  summary-only. Next verify SDK compilation, channel round-trip and actual
  device evidence against independently decoded references.

- Draft: explicit portable native debug capture metadata report for both
  platforms, with exact time/count encoding and absent-data handling. Next
  compare actual device reports to independent encoded/decoded references,
  validate physical timing, capture performance, speed eligibility and QA.

- Draft: bounded seeded attempt evidence with exact requested/retained PTS,
  terminal outcomes, continuity-vetoed matches and first committed human
  dispositions, independently compared with decoded references and optional
  same-target labels. Paired raw/accepted errors use identical visible-label
  subsets and report unavailable comparisons separately. Draft local PNG
  bundles and digest-bound explicit annotation compiler now produce exact
  v1 target labels retaining the clip SHA-256 for exact local comparison;
  legacy labels and external references remain digest-unchecked. Draft Tk
  visual point authoring uses those verified
  actual frames and explicit visibility; graphical desktop verification is
  pending. Draft paired independent-review agreement now compares only exact
  exported frames and jointly visible immediate decoded pairs without
  inferring consensus. Optional bounded bundle reproduction now checks
  exact re-decoded PNG digests (not general pixel equivalence). Next collect
  representative same-target/occlusion
  clips and actual independent reviews, evaluate identity and confidence
  without invented detections, then validate specialized tracking, native
  timing, physical speed, performance and production release eligibility.

- Draft: supplied-reference target-label comparison checks actual reported
  per-frame raster dimensions in the calibration/window and marks old
  stream-only references explicitly. Next collect real independently
  decoded device references and representative object annotations; validate
  geometry, identity, confidence, specialized tracking and physical speed.

- Draft: retained seeded attempts now flag differing reported preview
  digests at the same exact PTS and withhold affected localization/review
  errors. Next investigate actual device decoder repeatability and image
  identity against independent evidence, then assess specialized tracking,
  confidence, calibrated speed and production readiness.

- Draft: saved appearance provenance checks independent decoded adjacency
  and rounded-key uniqueness before scoring proposal/review errors, including
  historical seeds outside the measured window. Next collect independent
  native decoded and labelled target evidence, assess specialized identity,
  occlusion, confidence, calibrated speed and release eligibility.

- Draft: independent historical seed raster evidence gates saved appearance
  scoring even outside the measurement window; old stream-only references
  remain explicitly unchecked. Run the added host regressions when the local
  executor is restored; then collect actual independent device/reference
  evidence for tracking, confidence, physical speed and release QA.


- Draft: saved appearance comparison now flags conflicting retained preview
  digests at exact PTS and excludes affected proposal/review errors. Verify
  actual decoder repeatability, independently annotated identity/confidence,
  native timing, calibrated physical speed and release QA on devices.


- Draft: supplied-reference labeling enforces reported native window
  candidate and accepted counts, matching local comparison eligibility.
  Collect actual device and independently decoded clip/label data to establish
  native repeatability, identity, confidence, calibrated speed and release QA.


- Draft: standalone projected-rate evidence now independently reproduces
  retained span and gap from exact exported PTS and explicit exclusions.
  Native frame association, device timing, independent labels, physical
  speed references and release verification remain outstanding.


- Draft: standalone rate verification now independently checks retained
  projected-trajectory shape and residual math. Collect independent
  device/scene/target evidence, physical speed references and actual
  platform build and release QA rather than treating math as validation.


- Draft: independent debug grid-step and one-bin sensitivity reproduction
  now checks the app's reported calibration perturbation ranges.
  Physical uncertainty, decoder repeatability, identity/confidence and
  actual platform build/device validation remain outstanding.


- Draft: host projected-rate verification checks robust retained membership
  against exact reported points and PTS with explicit numerical-boundary
  disagreement status. Actual independently labelled tracking, native
  time association, physical reference validation and release QA remain.


- Draft: host verifier now checks mathematical quality issue flags from
  complete retained summaries. Native decoder/measurement association,
  independent tracking evidence and physical reference/device release QA
  remain required.


- Draft: available debug rate verification now rejects contradictory
  exported gate evidence while identifying omitted legacy gates.
  Actual native device/reference data and physical/identity validation
  are still required before release or history eligibility.


- Draft: available scene provenance now checks feasible reference-patch
  voting and exact reported comparison-time semantics. Independently
  reproduce the actual decoded reference/target scene patches and collect
  native device/physical reference evidence before asserting eligibility.


- Draft: local supplied-preview scene pixel reproduction checks bounded
  pixel-level scene math against the available report. Add a safe native
  debug export path for exact preview artifacts, then validate independently
  decoded source/scene correspondence and real device/physical references.

- Draft: exact preview bundle staging backend now streams report-matched
  PNGs into a private temporary directory. Wire explicit debug-only
  consent, current-snapshot gating, user-controlled local transfer and
  cleanup after transfer/cancel; validate on devices before claiming readiness.

- Draft: current-snapshot debug staging and deletion controls now use the
  app-private cache and explicit user action. Implement bounded archive
  or document-picker local transfer and abandoned cache recovery; verify
  actual native platform builds and device/reference evidence.

- Draft: bounded preview archive backend and strict host reader added.
  Wire explicit native document-picker transfer with private archive
  ownership/cleanup and lifecycle gating; perform actual Dart/device
  verification, crash recovery, independent decoded and physical QA.

- Draft: Android archive document transport added. Connect the staging
  controller and explicit consent UI, clean temporary transfer artifacts,
  add iOS transport and abandoned cache recovery, and verify on devices.

- Draft: Android staged preview archive UI and controller now perform explicit
  user-selected save, current-snapshot/source-stamp gating and normal transfer
  cleanup. Add iOS transport, process-death/abandoned cache recovery and real
  device/provider verification; do not infer physical accuracy.

- Draft: iOS debug archive transport now uses an independent bounded native
  picker copy and shared file-export lifecycle. Verify native builds and
  document providers, implement abandoned private cache recovery on both
  platforms, and collect independent decoder/device/reference evidence.

- Draft: Android process-wide lazy preview cache recovery now precedes real
  staging. Implement equivalent iOS recovery for Dart bundles and independent
  native picker copies, then verify actual cache layouts, interruption and
  device/provider behavior. Physical reference validation remains pending.

- Draft: both mobile debug archive flows now recover recognized abandoned
  private evidence on next staging (including independent iOS picker copies).
  Verify real platform cache layouts, interruption/provider behavior and
  device/reference evidence. Consider launch-time recovery only after
  validating process ownership and the existing lazy recovery.

- Host archive/source luma comparison independently checks selected
  rational PTS and reported grid pixel differences on bounded local clips.
  Collect actual native archives and corresponding local clips; examine
  decoder range/geometry differences before claiming source correspondence.
  Extend explicit per-frame geometry evidence and physical reference QA.

- Draft: accepted preview records now report their own size and geometry;
  host archive/source comparison distinguishes explicit geometry from legacy
  calibration hypotheses and withholds unmapped frames. Extend independent
  scene/rate/timestamp gates to cross-check these fields, add downsampled
  grid cases, and collect real native archives, timing and physical references.

- Host rate/scene/timestamp/label diagnostics now cross-check explicit
  compatible-preview geometry, preserving legacy/partial provenance.
  Extend source luma tests to downsampled and additional rotation/range
  cases, then collect actual native archives and physical reference data;
  Flutter/native builds and device QA remain required.


- Host raw luma extraction now validates the actual selected Y-plane
  checksum, reports decoded range/format and signed differences, with
  verified synthetic full-range 180/270-degree crop/decimation coverage.
  Collect actual native preview/source pairs, compare reported native
  output range explicitly (do not guess Android range), validate
  independent target labels and physical measurements, and run native QA.

- Draft native decoder-range metadata now accompanies mapped previews and
  host diagnostics distinguish RGB-derived Android luma from iOS grayscale
  preview values. Verify actual device outputs; reproduce Android's
  reported renderer color matrix/range and chroma sampling independently
  before interpreting RGB-derived discrepancies. Physical reference and
  platform build/release QA remain outstanding.

- Renderer matrix, matrix-selection provenance and effective range are now
  carried through Android preview identity and archive diagnostics in draft.
  Next: independently extract checksum-verified chroma planes, reproduce
  the reported conversion and compare RGB pixels; collect real device
  archives and complete platform/physical verification.

- Host diagnostics now verify all three decoded YUV checksums and compare
  Android RGB reconstruction when explicit renderer evidence is available.
  Synthetic lossless full and limited range cropped/rotated tests pass.
  Next: expand independent BT.2020 and decimation coverage, clarify
  renderer-vs-luma aggregate reporting, collect real native archives and
  device/reference measurements, and finish mobile builds/release QA.

- Host RGB aggregate coverage and explicit RGB exit criterion now separate
  renderer agreement from legacy luma agreement. Synthetic BT.2020 limited
  range, 270-degree crop/decimation and two-axis chroma coverage added.
  Next: collect real device archive/source pairs, evaluate source format
  and native decoder differences; improve native timing/tracking and
  physical reference validation, platform builds, performance/release QA.

- Draft reciprocal appearance review admission and host attempt evidence
  now reject below-threshold successful claims and exact over-limit gaps.
  Collect independent target labels and actual native preview archives to
  calibrate identity/confidence and evaluate false matches; implement
  further shared tracking improvements with reviewed identity continuity,
  not inferred specialist classification. Native timing and physical
  reference validation, platform builds and release QA remain outstanding.

- Draft: saved appearance review seed/target geometry is now exported and
  checked against exact recheck membership, with incompatible historical
  raster mappings excluded from host localization. Next extend explicitly
  consented bounded evidence archival for historical/rejected pairs and
  collect actual native/reference sequences, then evaluate shared tracking,
  timing, calibrated speed and release readiness.

- Draft opt-in private staging now supports eligible extra review pairs.
  Host source comparison can independently check these archived members
  separately from measurement frames. Next collect real native archives,
  compare independent source/target labels and device timing, verify mobile
  consent/cancellation/transfer, and evaluate shared tracking, calibrated
  speed and release readiness.

- Saved appearance diagnostics now permit independent historical seed
  labels and paired seed/proposal localization without admitting outside
  labels to the measurement window. Collect actual independently annotated
  archives and quantify seed-versus-proposal errors by profile; native
  cadence, shared identity tracking, physical speed and release QA remain.

- Paired seed/target displacement diagnostics now separate endpoint bias
  from movement error for qualified saved and retained attempt labels.
  Gather real independently labelled source/device sequences, quantify
  coverage and error by profile/outcome, validate native cadence and
  geometry, then evaluate shared identity tracking, calibrated physical
  speed and platform/release readiness.

- Exact sparse source-frame export can now select known rational saved
  seed/target PTS for independent review and PNG reproduction. Next collect
  real native archives and paired independent labels, using prespecified
  sampling where population claims are intended. Validate native timing,
  shared identity continuity, specialist tracking, calibrated speed and
  platform/release readiness.

- Draft manual-review queue distinguishes same-rounded-key native PTS
  conflicts from genuinely completed indexed review. Verify real mobile
  boundary deletion/reselection, unresolved-marker recovery, exact native
  frame retrieval and replay on device; continue shared tracking identity
  checks, calibrated speed, native capture timing and release QA.

- Draft explicit unresolved-marker rebinding now supports recovery from
  a same-rounded-key native PTS conflict without accepting a point or
  clearing the unresolved gate. Verify exact retrieval, stale-snapshot
  guards, recovery/replay and subsequent manual acceptance on devices;
  collect independent labels, validate shared tracking, native cadence,
  calibrated speed and release readiness.

- Draft Android finalized capture now checks compressed PTS beyond the
  first two samples and exposes bounded extractor-order evidence on the
  native stop response. Draft Dart parsing/display/export and independent
  compressed packet summary comparison exist; execute Android SDK/device
  tests and sensor-to-encoded reconciliation with verified reference timing.
  Compressed samples are not decoded observations.

- Draft Dart channel, debug display and portable capture report now retain
  bounded Android compressed PTS inspection as a distinct optional domain.
  Host validation and same-snapshot FFprobe packet-summary comparison now
  keep demux, extractor, decoded and sensor order separate. Next collect
  actual Android clips/reports, independently check extractor timestamp
  quantization and order, reconcile sample identity and execute native,
  Flutter and device QA.

- Draft: shared calibration consistency rejects contradictory stored
  scale/direction and invalid endpoint or frame geometry before a speed
  fit. Execute Flutter regressions and validate real mapped coordinates,
  camera placement, independently measured distances and reference speeds
  before enabling imported-video speed results.

- Draft: recorded-style estimator now rejects invalid presentation-key
  bounds and excessive post-filter gaps using the existing shared 100 ms
  policy. Verify SDK regressions and real native timestamp provenance,
  source/target identity and physical reference speed before replacing
  the synthetic-only result workflow.

- Draft reviewed-sample replay now fences paced advancement against the
  shared preview seek revision and current exact identity, including a
  completed external seek to the same image. Execute Flutter regression
  and real-device navigation/lifecycle checks; no original-speed playback
  or tracking support is implied.

- Draft selected-preview comparison reports a nonpromoting common-phase
  hypothesis for integer microsecond report PTS. Collect actual local
  clip/report pairs and independently reconcile exact sample identity and
  platform quantization; do not treat compatibility as verified timing.

- Draft live motion grid coordinates now retain original source-raster
  positions rather than rescaling sampled endpoints. Verify image-stream
  orientation, preview letterboxing/crop, actual guide alignment and
  calibrated reference crossings on devices before accuracy claims.

- Draft live guide overlay now shares the fitted camera preview widget
  rectangle and camera-state aspect updates; execute widget regressions
  and device checks for portrait/landscape, stream rotation, crop and
  actual calibrated guide alignment. Widget layout is not proof of physical
  alignment or measurement accuracy.

- Draft live guide geometry continuity fence stops the active measurement on
  observed camera orientation, preview-size or availability changes, even
  between image callbacks; execute SDK/device regressions and verify
  stream-to-preview orientation, crop and physical reference geometry.
  Controller state cannot certify sensor timing or an unobserved rotation.

- Draft live guide callbacks now reject delivery through closed or
  invalidated run registrations and latch a reported stream termination.
  Already-active streams refuse restart; failed stream start attempts
  cleanup. Execute Flutter/device lifecycle tests, including delayed
  native delivery, start/stop failures and navigation, and validate
  frame-associated orientation, optical mapping and independent timing.

- Draft exact Android native-time requests skip nonmatching decoder output
  including greater PTS; Flutter refuses unequal or absent returned rational
  PTS on either platform. Test real B-frame/reordered, duplicate, VFR and
  missing samples on Android/iOS; independently verify decoder selection,
  bounded failure behavior, source geometry and sensor timing.

- Draft iOS native-time intent survives both native preview retrieval
  paths and rejects nonmatching actual CMTime before PNG encoding.
  Execute XCTest/Flutter regressions and test mapped and unmapped
  retrieval on actual reordered/VFR/edited clips, decoder and image
  generator failure bounds, raster identity, and physical reference timing.

- Draft iOS mapped preview error boundary now distinguishes reader
  failure from completion, and refuses fallback after exact-request
  mapped scan exhaustion. Verify framework status transitions, real
  edit-list/reordered/VFR retrieval and deadline behavior; the free-seek
  and unsupported-mapping generator path still needs bounded native
  execution evidence.

- Draft Android timestamp candidate scans share the cooperative inspection
  budget: selected-track setup, sample reads/advance (including end of
  stream), cleanup and payload construction must finish within the total
  budget; the scan retains its eight-second and 12,000-candidate caps.
  Verify native timing and failure behavior on devices; cooperative
  checks cannot interrupt blocked platform calls.

- Draft import-screen lifecycle guard snapshots the active workflow and
  measurement profile before opening the picker. Disposed screens cannot
  start inspection or commit its result; a changed workflow is preserved
  and the user must choose again. Debug synthetic import is disabled while
  a pick or inspection is pending, and outdated preview cards are hidden.
  Execute widget and native picker/navigation regressions.

- Draft preview calibration commits now use the same current editor context
  fence as point review, including active workflow, mode, session, exact
  frame identity and seek revision. Replacement calibration refreshes
  the editor rather than silently retaining old draft points. Execute
  widget/device regressions; this is not physical calibration validation.

- Draft manual review mutations now bind point deletion to the reviewed
  workflow/session and point snapshot, including current editor frame;
  boundary selection binds the displayed frame and seek revision, and
  clear-window actions bind the reviewed track. Outdated callbacks cannot
  delete corrections or select a different displayed frame. Widget
  execution and physical measurement validation remain pending.

- Draft replay and evidence entry actions bind the current review session,
  calibration, track and profile; stale callbacks cannot start work or
  overlap replay and recheck. Closing binds the specific controller; a
  stale close cannot dispose a later review. Stale/busy/invalidated
  evidence retries are refused before native requests. Execute SDK and
  device regressions; this is not verified physical measurement.

- Draft free seek, timestamp index loading and exact candidate navigation
  are bound to the rendered session, reviewed state and seek revision.
  Candidate opens also require the same loaded index and membership;
  stale controls cannot disrupt replay or request frames after disposal.
  Saved unresolved-marker review checks the current reviewed track.
  Verify device and widget behavior before treating navigation as validated.

- Draft assistance entry and mode changes now validate the rendered editor
  or navigation context, including seek revision and exclusive replay/recheck
  ownership. Saved unresolved marker navigation also requires the current
  seek revision. Widget regressions are authored, not executed; physical
  identity, decoder timing and tracking remain unverified.

- Draft cancel controls now belong to their individual suggestion, assisted
  review run or motion scan and preview session. An obsolete callback cannot
  cancel a replacement request or mutate a disposed screen. Cancellation
  remains cooperative; the current native request may finish before the
  busy gate releases. Execute the authored widget and native lifecycle
  regressions before release.

- Draft cooperative cancellation checks now extend through native frame
  capability and source-stamp preflights for assistance, evidence recheck
  and archive capture, plus neighbor preflight for motion scans. A stopped
  operation must not launch a new decoder call. Already-dispatched frame
  retrieval still drains through the existing busy gate; identity and
  source-stamp verification remain independent of cancellation.

- Draft exact saved-frame replay now shares the native dispatch guard:
  disposed review controllers or stale review tracks cannot launch a decoder
  call after capability/source-stamp preflight. The shared session remains
  reusable after the abandoned seek. Already-dispatched requests still drain
  through the existing busy gate; this is not native cancellation.

- Draft paced replay pause now prevents a not-yet-dispatched decoder request
  during capability/source preflight, including a synchronous pause during
  the play notification. Manual retry remains available; an already-started
  native request still drains normally. The evidence cancellation regression
  now explicitly waits for native dispatch before asserting in-flight behavior.

- Draft evidence review withdraws an earlier matched result when the local
  source is invalidated. The review panel observes shared session changes,
  hides obsolete match progress, prompts reimport, and refuses retry until a
  valid session exists. Staged private bundle cleanup is still available.

- Draft evidence recheck now releases controller ownership even if the
  verification or trajectory preparation unexpectedly throws. Retain only
  already-confirmed progress, withdraw match/derived evidence, and allow
  a fresh check of a still-current source. Diagnostic copy is generic and
  does not expose private file details.

- Draft Android finalized-recording inspection shares the existing twelve-
  second cooperative worker budget across file/extractor setup, selected
  metadata, compressed PTS scan and release. Its separate eight-second and
  12,000-sample scan limits remain. Device verification is required; a
  cooperative deadline cannot interrupt blocked native calls or certify FPS.

- Draft iOS finalized-recording inspection enforces its existing eight-second
  cooperative deadline across asset setup, validated metadata, reader setup,
  every compressed sample read, reader cleanup and final evidence publication.
  The validated exact asset duration is reused rather than reread late.
  Execute XCTest/device checks; no hard runtime or sensor timing guarantee.

- Draft iOS imported-video prefix and full candidate scans now share a
  twelve-second cooperative total inspection budget, including setup, cleanup
  and payload assembly; the eight-second scan caps, 1,800 prefix and 12,000
  candidate limits remain. Native calls may block; verify on real devices.

- Draft iOS imported presentation evidence rejects source CMTime values
  already marked rounded, including same-value exact preview targets and
  free seeks. The microsecond navigation key may still round a verified
  rational sample; container-duration conversion is unchanged. Execute
  XCTest and validate actual AVAssetReader/image-generator time flags.

- Draft Android selected preview requires the same positive selected-track
  duration domain as timestamp candidates. Reject out-of-range requests,
  queued compressed PTS and nonempty decoded frame PTS before encoding;
  preserve exact and free-seek selection within the domain. Validate actual
  decoder output, edited clips and metadata inconsistencies on devices.

- Draft iOS imported inspection, timestamp indexing and selected decoding
  now require exactly one unprotected video track (separate audio is allowed).
  Pass the admitted track to mapped decoding; reject multiple tracks before
  asset-wide image generation rather than associating another track's image
  with the indexed PTS. Test real single/multi-track and edited clips; track
  admission alone does not certify frame identity.

- Draft iOS imported presentation bounds now require both rational PTS
  before the asset duration and a rounded navigation key strictly below
  the published rounded duration. Reuse one duration snapshot through
  each inspection/index/decode operation; never clamp an out-of-domain
  key or change its source rational time. Test fractional duration ends
  and edited media on devices; selected-track range validation remains.

- Draft iOS imported media now checks the selected track's half-open
  timeline range in addition to the existing asset/navigation bounds.
  Free leading seeks remain admissible but returned evidence must lie
  within the track; exact requests and trailing seeks outside it fail.
  Pass one range snapshot through mapped decode including native reader
  range, compressed scans and generator output; verify edited/delayed
  tracks, real decoder behavior and coverage before release.

- Draft Android selected decoding now reconciles every nonempty non-config
  output PTS with one not-yet-consumed compressed timestamp submitted in
  the current decode attempt. Reject unknown or duplicate output and
  repeated input PTS, preserving reordered exact/free selection; retain
  at most the existing 2,400 decode iteration count of timestamp keys.
  This does not establish whole-file PTS uniqueness or verify actual
  decoded imagery; exercise real codec/B-frame and duplicate clips.

- Draft iOS imported compressed scans and mapped decode now require
  valid, ready single-sample buffers with exact rational agreement between
  source and output presentation timestamps; mapped output also requires
  an accessible image. Reject shifted/rounded output rather than relabel
  or fall back after contradictory evidence. Test real trimmed/edited
  and reordered clips; asset-wide generator output has no sample-buffer
  source/output comparison and remains independently unverified.

- Draft iOS mapped selected-frame scanning now retains at most 600 rounded
  timestamp keys from the observed decoded prefix, rejecting repeat keys
  (including distinct rational times with identical navigation keys) before
  returning a selected image. Reordered distinct keys remain admissible.
  Recheck reader status after each candidate; failure or cancellation cannot
  fall back to an unmapped image. This observes only the scanned prefix, not
  whole-file uniqueness, and the unmapped generator remains unverified.

- Draft Android import inspection, compressed timestamp navigation and
  selected decoding now admit exactly one identifiable video track using
  the same bounded-by-deadline enumeration, rather than silently selecting
  the first of several video tracks. Separate audio/metadata tracks are
  permitted; a missing/blank track media type or multiple video tracks
  fails before selection. This avoids ambiguous asset-level capture-rate
  attribution, but does not establish exact decoded-frame identity.

- Draft Android selected-frame decoding records input EOS only after the
  empty native end marker is queued. If output EOS is observed, require
  input EOS and every submitted compressed PTS to be consumed, including
  the last nonempty output if it is selected. Reject contradictory or
  incomplete drains before encoding/returning the selected frame; empty
  EOS carries no timestamp evidence. Early successful selections retain
  their bounded prefix behavior and do not imply a completed drain.

- Draft Android decoded YUV420 previews validate all three active plane
  extents before any cropped/decimated read: unit luma pixel stride,
  matching chroma strides, ceiling half-size chroma, nonoverlapping rows
  and accessible final active byte using the actual buffer position/limit.
  Permit missing padding after the last active row; refuse row aliases or
  truncated unsampled pixels rather than accepting a plausible thumbnail.
  Actual native plane layout and source geometry still require device tests.

- Draft Android selected YUV previews now require identical pre-rotation
  image/output-format raster dimensions and crop. Convert the selected
  buffer format's inclusive right/bottom coordinates to the image's exclusive
  crop extent only after bounds validation; absent keys mean full raster,
  partial or inconsistent keys fail before sampling/encoding. This
  deliberately rejects ambiguous decoder layouts rather than publishing
  mapped geometry. Actual vendor padding/crop behavior and pixel mapping
  remain unverified on devices.

- Draft iOS mapped selected-frame decoding now verifies each observed
  decoded sample's own video format description against its image with
  Core Media's format/image agreement API before recording its PTS or
  reading the selected raster. Missing or contradictory format/image
  evidence fails rather than entering the unmapped fallback. The
  separate track-grid eligibility and unmapped behavior for genuinely
  unavailable mappings are unchanged. Native format/attachment behavior
  and actual source geometry remain unverified on devices.

- Draft iOS fixed-rate capture now shares exact source/output presentation
  agreement with imported samples. The delivered-sample sink refuses
  shifted, rounded or invalid output timing before writer admission; the
  actual writer independently requires agreement, and finalized compressed
  sample reconciliation uses the same native rational gate before comparing
  against admitted source offsets. No retiming or synthetic samples are
  introduced. This rejects inconsistent framework timestamps, not proof of
  sensor exposure or physical cadence; actual capture and file behavior
  remain unverified on devices.

- Draft iOS capture now shares the mapped decoder's native video-format
  and image consistency check. Valid, ready, single-sample image evidence
  must agree with its own format description before the existing fixed
  dimensions/pixel-format/plane-count checks at both the delivered-sample
  sink and writer. Mismatches stop capture rather than admitting the frame.
  No new image copy, geometry claim or physical capture validation;
  real device metadata and attachment compatibility remain pending.

- Draft Android capture completion now compares the Camera2 sequence's
  reported terminal frame number with the highest observed result or
  failure frame number of the attempt. A missing or contradictory
  terminal frame aborts the recording before successful finalization,
  rather than publishing an apparently drained prefix. Capture failures
  remain separate diagnostics and supply no timestamp. The check uses
  one bounded frame-number maximum; actual callback completeness, encoded
  correspondence and sensor cadence remain unverified on devices.

- Draft Android recording cadence now binds the sequence ID returned by
  the repeating request on its existing callback Handler. Only matching
  result, failure and terminal events contribute to the cadence or drain
  decision; unbound and foreign IDs are ignored. Buffer-loss callbacks
  expose no sequence ID and still conservatively invalidate continuity.
  Actual callback delivery, high-speed batching and native recording
  remain unverified; this does not establish sensor or encoded timing.

- Draft shared seeded preview appearance matching precomputes exact
  integer-scaled centred luma coefficients once per accepted patch. Each
  candidate reuses them, removes the per-candidate statistics object and
  repeated template sum, and retains the original NCC numerator,
  denominator, search order, thresholds, margins and reciprocal gate.
  This reduces explicit hot-loop allocation and work without changing
  the review protocol. Flutter runtime/device performance and target
  identity accuracy remain unverified.

- Draft shared seeded matching now retains only the 26 strongest
  candidates per search in stable score/row-major order. The excluded
  radius-two neighbourhood has at most 25 coordinates, so the strongest
  independent alternative is still available whenever one exists.
  The original appearance diagnostics, search coverage, edge rejection,
  tie order and reciprocal decisions stay unchanged. This bounds retained
  candidate metadata rather than native raster memory; actual latency
  and allocation measurements still require the Flutter/device SDK.

- Draft Android recording finalization verifies the encoder's original
  cardinal playback orientation hint against the finalized selected
  video track's reported rotation before scanning samples or transferring
  clip ownership. Missing rotation is compatible only with a zero hint,
  matching the existing selected-preview default. Contradictory metadata
  rejects the scratch clip rather than guessing raster orientation.
  This is metadata agreement, not proof of actual sensor orientation,
  optical mapping or device-specific extractor behavior.

- Draft iOS finalized capture inspection now requires each compressed sample's
  own format description to agree with the fixed H.264 raster, full clean
  aperture and square-pixel presentation required of the track. Missing or
  inconsistent format evidence aborts readback before PTS reconciliation.
  This checks declared geometry, not compressed bitstream integrity, decoded
  imagery or optical/sensor accuracy. Native format compatibility remains
  unverified on devices.

- Draft selected-preview PNG validation now requires all IDAT chunks to
  be consecutive, even if an intervening ancillary chunk is otherwise
  valid. Contiguous split payloads and ancillary metadata before or after
  the sequence remain admissible; malformed containers cannot become
  review identities. Pixel decode, CRC and native behavior remain
  separate validation boundaries.

- Draft manual review coverage distinguishes occupied rounded keys with
  conflicting native timestamps from genuinely unannotated candidates.
  The window diagnostics and exact-sample queue share one deduplicated
  conflict rule, including unresolved markers alongside reviewed points.
  No conflicting point is silently changed, no sample is inferred, and
  no new speed result or device validation is claimed.
