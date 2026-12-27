import 'package:flutter/material.dart';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/services/preview_continuity_gate.dart';
import '../../domain/services/preview_motion_candidates.dart';
import 'decoded_frame_preview.dart';
import 'preview_appearance_evidence_panel.dart';
import 'motion_candidate_panel.dart';
import 'preview_tracking_proposal.dart';
import 'zoomable_frame_preview.dart';

class ManualPreviewPointEditor extends StatefulWidget {
  const ManualPreviewPointEditor({
    super.key,
    required this.metadata,
    required this.preview,
    required this.calibration,
    required this.track,
    required this.onSave,
    required this.onDelete,
    this.proposal,
    this.onSuggestNext,
    this.onReviewNext,
    this.onSaveProposal,
    this.motionResult,
    this.onScanMotion,
    this.onSaveMotion,
  });

  final VideoMetadata metadata;
  final DecodedFramePreview preview;
  final PreviewCalibration calibration;
  final PreviewTrack track;
  final PreviewTrackWriteStatus Function(ManualPreviewPoint) onSave;
  final bool Function(PreviewFrameIdentity) onDelete;
  final PreviewTrackingProposal? proposal;
  final VoidCallback? onSuggestNext;
  final VoidCallback? onReviewNext;
  final PreviewTrackWriteStatus Function(PreviewTrackingProposal, ManualPreviewPoint)? onSaveProposal;
  final PreviewMotionResult? motionResult;
  final VoidCallback? onScanMotion;
  final PreviewTrackWriteStatus Function(PreviewMotionResult, ManualPreviewPoint)? onSaveMotion;

  @override
  State<ManualPreviewPointEditor> createState() => _ManualPreviewPointEditorState();
}

class _ManualPreviewPointEditorState extends State<ManualPreviewPointEditor> {
  Offset? _point;
  PreviewPointStatus _status = PreviewPointStatus.accepted;
  String? _message;
  PreviewMotionResult? _motionDraft;
  PreviewTrackingProposal? _proposalDraft;
  PreviewMotionRegion? _selectedRegion;

  PreviewFrameIdentity get _identity => widget.preview.frame.identity;
  ManualPreviewPoint? get _saved => widget.track.forFrame(_identity);

  bool get _conflicts =>
      widget.track.conflicts(_identity) ||
      (widget.calibration.timestamp == _identity.timestamp &&
          widget.calibration.frameIdentity != _identity);

  bool get _sameRaster => widget.calibration.frameIdentity.hasSameRaster(_identity);
  bool get _canEdit => _sameRaster && !_conflicts;

  PreviewMotionResult? get _visibleMotion =>
      _canEdit && _saved == null && widget.motionResult?.frame == _identity
          ? widget.motionResult : null;

  @override
  void initState() {
    super.initState();
    _resetDraft();
  }

  @override
  void didUpdateWidget(covariant ManualPreviewPointEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_draftContextChanged(oldWidget) || _assistanceChanged(oldWidget)) {
      _resetDraft();
    }
  }

  bool _draftContextChanged(ManualPreviewPointEditor oldWidget) =>
      oldWidget.preview.frame.identity != _identity ||
      !identical(oldWidget.metadata, widget.metadata) ||
      !identical(oldWidget.calibration, widget.calibration) ||
      !identical(oldWidget.track, widget.track);

  bool _assistanceChanged(ManualPreviewPointEditor oldWidget) =>
      (_motionDraft != null && !identical(_motionDraft, widget.motionResult)) ||
      !identical(oldWidget.proposal, widget.proposal);

  void _resetDraft() {
    _motionDraft = null;
    _selectedRegion = null;
    final proposal = widget.proposal;
    _proposalDraft = _saved == null && proposal?.target == _identity ? proposal : null;
    _point = _saved?.imagePoint ?? _proposalDraft?.point;
    _status = _saved?.status ?? (_proposalDraft == null
        ? PreviewPointStatus.accepted : PreviewPointStatus.uncertain);
    _message = null;
  }

  void _place(Offset point) {
    setState(() {
      _point = point;
      _message = null;
    });
  }

  void _chooseMotion(PreviewMotionRegion region) {
    if (!_canEdit || _saved != null || widget.motionResult?.frame != _identity ||
        widget.motionResult?.regions.contains(region) != true) return;
    setState(() {
      _point = region.centre;
      _status = PreviewPointStatus.uncertain;
      _motionDraft = widget.motionResult;
      _proposalDraft = null;
      _selectedRegion = region;
      _message = null;
    });
  }

  void _changeStatus(PreviewPointStatus? status) {
    if (status == null) return;
    setState(() {
      _status = status;
      _message = null;
    });
  }

  ManualPreviewPoint _draft() => ManualPreviewPoint.create(
    metadata: widget.metadata,
    frame: widget.preview.frame,
    imagePoint: _point!,
    status: _status,
  );

  void _save() {
    if (!_canEdit || _point == null) return;
    try {
      final result = _writeDraft(_draft());
      setState(() => _message = _writeMessage(result));
    } on FormatException {
      setState(() => _message = 'Point is outside the decoded preview.');
    }
  }

  PreviewTrackWriteStatus _writeDraft(ManualPreviewPoint point) {
    final motion = _motionDraft;
    final proposal = _proposalDraft;
    if (motion != null) {
      return widget.onSaveMotion?.call(motion, point) ?? PreviewTrackWriteStatus.staleSession;
    }
    if (proposal != null) {
      return widget.onSaveProposal?.call(proposal, point) ?? PreviewTrackWriteStatus.staleSession;
    }
    return widget.onSave(point);
  }

  void _delete() {
    if (!widget.onDelete(_identity)) {
      setState(() => _message = 'Point could not be deleted for this session.');
      return;
    }
    setState(() {
      _point = null;
      _motionDraft = null;
      _proposalDraft = null;
      _selectedRegion = null;
      _status = PreviewPointStatus.accepted;
      _message = 'Point deleted.';
    });
  }

  String _writeMessage(PreviewTrackWriteStatus status) => switch (status) {
    PreviewTrackWriteStatus.saved => 'Point saved for this actual preview.',
    PreviewTrackWriteStatus.staleSession => 'Review changed. Select the point again before saving.',
    PreviewTrackWriteStatus.calibrationRequired => 'Save preview calibration first.',
    PreviewTrackWriteStatus.incompatibleRaster => 'Preview geometry or dimensions changed.',
    PreviewTrackWriteStatus.timestampConflict => 'Timestamp matches different imagery. Point not changed.',
    PreviewTrackWriteStatus.capacityReached => 'Point limit reached. Delete a saved point before adding more.',
  };

  Color get _markerColor => switch (_status) {
    PreviewPointStatus.accepted => Colors.lightGreenAccent,
    PreviewPointStatus.uncertain => Colors.amberAccent,
    PreviewPointStatus.rejected => Colors.redAccent,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Tap the centre of the same moving object in each preview.'),
      if (_proposalDraft != null && _saved == null)
        const Text('Suggested position — review or correct it before saving. Not accepted automatically.'),
      if (_canEdit && _proposalDraft?.appearanceEvidence != null && _saved == null)
        PreviewAppearanceEvidencePanel(evidence: _proposalDraft!.appearanceEvidence!),
      if (_proposalDraft?.continuity?.status == PreviewContinuityStatus.consistent && _saved == null)
        const Text('Earlier reviewed patch and recent movement also agree (heuristics, not identity proof).'),
      if (_proposalDraft?.continuity?.status == PreviewContinuityStatus.appearanceOnly && _saved == null)
        const Text('Forward/reverse appearance only; no adjacent reviewed movement history.'),
      if (!_sameRaster) const Text('Preview geometry or dimensions differ from calibration; editing is disabled.'),
      if (_conflicts) const Text('This timestamp returned different imagery; editing is disabled.'),
      ZoomableFramePreview(
        preview: widget.preview,
        objectPoint: _canEdit ? _point : null,
        objectColor: _markerColor,
        motionResult: _visibleMotion,
        selectedMotionRegion: _selectedRegion,
        onPoint: _canEdit ? _place : null,
      ),
      if (_canEdit) ...[
        if (_visibleMotion != null)
          MotionCandidatePanel(
            result: _visibleMotion!, selected: _selectedRegion, onChoose: _chooseMotion,
          ),
        if (_point == null && widget.onScanMotion != null && widget.proposal == null)
          OutlinedButton(onPressed: widget.onScanMotion, child: const Text('Find motion regions')),
        _reviewControls(),
        if (_message != null) Text(_message!),
      ],
    ],
  );

  Widget _reviewControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButton<PreviewPointStatus>(
        value: _status,
        onChanged: _point == null ? null : _changeStatus,
        items: [
          for (final status in PreviewPointStatus.values)
            DropdownMenuItem(value: status, child: Text(status.name)),
        ],
      ),
      FilledButton(
        onPressed: _point == null ? null : _save,
        child: const Text('Save object point'),
      ),
      if (widget.onSuggestNext != null && _saved != null && _saved?.imagePoint == _point &&
          _status == PreviewPointStatus.accepted)
        OutlinedButton(
          onPressed: widget.onSuggestNext,
          child: const Text('Suggest on next sample'),
        ),
      if (widget.onReviewNext != null && _saved != null && _saved?.imagePoint == _point &&
          _status == PreviewPointStatus.accepted)
        OutlinedButton(
          onPressed: widget.onReviewNext,
          child: const Text('Review up to ${PreviewAssistedReviewRun.maxSamples} next samples'),
        ),
      if (_saved != null)
        OutlinedButton(
          onPressed: _delete,
          child: const Text('Delete saved point'),
        ),
    ],
  );
}
