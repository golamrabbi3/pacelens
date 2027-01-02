# PaceLens

PaceLens is a Flutter MVP for estimating cricket-ball or moving-object speed from mobile camera input using local processing only.

**PaceLens provides experimental camera-based speed estimates. Results depend on camera placement, frame rate, lighting, calibration, timestamp quality, tracking accuracy, object visibility, and perspective. It is not a certified radar-speed measurement system.**

## Current State

The project currently has two active product paths:

1. A live local speed test that uses the device camera, bounded frame differencing, and two calibrated guide lines to estimate speed without saving video.
2. An imported-video analysis pipeline with native timestamp inspection and draft selected-frame previews, preview-only calibration, manual object annotation/review, explicit measurement-window selection and draft exact reviewed-sample replay. The draft shared preview also provides bounded zoom/pan for point placement and review without creating higher-resolution data. Draft opt-in sample navigation checks returned native rational presentation time as well as the microsecond navigation key; manual-window diagnostics compare accepted point gaps and candidate coverage; a bounded sequential identity recheck can reopen calibration and accepted measurement previews; automatic tracking and calibrated speed estimation from imported video are not complete.

The app also keeps a synthetic debug analysis path for validating the manual analysis workflow end to end.

## Implemented Features

- Home navigation for live measurement, imported-video analysis, saved results, setup guidance, and debug synthetic analysis in debug builds.
- Camera setup guidance plus Android/iOS advertised 60 FPS or higher capture candidates; metadata does not verify recording or sensor cadence.
- Live camera preview using the Flutter `camera` plugin.
- Draft local changed-region detection over bounded luma grids rejects multiple qualifying regions rather than choosing the largest; draft stride-aware sampling rejects malformed or unsupported camera layouts rather than synthesizing pixels. Typed live rejection guidance distinguishes invalid frames, discontinuity, ambiguous motion and interrupted crossings. Live motion centroid and extent now use the sampled source pixel indices and original raster width rather than stretching the reduced grid. The guide overlay is now fitted to the same widget bounds as the camera preview, with aspect updates from camera state. A draft live measurement fence interrupts a run on any observed camera device/preview orientation change, preview size change or invalid preview state, even if the state returns before the next image callback. Native image-stream rotation, crop and alignment with those visible guides remain unverified.
- Calibrated guide-line speed estimation from a user-entered real-world distance, with draft completed-crossing evidence (distance, direction, preview-arrival timing, observed gaps and motion coverage). Draft arithmetic checks reject contradictory crossing speed and impossible bracket/count evidence before completion, storage or export.
- Experimental AR-depth mode UI and Dart estimator contracts. Native AR-depth sampling is not implemented yet, so Android and iOS report it as unsupported.
- Local video selection with `file_selector`.
- Native imported-video metadata and timestamp inspection:
  - Android: `MediaMetadataRetriever` and `MediaExtractor`.
  - iOS: `AVAsset`, `AVAssetTrack`, and `AVAssetReader`.
- Timestamp support checks for FPS, monotonic timestamps, duplicated timestamps, irregular frame spacing, and likely re-encoding warnings.
- Synthetic high-FPS moving-dot fixture for manual calibration, ball-point correction, speed calculation, replay, and saved-result testing.
- Drift-backed local result history with draft bounded 50-result pages, read-only detail, explicit versioned JSON clipboard reports and draft Android/iOS system-document JSON file export. Draft typed live-result storage, explicit save from a completed live crossing with identical-retry confirmation and conflict rejection, separate bounded live history, read-only evidence detail and distinct versioned live JSON clipboard/document export also exist in draft. Video bytes are not stored; the report omits the source URI field.

For a route-by-route inventory of implemented features, current MVP limits, and test coverage, see [`FEATURES.md`](FEATURES.md).

For the prioritized next implementation slices, see [`NEXT_FEATURES.md`](NEXT_FEATURES.md). For the stacked draft implementation and verification checklist, see [`DEVELOPMENT_PROGRESS.md`](DEVELOPMENT_PROGRESS.md).

## Architecture

```text
lib/
├── app/                 # Material app, router, theme
├── core/
│   ├── errors/          # Explicit analysis errors
│   ├── math/            # Calibration, projection, statistics, units
│   ├── platform/        # Camera, video inspector, and AR-depth channels
│   └── storage/         # Drift database
├── domain/
│   ├── entities/        # Camera, video, observations, calibration, results
│   └── services/        # Speed estimators, trackers, frame-source contracts
└── features/            # Home, setup, recording, import, calibration, tracking, replay, history
```

Native code lives in:

- `android/app/src/main/kotlin/com/w3artists/pacelens/MainActivity.kt`
- `ios/Runner/AppDelegate.swift`

## Platform Capability Model

Flutter does not assume that one plugin exposes identical high-speed capture on every device.

Android uses a Kotlin `MethodChannel` backed by Camera2 capability queries. It enumerates advertised back-camera constrained high-speed ranges and standard MediaRecorder output sizes whose reported single-stream minimum frame duration permits the AE range's upper FPS; no invented size/rate pairs.

iOS uses a Swift `MethodChannel` backed by AVFoundation format and frame-rate-range enumeration. Draft fixed recording candidates identify exact integral 60–240 FPS upper endpoints from native durations on bounded rear wide-angle NV12 formats; the session-local format token is revalidated by an internal resolver. A draft internal AVFoundation session configuration validates permission, format/duration readback and single native video output geometry. It is not connected to the iOS channel or UI; capture/recording remain disabled. Both platforms report timing stability as unverified; Android may declare the sensor elapsed-realtime clock domain.

Android has a draft native high-speed recording channel connecting standard or constrained single-surface Camera2 sessions, private-cache silent AVC output, and capture-result cadence. Android debug builds provide an explicit fixed-profile capture test in camera setup, camera permission, start/stop collection and clip discard. The collected test clip can now enter shared local-file inspection and manual frame preview/calibration using a temporary retained source lease; it is deleted after preview. No live viewfinder or verified speed, and native capture remains device-unverified and hidden in release UI. iOS native recording is exposed only through a draft debug route for exact native fixed-format candidates; release capture remains unsupported. The live guide-line test uses camera preview image streams instead of native high-speed recording.

Imported-video inspection is native on both platforms and returns compact metadata/timestamp diagnostics. Draft iOS inspection now accepts only local MOV/MP4/M4V URIs, runs off the UI thread with one active scan, and uses bounded compressed-sample timing diagnostics with the same rational rounding as selected previews. Android import inspection now uses the shared compressed-sample metadata gate and a twelve-second cooperative worker budget, with at most eight seconds for scanning 1,800 samples. A known positive track duration bounds sampled PTS. Nonadjacent duplicate or reordered PTS suppress interval-derived FPS; capture and format nominal FPS remain metadata. Android import inspection now runs on a single worker with process-wide admission and main-thread read-fence completion; a detached engine drops the reply without releasing the read fence prematurely. The cooperative checkpoints cannot interrupt blocking media calls or release the read fence before cleanup. These are prefix observations, not verified decoded-frame or sensor timing. Do not stream full-resolution video frames continuously through `MethodChannel`.

## Running

Run from the repository root:

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
flutter run
```

## Known Limitations

- The live guide-line test is an experimental local estimate and depends on fixed camera placement, visible object motion, lighting, and accurate guide-line distance.
- Native high-speed recording is not complete.
- AR-depth sampling is not implemented natively on Android or iOS.
- Imported-video previews, session calibration and manual point review are draft implementations; native device validation, indexed decoding and source-coordinate mapping are incomplete. Bounded native compressed-sample timestamp candidates can be navigated in the draft preview UI; they are not verified decoded-frame indices. Android draft decoder-raster geometry and optional extractor/decoder sample-aspect reports are checked for consistency; iOS draft full-raster H.264 selected-frame decoding can report explicit decoded luma geometry for exact rational sample matches with supported orthogonal transforms; other previews remain unmapped. iOS draft pixel-aspect reports now come from the track format description and selected decoded pixel buffer attachment, when explicitly present and valid. Missing or conflicting reports remain preview-only; agreement may reflect propagated metadata, not independent device or optical validation. Local-file metadata checks now require reimport on a detected source change; they do not prove immutable media identity.
- Automatic cricket-ball tracking for imported footage is not wired into the UI. Draft manual-seeded next-candidate assistance proposes uncertain points for explicit review only, with no automatic acceptance. Both appearance links require the candidate patch to independently match back to the original seed within 2 preview pixels, with the same ambiguity and boundary gates. When the immediately preceding sample also has an accepted point, its exact saved preview is re-read, its patch must match the current accepted position, and an exact-rational movement consistency veto can reject the next appearance match; without adjacent history the suggestion is marked appearance-only. A draft motion-region review in calibrated preview tracking retrieves both exact adjacent samples sequentially against checked local-file metadata, preserving the middle preview. Numbered changed-region outlines follow the preview zoom/pan. The user can choose a region, correct its uncertain draft point and explicitly save it; no object classification, identity or automatic acceptance. If a match fails on an exact target, the draft explicitly shows tracking interrupted and permits manual placement or a one-sample exact skip with an explicit unresolved-frame marker (no coordinate). A measurement window spanning an unresolved marker cannot enter evidence recheck until the sample is accepted or the window is narrowed. Exact replay includes unresolved, uncertain and rejected saved frames without an accepted marker and pauses paced review; coverage distinguishes unresolved from other candidate states. A draft queue exposes up to eight unannotated native-indexed times in a complete window for exact manual review; any eligible unannotated exact sample may be marked unresolved. Optional assisted review now requests at most four next samples, and only continues after explicitly saving the current exact proposal as accepted. No automatic reacquisition or occlusion classification. Device/reference validation and automatic/specialized tracking remain pending.
- The synthetic debug path is still the only full manual recorded-video analysis path. Draft shared trajectory math now prepares mapped manual inputs after an exact saved-image recheck when mapped geometry, agreeing sample-aspect reports and rational candidate values are available. Draft quality checks show post-filter retention, sample coverage, elapsed gaps, mapped sample resolution, retained backtrack, perpendicular span, projected fit residual and one-bin mapped calibration/boundary sensitivity without exposing speed. The exact recheck also reports fixed-position scene appearance changes and bounded coherent integer preview offsets where distributed calibration-frame texture is sufficient; neither certifies camera stability. Imported speeds remain disabled; reference/device validation is pending.
- Linear calibration assumes a stationary side-on camera and motion approximately parallel to the calibration line.
- No 3D reconstruction or broadcast-footage analysis is attempted.
- Speeds are hidden when recorded-video analysis confidence fails.

Draft iOS capture includes delivered-sample PTS/drop evidence (bounded
constant state) and a staged writer with bounded sample admission and
unchanged PTS append. Neither establishes sensor or encoded-file cadence. Draft private cache leases provide capacity checks, scoped cleanup
and staged size validation. The internal sample sink now connects delivered
cadence to the staged writer on one sample queue. A draft internal run now
starts and stops the prepared session, checks readback and cooperative
wall-time/size limits, and handles cancellation and staged cleanup. Draft
finalized compressed-file checks now reconcile exact writer-admitted PTS
with every encoded sample. An internal process owner now serializes start,
collect, cancellation and exact clip release; foreground/channel integration,
UI and device validation remain pending. A draft internal evidence contract
now separates exact delivered, writer-admitted and reconciled encoded PTS
and counts; draft Dart parsing checks exact rational consistency and
recording metadata. Draft foreground access now invalidates scene tokens
and cooperatively cancels uncollected work; permission UI, engine lifecycle
and native channel integration remain pending. Draft client-scoped clip
ownership now separates retained preview leases from generic disposal;
a compact validated recording response is ready for channel integration.
A draft debug-only iOS recording channel connects explicit permission,
start, stop/discard and engine disposal. Draft native reader fencing
now waits for inspection/preview workers before capture cleanup. The debug
channel supports exact retained preview leases and fenced release/detach;
the shared debug UI now offers eligible iOS profiles and displays distinct
delivered/writer/encoded sample evidence with exact PTS intervals. A bounded
debug iOS status query distinguishes pending, finalized, failed and inactive
owner snapshots without claiming real-time recording or sensor FPS. The
shared debug controller waits for native cleanup acknowledgement before
retry, and exposes explicit cleanup retry if the call fails. iOS joins
same-client foreground cancellation until owner cleanup returns. Android
now waits for the worker terminal callback and known unretained clip
deletion; a failed deletion keeps its lease for explicit retry. A draft process-wide quarantine now distinguishes unconfirmed Camera2 close,
recorder release and preparation scratch cleanup errors; capture requires a
full process restart instead of reporting cleanup success. Android draft
retained-preview cleanup waits for admitted inspection and selected-frame
workers, blocks new reads during deletion and scopes release to the owning
engine. Pending/collected Android clips now share the reader fence and keep
the process capture lease until confirmed deletion or preview transfer.
Detached retained cleanup gets one bounded retry without reopening native
reader admission; an exhausted retry blocks capture until process restart.
First Android capture now waits for reader-fenced private scratch recovery;
failed recovery stays retryable and cancelled attempts cannot open the camera.
Native execution and device validation are pending.

## Privacy

Processing is local. The app does not use cloud APIs, hosted AI services, analytics SDKs, accounts, or video upload behavior. Video bytes are not stored inside the Drift database.

The app displays the installed version from `pubspec.yaml` on every page. Release builds may check Google Play or the Apple App Store for a newer published version and show an update button when one is available. That check sends the app package identifier to the relevant store; it does not upload video or analysis data.


Draft preview saves now require the active editor session, exact frame and seek revision, calibration and track snapshot. Corrected appearance or motion drafts retain their original review provenance; a replaced review cannot become a manual save. Flutter/device validation remains pending.

Imported preview drafts now retain the measurement profile chosen at import. Automatic enables generic human-reviewed motion/appearance assistance; the six specialized profiles support explicitly seeded shared appearance review with source stamp, described below. Manual remains point-only. No specialized classifier or speed/accuracy claim.

Debug builds can now show a calibration-axis projected rate only for a fully reviewed, rechecked native-indexed window with conservative mathematical and scene evidence gates. This is not a physical speed measurement or a release/history result; device/reference validation remains pending.

Debug rechecks can export a compact JSON validation snapshot on explicit request, including exact native PTS, review coordinates, preview fingerprints, geometry and withheld-rate reasons. No path or video bytes are exported and no production speed/history result is created. Device/reference validation is still required.

Draft imported-video motion-region and reciprocal template matching run through a bounded background computation worker on native Flutter targets. The session still owns native decoding, cancellation, source checks and one outstanding request; profiling and SDK/device execution remain pending.

Run `python3 tools/verify_preview_validation.py path/to/report.json` locally (Python 3.9+; standard library only) to independently reproduce an available debug projected rate from its exported rational PTS and discrete preview geometry. Withheld rates stay withheld. This checks numerical consistency only, not eligibility, fingerprints, timestamps, scene stability, tracking identity, or physical accuracy.

When trajectory quality includes both `retainedSpanSeconds` and
`longestGapSeconds`, the verifier also independently reconstructs the
retained exact rational PTS subset from ordered accepted points and explicit
excluded keys, checking count, ordering and both numeric summaries. It
returns `retainedTiming` only when these reported fields exist and agree;
withheld reports remain withheld, and legacy reports without either field
retain their previous output. A single retained point (or none) has zero
span and gap. This is report-internal timing arithmetic, not independent
decoded PTS or sensor timing verification.

If the reported quality includes `shape`, the same retained subset is
used to reproduce cumulative backward displacement relative to the net
direction, perpendicular span and projected-fit residual RMS in the
reported aspect-corrected plane. All three reported numbers must agree.
Explicit null shape is accepted only for fewer than two retained samples;
legacy reports without the shape field retain their existing output.
The additive `retainedShape` is arithmetic consistency only; no tracking
identity, optical calibration or physical accuracy is established.

When present, the verifier independently checks the reported
`projectedSampleStepMetres` and `oneBinEditScenario`: enumerate up to
81 bounded pairs of calibration endpoint bin edits, reject invalid
calibrations (less than 40 aspect-corrected pixels or over 1 metre/pixel),
and reproduce scale-factor and signed endpoint ranges. An excluded
measurement boundary withholds the endpoint range. Legacy absence
stays absent. These are local mathematical sensitivity scenarios, not
confidence intervals or physical uncertainty bounds.

With reported sample-step evidence, the host also reproduces the
retained-index filter using exact projected positions and rational PTS:
fewer than six points keep all, otherwise disjoint long-baseline pair
slopes, median intercept and MAD use the larger of two sample steps
and 4.5 MAD. Inconsistent declared exclusions away from the numeric
threshold reject the report. `retainedFilter` reports exact host
exclusions and near-threshold keys; a mismatch confined to these keys is
explicitly `boundarySensitiveDisagreement`, not exact filter agreement.
The narrow numerical tolerance accounts for possible floating-point
roundoff, not physical uncertainty. Other diagnostic checks still use
the declared retained subset, and legacy reports without sample-step
evidence retain prior behavior.

When all retained timing, projected sample-step and shape fields exist,
the host additionally reproduces the declared mathematical quality issues:
minimum four retained points, 30 ms span, both boundaries retained,
maximum 100 ms adjacent gap, sufficient displacement, backtracking,
perpendicular span and fit residual. Native timing thresholds use exact
reported PTS; geometric near-threshold disagreements are explicitly marked
in `qualityIssues` and unrelated missing/extra/duplicate flags reject.
Partial legacy summaries do not imply a complete issue check. This
does not reproduce overall rate eligibility or verify physical accuracy.

For available debug rates, the verifier also checks optional exported
gate evidence: stable/non-reencoded timestamp metadata and source-stamp
presence, zero nonaccepted/unresolved counts, unique calibration/accepted
recheck identities and counts, compared zero-shift scene summary, and
the reproduced one-bin direction range against the signed fit.
`availableReportGates` distinguishes reported consistency from omitted
legacy gates. A contradiction rejects even a mathematically matching
rate. Withheld rates remain withheld. Report claims are not authenticated;
the host cannot establish actual source stamps, image rechecks, camera
stability, decoder timestamps or physical eligibility.

For available rates with the scene provenance fields, the host also checks
that the reported textured reference patch count (6–16) is feasible for
the bounded four-by-four patch grid and search radius, that zero changed
patches have no worst timestamp, and that the largest zero shift retains
the first non-calibration comparison's actual reported key. Partial
provenance rejects; legacy summaries mark `sceneProvenance` as
`notReported`. These checks are necessary conditions, not independent
verification of the pixels, scene texture or camera stability.

### Local scene-pixel reproduction (draft)

If the original upright native preview PNGs have been collected separately
(e.g. through debug instrumentation), place the exact encoded bytes in a
private local directory as `<timestampUs>.png`. In a debug mobile build,
after a complete current recheck of a stamped source with exact native
times and at most 64 unique previews, the review panel offers **Stage
private PNG bundle**. This explicitly writes the exact PNGs and paired
`report.json` into a fresh app-private temporary directory, without
automatic transfer. Copy the displayed folder with device debugging tools
while the review is open, then use **Delete staged previews**. Leaving
the review attempts cleanup; a killed process or cleanup failure may
leave private cache artifacts. A system document-picker transfer and
crash recovery are still pending. Staging a withheld report does not
make its rate available. For an available debug report with full scene
provenance, run:

```sh
python3 tools/verify_preview_scene_pixels.py report.json preview-png-directory
```

The tool requires FFmpeg and up to 64 unique previews, each at most 640
pixels per axis and 4 MiB encoded. It checks exact reported PTS/key and
SHA-256, decodes opaque RGBA from a private temporary copy, and reproduces
the app luma formula, textured patch grid, changed patch counts, bounded
translation votes, and first-maximum timestamp semantics. Exact integer
patch arithmetic avoids host rounding; threshold-boundary differences
from Dart floating point may still occur. Exit 0 indicates scene summary
agreement, 2 disagreement, 1 malformed or missing evidence. This is
reproduction from supplied bytes, not independent source-video decoding,
camera stability proof, or physical validation. No files are uploaded.

A draft private archive backend now packages a staged bundle as a
bounded uncompressed regular-file USTAR archive (`PaceLens-preview.tar`).
It rechecks the report bytes and image SHA-256 before writing each member,
without retaining multiple frames. The native picker is not wired to this
backend yet. For an archive collected separately, use:

```sh
python3 tools/verify_preview_scene_archive.py PaceLens-preview.tar
```

The reader requires a report-first USTAR archive, no links, traversal,
extension records, duplicate or extra members, and exact two-block
termination. It privately extracts only bounded expected filenames,
checks the exact report identity set and runs the same scene-pixel
verifier. The host tests use synthetic archives and FFmpeg PNG decoding;
the Dart archive writer and device transfer still require SDK validation.

### Local independent decoded-PTS comparison

For a debug report and the **same original local clip**, generate a decoded video-frame reference (FFprobe installed on your workstation):

```bash
ffprobe -v error -select_streams v:0 -show_frames -show_streams \
  -show_entries stream=index,time_base:frame=stream_index,pts \
  -of json ./clip.mp4 > ./decoded-pts.json
python3 tools/compare_preview_timestamps.py ./report.json ./decoded-pts.json
```

The bounded Python comparator checks exact rational calibration/reviewed PTS, decoded-window coverage, rounded navigation-key collisions and reported candidate counts. Exit 0 means complete agreement with the supplied reference; 2 means partial agreement/disagreement; 1 means unsupported or malformed evidence. Missing, negative, duplicate or unordered PTS are refused (no timeline normalization, inference or timestamp tolerance). Do not truncate the probe output. This does not authenticate the clip/reference or establish native decoder imagery, physical sensor timing, speed or accuracy. Android microsecond-only native PTS may disagree with finer reference time bases; that is reported, never silently rounded to a match. A separate `microsecondPhaseHypothesis` considers integer-microsecond reported PTS (calibration and accepted points) under the hypothetical common quantizer `floor(referencePTS_us + phase)`, with `0 <= phase < 1`. Each distinct observation must have exactly one possible reference time strictly within one microsecond; absent or ambiguous correspondence remains unresolved. The exact rational interval is intersected across all observations (lower inclusive, upper exclusive); incompatibility includes boundary-only intersections. Nonintegral report PTS are not quantized. This is a diagnostic only: no reference identity, platform rounding, synchronization, or physical validation is inferred, and exact agreement status and exit codes are unchanged.

A calibration frame outside the measurement window must also have a unique
rounded navigation key in the full decoded reference. An exact calibration PTS
with a colliding rounded key yields partial timing agreement
(`calibrationReferenceKeyUnique: false`); the supplied-reference label comparator
rejects it and the local snapshot comparator withholds label diagnostics.
Collisions unrelated to calibration and outside the measurement window do not
affect this check. This is a conservative navigation-evidence gate, not proof
that a native exact-time request selected the wrong image.

### Saved appearance-review provenance (draft)

The debug preview validation JSON includes an additive `appearanceReviews`
array for currently saved points in the selected review window that came
from an explicit current reciprocal patch proposal. Each record preserves
the original seed frame identity and seed position, target frame identity,
raw proposed preview position, human-saved position/status and the five
raw reciprocal appearance scores. An accepted point is still a human
decision; the scores are not calibrated confidence, object identity or
physical accuracy. Corrections do not change the original scores.
`targetIncludedInRecheck` and `seedIncludedInRecheck` indicate only whether
the corresponding image identities were included in the completed
calibration/accepted-frame recheck (not a re-run of the proposal). The
original seed coordinates may differ from a later edited seed.

Manual edits replace the saved point and clear old proposal provenance;
motion-region points and points without real reciprocal scores are not
logged as appearance reviews. Deleted, discarded, cancelled and failed
suggestions are not retained in this array. Nonaccepted saved points can be included,
but their imagery is not automatically rechecked. This is bounded session
review metadata, **not** a complete automatic attempt log or a standalone
tracker evaluation dataset. No URI, image bytes or permanent history are
added. The existing explicit debug export and size guard apply; older
reports without the new field remain readable. SDK/device validation and
real independently labelled proposal datasets remain pending.

The existing label comparison commands below now also return
`appearanceReviewDiagnostics` for this array. Older reports without
the field return null; an explicit empty array yields zero saved reviews.
The comparator requires ordered, unique target PTS in the decoded review
window, exact earlier seed PTS in the decoded clip (within the existing
100 ms gate), syntactically valid PNG digests, bounded coordinates and
finite reciprocal score values. Accepted review identities and positions,
reported recheck flags/count and saved-decision counts must agree with the
report. A seed may be historical even when it is not in the recheck.
External reference PTS/dimensions still do not authenticate the digests
or verify the seed coordinates.

Saved appearance errors now require the target to be the immediate next
independently decoded PTS after the seed and both rounded keys to be unique
across the full reference, including seeds outside the window. Individual
`targetIsImmediateDecodedSuccessor` and `roundedKeysUnique` flags and
group `timingExcludedCount` expose exceptions. Ineligible reviews retain
their scores and saved decisions but contribute no proposed or paired
accepted error. When the reference includes per-frame dimensions, each historical seed also
requires a valid decoded raster matching the calibration geometry, even if
the seed precedes the selected window. `seedRasterStatus` distinguishes
agreement, disagreement, missing and invalid dimensions. Affected appearance
errors are withheld; legacy references without any per-frame dimensions
retain explicitly marked `streamOnly` seed diagnostics. General accepted
trajectory-point localization remains independent of appearance provenance.

Saved appearance rows also expose `conflictingPreviewPts`, exact rational
seed/target timestamps with different reported PNG digests anywhere in the
retained reviews, calibration or accepted points. Affected rows retain raw
scores, decisions and timing/raster diagnostics but contribute no appearance
localization errors. Equal digests do not authenticate images; unequal
encoded bytes need not imply different pixels.

Results separate saved proposals whose **target image identity** was
included in the app's recheck from those not included. For each group,
visible independent labels permit raw proposed-position errors; accepted
human edits are compared to the same labels on the identical visible
accepted subset (paired summaries). Rejected/uncertain coordinates are
not treated as accepted corrections. Missing, ambiguous and nonvisible
labels are counted separately, with no inferred error. Raw scores remain
unitless diagnostics. This is a selected saved-review subset, not recall,
identity-switch rate, confidence calibration, physical speed or an
evaluation of all automatic attempts. No new exit-code/accuracy threshold.

The seeded preview session also retains a bounded in-memory execution ledger:
the first 256 completed, started suggestions and an explicit omitted-attempt
count. Each row records the reviewed seed frame identity and point, the indexed
request time (rounded key and rational PTS), and a terminal outcome. A target
identity is present only if an exact decoded preview is retained at completion,
including when cancellation occurred during decoding. Offered suggestions retain
their original point and reciprocal scores; review interruptions retain their
reason. A reciprocal match rejected by the continuity gate also retains its
actual match point and reciprocal scores in a separate diagnostic field. Source invalidation takes precedence over cancellation, then abandonment
(closed or no longer current), then proposal/interruption/unavailable. Failed
preflight does not start an attempt. Unavailable does not imply occlusion or a
particular detector failure.

This is session-only execution evidence, not an accepted observation.
Discarding or editing a proposal does not rewrite its execution record;
the first explicitly saved point or unresolved mark while the same originating
proposal/interruption is current is retained separately as a historical human
disposition. Failed saves, navigation, cancellation, discard and later unrelated
edits do not imply a rejection or produce a disposition. Vetoed matches are
not offered for review, accepted observations, predicted positions or identity evidence.
The ledger has no image bytes, URI, track snapshots or physical capture times.
It is lost when the session is replaced and explicitly incomplete after the cap.

In debug builds, the preview editor now offers explicit **Copy JSON report**
and **Save JSON file** actions for this ledger after one or more completed
attempts, independent of successful calibration, window recheck or speed
eligibility. Export is hidden during requests; if the source is invalidated,
the error view still allows exporting the historical ledger. No automatic
export or permanent history is created. The standalone
`debugPreviewSuggestionAttempts` (schema 3) snapshot includes the profile,
reported video metadata, source-invalidated flag, retained/omitted counts
and ordered execution rows. Requested and actual native rational PTS are
separate (decimal string numerator and integer timescale); each retained
actual frame has its own preview dimensions, geometry, optional aspect
metadata and PNG digest. Geometry and missing values are not inferred.
Failed or cancelled attempts do not gain fabricated target/proposal data.
Schema 2 adds nullable `continuityVetoedMatch` with `previewPoint` and
`reciprocal` only for `movementConflict` / `movementUnverified`
interruptions; `proposedPreviewPoint` and the offered `reciprocal` remain
null in those rows. Schema 3 adds nullable `humanDisposition`: `kind`
(`proposalPoint`, `manualPoint`, `motionPoint`, or `unresolved`),
`status` (accepted/uncertain/rejected) and `previewPoint`. An unresolved
mark has null status and point. A null disposition means no current saved
review was recorded, not a negative decision. The terminal execution remains
unchanged; the first saved review is immutable in subsequent snapshots.
Schema 1 and 2 snapshots remain readable by the host tool,
which never infers omitted raw matches from their interruption reason.
The report does not authenticate the clip, establish device or physical
accuracy, include unseeded scan executions or a complete human review history,
or replace the existing debug validation report. The same 256 KiB system-document limit
applies; larger snapshots are not truncated and can instead be copied.
Clipboard or document destinations may sync; choose a local destination.
### Independent seeded-attempt decoded-reference comparison

The bounded host comparator accepts the standalone attempt JSON, even when
there is no successful measurement recheck. Use the **same original local
MP4** to decode a private bounded snapshot through the existing FFprobe
path (128 MiB clip, 30 s probe, at most 12,000 decoded frames and 4 MiB
reference output):

```sh
python3 tools/compare_preview_attempts.py ./attempts.json --clip ./clip.mp4
```

Or explicitly supply a complete single-video-stream decoded reference with
per-frame raster dimensions:

```sh
ffprobe -v error -select_streams v:0 -show_frames -show_streams \
  -show_entries stream=index,time_base,width,height:frame=stream_index,pts,width,height \
  -of json ./clip.mp4 > ./decoded-attempt-reference.json
python3 tools/compare_preview_attempts.py ./attempts.json --reference ./decoded-attempt-reference.json
```

The parser checks schema/scope, bounded prefix and exact omission flags,
terminal outcome field consistency, seed/request rational PTS and positive
100 ms maximum gap, exact retained target agreement with the indexed
request, coordinates, geometry, fingerprint syntax and reciprocal score
ranges. Retries and backward navigation remain distinct ordered executions.
For each attempt the comparator separately reports exact decoded PTS
membership, whether the indexed request is the immediate next decoded
PTS, rounded-key ambiguity and actual retained frame raster agreement.
A missing target stays not retained; a request match is not a decoded
observation. Raw coded-pixel mapping is available only when row timing
and that frame's known geometry/dimensions agree; optional/conflicting aspect
metadata is not replaced with an assumed square-pixel ratio. Projected-rate
math still requires agreed aspect. No digest or geometry authentication.

Across retained executions, the same exact rational PTS may appear as either
seed or retained target. If more than one reported PNG digest exists for
that PTS, every affected execution lists it in
`conflictingPreviewDigestPts` and is partial (unless independently
disagreeing on timing/raster). All mapped seed, offered, vetoed and human
review coordinates and corresponding label errors are withheld for those
executions; scores and decisions remain recorded. Unaffected executions are
not suppressed. A different PNG digest can reflect encoding differences,
not necessarily different pixels; an equal digest is not authentication.

Exit 0 (`retainedReferenceAgreement`) is limited to the logged timing/raster
metadata with no conflicting reported PNG digests, missing target/geometry,
omissions or source invalidation.
It does **not** mean the tracker succeeded: a cancelled or interrupted
execution can have matching decoded timing and raster metadata.
Exit 2 indicates partial evidence or disagreement, including an
invalidated source, conflicting reported preview digests, missing target/geometry,
omitted records, absent exact PTS, skipped decoded neighbor, rounded collision or raster mismatch.
Exit 1 indicates malformed/unsupported evidence or probe failure. The
local snapshot digest identifies the probed bytes only; it does not bind
them to the app report.

Optional independent same-target labels use the `previewTargetLabels` v1
schema below with either reference path:

```sh
python3 tools/compare_preview_attempts.py ./attempts.json --clip ./clip.mp4 --labels ./labels.json
python3 tools/compare_preview_attempts.py ./attempts.json --reference ./decoded-attempt-reference.json --labels ./labels.json
```

When supplied, the label clip SHA-256 must match the local clip snapshot;
a supplied decoded JSON reference cannot check that digest. Legacy labels
without it remain supported with null digest-match evidence.
Label PTS must match actual decoded frames exactly; every labelled frame
must match the label file's declared raw raster dimensions (not merely
stream dimensions). Labels may include frames outside the attempted set.
The optional `labelDiagnostics` object distinguishes unique labelled seed
and requested PTS from per-execution visibility counts and visibility by
terminal outcome. A label at an unavailable request does not imply the
app retained that frame. Each retained execution stays in order, including
retries. Seed and offered-proposal signed coded-pixel errors require visible
labels and independently agreeing timing/raster mapping for the relevant
point; absent points, nonvisible/ambiguous labels, or unverifiable mappings
have null errors. Paired summaries use only executions with both errors;
standalone proposal summaries also include visible proposals with unknown
seed localization. No errors are synthesized for failed attempts.

Exit codes still describe reference agreement, not localization quality;
invalid label input returns 1. Partial/invalidated historical evidence can
produce diagnostics on the retained, comparable subset. These are not
detector recall, complete human review histories, identity continuity or calibrated
confidence: omitted executions and non-started attempts are not included,
and labels and reports are unauthenticated. Schema 2 separately maps
continuity-vetoed raw matches when timing/raster evidence agrees and reports
their visible-label localization separately from offered proposals; schema
1 has no such evidence. No vetoed match becomes an offered or reviewed
point, and no threshold changes. Schema 3 reports first saved dispositions
by kind and maps saved points independently of proposals. Only accepted
saved points with visible independent labels and agreeing timing/raster
contribute to separate accepted-review localization; uncertain/rejected
points and unresolved marks do not. This does not measure human agreement
or tracker accuracy, and does not establish a final track after later edits.

Schema 3 also reports `humanReviewStatusCounts` and
`humanReviewStatusByOutcome` (even without labels), separating accepted,
uncertain, rejected, unresolved and not recorded. With independent labels,
`pairedReviewDiagnostics` compares the original raw match and first accepted
saved point **on the same retained execution and the same visible label**.
Separate groups cover offered proposal reviews, offered alternate
manual/motion reviews, and continuity-vetoed match recovery. Accepted
reviews without a raw match are counted separately. Candidate and compared
counts make missing labels/mappings explicit; no matching by PTS across
different retries. Both localization summaries use the identical comparable
subset. A negative signed radial-error change means the saved point is
closer to the supplied label; unchanged means equal radial error, not
necessarily equal position. No errors are invented where comparison is
unavailable. These are execution-weighted, selectively reviewed diagnostics,
not a causal benefit, population accuracy, confidence calibration, or
physical speed validation. Real labelled clips remain pending.

### Direct local preview MP4 comparison

For an exported debug preview report and the **same local MP4** (MOV/MP4
demuxer, first video stream), avoid manually creating a reference JSON:

```bash
python3 tools/probe_preview_validation.py ./report.json ./clip.mp4
python3 tools/probe_preview_validation.py ./report.json ./clip.mp4 --labels ./labels.json
```

The command shares the bounded capture-reference probe below: a private
128 MiB maximum snapshot, 64 KiB copy buffer, SHA-256, file-change checks,
30-second FFprobe timeout, 4 MiB output cap, 12,000-frame comparison limit,
one decoder thread and restricted local-file protocol. The snapshot is
removed; no source file is modified. Limits are not an aggregate memory
guarantee. In addition to exact PTS and window coverage, compare the
reported decoded raster dimensions with the independently decoded
width/height of **each frame in the review window and the calibration
frame**, plus stream dimensions. Never substitute stream dimensions for
missing frame dimensions or infer native crop, stride, rotation, pixel
aspect, decoder pixels or sensor geometry from matching raster sizes.

Optional independent labels follow the schema below. They are compared only
if raster dimensions agree, the calibration/reviewed PTS and reported
candidate counts do not contradict the reference, and rounded reference
keys are unique. Otherwise label diagnostics are withheld (labels are not
fully validated in that case). Partial reviewed coverage can still produce
localization diagnostics. Exit 0 means complete decoded PTS agreement and
matching raster sizes, **not** an accuracy threshold, identity or speed
validation, even with labels. Exit 2 indicates partial/disagreeing or
unavailable reference evidence; exit 1 indicates invalid/unsupported
input/probe failure. The snapshot hash fingerprints the bytes examined,
but does not authenticate the report or labels. Math reproduction remains
a separate check.

### Independent target-localization labels

For a debug preview report, have an independent reviewer label the **same
target or consistent landmark** on the same unrotated decoded video raster
(e.g. ball center or a chosen runner landmark). Use actual frame PTS, not
frame number divided by nominal FPS. Include decoded stream and per-frame
dimensions in the reference:

```bash
ffprobe -v error -select_streams v:0 -show_frames -show_streams \
  -show_entries stream=index,time_base,width,height:frame=stream_index,pts,width,height \
  -of json ./clip.mp4 > ./decoded-pts.json
python3 tools/compare_preview_labels.py ./report.json ./labels.json ./decoded-pts.json
```

The supplied-reference label comparator checks the calibration and every
decoded frame in the selected window against the declared raster when
per-frame dimensions are supplied. Missing, invalid or mismatching required
dimensions reject diagnostics (exit 1). Historical references containing no
per-frame dimensions still produce stream-only diagnostics, explicitly marked
`referenceRaster.status: streamOnly` with zero checked frames; they do not
verify actual per-frame raster sizes. New local references report
`perFrameAgreement` with the checked count.

Both label comparison paths validate the reported trajectory accepted count
against the exported accepted list and, if quality metadata is present,
the candidate count against the independently decoded window. In the supplied
reference CLI, disagreement rejects diagnostics (exit 1); the local clip
CLI retains timing disagreement and withholds labels (exit 2 for a candidate
count disagreement). A report without quality metadata remains eligible for
descriptive localization with `reportedCandidateCount: null`, not an
inferred native candidate count. Matching counts are not proof of identity.

Label JSON schema v1 (illustrative values only, **not device observations**):

```json
{
  "schemaVersion": 1,
  "reportType": "previewTargetLabels",
  "profile": "cricket",
  "targetId": "ball-1",
  "coordinateSpace": "unrotatedDecodedPixelIndices",
  "decodedSize": [1920, 1080],
  "frames": [
    {"timestampUs": 100000, "nativePts": ["12", 120], "visibility": "visible", "codedPoint": [400, 250]},
    {"timestampUs": 200000, "nativePts": ["24", 120], "visibility": "ambiguous", "codedPoint": null}
  ]
}
```

To give an independent reviewer actual decoded pixels without exposing app
proposals or review positions, export a small local bundle first:

```sh
python3 tools/export_preview_label_frames.py ./clip.mp4 ./label-frames-0 --offset 0 --count 4
```

The output directory must not already exist. Each PNG uses the unrotated
decoded raster (RGB conversion, no resizing or display rotation). The
manifest records the zero-based decoded index, exact rational PTS, rounded
microsecond key, PNG SHA-256, raster dimensions and local clip SHA-256.
FFprobe enumerates decoded timestamps from a private snapshot; FFmpeg
independently decodes the selected ordinal and verifies its filter PTS and
dimensions against that reference before writing the PNG. Missing, ambiguous
or disagreeing evidence fails rather than substituting a timestamp.

Export consecutive pages using a new directory and a new offset; the manifest
includes the total decoded frame count. For a targeted seed/target review,
select up to four exact native PTS values instead of an ordinal page (use
the rational values from the report, not rounded microseconds):

```sh
python3 tools/export_preview_label_frames.py ./clip.mp4 ./exact-pair \
  --native-pts 120/240 --native-pts 123/240
```

These values are illustrative; supply timestamps actually present in your
clip. Native PTS selection emits a version-2 bundle with strictly increasing,
possibly sparse decoded ordinals; version-1 consecutive bundles remain
supported. Missing PTS, duplicate requests (including equivalent fractions),
rounded-key collisions anywhere in the reference affecting a requested frame,
and selected raster disagreement fail closed. Input order does not affect the
output order. The native PTS option cannot be combined with offset or count.
The existing authoring, review and reproduction readers accept both versions. The local-only tool accepts MP4 (up to
128 MiB, 12,000 decoded frames), at most four frames per bundle, at most
4,194,304 pixels per exported raster, 16 MiB per PNG, 256 KiB decoder
diagnostics and 30 seconds per probe/decode process. Oversized inputs or
a slice past the clip end fail; handled failures remove the incomplete new
directory. For outcome-independent sampling, choose ordinal pages or PTS
before inspecting tracker outcomes. Targeted PTS review can be selection-biased
and cannot establish population confidence or detection rates. Keep the
clip, PNGs and manifest private. This is a frame export, not a label generator:
review the images independently with one consistent target identity.
Avoid viewing app proposals or prior accepted positions while annotating.

Before distributing a bundle to reviewers, optionally reproduce it from the
actual local clip bytes (one bundle per invocation):

```sh
python3 tools/verify_preview_label_bundle_reproduction.py ./clip.mp4 ./label-frames-0
```

Unlike manifest/digest consistency alone, this checks a newly decoded PNG
for each exported ordinal from the same bounded private MP4 snapshot used
for the independent FFprobe PTS/raster reference. It compares SHA-256 of the
new PNG with the digest of the previously verified bundle PNG. Exit 0
means every PNG digest reproduces exactly; exit 2 reports the mismatched
frames; exit 1 means invalid evidence or unavailable decoding. This detects
a substituted image even if its manifest digest was also replaced. The
comparison is of encoded PNG bytes, **not** a general pixel-equivalence
test: different FFmpeg builds/encoders or metadata can produce different
bytes for equivalent pixels. Use the same FFmpeg build; investigate
disagreements without silently replacing evidence. The verifier reads one
bundle (up to four frames), retains one reproduced image at a time, and
uses the existing probe/decode bounds. It does not modify the bundle, prove
the app used these pixels or authenticate the reviewers.

For visual authoring on a local graphical desktop with Python 3 and Tk
(`python3 -m tkinter` checks whether Tk can open a window), run:

```sh
python3 tools/review_preview_label_frames.py ./clip.mp4 ./annotations.json \
  --profile cricket --target-id ball-1 --bundle ./label-frames-0 --bundle ./label-frames-4
```

The draft reviewer verifies the same bounded clip/page reference as the
compiler, then opens one digest-checked PNG at a time at native pixel scale
without rotation, interpolation or proposals. Scroll the image and click the
same target to record a visible integer pixel index. Use **Not visible** or
**Ambiguous** only for an actual reviewed frame, or **Clear label** to remove
an observation. Navigate freely: navigation neither labels a frame nor copies
a prior point. The profile and target ID are fixed for the session. Review
before saving; the tool checks annotated image digests again and publishes
only explicit observations to a new annotation JSON file. Closing without
saving returns exit 2, processing failures return exit 1. Existing output is
never overwritten; use a new path for another session. This is a local
desktop tool, not a Flutter feature. Graphical testing on a real desktop is
pending; headless hosts can still run the compiler.

Alternatively, create an annotation JSON document manually (illustrative
placeholders, **not actual observations**); copy the clip SHA-256 and frame
SHA-256 from the manifest of the images reviewed:

```json
{
  "schemaVersion": 1,
  "reportType": "previewHumanAnnotations",
  "profile": "cricket",
  "targetId": "ball-1",
  "clipSha256": "COPY_MANIFEST_LOCAL_CLIP_SHA256",
  "frames": [
    {"decodedIndex": 0, "frameSha256": "COPY_FRAME_SHA256", "visibility": "visible", "codedPoint": [400, 250]},
    {"decodedIndex": 2, "frameSha256": "COPY_FRAME_SHA256", "visibility": "ambiguous", "codedPoint": null}
  ]
}
```

Only enter frames actually reviewed; omit unreviewed frames, even if exported.
Use `notVisible` only for a reviewed frame where the same target is not visible,
and `ambiguous` if identity/location cannot be established. Both require null
coordinates. A visible point requires observed integer raw pixel indices.

```sh
python3 tools/author_preview_labels.py ./clip.mp4 ./annotations.json ./labels.json \
  --bundle ./label-frames-0 --bundle ./label-frames-4
```

The compiler probes a bounded private snapshot of the supplied clip and
checks every supplied page against its byte identity, exact decoded ordinal,
PTS, raster size and PNG digest. Annotation rows must match the clip and
image digests; duplicate/unknown ordinals, ambiguous rounded keys, invalid
visibility/coordinates, conflicting pages and changed evidence fail closed.
The output contains only explicitly labelled frames in exact PTS order, in
the existing `previewTargetLabels` v1 schema, with the verified clip
SHA-256 retained in optional `clipSha256`. There is no automatic visibility,
point or timestamp inference. The bounds are 16 bundles / 64 exported
frames per invocation, 16 KiB per manifest, 64 KiB annotation JSON, 16 MiB
per image read; images are checked one at a time. A new output is published
without overwriting an existing file (local hard-link support required).
The compiler does not read the app report or re-decode/compare image pixels:
the PNG digest verifies consistency with its manifest, not authenticity.
The local preview and attempt comparison tools require a declared label
`clipSha256` to match the independently snapshotted clip exactly, or refuse
the comparison (exit 1). `labelClipSha256Matches` is true only for a checked
match, null for legacy labels or supplied JSON references without clip bytes.
Matching bytes do not authenticate the app report, prove image correctness,
human independence, tracking accuracy or physical speed.

#### Check agreement between two independent reviews

Before using annotations as tracker diagnostics, give two reviewers the
same exported frame bundles, one explicit profile/target ID and raw-pixel
point-selection convention. Keep app proposals, accepted points and each
other's labels out of view. Include consecutive and occluded frames selected
without conditioning on tracker success. Save each review to a separate
annotation document. Compare the original observations (not their compiled
v1 labels):

```sh
python3 tools/compare_preview_human_annotations.py ./clip.mp4 ./review-a.json ./review-b.json \
  --bundle ./label-frames-0 --bundle ./label-frames-4
```

The local tool verifies both documents with the same bounded decoded clip
reference and verified PNG bundles; they must share profile, target ID, clip
and image digests. The result compares only supplied exported frames, with
coverage and a first-by-second visibility matrix including explicitly
unlabelled frames. Unlabelled is not disagreement, agreement, or not-visible.
Point deltas are **second minus first** in raw pixels, only where both mark
the target visible. Adjacent displacement deltas compare the two reviewers'
observed motion vectors only when both endpoints are visible in both reviews
and the decoded indices are consecutive; exact rational interval is
reported and no missing/occluded frame is bridged. No physical speed or
confidence is calculated.

Exit 0 means diagnostics computed, even for zero paired visible observations;
exit 1 means invalid or unavailable evidence. Neither agreement nor
disagreement establishes ground truth, actual independence, identity
continuity, tracker accuracy or release eligibility. Resolve disagreements
with separate explicit review, without silently averaging points or
replacing either original observation. Preserve both documents locally
with the clip and manifest (including unreviewed frames). Record the
review protocol and target definition separately. Representative real
clips and actual human/device/reference validation are still needed.

Use the exported report's profile and independently decoded dimensions. For
each labelled frame in the review window, use ascending exact rational PTS
with its consistently rounded microsecond key. Integer `codedPoint` indices
refer to the **unrotated decoded raster**, not display/preview coordinates,
with (0, 0) at the top left. `notVisible` and `ambiguous` require null
coordinates. Omit unlabelled frames rather than guessing a location.
Labels and reports are bounded to 1 MiB each; reference JSON to 4 MiB and
12,000 frames. The comparator rejects mismatched geometry, unknown or
duplicate timestamps and ambiguous rounded reference keys.

The diagnostic maps accepted preview points back through crop, decimation
and rotation, removing pixel-aspect scaling for raw coded-pixel errors.
It reports per-sample signed errors and mean/RMSE/maximum radial error only
where both a reviewed point and visible label exist. Missing review,
unlabelled reference frames and accepted points on ambiguous/nonvisible
labels are counted separately. Exit 0 means diagnostics were computed
(including partial/zero visible coverage), not validation passed; exit 1
means malformed/incompatible evidence. The report contains human-reviewed
accepted points, not a complete automatic proposal log, so these diagnostics
do **not** measure standalone tracker recall, identity-switch rate,
confidence calibration, sensor timing or physical speed. The source/labels
are not authenticated by matching timestamps and dimensions.

Draft exact-preview scene rechecks now run bounded reference patch sampling and translation comparisons in the same background compute worker used by tracking. No decoded image crosses the isolate boundary, and the existing busy gate and source stamp guard span the comparison. Cancellation waits for outstanding work; scene computation errors withhold scene diagnostics. Device profiling and runtime verification remain pending.

Imported specialized profiles (cricket, football, tennis, running, cycling and vehicle) now have explicit target-selection guidance and may request **manually seeded shared appearance suggestions** on exact indexed previews when a local source stamp exists. Each candidate still requires human review; unseeded motion scanning remains Automatic-only and Manual invokes no tracker. This is not specialized recognition, unattended tracking, live support or physical validation.

Reviewed appearance proposals now display the actual forward/reverse patch correlation, distinct-peak margins and return displacement in preview pixels. These diagnostics describe only the original suggestion, not a corrected annotation, identity probability, physical accuracy or saved confidence score. A failed reverse search still produces no proposal.

Imported motion and seeded appearance assistance now enforce the positive 100 ms gap limit using exact native rational PTS before requesting neighboring frames, and again during matching/continuity checks. The reviewed continuity interval ratio is also checked exactly against the inclusive 0.5–2 range before floating-point prediction. Retained trajectory quality also gates the inclusive 30 ms minimum span and 100 ms maximum adjacent gap in rational arithmetic; displayed elapsed seconds are approximate. Rounded microseconds remain navigation keys, not gap evidence. This is not sensor timing or physical validation.

An immediately preceding unresolved indexed sample now prevents appearance-only fallback. Assistance opens the next exact sample for manual review without matching; resolving the gap or reviewing a fresh adjacent accepted pair restores normal assistance. Older gaps remain recorded and continue to veto spanning measurement windows.

The draft Android native-capture debug card now shows actual capture-result counts, timestamp/sequence faults, exact nanosecond interval extrema and the observed result span/rate when the metadata is continuous. It refuses impossible combinations of span and extrema. This is capture-result metadata, not a verified sensor or encoded frame rate; no production capture or speed eligibility changes.

Collected native debug clips can now explicitly copy or save a separate `debugNativeCapture` JSON snapshot before preview or discard. It includes reported container/profile metadata, Android capture-result evidence or separate iOS delivered/writer/encoded evidence. Exact integer counts and times use decimal strings (iOS pairs are `[valueString, timescale]`); unavailable evidence remains null. No URI, camera ID, native format token or video bytes are included. This is not an authenticated clip binding, verified sensor timing, physical speed or history record; the chosen clipboard/document provider may sync externally.


### Local native capture evidence comparison

On Android and iOS debug builds, after Stop / collect clip, explicitly save
the JSON metadata and use **Save MP4 copy** before preview/discard. Android
streams the bounded, current collected clip; iOS stages an independent private
copy before opening the document picker. Neither transcodes the clip. Preview
and discard wait until export returns. Choose a local destination; a provider
may sync files or leave a partial file on failure. If iOS staging cleanup
fails, check the destination before retrying; a copy may already exist.
The original temporary capture remains subject to normal cleanup. These are
draft debug workflows; device and document-provider validation are pending.

With the debug native-capture report and the **same local clip**, use FFprobe
and Python 3.9+ (standard library only):

```bash
python3 tools/probe_native_capture.py ./native-capture.json ./clip.mp4
```

This direct local verifier snapshots at most 128 MiB in a private temporary
directory using a 64 KiB buffer, runs FFprobe on that snapshot (first video
stream only, external MP4 data references disabled), and removes the snapshot.
It requests a single decoder thread, a 4096 × 4096 pixel limit and a 64 MiB
single-allocation limit; these are not an aggregate decoder-memory guarantee.
It rejects decoder errors, timeouts (30 seconds), over-4-MiB probe output,
missing PTS or changed/truncated input. The output records the snapshot byte
count and SHA-256, not its path. For iOS, the reported file byte count must
agree; a mismatch returns 2 even if timing summaries agree. Android has no
reported file size, so that comparison stays null. SHA-256 fingerprints the
local bytes examined; it does not authenticate or bind them to the report.

Direct local iOS capture checks also require a single FFprobe-reported
container stream and H.264 video, with no nonidentity stream display matrix.
`localCaptureFormat` lists the separate checks and observed codec/stream count.
Rotation, reflection or other nonidentity matrix coefficients veto otherwise
matching timing/raster summaries (exit 2, `localClipFormatDisagreement`).
An absent FFprobe display matrix means no transform was reported, not an
independent validation of every MP4 geometry field. Missing/malformed required
format evidence returns 1. This does not inspect all native format description,
clean aperture or sensor properties. Android local comparisons also report
single container stream and H.264 checks, matching the Android native
finalizer's admission policy, even without Camera2 result evidence. They
do not require an identity display matrix or change Android's descriptive
status/exit 2. Supplied-reference comparisons do not apply these local checks.

Alternatively, inspect an independently supplied FFprobe JSON reference
(the older summary-only workflow, without local file identity checks):

```bash
ffprobe -v error -select_streams v:0 -show_frames -show_streams \
  -show_entries stream=index,time_base,width,height,duration_ts:frame=stream_index,pts,width,height \
  -of json ./clip.mp4 > ./decoded-pts.json
python3 tools/compare_native_capture.py ./native-capture.json ./decoded-pts.json
```

The local iOS comparison also checks each decoded frame's width and height
against the reported encoded raster, not just stream metadata. This detects
midstream raster changes even when all five summary fields agree. Output
`decodedFrameRaster` separates checked, missing and mismatched frames;
local iOS probes require every frame's dimensions. A supplied reference
without any frame dimensions retains the legacy summary-only comparison
(`unavailable` raster evidence). Partially supplied dimensions or a decoded
raster mismatch with otherwise matching summaries return 2. Android remains
descriptive only.

iOS validates the internal delivered/writer/encoded counts, exact PTS spans,
file bounds and interval/fault consistency, then compares the encoded summary
count, coded dimensions, exact first/last PTS and stream duration. With
continuous delivery and matching count/endpoints, it also checks the exact
delivered interval extrema and elapsed span against decoded PTS; an interior
cadence disagreement returns 2 even when the five encoded fields agree.
Drop notifications withhold the delivered-cadence comparison (null). Even with drop
notifications, if all delivered adjacencies were observed, their exact
interval extrema must be able to sum to the writer span; partial adjacency
coverage instead leaves room for unobserved positive intervals.
Exit 0 means the five encoded fields agree with no comparable delivered
cadence or supplied decoded-raster disagreement (and complete frame dimensions
for a direct local iOS probe); 2 means partial/disagreement, missing evidence or
Android descriptive output; 1 means malformed/unsupported evidence.
Android validates the capture-result count,
fault, interval and continuous-span contract; it shows exact reported
nanosecond values separately from independently decoded rational seconds
(`[numeratorString, denominatorString]`). A single decoded frame has no
cadence. Faulted result metadata never supplies a continuous result span.
Android comparison now also reports the declared container raster against
the reference stream and each available decoded frame, even in the absence
of Camera2 result evidence. Supplied references distinguish missing, partial
or mismatched frame dimensions; a direct local probe requires complete
decoded-frame dimensions. `androidContainerComparison` retains the reported
duration, exact reference stream duration (if provided), and signed
rounded-reference-minus-reported microsecond difference. These are descriptive
container checks, not clock alignment, authentication or sensor calibration.
Differences in duration may also reflect native/container time semantics.
The Android descriptive top-level status and exit 2 do not change.
The draft Android channel also retains a fixed maximum of 2400 actual
Camera2 result timestamp offsets in integer nanoseconds relative to the first
valid result. `continuousResultOffsetsNs` is exported as decimal strings only
for complete fault-free sequences (null for faults, single/empty sequences,
legacy reports or over-budget captures). No partial prefix is exported.
The host validates count, ordering, elapsed and extrema, then compares offsets
with decoded PTS offsets by ordinal only for equal counts. Exact rational
disagreement may reflect timestamp quantization or distinct timelines;
`resultOffsetComparison` is descriptive, never a clock-alignment, frame identity
or sensor accuracy test. A separate `resultOffsetQuantizationHypothesis`
reports exact residual extrema and spread relative to the decoded stream tick,
only for equal complete sequences. A spread below one tick is compatible with
some shared nearest-tick rounding phase; equality is boundary-only (tie rule
unknown), and a greater spread is incompatible with that simple model. This
does not establish the actual rounding rule, source/encoder clock association
or frame correspondence. Exact comparison and Android overall exit 2 remain unchanged.

No clock alignment, frame correspondence, dropped-frame count, sensor rate,
clip authentication, physical timing or speed accuracy follows from matching
summaries. Even a matching continuous-delivery summary provides no proof
of every interior timestamp or sample identity.

The draft native capture and host reader use iOS native contract version 2
inside debug report schema 1. It requires `writer.acceptedPts`: the complete
2–2400 actual writer-accepted source PTS pairs (decimal string value and
positive integer timescale), ordered and matching writer count/endpoints.
It checks observed delivered interval extrema against possible adjacent
writer intervals, without inferring which gaps correspond to drops.
`writerPtsComparison` compares each source offset from the first writer
PTS with the decoded file's actual PTS at the same ordinal, only when
counts agree. This detects interior retiming even when count, endpoints,
duration and interval extrema agree. A disagreement returns 2; invalid
sequence evidence returns 1. Version 1 reports provide null sequence
diagnostics. The draft app exports the bounded native writer admission array
without synthesizing timestamps. Flutter/iOS build and device verification
remain pending. Neither ordinal timing agreement nor
matching counts prove sample identity, sensor clock alignment or physical
accuracy.

### Local preview archive/source color diagnostic

```bash
python3 tools/verify_preview_archive_source.py ./preview.tar ./clip.mp4
python3 tools/verify_preview_archive_source.py ./preview.tar ./clip.mp4 --comparison rgb
```

The default exit criterion remains exact grayscale-to-source-luma agreement.
The explicit RGB criterion requires every selected frame to have renderer
evidence and match the independently reconstructed RGB pixels exactly.
The JSON always includes both the original luma status and a separate
`rendererRgbSummary` (coverage and agreement counts). Exit 0 means the
selected criterion agrees for all frames, 2 means disagreement or missing
comparison, and 1 means invalid input/failed decode. RGB agreement can coexist
with luma disagreement because the Android PNG is RGB-rendered. This is a
local diagnostic, not source authentication or physical speed validation.

For a private staged preview archive, run
`python3 tools/verify_preview_archive_appearance.py path/to/archive.tar`
(Python 3.9+, FFmpeg). The host independently replays saved reciprocal patch
proposals only when both exact rational PTS/digest identities are archived
with compatible explicit raster metadata. It compares the original seed,
proposal centre and five reported scores; a human-edited accepted position
is not substituted for the proposal. A score tolerance of 1e-9 handles
floating-point arithmetic only. Unarchived pairs, legacy missing geometry,
conflicting digests and mismatches remain distinct; exit 0 requires a
nonempty set of entirely reproduced reviews, exit 2 indicates missing or
nonmatching evidence, and invalid evidence/decode failure exits 1. Only
PNGs used by replayed pairs are digest checked by this command. This does
not verify source-video association, decoded adjacency, tracking identity,
confidence calibration, or physical accuracy; it is not a complete attempt
log.

Draft saved appearance review records now serialize each seed and target's
own preview size and geometry, including explicit null mapping. The host
validates reciprocal same-raster evidence and recheck membership using that
geometry as well as rational PTS and PNG digest. Legacy reviews without
nested geometry retain their earlier key-only membership interpretation.
Label diagnostics mark those legacy mappings as
`legacyCalibrationHypothesis`; explicit compatible records are
`reportedCompatible`, while a different historical reported raster
withholds localization errors rather than mapping it through calibration.
This is report consistency only, not source or identity validation.

The host archive reader also accepts a draft opt-in
`archiveAppearanceFrames` manifest for extra historical/rejected review
PNGs. The 64-member PNG limit includes calibration and accepted frames;
an extra needs an explicit matching full saved-review pair, compatible
raster and unique rounded filename with exact rational identity. Partial
or arbitrary extra files fail closed. Extra frames never increase
`recheckedUniquePreviews` or enter the scene/rate measurement window.
The appearance verifier can replay such a pair after digest verification.
The draft mobile debug workflow now offers a separate opt-in staging action
for eligible extra review PNGs. It reopens each exact selected identity
sequentially under the existing source and cancellation checks, writes the
manifest only after staging completes, and retains the same selection for
TAR transfer. The default bundle and standalone JSON remain unchanged.
Flutter/native builds and on-device verification are still pending.

To additionally verify **archived** appearance-only PNGs against a local
source clip, opt into:

```bash
python3 tools/verify_preview_archive_source.py ./preview.tar ./clip.mp4 --include-appearance
python3 tools/verify_preview_archive_source.py ./preview.tar ./clip.mp4 --include-appearance --comparison rgb
```

The default measurement-frame result and exit criterion remain unchanged.
Opt-in output adds a separate `appearanceComparison` with its own frame
rows, luma status and RGB coverage summary. Its extra frames use the exact
reported rational PTS, unique rounded key, explicit raster and digest; they
do not enter the measurement recheck, scene or rate calculation. Exit 0
requires both scopes to satisfy the selected comparison, exit 2 includes
an empty extra scope (`notPresent`), unavailable or differing comparisons,
and exit 1 indicates invalid input/decode failure. This verifies pixel
agreement only for archived members, not complete attempted-pair coverage,
source authentication, object identity, device timing or physical accuracy.

Saved appearance label diagnostics now compare the original saved seed
coordinate as well as the proposed target, using the independent label
file's exact native PTS. Labels outside the measurement window are allowed
only for seeds referenced by saved reviews and never increase measurement
coverage or localization. Each review reports `seedLabelVisibility` and
`seedError`; group summaries include `seedLocalization` and paired
seed/proposed localization on the same rows with both errors present.
Missing, ambiguous or nonvisible labels have no coordinate error.
The same adjacency, unique rounded key, digest-conflict and raster gates
apply to both endpoints, including historical seeds. Legacy stream-only
or calibration-hypothesis mappings remain explicitly marked. These
comparisons do not certify object identity, source imagery, confidence
calibration or physical accuracy.

Both saved-review and retained-attempt label diagnostics now report
`displacementErrors` per seed/target pair and `displacementDiagnostics`
aggregates. Signed coded-pixel displacement error equals target endpoint
error minus seed endpoint error, with the exact rational PTS interval in
seconds. Unlike endpoint localization, a constant position bias cancels.
Proposed, accepted-review and (where recorded) continuity-vetoed matches
have separate counts and radial error summaries. Only two eligible visible
endpoint errors produce a displacement; empty groups report null error,
not zero. This is not a speed estimate or evidence of target identity.

The draft exact-sample review queue also reports saved points or unresolved
markers that occupy an indexed rounded key but lack the same rational PTS.
These blocked keys are listed separately from openable sample candidates,
including conflicts at window boundaries. Delete an incompatible saved
point and reopen the exact index sample; reselect cleared boundaries if
needed. An unresolved marker with a conflicting native PTS can be explicitly
rebound after opening the exact indexed preview in Track object mode.
The replacement remains unresolved and carries no coordinate; any saved
point on the old key must first be deleted explicitly. Same-native-time
digest conflicts, incompatible rasters, stale imports and calibration
conflicts cannot be recovered by this action. If recovery is unavailable,
narrow the window or restart review. An empty openable queue with
conflicts is not complete review coverage.

Draft Android capture finalization now scans compressed video sample PTS
through the extractor-reported end, not just the first two samples.
It rejects extractor-reported encrypted or partial samples and, on API 28+
where sample sizes are available, nonpositive sample sizes. The same sample
gate is used by the timestamp index and selected decoder. Selected decoding
distinguishes extractor end-of-stream from invalid sample PTS, and checks
the actual read size against the decoder buffer and any reported size.
Older Android versions retain the actual read checks but do not report
sample size to the metadata-only scans. Recording inspection checks each
PTS against reported container duration and retains the 12,000-sample and
eight-second cooperative scan limits. iOS compressed import inspection,
timestamp navigation and capture reconciliation similarly reject invalid,
unready, multi-sample or byte-incomplete compressed buffers without copying
their payload. Neither platform's metadata gate validates codec content.
The native stop response adds a separate `encodedSampleInspection` map
with compressed sample count, minimum/maximum PTS in microseconds, and
non-increasing transitions in extractor order. Reordered presentation
times are reported, not silently sorted or treated as dropped frames.
This is not a decoded-frame count, exact rational sensor time, codec
payload validation, or a sensor/encoded reconciliation. Flutter displays this optional field and exports it separately in the
portable debug report.

Android reports containing `androidEncodedSampleInspection` now get a
second, packet-only FFprobe pass on the same bounded snapshot. Each probe
has its own 30-second timeout and 4-MiB output cap. The comparator validates
the native summary and compares sample count, PTS extrema and non-increasing
transitions to compressed packet PTS in FFprobe demux order, without sorting,
using DTS or inferring sensor alignment. The separate
`androidCompressedPacketComparison` result distinguishes agreement,
disagreement, missing reference and fractional-microsecond quantization
uncertainty. Nearest-half-up conversion is an explicit reference hypothesis;
fractional PTS do not establish Android's quantization. Even exact-grid
summary agreement does not prove sample-by-sample identity or that platform
extractor and FFprobe order coincide. The separate `sharedPhaseHypothesis`
tests all exact half-open phase intervals for the model
`floor(packetPTS_microseconds + phase)`, where `0 <= phase < 1`, only when
packet counts agree. It checks extrema and non-increasing transition count
jointly, with simultaneous threshold crossings processed together. Compatible
means at least one phase reproduces those three summary fields **assuming**
the same packet order; incompatible rules out only that model and order.
It does not establish the actual rounding policy, source correspondence,
extractor order or physical timing. Existing comparison statuses are unchanged. Android's existing descriptive
top-level status and exit 2 remain unchanged. Older reports need no extra
probe. For supplied-reference comparison, a separate packet probe can be
joined as a `packets` array containing integer `stream_index` and `pts`
in the same stream and time base as the decoded reference; absence is
reported as unavailable. Use the direct local probe to avoid manual joining.
Existing decoded-reference validity gates still apply. No sensor or
physical speed validation is established.

Shared calibrated speed mathematics now requires endpoint-derived scale and
direction to agree with the supplied calibration (draft arithmetic gate);
this does not validate the entered distance, physical plane or speed.

The synthetic recorded-style estimator now rejects timestamps outside the
clip's half-open duration and withholds both fits across retained gaps
greater than the shared 100 ms review limit. This does not validate object
identity, native timestamps or physical speed.

Draft live guide image callbacks now carry their individual run fence.
Closed or invalidated run callbacks cannot advance the next measurement;
a reported stream end after active streaming interrupts the crossing.
An already-active stream refuses a new run and offers reset/reopen
guidance. A failed stream start attempts cleanup. These checks do not
identify native frames or certify sensor timing, optical mapping or
camera plugin delivery behavior.

Draft Android selected-frame decoding distinguishes free seeks from
native-time requests. The latter skip nonmatching output PTS, including
larger values, within the existing iteration/time budgets; a missing
exact output at EOS fails explicitly. The Flutter native adapter rejects
absent or unequal returned rational PTS on both platforms, even when
rounded microsecond keys agree. Free-seek behavior is unchanged.
This does not prove decoded-frame uniqueness, platform rounding,
sensor timing or physical accuracy; mobile SDK/device tests are pending.

Draft iOS selected-frame requests now retain the native-time intent through
both mapped luma and unmapped AVAssetImageGenerator paths. The returned
presentation value must be valid and rationally equal to the requested
native value before PNG encoding; a mismatch returns FRAME_NOT_EXACT.
Free seeks still report the actual returned time. The mapped reader and
unmapped fallback behavior are otherwise unchanged; the fallback does not
provide verified raster mapping or independently measured decoder/sensor
timing. iOS build and device verification remain pending.

Draft iOS mapped preview retrieval now distinguishes a completed reader
from a failed or interrupted one. Reader start failure and a premature
nil output propagate as errors instead of silently entering the unmapped
image generator. Native-time requests also fail when the existing
600-step scan budget is exhausted; free seeks retain their bounded
mapped attempt followed by the existing fallback. The eight-second
cooperative mapped-reader limit, per-sample autorelease and raster
limits remain. The iOS decoder now shares a 12-second monotonic
cooperative budget across setup, mapped scan (at most eight seconds),
unmapped generation and PNG payload preparation. Expiry fails closed;
it cannot interrupt blocking native calls or guarantee response time.
Actual iOS behavior remains untested.

Draft Android selected preview decoding now shares its 12-second monotonic
cooperative budget from extractor setup through codec startup, polling,
selected image acquisition/encoding and resource release. Late successful
results are discarded; native operations are not interrupted and resource
cleanup is still awaited. The iteration cap and exact/free PTS policies
remain unchanged. This is not a guaranteed wall-clock timeout or evidence
of verified device performance; Android build and device tests are pending.

Imported-video inspection also has a draft strict Flutter payload boundary:
missing or malformed native diagnostics fail instead of yielding default
observations. The metadata support gate requires a positive duration,
dimensions and interval, finite FPS and four to 1,800 sampled buffers.
This does not establish whole-file or physical timing accuracy.

Draft Android inspection now accepts only validated local file or Android
content-provider URIs. It opens one file/asset descriptor for both media
readers, preserving valid provider byte ranges and rejecting malformed
ranges without URL data-source fallback. Content-provider inspection
remains metadata-only and may fail if content is unavailable or nonseekable;
the provider's own storage behavior is not independently verified.

Draft Android import timing metadata now uses the selected video track's
positive microsecond duration for both the payload and compressed sample
bounds. Missing track duration is explicitly unavailable rather than using
rounded container duration. Nominal FPS prefers finite reported track
rate (integer or fractional); only when unavailable does it use the
sampled monotonic compressed-buffer average. Advertised capture FPS can
never promote track eligibility and is not measured sensor cadence.

Draft Android inspection now uses the shared selected-video track
selection and cardinal-rotation policy for reported upright dimensions.
It rejects invalid track dimensions or unsupported rotation rather than
mixing other-track metadata. Nested native cleanup attempts release of
both readers even on extractor failure. These are not decoded-raster or
physical alignment guarantees; device validation remains pending.

Draft Android import inspection now shares a twelve-second cooperative
budget from URI validation through both reader releases; the existing
eight-second/1,800-buffer prefix cap remains. A late successful payload
is rejected after cleanup. Blocking native/provider calls are not
interrupted, and device response bounds remain unverified.
