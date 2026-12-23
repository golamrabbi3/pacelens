# PaceLens production development progress

Base: [PR #7](https://github.com/golamrabbi3/pacelens/pull/7),
`production/roadmap` at `079faef76ea66f0d2d57c780f4d1771143b769f4`.
PRs #1–#6 are integrated there. Main is not a development target.

## Increment 07 — selected video frame source

Review: [production/07-native-frame-retrieval](https://github.com/golamrabbi3/pacelens/compare/production/roadmap...production/07-native-frame-retrieval)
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
- [ ] Implement Android selected decode with actual MediaCodec output timestamps;
  do not substitute MediaMetadataRetriever's requested time.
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
