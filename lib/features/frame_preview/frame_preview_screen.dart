import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_providers.dart';
import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/preview_evidence_plan.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_pixel_aspect.dart';
import '../../domain/entities/preview_review_queue.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/entities/video_timestamp_index.dart';
import '../../domain/services/preview_motion_candidates.dart';
import '../analysis/analysis_controller.dart';
import 'decoded_frame_preview.dart';
import 'frame_preview_session.dart';
import 'frame_preview_viewport.dart';
import 'frame_seek_controls.dart';
import 'manual_preview_point_editor.dart';
import 'measurement_replay_panel.dart';
import 'measurement_window_controls.dart';
import 'preview_calibration_editor.dart';
import 'preview_evidence_controller.dart';
import 'preview_evidence_panel.dart';
import 'preview_point_review_list.dart';
import 'preview_replay_controller.dart';
import 'preview_review_queue_panel.dart';
import 'preview_suggestion_attempt.dart';
import 'preview_suggestion_report.dart';
import 'preview_suggestion_report_actions.dart';
import 'preview_tracking_proposal.dart';
import 'timestamp_navigation_controls.dart';

enum _PreviewMode { calibration, tracking }

typedef _NavigationContext = ({
  FramePreviewSession session,
  AnalysisWorkflowState workflow,
  int revision,
});

typedef _PointContext = ({
  FramePreviewSession session,
  AnalysisWorkflowState workflow,
  PreviewFrameIdentity frame,
  int revision,
});

class FramePreviewScreen extends ConsumerStatefulWidget {
  const FramePreviewScreen({super.key, required this.metadata});

  final VideoMetadata metadata;

  @override
  ConsumerState<FramePreviewScreen> createState() => _FramePreviewScreenState();
}

class _FramePreviewScreenState extends ConsumerState<FramePreviewScreen>
    with WidgetsBindingObserver {
  late FramePreviewSession _session;
  _PreviewMode _mode = _PreviewMode.calibration;
  PreviewFrameIdentity? _reviewTarget;
  PreviewReplayController? _replay;
  PreviewEvidenceController? _verification;
  AnalysisWorkflowState? _proposalWorkflow;
  PreviewAssistedReviewRun? _assistedRun;
  Object? _suggestionTicket;
  Object? _motionTicket;
  FramePreviewSession? _motionPending;
  (_PointContext, PreviewMotionResult)? _motionReview;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSession();
  }

  @override
  void didUpdateWidget(covariant FramePreviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.metadata, widget.metadata)) return;
    _clearMotion();
    _motionPending = null;
    _suggestionTicket = null;
    _proposalWorkflow = null;
    _assistedRun = null;
    _disposeReplay();
    _disposeVerification();
    _session.dispose();
    _reviewTarget = null;
    _mode = _PreviewMode.calibration;
    _startSession();
  }

  void _startSession() {
    _session = FramePreviewSession(
      metadata: widget.metadata,
      profileId: ref.read(analysisWorkflowProvider).profileId,
      source: ref.read(selectedVideoFrameSourceProvider),
      timestampSource: ref.read(videoTimestampSourceProvider),
    );
    unawaited(_session.seek(Duration.zero));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clearMotion();
    _disposeReplay();
    _disposeVerification();
    _session.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    _replay?.pause();
    _verification?.cancel();
    _session.cancelSuggestion();
    _suggestionTicket = null;
    _proposalWorkflow = null;
    _assistedRun = null;
    if (mounted) setState(_clearMotion);
  }

  AnalysisWorkflowController get _workflow =>
      ref.read(analysisWorkflowProvider.notifier);

  bool _saveCalibration(_PointContext context, PreviewCalibration draft) =>
      _editorCurrent(context, mode: _PreviewMode.calibration) &&
      !_session.isBusy && draft.frameIdentity == context.frame &&
      _workflow.storePreviewCalibration(widget.metadata, draft);

  PreviewTrackWriteStatus _savePoint(_PointContext context, ManualPreviewPoint point, {
    PreviewSuggestionReviewKind kind = PreviewSuggestionReviewKind.manualPoint,
  }) {
    if (!_pointCurrent(context) || point.frameIdentity != context.frame) {
      return PreviewTrackWriteStatus.staleSession;
    }
    final result = _workflow.storePreviewPoint(widget.metadata, point);
    if (result == PreviewTrackWriteStatus.saved) {
      _session.recordSavedSuggestionPoint(context.workflow.previewTrack,
        ref.read(analysisWorkflowProvider).previewTrack, point, kind);
      _finishSavedReview();
    }
    return result;
  }

  void _finishSavedReview() {
    _clearMotion();
    _session.discardProposal();
    _proposalWorkflow = null;
    _assistedRun = null;
  }

  bool _deleteEditorPoint(_PointContext context, PreviewFrameIdentity frame) =>
      _pointCurrent(context) && context.frame == frame &&
      _deleteSavedPoint(frame);

  bool _deleteSavedPoint(PreviewFrameIdentity frame) {
    if (!_workflow.deletePreviewPoint(widget.metadata, frame)) return false;
    _finishSavedReview();
    return true;
  }

  void _deleteReviewedPoint(FramePreviewSession session,
      AnalysisWorkflowState snapshot, ManualPreviewPoint point) {
    if (_reviewedPointCurrent(session, snapshot, point)) {
      _deleteSavedPoint(point.frameIdentity);
    }
  }

  bool _reviewedPointCurrent(FramePreviewSession session,
      AnalysisWorkflowState snapshot, ManualPreviewPoint point) =>
      _reviewCurrent(session, snapshot) && !_session.isBusy &&
      identical(snapshot.previewTrack.forFrame(point.frameIdentity), point);

  PreviewFrameIdentity? get _editableFrame {
    final frame = _session.preview?.frame.identity;
    return _reviewTarget == null || _reviewTarget == frame ? frame : null;
  }

  void _selectBoundary(_PointContext context, MeasurementBoundary boundary) {
    if (!_frameCurrent(context) || _session.isBusy) return;
    if (_workflow.selectPreviewBoundary(widget.metadata, context.frame, boundary)) {
      _finishSavedReview();
    }
  }

  void _clearWindow(FramePreviewSession session, AnalysisWorkflowState snapshot) {
    if (!_reviewCurrent(session, snapshot) || _session.isBusy) return;
    if (_workflow.clearPreviewWindow(widget.metadata)) _finishSavedReview();
  }

  Widget _windowControls(AnalysisWorkflowState snapshot) {
    final session = _session;
    final frame = _editableFrame;
    final context = frame == null ? null : (session: session, workflow: snapshot,
      frame: frame, revision: session.seekRevision);
    return MeasurementWindowControls(
      track: snapshot.previewTrack,
      timestampIndex: session.timestampIndex,
      currentFrame: frame,
      isBusy: session.isBusy,
      onSelect: (boundary) {
        if (context != null) _selectBoundary(context, boundary);
      },
      onClear: () => _clearWindow(session, snapshot),
    );
  }

  Widget _pointReviewList(AnalysisWorkflowState snapshot) {
    final session = _session;
    return PreviewPointReviewList(
      points: snapshot.previewTrack.points,
      isBusy: session.isBusy,
      onReview: (point) {
        if (_reviewedPointCurrent(session, snapshot, point)) _review(point);
      },
      onDelete: (point) => _deleteReviewedPoint(session, snapshot, point),
    );
  }

  _NavigationContext _navigationContext(AnalysisWorkflowState snapshot) =>
      (session: _session, workflow: snapshot, revision: _session.seekRevision);

  bool _navigationCurrent(_NavigationContext context) =>
      _reviewCurrent(context.session, context.workflow) &&
      !context.session.isBusy && context.session.seekRevision == context.revision;

  void _seekFromControl(_NavigationContext context, Duration target) {
    if (_navigationCurrent(context) && context.session.accepts(target)) _seek(target);
  }

  void _seekIndexed(_NavigationContext context, VideoTimestampIndex? index, Duration target) {
    if (!_navigationCurrent(context) || index == null ||
        !identical(index, context.session.timestampIndex) || !index.contains(target) ||
        !context.session.accepts(target)) return;
    _seek(target, exact: true);
  }

  void _loadIndexFromControl(_NavigationContext context) {
    if (!_navigationCurrent(context) || context.session.timestampIndex != null) return;
    unawaited(context.session.loadTimestampIndex());
  }

  Widget _seekControls(AnalysisWorkflowState snapshot) {
    final context = _navigationContext(snapshot);
    final session = context.session;
    return FrameSeekControls(
      duration: session.metadata.duration,
      isBusy: session.isBusy,
      onSeek: (time) => _seekFromControl(context, time),
      requestedTime: session.requestedTime,
      seekRevision: context.revision,
    );
  }

  Widget _timestampControls(AnalysisWorkflowState snapshot) {
    final context = _navigationContext(snapshot);
    final session = context.session;
    final index = session.timestampIndex;
    return TimestampNavigationControls(
      index: index,
      anchor: session.navigationAnchor,
      hasPreview: session.preview != null,
      isBusy: session.isBusy,
      error: session.indexError,
      onLoad: () => _loadIndexFromControl(context),
      onSeek: (time) => _seekIndexed(context, index, time),
    );
  }

  Widget _gapReviewList(AnalysisWorkflowState snapshot) {
    final context = _navigationContext(snapshot);
    return PreviewGapReviewList(
      gaps: snapshot.previewTrack.gaps,
      isBusy: context.session.isBusy,
      onReview: (frame) {
        if (_navigationCurrent(context) &&
            snapshot.previewTrack.gapForFrame(frame) != null) _reviewFrame(frame);
      },
    );
  }

  void _seek(Duration target, {bool exact = false}) {
    if (_session.isBusy) return;
    setState(() {
      _clearMotion();
      _proposalWorkflow = null;
      _assistedRun = null;
      _reviewTarget = null;
    });
    unawaited(exact ? _session.seekCandidate(target) : _session.seek(target));
  }

  void _review(ManualPreviewPoint point) => _reviewFrame(point.frameIdentity);

  void _reviewFrame(PreviewFrameIdentity frame) {
    if (_session.isBusy) return;
    setState(() {
      _clearMotion();
      _proposalWorkflow = null;
      _assistedRun = null;
      _reviewTarget = frame;
      _mode = _PreviewMode.tracking;
    });
    unawaited(_session.seekSavedFrame(frame));
  }

  void _suggestNext(AnalysisWorkflowState snapshot, {PreviewAssistedReviewRun? run}) {
    if (!_reviewCurrent(_session, snapshot) || _mode != _PreviewMode.tracking ||
        !_session.canSuggestNext(snapshot.previewTrack)) return;
    final ticket = Object();
    setState(() {
      _clearMotion();
      _reviewTarget = null;
      _proposalWorkflow = snapshot;
      _assistedRun = run;
      _suggestionTicket = ticket;
    });
    unawaited(_requestSuggestion(_session, snapshot, run, ticket));
  }

  Future<void> _requestSuggestion(FramePreviewSession session,
      AnalysisWorkflowState snapshot, PreviewAssistedReviewRun? run, Object ticket) async {
    await session.suggestNext(snapshot.previewTrack,
      shouldContinue: () => _suggestionRequestCurrent(session, ticket) &&
          _reviewCurrent(session, snapshot));
    if (!_suggestionRequestCurrent(session, ticket)) return;
    _suggestionTicket = null;
    if (run != null && identical(_assistedRun, run) && _currentProposal() == null) {
      setState(() => _assistedRun = null);
    }
  }

  bool _suggestionRequestCurrent(FramePreviewSession session, Object ticket) =>
      mounted && identical(session, _session) && identical(ticket, _suggestionTicket);

  void _suggestFromEditor(_PointContext context) {
    if (_pointCurrent(context)) _suggestNext(context.workflow);
  }

  void _startAssistedReview(_PointContext context) {
    if (!_pointCurrent(context)) return;
    _suggestNext(context.workflow, run: PreviewAssistedReviewRun.start(context.workflow.previewTrack));
  }

  void _cancelSuggestion(FramePreviewSession session, Object ticket) {
    if (!_suggestionRequestCurrent(session, ticket) || !session.isSuggesting) return;
    setState(() {
      _suggestionTicket = null;
      _assistedRun = null;
    });
    session.cancelSuggestion();
  }

  void _stopAssistedReview(FramePreviewSession session, PreviewAssistedReviewRun run) {
    if (!mounted || !identical(session, _session) || !identical(_activeRun, run)) return;
    final ticket = _suggestionTicket;
    if (session.isSuggesting && ticket != null) {
      _cancelSuggestion(session, ticket);
    } else {
      setState(() => _assistedRun = null);
    }
  }

  void _cancelMotion(FramePreviewSession session, Object ticket) {
    if (!mounted || !identical(session, _session) ||
        !identical(ticket, _motionTicket)) return;
    setState(_clearMotion);
  }

  Widget _cancelSuggestionAction(Object ticket) {
    final session = _session;
    return OutlinedButton(
      onPressed: () => _cancelSuggestion(session, ticket),
      child: const Text('Cancel suggestion'),
    );
  }

  Widget _cancelMotionAction(Object ticket) {
    final session = _session;
    return OutlinedButton(
      onPressed: () => _cancelMotion(session, ticket),
      child: const Text('Cancel motion scan'),
    );
  }

  PreviewAssistedReviewRun? get _activeRun {
    final snapshot = _proposalWorkflow;
    final run = _assistedRun;
    return snapshot != null && _suggestionCurrent(snapshot) &&
        identical(run?.track, snapshot.previewTrack) ? run : null;
  }

  Widget _assistedReviewStatus(PreviewAssistedReviewRun run) {
    final session = _session;
    return Column(
      children: [
        Text('Assisted review: sample ${run.sampleNumber} of up to ${PreviewAssistedReviewRun.maxSamples}. Accept each point to continue.'),
        OutlinedButton(
          onPressed: () => _stopAssistedReview(session, run),
          child: const Text('Stop assisted review'),
        ),
      ],
    );
  }

  bool _suggestionCurrent(AnalysisWorkflowState snapshot) {
    if (!mounted) return false;
    final current = ref.read(analysisWorkflowProvider);
    return identical(current.metadata, snapshot.metadata) &&
        current.profileId == _session.profileId && current.profileId == snapshot.profileId &&
        identical(current.previewCalibration, snapshot.previewCalibration) &&
        identical(current.previewTrack, snapshot.previewTrack);
  }

  void _clearMotion() {
    _motionTicket = null;
    _motionReview = null;
  }

  bool _operationCurrent(FramePreviewSession session, AnalysisWorkflowState snapshot) =>
      _suggestionCurrent(snapshot) && identical(_session, session);

  bool _reviewCurrent(FramePreviewSession session, AnalysisWorkflowState snapshot) =>
      _operationCurrent(session, snapshot) &&
      !_session.isSourceInvalidated && _replay == null && _verification == null;

  bool _frameCurrent(_PointContext context) =>
      _reviewCurrent(context.session, context.workflow) &&
      _editableFrame == context.frame && _session.seekRevision == context.revision;

  bool _editorCurrent(
    _PointContext context, {
    _PreviewMode mode = _PreviewMode.tracking,
  }) => _frameCurrent(context) && _mode == mode;

  bool _pointCurrent(_PointContext context) =>
      _editorCurrent(context) && !_session.isBusy;

  PreviewTrackingProposal? _currentProposal() {
    final snapshot = _proposalWorkflow;
    if (snapshot == null || !_suggestionCurrent(snapshot)) return null;
    return _session.proposalFor(snapshot.previewTrack);
  }

  PreviewTrackingInterruption? _currentInterruption() {
    final snapshot = _proposalWorkflow;
    if (snapshot == null || !_suggestionCurrent(snapshot)) return null;
    return _session.interruptionFor(snapshot.previewTrack);
  }

  bool _canMarkGap(_PointContext context) =>
      _pointCurrent(context) &&
      context.workflow.previewTrack.atTimestamp(context.frame.timestamp) == null &&
      context.workflow.previewTrack.gapAtTimestamp(context.frame.timestamp) == null &&
      !context.workflow.previewTrack.conflicts(context.frame) &&
      context.frame.nativeTime != null &&
      _session.timestampIndex?.matchesCandidate(context.frame.timestamp, context.frame.nativeTime) == true &&
      context.workflow.previewCalibration?.frameIdentity.hasSameRaster(context.frame) == true;

  PreviewTrackGap? _gapRebindCandidate(_PointContext context) {
    if (!_pointCurrent(context)) return null;
    final track = context.workflow.previewTrack;
    final gap = track.gapAtTimestamp(context.frame.timestamp);
    final index = _session.timestampIndex;
    final calibration = context.workflow.previewCalibration;
    if (gap == null || index == null || calibration == null ||
        !calibration.frameIdentity.hasSameRaster(context.frame) ||
        (calibration.timestamp == context.frame.timestamp && calibration.frameIdentity != context.frame)) {
      return null;
    }
    return track.canRebindGap(gap, context.frame, index) ? gap : null;
  }

  void _rebindCurrentGap(_PointContext context, PreviewTrackGap expected) {
    if (!identical(_gapRebindCandidate(context), expected)) return;
    if (_workflow.rebindPreviewGap(widget.metadata, expected, context.frame, _session.timestampIndex!)) {
      _finishSavedReview();
    }
  }

  Widget _gapRebindAction(_PointContext context, PreviewTrackGap gap) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('The saved unresolved marker has a different native time. '
        'Move it to this exact indexed preview only if the target is still unresolved.'),
      OutlinedButton(
        onPressed: () => _rebindCurrentGap(context, gap),
        child: const Text('Mark this exact sample unresolved instead'),
      ),
    ],
  );

  bool _recordGap(_PointContext context) {
    if (!_canMarkGap(context)) return false;
    final gap = PreviewTrackGap(widget.metadata.uri, context.frame);
    if (_workflow.storePreviewGap(widget.metadata, gap) != PreviewTrackWriteStatus.saved) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        const SnackBar(content: Text('Could not mark unresolved sample. Review the current frame.')),
      );
      return false;
    }
    _session.recordSavedSuggestionGap(context.workflow.previewTrack,
      ref.read(analysisWorkflowProvider).previewTrack, gap);
    _finishSavedReview();
    return true;
  }

  void _markInterruption(_PointContext context, PreviewTrackingInterruption interruption) {
    if (!_pointCurrent(context) || !identical(_currentInterruption(), interruption)) return;
    final target = _session.nextAfterInterruption(context.workflow.previewTrack, interruption);
    if (_recordGap(context) && target != null) _seek(target, exact: true);
  }

  void _openQueuedSample(_NavigationContext context, PreviewReviewQueue queue, Duration time) {
    if (!_navigationCurrent(context) ||
        !queue.canOpen(context.workflow.previewTrack, context.session.timestampIndex, time)) return;
    setState(() => _mode = _PreviewMode.tracking);
    _seekIndexed(context, queue.index, time);
  }

  Widget _reviewQueue(AnalysisWorkflowState state) {
    final queue = PreviewReviewQueue.forWindow(state.previewTrack, _session.timestampIndex);
    if (queue == null) return const SizedBox.shrink();
    final context = _navigationContext(state);
    return PreviewReviewQueuePanel(
      queue: queue, isBusy: context.session.isBusy,
      onOpen: (time) => _openQueuedSample(context, queue, time),
    );
  }

  Widget _interruptionReview(_PointContext context, PreviewTrackingInterruption interruption) {
    final next = _session.nextAfterInterruption(context.workflow.previewTrack, interruption);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(interruption.reason.message),
        const Text('Tracking interrupted. Mark the same object only if you can identify it; otherwise record an unresolved sample.'),
        OutlinedButton(
          onPressed: _session.isBusy ? null : () => _markInterruption(context, interruption),
          child: Text(next == null ? 'Mark unresolved sample' : 'Mark unresolved and continue'),
        ),
      ],
    );
  }

  PreviewTrackWriteStatus _saveProposalPoint(
    _PointContext context, PreviewTrackingProposal proposal, ManualPreviewPoint point,
  ) {
    if (!_pointCurrent(context) || !identical(_currentProposal(), proposal) ||
        point.frameIdentity != proposal.target) {
      return PreviewTrackWriteStatus.staleSession;
    }
    final run = _activeRun;
    final reviewed = proposal.recordReview(context.workflow.previewTrack, point);
    final result = _savePoint(context, reviewed, kind: PreviewSuggestionReviewKind.proposalPoint);
    if (result == PreviewTrackWriteStatus.saved && run != null) {
      _continueAssistedReview(run, proposal, reviewed);
    }
    return result;
  }

  void _continueAssistedReview(PreviewAssistedReviewRun run,
      PreviewTrackingProposal proposal, ManualPreviewPoint point) {
    final snapshot = ref.read(analysisWorkflowProvider);
    final next = run.afterAccepted(proposal, point, snapshot.previewTrack);
    if (next != null) _suggestNext(snapshot, run: next);
  }

  PreviewMotionResult? _motionResult() {
    final review = _motionReview;
    return review != null && _editorCurrent(review.$1) ? review.$2 : null;
  }

  bool _canScanMotion(_PointContext context) =>
      _pointCurrent(context) && !identical(_motionPending, context.session) &&
      context.session.canScanMotion &&
      context.workflow.previewTrack.atTimestamp(context.frame.timestamp) == null &&
      context.workflow.previewCalibration?.frameIdentity.hasSameRaster(context.frame) == true;

  PreviewTrackWriteStatus _saveMotionPoint(
    _PointContext context, PreviewMotionResult result, ManualPreviewPoint point,
  ) {
    if (!identical(_motionResult(), result) || result.frame != point.frameIdentity) {
      return PreviewTrackWriteStatus.staleSession;
    }
    return _savePoint(context, point, kind: PreviewSuggestionReviewKind.motionPoint);
  }

  Future<void> _scanMotion(_PointContext context) async {
    if (!_canScanMotion(context)) return;
    final ticket = Object();
    setState(() {
      _assistedRun = null;
      _motionReview = null;
      _motionTicket = ticket;
      _motionPending = context.session;
    });
    final result = await context.session.scanMotion(
      shouldContinue: () => identical(_motionTicket, ticket) && _editorCurrent(context),
    );
    _finishMotion(context, ticket, result);
  }

  void _finishMotion(_PointContext context, Object ticket, PreviewMotionResult? result) {
    if (!mounted || !identical(_motionPending, context.session)) return;
    setState(() {
      _motionPending = null;
      if (!identical(_motionTicket, ticket)) return;
      _motionTicket = null;
      if (result != null && result.frame == context.frame && _editorCurrent(context)) {
        _motionReview = (context, result);
      }
    });
  }

  Widget _replayAction(AnalysisWorkflowState snapshot) {
    final session = _session;
    return FilledButton(
      onPressed: session.isBusy ? null : () => _startReplay(session, snapshot),
      child: const Text('Replay measurement window'),
    );
  }

  void _startReplay(FramePreviewSession session, AnalysisWorkflowState snapshot) {
    if (!_reviewCurrent(session, snapshot) || session.isBusy ||
        !snapshot.previewTrack.window.isComplete) return;
    final replay = PreviewReplayController(
      frames: session,
      track: snapshot.previewTrack,
      isCurrent: () => _operationCurrent(session, snapshot),
    );
    setState(() {
      _clearMotion();
      _assistedRun = null;
      _replay = replay;
    });
    unawaited(replay.seek(0));
  }

  void _closeReplay(PreviewReplayController replay) {
    if (!mounted || !identical(_replay, replay) || replay.frames.isBusy) return;
    final current = replay.isCurrent();
    setState(() {
      _reviewTarget = current ? replay.current.frameIdentity : null;
      if (current) _mode = _PreviewMode.tracking;
      _disposeReplay();
    });
  }

  void _disposeReplay() {
    _replay?.dispose();
    _replay = null;
  }

  Widget _verificationAction(AnalysisWorkflowState snapshot) {
    final session = _session;
    return OutlinedButton(
      onPressed: session.isBusy || snapshot.previewTrack.hasWindowGaps
          ? null : () => _startVerification(session, snapshot),
      child: const Text('Recheck saved previews'),
    );
  }

  void _startVerification(FramePreviewSession session, AnalysisWorkflowState snapshot) {
    if (!_reviewCurrent(session, snapshot) || session.isBusy) return;
    final calibration = snapshot.previewCalibration;
    if (calibration == null || !snapshot.previewTrack.window.isComplete ||
        snapshot.previewTrack.hasWindowGaps) return;
    try {
      final plan = PreviewEvidencePlan.create(
        metadata: session.metadata, calibration: calibration, track: snapshot.previewTrack,
      );
      _openVerification(plan, session, snapshot);
    } on ArgumentError {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved calibration or points conflict. Review them first.')),
      );
    }
  }

  void _openVerification(PreviewEvidencePlan plan, FramePreviewSession session,
      AnalysisWorkflowState snapshot) {
    final controller = PreviewEvidenceController(
      plan: plan, frames: session,
      isCurrent: () => _operationCurrent(session, snapshot),
    );
    setState(() {
      _clearMotion();
      _assistedRun = null;
      _verification = controller;
    });
    unawaited(controller.start());
  }

  void _closeVerification(PreviewEvidenceController controller) {
    if (!mounted || !identical(_verification, controller) ||
        controller.frames.isBusy || controller.isRunning || controller.isBundleBusy) return;
    setState(() {
      _reviewTarget = null;
      _disposeVerification();
    });
  }

  void _disposeVerification() {
    _verification?.dispose();
    _verification = null;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(analysisWorkflowProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Video preview & calibration')),
      body: identical(state.metadata, widget.metadata) && state.profileId == _session.profileId
          ? ListenableBuilder(
              key: ObjectKey(_session),
              listenable: _session,
              builder: (context, _) => _body(state),
            )
          : const Center(child: Text('Video session changed. Reopen the video.')),
    );
  }

  Widget _body(AnalysisWorkflowState state) {
    if (_session.isSourceInvalidated) {
      return _invalidatedBody();
    }
    final verification = _verification;
    if (verification != null) {
      return PreviewEvidencePanel(
        controller: verification, onClose: () => _closeVerification(verification),
      );
    }
    final replay = _replay;
    return replay == null
        ? _content(state)
        : MeasurementReplayPanel(replay: replay, onClose: () => _closeReplay(replay));
  }

  PreviewSuggestionReport? _suggestionReport() =>
      kDebugMode ? PreviewSuggestionReport.capture(_session) : null;

  Widget _invalidatedBody() {
    final report = _suggestionReport();
    if (report == null) return Center(child: Text(_session.error!));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(_session.error!),
        const SizedBox(height: 12),
        PreviewSuggestionReportActions(report: report),
      ],
    );
  }

  Widget _content(AnalysisWorkflowState state) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text(
        'Experimental preview and manual annotation only. Native timing and '
        'orientation still need device validation. No speed is calculated.',
      ),
      Text('Measurement profile: ${_session.profileId.name}'),
      Text(_session.profile.previewTrackingNotice),
      const SizedBox(height: 12),
      _seekControls(state),
      const SizedBox(height: 12),
      _timestampControls(state),
      const SizedBox(height: 12),
      if (_session.isBusy) const LinearProgressIndicator(),
      if (_session.error != null) Text(_session.error!),
      if (_session.suggestionNotice != null) Text(_session.suggestionNotice!),
      if (_activeRun != null) _assistedReviewStatus(_activeRun!),
      if (_session.isSuggesting && _activeRun == null && _suggestionTicket != null)
        _cancelSuggestionAction(_suggestionTicket!),
      if (_motionTicket != null) _cancelMotionAction(_motionTicket!),
      if (_session.preview != null) _loaded(_session.preview!, state),
      if (state.previewCalibration != null) _windowControls(state),
      if (state.previewCalibration != null) _reviewQueue(state),
      if (state.previewTrack.window.isComplete) _replayAction(state),
      if (state.previewTrack.hasWindowGaps)
        const Text('Window contains unresolved samples. Confirm those points or narrow the window before rechecking.'),
      if (state.previewCalibration != null && state.previewTrack.window.isComplete)
        _verificationAction(state),
      PreviewSuggestionReportActions(report: _suggestionReport()),
      _gapReviewList(state),
      _pointReviewList(state),
    ],
  );

  Widget _loaded(DecodedFramePreview preview, AnalysisWorkflowState state) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Requested: ${previewTimeLabel(_session.requestedTime)} ms'),
      Text('Decoded frame: ${previewTimeLabel(preview.frame.timestamp)} ms'),
      Text('Preview: ${preview.frame.width} × ${preview.frame.height} px'),
      Text(preview.frame.geometry == null
          ? 'Decoder geometry unavailable'
          : 'Decoder geometry reported; device validation pending'),
      if (preview.frame.geometry != null)
        Text(_aspectLabel(preview.frame.geometry!.aspectEvidence)),
      const SizedBox(height: 12),
      if (_session.isSuggesting || identical(_motionPending, _session))
        FramePreviewViewport(preview: preview)
      else if (_reviewTarget != null && _reviewTarget != preview.frame.identity)
        _reviewMismatch(preview)
      else ...[
        _modeControls(state),
        _editor(preview, state),
      ],
    ],
  );

  String _aspectLabel(PreviewAspectEvidence evidence) => switch (evidence.status) {
    PreviewAspectStatus.unknown => 'Pixel aspect unavailable',
    PreviewAspectStatus.trackOnly => 'Pixel aspect reported by track only',
    PreviewAspectStatus.decoderOnly => 'Pixel aspect reported by decoder only',
    PreviewAspectStatus.agreement => 'Pixel aspect reports agree; not applied to preview',
    PreviewAspectStatus.conflict => 'Pixel aspect reports conflict; preview only',
  };

  Widget _reviewMismatch(DecodedFramePreview preview) => Column(
    children: [
      const Text('Saved preview did not match the returned frame. Annotation hidden; seek again to edit.'),
      FramePreviewViewport(preview: preview),
    ],
  );

  Widget _modeControls(AnalysisWorkflowState snapshot) {
    final context = _navigationContext(snapshot);
    final mode = _mode;
    return Wrap(
      spacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Calibration'),
          selected: mode == _PreviewMode.calibration,
          onSelected: (_) => _setMode(context, mode, _PreviewMode.calibration),
        ),
        ChoiceChip(
          label: const Text('Track object'),
          selected: mode == _PreviewMode.tracking,
          onSelected: snapshot.previewCalibration == null
              ? null : (_) => _setMode(context, mode, _PreviewMode.tracking),
        ),
      ],
    );
  }

  void _setMode(_NavigationContext context, _PreviewMode expected, _PreviewMode mode) {
    if (!_navigationCurrent(context) || _mode != expected || _mode == mode) return;
    if (mode == _PreviewMode.tracking && context.workflow.previewCalibration == null) return;
    _session.discardProposal();
    _proposalWorkflow = null;
    _assistedRun = null;
    setState(() {
      _clearMotion();
      _mode = mode;
    });
  }

  Widget _editor(DecodedFramePreview preview, AnalysisWorkflowState state) {
    final calibration = state.previewCalibration;
    if (_mode == _PreviewMode.tracking && calibration != null) {
      final context = (session: _session, workflow: state,
        frame: preview.frame.identity, revision: _session.seekRevision);
      final interruption = _currentInterruption();
      final rebindGap = _gapRebindCandidate(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (interruption != null) _interruptionReview(context, interruption),
          if (rebindGap != null) _gapRebindAction(context, rebindGap),
          if (interruption == null && _canMarkGap(context))
            OutlinedButton(
              onPressed: () => _recordGap(context),
              child: const Text('Mark unresolved sample'),
            ),
          if (state.previewTrack.gapForFrame(preview.frame.identity) != null)
            const Text('Unresolved sample. Saving an accepted point clears this gap.'),
          ManualPreviewPointEditor(
            key: ObjectKey(preview),
            metadata: widget.metadata,
            preview: preview,
            calibration: calibration,
            track: state.previewTrack,
            onSave: (point) => _savePoint(context, point),
            onDelete: (frame) => _deleteEditorPoint(context, frame),
            proposal: _currentProposal(),
            onSaveProposal: (proposal, point) => _saveProposalPoint(context, proposal, point),
            motionResult: _motionResult(),
            onSaveMotion: (result, point) => _saveMotionPoint(context, result, point),
            onScanMotion: _canScanMotion(context)
                ? () => unawaited(_scanMotion(context)) : null,
            onReviewNext: _session.canSuggestNext(state.previewTrack) &&
                    calibration.frameIdentity.hasSameRaster(preview.frame.identity)
                ? () => _startAssistedReview(context) : null,
            onSuggestNext: _session.canSuggestNext(state.previewTrack) &&
                    calibration.frameIdentity.hasSameRaster(preview.frame.identity)
                ? () => _suggestFromEditor(context)
                : null,
          ),
        ],
      );
    }
    return _calibrationEditor(preview, state);
  }

  Widget _calibrationEditor(DecodedFramePreview preview, AnalysisWorkflowState state) {
    final context = (session: _session, workflow: state,
      frame: preview.frame.identity, revision: _session.seekRevision);
    return PreviewCalibrationEditor(
      key: ObjectKey(preview),
      metadata: widget.metadata,
      preview: preview,
      saved: state.previewCalibration,
      onSave: (draft) => _saveCalibration(context, draft),
    );
  }
}
