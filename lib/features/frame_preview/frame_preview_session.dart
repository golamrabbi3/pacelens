import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/local_video_stamp_reader.dart';
import '../../core/platform/local_video_uri.dart';
import '../../domain/entities/local_video_stamp.dart';
import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/measurement_profile.dart';
import '../../domain/entities/native_presentation_time.dart';
import '../../domain/entities/preview_archive_plan.dart';
import '../../domain/entities/preview_evidence_plan.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_luma_frame.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/entities/selected_video_frame.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/entities/video_timestamp_index.dart';
import '../../domain/services/preview_continuity_gate.dart';
import '../../domain/services/preview_evidence_verifier.dart';
import '../../domain/services/preview_motion_candidates.dart';
import '../../domain/services/preview_scene_comparison.dart';
import '../../domain/services/preview_template_tracker.dart';
import '../../domain/services/selected_video_frame_source.dart';
import '../../domain/services/video_timestamp_source.dart';
import 'decoded_frame_preview.dart';
import 'preview_suggestion_attempt.dart';
import 'preview_tracking_proposal.dart';
import 'preview_tracking_worker.dart';

/// A single video, one outstanding request and one retained decoded preview.
class FramePreviewSession extends ChangeNotifier {
  FramePreviewSession({
    required this.metadata,
    required this.source,
    this.profileId = MeasurementProfileId.automatic,
    this.timestampSource,
    LocalVideoStampReader? stampReader,
    PreviewTrackingWorker trackingWorker = const PreviewTrackingWorker(),
  }) : _stampReader = stampReader ?? readLocalVideoStamp,
       _trackingWorker = trackingWorker;

  final VideoMetadata metadata;
  final MeasurementProfileId profileId;
  MeasurementProfile get profile => MeasurementProfile.byId(profileId);
  final SelectedVideoFrameSource source;
  final VideoTimestampSource? timestampSource;
  final LocalVideoStampReader _stampReader;
  final PreviewTrackingWorker _trackingWorker;

  bool _closed = false;
  bool _sourceInvalidated = false;
  bool _busy = false;
  String? _error;
  String? _indexError;
  VideoTimestampIndex? _timestampIndex;
  int _seekRevision = 0;
  Duration _requestedTime = Duration.zero;
  DecodedFramePreview? _preview;
  PreviewTrackingProposal? _proposal;
  PreviewTrackingInterruption? _interruption;
  String? _suggestionMessage;
  bool _suggesting = false;
  bool _suggestionCancelled = false;
  static const _tracker = PreviewTemplateTracker();
  final _suggestionLedger = PreviewSuggestionLedger();
  int? _reviewableAttemptIndex;

  List<PreviewSuggestionAttempt> get suggestionAttempts => _suggestionLedger.attempts;
  int get omittedSuggestionAttempts => _suggestionLedger.omittedCount;

  bool get isSuggesting => _suggesting;
  String? get suggestionMessage => _interruption?.reason.message ?? _suggestionMessage;

  String? get suggestionNotice => _suggestionMessage;

  PreviewTrackingInterruption? interruptionFor(PreviewTrack track) =>
      _interruption?.isCurrent(track, _preview?.frame.identity) == true ? _interruption : null;

  Duration? nextAfterInterruption(PreviewTrack track, PreviewTrackingInterruption interruption) {
    if (_busy || _closed || _sourceInvalidated || !identical(interruptionFor(track), interruption)) {
      return null;
    }
    final next = _timestampIndex?.nextAfter(interruption.target.timestamp);
    return next != null && accepts(next) && _timestampIndex?.nativeTimeAt(next) != null ? next : null;
  }
  PreviewTrackingProposal? proposalFor(PreviewTrack track) =>
      _proposal?.isCurrent(track, _preview?.frame.identity) == true ? _proposal : null;

  bool get isBusy => _busy;
  bool get isSourceInvalidated => _sourceInvalidated;
  String? get error => _error;
  String? get indexError => _indexError;
  VideoTimestampIndex? get timestampIndex => _timestampIndex;
  int get seekRevision => _seekRevision;
  Duration get navigationAnchor => _preview?.frame.timestamp ?? _requestedTime;
  Duration get requestedTime => _requestedTime;
  DecodedFramePreview? get preview => _preview;

  static bool canPreview(VideoMetadata metadata) =>
      isLocalPreviewVideo(metadata.uri) &&
      metadata.duration > Duration.zero;

  bool accepts(Duration target) =>
      canPreview(metadata) && !target.isNegative && target < metadata.duration;

  /// The existing free seek may return a different actual presentation time.
  Future<void> seek(Duration target) => _seek(target, exact: false);

  /// Sample candidates are seek targets, never substitutes for a decoded image.
  Future<void> seekCandidate(Duration target) async {
    if (_closed || _busy || _sourceInvalidated) return;
    if (_timestampIndex?.contains(target) != true || !accepts(target)) {
      throw ArgumentError.value(target, 'target', 'Not an indexed candidate.');
    }
    await _seek(target, exact: true);
  }

  /// Reopen a saved preview only if its timestamp, raster and digest all match.
  Future<void> seekSavedFrame(
    PreviewFrameIdentity identity, {
    bool Function()? shouldStart,
  }) => _seek(identity.timestamp, exact: true, expectedIdentity: identity,
      shouldStart: shouldStart);

  /// This draft requires rational timestamp evidence on both candidates.
  bool canSuggestNext(PreviewTrack track) => _nextSuggestionTarget(track) != null;

  Duration? _nextSuggestionTarget(PreviewTrack track) {
    if (!_canUseSeededAssistance) return null;
    final frame = _preview?.frame.identity;
    final index = _timestampIndex;
    if (frame == null || index == null || frame.nativeTime == null) return null;
    final point = track.forFrame(frame);
    if (point?.status != PreviewPointStatus.accepted || point?.videoUri != metadata.uri) return null;
    if (!index.matchesCandidate(frame.timestamp, frame.nativeTime)) return null;
    final next = index.nextAfter(frame.timestamp);
    if (next == null || track.atTimestamp(next) != null || track.gapAtTimestamp(next) != null) return null;
    if (!accepts(next) ||
        !index.hasBoundedNativeGap(frame.timestamp, next, PreviewTemplateTracker.maximumGap)) return null;
    return next;
  }

  bool get _canUseSeededAssistance =>
      profile.supportsSeededPreviewAssistance && !_closed && !_busy && !_sourceInvalidated &&
      (!profile.requiresStampedSeed || metadata.localSource != null);

  Future<void> suggestNext(PreviewTrack track, {required bool Function() shouldContinue}) async {
    final target = _nextSuggestionTarget(track);
    if (target == null || !shouldContinue()) return;
    final point = track.forFrame(_preview!.frame.identity)!;
    final nativeTime = _timestampIndex!.nativeTimeAt(target)!;
    _startSuggestion();
    try {
      await _suggest(track, point, target, shouldContinue);
    } finally {
      _completeSuggestion(point, target, nativeTime, shouldContinue);
    }
  }

  void _completeSuggestion(ManualPreviewPoint seed, Duration target,
      NativePresentationTime nativeTime, bool Function() shouldContinue) {
    try {
      _recordSuggestion(seed, target, nativeTime, shouldContinue);
    } finally {
      _suggesting = false;
      _finish();
    }
  }

  void _recordSuggestion(ManualPreviewPoint seed, Duration target,
      NativePresentationTime nativeTime, bool Function() shouldContinue) {
    final outcome = _suggestionOutcome(shouldContinue);
    final actual = _preview?.frame.identity;
    final exact = actual?.timestamp == target && actual?.nativeTime == nativeTime;
    final proposal = outcome == PreviewSuggestionOutcome.proposed ? _proposal : null;
    final interruption = outcome == PreviewSuggestionOutcome.interrupted ? _interruption : null;
    _reviewableAttemptIndex = _suggestionLedger.record(PreviewSuggestionAttempt(
      seedFrame: seed.frameIdentity, seedPoint: seed.imagePoint,
      requestedTime: target, requestedNativeTime: nativeTime, outcome: outcome,
      targetFrame: exact ? actual : null, proposedPoint: proposal?.point,
      appearanceEvidence: proposal?.appearanceEvidence,
      interruptionReason: interruption?.reason, vetoedMatch: interruption?.vetoedMatch,
    ));
  }

  PreviewSuggestionOutcome _suggestionOutcome(bool Function() shouldContinue) {
    if (_sourceInvalidated) return PreviewSuggestionOutcome.sourceInvalidated;
    if (_suggestionCancelled) return PreviewSuggestionOutcome.cancelled;
    if (_closed || !shouldContinue()) return PreviewSuggestionOutcome.abandoned;
    if (_proposal != null) return PreviewSuggestionOutcome.proposed;
    if (_interruption != null) return PreviewSuggestionOutcome.interrupted;
    return PreviewSuggestionOutcome.unavailable;
  }

  /// Call only after the workflow has actually committed the reviewed point.
  void recordSavedSuggestionPoint(PreviewTrack before, PreviewTrack after,
      ManualPreviewPoint point, PreviewSuggestionReviewKind kind) {
    if (kind == PreviewSuggestionReviewKind.unresolved ||
        !identical(after.forFrame(point.frameIdentity), point)) return;
    if (kind == PreviewSuggestionReviewKind.proposalPoint && proposalFor(before) == null) return;
    _recordDisposition(before, point.frameIdentity, PreviewSuggestionDisposition.point(kind, point));
  }

  void recordSavedSuggestionGap(PreviewTrack before, PreviewTrack after, PreviewTrackGap gap) {
    if (!identical(after.gapForFrame(gap.frameIdentity), gap)) return;
    _recordDisposition(before, gap.frameIdentity, const PreviewSuggestionDisposition.unresolved());
  }

  void _recordDisposition(PreviewTrack before, PreviewFrameIdentity frame,
      PreviewSuggestionDisposition saved) {
    final index = _reviewableAttemptIndex;
    if (_busy || _closed || _sourceInvalidated || index == null ||
        frame != _preview?.frame.identity) return;
    if (proposalFor(before) == null && interruptionFor(before) == null) return;
    _suggestionLedger.recordDisposition(index, saved);
  }

  void _startSuggestion() {
    _reviewableAttemptIndex = null;
    _suggesting = true;
    _suggestionCancelled = false;
    _busy = true;
    _proposal = null;
    _interruption = null;
    _suggestionMessage = null;
    _error = null;
    notifyListeners();
  }

  void discardProposal() {
    if ((_proposal == null && _interruption == null) || _closed) return;
    _proposal = null;
    _interruption = null;
    notifyListeners();
  }

  void cancelSuggestion() {
    if (_closed || (!_suggesting && _proposal == null && _interruption == null)) return;
    _suggestionCancelled = true;
    _proposal = null;
    _interruption = null;
    _suggestionMessage = _suggesting ? 'Suggestion cancelled.' : null;
    notifyListeners();
  }

  bool _suggestionCurrent(bool Function() shouldContinue) =>
      !_closed && !_suggestionCancelled && !_sourceInvalidated && shouldContinue();

  Future<void> _suggest(
    PreviewTrack track, ManualPreviewPoint point, Duration target, bool Function() shouldContinue,
  ) async {
    try {
      await _runSuggestion(track, point, target, shouldContinue);
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
    } catch (_) {
      if (_suggestionCurrent(shouldContinue)) {
        _recordPixelFailure(track, point, target);
      }
    }
  }

  void _recordPixelFailure(PreviewTrack track, ManualPreviewPoint seed, Duration target) {
    if (_preview?.frame.timestamp == target) {
      _interrupt(track, seed, PreviewTrackingInterruptionReason.pixelsUnavailable);
    } else {
      _suggestionMessage = 'Cannot read the reviewed seed patch. Navigate manually.';
    }
  }

  void _interrupt(PreviewTrack track, ManualPreviewPoint seed, PreviewTrackingInterruptionReason reason, {
    PreviewContinuityVetoedMatch? vetoedMatch,
  }) {
    final frame = _preview?.frame.identity;
    if (frame == null || frame.timestamp == seed.timestamp) return;
    _interruption = PreviewTrackingInterruption(
      seed: seed, target: frame, trackSnapshot: track, reason: reason, vetoedMatch: vetoedMatch,
    );
  }

  Future<void> _runSuggestion(
    PreviewTrack track, ManualPreviewPoint point, Duration target, bool Function() shouldContinue,
  ) async {
    if (!_suggestionCurrent(shouldContinue)) return;
    if (const PreviewContinuityGate().hasUnresolvedPrior(track, point, _timestampIndex!)) {
      await _reviewAfterGap(track, point, target, shouldContinue);
      return;
    }
    final (seed, previous, priorAgrees) = await _prepareSuggestion(track, point, shouldContinue);
    if (!await _openSuggestionTarget(target, shouldContinue)) return;
    if (!priorAgrees) {
      _interrupt(track, point, PreviewTrackingInterruptionReason.priorUnverified);
      return;
    }
    await _matchSuggestion(track, seed, previous, point, shouldContinue);
  }

  Future<void> _reviewAfterGap(
    PreviewTrack track, ManualPreviewPoint point, Duration target, bool Function() shouldContinue,
  ) async {
    if (await _openSuggestionTarget(target, shouldContinue)) {
      _interrupt(track, point, PreviewTrackingInterruptionReason.priorGap);
    }
  }

  Future<bool> _openSuggestionTarget(Duration target, bool Function() shouldContinue) async {
    if (!_suggestionCurrent(shouldContinue)) return false;
    _begin(target);
    if (!_suggestionCurrent(shouldContinue)) return false;
    await _loadSafely(target, exact: true,
      shouldStart: () => _suggestionCurrent(shouldContinue));
    return _suggestionCurrent(shouldContinue) && _preview != null;
  }

  Future<(PreviewTemplateSeed, PreviewLumaFrame, bool)> _prepareSuggestion(
    PreviewTrack track, ManualPreviewPoint point, bool Function() shouldContinue,
  ) async {
    final current = await _preview!.readLuma();
    final seed = _tracker.seed(current, point);
    if (!_suggestionCurrent(shouldContinue)) return (seed, current, false);
    final agrees = await _verifyPriorAppearance(track, point, current, shouldContinue);
    return (seed, current, agrees);
  }

  Future<bool> _verifyPriorAppearance(
    PreviewTrack track, ManualPreviewPoint point, PreviewLumaFrame current,
    bool Function() shouldContinue,
  ) async {
    const continuity = PreviewContinuityGate();
    final index = _timestampIndex!;
    final prior = continuity.priorFor(track, point, index);
    if (prior == null) return true;
    if (metadata.localSource == null || !continuity.isEligiblePrior(prior, point, index)) return false;
    try {
      final earlier = await _readReviewedLuma(prior.frameIdentity, shouldContinue);
      if (earlier == null || !_suggestionCurrent(shouldContinue)) return false;
      final agrees = await _withSourceCheck(() async => _suggestionCurrent(shouldContinue)
          ? await _trackingWorker.agreesWithPrior(earlier, prior, current, point) : null);
      return agrees == true && _suggestionCurrent(shouldContinue);
    } on LocalVideoSourceException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<PreviewLumaFrame?> _readReviewedLuma(
    PreviewFrameIdentity identity, bool Function() shouldContinue,
  ) async {
    final frame = await _withSourceCheck<SelectedVideoFrame?>(() async {
      if (!_suggestionCurrent(shouldContinue)) return null;
      return source.frameAt(
        videoUri: metadata.uri, timestamp: identity.timestamp, nativeTime: identity.nativeTime,
      );
    });
    if (!_suggestionCurrent(shouldContinue) || frame?.identity != identity) return null;
    return _readTransientLuma(frame!);
  }

  Future<void> _matchSuggestion(
    PreviewTrack track, PreviewTemplateSeed seed, PreviewLumaFrame previous,
    ManualPreviewPoint point, bool Function() shouldContinue,
  ) async {
    final frame = await _preview!.readLuma();
    if (!_suggestionCurrent(shouldContinue)) return;
    final match = await _withSourceCheck(() async => _suggestionCurrent(shouldContinue)
        ? await _trackingWorker.match(seed, previous, frame, metadata.uri) : null);
    if (match == null || !_suggestionCurrent(shouldContinue)) return;
    if (match.point == null || match.reciprocalEvidence == null) {
      _interrupt(track, point, _matchFailure(match.status));
      return;
    }
    _retainSuggestion(track, point, frame.identity, match);
  }

  void _retainSuggestion(PreviewTrack track, ManualPreviewPoint seed,
      PreviewFrameIdentity target, PreviewTemplateMatch match) {
    final continuity = const PreviewContinuityGate().check(
      track: track, seed: seed, target: target, matchedPoint: match.point!,
      index: _timestampIndex!, sourceChecked: metadata.localSource != null,
    );
    if (!continuity.allowsSuggestion) {
      _interruptVetoedMatch(track, seed, match, continuity);
      return;
    }
    _proposal = PreviewTrackingProposal(
      seed: seed, target: target, point: match.point!, continuity: continuity,
      appearanceEvidence: match.reciprocalEvidence, trackSnapshot: track,
    );
  }

  void _interruptVetoedMatch(PreviewTrack track, ManualPreviewPoint seed,
      PreviewTemplateMatch match, PreviewContinuityCheck continuity) {
    final reason = continuity.status == PreviewContinuityStatus.inconsistent
        ? PreviewTrackingInterruptionReason.movementConflict
        : PreviewTrackingInterruptionReason.movementUnverified;
    _interrupt(track, seed, reason,
      vetoedMatch: PreviewContinuityVetoedMatch(match.point!, match.reciprocalEvidence!));
  }

  PreviewTrackingInterruptionReason _matchFailure(PreviewMatchStatus status) => switch (status) {
    PreviewMatchStatus.incompatible => PreviewTrackingInterruptionReason.incompatible,
    PreviewMatchStatus.ambiguous => PreviewTrackingInterruptionReason.ambiguous,
    PreviewMatchStatus.reverseUnverified => PreviewTrackingInterruptionReason.reverseUnverified,
    PreviewMatchStatus.searchBoundary => PreviewTrackingInterruptionReason.searchBoundary,
    _ => PreviewTrackingInterruptionReason.appearanceUnverified,
  };

  /// Scan the current exact middle preview without navigating or accepting points.
  bool get canScanMotion => _motionWindow() != null;

  (Duration, Duration)? _motionWindow() {
    if (!profile.supportsPreviewAssistance || _closed || _busy || _sourceInvalidated ||
        metadata.localSource == null) return null;
    final frame = _preview?.frame.identity;
    final index = _timestampIndex;
    if (frame == null || index == null || frame.nativeTime == null) return null;
    if (!index.matchesCandidate(frame.timestamp, frame.nativeTime)) return null;
    final before = index.previousBefore(frame.timestamp);
    final after = index.nextAfter(frame.timestamp);
    if (before == null || after == null) return null;
    const maximum = PreviewMotionCandidates.maximumGap;
    if (!index.hasBoundedNativeGap(before, frame.timestamp, maximum) ||
        !index.hasBoundedNativeGap(frame.timestamp, after, maximum)) return null;
    return (before, after);
  }

  Future<PreviewMotionResult?> scanMotion({required bool Function() shouldContinue}) async {
    final window = _motionWindow();
    if (window == null || !shouldContinue()) return null;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      return await _scanSafely(window, shouldContinue);
    } finally {
      _finish();
    }
  }

  Future<PreviewMotionResult?> _scanSafely(
    (Duration, Duration) window, bool Function() shouldContinue,
  ) async {
    try {
      final result = await _withSourceCheck(() => _scanWindow(window, shouldContinue));
      return _scanCurrent(shouldContinue) ? result : null;
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
    } catch (_) {
      if (_scanCurrent(shouldContinue)) {
        _error = 'Motion previews could not be checked. Try another sample.';
      }
    }
    return null;
  }

  bool _scanCurrent(bool Function() shouldContinue) =>
      !_closed && !_sourceInvalidated && shouldContinue();

  Future<PreviewMotionResult?> _scanWindow(
    (Duration, Duration) window, bool Function() shouldContinue,
  ) async {
    if (!_scanCurrent(shouldContinue)) return null;
    final middle = await _preview!.readLuma();
    if (!_scanCurrent(shouldContinue)) return null;
    final previous = await _readMotionNeighbor(window.$1, middle.identity, shouldContinue);
    if (previous == null || !_scanCurrent(shouldContinue)) return null;
    final next = await _readMotionNeighbor(window.$2, middle.identity, shouldContinue);
    if (next == null || !_scanCurrent(shouldContinue)) return null;
    return _trackingWorker.detectMotion(previous, middle, next, _timestampIndex!);
  }

  Future<PreviewLumaFrame?> _readMotionNeighbor(
    Duration target, PreviewFrameIdentity middle, bool Function() shouldContinue,
  ) async {
    final nativeTime = _timestampIndex!.nativeTimeAt(target)!;
    final frame = await _withSourceCheck<SelectedVideoFrame?>(() async {
      if (!_scanCurrent(shouldContinue)) return null;
      return source.frameAt(
        videoUri: metadata.uri, timestamp: target, nativeTime: nativeTime,
      );
    });
    if (!_scanCurrent(shouldContinue)) return null;
    if (frame == null || frame.timestamp != target || frame.nativeTime != nativeTime ||
        !middle.hasSameRaster(frame.identity)) {
      throw const FormatException('Motion neighbor did not match the exact sample or raster.');
    }
    return _readTransientLuma(frame);
  }

  Future<PreviewLumaFrame> _readTransientLuma(SelectedVideoFrame frame) async {
    final decoded = await DecodedFramePreview.decode(frame);
    try {
      return await decoded.readLuma();
    } finally {
      decoded.dispose();
    }
  }

  Future<void> loadTimestampIndex() async {
    if (_closed || _busy || _sourceInvalidated || _timestampIndex != null) return;
    _busy = true;
    _indexError = null;
    notifyListeners();
    try {
      await _loadIndex();
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
    } on MissingPluginException {
      _indexError = 'Sample timestamp navigation is unavailable on this device.';
    } catch (_) {
      _indexError =
          'Sample timestamps could not be loaded. Free seek is still available.';
    } finally {
      _finish();
    }
  }

  Future<void> _loadIndex() async {
    if (_closed) return;
    final loader = timestampSource;
    if (loader == null || !canPreview(metadata)) {
      _indexError = 'Sample timestamp navigation is unavailable for this video.';
      return;
    }
    final index = await _withSourceCheck(
      () => loader.load(videoUri: metadata.uri, duration: metadata.duration),
    );
    if (!_closed) _timestampIndex = index;
  }

  Future<void> _seek(
    Duration target, {
    required bool exact,
    PreviewFrameIdentity? expectedIdentity,
    bool Function()? shouldStart,
  }) async {
    if (_busy || !_canDispatch(shouldStart)) return;
    _begin(target);
    try {
      await _loadSafely(target, exact: exact, expectedIdentity: expectedIdentity,
        shouldStart: shouldStart);
    } finally {
      _finish();
    }
  }

  Future<void> _loadSafely(
    Duration target, {
    required bool exact,
    PreviewFrameIdentity? expectedIdentity,
    bool Function()? shouldStart,
  }) async {
    try {
      await _load(target, exact: exact, expectedIdentity: expectedIdentity,
        shouldStart: shouldStart);
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
    } on PlatformException catch (error) {
      _error = _nativeError(error);
    } catch (_) {
      _error = 'Frame preview could not be decoded. Try another time or clip.';
    }
  }

  /// Owns the same busy gate for the whole batch, including between requests.
  Future<PreviewEvidenceResult> verifyEvidence(
    PreviewEvidencePlan plan, {
    required bool Function() shouldContinue,
    required void Function(int) onProgress,
  }) async {
    if (!_canVerify(plan) || !shouldContinue()) {
      return const PreviewEvidenceResult(PreviewEvidenceStatus.interrupted, 0);
    }
    _begin(plan.frames.first.timestamp);
    try {
      return await _verifyPlan(plan, shouldContinue, onProgress);
    } finally {
      _finish();
    }
  }

  /// Debug-only second pass: stream exact matched PNGs to an awaited sink.
  /// The caller must discard partial output unless the complete pass succeeds.
  static const maxEvidencePreviewExportFrames = PreviewArchivePlan.maximumFrames;

  Future<bool> captureEvidencePreviews(
    PreviewEvidencePlan plan, PreviewEvidenceResult recheck, {
    required Future<void> Function(SelectedVideoFrame) write,
    required bool Function() shouldContinue,
    PreviewArchivePlan? archive,
  }) async {
    if (!_canCaptureEvidence(plan, recheck) || !shouldContinue()) return false;
    final selected = archive ?? PreviewArchivePlan.select(plan);
    if (!identical(selected.evidence, plan)) return false;
    _begin(plan.frames.first.timestamp);
    try {
      return await _captureArchiveFrames(selected, write, shouldContinue);
    } finally {
      _finish();
    }
  }

  Future<bool> _captureArchiveFrames(
    PreviewArchivePlan selected, Future<void> Function(SelectedVideoFrame) write,
    bool Function() shouldContinue,
  ) async {
    for (final identity in selected.frames) {
      if (!_captureCurrent(shouldContinue)) return false;
      if (!await _captureEvidenceFrame(identity, write, shouldContinue)) return false;
    }
    return _captureCurrent(shouldContinue);
  }

  bool _captureCurrent(bool Function() shouldContinue) =>
      !_closed && !_sourceInvalidated && shouldContinue();

  /// Recheck the imported source stamp without decoding or retaining a frame.
  Future<bool> checkEvidenceSource(PreviewEvidencePlan plan) async {
    if (!_canVerify(plan) || metadata.localSource == null) return false;
    _busy = true;
    notifyListeners();
    try {
      await requireLocalVideoStamp(metadata.uri, metadata.localSource!, _stampReader);
      return !_closed && !_sourceInvalidated;
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
      return false;
    } finally {
      _finish();
    }
  }

  bool _canCaptureEvidence(PreviewEvidencePlan plan, PreviewEvidenceResult recheck) =>
      kDebugMode && _canVerify(plan) && recheck.matchesPlan(plan) &&
      metadata.localSource != null && plan.frames.length <= maxEvidencePreviewExportFrames &&
      plan.frames.every((frame) => frame.nativeTime?.matchesRounded(frame.timestamp) == true);

  Future<bool> _captureEvidenceFrame(
    PreviewFrameIdentity identity, Future<void> Function(SelectedVideoFrame) write,
    bool Function() shouldContinue,
  ) async {
    _requestedTime = identity.timestamp;
    await _loadSafely(identity.timestamp, exact: true, expectedIdentity: identity,
      shouldStart: () => _captureCurrent(shouldContinue));
    try {
      final frame = _preview?.frame;
      if (!_captureCurrent(shouldContinue) || frame?.identity != identity) return false;
      final written = await _withSourceCheck(
        () => _writeCurrentEvidence(frame!, write, shouldContinue),
      );
      return written == true && _captureCurrent(shouldContinue);
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
      return false;
    } finally {
      _discardPreview();
    }
  }

  Future<bool> _writeCurrentEvidence(SelectedVideoFrame frame,
      Future<void> Function(SelectedVideoFrame) write, bool Function() shouldContinue) async {
    if (!_captureCurrent(shouldContinue)) return false;
    await write(frame);
    return true;
  }

  Future<PreviewEvidenceResult> _verifyPlan(
    PreviewEvidencePlan plan, bool Function() shouldContinue, void Function(int) onProgress,
  ) {
    var scene = PreviewSceneComparison(plan.calibration.frameIdentity);
    return const PreviewEvidenceVerifier().verify(
      plan,
      check: (identity) async {
        final (matched, updated) = await _checkEvidenceFrame(identity, scene, shouldContinue);
        scene = updated;
        return matched;
      },
      shouldContinue: () => !_closed && shouldContinue(),
      onProgress: onProgress,
      sceneReport: () => scene.finish(plan.frames.length - 1),
    );
  }

  bool _canVerify(PreviewEvidencePlan plan) =>
      !_closed && !_busy && !_sourceInvalidated && identical(plan.metadata, metadata);

  Future<(bool, PreviewSceneComparison)> _checkEvidenceFrame(
    PreviewFrameIdentity identity, PreviewSceneComparison scene, bool Function() shouldContinue,
  ) async {
    if (_sourceInvalidated) return (false, scene);
    _requestedTime = identity.timestamp;
    await _loadSafely(identity.timestamp, exact: true, expectedIdentity: identity,
      shouldStart: () => _captureCurrent(shouldContinue));
    try {
      if (_closed || _preview?.frame.identity != identity) return (false, scene);
      final updated = await _withSourceCheck(() => _compareScene(scene, shouldContinue));
      return (!_closed && !_sourceInvalidated, updated ?? scene);
    } on LocalVideoSourceException catch (error) {
      _invalidateSource(error);
      return (false, scene);
    } finally {
      _discardPreview();
    }
  }

  Future<PreviewSceneComparison> _compareScene(
    PreviewSceneComparison scene, bool Function() shouldContinue,
  ) async {
    if (!scene.needsFrame || _closed || !shouldContinue()) return scene;
    try {
      final luma = await _preview!.readLuma();
      _discardPreview();
      if (_closed || !shouldContinue()) return scene;
      return await _trackingWorker.compareScene(scene, luma);
    } catch (_) {
      scene.markUnavailable();
      return scene;
    }
  }

  void _discardPreview() {
    _proposal = null;
    _interruption = null;
    _preview?.dispose();
    _preview = null;
  }

  String _nativeError(PlatformException error) => switch (error.code) {
    'FRAME_BUSY' => 'Another frame request is active. Try again.',
    'FRAME_NOT_EXACT' => 'No exact preview at this native presentation time. Try another sample or free seek.',
    _ => 'Native frame retrieval failed. Try another time or clip.',
  };

  void _begin(Duration target) {
    _discardPreview();
    _suggestionMessage = null;
    _requestedTime = target;
    _seekRevision++;
    _error = null;
    _busy = true;
    notifyListeners();
  }

  bool _canDispatch(bool Function()? shouldStart) =>
      !_closed && !_sourceInvalidated && (shouldStart?.call() ?? true);

  Future<void> _load(
    Duration target, {
    required bool exact,
    PreviewFrameIdentity? expectedIdentity,
    bool Function()? shouldStart,
  }) async {
    if (!_canDispatch(shouldStart)) return;
    if (!accepts(target)) {
      _error = 'Choose a time inside a local video file.';
      return;
    }
    final supported = await source.isSupported();
    if (!_canDispatch(shouldStart)) return;
    if (!supported) {
      _error = 'Native preview is unavailable on this device.';
      return;
    }
    await _decode(target, exact: exact, expectedIdentity: expectedIdentity,
      shouldStart: shouldStart);
  }

  Future<void> _decode(
    Duration target, {
    required bool exact,
    PreviewFrameIdentity? expectedIdentity,
    bool Function()? shouldStart,
  }) async {
    final nativeTime = _requestedNativeTime(target, exact, expectedIdentity);
    final frame = await _withSourceCheck<SelectedVideoFrame?>(() async {
      if (!_canDispatch(shouldStart)) return null;
      return source.frameAt(videoUri: metadata.uri, timestamp: target, nativeTime: nativeTime);
    });
    if (_closed || frame == null) return;
    if (!_matchesIdentity(frame, expectedIdentity)) return;
    if (!_matchesTarget(frame.timestamp, target, exact: exact)) return;
    if (exact && !_matchesNativeTime(frame, nativeTime)) return;
    _retain(await DecodedFramePreview.decode(frame));
  }

  NativePresentationTime? _requestedNativeTime(
    Duration target, bool exact, PreviewFrameIdentity? identity,
  ) {
    if (identity != null) return identity.nativeTime;
    return exact ? _timestampIndex?.nativeTimeAt(target) : null;
  }

  bool _matchesNativeTime(SelectedVideoFrame frame, NativePresentationTime? expected) {
    if (frame.nativeTime == expected) return true;
    _error = 'No exact preview at this native presentation time. Try another sample or free seek.';
    return false;
  }

  Future<T?> _withSourceCheck<T>(Future<T> Function() operation) async {
    final stamp = metadata.localSource;
    if (stamp == null) return operation();
    await requireLocalVideoStamp(metadata.uri, stamp, _stampReader);
    if (_closed) return null;
    try {
      return await operation();
    } finally {
      if (!_closed) {
        await requireLocalVideoStamp(metadata.uri, stamp, _stampReader);
      }
    }
  }

  void _invalidateSource(LocalVideoSourceException error) {
    if (_closed) return;
    _sourceInvalidated = true;
    _discardPreview();
    _timestampIndex = null;
    _error = error.toString();
    _indexError = _error;
  }

  bool _matchesTarget(Duration actual, Duration target, {required bool exact}) {
    if (!accepts(actual)) {
      throw const FormatException('Actual timestamp is outside the video.');
    }
    if (exact && actual != target) {
      _error =
          'No exact preview at this sample timestamp. Try another sample or free seek.';
      return false;
    }
    return true;
  }

  bool _matchesIdentity(
    SelectedVideoFrame frame,
    PreviewFrameIdentity? expected,
  ) {
    if (expected == null || frame.identity == expected) return true;
    _error = 'Saved preview did not match the returned imagery. No annotation shown.';
    return false;
  }

  void _retain(DecodedFramePreview decoded) {
    if (_closed) {
      decoded.dispose();
      return;
    }
    _preview = decoded;
  }

  void _finish() {
    _busy = false;
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _discardPreview();
    _timestampIndex = null;
    super.dispose();
  }
}
